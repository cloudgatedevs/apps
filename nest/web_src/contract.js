// Only approved household and account operations cross the Flutter bridge.
// Workflows authorize planner writes. Cloudgate scopes alerts to the IdP actor.
import {origin,root,allowed,openClient} from './idp.js';

export function install(readLegacy) {
  'use strict';
  const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
  const errors = new Set(['invalid', 'limit', 'not_found', 'not_member', 'already_member',
    'owner_only', 'owner_required', 'profile_locked', 'conflict', 'duplicate']);
  const failure = error => ({ok: false, error});
  const record = v => !!v && typeof v === 'object' && !Array.isArray(v);
  const exact = (v, ...keys) => record(v) && Object.keys(v).length === keys.length &&
    keys.every(k => Object.hasOwn(v, k));
  const matches = (value, pattern) => typeof value === 'string' && pattern.test(value);
  const validPlan = p => exact(p, 'people', 'events', 'lists', 'pending', 'decks', 'notes', 'read', 'source') &&
    typeof p.read === 'boolean' && typeof p.source === 'string' &&
    ['people', 'events', 'lists', 'pending', 'decks', 'notes'].every(k => Array.isArray(p[k])) &&
    p.people.length > 0;
  let client, current, household, inbox, checked = false, active = false, guest = false, needsRead = false;
  function clear() {
    const previous = client;
    client = current = household = inbox = null;
    checked = active = guest = needsRead = false;
    previous?.dispose();
  }
  function start() {
    const bound = client = openClient(reason => {
      if (bound !== client) return;
      // An in-flight response will signal "session" to NestStore. At timer
      // expiry or BFCache restore we have no Flutter-side timer callback.
      const discard = !current || reason === 'expired' || reason === 'navigation';
      clear();
      if (discard && self === top && location.origin === origin) {
        // The Flutter listener removes private routes and never re-opens a
        // session automatically. Keep the old fallback for pre-listener loads.
        if (typeof globalThis.nestSessionEnded === 'function') {
          try { globalThis.nestSessionEnded(); return; } catch {}
        }
        location.replace(root);
      }
    });
  }

  function permitted(op, body) {
    if (op === 'save') return household && exact(body, 'householdId', 'version', 'plan') &&
      body.householdId === household.id && body.version === household.version && validPlan(body.plan);
    if (op !== 'household' || !checked) return false;
    switch (body.action) {
      case 'create':
        return !household && exact(body, 'action', 'name', 'plan') &&
          typeof body.name === 'string' && body.name.trim() &&
          [...body.name.trim()].length <= 60 && validPlan(body.plan);
      case 'join':
        return !household && exact(body, 'action', 'inviteCode') && matches(body.inviteCode, /^[0-9a-f]{16}$/);
      case 'inspect':
      case 'redeem':
        return !household && exact(body, 'action', 'inviteToken') && matches(body.inviteToken, /^[0-9a-f]{48}$/);
      case 'issue':
        return household?.owner && exact(body, 'action', 'householdId', 'profileId') &&
          body.householdId === household.id && typeof body.profileId === 'string' &&
          body.profileId.length > 0 && body.profileId.trim() === body.profileId &&
          [...body.profileId].length <= 64;
      case 'rotate':
      case 'revoke':
      case 'cancel':
      case 'leave':
        return household && household.owner === (body.action !== 'leave') &&
          exact(body, 'action', 'householdId') && body.householdId === household.id;
      default: return false;
    }
  }

  function workflow(op, input, data) {
    if (exact(data, 'ok', 'error') && data.ok === false && errors.has(data.error)) {
      if (data.error === 'not_member') household = inbox = null;
      return failure(data.error);
    }
    if (data?.ok !== true) return null;
    if (input.action === 'inspect') {
      const inv = data.invitation;
      return exact(data, 'ok', 'invitation') && exact(inv, 'family', 'profile') &&
        typeof inv.family === 'string' && typeof inv.profile === 'string' ? data : null;
    }
    const issue = input.action === 'issue';
    if (issue ? !exact(data, 'ok', 'household', 'inviteToken') ||
      !matches(data.inviteToken, /^[0-9a-f]{48}$/) : !exact(data, 'ok', 'household')) return null;
    const h = data.household;
    if (h === null && (op === 'state' || input.action === 'leave')) {
      checked = true;
      household = inbox = null;
      return data;
    }
    if (!record(h) || !matches(h.householdId, uuid) || !matches(h.actorKey, /^[a-f0-9]{64}$/) ||
        !Number.isSafeInteger(h.version) || h.version < 1 || typeof h.owner !== 'boolean' ||
        typeof h.name !== 'string' || !Number.isSafeInteger(h.memberCount) || h.memberCount < 1 ||
        !validPlan(h.plan) || (issue && !h.owner) || input.action === 'leave' ||
        (household && (h.householdId !== household.id || h.actorKey !== household.actor ||
          h.owner !== household.owner || h.version < household.version ||
          (op === 'save' && h.version <= household.version)))) return null;
    // The SQL workflow commits before reading the response. A second writer
    // might already have advanced the plan. Never claim success or replay the
    // save. Require a fresh state read on the original, verified binding.
    if (op === 'save' && h.version > household.version + 1) {
      household.version = h.version;
      needsRead = true;
      return failure('review_latest');
    }
    checked = true;
    inbox ??= {ids:new Set(),count:0,reading:false};
    household = {id: h.householdId, actor: h.actorKey, owner: h.owner, version: h.version};
    const keys = ['householdId', 'memberCount', 'actorKey', 'name', 'owner', 'profileId',
      'actorNames', 'boundProfileIds', 'version', 'plan'];
    if (h.owner) keys.push('inviteCode', 'pendingProfileId', 'pendingExpiresAt');
    return {ok: true, household: Object.fromEntries(keys.map(key => [key, h[key]])),
      ...(issue ? {inviteToken: data.inviteToken} : {})};
  }

  const count = n => Number.isInteger(n) && n>=0 && n<=2147483647;
  function utc(s) {
    if (!matches(s,/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,7})?Z$/)) return false;
    // Preserve .NET's fractional digits without relying on browser parsing of sub-milliseconds.
    const seconds=s.slice(0,19), date=new Date(seconds+'Z');
    return Number.isFinite(date.getTime()) && date.toISOString().slice(0,19)===seconds;
  }
  const text = (s,n) => typeof s==='string' && s.trim() && s.length<=n && !/[\u0000\ud800-\udfff]/u.test(s);
  function alertPage(data) {
    if (!count(data?.totalCount) || !Array.isArray(data.items) || data.items.length>20) return;
    const items=[], ids=new Set();
    for (const row of data.items) {
      if (!record(row)) return;
      const {id,title,body,style,creationTime,readAtUtc=null}=row;
      if (!matches(id,uuid) || id==='00000000-0000-0000-0000-000000000000' || ids.has(id) ||
          !text(title,160) || !text(body,4000) || !['info','success','warning','danger'].includes(style) ||
          !utc(creationTime) || (readAtUtc!==null && !utc(readAtUtc)) ||
          ('isRead' in row && row.isRead!==(readAtUtc!==null))) return;
      ids.add(id);
      // Never forward action URLs, labels, sender data or other API fields.
      items.push({id,title,body,style,creationTime,readAtUtc});
    }
    return {ok:true,totalCount:data.totalCount,items};
  }

  // These requests must not hold the planner mutation lock. Only a successful
  // page in this signed-in household authorizes a subsequent acknowledgement.
  async function alerts(op,input) {
    if (!active || !client) return failure('session');
    if (!checked || !inbox || !household) return failure('denied');
    if (needsRead) return failure('review_latest');
    const bound=client, scope=inbox, read=op==='alertRead', counting=op==='alertCount';
    const inScope=()=>active && bound===client && scope===inbox;
    if (read && (!exact(input,'id') || !scope.ids.has(input.id))) return failure('invalid');
    if (counting && !exact(input)) return failure('invalid');
    if (op==='alerts' && (!exact(input,'skip') || !count(input.skip))) return failure('invalid');
    if (read && scope.reading) return failure('conflict');
    if (read) scope.reading=true;
    const sequence=(read || counting) ? ++scope.count : 0;
    try {
      const data=await bound.alert(op,input,inScope);
      if (!inScope()) return failure('session');
      if (!allowed()) { clear(); return failure('session'); }
      if (needsRead) return failure('review_latest');
      if (read) return data?.read===true ? {ok:true,read:true} : failure('unavailable');
      if (counting) {
        if (scope.count!==sequence || scope.reading) return failure('conflict');
        if (!count(data?.unreadCount)) return failure('unavailable');
        try { Promise.resolve(bound.badge(data.unreadCount)).catch(()=>{}); } catch {}
        return {ok:true,unreadCount:data.unreadCount};
      }
      const page=alertPage(data);
      if (!page) return failure('unavailable');
      for (const item of page.items) scope.ids.add(item.id);
      return page;
    } catch (error) {
      if (!inScope()) return failure('session');
      if (error?.code==='session' || !allowed()) {
        clear();
        return failure('session');
      }
      return failure(error?.code==='denied' ? 'denied' : 'unavailable');
    } finally {
      if (read) { scope.reading=false; scope.count++; }
    }
  }

  async function run(op, raw) {
    if (!allowed()) {
      const reason = active ? 'session' : 'denied';
      clear();
      return failure(reason);
    }
    if (typeof raw !== 'string' || raw.length > 550000) return failure('invalid');
    let input;
    try {
      // JSON can escape an unpaired UTF-16 surrogate even though the
      // workflow cannot encode it as UTF-8. Keep valid pairs intact.
      input = JSON.parse(raw, (key,value) => {
        if (typeof value === 'string' && /[\u0000\ud800-\udfff]/u.test(value)) throw Error();
        return value;
      });
    } catch { return failure('invalid'); }
    if (!record(input) || JSON.stringify(input) !== raw) return failure('invalid');
    if (['alertCount','alerts','alertRead'].includes(op)) return alerts(op,input);
    if (!['household', 'save'].includes(op) && raw !== '{}') return failure('invalid');
    const device = ['pushOffer','pushStatus','pushEnable','pushDisable'].includes(op);
    const ending = op === 'logout';
    const starting = op === 'login' || op === 'signup';
    if (current && !ending) return failure('conflict');
    if (op === 'init') {
      if (active) return failure('invalid');
      clear();
      start();
    } else if (starting) {
      if (!guest || active || !client) return failure('denied');
    } else {
      if (!active || !client) return failure('session');
      if (!ending && op !== 'state' && needsRead) return failure('review_latest');
      if (device && (!checked || !household)) return failure('denied');
      if (!ending && !device && op !== 'state' && !permitted(op, input)) return failure('invalid');
    }

    // Logout can supersede an outstanding read. A stale response must never
    // update the new session, even when both sessions belong to one account.
    const bound = client;
    const job = current = {};
    const valid = () => {
      if (current !== job || bound !== client) return false;
      if (allowed()) return true;
      clear();
      return false;
    };
    try {
      if (op === 'init') {
        const status = await bound.init();
        if (!valid()) return failure('session');
        if (typeof status?.signedIn !== 'boolean') throw Error();
        active = status.signedIn;
        guest = !active;
        return {ok: true, signedIn: active};
      }
      if (starting) {
        if (op === 'signup') await bound.signup();
        else await bound.login();
        if (!valid()) return failure('session');
        clear();
        return {ok: true};
      }
      if (ending) {
        active = checked = needsRead = false;
        household = inbox = null;
        await bound.logout();
        if (!valid()) return failure('session');
        // Allow the welcome screen to start a new sign-in after local logout.
        guest = true;
        return {ok: true};
      }
      if (device) {
        const state = await bound[op]();
        if (!valid()) return failure('session');
        return {ok:true,...state};
      }
      const data = op === 'state' ? await bound.get('state')
        : op === 'household' ? await bound.post('household', input)
        : await bound.post('save', input);
      if (!valid()) return failure('session');
      const result = workflow(op, input, data);
      if (!result) {
        // Only the first authenticated state read can negotiate compatibility.
        // Never downgrade an active household, accept a partial binding or
        // retry an uncertain save against an older workflow.
        if (op === 'state' && !checked && !household) {
          needsRead = true;
          if (data?.ok === true && exact(data,'ok','household')) {
            const h = data.household;
            if ((exact(h,'name','owner','inviteCode','version','plan') ||
                 exact(h,'name','owner','version','plan')) &&
                typeof h.name === 'string' && typeof h.owner === 'boolean' &&
                Number.isSafeInteger(h.version) && h.version > 0 &&
                record(h.plan) && Array.isArray(h.plan.people) && h.plan.people.length &&
                Array.isArray(h.plan.events)) {
              return readLegacy?.(h.name, h.plan) ?? failure('workflow_version');
            }
          }
          return failure('planner_response');
        }
        clear();
        return failure('session');
      }
      if (op === 'state' && result.ok) needsRead = false;
      if (result.error === 'conflict' || result.error === 'already_member') needsRead = true;
      return result;
    } catch (error) {
      if (!valid()) return failure('session');
      const code = error?.code;
      if (device && code !== 'session') {
        return failure(['denied','unavailable','push_blocked','push_cancelled','push_cleanup'].includes(code)
          ? code : 'push_failed');
      }
      if (op === 'init' && code === 'return_failed') {
        clear();
        return failure(code);
      }
      if (op === 'state' && !checked && !household &&
          (code === 'denied' || code === 'missing')) {
        needsRead = true;
        return failure(code);
      }
      if (ending || code === 'session' || code === 'denied' || code === 'missing') {
        clear();
        return failure('session');
      }
      if ((op === 'save' || (op === 'household' && input.action !== 'inspect')) &&
          !['invalid','limit','rate'].includes(code)) needsRead = true;
      return failure(['invalid', 'conflict', 'limit', 'rate'].includes(code) ? code : 'unavailable');
    } finally {
      if (current === job) current = null;
    }
  }

  globalThis.nestCall = async (operation, raw) => {
    try { return JSON.stringify(await run(operation, raw)); }
    catch { clear(); return '{"ok":false,"error":"session"}'; }
  };
}
