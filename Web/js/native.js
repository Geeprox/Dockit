'use strict';
let inventory='',lastExternal='',knownIDs=new Set();
function refreshInventory(){
 if(inventory&&!canReflow()){
  held.inventory=true;scheduleSlot();return
 }
 held.inventory=false;
 if(state.fly&&!plugins.has(state.fly)&&!['options','dockit'].includes(state.fly))closeFly();
 renderDock();
 if(state.open==='launch')$('#results').innerHTML=results($('#search').value);
 if(['mode','plugins','more'].includes(state.open))updatePanel(state.open)
}
function refreshApps(data){
 const available=state.installed=new Set(data.installed);
 Object.assign(state.art,data.art);
 state.running=data.running;
 // Running marks are decorations. A process launching or quitting does not
 // by itself justify rebuilding a single button.
 for(const {id,el} of items){
  const slot=el.querySelector('.source-icon')||el;
  const mark=slot.querySelector('.running');
  if(!data.running.includes(dailyBundles[id]?dailyKey(id):id))mark?.remove();
  else if(!mark)slot.insertAdjacentHTML('beforeend','<i class="running"></i>')
 }
 const hash=JSON.stringify([data.apps,data.installed]);
 if(hash===inventory)return;
 inventory=hash;
 for(const id of knownIDs)plugins.delete(id);
 knownIDs.clear();
 for(const id of ['safari','messages','chrome','idea','figma']){
   const item=plugins.get(id);if(!item)continue;
   item.original??=item.modes;
   item.modes=available.has(id)?item.original:[];
 }
 for(const {id,name,pinned} of data.apps){
   knownIDs.add(id);
   register(id,name,0,tileSize,()=>appIcon(id),'app',pinned||/^(Qoder|钉钉|阿里钉|DingTalk)$/i.test(name)?['all','dev','design']:['all']);
 }
 register('more','更多应用',0,tileSize,()=>'<span class="widget more-apps">'+icon('more',26)+'</span>','more');
 refreshInventory();
}
function refreshAdvice(){
 updatePanel('mode');
 updatePanel('ai')
}
function analyzeResult(data){
 state.analyzing=false;
 state.aiOffline=false;
 state.modelEvents=data.queue;
 state.analysisPending=data.pending||0;
 mergeNotices();
 routeNotices();suggestMode(data.mode);
 state.aiStatus='已判断 '+state.modelEvents.length+' 项'+(state.analysisPending?' · '+state.analysisPending+' 项待分析':'')+(Number.isFinite(data.requestMs)?' · '+data.requestMs+' ms':'');
 refreshInbox();
 refreshAdvice()
}
const liveMessages=new Set(['contextUpdate','rhythm','limit','deferred','aiError','reminders','warp','apps','sample','connections','invalidate','analysis','cleared','agentEvents','repositories','pairs','bookmarkExpired','threadExpired']);
window.dockitReceive=(type,data)=>{
 const response=type==='reminders'&&data.state!==daily.due.state||
  type==='warp'&&daily.warp.position?.id!==data.position?.id||
  type==='pairs'&&desk.pairs.enabled!==data.enabled||
  type==='agentEvents'&&desk.events.enabled.join()!==data.enabled.join()||
  type==='repositories'&&data.items.some(v=>!desk.repos.items.some(prev=>prev.id===v.id));
 if(liveMessages.has(type)&&!response)passiveUpdate(()=>receiveNative(type,data));
 else receiveNative(type,data)
};
function receiveNative(type,data){
 if(!native)return;
 switch(type){
 case 'leave':mouseOutside=true;releaseHover();inspectResources(false);break;
 case 'option':inspectResources(!!data.down);break;
 case 'connections':connectionsChanged(data);break;
 case 'rhythm':observeMoment(data);break;
 case 'deferred':state.analyzing=false;state.aiStatus='回来后继续判断。';refreshAdvice();break;
 case 'limit':
  state.aiOffline=true;state.aiStatus='已到自动分析频率上限，稍后继续。'+(data.pending?'还有 '+data.pending+' 项。':'');
  mergeNotices();refreshInbox();refreshAdvice();break;
 case 'spaceResult':workSpaceResult(data);spaceResult(data);break;
 case 'takeResult':finishJob(data);endTake(data);break;
 case 'returnApp':if(data.name)offerReturn(data.name,data.token,data.app);else clearReturn();break;
 case 'invalidate':{
   const ids=new Set(data.ids);
   state.modelEvents=(state.modelEvents||[]).filter(t=>!ids.has(t.id));
   mergeNotices();refreshInbox();break
 }
 case 'ready':
   document.body.classList.toggle('system-glass',!!data.systemGlass);
   prefs=restoreSettings(data.prefs);state.hasKey=data.hasKey;state.model=data.model;
   if(!state.hasKey)prefs.ai=false;
   if(!prefs.codex)prefs.threadNames=false;
   renderDock();if(!reduce())welcome();if(prefs.weatherEnabled)forecast(prefs.city);break;
 case 'downloads':
   if(state.open==='folder'){state.files=data.files;state.filesUnavailable=data.unavailable;updatePanel('folder')}
   break;
 case 'contextUpdate':contextChanged(data);break;
 case 'apps':refreshApps(data);break;
 case 'sample':{
   const {codex,hot,cpu,mem,top}=data;
   const external=data.external.filter(w=>w.presentation!=='overlay');
   const oldOverlays=state.overlays;
   state.overlays=data.external.filter(w=>w.presentation==='overlay'&&w.overlayApp);
   if(JSON.stringify(oldOverlays)!==JSON.stringify(state.overlays)){
    for(const id of new Set([...oldOverlays,...state.overlays].map(w=>w.overlayApp)))refreshItem(id)
   }
   const wasHot=state.hot,prev=JSON.stringify(state.codex);
   if(cpu!=null){
     Object.assign(state,{cpu,mem,top,hot});trackLoad();
     state.history=[...state.history.slice(-39),cpu]
   }
   state.codex=prefs.codex?codex:{tasks:[]};
   sampleStatus(data.growth,data.energy);
   const usageChanged=prev!==JSON.stringify(state.codex);
   const layoutKey=JSON.stringify(external.map(p=>[p.id,p.name,p.presentation]));
   if(layoutKey!==lastExternal){
     lastExternal=layoutKey;addExternal(external);refreshInventory()
   }else{
     const was=state.external;state.external=external;
     external.forEach((w,i)=>{if(JSON.stringify(w)!==JSON.stringify(was[i]))refreshItem('ext.'+w.id)});
     if(!inspectLoads&&(wasHot.length||state.hot.length))for(const id of new Set([...wasHot,...state.hot]))refreshItem(id);
     if(usageChanged)refreshItem('codex');
     refreshItem('system');
   }
   const danger=state.top.find(p=>state.hot.includes(p.id));
   if(prefs.showHeat&&danger&&!wasHot.includes(danger.id)&&!nodeFor(danger.id))toast(danger.name+' 持续占用较高资源');
   syncLocalNotices();
   if(usageChanged){updateThreadBadges();ticketCheck();updatePanel('connections');updatePanel('codex');updatePanel('task');updatePanel('ticket')}
   updatePanel('system');updatePanel('external');break
 }
 case 'show':show(data.name);break;
 case 'close':if(state.review)foldReview();else closePanel();break;
 case 'toast':toast(data.text);break;
 case 'key':
   state.hasKey=data.hasKey;if(!data.hasKey){state.suggestion=null;state.aiStatus='';prefs.ai=false;state.analyzing=false;state.modelEvents=[];mergeNotices();refreshInbox()}
   refreshAdvice();break;
 case 'cleared':state.aiOffline=false;state.deferredMode=null;state.modelEvents=[];mergeNotices();state.analyzing=false;state.suggestion=null;state.aiStatus='';refreshInbox();refreshAdvice();break;
 case 'analysis':analyzeResult(data);break;
 case 'aiError':state.aiOffline=true;state.deferredMode=null;mergeNotices();refreshInbox();state.suggestion=null;state.aiStatus=data.text;state.analyzing=false;refreshAdvice();if(data.manual!==false&&state.open!=='ai')toast(data.text);break
 default:deskReceive(type,data)
 }
};
