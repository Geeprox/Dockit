'use strict';
// A decision has two clocks. The API chooses the kind of interruption, then
// the Mac decides when that moment has arrived. No input event goes online.
const rhythm={phase:'working',front:'',epoch:0};
const arrivals=new Map();
function observeMoment(data){
 Object.assign(rhythm,data);
 if(routeNotices())refreshInbox();
 if(state.deferredMode){
  const m=state.deferredMode;
  if(m.epoch!==rhythm.epoch)state.deferredMode=null;
  else if(['pause','transition'].includes(rhythm.phase)){
    state.deferredMode=null;suggestMode(m.mode)
  }
 }
 if(state.open==='ai')updatePanel('ai')
}
function retireArrivals(live){
 for(const k of arrivals.keys())if(!live.has(k))arrivals.delete(k)
}
function routeNotices(now=Date.now(),queue=state.queue){
 let changed=false;
 const phase=rhythm.phase;
 for(const t of queue){
   t.baseLane??=t.lane;
   const key=keyOf(t),remaining=Number.isFinite(t.deadline)?t.deadline-now:Infinity;
   let lane=t.baseLane,hold='';
   if(!arrivals.has(key))arrivals.set(key,{at:now,epoch:rhythm.epoch,mode:prefs.mode,presented:false});
   const entry=arrivals.get(key);
   if(phase==='away'||phase==='switching'||prefs.mode==='focus'||entry.shownAt!==rhythm.epoch)entry.presented=false;
   const deadline=t.actionable&&remaining>0&&remaining<=900000;
   const imminent=deadline&&remaining<=120000;
   const local=t.id.startsWith('local.');
   const awaiting=local&&!t.scored&&prefs.ai&&prefs.aiApps&&state.hasKey&&!state.aiOffline&&now-entry.at<12000;
   const sameTask=t.app===rhythm.front&&t.kind!=='tab'&&['app.failed','app.needsInput'].includes(t.kind);
   const defer=why=>{lane='later';hold=why};
   if(t.kind==='tab.active'||t.kind==='app.completed')lane='quiet';
   else if(remaining<=0){
    if(lane==='now')defer('已到截止时间，请先核实最新状态。')
   }else if(lane!=='quiet'){
    if(deadline&&t.timing!=='inbox')lane='now';
    if(lane==='now'){
     if(sameTask)defer('已在这个应用里，暂不重复提醒。');
     else if(phase==='away')defer('回到电脑后再提醒。');
     else if(phase==='switching')defer('正在切换窗口，稍后再提醒。');
     else if(!imminent&&prefs.mode==='focus')defer('专注结束后再提醒。');
     else if(!imminent&&awaiting)defer('正在结合当前工作判断优先级。');
     else if(!imminent&&!entry.presented){
      if(t.timing==='change'&&entry.epoch===rhythm.epoch&&entry.mode===prefs.mode)defer('等切换应用或工作模式时再提醒。');
      else if(phase==='engaged')defer('等输入或滚动停下来再提醒。');
      else if(t.timing==='pause'&&!['transition','pause'].includes(phase))defer('等这段操作告一段落再提醒。')
     }
    }
   }
   if(t.lane!==lane||(t.hold||'')!==hold){t.lane=lane;t.hold=hold;changed=true}
 }
 return changed
}
// A visible cue stays in place when typing resumes. A new arrival, even
// another one from the same app, must wait for its own delivery window.
function acknowledgeCue(t){
 const entry=t&&arrivals.get(keyOf(t));
 if(entry){entry.presented=true;entry.shownAt=rhythm.epoch}
}
function compareNotices(a,b,now){
 const due=t=>Number.isFinite(t.deadline)&&t.deadline>now&&t.deadline-now<=900000?t.deadline:Infinity;
 return (due(a)-due(b))||((b.priority||0)-(a.priority||0))
}
function leadNotice(){
 const t=firstNow();
 return t&&prefs.peek&&keyOf(t)!==mutedPeek?t:null
}
function inlineSource(active){
 const t=leadNotice();
 if(!t||narrow())return null;
 const p=active.find(p=>p.id===t.app);
 if(!p||!(p.action==='app'||p.id==='codex')||usesDial(p.id))return null;
 return t
}
function sourceLabel(t){return t.app==='chrome'?'Chrome':names(t.app)}
function taskCount(d){return d.tasks.filter(t=>!t.waiting).length}
function sideMeter(){return !narrow()&&!folded('codex')&&(!native||prefs.codex)}
function meterMarkup(d){
 const tasks=taskCount(d);
 const level=d.remaining==null?'–':Math.round(d.remaining);
 return `<strong class="reading">${level}${d.remaining==null?'':'<small>%</small>'}</strong>
 <span class="jobs" data-empty="${tasks===0}"><i class="activity" aria-hidden="true"><i></i><i></i><i></i><i></i></i>${tasks}</span>`
}
function briefMetric(t){
 const m=t.deadline?Math.ceil((t.deadline-Date.now())/60000):0;
 return m>0&&m<60?`<strong>${m}<small>m</small></strong>`:icon('bell',21)
}
function briefContent(t,meter){
 const title=t?esc(sourceLabel(t)+' · '+t.title):'Codex 额度和任务';
 const action=t?'data-action="inbox"':'data-action="open" data-arg="codex"';
 return `<button class="${t?'brief-copy':'quota-copy'}" ${action} aria-label="${title}">${meter?meterMarkup(state.codex):briefMetric(t)}</button>`+
   (t?`<button class="brief-go" data-action="take" data-arg="${esc(t.id)}" aria-label="${esc(t.cta||'前往处理')}，${title}">${icon(meter?'bell':'open',17)}</button>`:'')
}
function dockButton(p){
 const open=inlineItem?.app===p.id;
 const meter=p.id==='codex'&&sideMeter();
 const first=open&&!arrivals.get(keyOf(inlineItem))?.presented;
 const cls='item id-'+p.id.split('.')[0]+(folded(p.id)?' compact':'')+(first?' new-cue':'');
 const props=`data-id="${esc(p.id)}" style="width:${p.width+(meter?79:0)}px"`;
 const name=`aria-label="${esc(p.name)}" aria-haspopup="dialog"`;
 if(p.optional)return deskButton(p,cls,props);
 if(open)acknowledgeCue(inlineItem);
 if(open&&!meter){
   const t=inlineItem, label=esc((t.cta||'前往处理')+'，'+t.title);
   return `<div role="group" class="${cls} hosting flagged" ${name} ${props}>
    <button class="source-icon" data-action="item" data-arg="${esc(p.id)}" aria-label="${esc(p.name)}">${innerTile(p)}</button>
    <button class="brief-go" data-action="take" data-arg="${esc(t.id)}" aria-label="${label}">${briefMetric(t)}</button></div>`
 }
 if(p.id==='chrome'&&!open&&(native||state.tabs?.length)){
   const visible=!state.automatic&&!!state.tabs?.length;
   return `<div role="group" class="${cls} watched" ${name} ${props}><button class="source-icon" data-action="item" data-arg="chrome" aria-label="Chrome">${innerTile(p)}</button><button class="tab-count" data-action="tabs" aria-label="查看已关注的标签页" ${visible?'':'hidden'}>${visible?state.tabs.length:''}</button></div>`
 }
 if(!open&&!meter)return `<button class="${cls}" ${name} ${props}>${innerTile(p)}</button>`;
 return `<div role="group" class="${cls} readout-card${meter?' code-meter':''}${open?' hosting':''}" ${name} ${props}><button class="source-icon" data-action="item" data-arg="${esc(p.id)}" aria-label="${esc(p.name)}" style="width:${p.width}px">${innerTile(p)}</button><div class="brief">${briefContent(open?inlineItem:null,meter)}</div></div>`
}
function canReflow(){
 return !(state.review||state.open||state.fly||state.drag||interacting(dock)||interacting(peek))
}
function updateSlot(force=false){
 routeNotices();
 const target=inlineSource(items.map(t=>plugins.get(t.id)).filter(Boolean));
 if((target?keyOf(target):'')===(inlineItem?keyOf(inlineItem):'')){
   if(target){
     const go=dock.querySelector('.brief-go');
     if(go)go.disabled=false;
     inlineItem=target;acknowledgeCue(target);
     const tag=dock.querySelector('.hosting.flagged .brief-go');
     if(tag&&target.deadline&&tag.innerHTML!==briefMetric(target))tag.innerHTML=briefMetric(target)
   }
   return
 }
 // Keep the exact target under the mouse. Expired actions become inert immediately.
 if(!force&&!canReflow()){
   if(inlineItem&&!state.queue.some(t=>t.lane==='now'&&keyOf(t)===keyOf(inlineItem))){
     const btn=dock.querySelector('.brief-go');
     if(btn){
      btn.disabled=true;btn.setAttribute('aria-label','状态已更新');
      if(glance===inlineItem.app)hideTip()
     }
   }
   return
 }
 renderDock(true)
}
let inspectLoads=false;
function inspectResources(visible){
 if(!visible&&!inspectLoads)return;
 inspectLoads=visible;
 dock.classList.toggle('inspecting',visible);
 for(const t of items){
   const el=t.el.querySelector('.source-icon')||t.el;
   const key=dailyBundles[t.id]?dailyKey(t.id):t.id;
   const tile=el.querySelector('.day-mark')||el.querySelector('.tile');
   if(!tile)continue;
   const prev=tile.querySelector('.cpu-readout');
   const row=visible&&state.top.find(row=>row.id===key);
   if(row&&prev){
     prev.textContent=percent(row.cpu);
     continue
   }
   prev?.remove();
   if(row)tile.insertAdjacentHTML('beforeend',overlaysFor(key,false))
 }
}
window.addEventListener('keydown',e=>{
 if(e.key==='Alt'&&!e.repeat&&!state.open&&!state.review)inspectResources(true)
});
window.addEventListener('keyup',e=>{if(e.key==='Alt')inspectResources(false)});
window.addEventListener('blur',()=>inspectResources(false));
const returnPoint=$('#returnPoint');
let returnTimer,returnName='',returnToken='';
function placeReturn(){
 const blocked=state.open||state.fly||state.review||!night.hidden||!horizon.hidden||!peek.hidden;
 returnPoint.hidden=!returnName||!!blocked;
 if(returnPoint.hidden)return;
 const top=dock.getBoundingClientRect().top;
 returnPoint.style.bottom=innerHeight-top+13+'px';
 const x=tileCenter(state.handoff?.app||'codex');
 returnPoint.style.left=clamped(x-returnPoint.offsetWidth/2,10,innerWidth-returnPoint.offsetWidth-10)+'px'
}
function clearReturn(){
 clearTimeout(returnTimer);returnName='';returnToken='';returnPoint.hidden=true;reportRects()
}
function offerReturn(name,token=''){
 clearTimeout(returnTimer);
 returnName=name;returnToken=token;
 const pin=token&&!desk.ticket?deskIcon('pinReturn','marker','留在回程签中',token):'';
 returnPoint.innerHTML=act('returnApp',icon('left',14)+'回到 '+esc(name),token,'rewind')+pin;
 placeReturn();reportRects();returnTimer=setTimeout(clearReturn,15000)
}
let exitTimer,inlineItem=null;
function scheduleSlot(){
 clearTimeout(exitTimer);
 exitTimer=setTimeout(()=>{flushHeld();updateSlot()},180)
}
function arbDemo(type){
 if(native)return;
 closePanel();
 if(state.review)foldReview(true);
 mutedPeek='';prefs.peek=true;state.dismissed.clear();state.snooze=[];
 state.queue=demoQueue();state.codex=demoCodex();
 state.focusUntil=0;prefs.mode=type==='focus'?'focus':'all';
 if(type==='quiet')state.queue=state.queue.filter(t=>t.lane!=='now');
 if(type==='rush'){
   const tab=state.queue.find(t=>t.app==='chrome');
   Object.assign(tab,{title:'合并前请审核',priority:2.1,deadline:Date.now()+240000,actionable:true,
     reason:'你是本次发布的审核人，距合并只剩 4 分钟。'});
   updateDeadline(tab,Date.now())
 }
 apply(true)
}
function progressFor(app){return state.overlays.find(w=>w.overlayApp===app)}
function overlaysFor(app,hot){
 if(inspectLoads){
  const row=state.top.find(t=>t.id===app);
  if(row&&Number.isFinite(row.cpu))return '<span class="cpu-readout">'+Math.round(row.cpu)+'%</span>'
 }
 const build=progressFor(app);
 if(build&&build.progress<100)return `<progress class="build-progress" max="100" value="${build.progress}" aria-label="构建进度"></progress>`;
 if(app==='idea'&&state.idea){
   const phase=state.idea.phase;
   if(phase==='running')return '<span role="progressbar" aria-label="正在构建" class="build-progress build-live"></span>';
   if(phase==='failed'||phase==='succeeded')return `<span class="build-result ${phase}" aria-label="${ideStatus()}">${icon(phase==='failed'?'x':'check',14)}</span>`
 }
 if(!hot)return '';
 const samples=state.loadSamples.get(app)||[];
 const max=Math.max(100,...samples);
 return '<span aria-hidden="true" class="load-strip">'+spark(samples.map(n=>n*100/max),true,16)+'</span>'
}
function trackLoad(){
 for(const row of state.top){
   if(!row.id||!Number.isFinite(row.cpu))continue;
   const a=state.loadSamples.get(row.id)||[];
   state.loadSamples.set(row.id,[...a.slice(-15),row.cpu])
 }
 if(inspectLoads)inspectResources(true);
 if(glance&&document.querySelector('#tip .metrics'))$('#tip').innerHTML=systemGlance(glance);
 for(const id of state.loadSamples.keys())if(!state.top.some(row=>row.id===id))state.loadSamples.delete(id)
}
