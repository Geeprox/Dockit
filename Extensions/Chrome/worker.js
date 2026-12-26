'use strict';
// No host permissions, scripts, page text, history API or network access.
// "tabs" is optional. Only the extension popup can initiate this permission.
const permission={permissions:['tabs']};
const limit=256;
const manual=new Set(), excluded=new Set(), marks=new Map(), changed=new Map();
let automatic=false,port=null,heartbeat=0,retry=0,debounce=0,attempts=0,epoch=0;
let working=false,again=false,reachable=false,count=0,total=0;
const saveManual=()=>chrome.storage.session.set({watched:[...manual]});
const allowed=()=>chrome.permissions.contains(permission).catch(()=>false);
const badge=(text,tabId)=>chrome.action.setBadgeText({text,...(tabId===undefined?{}:{tabId})}).catch(()=>{});
const key=id=>Number.isInteger(id)&&id>=0;
function host(tab){
 if(!tab||tab.incognito||!key(tab.id))return '';
 try{
  const url=new URL(tab.url);
  if(!['https:','http:'].includes(url.protocol)||url.username||url.password)return '';
  return url.hostname.toLowerCase().replace(/\.$/,'')
 }catch{return ''}
}
function cleanTitle(tab){
 if(!tab||tab.incognito||!tab.title||tab.pendingUrl||tab.status==='loading')return '';
 const domain=host(tab);
 if(!domain||excluded.has(domain)||/^(?:accounts|login|signin|banking|checkout|passwords|pay|auth|vault)\./i.test(domain))return '';
 let path;
 try{path=decodeURIComponent(new URL(tab.url).pathname)}catch{return ''}
 if(/(?:^|\/)(?:oauth2?|sso|sign[-_]?in|log[-_]?in|2fa|mfa|reset[-_]?password|passwords?|checkout|payments?|auth)(?:\/|$)/i.test(path))return '';
 const title=tab.title.replace(/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g,' ').replace(/\s+/g,' ').trim();
 if(!title||/验证码|动态口令|一次性密码|登录|付款码|密码重置|verification code|one[- ]time (?:code|password)|\b(?:password|otp|passcode)\b|\bsk-(?:proj-)?[\w-]{12,}/i.test(title))return '';
 // Do not send full links, e-mail addresses or opaque token-like strings in titles.
 const short=title.replace(/(?:https?:\/\/|www\.)\S+/gi,'[链接]')
  .replace(/[^\s@]+@[^\s@]+\.[^\s@]+/g,'[邮箱]')
  .replace(/\b[A-Za-z0-9_-]{32,}\b/g,'[…]').trim();
 return Array.from(short).slice(0,100).join('')
}
function project(tab,front){
 if(!automatic&&!manual.has(tab.id))return;
 const title=cleanTitle(tab);
 if(!title)return;
 let mark=marks.get(tab.id);
 if(!mark||mark.title!==title||mark.href!==tab.url){
  // The URL stays in this worker, in memory, solely for rechecking a click.
  mark={href:tab.url,title,token:crypto.randomUUID().toUpperCase()};
  marks.set(tab.id,mark)
 }
 return {id:tab.id,title,token:mark.token,active:!!(tab.active&&front?.focused&&tab.windowId===front.id)}
}
function invalidate(){
 epoch++;
 count=total=0;
 marks.clear();changed.clear();
 if(port)port.postMessage({tabs:[],automatic:false,total:0})
}
function schedule(id){
 if(key(id)&&automatic)changed.set(id,Date.now());
 if(!automatic&&!manual.size&&!port)return;
 if(!debounce)debounce=setTimeout(()=>{debounce=0;sync()},110)
}
async function sync(){
 if(working){again=true;return}
 working=true;
 const version=epoch;
 try{
  if(automatic&&!await allowed()){
   if(version===epoch)await changeAccess(false);
   return
  }
  if(version!==epoch)return;
  if(!automatic&&!manual.size&&!port)return;
  if(!port)connect();
  const front=await chrome.windows.getLastFocused().catch(()=>null);
  const tabs=automatic?await chrome.tabs.query({windowType:'normal'}):
   (await Promise.all([...manual].map(id=>chrome.tabs.get(id).catch(()=>null)))).filter(Boolean);
  if(version!==epoch||!port)return;
  const found=new Set(tabs.map(t=>t.id));
  if(!automatic)for(const id of manual){
   const tab=tabs.find(t=>t.id===id);
   if(!tab||tab.incognito||(!host(tab)&&tab.status!=='loading')){
    manual.delete(id);badge('',id);saveManual()
   }
  }
  // Bound local traffic. Changed tabs outside the most recent set can re-enter it.
  const available=tabs.flatMap(tab=>{
   if(tab.incognito||!key(tab.id))return [];
   const row=project(tab,front);
   return row?[{row,time:changed.get(tab.id)||tab.lastAccessed||0}]:[]
  });
  for(const id of changed.keys())if(!found.has(id))changed.delete(id);
  const rows=available.sort((a,b)=>Number(b.row.active)-Number(a.row.active)||b.time-a.time||a.row.id-b.row.id)
   .slice(0,limit).map(x=>x.row);
  const keep=new Set(rows.map(r=>r.id));
  for(const id of marks.keys())if(!keep.has(id))marks.delete(id);
  count=rows.length;total=available.length;
  port.postMessage({tabs:rows,automatic,total});
  if(!manual.size&&!automatic)detach()
 }catch{
  // Query failures must not keep a stale actionable list alive.
  if(version===epoch){invalidate();detach();retryLater()}
 }finally{
  working=false;
  if(again){again=false;queueMicrotask(sync)}
 }
}
function detach(){
 const old=port;
 port=null;reachable=false;
 clearInterval(heartbeat);clearTimeout(retry);
 if(old)old.disconnect()
}
function retryLater(){
 if(!(automatic||manual.size))return;
 clearTimeout(retry);
 retry=setTimeout(sync,Math.min(30000,1000*2**Math.min(attempts++,5)))
}
async function focusTab(source,{focus,title,token,ticket}){
 if(!key(focus)||!ticket||!token)return;
 const version=epoch;
 let ok=false;
 const fresh=tab=>{
  const mark=marks.get(focus);
  return port===source&&epoch===version&&(automatic||manual.has(focus))&&
   tab?.id===focus&&mark?.token===token&&mark.title===title&&mark.href===tab.url&&cleanTitle(tab)===title
 };
 try{
  if(automatic&&!await allowed())return;
  if(!fresh(await chrome.tabs.get(focus)))return;
  const tab=await chrome.tabs.update(focus,{active:true});
  if(!fresh(tab))return;
  const win=await chrome.windows.update(tab.windowId,{focused:true});
  ok=!!win?.focused&&win.id===tab.windowId&&fresh(await chrome.tabs.get(focus))
 }catch{}finally{
  if(port===source)source.postMessage({ticket,ok})
 }
}
function connect(){
 clearTimeout(retry);
 const source=port=chrome.runtime.connectNative('app.dockit.bridge');
 source.onMessage.addListener(msg=>{
  if(source!==port)return;
  if(!reachable){reachable=true;attempts=0;badge('')}
  if(msg.ticket)focusTab(source,msg)
 });
 source.onDisconnect.addListener(()=>{
  const failure=chrome.runtime.lastError;
  if(port!==source)return;
  port=null;reachable=false;clearInterval(heartbeat);
  if(failure)badge('!');
  retryLater()
 });
 // Native host pushes focus requests on file events. Heartbeats also renew
 // the short local snapshot lease and recover missed Chrome notifications.
 heartbeat=setInterval(sync,5000)
}
async function changeAccess(enabled){
 if(automatic===enabled)return;
 invalidate();automatic=enabled;
 for(const id of manual)badge('',id);
 manual.clear();
 await saveManual();
 if(enabled)await sync();
 else{detach();badge('')}
}
const ready=Promise.all([allowed(),chrome.storage.session.get('watched'),chrome.storage.local.get('excluded')]).then(([access,session,settings])=>{
 automatic=access;
 for(const host of settings.excluded||[])if(typeof host==='string')excluded.add(host);
 if(!automatic)for(const id of session.watched||[])if(key(id)&&manual.size<36)manual.add(id);
 if(automatic&&session.watched?.length)saveManual();
 if(automatic||manual.size)sync()
});
chrome.permissions.onAdded.addListener(p=>{if(p.permissions?.includes('tabs'))ready.then(async()=>changeAccess(await allowed()))});
chrome.permissions.onRemoved.addListener(p=>{if(p.permissions?.includes('tabs'))ready.then(()=>changeAccess(false))});
chrome.tabs.onRemoved.addListener(id=>{
 marks.delete(id);changed.delete(id);
 if(manual.delete(id))saveManual();
 schedule()
});
chrome.tabs.onUpdated.addListener((id,diff)=>{
 if(!automatic&&!manual.has(id))return;
 if(diff.url!==undefined||diff.status==='loading')marks.delete(id);
 if(diff.url!==undefined||diff.title!==undefined||diff.status)schedule(id)
});
chrome.tabs.onActivated.addListener(()=>schedule());
chrome.tabs.onCreated.addListener(tab=>{if(automatic&&!tab.incognito)schedule(tab.id)});
chrome.tabs.onReplaced.addListener((id,old)=>{
 marks.delete(old);changed.delete(old);
 if(manual.delete(old))saveManual();
 schedule(id)
});
chrome.windows.onFocusChanged.addListener(()=>schedule());
chrome.runtime.onStartup.addListener(()=>ready.then(sync));
chrome.runtime.onInstalled.addListener(()=>ready.then(sync));

async function command(req){
 await ready;
 await changeAccess(await allowed());
 const [tab]=await chrome.tabs.query({active:true,currentWindow:true});
 const domain=host(tab);
 let message='';
 if(req.op==='exclude'&&automatic&&domain&&domain===req.domain){
  if(excluded.has(domain))excluded.delete(domain);else excluded.add(domain);
  for(const [id,m] of marks)if(host({id,url:m.href})===domain)marks.delete(id);
  epoch++;
  await chrome.storage.local.set({excluded:[...excluded]})
 }
 if(req.op==='manual'&&!automatic&&domain&&tab.id===req.id){
  if(manual.delete(tab.id)){epoch++;marks.delete(tab.id);badge('',tab.id)}
  else if(manual.size>=36)message='手选已满，可先移除其他标签。';
  else if(cleanTitle(tab)){epoch++;manual.add(tab.id);badge('✓',tab.id)}
  else message='此页面暂不可用或已被过滤。';
  await saveManual()
 }
 if(req.op==='refresh'||req.op==='manual'||req.op==='exclude'||(!reachable&&(automatic||manual.size)))await sync();
 return {automatic,count,total,reachable,domain,id:domain?tab.id:null,skipped:excluded.has(domain),
  selected:manual.has(tab?.id),blocked:!!domain&&!cleanTitle(tab),message}
}
chrome.runtime.onMessage.addListener((req,sender,reply)=>{
 if(sender.id!==chrome.runtime.id||sender.url!==chrome.runtime.getURL('popup.html'))return;
 command(req).then(reply).catch(()=>reply({error:true}));
 return true
});
