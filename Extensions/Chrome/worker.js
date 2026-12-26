'use strict';
// activeTab grants access to a single clicked tab. Never read URLs or page content.
const watched=new Set();
let channel=null, timer=0, sending=false;
const save=()=>chrome.storage.session.set({watched:Array.from(watched)});
async function flag(tabId,text){
 try{await chrome.action.setBadgeText({text,tabId})}catch{}
}
async function poll(){
 if(sending||!channel)return;
 sending=true;
 try{
  const front=await chrome.windows.getLastFocused().catch(()=>null);
  const results=await Promise.all([...watched].map(async id=>{
    try{
      const tab=await chrome.tabs.get(id);
      if(!tab.incognito&&tab.title&&watched.has(id))return {id,title:Array.from(tab.title).slice(0,100).join(""),active:tab.active&&!!front?.focused&&tab.windowId===front.id};
      if(tab.status==='loading')return;
    }catch{}
    watched.delete(id);flag(id,'');save()
  }));
  channel?.postMessage(results.filter(Boolean));
 }finally{sending=false}
}
function connect(){
 if(channel){poll();return}
 channel=chrome.runtime.connectNative('app.dockit.bridge');
 const port=channel;
 port.onMessage.addListener(async ({focus,title,ticket})=>{
   if(Number.isInteger(focus)&&ticket){
     let ok=false;
     try{
       const tab=await chrome.tabs.get(focus);
       if(tab.incognito||!tab.title||Array.from(tab.title).slice(0,100).join('')!==title||!watched.has(focus))return;
       const updated=await chrome.tabs.update(focus,{active:true});
       if(!watched.has(focus)||updated.id!==focus)return;
       await chrome.windows.update(updated.windowId,{focused:true});
       ok=true
     }catch{}finally{if(channel===port)port.postMessage({ticket,ok})}
   }
   if(!watched.size)channel?.disconnect();
   if(!watched.size){clearInterval(timer);channel=null}
 });
 channel.onDisconnect.addListener(()=>{
   const failure=chrome.runtime.lastError;
   clearInterval(timer);channel=null;
   if(failure)for(const id of watched)flag(id,'!');
 });
 for(const id of watched)flag(id,'✓');
 timer=setInterval(poll,2400);poll();
}
const ready=chrome.storage.session.get('watched').then(data=>{
 for(const id of data.watched||[])watched.add(id);
 if(watched.size)connect()
});
chrome.action.onClicked.addListener(async tab=>{
 await ready;
 if(tab.incognito||!tab.id||!tab.title)return;
 if(watched.has(tab.id)){watched.delete(tab.id);flag(tab.id,'')}
 else if(watched.size<36){watched.add(tab.id);flag(tab.id,'✓')}
 await save();connect()
});
chrome.tabs.onRemoved.addListener(id=>{if(watched.delete(id)){save();poll()}});
chrome.tabs.onUpdated.addListener((id,changes)=>{if(watched.has(id)&&changes.title)poll()})
chrome.tabs.onActivated.addListener(()=>poll());
chrome.windows.onFocusChanged.addListener(()=>poll());
