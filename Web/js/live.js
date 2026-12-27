'use strict';
// Compare screen positions before and after layout in physical pixels.
function measureTiles(){
 const snapshot=new Map(items.filter(t=>t.el.offsetWidth).map(t=>[t.id,(t.el.querySelector('.source-icon')||t.el).getBoundingClientRect()]))
 snapshot.owner=dock.querySelector('[data-growth]')?.dataset.id;
 snapshot.host=inlineItem?keyOf(inlineItem):'';
 snapshot.trace=dock.querySelector('.growth-detail');
 snapshot.cell=dock.querySelector('.power-shell');
 snapshot.glass=dock.querySelector('.base-glass')?.getBoundingClientRect();
 return snapshot
}
// Retract the old art inside the slot as the adjacent apps return. It has
// no controls, owns no layout space and disappears even on an interruption.
function retractStatus(before,after){
 if(narrow())return;
 const shrink=(parent,face,cls,frames,duration)=>{
   const ink=document.createElement('span');
   ink.className='retract '+cls;
   ink.setAttribute('aria-hidden','true');ink.inert=true;
   ink.append(face);parent.prepend(ink);
   const motion=ink.animate(frames,{duration,easing:'cubic-bezier(.21,.84,.23,1)',fill:'both'});
   motion.onfinish=motion.oncancel=()=>ink.remove()
 };
 if(before.trace&&before.owner&&!after.owner&&nodeFor(before.owner)){
  const app=nodeFor(before.owner);
  shrink(app,before.trace,'old-trace',[
    {clipPath:'inset(0 0 0 0 round 0 18px 18px 0)',opacity:1},
    {clipPath:'inset(0 100% 0 0 round 0 18px 18px 0)',opacity:0}
  ],365)
 }
 if(before.cell&&!after.cell&&before.get('energy')){
  const old=before.get('energy'),box=dock.getBoundingClientRect();
  const x=(old.x-box.x)/zoom-1;
  shrink(dock,before.cell,'old-cell',[
    {translate:x+'px 0',clipPath:'inset(0 0 round 18px)',opacity:1},
    {translate:x+'px 0',clipPath:'inset(0 50% round 18px)',opacity:0}
  ],259)
 }
}
function travelTiles(before){
 const after=measureTiles();
 retractStatus(before,after);
 const a0=before.glass,b0=after.glass;
 if(a0?.width&&b0?.width&&Math.abs(a0.width-b0.width)>.5){
   const ratio=a0.width/b0.width;
   dock.querySelector('.base-glass').animate([
    {transform:'scaleX('+ratio+')',borderRadius:(30/ratio)+'px / 30px'},
    {transform:'none',borderRadius:'30px'}
   ],{duration:430,easing:'cubic-bezier(.22,.84,.22,1.06)'})
 }
 for(const t of items){
  const a=before.get(t.id),b=after.get(t.id);if(!b)continue;
  const dx=a?(a.left-b.left+(a.width-b.width)/2)/zoom:0;
  const start=a?{translate:dx+'px 0',opacity:1}:{translate:'0 0',opacity:0};
  if(t.el.classList.contains('flagged')&&before.host!==after.host){
   const ease='cubic-bezier(.19,.83,.27,1)';
   t.el.querySelector('.brief-go').animate([{opacity:0,translate:'0 4px'},{opacity:1,translate:'0 0'}],{duration:285,fill:'backwards',easing:ease});
  }
  if(t.id==='energy'&&!a){
    t.el.animate([{clipPath:'inset(0 50% round 18px)'},{clipPath:'inset(-6px -6px round 18px)'}],
       {duration:395,fill:'backwards',easing:'cubic-bezier(.21,.84,.21,1)'})
  }
  if(t.id===signals.owner&&before.owner!==t.id){
    t.el.animate([{clipPath:'inset(-14px '+(growthWidth-2)+'px -14px -14px round 22px)'},{clipPath:'inset(-14px round 22px)'}],{duration:450,easing:'cubic-bezier(.22,.84,.22,1)'});
    t.el.querySelector('.growth-tail')?.animate([{translate:'-22px 0',opacity:0},{translate:'0 0',opacity:1}],{duration:390,delay:46,fill:'backwards',easing:'cubic-bezier(.22,.84,.22,1)'})
  }
  t.el.animate([start,{opacity:1}],{duration:a?430:360,delay:a?0:64,fill:'backwards',easing:'cubic-bezier(.22,.84,.22,1.06)'})
 }
 for(const p of pods)p.shell.animate([{opacity:.55},{opacity:1}],{duration:320})
}
function waves(){
 // A full wavelength is 80 units. Ripples never change the measured fill height.
 return [0,1].map(i=>`<svg class="meniscus" viewBox="0 0 160 96" preserveAspectRatio="none" aria-hidden="true"><path fill="currentColor" stroke="${i?'#e1f6ff':'#afcfdd'}" stroke-width="1.1" d="M0 8q20 ${i?-7:7} 40 0t40 0t40 0t40 0V100H0Z"/></svg>`).join('')
}
const resetAt=d=>d.reset?new Date(d.reset*1000).toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit',hour12:false}):'';
function describeTile(el,id){
 let text=names(id);
 if(desks[id])text+='，'+deskDescription(id);
 const d=state.codex,w=state.weather;
 const build=progressFor(id);if(build)text+='，'+build.value+' '+percent(build.progress);
 if(id==='codex')text+='，'+(d.remaining==null?'暂无额度数据':'剩余 '+percent(d.remaining))+'，'+taskCount(d)+' 项运行中';
 if(id==='chrome'&&state.tabs?.length)text+=(state.automatic?'，自动发现 ':'，已关注 ')+state.tabs.length+' 个标签页';
 if(id==='idea'&&state.idea)text+='，'+ideStatus();
 if(id==='system')text+='，CPU '+percent(state.cpu);
 if(id==='weather'&&w){
   text+='，'+w.city+' '+temp(w.temp)+'°，'+weatherCue(w)+'。按上方向键查看逐小时预报';
   el.setAttribute('aria-keyshortcuts','ArrowUp')
 }
 if(id==='inbox')text+='，现在 '+rowsFor('now').length+' 项，稍后 '+rowsFor('later').length+' 项，已暂缓 '+state.snooze.length+' 项';
 if(state.hot.includes(id)&&prefs.showHeat)text+='，持续高负载';
 el.setAttribute('aria-label',text)
}
function codexTile(){
 const d=state.codex,level=clamped(d.remaining??0,0,100);
 return `<span class="widget reservoir"><span class="water-icon" data-low="${level<27}" style="--level:${level}%">
 ${art('codex')}<span class="water" ${level?'':'hidden'}>${waves()}</span>
</span></span>`
}
function updateQuota(el){
 const d=state.codex,glass=el.querySelector('.water-icon');if(!glass)return false;
 const level=clamped(d.remaining??0,0,100);
 glass.dataset.low=String(level<27);
 const from=parseFloat(glass.style.getPropertyValue('--level'))||0;
 if(from!==level){
   const liquid=glass.querySelector('.water');
   const current=liquid.hidden||!glass.clientHeight?0:parseFloat(getComputedStyle(liquid).height)/glass.clientHeight*100;
   liquid.hidden=false;
   glass.style.setProperty('--level',level+'%');
   if(!reduce())settleWater(glass,current,level);else liquid.hidden=!level
 }
 syncWork(el.closest('.item'));
 if(glance==='codex')$('#tip').innerHTML=quotaGlance(d);
 return true
}
function quotaGlance(d){
 const left=d.remaining==null?'Codex':'剩余 '+percent(d.remaining);
 const reset=d.remaining==null?'暂无额度数据':d.reset?remainingTime(d.reset):'暂无重置时间';
 const t=inlineItem?.app==='codex'?inlineItem:null;
 const tasks=t?d.tasks.filter(job=>(!t.taskID||job.id!==t.taskID)&&t.id!=='local.codex.'+job.id):d.tasks;
 const caption=t?.id.startsWith('local.codex.')?t.label.replace(/^Codex · /,''):t?.title;
 return (t?`<div class="pending-caption">${icon('bell',14)}${esc(caption)}</div>`:'')+`<div class="glance-title">${left}<small>${esc(reset)}</small></div>${tasks.slice(0,3).map(t=>`<div class="mini-task">${taskSymbol(t)}<span>${esc(t.title)}</span><small>${t.waiting?'等你确认':t.progress==null?'运行中':percent(t.progress)}</small></div>`).join('')}`
}
function spark(series,animated=false,capacity=40){
 const n=series.length;
 if(!n)return '';
 const x=i=>+(100-(n-1-i)*100/Math.max(1,capacity-1)).toFixed(2);
 const y=i=>+(28-.25*clamped(series[i],0,100)).toFixed(2);
 let path=`M${x(0)},${y(0)}`;
 for(let i=1;i<n;i++){
   const c=(x(i)+x(i-1))/2;
   path+=`C${c} ${y(i-1)} ${c} ${y(i)} ${x(i)} ${y(i)}`
 }
 const tag='spark'+(++artSequence);
 return `<svg viewBox="0 0 100 31" class="scope" preserveAspectRatio="none" aria-hidden="true"><defs><linearGradient id="${tag}" x2="0" y2="1"><stop stop-color="currentColor" stop-opacity=".45"/><stop offset="1" stop-color="currentColor" stop-opacity=".02"/></linearGradient></defs>
 <g class="${animated?'advance':''}"><path d="${path}V33H${x(0)}Z" fill="url(#${tag})"/><path fill="none" stroke="currentColor" stroke-linejoin="round" stroke-linecap="round" vector-effect="non-scaling-stroke" stroke-width="1.4" d="${path}"/><circle cx="100" cy="${y(n-1)}" r="2.1" fill="var(--spark-tip,#f3fafd)" stroke="currentColor" stroke-width="1.3"/></g></svg>`
}
function systemTile(){
 return `<span class="widget system telemetry"><span>CPU <b>${percent(state.cpu)}</b></span><i>${spark(state.history)}</i></span>`
}
function updateTrace(el){
 const meter=el.querySelector('.telemetry');
 if(!meter||!meter.offsetWidth)return false;
 meter.querySelector('b').textContent=percent(state.cpu);
 meter.querySelector('i').innerHTML=spark(state.history,true);

 return true
}
// Weather follows the selected sample. Local daylight comes from Open-Meteo.
const ridges=[
 'M-8 51L8 37 16 41 28 31 35 39 39 37 49 45 58 36 71 43 83 34 91 39 97 37 103 40 113 34 124 37 136 32 155 42V69H-8Z',
 'M-8 47Q6 42 15 44L29 39 43 49 51 47 66 52 84 47 95 45 103 46 114 43 129 40 138 35 156 34V69H-8Z',
 'M-8 42L14 48 27 50 42 51 58 54 72 57 92 56 104 53 122 48 132 44 140 41 155 40V69H-8Z'
];
function sceneKind(w){
 if(!w.day)return 'night';
 if(w.code>=3)return 'overcast';
 const hr=parseInt(w.time,10);
 return hr>=17||hr<=6?'amber':'day'
}
function landscape(){
 const firs=Array.from({length:24},(_,i)=>{
  const x=84+i*3,y=61-Math.pow(i/5,1.8),h=3+(i*17%9)*(.4+i/24);
  return `<path d="M${x} ${y-h}l-1.7 ${h*.65}h1l-2 ${h*.52}h5.4l-2 -${h*.52}h1Z"/>`
 }).join('');
 return `<span class="landscape" aria-hidden="true">
 <span class="starlets"></span><i class="sun"></i><i class="wisp"></i>
 <svg viewBox="0 0 148 66" preserveAspectRatio="none">${ridges.map((r,i)=>`<path d="${r}" fill="var(--hill${i})"/>`).join('')}<g fill="var(--hill2)">${firs}</g>
 <path d="M0 59Q66 62 116 55L148 47V66H0Z" fill="#08285073"/></svg><i class="shower"></i></span>`
}
const cloudiness=w=>w.code>48?'rain':w.code>0?'cloud':'clear';
// Forecast codes, unlike precipitation probability, distinguish rain from snow.
function weatherCue(w){
 if(!w||w.code==null)return '';
 if(w.code>=49)return weatherName(w.code);
 const wet=w.hours?.slice(1).find(h=>h.code>=49);
 if(!wet)return weatherName(w.code);
 return wet.time.slice(0,2)+' 时'+weatherName(wet.code)
}
function hourlyGlance(w){
 const hours=w.hours||[];
 const rain=hours.some(h=>h.rain!=null);
 const slots=hours.map((h,i)=>{
    const v=rain?h.rain:h.temp;
    const y=v==null?0:rain?clamped(v,0,100):clamped(50+4*(v-w.temp),5,100);
    return `<span class="hour-slot" data-on="${i===0}"><i class="column" data-missing="${v==null}" style="--amount:${y}%"></i><small>${i?esc(h.time.slice(0,2)):'现在'}</small></span>`
 }).join('');
 return `<div class="glance-title"><strong class="sky-caption ${rain?'rain-chance':''}"></strong><small>${w.sample?'示例 · ':''}${esc(w.city)}</small></div>${slots?`<div class="hours hour-profile ${rain?'':'dry'}">${slots}</div>`:''}`
}
function inspectHour(i){
 const w=state.weather;
 if(!w)return;
 const h=i&&w.hours?.[i]||w;
 const desc=(i?h.time:'现在')+'    '+(h.rain==null?weatherName(h.code)+' '+temp(h.temp)+'°':'降水概率 '+percent(h.rain));
 const label=$('#tip .sky-caption');
 if(label)label.textContent=desc;
 const el=nodeFor('weather');
 el?.setAttribute('aria-label',w.city+' '+desc+'，'+temp(h.temp)+'°')
}
function weatherTile(){
 const w=state.weather||{code:1,day:true};
 return `<span class="widget vista" data-sky="${sceneKind(w)}" data-code="${cloudiness(w)}">
 ${landscape()}<span class="city">${esc(w.city||'天气')}</span><b class="degrees">${w.temp==null?'<span class="weather-add">'+icon('plus',17)+'</span>':temp(w.temp)+'°'}</b><span class="outlook">${esc(weatherCue(state.weather))}</span></span>`
}
function hourStrip(w){
 if(!w?.hours||w.hours.length<2)return '';
 const showRain=w.hours.some(x=>x.rain!=null);
 return `<div class="hours">${w.hours.map((h,i)=>`<span class="hour-slot" data-on="${!i}"><small>${i?esc(h.time.slice(0,2))+' 时':'现在'}</small><i class="sky-mark ${h.code>48?'wet':!h.day?'lunar':h.code>1?'gray':''}"></i><b>${temp(h.temp)}°</b>${showRain?`<span class="rain-chance">${percent(h.rain)}</span>`:''}</span>`).join('')}</div>`
}
function setHour(i){
 const w=state.weather,el=nodeFor('weather')?.querySelector('.vista');
 if(!w)return;
 const h=(i&&w.hours?.[i])||w;
 if(el){
   el.dataset.sky=sceneKind(h);
   el.dataset.code=cloudiness(h);
   el.querySelector('.city').textContent=i?h.time:w.city;
   el.querySelector('.degrees').textContent=temp(h.temp)+'°';
   el.querySelector('.outlook').textContent=i?weatherName(h.code):weatherCue(w);
 }else updateDial(nodeFor('weather'),'weather',h);
 $$('#tip .hour-slot').forEach((slot,j)=>slot.dataset.on=String(i===j));
 inspectHour(i)
}

function externalTile(item){
 if(!item)return '';
 const tone=['mint','ice','amber','iris'].includes(item.tone)?item.tone:'iris';
 const kind=['trend','ring'].includes(item.presentation)?item.presentation:'bar';
 const number=Number.isFinite(item.progress)?clamped(item.progress,0,100):null;
 const series=Array.isArray(item.samples)?item.samples.slice(-40).map(n=>Number.isFinite(n)?clamped(n,0,100):0):[];
 const text=`<small>${esc(item.name)}</small><b>${esc(item.value)}</b>`;
 const graphic=kind==='ring'?ring(number):kind==='trend'?spark(series,false,series.length):number!=null?`<i><em style="width:${number}%"></em></i>`:'';
 return `<span class="widget extension" data-tone="${tone}" data-kind="${kind}">${text}${graphic}</span>`
}

function settleWater(glass,from,to){
 const water=glass.querySelector('.water');
 const kick=clamped((to-from)*.083,-7,7);
 water.getAnimations().forEach(a=>a.cancel());
 const settle=water.animate([
    {height:from+'%',transform:'skewY(0)',offset:0},
    {height:clamped(to+kick*.64,0,100)+'%',transform:`skewY(${kick}deg)`,offset:.52},
    {height:clamped(to-kick*.26,0,100)+'%',transform:`skewY(${-kick*.4}deg)`,offset:.76},
    {height:to+'%',transform:'skewY(0)'}
 ],{duration:900,easing:'cubic-bezier(.26,.73,.31,1)'})
 settle.onfinish=()=>{water.hidden=!to}
}
