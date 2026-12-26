// Exercise the shipped MV3 worker against the actual Native Messaging host.
// Chrome APIs and all tab contents are synthetic. No browser profile or API key.
import {spawn} from 'node:child_process';
import {readFileSync,existsSync,writeFileSync,renameSync,mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {randomUUID,webcrypto} from 'node:crypto';
import assert from 'node:assert/strict';
import {runInNewContext} from 'node:vm';
import {setTimeout as delay} from 'node:timers/promises';
import {once} from 'node:events';
const home=mkdtempSync(join(tmpdir(),'dockit-check-'));
const dir=join(home,'Library/Application Support/Dockit/Browser');
const snapshot=()=>existsSync(join(dir,'state.json'))?JSON.parse(readFileSync(join(dir,'state.json'))):null;
function event(){let fn;return {addListener:f=>fn=f,fire:(...a)=>fn?.(...a)}}
const page=(id,title,extra={})=>({id,title,url:'https://host'+id+'.example/work?private=query',windowId:2,
 incognito:false,status:'complete',active:false,...extra});
const tabs=new Map([
 page(5,'Build blocked',{active:true}),page(6,'Build blocked',{windowId:3,active:true}),
 page(7,'INCOGNITO',{incognito:true}),page(8,'SETTINGS',{url:'chrome://settings/'}),
 page(9,'LOCAL',{url:'file:///Users/A/private'}),
 page(10,'Banking',{url:'https://accounts.example.com/work'}),
 page(11,'一次性密码 123456'),page(12,'Login',{url:'https://example.com/sign-in/ticket'}),
 page(13,'Design doc → https://example.org/private?ticket=X a@company.dev'),
 page(14,'HIDDEN',{pendingUrl:'https://elsewhere.example.org/'}),
 page(15,'HIDDEN',{status:'loading'})
].map(t=>[t.id,t]));
let auto=false,poll,invocations=0,lastWindow=2,hostLaunches=0,reads=0,blockedQuery=null;
const workers=[],actions=[],frames=[],session={},settings={};
const expectUntil=async(fn)=>{
 for(let i=0;i<900;i++){if(fn())return;await delay(8)}
 throw Error('Timed out '+String(fn));
};
const chrome={
 permissions:{contains:async()=>auto,onAdded:event(),onRemoved:event()},
 storage:{
  session:{get:async()=>session,set:async val=>Object.assign(session,val)},
  local:{get:async()=>settings,set:async val=>Object.assign(settings,val)}
 },
 tabs:{
  get:async id=>{const value=tabs.get(id);if(!value)throw Error('closed');return {...value}},
  query:async args=>{
   if(args.active)return [tabs.get(5)];
   reads++;assert.equal(auto,true);assert.equal(args.windowType,'normal');
   const list=[...tabs.values()].map(t=>({...t}));
   if(blockedQuery)await blockedQuery;
   return list
  },
  update:async(id,props)=>{actions.push(['tab',id]);return {...tabs.get(id),...props}},
  onUpdated:event(),onRemoved:event(),onActivated:event(),onCreated:event(),onReplaced:event()
 },
 windows:{
  getLastFocused:async()=>({id:lastWindow,focused:true}),
  update:async id=>{actions.push(['win',id]);return {id,focused:true}},
  onFocusChanged:event()
 },
 action:{setBadgeText:async()=>{}},
 runtime:{
  id:'test',onInstalled:event(),onStartup:event(),onMessage:event(),getURL:x=>'chrome-extension://test/'+x,
  connectNative(name){
   assert.equal(name,'app.dockit.bridge');hostLaunches++;
   const msg=event(),close=event();
   const host=spawn('.build/debug/DockitTabs',[],{env:{...process.env,HOME:home,CFFIXED_USER_HOME:home}});
   workers.push(host);
   let rest=Buffer.alloc(0);
   host.stdout.on('data',data=>{
    rest=Buffer.concat([rest,data]);
    while(rest.length>=4&&rest.length>=4+rest.readUInt32LE()){
     const length=rest.readUInt32LE(), m=JSON.parse(rest.subarray(4,4+length));
     rest=rest.subarray(4+length);invocations++;
     msg.fire(m)
    }
   });
   host.stderr.on('data',()=>{throw Error('Unexpected host error')});
   return {onMessage:msg,onDisconnect:close,disconnect:()=>host.stdin.end(),
    postMessage:m=>{
     const b=Buffer.from(JSON.stringify(m)),size=Buffer.alloc(4);
     if(m.tabs)frames.push(JSON.parse(b));
     size.writeUInt32LE(b.length);host.stdin.write(Buffer.concat([size,b]))
    }}
  }
 }
};
const command=op=>new Promise(resolve=>chrome.runtime.onMessage.fire(op,{id:'test',url:chrome.runtime.getURL('popup.html')},resolve));
function request(tab){
 const ticket=randomUUID().toUpperCase();
 writeFileSync(join(dir,'request.tmp'),JSON.stringify({...snapshot(),time:Date.now()/1000-978307200,tabs:[tab],request:ticket}));
 renameSync(join(dir,'request.tmp'),join(dir,'focus.json'));
 return ticket
}
const receipt=()=>existsSync(join(dir,'receipt.json'))?JSON.parse(readFileSync(join(dir,'receipt.json'))):{};
try{
 const script=readFileSync('Extensions/Chrome/worker.js','utf8');
 runInNewContext(script,{chrome,crypto:webcrypto,URL,setTimeout,clearTimeout,queueMicrotask,
   setInterval:f=>(poll=f,1),clearInterval:()=>{}});
 const initial=await command({op:'read'});
 assert.equal(initial.automatic,false);assert.equal(hostLaunches,0);assert.equal(reads,0);
 assert.equal(chrome.runtime.onMessage.fire({op:'manual'},{id:'other'},()=>{}),undefined);
 await command({op:'manual',id:5});await expectUntil(()=>snapshot()?.tabs.length===1);
 assert.equal(snapshot().tabs[0].id,5);assert.equal(reads,0);
 auto=true;chrome.permissions.onAdded.fire({permissions:['tabs']});
 await expectUntil(()=>snapshot()?.automatic&&snapshot().tabs.length===3);
 const s=snapshot();
 assert.equal(s.tabs.find(t=>t.active).id,5);
 assert.deepEqual(s.tabs.map(t=>t.id).sort((a,b)=>a-b),[5,6,13]);
 assert.equal(s.tabs.find(t=>t.id===13).title,'Design doc → [链接] [邮箱]');
 for(const x of ['?private','SETTINGS','LOCAL','INCOGNITO','HIDDEN','company.dev','123456','host5','Login','Banking']){
  assert(!JSON.stringify(frames).includes(x),x)
 }
 console.log('PASS no bulk access before permission, existing pages discovered, incognito, internal pages, credentials and URLs excluded');
 tabs.set(22,page(22,'Another request'));
 chrome.tabs.onCreated.fire(tabs.get(22));
 await expectUntil(()=>snapshot().tabs.some(t=>t.id===22));
 lastWindow=3;chrome.windows.onFocusChanged.fire(3);
 await expectUntil(()=>snapshot().tabs.find(t=>t.id===6)?.active===true);
 for(let i=0;i<30;i++){
  const id=i%2?5:6;
  const ticket=request(snapshot().tabs.find(t=>t.id===id));
  if(process.platform!=='darwin')await poll(); // macOS receives the directory event immediately.
  await expectUntil(()=>receipt().ticket===ticket);
  assert.equal(receipt().ok,true);
  assert.deepEqual(actions.slice(-2),[['tab',id],['win',tabs.get(id).windowId]])
 }
 const prior=snapshot().tabs.find(t=>t.id===5);
 tabs.get(5).url='https://host5.example/new';
 chrome.tabs.onUpdated.fire(5,{url:tabs.get(5).url});
 await expectUntil(()=>snapshot().tabs.find(t=>t.id===5)?.token!==prior.token);
 request(prior);
 await poll();await expectUntil(()=>!existsSync(join(dir,'focus.json')));
 assert.equal(actions.length,60);
 await command({op:'exclude',domain:'host5.example'});
 await expectUntil(()=>!snapshot().tabs.some(t=>t.id===5));
 assert.equal(settings.excluded[0],'host5.example');
 tabs.set(23,page(23,'New page on excluded domain',{url:'https://host5.example/test'}));
 await poll();await delay(40);assert(!snapshot().tabs.some(t=>t.id===23));
 tabs.delete(22);chrome.tabs.onRemoved.fire(22);await expectUntil(()=>!snapshot().tabs.some(t=>t.id===22));
 console.log('PASS new and closed pages, foreground window, 30 same-title handoffs, navigation identity and site exclusions');
 for(let i=200;i<493;i++)tabs.set(i,page(i,'Reference '+i));
 await poll();await expectUntil(()=>snapshot().tabs.length===256);
 assert.equal(snapshot().total,295);
 const old=tabs.get(491);
 old.title='Approval needed';chrome.tabs.onUpdated.fire(491,{title:old.title});
 await expectUntil(()=>snapshot()?.tabs.some(t=>t.id===491));
 const visible=frames.length;
 let release;
 blockedQuery=new Promise(resolve=>{release=resolve});
 const pending=poll();await delay(20);
 auto=false;chrome.permissions.onRemoved.fire({permissions:['tabs']});
 await expectUntil(()=>!snapshot());
 release();await pending;
 assert(frames.slice(visible).every(e=>e.tabs.length===0));
 assert.equal(session.watched.length,0);
 assert.equal(actions.length,60);
 console.log('PASS 295 eligible tabs bounded to 256, changed pages re-enter, revocation during query, transient state removed')
}finally{
 for(const p of workers){
  if(p.exitCode===null){p.stdin.end();await once(p,'exit')}
 }
 rmSync(home,{recursive:true,force:true})
}
