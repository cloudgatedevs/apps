// The ordinary Hub returns tokens in the query. After consuming the return,
// keep tokens in memory. Only the pending login marker goes in sessionStorage.
import {createCloudgateAuth, createCloudgateClient} from '@cloudgatedevs/cloudgate-client';
import {createPush} from './push.js';

const {origin, hub, gateway, idpApi=gateway, proxy, tenant, project} = __NEST_CONFIG__;
export {origin};
export const root = origin + '/';
const idp = idpApi + '/api/idp/' + tenant + '/';
const pending = 'nest.__NEST_ENV__.login';
const lifetime = 15 * 60 * 1000;
const safeRoot = () => isSecureContext && self === top && location.origin === origin && document.baseURI === root;
export const allowed = () => safeRoot() && (location.href === root || location.href === root + '#/');
const failure = (code = 'session') => Object.assign(new Error('Cloudgate request failed'), {code});

// This file loads synchronously in <head> before Flutter and analytics.
// Scrub even malformed returns. Never turn a stale or unsolicited callback
// into a session. The gateway, not the decoded JWT, verifies authorization.
function callback() {
  const url = new URL(location.href);
  if (url.origin !== origin) return null;
  if (!url.search && !/access_token|refresh_token/.test(url.hash)) return null;
  const params = url.searchParams;
  history.replaceState(null, '', '/');
  const expected = JSON.parse(sessionStorage.getItem(pending) || 'null');
  sessionStorage.removeItem(pending);
  if (!allowed() || url.pathname !== '/' || url.hash || !expected ||
      !Number.isSafeInteger(expected.at) || expected.at > Date.now() || Date.now() - expected.at > lifetime ||
      !/^[a-f0-9]{32}$/.test(expected.id) || params.get('nest_login') !== expected.id ||
      [...params.keys()].sort().join('|') !== 'access_token|expires_in|nest_login|refresh_token' ||
      !/^[1-9]\d{0,8}$/.test(params.get('expires_in'))) throw failure();
  const accessToken = params.get('access_token'), refreshToken = params.get('refresh_token');
  if (![accessToken, refreshToken].every(t => t && t.length <= 32768 && !/\s/.test(t))) throw failure();
  return {accessToken, refreshToken, expiresIn:Number(params.get('expires_in'))};
}

function begin(register) {
  if (!allowed()) throw failure();
  const id = crypto.randomUUID().replaceAll('-', '');
  sessionStorage.setItem(pending, JSON.stringify({id,at:Date.now()}));
  const target = new URL(auth.loginUrl(root + '?nest_login=' + id));
  if (target.origin !== hub || target.pathname !== '/idp/' + tenant + '/login') throw failure();
  if (register) target.pathname = '/idp/' + tenant + '/signup';
  target.searchParams.set('environment','__NEST_ENV__');
  location.assign(target.href);
}

const vault = new Map();
const auth = createCloudgateAuth({
  idpBaseUrl:hub, idpApiUrl:idpApi, gatewayUrl:gateway, tenancyName:tenant,
  allowTenantOverride:false, requireLogin:false,
  storage:{getItem:k=>vault.get(k) ?? null, setItem:(k,v)=>vault.set(k,v), removeItem:k=>vault.delete(k)},
  fetch:async (url, options) => {
    if (!allowed() || options.method !== 'POST' || ![idp+'Refresh',idp+'Logout'].includes(url)) throw failure();
    return fetch(url,{...options,credentials:'omit',redirect:'error',referrerPolicy:'no-referrer',cache:'no-store'});
  },
});

let invalidReturn = false;
try {
  const tokens = callback();
  if (tokens) auth.setSession(tokens);
} catch {
  vault.clear();
  invalidReturn = true;
}

// Deliberately attach the SDK header explicitly: the SDK's generic auth
// option can replay a POST on 401. Only a pre-request refresh is permitted.
const client = createCloudgateClient({
  baseUrl:proxy, environment:'__NEST_ENV__', basePath:project, timeoutMs:25000, headers:()=>auth.authHeader(),
  fetch:async (url, options) => {
    const prefix = proxy + '/__NEST_ENV__/' + project + '/';
    if (!allowed() || !options.headers.Authorization ||
        !(options.method === 'GET' && url === prefix+'state' ||
          options.method === 'POST' && [prefix+'household',prefix+'save'].includes(url))) throw failure();
    return fetch(url,{...options,credentials:'omit',redirect:'error',cache:'no-store',referrerPolicy:'no-referrer'});
  },
});

function unpack(value) {
  for (let i=0;i<8;i++) {
    if (typeof value === 'string') { value=JSON.parse(value); continue; }
    if (Array.isArray(value) && value.length === 1) { value=value[0]; continue; }
    if (!value || typeof value !== 'object') break;
    if (typeof value.ok === 'boolean') return value;
    if (value.success === false) break;
    const keys = ['Data','data','Result','result'].filter(k=>Object.hasOwn(value,k));
    if (keys.length !== 1) break;
    value=value[keys[0]];
  }
  throw failure('unavailable');
}

export function openClient(onEnd) {
  let timer, disposed = false, subject, until, push;
  function valid() {
    return !disposed && allowed() && auth.isAuthenticated() && auth.getUser().id === subject;
  }
  function endIfExpired() {
    if (!disposed && Date.now() >= until) onEnd('expired');
  }
  function restore(event) { if (event.persisted && subject) onEnd('navigation'); }
  function watch() {
    if (!valid()) throw failure();
    until = auth.getUser().claims.exp * 1000;
    clearTimeout(timer);
    timer = setTimeout(endIfExpired, Math.max(0,until-Date.now()));
  }
  async function request(path,body) {
    if (!valid()) { endIfExpired(); throw failure(); }
    const token = await auth.ensureAccessToken();
    if (!token || !valid()) throw failure();
    watch();
    let reply;
    try {
      reply = await (body === undefined ? client.get(path) : client.post(path,body));
    } catch(error) {
      const code = ({400:'invalid',401:'session',403:'denied',404:'missing',409:'conflict',
        413:'limit',429:'rate'})[error.status] || 'unavailable';
      throw failure(code);
    }
    if (!valid()) { endIfExpired(); throw failure(); }
    return safeData(unpack(reply));
  }
  function safeData(data) {
    const raw = JSON.stringify(data);
    if ([...vault.values()].some(v=>v.length>12 && raw.includes(v)) ||
        /"(?:access_?token|refresh_?token|authorization|id_?token|cookie)"\s*:/i.test(raw)) throw failure();
    return data;
  }
  async function notification(action, subscription) {
    if (!['status','register','unregister'].includes(action)) throw failure();
    const body = {platform:'web',appId:new URL(origin).hostname};
    if (action !== 'status') {
      const {endpoint,keys:{auth:secret,p256dh}} = subscription.toJSON();
      body.subscription = {endpoint,keys:{auth:secret,p256dh}};
    }
    return notificationPost('push/'+action,body);
  }
  async function notificationPost(action, fields, inScope=()=>true) {
    if (!valid() || !inScope() || !await auth.ensureAccessToken() || !valid() || !inScope()) throw failure();
    watch();
    const body = {...fields,environment:'__NEST_ENV__'};
    const headers = {...auth.authHeader(),'Content-Type':'application/json'};
    if (!headers.Authorization) throw failure();
    const response = await fetch(idp+'notifications/'+action, {
      method:'POST',headers,body:JSON.stringify(body),credentials:'omit',
      redirect:'error',referrerPolicy:'no-referrer',cache:'no-store',signal:AbortSignal.timeout(10000),
    });
    if (!valid() || !inScope() || response.status === 401) throw failure();
    if (!response.ok) throw failure(response.status === 403 ? 'denied' : 'unavailable');
    const json = await response.json();
    if (!valid() || !inScope()) throw failure();
    if (json?.success === false) throw failure('unavailable');
    return json?.result ?? json;
  }
  addEventListener('pageshow',restore);
  return {
    async init() {
      if (invalidReturn) { invalidReturn=false; throw failure('return_failed'); }
      const user = auth.getUser();
      if (!user) { vault.clear(); return {signedIn:false}; }
      if (!/^[1-9]\d*$/.test(user.id)) throw failure();
      subject=user.id;
      watch();
      push = createPush(notification, valid, JSON.stringify([tenant,origin,'__NEST_ENV__',subject]));
      // A blocked push API must not prevent opening the planner.
      await push.reconcile().catch(()=>{});
      return {signedIn:true};
    },
    login:()=>begin(false), signup:()=>begin(true),
    get:path=>request(path), post:request,
    async alert(op,input,inScope) {
      if (op==='alertCount') return notificationPost('unread-count',{},inScope);
      if (op==='alertRead') return notificationPost('read',{id:input.id},inScope);
      if (op==='alerts') return safeData(await notificationPost('list',{skip:input.skip,take:20},inScope));
      throw failure('invalid');
    },
    badge:count=>push.badge(count),
    pushOffer:()=>push.offer(),
    pushStatus:()=>push.status(), pushEnable:()=>push.enable(), pushDisable:()=>push.disable(),
    async logout() {
      // Always revoke the app session, even if browser cleanup failed.
      await push?.logout().catch(()=>{});
      clearTimeout(timer);
      subject = null;
      if (!await auth.logout({redirectToLogin:false})) throw failure('unavailable');
    },
    dispose() {
      disposed = true;
      clearTimeout(timer);
      removeEventListener('pageshow',restore);
      vault.clear();
    }
  };
}
