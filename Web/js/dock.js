'use strict';
const dock=$('#dock'),stage=$('#stage'),panel=$('#panel'),fly=$('#fly');
const reduce=()=>!prefs.motion||matchMedia('(prefers-reduced-motion: reduce)').matches;
const narrow=()=>innerWidth<720&&!native;
let zoom=1, dockWidth=1, hoverX=null, anim=0, items=[], lastTime=0, tipDelay, releaseTimer;
function innerTile(p){
  const hot=state.hot.includes(p.id)&&prefs.showHeat;
  const content=usesDial(p.id)?dialFace(p.id):p.draw();
  return `<span class="tile ${hot?'hot':''}">${content}${overlaysFor(p.id,hot)}</span>${state.running.includes(p.id)?'<i class="running"></i>':''}`;
}
const nodeFor=id=>items.find(t=>t.id===id)?.el;
function refreshItem(id){
  const root=nodeFor(id),el=root?.querySelector('.source-icon')||root, p=plugins.get(id);
  if(!el||!p)return;
  describeTile(el,id);
  if(id==='system'&&glance==='system')$('#tip').innerHTML=systemGlance('system');
  if(id==='codex'&&!usesDial(id)&&el.querySelector('.tile').classList.contains('hot')!==(state.hot.includes(id)&&prefs.showHeat)){
    el.innerHTML=innerTile(p);return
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
  items=active.map((p,i)=>({id:p.id,group:p.group,el:buttons[i],v:0,scale:1,w:buttons[i].offsetWidth}));
  pods=Array.from(dock.querySelectorAll('.pod')).map(el=>({shell:el.firstElementChild,items:items.filter(t=>t.el.parentElement===el)}));
  document.body.dataset.finish=prefs.finish;
  document.body.classList.toggle('calm',reduce());
  document.body.classList.toggle('native',native);
  hoverX=null;
  for(const t of items)describeTile(t.el,t.id);
  for(const t of items)if(usesDial(t.id))updateDial(t.el,t.id,null,true);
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
  placePeek();
  if(native)reportRects();
}
function tileCenter(id){
 const box=dock.getBoundingClientRect();
 const tile=items.find(t=>t.id===id);
 return box.left+(tile?tile.center*zoom:box.width/2)
}
function motion(now){
  const dt=clamped((now-lastTime)/1000,0,.05);lastTime=now;
  let unsettled=false;
  for(const t of items){
    const d=hoverX==null?Infinity:Math.abs(hoverX-t.center);
    const target=1+(reduce()||state.drag||narrow()?0:(t.w>196?.025:t.w>90?.07:.21)*Math.exp(-d*d/4700));
    // Exact critically damped step. Retain velocity if a gesture reverses.
    const k=25,x=t.scale-target,v=t.v+k*x,fall=Math.exp(-k*dt);
    t.scale=target+(x+v*dt)*fall;
    t.v=(t.v-k*v*dt)*fall;
    if(Math.abs(t.scale-target)+Math.abs(t.v)>.001)unsettled=true;
    else {t.v=0;t.scale=target}
    t.extra=(t.scale-1)*t.w;
  }
  let offset=-items.reduce((sum,t)=>sum+t.extra,0)/2;
  for(const t of items){
    const x=offset+t.extra/2;
    t.el.style.transform=`translate3d(${x}px,0,0) scale(${t.scale})`;
    t.shift=x;
    offset+=t.extra;
  }
  for(const d of dock.querySelectorAll('.divide')){
    const t=items.find(t=>t.el.parentElement===d.nextElementSibling);
    const before=items.slice(0,items.indexOf(t));
    d.style.transform='translateX('+(before.reduce((n,p)=>n+p.extra,0)-offset)+'px)';
  }
  if(dock.classList.contains('split'))for(const pod of pods){
    const first=pod.items[0],last=pod.items.at(-1);
    pod.shell.style.left=(first.shift-first.extra/2)+'px';
    pod.shell.style.right=(-last.shift-last.extra/2)+'px';
  }
  anim=unsettled?requestAnimationFrame(motion):0;
  if(native)reportRects(unsettled);
}
function magnify(x){hoverX=x;if(!anim){lastTime=performance.now();anim=requestAnimationFrame(motion)}}
function hideTip(){clearTimeout(tipDelay);$('#tip').hidden=true;endGlance()}
function point(e){
  // A magnified weather tile is a scrubber. Its last slot must stay under the pointer.
  if(glance==='weather'){steerGlance(e);return}
  const r=dock.getBoundingClientRect();
  magnify((e.clientX-r.left)/zoom);
  steerGlance(e);
}
dock.addEventListener('pointermove',e=>{if(e.pointerType==='mouse')point(e)});
dock.addEventListener('pointerover',e=>{
  const el=e.target.closest('[data-id]');
  if(!el||e.pointerType!=='mouse')return;
  if(el.contains(e.relatedTarget)){
   if(!el.classList.contains('hosting'))return;
   if(el.querySelector('.source-icon').contains(e.relatedTarget)===!!e.target.closest('.source-icon'))return;
  }
  hideTip();
  if(el.classList.contains('hosting')&&!e.target.closest('.source-icon'))return;
  tipDelay=setTimeout(()=>{
    if(!night.hidden||!horizon.hidden||!modeNotice.hidden||(el.dataset.id==='inbox'&&!peek.hidden)||state.drag||!el.isConnected||state.open||state.fly||state.review)return;
    presentGlance(el)
  },260);
});
dock.addEventListener('pointerout',e=>{
 const item=e.target.closest('[data-id]');
 if(item&&!item.contains(e.relatedTarget))hideTip();
 if(!e.relatedTarget||!dock.contains(e.relatedTarget)){hideTip();magnify(null)}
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
function releaseHover(){hideTip();magnify(null);scheduleSlot()}
dock.addEventListener('pointerleave',()=>scheduleSlot());dock.addEventListener('focusout',()=>scheduleSlot());
function reportRects(live=false){
 if(!native)return;
 if(live===true&&releaseTimer)return;
 clearTimeout(releaseTimer);
 releaseTimer=setTimeout(()=>{
   releaseTimer=0;
   const trays=dock.classList.contains('split')?pods.map(p=>p.shell):[dock];
   const rects=[...trays,...items.map(t=>t.el),panel,fly,peek,recall,modeNotice,returnPoint,...(state.review?[review]:[])].filter(n=>!n.hidden).map(n=>{
     const {x,y,width,height}=n.getBoundingClientRect();return [x,y,width,height];
   });
   post('rects',{rects,trays:trays.length,expanded:!!(state.open||state.fly||state.review)});
 },live===true?32:16);
}
let lastDrag=0;
dock.addEventListener('pointerdown',e=>{
 const el=e.target.closest('[data-id]');if(!el||el.dataset.id==='mode'||el.classList.contains('hosting')||e.button!==0)return;
 const id=el.dataset.id, start=e.clientX;
 function drag(ev){
   if(!state.drag&&Math.abs(start-ev.clientX)<9)return;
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
   const siblings=items.filter(t=>plugins.get(t.id).group===plugins.get(id).group&&t.id!=='mode'&&t.id!==id);
   const sorted=siblings.map(t=>t.id);sorted.splice(siblings.filter(t=>t.center<mouse).length,0,id);
   arrangement().order=sorted.concat(arrangement().order.filter(i=>!sorted.includes(i)));save();renderDock();
  }
 }
 window.addEventListener('pointermove',drag);window.addEventListener('pointerup',drop);window.addEventListener('pointercancel',drop);
});
