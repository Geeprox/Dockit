'use strict';
// The source is always the current weather tile (or the Dockit lens when it is folded away).
// Screen coordinates are recomputed when AppKit expands the passive transparent window.
const horizon=$('#horizon');
let skyFrame=0,skyStart=0,skyView,skyData,skyIndex=-1;
const layers=[
 // centre X, height from bottom, width, entry lag, drift, horizontal flip, opacity
 [.17,.31,.52,.044,.068, 1,.52],[.77,.24,.54,.021,.032,-1,.6],
 [.58,.10,.52,.015,.084,1,.59],[.06,.23,.58,.073,.045,-1,.97],
 [.99,.27,.56,.054,.078,-1,.91],[.27,.02,.65,.084,.03,1,.9],
 [.84,-.01,.82,.107,.053,-1,.98],[-.03,.01,.69,.128,.092,1,1],
 [1.11,.08,.57,.13,.068,-1,1]
];
function buildHorizon(){
 if(horizon.hidden)return;
 const w=innerWidth,h=innerHeight;
 const item=nodeFor('weather')||nodeFor('inbox');
 const r=item.getBoundingClientRect(),base=dock.getBoundingClientRect();
 const x=r.width?r.left+r.width*.66:anchor().x,y=base.top+base.height*.53;
 const usable=base.top,small=w<720;
 const width=Math.min(w*(small?.82:.61),910);
 const hours=skyData.hours,temperatures=hours.map(p=>p.temp);
 const lo=Math.min(...temperatures),hi=Math.max(...temperatures);
 const span=Math.min(usable*.136,96),step=width/(hours.length-1);
 const points=hours.map((v,i)=>({x:w*.5-width*.5+step*i,y:usable*.63+span*((hi+lo)*.5-v.temp)/Math.max(4,hi-lo)}));
 const path=points.map((p,i)=>{
  if(!i)return 'M'+p.x+' '+p.y;
  const prev=points[i-1],mid=(prev.x+p.x)*.5;
  return `C${mid} ${prev.y} ${mid} ${p.y} ${p.x} ${p.y}`
 }).join(' ');
 let seed=1201;
 const random=()=>((seed=Math.imul(1664525,seed)+1013904223|0)>>>0)/4294967296;
 const stars=Array.from({length:Math.min(680,w*.48)},()=>`<circle cx="${w*random()}" cy="${usable*random()}" r="${.24+random()**4*1.12}" fill="#fff" opacity="${.35+random()*.55}"/>`).join('');
 horizon.innerHTML=`<div class="air"><div class="evendockit"></div><div class="night-air"><svg width="100%" height="100%">${stars}</svg></div></div>
 <div class="drifting">${layers.map((l,i)=>`<i class="cumulus c${i}" style="width:${l[2]*Math.min(w,Math.max(usable*1.97,500))}px"></i>`).join('')}</div>
 <div class="forecast-line">
 <svg class="hour-path" width="100%" height="100%" fill="none"><path d="${path}" stroke="#fff" stroke-opacity=".43" stroke-width="1.6" />
 <path class="progress-line" d="${path}" pathLength="1" stroke="#fff7d2" stroke-linecap="round" stroke-width="2.3" stroke-dasharray="1 1"/></svg>
 ${hours.map((v,i)=>`<span class="hour-point" style="left:${points[i].x}px;top:${points[i].y}px"><b>${temp(v.temp)}°</b><i></i><small>${i?esc(v.time):'现在'}</small></span>`).join('')}
 <i class="day-orb"></i></div>
 <div class="city-sky" style="top:${usable*.292}px;--size:${Math.max(42,Math.min(usable*.172,w*.183,150))}px">
 <div>${esc(skyData.city)}<small>${skyData.sample?'示例预报':'逐时天气'}</small></div><strong></strong><span></span></div>`;
 skyView={w,h,x,y,points,usable,clouds:$$('#horizon .cumulus'),line:$('#horizon .forecast-line'),orb:$('#horizon .day-orb'),pointsEl:$$('.hour-point'),lit:$('#horizon .progress-line'),air:$('#horizon .air'),dusk:$('#horizon .evendockit'),dark:$('#horizon .night-air'),title:$('#horizon .city-sky')};
 skyIndex=-1
}
function frameSky(t){
 const {w,h,x,y,points,usable,clouds,line,orb,pointsEl,lit,air,dusk,dark,title}=skyView;
 const ease=(a,b,f)=>a+(b-a)*f;
 const emerge=smoothstep(t,.005,.234),dismiss=smoothstep(t,.82,.995);
 const a=emerge*(1-dismiss);
 const cursor=smoothstep(t,.186,.823)*(points.length-1);
 const i=Math.min(Math.floor(cursor),points.length-2),f=cursor-i;
 const curr=skyData.hours[i],next=skyData.hours[i+1];
 const day=ease(+curr.day,+next.day,f),warm=ease(+(sceneKind(curr)==='amber'),+(sceneKind(next)==='amber'),f);
 const px=ease(points[i].x,points[i+1].x,f*(1.5-1.5*f+f*f));
 const py=ease(points[i].y,points[i+1].y,smoothstep(f,0,1));
 const ix=Math.round(cursor);
 if(ix!==skyIndex){
    skyIndex=ix;const v=skyData.hours[ix];
    const readout=title.querySelector('strong');
    if(readout.textContent&&readout.textContent!==temp(v.temp)+'°'){
      readout.animate([{opacity:.55,transform:'translateY(6px)'},{opacity:1,transform:'translateY(0)'}],{duration:290,easing:'cubic-bezier(.16,.84,.29,1)'});
    }
    readout.textContent=temp(v.temp)+'°';
    title.querySelector('span').textContent=(ix?v.time:'现在')+'　'+weatherName(v.code);
    pointsEl.forEach((el,k)=>el.classList.toggle('chosen-hour',k===ix));
    setHour(ix);
 }
 air.style.opacity=a;dusk.style.opacity=warm;dark.style.opacity=1-day;
 for(let k=0;k<layers.length;k++){
   const [u,v,,lag,drift,flip,opacity]=layers[k];
   const z=smoothstep(t,.002+lag*.83,.24+lag)*(1-smoothstep(t,.8+lag*.55,.986+lag*.08));
   const cx=ease(x,w*(u+drift*(t-.5)),z),cy=ease(y,h-v*usable,z)-Math.sin(z*Math.PI)*.064*h;
   const size=(.065+z*.95)*(1+.035*Math.sin(t*5+k));
   const layer=clouds[k];
   layer.style.opacity=opacity*Math.min(1,z*2.15);
   layer.style.transform=`translate3d(${cx}px,${cy}px,0) translate(-50%,-50%) scale(${size*flip},${size})`;
 }
 const info=smoothstep(t,.138,.276)*(1-smoothstep(t,.786,.902));
 line.style.opacity=info;line.style.transform=`translateY(${(1-info)*50}px)`;
 title.style.opacity=info;title.style.transform=`translate(-50%,-50%) translateY(${(1-info)*46}px) scale(${.88+info*.12})`;
 orb.style.transform=`translate3d(${px}px,${py}px,0) translate(-50%,-50%)`;
 orb.style.setProperty('--day',day);
 lit.style.strokeDashoffset=1-cursor/(points.length-1);
 horizon.style.setProperty('--warm',warm);horizon.style.setProperty('--night',1-day)
}
function stopSky(){
 if(horizon.hidden)return;
 cancelAnimationFrame(skyFrame);
 horizon.hidden=true;horizon.replaceChildren();skyView=undefined;
 setHour(0);
 if(!state.review)post('immersive',{enabled:false});
 syncPeek()
}
function playSky(){
 if(reduce()||!state.weather?.hours||state.weather.hours.length<2){show('weather');return}
 stopNight();stopSky();releaseHover();closePanel();
 if(state.review)foldReview(true);
 skyData=state.weather;
 horizon.hidden=false;syncPeek();
 post('immersive',{enabled:true,passive:true});
 buildHorizon();
 skyStart=performance.now();
 function play(now){
   const t=clamped((now-skyStart)/7400,0,1);
   frameSky(t);
   if(t<1)skyFrame=requestAnimationFrame(play);else stopSky()
 }
 play(skyStart)
}
window.addEventListener('resize',()=>{if(!horizon.hidden)buildHorizon()});
document.addEventListener('pointerdown',stopSky,true);
document.addEventListener('keydown',e=>{
 if(horizon.hidden)return;
 if(e.key==='Escape')e.preventDefault();
 stopSky()
},true);
