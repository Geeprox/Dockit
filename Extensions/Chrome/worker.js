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
      if(tab.title&&watched.has(id))return {id,title:tab.title.slice(0,100),active:tab.active&&!!front?.focused&&tab.windowId===front.id};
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
 channel.onMessage.addListener(async ({focus,title})=>{
   if(Number.isInteger(focus)&&watched.has(focus)){
     try{
       const tab=await chrome.tabs.get(focus);
       if(tab.incognito||!tab.title||tab.title.slice(0,100)!==title||!watched.has(focus))return;
       await chrome.windows.update(tab.windowId,{focused:true});
       await chrome.tabs.update(focus,{active:true});
     }catch{}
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
