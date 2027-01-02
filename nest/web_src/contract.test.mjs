import {test} from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {join, resolve} from 'node:path';
import {sdk, sdkName, sdkEntry, build} from '../tool/deps.mjs';
import {sample,directSample} from '../tool/fiction.mjs';
import {bridgeOptions} from '../tool/config.mjs';

const target=process.env.NEST_TEST_TARGET;
const config=target?directSample(target):sample;
const env=target||'sbx';

const result = await build({
  ...bridgeOptions(config),
  tsconfigRaw:{compilerOptions:{alwaysStrict:true}},
  entryPoints:[fileURLToPath(new URL('./bridge.js', import.meta.url))],
  alias:{[sdkName]:sdkEntry},
  bundle:true, minify:true, format:'iife', platform:'browser', write:false, metafile:true,
});
const script = new vm.Script(result.outputFiles[0].text);
const origin = config.origin;
const root = origin + '/';
const home = '11111111-1111-1111-1111-111111111111';
const invite = 'd'.repeat(48);
const initial = () => ({
  people: [{id:'alex', name:'Alex', role:'Parent', color:'#7041ef'},
    {id:'leo', name:'Leo', role:'Child', color:'#008888'}],
  events:[], lists:[], decks:[], pending:[], notes:[], source:'', read:true,
});
const household = (owner, plan, version) => ({
  ok:true, household: {householdId:home, name:'Fiction family', memberCount:2, plan, version, owner,
    actorKey:(owner ? 'a' : 'b').repeat(64), profileId:owner ? 'alex' : 'leo',
    inviteCode:owner ? 'c'.repeat(16) : null},
});

const idp = target?'https://api.cloudgate.dev/api/idp/fictional/':'https://fictional.api.cloudgate.dev/api/idp/fictional/';
const gateway = target ? 'https://fictional.api.cloudgate.dev/'+(env==='prod'?'prod/api/family-prod/':'sbx/api/family/')
  : 'https://fictional.api.cloudgate.dev/api/app-proxy/fictional/00000000-0000-4000-8000-000000000001/sbx/nest-2/';
const pending = 'nest.'+env+'.login';
const marker = 'a'.repeat(32);
const clock = 5000000;
const fake = (sub='101', lifetime=600) => 'fiction.' + Buffer.from(JSON.stringify({
  sub,exp:clock/1000+lifetime,name:'Fictional'
})).toString('base64url') + '.unsigned';
const refresh='fictional-refresh-only';
const callback = (token=fake()) => root+'?'+new URLSearchParams({
  nest_login:marker,access_token:token,refresh_token:refresh,expires_in:'600',
});

// A new VM is a new document. Only the non-credential, single-use login
// correlation crosses navigations. No route can reach the network.
function windowFixture(handle, options={}) {
  const token = options.token || fake(options.sub);
  const assigned=[],replaced=[],calls=[],timers=new Map(),events={},storage=options.storage??new Map();
  if (!options.storage && !options.guest)
    storage.set(pending,JSON.stringify({id:marker,at:options.at??clock}));
  const location = {origin,href:options.href??(options.guest?root:callback(token)),
    assign:value=>assigned.push(value),replace:value=>replaced.push(value)};
  let now=clock,next=0;
  const context={
    URL, URLSearchParams, TextEncoder, Headers, AbortController, AbortSignal, atob, location, isSecureContext:options.secure??true,
    self:1,top:options.framed?2:1,Date:class extends Date { static now(){return now;} },
    history:{replaceState(_,__,path){assert.equal(path,'/');location.href=root;}},
    sessionStorage:{getItem:k=>storage.get(k),setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)},
    crypto:{randomUUID:()=> 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',subtle:crypto.subtle},
    ...options.browser,
    addEventListener:(name,fn)=>events[name]=fn,
    removeEventListener:(name,fn)=>{if(events[name]===fn)delete events[name];},
    document:{baseURI:options.base??root,addEventListener(){},removeEventListener(){}},
    setTimeout(fn,delay){timers.set(++next,{fn,delay});return next;},
    clearTimeout(id){timers.delete(id);},
    async fetch(url,args) {
      const op = url===idp+'Logout'?'logout':url===idp+'Refresh'?'refresh':
        url.startsWith(idp+'notifications/')?url.slice(idp.length):url.slice(gateway.length);
      calls.push({op,args,url});
      const body=args.body?JSON.parse(args.body):null;
      const answer=await handle(op,body,token);
      const status=answer.status??200;
      return {status,ok:status>=200&&status<300,url,redirected:false,
        json:async()=>structuredClone(answer.data),text:async()=>JSON.stringify(answer.data??null)};
    },
  };
  context.window=context;
  if(options.sessionEnded)context.nestSessionEnded=options.sessionEnded;
  script.runInNewContext(context);
  return {assigned,replaced,calls,location,events,storage,
    tick(ms){now+=ms;},
    fireExpiry(){
      const entry=[...timers.values()].find(t=>t.delay===600000);
      assert.ok(entry);now+=entry.delay;entry.fn();
    },
    async call(op,body={}){
      const raw=await context.nestCall(op,typeof body==='string'?body:JSON.stringify(body));
      for(const secret of [token,refresh,'private-error'])assert(!raw.includes(secret));
      return JSON.parse(raw);
    },
    check(){
      for(const [k,v] of storage) {assert.equal(k,pending);assert(!v.includes(token)&&!v.includes(refresh));}
      for(const {op,args,url} of calls) {
        assert.equal(args.credentials,'omit');
        assert.equal(args.redirect,'error');
        assert.equal(args.referrerPolicy,'no-referrer');
        assert.equal(args.cache,'no-store');
        assert.equal(args.method,op==='state'?'GET':'POST');
        if (op==='logout'||op==='refresh') {
          assert.equal(url,idp+(op==='logout'?'Logout':'Refresh'));
          assert.equal(args.headers.Authorization,undefined);
          assert.equal(JSON.parse(args.body).refreshToken,refresh);
        } else if (op.startsWith('notifications/')) {
          assert(['push/status','push/register','push/unregister','unread-count','list','read']
            .map(k=>'notifications/'+k).includes(op));
          assert.equal(url,idp+op);
          assert.equal(args.headers.Authorization,'Bearer '+(options.rotated??token));
          assert.equal(args.headers['Content-Type'],'application/json');
          assert.equal(args.headers['X-Api-Key'],undefined);
          assert(!args.body.includes(token) && !args.body.includes(refresh));
        } else {
          assert(['state','household','save'].includes(op));
          assert.equal(url,gateway+op);
          assert.equal(args.headers.Authorization,'Bearer '+(options.rotated??token));
          assert.equal(args.headers['X-Api-Key'],undefined);
          if (op==='state') assert.equal(args.body,undefined);
          else {
            assert.equal(args.headers['Content-Type'],'application/json');
            assert(!/"(?:userId|actor|uid|tenant|gateway|idpUserId)":/.test(args.body));
            assert(!args.body.includes(token)&&!args.body.includes(refresh));
          }
        }
      }
    },
  };
}

test('ordinary SDK is bundled without the retired session service',()=>{
  const sources=Object.entries(Object.values(result.metafile.outputs)[0].inputs)
    .filter(([,v])=>v.bytesInOutput).map(([file])=>resolve(file));
  assert(sources.includes(sdkEntry)&&sources.includes(join(sdk,'src/auth.js')));
  assert(!sources.includes(join(sdk,'src/browser.js')));
  assert.equal(result.warnings.length,0);
  const js=result.outputFiles[0].text;
  assert.doesNotMatch(js,/\/secure-app\/|cg_app_state|X-Cloudgate-App|indexedDB/i);
  assert(js.includes('nestPick')&&js.includes('nestTakeProfilePhoto'));
});

for (const op of ['login','signup']) test(op+' uses a fixed '+env+' Hub and a one-time same-tab return',async()=>{
  const first=windowFixture(null,{guest:true,href:root+'#/'});
  assert.equal((await first.call(op)).ok,false);
  assert.deepEqual(await first.call('init'),{ok:true,signedIn:false});
  assert.equal((await first.call('state')).error,'session');
  assert.deepEqual(await first.call(op),{ok:true});
  assert.equal(first.assigned.length,1);
  const target=new URL(first.assigned[0]);
  assert.equal(target.origin,'https://hub.cloudgate.dev');
  assert.equal(target.pathname,'/idp/fictional/'+op);
  assert.deepEqual(Object.fromEntries(target.searchParams),{environment:env,returnUrl:root+'?nest_login='+marker});
  first.check();
  const next=windowFixture(null,{storage:first.storage});
  assert.equal(next.location.href,root);
  assert.equal(next.storage.size,0);
  assert.deepEqual(await next.call('init'),{ok:true,signedIn:true});
  const replay=windowFixture(null,{storage:next.storage});
  assert.equal((await replay.call('init')).ok,false);
  const reload=windowFixture(null,{href:root,storage:next.storage});
  assert.deepEqual(await reload.call('init'),{ok:true,signedIn:false});
  assert.equal(next.calls.length,0);
});

test('malformed, foreign, replayed or stale returns cannot start a session', async()=>{
  for(const options of [
    {href:root+'?x=1'},{href:root+'?cg_app_state=x'},{href:root+'#other'},{href:root+'index.html'},
    {href:root+'?'},{href:'https://other.example/'},{framed:true},{secure:false},{base:'https://elsewhere.example/'},
    {href:callback()+'&tenant=other'},{href:callback()+'&access_token=x'},{href:callback()+'#/'},
    {href:callback().replace(marker,'b'.repeat(32))},{href:callback().replace('nest_login','other')},
    {href:callback().replace('refresh_token','redirect')},{href:callback('bad')},{href:callback(fake('101',-1))},
    {storage:new Map()},{storage:new Map([[env==='prod'?'nest.sbx.login':'nest.prod.login',JSON.stringify({id:marker,at:clock})]])},
    {at:clock-901000},{at:clock+1},{href:root+'#access_token=bad'}
  ]) {
    const w=windowFixture(null,options);
    assert.equal((await w.call('init')).ok,false);
    assert.equal((await w.call('state')).ok,false);
    assert.equal(w.calls.length,0);
    assert(!w.location.href.includes('access_token'));
  }
});

test('an interrupted callback has a distinct error and cannot fetch a household',async()=>{
  const w=windowFixture(null,{storage:new Map()});
  assert.deepEqual(await w.call('init'),{ok:false,error:'return_failed'});
  assert.equal((await w.call('state')).error,'session');
  assert.equal(w.calls.length,0);
});

test('first state errors are distinct, cannot write, and allow a safe retry',async()=>{
  const old={name:'Test',owner:true,inviteCode:invite,version:2,plan:initial()};
  for (const [bad,error] of [
    [{status:401},'session'],[{status:403},'denied'],[{status:404},'missing'],
    [{data:{ok:true,household:old}},'workflow_version'],
    [{data:{ok:true,household:{...old,actorKey:'a'.repeat(64)}}},'planner_response'],
    [{data:{ok:true,household:{}}},'planner_response'],
  ]) {
    let count=0;
    const w=windowFixture(()=>++count===1 ? bad : {data:household(true,initial(),4)});
    assert.equal((await w.call('init')).signedIn,true);
    assert.deepEqual(await w.call('state'),{ok:false,error});
    assert.equal((await w.call('household',{action:'create',name:'Test',plan:initial()})).ok,false);
    assert.equal((await w.call('save',{householdId:home,version:2,plan:initial()})).ok,false);
    assert.equal(w.calls.length,1);
    assert.equal((await w.call('state')).ok,error!=='session');
    w.check();
  }
});

test('navigation still closes the planner before a protected call',async()=>{
  const w=windowFixture(null);
  assert.equal((await w.call('init')).signedIn,true);
  w.location.href=root+'?redirect=other';
  assert.equal((await w.call('state')).error,'session');
  w.location.href=root;
  assert.equal((await w.call('state')).error,'session');
  assert.equal(w.calls.length,0);
});

test('refresh is bound to the user, response wrappers are decoded, mutations never auto-replay',async()=>{
  for(const changed of [false,true]){
    const rotated=fake(changed?'102':'101',1200);
    const w=windowFixture(op=>{
      if(op==='refresh')return {data:{result:{accessToken:rotated,refreshToken:refresh,expiresIn:1200}}};
      if(op==='state')return {data:{data:[{Result:JSON.stringify(household(true,initial(),1))}]}};
      return {status:401};
    },{rotated});
    await w.call('init'); w.tick(580000);
    const state=await w.call('state');
    if(changed) {
      assert.equal(state.error,'session');
      assert.deepEqual(w.calls.map(c=>c.op),['refresh']);
    } else {
      assert.equal(state.household.name,'Fiction family');
      const save={householdId:home,version:1,plan:initial()};
      assert.equal((await w.call('save',save)).error,'session');
      assert.equal((await w.call('save',save)).error,'session');
      assert.deepEqual(w.calls.map(c=>c.op),['refresh','state','save']);
    }
    w.check();
  }
});

test('successful logout revokes through the SDK and requires explicit login',async()=>{
  const w=windowFixture(()=>({status:204}));
  await w.call('init');
  assert.deepEqual(await w.call('logout'),{ok:true});
  assert.equal((await w.call('state')).ok,false);
  assert.equal((await w.call('login')).ok,true);
  assert.deepEqual(w.calls.map(c=>c.op),['logout']); w.check();
});

test('two mock browsers create, join after review, refresh an assigned event, complete it and sign out', async () => {
  let version=0, plan=null, joined=false;
  function server(owner) {
    return (op,body) => {
      if (op === 'logout') return {data:{ok:true}};
      if (op === 'household') {
        if (body.action === 'create' && owner) {
          plan = body.plan;
          version++;
        } else if (body.action === 'issue' && owner && body.profileId === 'leo') {
          return {data:{...household(owner,plan,version), inviteToken:invite}};
        } else if (body.action === 'inspect' && !owner && body.inviteToken === invite) {
          return {data:{ok:true,invitation:{family:'Fiction family',profile:'Leo'}}};
        } else if (body.action === 'redeem' && !owner && body.inviteToken === invite) {
          joined = true;
          version++;
        } else return {status:403};
      }
      if (op === 'save') {
        if (body.version !== version) return {data:{ok:false,error:'conflict'}};
        plan = body.plan;
        version++;
      }
      return {data:plan && (owner || joined) ? household(owner,plan,version) : {ok:true,household:null}};
    };
  }
  const a = windowFixture(server(true)), b = windowFixture(server(false),{sub:'102'});
  for (const w of [a,b]) {
    assert.deepEqual(await w.call('init'),{ok:true,signedIn:true});
    assert.deepEqual(await w.call('state'),{ok:true,household:null});
  }
  assert.ok((await a.call('household',{action:'create',name:'Fiction family',plan:initial()})).household.owner);
  const issued = await a.call('household',{action:'issue',householdId:home,profileId:'leo'});
  const link = {inviteToken:issued.inviteToken};
  const preview = await b.call('household',{action:'inspect',...link});
  assert.deepEqual(preview.invitation,{family:'Fiction family',profile:'Leo'});
  assert.equal(joined,false);
  const member = (await b.call('household',{action:'redeem',...link})).household;
  assert.equal(member.profileId,'leo');
  assert.equal('inviteCode' in member,false);
  const snapshot = (await a.call('state')).household;
  const before = a.calls.length;
  for (const [op,request] of [
    ['preference',{householdId:home,profile:'leo'}], ['state',{userId:2}], ['assistant',{}], ['suggest',{}],
    ['household',{action:'cancel',householdId:home,userId:2}],
    ['save',{version:snapshot.version,householdId:home,plan:initial(),uid:2}],
    ['save',{version:snapshot.version,householdId:'00000000-0000-0000-0000-000000000002',plan:initial()}],
    ['save','{"version":2,"version":3}'],
  ]) assert.equal((await a.call(op,request)).ok,false);
  assert.equal(a.calls.length,before);
  snapshot.plan.events.push({id:'event-1',title:'Pack boots',day:'2028-02-29',time:'08:00',
    place:'School',kind:'task',who:'leo',done:false});
  const saved = await a.call('save',{householdId:home,version:snapshot.version,plan:snapshot.plan});
  assert.equal(saved.household.actorKey,snapshot.actorKey);
  assert.equal((await b.call('save',{householdId:home,version:member.version,plan:member.plan})).error,'conflict');
  const updated = (await b.call('state')).household;
  assert.equal(updated.plan.events[0].who,'leo');
  assert.equal(updated.plan.events[0].title,'Pack boots');
  updated.plan.events[0].done = true;
  const done = await b.call('save',{householdId:home,version:updated.version,plan:updated.plan});
  assert.equal(done.household.actorKey,member.actorKey);
  assert.equal((await a.call('state')).household.plan.events[0].done,true);
  assert.deepEqual(await b.call('logout'),{ok:true});
  assert.equal((await b.call('state')).error,'session');
  assert.equal((await a.call('state')).household.owner,true);
  a.check();
  b.check();
});

test('lost mutation replies block repeats until state succeeds, even during onboarding', async () => {
  for (const op of ['save','household']) {
    let committed = false, reads = 0, writes = 0;
    const w = windowFixture((path, body) => {
      if (path === 'state') {
        if (++reads === 2) return {status:503};
        if (op === 'household' && !committed) return {data:{ok:true,household:null}};
        return {data:household(true,initial(),committed ? 2 : 1)};
      }
      writes++;
      committed = true;
      throw Error('private-error');
    });
    await w.call('init');
    await w.call('state');
    const body = op === 'save' ? {version:1,householdId:home,plan:initial()} :
      {action:'create',name:'Fictional home',plan:initial()};
    assert.equal((await w.call(op,body)).error,'unavailable');
    assert.equal((await w.call(op,body)).error,'review_latest');
    assert.equal((await w.call('state')).error,'unavailable');
    assert.equal((await w.call(op,body)).error,'review_latest');
    assert.equal((await w.call('state')).household.version,2);
    assert.equal((await w.call(op,body)).error,'invalid');
    assert.equal(writes,1);
    w.check();
  }
});

test('a second writer after commit requires read-back before any new save', async () => {
  for (const mode of ['advanced', 'same', 'other-actor', 'other-home']) {
    let revision = 1;
    const w = windowFixture((op, body) => {
      if (op === 'save') revision = mode === 'same' ? 1 : 3;
      const data = household(true, initial(), revision);
      if (revision > 1 && mode === 'other-actor') data.household.actorKey = 'f'.repeat(64);
      if (revision > 1 && mode === 'other-home') data.household.householdId = home.replace('1','2');
      return {data};
    });
    await w.call('init');
    await w.call('state');
    const body = {householdId:home, version:1, plan:initial()};
    const result = await w.call('save', body);
    if (mode !== 'advanced') {
      assert.equal(result.error, 'session');
      assert.equal((await w.call('state')).error,'session');
      continue;
    }
    assert.deepEqual(result, {ok:false,error:'review_latest'});
    const before = w.calls.length;
    assert.equal((await w.call('save', {...body, version:3})).error, 'review_latest');
    assert.equal(w.calls.length, before);
    assert.equal((await w.call('state')).household.version, 3);
    assert.equal((await w.call('save', body)).error, 'invalid');
    w.check();
  }
});

test('installed SDK preserves JSON field values, validation belongs to the workflow', async () => {
  let version = 1, plan = initial();
  const observed = [];
  const w = windowFixture((op, body) => {
    if (op === 'save') {
      observed.push(body.plan);
      // Deliberately model only the title check to separate the SDK and
      // workflow layers. The real Python nodes are tested by text_checks.py.
      if ([...body.plan.events[0].title].length > 120)
        return {data:{ok:false,error:'invalid'}};
      plan = body.plan;
      version++;
    }
    return {data:household(true,plan,version)};
  });
  await w.call('init');
  await w.call('state');
  for (const sample of ['a','é','e\u0301','🌍','\u00a0é\u00a0','مرحبا']) {
    const fill = n => sample.repeat(Math.floor(n/[...sample].length)) + 'x'.repeat(n%[...sample].length);
    const draft = initial();
    draft.events.push({title:fill(120),place:fill(180),note:fill(1500),
      day:'2028-02-29',time:'08:00',who:'leo',done:false,kind:'event',id:'play'});
    draft.lists.push({name:fill(120),id:'basket',who:'leo',tasks:[{text:fill(240),done:false}]});
    draft.decks.push({name:fill(120),id:'exam',who:'leo',cards:[{front:fill(1000),back:fill(1000)}]});
    const send = () => w.call('save',{householdId:home,version,plan:draft});
    const saved = await send();
    assert.deepEqual(saved.household.plan,draft);
    assert.deepEqual(observed.at(-1),draft);
    draft.events[0].title += 'x';
    assert.equal((await send()).error,'invalid');
    assert.deepEqual(observed.at(-1),draft);
    assert.deepEqual((await w.call('state')).household.plan,saved.household.plan);
    const before = w.calls.length;
    for (const bad of ['a\ud800','\udfff','a\0b']) {
      draft.events[0].title = bad;
      assert.equal((await send()).error,'invalid');
    }
    assert.equal(w.calls.length,before);
  }
  w.check();
});

test('household name and invitation target size guards count Unicode scalars', async () => {
  let created = false;
  const w = windowFixture((op, body) => {
    if (body?.action === 'create') created = true;
    if (!created) return {data:{ok:true, household:null}};
    return {data:{...household(true,initial(),1), ...(body?.action === 'issue' ? {inviteToken:invite} : {})}};
  });
  await w.call('init');
  await w.call('state');
  const create = name => w.call('household', {action:'create', name, plan:initial()});
  let before = w.calls.length;
  assert.equal((await create('😀'.repeat(61))).error,'invalid');
  assert.equal(w.calls.length,before);
  assert.ok((await create('😀'.repeat(60))).ok);
  const issue = profileId => w.call('household', {action:'issue', householdId:home, profileId});
  before = w.calls.length;
  for (const name of ['😀'.repeat(65),' leo','leo ']) assert.equal((await issue(name)).error,'invalid');
  assert.equal(w.calls.length,before);
  assert.ok((await issue('😀'.repeat(64))).ok);
  w.check();
});

test('expiry, authorization loss and changed actors or households clear the binding', async () => {
  for (const fault of ['expiry','late','denied','disabled','signed-out','actor','foreign','echo','timer','cache']) {
    let reads=0;
    const w = windowFixture((op,body,key)=>{
      const data = household(true,initial(),1);
      if (++reads > 1) {
        if (fault === 'signed-out') return {status:401};
        if (fault === 'denied') return {status:403};
        if (fault === 'disabled') return {status:404};
        if (fault === 'actor') data.household.actorKey = 'f'.repeat(64);
        if (fault === 'foreign') data.household.householdId = '22222222-2222-2222-2222-222222222222';
        if (fault === 'echo') data.household.name = key;
        if (fault === 'late') w.tick(601000);
      }
      return {data};
    });
    await w.call('init');
    assert.ok((await w.call('state')).household.owner);
    if (fault === 'expiry') w.tick(601000);
    if (fault === 'timer') w.fireExpiry();
    if (fault === 'cache') w.events.pageshow({persisted:true});
    assert.equal((await w.call('state')).error,'session');
    const count = w.calls.length;
    assert.equal((await w.call('state')).error,'session');
    assert.equal(w.calls.length,count);
    if (['expiry','late','timer','cache'].includes(fault)) assert.deepEqual(w.replaced,[root]);
  }
});

test('logout cancels an overlapping read and does not report a rejected logout as successful', async () => {
  let release;
  const w = windowFixture((op)=>{
    if (op === 'state') return new Promise(resolve=>{ release=resolve; });
    return {status:503};
  });
  await w.call('init');
  const pending = w.call('state');
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(typeof release,'function');
  assert.equal((await w.call('logout')).ok,false);
  release({data:household(true,initial(),1)});
  assert.equal((await pending).error,'session');
  assert.equal((await w.call('state')).ok,false);
  assert.equal(w.calls.length,2);
});

test('expiry and back-forward cache restoration notify Flutter without implicitly reopening a session', async () => {
  for (const signal of ['expiry','restore']) {
    const ended = [];
    const w = windowFixture(()=>({data:household(true,initial(),1)}),
      {sessionEnded:(...args)=>ended.push(args)});
    await w.call('init');
    assert.equal((await w.call('state')).household.owner,true);
    if (signal === 'expiry') w.fireExpiry();
    else w.events.pageshow({persisted:true});
    assert.deepEqual(ended,[[]]);
    assert.deepEqual(w.replaced,[]);
    assert.equal((await w.call('state')).error,'session');
    assert.equal(w.calls.length,1);
  }
});

test('unconfirmed logout clears local identity and never reopens a household',async()=>{
  const w=windowFixture(()=>({status:503}));
  await w.call('init');
  assert.equal((await w.call('logout')).ok,false);
  assert.equal((await w.call('login')).ok,false);
  assert.equal((await w.call('state')).error,'session');
  assert.deepEqual(await w.call('init'),{ok:true,signedIn:false});
  assert.deepEqual(w.calls.map(c=>c.op),['logout']);w.check();
});

test('network and workflow errors are sanitized without automatic retry', async()=>{
  for (const failure of [null,'private-error']) {
    const w=windowFixture(()=>{
      if(failure)return {data:{ok:false,error:failure}};
      throw Error('private-error');
    });
    await w.call('init');
    assert.equal((await w.call('state')).ok,false);
    assert.equal(w.calls.length,1);
  }
});

// No real keys, network, browser permission, or subscription. The fixtures
// exercise the bundled script with the same fake signed-in owner as above.
const statusKey = Buffer.from([4,...Array(64).fill(7)]).toString('base64url');
const workerPath='/nest-push.js?v='+createHash('sha256')
  .update(readFileSync(new URL('../web/nest-push.js',import.meta.url))).digest('hex');
function pushDevice({failUnsubscribe=false}={}) {
  const actions=[], storage=new Map();
  let worker, sub;
  const Notification={
    permission:'default',
    async requestPermission(){actions.push('permission');return this.permission='granted';},
  };
  const manager={
    async getSubscription(){return sub;},
    async subscribe(options) {
      actions.push('subscribe');
      assert.equal(options.userVisibleOnly,true);
      assert.equal(Buffer.from(options.applicationServerKey).toString('base64url'),statusKey);
      return sub={
        options,
        toJSON:()=>({endpoint:'https://example.invalid/test-only',keys:{auth:'fixture',p256dh:'test'}}),
        async unsubscribe(){
          actions.push('unsubscribe');
          if(failUnsubscribe)throw new Error('private-error');
          sub=null;
          return true;
        },
      };
    },
  };
  const serviceWorker={
    async getRegistration(){return worker;},
    async register(path,{scope,updateViaCache}){
      actions.push('worker');
      assert.equal(path,workerPath);assert.equal(scope,'/nest-alerts/');
      assert.equal(updateViaCache,'none');
      return worker={scope:origin+scope,active:{state:'activated',scriptURL:origin+path},pushManager:manager};
    },
  };
  return {actions,storage,browser:{
    Notification,PushManager:class {},navigator:{serviceWorker,userActivation:{isActive:true}},
    localStorage:{getItem:k=>storage.get(k)??null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)},
  }};
}
async function pushSession(device,{sub,configured=true,publicKey=statusKey,registration=true,
  registerStatus=200,unregisterStatus=200}={}) {
  const session=windowFixture(op=>{
    if(op==='state')return {data:household(true,initial(),1)};
    if(op==='notifications/push/status')return {data:{result:{configured,publicKey}}};
    if(op==='notifications/push/register')return {status:registerStatus,data:{registered:registration}};
    if(op==='notifications/push/unregister')return {status:unregisterStatus,data:{unregistered:true}};
    if(op==='logout')return {data:{}};
    throw Error('Unexpected action');
  },{browser:device?.browser,sub});
  assert.equal((await session.call('init')).signedIn,true);
  assert.equal((await session.call('pushStatus')).error,'denied');
  assert.equal((await session.call('pushOffer')).error,'denied');
  await session.call('state');
  return session;
}

test('login without activation offers one tap, without permission or subscription side effects',async()=>{
  const d=pushDevice();
  d.browser.navigator.userActivation.isActive=false;
  const first=await pushSession(d);
  assert.equal((await first.call('pushOffer')).offer,true);
  assert.deepEqual(d.actions,[]);
  const again=await pushSession(d);
  assert.equal((await again.call('pushOffer')).offer,false);
  assert.deepEqual(again.calls.map(c=>c.op),['state']);
  assert.equal((await again.call('pushStatus')).permission,'default');
  d.browser.navigator.userActivation.isActive=true;
  assert.equal((await again.call('pushEnable')).enabled,true);
  assert.deepEqual(d.actions,['permission','worker','subscribe']);
  first.check();again.check();
});

test('activated login requests permission once, registering only with a fresh grant',async()=>{
  for(const answer of ['denied','default','granted','blocked']) {
    const d=pushDevice();
    d.browser.Notification.requestPermission=async()=>{
      d.actions.push('permission');
      if(answer==='blocked') throw new Error('gesture required');
      return d.browser.Notification.permission=answer;
    };
    const w=await pushSession(d);
    assert.equal((await w.call('pushOffer')).offer,answer==='blocked');
    assert.equal((await w.call('pushOffer')).offer,false);
    assert.deepEqual(d.actions,answer==='granted'?['permission','worker','subscribe']:['permission']);
    assert.equal(w.calls.filter(x=>x.op==='notifications/push/register').length,answer==='granted'?1:0);
    w.check();
  }
});

test('denied, already granted, unsupported and unconfigured login states never request permission',async()=>{
  for(const choice of ['denied','granted','off','unsupported']){
    const d=pushDevice();
    if(choice==='unsupported')delete d.browser.PushManager;
    if(choice==='granted'||choice==='denied')d.browser.Notification.permission=choice;
    const w=await pushSession(d,{configured:choice!=='off'});
    assert.equal((await w.call('pushOffer')).offer,choice==='granted');
    assert.deepEqual(d.actions,[]);
    if(choice==='granted'){
      assert.equal((await w.call('pushEnable')).enabled,true);
      assert.deepEqual(d.actions,['worker','subscribe']);
      assert.equal((await (await pushSession(d)).call('pushOffer')).offer,false);
    }
    w.check();
  }
});

test('status reads only the authenticated '+env+' hostname and returns no keys',async()=>{
  const device=pushDevice(), w=await pushSession(device);
  assert.equal((await w.call('pushStatus',{appId:'other'})).error,'invalid');
  assert.equal((await w.call('pushEnable')).error,'push_failed');
  assert.deepEqual(await w.call('pushStatus'),{ok:true,configured:true,supported:true,
    enabled:false,subscribed:false,permission:'default'});
  assert.deepEqual(w.calls.map(c=>c.op),['state','notifications/push/status']);
  assert.deepEqual(JSON.parse(w.calls[1].args.body),
    {platform:'web',environment:env,appId:new URL(origin).hostname});
  assert.deepEqual(device.actions,[]);assert.equal(device.storage.size,0);w.check();
  const unsupported=await pushSession(null);
  const state=await unsupported.call('pushStatus');
  assert.equal(state.configured,true);assert.equal(state.supported,false);
});

test('opt-in, read-back, explicit opt-out and logout use the same scoped subscription',async()=>{
  for (const end of ['pushDisable','logout']) {
    const device=pushDevice(), w=await pushSession(device);
    await w.call('pushStatus');
    assert.equal((await w.call('pushEnable')).enabled,true);
    assert.deepEqual(device.actions,['permission','worker','subscribe']);
    const expectedOwner = await crypto.subtle.digest('SHA-256',
      new TextEncoder().encode(JSON.stringify([config.tenant,origin,env,'101'])));
    assert.equal(device.storage.get('nest.push.v1').split(':')[0],Buffer.from(expectedOwner).toString('hex'));
    assert.equal((await w.call('pushStatus')).enabled,true);
    assert.equal((await w.call(end)).ok,true);
    const writes=w.calls.filter(c=>c.op.endsWith('register'));
    assert.deepEqual(writes.map(c=>c.op),['notifications/push/register','notifications/push/unregister']);
    const body=JSON.parse(writes[0].args.body);
    assert.equal(body.appId,new URL(origin).hostname);
    assert.equal(body.environment,env);
    assert.equal(body.platform,'web');
    assert.equal(body.subscription.endpoint,'https://example.invalid/test-only');
    assert.deepEqual(body,JSON.parse(writes[1].args.body));
    assert.equal(device.actions.at(-1),'unsubscribe');assert.equal(device.storage.size,0);
    w.check();
  }
});

test('unconfigured, invalid keys, blocked and dismissed prompts cannot register',async()=>{
  for(const reason of ['off','invalid','denied','default','noGesture']) {
    const d=pushDevice(),w=await pushSession(d,{configured:reason!=='off',publicKey:reason==='invalid'?'bad':statusKey});
    d.browser.Notification.requestPermission=async()=>reason;
    if(reason==='noGesture')d.browser.navigator.userActivation.isActive=false;
    const status=await w.call('pushStatus');
    if(reason==='invalid')assert.equal(status.ok,false);
    if(reason==='off')assert.equal(status.configured,false);
    assert.equal((await w.call('pushEnable')).ok,false);
    assert.deepEqual(d.actions,[]);assert.equal(w.calls.length,2);
  }
});

test('failed registration rolls back and switching users never transfers a subscription',async()=>{
  const d=pushDevice();
  const failed=await pushSession(d,{registration:false});
  await failed.call('pushStatus');
  assert.equal((await failed.call('pushEnable')).ok,false);
  assert.equal(d.actions.at(-1),'unsubscribe');assert.equal(d.storage.size,0);
  const owner=await pushSession(d);
  await owner.call('pushStatus');
  assert.equal((await owner.call('pushEnable')).enabled,true);
  const other=await pushSession(d,{sub:'202'});
  assert.equal(d.actions.at(-1),'unsubscribe');
  assert.equal((await other.call('pushStatus')).subscribed,false);
  assert.deepEqual(other.calls.map(c=>c.op),['state','notifications/push/status']);
});

for(const [registerStatus,error,failUnsubscribe=false] of [
  [401,'session'], [403,'denied'], [503,'unavailable'], [200,'push_failed'], [403,'denied',true],
]) {
  const rollback=failUnsubscribe?'local and remote':'remote';
  test('registration preserves '+error+' when '+rollback+' rollback fails',async()=>{
    const d=pushDevice({failUnsubscribe});
    const w=await pushSession(d,{registration:false,registerStatus,unregisterStatus:503});
    await w.call('pushStatus');
    assert.deepEqual(await w.call('pushEnable'),{ok:false,error});
    assert.deepEqual(d.actions,['permission','worker','subscribe','unsubscribe']);
    assert.equal(d.storage.size,0);
    assert.deepEqual(w.calls.map(c=>c.op),['state','notifications/push/status',
      'notifications/push/register','notifications/push/unregister']);
    if(registerStatus===401)assert.equal((await w.call('pushStatus')).error,'session');
    else assert.equal((await w.call('pushStatus')).subscribed,failUnsubscribe);
    w.check();
  });
}

test('explicit opt-out still warns if the server cannot confirm removal',async()=>{
  const d=pushDevice(), w=await pushSession(d,{unregisterStatus:503});
  await w.call('pushStatus');
  assert.equal((await w.call('pushEnable')).enabled,true);
  assert.deepEqual(await w.call('pushDisable'),{ok:false,error:'push_cleanup'});
  assert.equal(d.actions.at(-1),'unsubscribe');
  assert.equal(d.storage.size,0);
  assert.equal((await w.call('pushStatus')).subscribed,false);
  w.check();
});

test('only the dedicated worker can ask whether this planner is installed',async()=>{
  const d=pushDevice(), replies=[];
  let answer;
  d.browser.navigator.standalone=true;
  d.browser.navigator.serviceWorker.addEventListener=(name,fn)=>{if(name==='message')answer=fn;};
  const w=await pushSession(d);
  const event={origin,source:{scriptURL:origin+'/nest-push.js'},data:'nest-display-mode',
    ports:[{postMessage:value=>replies.push(value)}]};
  answer({...event,origin:'https://other.invalid'});
  answer({...event,source:{scriptURL:origin+'/other.js'}});
  for(const url of [origin+workerPath+'&other=1',origin+workerPath+'#other',origin+'/nest-push.js?v=short',
    'https://other.invalid'+workerPath,origin+'.other.invalid'+workerPath])
    answer({...event,source:{scriptURL:url}});
  answer({...event,data:'other'});
  assert.deepEqual(replies,[]);
  answer(event);
  answer({...event,source:{scriptURL:origin+workerPath}});
  d.browser.navigator.standalone=false;
  answer(event);
  assert.deepEqual(replies,[true,true,false]);
  w.check();
});

test('a cached legacy worker upgrades once on the existing subscription and receives the count',{timeout:3000},async()=>{
  const d=pushDevice(), api=d.browser.navigator.serviceWorker;
  const first=await pushSession(d);
  await first.call('pushStatus');
  await first.call('pushEnable');
  const reg=await api.getRegistration(), prior=await reg.pushManager.getSubscription();
  reg.active.scriptURL=origin+'/nest-push.js';
  const updates=[],listeners=new Set();
  let received;
  const old=new Promise(resolve=>{reg.active.postMessage=resolve;});
  const sent=new Promise(resolve=>{received=resolve;});
  api.register=async(path,options)=>{
    updates.push([path,options.scope,options.updateViaCache]);
    reg.installing={scriptURL:origin+path,state:'installing',postMessage:received,
      addEventListener:(_,fn)=>listeners.add(fn),removeEventListener:(_,fn)=>listeners.delete(fn)};
    return reg;
  };
  const session=await inboxSession(op=>{
    assert.equal(op,'notifications/unread-count');
    return {data:{unreadCount:6}};
  },{browser:d.browser});
  assert.deepEqual(updates,[[workerPath,'/nest-alerts/','none']]);
  await session.call('alertCount');
  assert.equal((await old).count,6);
  await pushSession(d);
  assert.equal(updates.length,1);
  reg.active=reg.installing; reg.installing=null; reg.active.state='activated';
  for(const fn of listeners) fn();
  assert.equal(listeners.size,0);
  assert.equal((await sent).count,6);
  assert.equal(await reg.pushManager.getSubscription(),prior);
  assert.deepEqual(d.actions,['permission','worker','subscribe']);
  session.check();
});

test('an offline upgrade preserves opt-in, and untrusted registrations are never replaced',async()=>{
  const d=pushDevice(),api=d.browser.navigator.serviceWorker,first=await pushSession(d);
  await first.call('pushStatus');await first.call('pushEnable');
  const reg=await api.getRegistration();
  reg.active.scriptURL=origin+'/nest-push.js';
  let attempts=0;
  api.register=async()=>{attempts++;throw Error('offline');};
  const next=await pushSession(d);
  assert.equal(attempts,1);
  assert.equal((await next.call('pushStatus')).enabled,true);
  reg.waiting={scriptURL:origin+workerPath+'&wrong=1'};
  const rejected=await pushSession(d);
  assert.equal((await rejected.call('pushStatus')).ok,false);
  assert.equal(attempts,1);
  reg.waiting=null;
  assert.equal((await next.call('pushDisable')).ok,true);
  assert.deepEqual(d.actions,['permission','worker','subscribe','unsubscribe']);
});

test('badge updates use only the opted-in account and the current worker',async()=>{
  const d=pushDevice(), updates=[];
  const w=await pushSession(d);
  await w.call('pushStatus');
  await w.call('pushEnable');
  const worker=await d.browser.navigator.serviceWorker.getRegistration();
  let received;
  worker.active.postMessage=msg=>{updates.push({...msg});received?.();};
  let unreadCount=7;
  const account=await inboxSession(op=>{
    if(op==='notifications/unread-count')return {data:{unreadCount}};
    if(op==='notifications/push/unregister')return {data:{unregistered:true}};
    throw Error('unexpected action');
  },{browser:d.browser});
  assert.deepEqual(updates,[]);
  assert.deepEqual(d.actions,['permission','worker','subscribe']);
  let delivered=new Promise(resolve=>{received=resolve;});
  assert.equal((await account.call('alertCount')).unreadCount,7);
  await delivered;
  assert.deepEqual(updates.at(-1),{type:'nest-badge',count:7});
  unreadCount=0;
  delivered=new Promise(resolve=>{received=resolve;});
  await account.call('alertCount');
  await delivered;
  assert.deepEqual(updates.at(-1),{type:'nest-badge',count:0});
  await account.call('pushDisable');
  assert.deepEqual(updates.at(-1),{type:'nest-badge',count:0});
  const length=updates.length;
  unreadCount=3;
  await account.call('alertCount');
  // Stop after the serialized device queue drains, even if no message arrives.
  await account.call('pushDisable');
  assert.deepEqual(updates.pop(),{type:'nest-badge',count:0});
  assert.equal(updates.length,length);
  assert.equal(d.actions.filter(a=>a==='subscribe').length,1);
  account.check();
});

const alertId='a7a7a7a7-eeee-4f00-8222-222222222222';
const notice={id:alertId,title:'Training 🏀',body:'Pack your kit.',style:'info',
  creationTime:'2028-02-29T15:25:02.1234567Z',readAtUtc:null};
const page=(...items)=>({totalCount:items.length,items});
const tick=()=>new Promise(resolve=>setImmediate(resolve));
async function inboxSession(reply,options={}) {
  const w=windowFixture((op,body,key)=>op==='state'?{data:household(false,initial(),1)}:
    reply(op,body,key),options);
  await w.call('init');
  assert.equal((await w.call('alertCount')).error,'denied');
  await w.call('state');
  return w;
}

test('inbox uses the signed-in '+env+' account, plain fields only and one read ID',async()=>{
  const other={...notice,id:'bbbbbbbb-eeee-4f00-8222-222222222222',style:'danger',
    readAtUtc:'2028-02-29T15:26:01Z'};
  const w=await inboxSession((op,body)=>{
    if(op==='notifications/unread-count')return {data:{unreadCount:1,ignored:'private-error'}};
    if(op==='notifications/list')return {data:{result:{totalCount:21,items:body.skip?[other]:
      [{...notice,actionUrl:'https://example.invalid/private-error',actionLabel:'Ignore',isRead:false}]}}};
    if(op==='notifications/read')return {data:{result:{read:true,ignored:'private-error'}}};
    throw Error();
  });
  assert.deepEqual(await w.call('alertCount'),{ok:true,unreadCount:1});
  assert.deepEqual(await w.call('alerts',{skip:0}),{ok:true,totalCount:21,items:[notice]});
  assert.deepEqual(await w.call('alerts',{skip:20}),{ok:true,totalCount:21,items:[other]});
  assert.deepEqual(await w.call('alertRead',{id:alertId}),{ok:true,read:true});
  assert.deepEqual(w.calls.slice(1).map(c=>[c.op,JSON.parse(c.args.body)]),[
    ['notifications/unread-count',{environment:env}],
    ['notifications/list',{environment:env,skip:0,take:20}],
    ['notifications/list',{environment:env,skip:20,take:20}],
    ['notifications/read',{environment:env,id:alertId}],
  ]);
  w.check();
});

test('alerts reject guest, no household, unknown IDs, override fields, and bulk operations locally',async()=>{
  for(const guest of [true,false]){
    const w=windowFixture(()=>({data:{ok:true,household:null}}),{guest});
    await w.call('init');
    if(!guest)await w.call('state');
    for(const op of ['alertCount','alerts','alertRead'])
      assert.equal((await w.call(op)).error,guest?'session':'denied');
    assert.equal(w.calls.length,guest?0:1);
  }
  const w=await inboxSession(()=>{throw Error();});
  for(const [op,input] of [
    ['alerts',{}],...[-1,1.5,'1',null,2147483648].map(skip=>['alerts',{skip}]),
    ['alerts',{skip:0,take:100}],['alerts',{skip:0,tenant:'other'}],
    ['alertCount',{environment:'other'}],['alertCount',{userId:1}],['alertCount',{appId:'other'}],
    ['alertRead',{id:alertId}],['alertRead',{id:alertId,all:true}],['alertReadAll',{}],
  ])assert.equal((await w.call(op,input)).error,'invalid');
  assert.equal(w.calls.length,1);
});

test('malformed pages authorize no reads and partial or untrusted receipts do not succeed',async()=>{
  let data;
  const w=await inboxSession(()=>({data}));
  for(data of [null,{items:[]},page(notice,notice),page({...notice,body:'a'.repeat(4001)}),
    page({...notice,title:'a'.repeat(161)}),page({...notice,style:'html'}),
    page({...notice,id:'00000000-0000-0000-0000-000000000000'}),page({...notice,readAtUtc:'bad'}),
    page({...notice,creationTime:'2027-02-29T10:00:00Z'}),page({...notice,isRead:true}),
    page(notice,{...notice,id:'invalid'}),
    page(...Array.from({length:21},(_,i)=>({...notice,id:String(i).padStart(8,'0')+alertId.slice(8)})))]) {
    assert.equal((await w.call('alerts',{skip:0})).error,'unavailable');
    assert.equal((await w.call('alertRead',{id:alertId})).error,'invalid');
  }
  for(const unreadCount of ['0',-1,1.1,2147483648]){
    data={unreadCount};
    assert.equal((await w.call('alertCount')).error,'unavailable');
  }
  data=page(notice);
  assert.equal((await w.call('alerts',{skip:0})).ok,true);
  for(data of [{read:false},{read:1},{success:false,result:{read:true}}])
    assert.equal((await w.call('alertRead',{id:alertId})).ok,false);
  w.check();
});

test('concurrent alerts never hold the planner save lock or accept an older count',async()=>{
  let count,pageReply,save;
  const w=await inboxSession(op=>{
    if(op==='notifications/unread-count')return count?{data:{unreadCount:3}}:new Promise(r=>{count=r;});
    if(op==='notifications/list')return new Promise(r=>{pageReply=r;});
    if(op==='save')return new Promise(r=>{save=r;});
    throw Error();
  });
  const old=w.call('alertCount'), list=w.call('alerts',{skip:0});
  const input={householdId:home,version:1,plan:initial()};
  const write=w.call('save',input);
  await tick();
  assert.equal(typeof save,'function');
  assert.equal((await w.call('save',input)).error,'conflict');
  assert.deepEqual(await w.call('alertCount'),{ok:true,unreadCount:3});
  save({data:household(false,initial(),2)});
  assert.equal((await write).ok,true);
  count({data:{unreadCount:17}});
  pageReply({data:page(notice)});
  assert.equal((await old).error,'conflict');
  assert.deepEqual((await list).items,[notice]);
  assert.equal(w.calls.filter(c=>c.op==='save').length,1);
  w.check();
});

test('a pending acknowledgement excludes duplicate reads and stale counts',async()=>{
  let read,count;
  const w=await inboxSession(op=>{
    if(op==='notifications/list')return {data:page(notice)};
    if(op==='notifications/unread-count')return new Promise(r=>{count=r;});
    if(op==='notifications/read')return new Promise(r=>{read=r;});
    throw Error();
  });
  await w.call('alerts',{skip:0});
  const delayed=w.call('alertCount'), first=w.call('alertRead',{id:alertId});
  assert.equal((await w.call('alertRead',{id:alertId})).error,'conflict');
  await tick();
  read({data:{read:true}});
  assert.equal((await first).read,true);
  count({data:{unreadCount:1}});
  assert.equal((await delayed).error,'conflict');
  assert.equal(w.calls.filter(c=>c.op==='notifications/read').length,1);
});

test('delayed inbox replies cannot cross sign-out, membership changes, expiry or navigation',async()=>{
  for(const stop of ['logout','leave','expired','navigate','restore']){
    let release;
    const w=await inboxSession(op=>{
      if(op==='notifications/list')return new Promise(r=>{release=r;});
      if(op==='household')return {data:{ok:true,household:null}};
      if(op==='logout')return {status:204};
      throw Error();
    });
    const delayed=w.call('alerts',{skip:0});
    await tick();
    if(stop==='logout')await w.call('logout');
    if(stop==='leave')await w.call('household',{action:'leave',householdId:home});
    if(stop==='expired')w.fireExpiry();
    if(stop==='navigate')w.location.href=root+'?invalid=1';
    if(stop==='restore')w.events.pageshow({persisted:true});
    release({data:page({...notice,title:'private-error'})});
    assert.equal((await delayed).ok,false);
    w.location.href=root;
    if(stop==='leave')await w.call('state');
    assert.equal((await w.call('alertRead',{id:alertId})).ok,false);
    assert(!w.calls.some(c=>c.op==='notifications/read'));
  }
});

test('inbox response errors are sanitized and never automatically replayed',async()=>{
  for (const fault of ['echo',401,403,500,'offline']){
    const w=await inboxSession((op,body,key)=>{
      if(fault==='echo')return {data:page({...notice,body:key})};
      if(fault==='offline')throw Error('private-error');
      return {status:fault,data:{error:'private-error'}};
    });
    const result=await w.call('alerts',{skip:0});
    assert.equal(result.error,fault==='echo'||fault===401?'session':fault===403?'denied':'unavailable');
    assert.equal(w.calls.length,2);
    if(result.error==='session')assert.equal((await w.call('state')).error,'session');
    w.check();
  }
});

test('leaving forgets previously fetched IDs even when the same account rejoins',async()=>{
  const w=await inboxSession(op=>{
    if(op==='notifications/list')return {data:page(notice)};
    if(op==='household')return {data:{ok:true,household:null}};
    throw Error();
  });
  assert.equal((await w.call('alerts',{skip:0})).ok,true);
  assert.equal((await w.call('household',{action:'leave',householdId:home})).ok,true);
  assert.equal((await w.call('state')).ok,true);
  assert.equal((await w.call('alertRead',{id:alertId})).error,'invalid');
  assert(!w.calls.some(c=>c.op==='notifications/read'));
});

test('inbox refresh cannot dispatch as another subject or after logout',async()=>{
  for(const mode of ['new actor','logout']){
    let refreshReply;
    const w=await inboxSession(op=>{
      if(op==='refresh')return new Promise(r=>{refreshReply=r;});
      if(op==='logout')return {status:204};
      throw Error();
    });
    w.tick(580000);
    const count=w.call('alertCount');
    await tick();
    if(mode==='logout')await w.call('logout');
    refreshReply({data:{accessToken:fake(mode==='logout'?'101':'202',1200),refreshToken:refresh}});
    assert.equal((await count).error,'session');
    assert(!w.calls.some(c=>c.op.startsWith('notifications/')));
    assert.equal((await w.call('alertCount')).error,'session');
    w.check();
  }
});
