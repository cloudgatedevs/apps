// Browser-only state. The Flutter bridge never sees a subscription or a key.
const marker = 'nest.push.v1';
const scope = '/nest-alerts/';
const worker = '/nest-push.js';
const fail = code => Object.assign(new Error('Browser alerts unavailable'), {code});

function decodeKey(value) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9_-]{87}$/.test(value)) throw fail('push_failed');
  const bytes = Uint8Array.from(atob(value.replace(/-/g,'+').replace(/_/g,'/')), c=>c.charCodeAt(0));
  if (bytes.length !== 65 || bytes[0] !== 4) throw fail('push_failed');
  return bytes;
}

function matches(sub, key) {
  const old = sub?.options?.applicationServerKey;
  return key && old && old.byteLength === key.length && new Uint8Array(old).every((b,i)=>b === key[i]);
}

// A dedicated scope never replaces the app's root worker or handles page requests.
async function existing() {
  const reg = await navigator.serviceWorker.getRegistration(scope);
  if (!reg || reg.scope !== location.origin + scope) return null;
  if ([reg.active,reg.installing,reg.waiting].some(w=>w && w.scriptURL !== location.origin + worker))
    throw fail('push_failed');
  return reg;
}

async function ready() {
  const reg = await existing() ?? await navigator.serviceWorker.register(worker,{scope});
  if (reg.active?.state === 'activated') return reg;
  const installing = reg.installing ?? reg.waiting ?? reg.active;
  if (!installing) throw fail('push_failed');
  await new Promise((resolve,reject)=>{
    const timer=setTimeout(()=>finish(false),15000);
    function finish(ok) {
      clearTimeout(timer);
      installing.removeEventListener('statechange',check);
      if (ok) resolve(); else reject(fail('push_failed'));
    }
    function check() {
      if (installing.state === 'activated') finish(true);
      if (installing.state === 'redundant') finish(false);
    }
    installing.addEventListener('statechange',check);
    check();
  });
  return reg;
}

export function createPush(request, valid, identity) {
  const supported = globalThis.isSecureContext && !!globalThis.navigator?.serviceWorker &&
    !!globalThis.Notification && !!globalThis.PushManager;
  const check = () => { if (!valid()) throw fail('session'); };
  // Only retain an opaque account marker and registration time. No bearer,
  // subscription endpoint or key is persisted by Nest.
  async function owner() {
    const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(identity));
    return Array.from(new Uint8Array(hash),b=>b.toString(16).padStart(2,'0')).join('');
  }
  let queue = Promise.resolve();
  function exclusive(task) {
    if (navigator.locks) return navigator.locks.request(marker,task);
    const result = queue.then(task);
    queue = result.catch(()=>{});
    return result;
  }
  let key;
  async function status() {
    key = null;
    const result = await request('status');
    if (typeof result?.configured !== 'boolean') throw fail('push_failed');
    if (result.configured) key = decodeKey(result.publicKey);
    const state = {configured:!!key,supported:!!supported,enabled:false,subscribed:false,
      permission:supported ? Notification.permission : 'unsupported'};
    if (supported) {
      const reg = await existing();
      const sub = await reg?.pushManager?.getSubscription();
      state.subscribed = !!sub;
      if (sub && state.permission === 'granted' && matches(sub,key)) {
        const [account, at] = (localStorage.getItem(marker) || '').split(':');
        state.enabled = account === await owner() && Date.now()-Number(at) < 90*86400000;
      }
    }
    check();
    return state;
  }
  async function remove(sub, remote) {
    localStorage.removeItem(marker);
    if (!sub) return;
    // Even if the service is offline, stop local delivery. Never submit
    // another account's subscription under the current session.
    const sent = remote ? request('unregister',sub).then(r=>r?.unregistered === true,()=>false) : true;
    if (!await sub.unsubscribe() && await (await existing())?.pushManager.getSubscription())
      throw fail('push_cleanup');
    if (!await sent) throw fail('push_cleanup');
  }
  async function enable() {
    check();
    if (!supported || !key || navigator.userActivation?.isActive === false) throw fail('push_failed');
    // Ask while still in the button event, before any await or worker install.
    const permission = Notification.permission === 'default'
      ? await Notification.requestPermission() : Notification.permission;
    if (permission !== 'granted') throw fail(permission === 'denied' ? 'push_blocked' : 'push_cancelled');
    return exclusive(async()=>{
      check();
      const account = await owner();
      const reg = await ready();
      let sub = await reg.pushManager.getSubscription();
      const mine = localStorage.getItem(marker)?.startsWith(account+':');
      check();
      if (sub && (!mine || !matches(sub,key))) {
        await remove(sub,mine);
        sub = null;
      }
      check();
      const created = !sub;
      sub ??= await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:key});
      try {
        check();
        if ((await request('register',sub))?.registered !== true) throw fail('push_failed');
        check();
        localStorage.setItem(marker, account+':'+Date.now());
      } catch (error) {
        if (created) await remove(sub,valid());
        throw error;
      }
      return {configured:true,supported:true,enabled:true,subscribed:true,permission};
    });
  }
  async function cleanup(reason) {
    if (!supported) return;
    return exclusive(async()=>{
      const stored = localStorage.getItem(marker);
      const mine = stored?.startsWith(await owner()+':');
      if ((reason === 'init' && mine) || (reason === 'logout' && !mine)) return;
      const reg = await existing();
      const sub = await reg?.pushManager?.getSubscription();
      check();
      if (reason === 'disable' || stored || sub) await remove(sub,mine);
    });
  }
  // A redirect usually consumes user activation. In that case return a
  // one-time offer and let the planner's explicit tap call enable() instead.
  async function offer() {
    const skip = {offer:false};
    if (!supported || Notification.permission === 'denied') return skip;
    const seen = marker+'.offer.'+await owner();
    if (localStorage.getItem(seen)) return skip;
    const state = await status();
    if (!state.configured || state.enabled || state.permission === 'denied') return skip;
    return exclusive(async()=>{
      check();
      if (localStorage.getItem(seen)) return skip;
      localStorage.setItem(seen,'1');
      return {offer:true,...state};
    }).then(async result=>{
      if (!result.offer || result.permission !== 'default' ||
          navigator.userActivation?.isActive !== true) return result;
      try {
        await enable();
        return skip;
      } catch (error) {
        // Respect a refusal or dismissal. A browser that refused the call
        // without showing a prompt can still accept a direct button tap.
        if (error?.code === 'push_cancelled' || Notification.permission === 'denied') return skip;
        if (error?.code === 'session') throw error;
        return result;
      }
    });
  }
  return {
    status, enable, offer,
    async disable() {
      await cleanup('disable');
      return {configured:!!key,supported:!!supported,enabled:false,subscribed:false,
        permission:supported ? Notification.permission : 'unsupported'};
    },
    reconcile:()=>cleanup('init'),
    logout:()=>cleanup('logout'),
  };
}
