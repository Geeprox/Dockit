'use strict';
const dock=$('#dock'),stage=$('#stage'),panel=$('#panel'),fly=$('#fly');
const reduce=()=>!prefs.motion||matchMedia('(prefers-reduced-motion: reduce)').matches;
const narrow=()=>innerWidth<720&&!native;
let zoom=1, dockWidth=1, items=[], tipDelay, releaseTimer;
function innerTile(p){
  const hot=state.hot.includes(p.id)&&prefs.showHeat;
  const content=usesDial(p.id)?dialFace(p.id):p.draw();
  return `<span class="tile ${hot?'hot':''}">${content}${overlaysFor(p.id,hot)}</span>${state.running.includes(p.id)?'<i class="running"></i>':''}`;
}
const nodeFor=id=>items.find(t=>t.id===id)?.el;
function refreshItem(id){
  if(id.startsWith('run.')){
    const alias=Object.keys(dailyBundles).find(k=>dailyKey(k)===id);
    if(alias)refreshDesk(alias)
  }
  if(desks[id]){refreshDesk(id);return}
  const root=nodeFor(id),el=root?.querySelector('.source-icon')||root, p=plugins.get(id);
  if(!el||!p)return;
  describeTile(el,id);
  if(id==='system'&&glance==='system')$('#tip').innerHTML=systemGlance('system');
  if(id==='codex'&&!usesDial(id)&&el.querySelector('.tile').classList.contains('hot')!==(state.hot.includes(id)&&prefs.showHeat)){
    el.innerHTML=innerTile(p);syncWork(root);return
  }
  if(usesDial(id)){
    const hot=state.hot.includes(id)&&prefs.showHeat;
    if(hot!==el.querySelector('.tile').classList.contains('hot')){
      el.innerHTML=innerTile(p)
    }
    updateDial(el,id);return
  }
  if(id==='system'&&updateTrace(el))return;
  if(id==='codex'&&updateQuota(el))return;
  el.innerHTML=innerTile(p);
}
function updateTime(){
  const d=new Date(),s=d.getSeconds()+d.getMilliseconds()/1000,m=d.getMinutes()+s/60;
  const clock=nodeFor('clock');
  tickDials(d,s,m);
  if(clock&&!updateDial(clock,'clock')){
    const left=Math.ceil((state.focusUntil-Date.now())/1000);
    let read=clock.querySelector('.focus-badge');
    if(left>0){
      if(!read){read=document.createElement('span');read.className='focus-badge';clock.append(read)}
      read.textContent=new Date(left*1000).toISOString().slice(14,19)
    }else read?.remove();
  }
  if($('#time'))$('#time').textContent=d.toLocaleString('zh-CN',{month:'long',day:'numeric',weekday:'short'})+'　'+d.toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit',hour12:false});
}
let pods=[],waterSeen=false;
function renderDock(animate=false){
  inspectResources(false);
  const before=animate&&!reduce()?measureTiles():null;
  hideTip();
  routeNotices();
  const active=activePlugins();
  inlineItem=inlineSource(active);
  dock.dataset.mode=prefs.mode;
  const groups=[];
  for(const p of active){
    if(groups.at(-1)?.[0].group!==p.group)groups.push([]);
    groups.at(-1).push(p)
  }
  dock.classList.toggle('split',!!prefs.segmented&&!narrow());
  dock.innerHTML=groups.map(group=>`<div class="pod"><div class="shell"></div>${group.map(dockButton).join('')}</div>`).join('<span class="divide"></span>');
  if(!native&&!narrow()&&!dock.classList.contains('split')){
    dock.insertAdjacentHTML('afterbegin','<div aria-hidden="true" class="base-glass"></div>')
  }
  const divider=Array.from(dock.querySelectorAll('.divide')).find(d=>d.offsetWidth);
  if(divider)divider.outerHTML=spaceDivider();
  const buttons=dock.querySelectorAll('.item');
  items=active.map((p,i)=>({id:p.id,group:p.group,el:buttons[i]}));
  pods=Array.from(dock.querySelectorAll('.pod')).map(el=>({shell:el.firstElementChild,items:items.filter(t=>t.el.parentElement===el)}));
  // Reuse the action buttons across rebuilds. They belong to an existing
  // glass tray and never create an extra native window or hit region.
  const appPod=pods.filter(p=>p.items.some(t=>t.group<=1)).at(-1)||pods.at(-1);
  (appPod?.shell.parentElement||dock).append(quickActions);
  document.body.dataset.finish=prefs.finish;
  document.body.classList.toggle('calm',reduce());
  document.body.classList.toggle('native',native);
  for(const t of items)describeTile(t.el,t.id);
  for(const t of items)if(usesDial(t.id))updateDial(t.el,t.id,null,true);
  mountGrowth();syncWork();updatePower(nodeFor("energy"));
  updateTime();layout();syncPeek();
  const glass=nodeFor('codex')?.querySelector('.water-icon');
  if(!waterSeen&&glass&&state.codex.remaining!=null){
    waterSeen=true;
    if(!reduce())settleWater(glass,0,state.codex.remaining)
  }
  if(state.open)positionPanel();
  if(before)travelTiles(before);
}
function layout(){
  dock.classList.toggle('split',!!prefs.segmented&&!narrow());
  dockWidth=dock.offsetWidth;
  zoom=Math.min(prefs.size,(innerWidth-40)/dockWidth);
  if(narrow())zoom=Math.min(1,(innerWidth-24)/dockWidth);
  stage.style.setProperty('--zoom',zoom);
  stage.style.width=dockWidth+'px';
  for(const t of items)t.center=t.el.offsetLeft+(t.el.offsetParent===dock?0:t.el.parentElement.offsetLeft)+t.el.offsetWidth/2;
  if(native)reportRects();
}
function tileCenter(id){
 const box=dock.getBoundingClientRect();
 const tile=items.find(t=>t.id===id);
 return box.left+(tile?tile.center*zoom:box.width/2)
}
function hideTip(){clearTimeout(tipDelay);$('#tip').hidden=true;endGlance()}
dock.addEventListener('pointermove',e=>{if(e.pointerType==='mouse')steerGlance(e)});
// Dock status is readable at rest. No automatic tooltips or hover panels.
// The weather timeline remains available via the explicit Up Arrow shortcut.
dock.addEventListener('pointerout',e=>{
 const item=e.target.closest('[data-id]');
 if(item&&!item.contains(e.relatedTarget))hideTip();
 if(!e.relatedTarget||!dock.contains(e.relatedTarget)){hideTip()}
});
function presentGlance(el){
    const tip=$('#tip'),r=(el.querySelector('.source-icon')||el).getBoundingClientRect(),id=el.dataset.id;
    startGlance(id,tip,el);
    tip.hidden=false;tip.style.left=clamped(r.x+r.width/2,tip.offsetWidth/2+6,innerWidth-tip.offsetWidth/2-6)+'px';
    tip.style.bottom=innerHeight-Math.min(r.y,dock.getBoundingClientRect().top)+11+'px';
}
dock.addEventListener('focusout',e=>{if(e.target.dataset.id===glance)hideTip()});
dock.addEventListener('keydown',e=>{
 if(e.defaultPrevented||e.target.dataset.id!=='weather'||!state.weather?.hours?.length||state.open||state.review||state.fly)return;
 const visible=glance==='weather';
 if(e.key!=='ArrowUp'&&(!visible||!['ArrowLeft','ArrowRight','ArrowDown','Escape','Home','End'].includes(e.key)))return;
 e.preventDefault();e.stopPropagation();clearTimeout(tipDelay);
 if(['Escape','ArrowDown'].includes(e.key)){hideTip();return}
 if(!visible){hideTip();positionX=e.target.getBoundingClientRect().left;presentGlance(e.target)}
 const last=state.weather.hours.length-1;
 hourIndex=clamped(({ArrowUp:0,Home:0,End:last,ArrowLeft:hourIndex-1,ArrowRight:hourIndex+1})[e.key],0,last);
 setHour(hourIndex)
});
function releaseHover(){hideTip();scheduleSlot()}
dock.addEventListener('pointerleave',()=>scheduleSlot());dock.addEventListener('focusout',()=>scheduleSlot());
function reportRects(live=false){
 if(!native)return;
 if(live===true&&releaseTimer)return;
 clearTimeout(releaseTimer);
 releaseTimer=setTimeout(()=>{
   releaseTimer=0;
   const trays=dock.classList.contains('split')?pods.map(p=>p.shell):[dock];
   const rects=[...trays,...items.map(t=>t.el),panel,fly,...(state.review?[review]:[])].filter(n=>!n.hidden).map(n=>{
     const {x,y,width,height}=n.getBoundingClientRect();return [x,y,width,height];
   });
   post('rects',{rects,...shelfGeometry(),trays:trays.length,expanded:!!(state.open||state.fly||state.review),spaces:state.open==='spaces'});
 },live===true?32:16);
}
let lastDrag=0;
dock.addEventListener('pointerdown',e=>{
 const el=e.target.closest('[data-id]');if(!el||el.dataset.id==='mode'||e.target.closest('.brief,.brief-go,.tab-count,.growth-tail,.reading,.id-energy')||e.button!==0)return;
 const id=el.dataset.id, start=e.clientX;
 function drag(ev){
   if(!state.drag&&Math.abs(start-ev.clientX)<9)return;
   if(!el.isConnected)return;
   state.drag=id;hideTip();el.classList.add('moving');
   el.style.translate=(ev.clientX-start)/zoom+'px 0px';
   el.setPointerCapture(ev.pointerId);
 }
 function drop(ev){
  window.removeEventListener('pointermove',drag);
  window.removeEventListener('pointerup',drop);window.removeEventListener('pointercancel',drop);
  if(state.drag){
   lastDrag=Date.now();state.drag=null;
   const mouse=(ev.clientX-dock.getBoundingClientRect().left)/zoom;
   if(!plugins.has(id)||ev.type==='pointercancel'){
    el.classList.remove('moving');el.style.translate='';scheduleSlot();return
   }
   const siblings=items.filter(t=>t.group===plugins.get(id).group&&plugins.has(t.id)&&t.id!=='mode'&&t.id!==id);
   const sorted=siblings.map(t=>t.id);sorted.splice(siblings.filter(t=>t.center<mouse).length,0,id);
   arrangement().order=sorted.concat(arrangement().order.filter(i=>!sorted.includes(i)));save();renderDock();
  }
 }
 window.addEventListener('pointermove',drag);window.addEventListener('pointerup',drop);window.addEventListener('pointercancel',drop);
});
