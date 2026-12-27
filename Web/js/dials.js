'use strict';
// 100-unit faces. The same renderer drives the preview, forecast scrub and live readings.
const circularIds=['codex','weather','clock','system'];
const dialSymbol='<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M5 19a10 10 0 1 1 14 0" opacity=".4"/><path d="M5 19A10 10 0 0 1 14 2.2"/><circle cx="16.8" cy="3.2" r="1.4" fill="currentColor"/><path d="M12 10v5M9.5 12.5h5"/></svg>';
// Rounded monoline numerals share their cap height and advance on macOS and Chromium.
const digits=[
 'M0 -13C-12 -13 -12 13 0 13S12 -13 0 -13Z',
 'M-5 -8L1 -13V13',
 'M-8 -6C-6 -17 10 -14 7 -4Q6 0 -8 12.6H8',
 'M-7 -7C-5 -16 8 -14 7 -6Q6.6 -1 0 -.7C12 -1 11 13 .1 13Q-6 13 -8 7',
 'M5 13V-12.4H3L-9 5H9',
 'M7 -12.5H-6.3L-7.2 -.6C-.8 -6.8 9 -3.2 8 5.4C7.2 15.3 -6.2 15 -8 7.9',
 'M7 -8C3 -16 -9 -16 -8.7 2C-8.7 16.7 8.4 16.1 8.4 4.9C8.4 -5 -5 -6.6 -8.2 2.3',
 'M-8 -12.6H8L-4.6 13',
 'M0 -.9C-10 -.9 -9.2 -13 0 -13S10 -.9 0 -.9C-11.8 -.9 -10.8 13 0 13S11.8 -.9 0 -.9Z',
 'M-7 8C-3 16 9 16 8.7 -2C8.7 -16.7 -8.4 -16.1 -8.4 -4.9C-8.4 5 5 6.6 8.2 -2.3'
];
const svgNS='http://www.w3.org/2000/svg';
const typeSpec=document.createElementNS(svgNS,'svg');
typeSpec.setAttribute('aria-hidden','true');
typeSpec.style.cssText='position:absolute;width:0;height:0;overflow:hidden;pointer-events:none';
typeSpec.innerHTML=`<defs>${digits.map((d,i)=>`<path id="digit${i}" d="${d}"/>`).join('')}
 <linearGradient id="rollFade" x2="0" y2="1"><stop stop-color="#fff" stop-opacity="0"/><stop offset=".205" stop-color="#fff"/><stop offset=".795" stop-color="#fff"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>
 <mask id="falloff" x="-64" y="-25" width="128" height="50" maskUnits="userSpaceOnUse"><rect x="-64" y="-25" width="128" height="50" fill="url(#rollFade)"/></mask>
 <filter id="roll-softness" x="-35%" width="170%" y="-35%" height="170%" color-interpolation-filters="sRGB"><feGaussianBlur stdDeviation=".58 1.45"/></filter>
 <path id="digitBlank" d="M-6 0H6"/><path id="digitColon" d="M0 -5v.1M0 5v.1"/>
 <path id="pct" d="M-4 6L4 -6M-2.6 -6a2 2 0 1 0 0 4a2 2 0 1 0 0 -4M2.6 2a2 2 0 1 0 0 4a2 2 0 1 0 0 -4"/>
</defs>`;
document.body.append(typeSpec);

const energy=[[0,'#63869e'],[.6,'#aed3e1'],[.8,'#e2e0d0'],[1,'#ffb77e']];
function cpuColor(v){
 const i=Math.max(1,energy.findIndex(([t])=>v<=t));
 const [a,lo]=energy[i-1],[b,hi]=energy[i];
 return 'rgb('+[1,3,5].map(pos=>{
   const x=parseInt(lo.slice(pos,pos+2),16),y=parseInt(hi.slice(pos,pos+2),16);
   return Math.round(x+(y-x)*(v-a)/(b-a))
 }).join(',')+')'
}
const polar=(radius,a)=>[50+radius*Math.sin(a*Math.PI/180),50-radius*Math.cos(a*Math.PI/180)];
function dialScale(id,key){
 if(id==='clock')return `<g class="runway">${Array.from({length:37},(_,i)=>{
   const [x,y]=polar(39,-135+7.5*i);
   return `<circle cx="${x}" cy="${y}" r="2.08" fill="var(--track)"/>`
 }).join('')}</g><g class="marker">
 <path transform="translate(50 11)" d="M8 0Q8 -1.55 4 -1.55L2 -1.55L-1.6 -7H-3.6L-2.5 -1.55L-5.2 -1.1L-6.9 -3.2H-8L-7.25 0L-8 3.2H-6.9L-5.2 1.1L-2.5 1.55L-3.6 7H-1.6L2 1.55H4Q8 1.55 8 0" fill="var(--ink)" stroke="var(--face)" stroke-width="2.7" paint-order="stroke" stroke-linejoin="round"/></g>`;
 const cpu=id==='system';
 const scale=cpu?'':`<circle cx="50" cy="50" r="39" fill="none" stroke="var(--track)" stroke-width="5.8" stroke-linecap="round" pathLength="100" stroke-dasharray="75 100" transform="rotate(135 50 50)"/>
 <circle class="sweep" cx="50" cy="50" r="39" fill="none" stroke="url(#${key})" stroke-width="5.8" stroke-linecap="round" pathLength="100" transform="rotate(135 50 50)"/>`;
 return `${scale}<g class="marker"><circle cx="50" cy="11" r="4.85" fill="var(--pin)" stroke="var(--face)" stroke-width="2.45"/></g>`
}
function dialFooter(id){
 switch(id){
  case 'codex':return `<g class="task-stamp"><path d="M36 72l5.7 4.7-5.7 4.7M44 81.5h5.6" stroke="var(--blue)" stroke-linecap="round" stroke-linejoin="round" fill="none" stroke-width="2.9"/><text x="60" y="82.7" font-size="17" font-weight="600"></text></g>`;
  case 'system':return `<text x="50" y="82" font-size="14.5" letter-spacing=".3" font-weight="610">CPU</text>`;
  case 'clock':return `<path d="M56.4 77.6a7.4 7.4 0 0 1-9.5-9.1 7.7 7.7 0 1 0 9.5 9.1Z" fill="var(--blue)"/><path d="M54 66q.6 4 3.8 4.1Q54.6 71 54 74q-.5-3.1-3.7-3.9Q53.4 70 54 66"/>`;
  case 'weather':return `<g class="umbrella"><path d="M40 76.5a10.1 10.1 0 0 1 20 0Q57 74 55 76.5Q52 74 50 76.5Q47 74 45 76.5Q42 74 40 76.5"/><path d="M50 65v18c0 4.1-5 4.1-5 .6" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"/></g>`;
 }
}
function dialFace(id){
 const key='scale'+(++artSequence);
 const rain=id==='weather';
 const color=rain?['#607b9b','#acdafe']:['#668e9e','#c6f2ef'];
 return `<span class="mini-dial" data-metric="${id}" aria-hidden="true">
  ${id==='system'?`<span class="spectrum" style="background:conic-gradient(from 225deg,${energy.map(([v,c])=>c+' '+v*270+'deg').join(',')},transparent 270deg)"></span>`:''}
  <svg viewBox="0 0 100 100" fill="currentColor">
    <defs><linearGradient id="${key}" x1="100%" y1="0%" x2="0%" y2="0%"><stop stop-color="${color[0]}"/><stop offset="1" stop-color="${color[1]}"/></linearGradient>
    </defs>
    ${rain?`<g class="sprinkle">${Array.from({length:14},(_,i)=>`<path d="M${31+(i*17)%43} 20l-.69 4.5" style="animation-delay:-${(i*173)%997}ms;animation-duration:${620+(i*71)%350}ms"/>`).join('')}</g>`:''}
    ${dialScale(id,key)}
    <g class="reels" stroke="currentColor" fill="none" stroke-width="3.16" stroke-linecap="round" stroke-linejoin="round" mask="url(#falloff)"></g>
    ${dialFooter(id)}
  </svg></span>`
}

// Carry over only the wheels that change. A rapid reversal uses the displayed position.
function rollDigits(el,value,timer){
 const n=value==null?null:Math.max(0,value),lo=Math.floor(n),hi=Math.ceil(n);
 const mix=n==null?0:smoothstep(n-lo,.27,.73);
 const label=v=>n==null?'–':timer&&hi>=60?Math.floor(v/60)+':'+String(v%60).padStart(2,'0'):String(v);
 const from=label(lo),to=label(hi);
 if(from.length!==to.length){rollDigits(el,Math.round(value),timer);return}
 const pc=!timer&&n!=null;
 const count=Math.max(from.length,to.length);
 const width=count*22.6-2-(from.includes(':')?12:0)+(pc?15:0);
 const ratio=Math.min(timer?1.1:.926,(timer?62:53)/width);
 const reels=el.querySelector('.reels');
 const layout=count+'-'+pc+'-'+from.includes(':');
 if(reels.dataset.layout!==layout){
   reels.dataset.layout=layout;
   reels.setAttribute('transform',`translate(50 48.5) scale(${ratio})`);
   let x=-width/2;
   reels.innerHTML=Array.from({length:count},(_,i)=>{
     const colon=from[i]===':';
     const offset=x+(colon?4.3:10.3);x+=colon?10.6:22.6;
     return `<g transform="translate(${offset} 0)"><use/><use/></g>`
   }).join('')+(pc?`<use href="#pct" stroke-width="1.95" x="${width/2-4.9}" y="6.9"/>`:'')
 }
 const glyph=c=>c===':'?'Colon':c==='–'?'Blank':c;
 const a=from.padStart(count),b=to.padStart(count);
 for(let i=0;i<count;i++){
   const box=reels.children[i],active=a[i]!==b[i];
   box.classList.toggle('turning',active&&mix>.06&&mix<.94);
   for(let j=0;j<=1;j++){
     const use=box.children[j],c=j?b[i]:a[i];
     if(c===' '||(j&&!active)){use.setAttribute('opacity',0);continue}
     const y=active?mix-j:0;
     use.setAttribute('href','#digit'+glyph(c));
     use.setAttribute('opacity',(1-Math.abs(y))**1.25);
     use.setAttribute('transform',`translate(0 ${-y*21.5})`)
   }
 }
}


function paintDial(face,reading,animate=true){
 const id=face.dataset.metric,{value,tasks}=reading;
 const t=clamped(reading.travel??value/100,0,1),valid=value!=null;
 const prev=face.reading;
 face.reading=reading;
 if(!prev||prev.value!==value)rollDigits(face,value,id==='clock');
 if(!prev||prev.tasks!==tasks){
   const label=face.querySelector('.task-stamp text');
   if(label){
     label.setAttribute('font-size',tasks>9?'13':'17');
     label.textContent=tasks==null?'–':tasks>9?'9+':tasks;
     label.getAnimations().forEach(a=>a.cancel());
     if(prev&&animate&&!reduce())label.animate([{opacity:.25,translate:'0 4px'},{opacity:1,translate:'none'}],{duration:260,easing:'ease-out'})
   }
 }
 if(prev&&prev.value===value&&prev.travel===reading.travel)return;
 face.classList.toggle('unknown',!valid);
 face.querySelector('.marker').setAttribute('transform',`rotate(${t*270-135} 50 50)`);
 if(id==='clock'){
    const passed=Math.ceil(t*36);
    if(face.passed!==passed){
     face.querySelectorAll('.runway circle').forEach((dot,i)=>dot.setAttribute('fill',i<passed?'var(--blue)':'var(--track)'));
     face.passed=passed
    }
 }else if(id==='system'){
    face.style.setProperty('--pin',cpuColor(t));
 }else{
    face.querySelector('.sweep').setAttribute('stroke-dasharray',t*75+' 100');
    if(id==='weather'){
      const drops=face.querySelector('.sprinkle');
      drops.style.opacity=reduce()?0:smoothstep(t,.25,.82)*.65;
      drops.toggleAttribute('data-dry',t<=.25)
    }
 }
}
function glideDial(face,reading,immediate=false){
 const {value,travel}=reading,from=face.reading;
 if(!immediate&&face.goal&&Object.keys(reading).every(k=>reading[k]===face.goal[k]))return;
 cancelAnimationFrame(face.frame);
 face.goal=reading;
 if(immediate||reduce()||document.hidden||value==null||from?.value==null||value===from.value){
   paintDial(face,reading);return
 }
 const start=performance.now(),timed=travel!=null;
 const duration=timed?970:face.dataset.metric==='weather'?310:clamped(320+Math.abs(value-from.value)*18,360,1260);
 function frame(now){
   if(!face.isConnected)return;
   const elapsed=clamped((now-start)/duration,0,1);
   if(elapsed>=1||reduce()){paintDial(face,reading);return}
   const ease=smoothstep(elapsed,0,timed ? .27 : 1);
   paintDial(face,{...reading,value:from.value+(value-from.value)*ease,
     travel:timed?from.travel+(travel-from.travel)*elapsed:undefined});
   face.frame=requestAnimationFrame(frame)
 }
 face.frame=requestAnimationFrame(frame)
}
function updateDial(el,id,hour,immediate=false){
 const face=el?.querySelector('.mini-dial:not(.landing)');if(!face)return false;
 const n=val=>Number.isFinite(val)?Math.round(clamped(val,0,100)):null;
 let reading,description;
 switch(id){
   case 'codex':{
     const value=n(state.codex.remaining),tasks=native&&!prefs.codex?null:state.codex.tasks.length;
     reading={value,tasks};
     description=`${value==null?'额度未连接':'剩余 '+percent(value)}${tasks==null?'':'，'+tasks+' 项任务运行中'}`;
     break
   }
   case 'system':
     reading={value:n(state.cpu)};
     description=reading.value==null?'等待采样':'CPU '+percent(reading.value);
     if(glance==='system')$('#tip').innerHTML=systemGlance('system');
     break;
   case 'weather':
     reading={value:n((hour||state.weather)?.rain)};
     description=reading.value==null?'暂无降水概率':(hour?.time||'当前')+'降水概率 '+percent(reading.value);break;
   case 'clock':{
     const left=Math.max(0,(state.focusUntil-Date.now())/1000);
     reading={value:Math.ceil(left),travel:1-left/1500};
     description='专注剩余 '+timerString();break
   }
 }
 el.setAttribute('aria-label',names(id)+'，'+description);
 glideDial(face,reading,immediate);
 return true
}

function usesDial(id){
 return !(id==='codex'&&native)&&circularIds.includes(id)&&folded(id)&&(id!=='clock'||state.focusUntil>0)
}
function dialOptions(){
 return circularIds.filter(id=>enabled(plugins.get(id)))
}
function setDials(small,animate=true){
 for(const id of dialOptions())arrangement().density[id]=small?'small':'wide';
 apply(animate)
}
function dialSwitch(){
 const ids=dialOptions();
 return ids.length?toggle('roundLayout','圆形组件',ids.every(id=>folded(id))):''
}

// A single eight-second timeline, isolated from app, weather and timer state.
const previewTracks={
 codex:[[0,68],[.6,68],[2.55,52],[3.8,51],[5.9,82],[8,82]],
 weather:[[0,24],[1.35,24],[3.9,78],[5,82],[7.55,32],[8,32]],
 system:[[0,32],[.24,32],[1.94,74],[2.6,68],[4.7,93],[5.25,93],[7.6,28],[8,28]]
};
function dialSample(id,seconds){
 if(id==='clock'){
   const left=8-seconds;
   return {value:Math.min(8,Math.floor(left)+smoothstep(left%1,0,.23)),travel:seconds/8}
 }
 const stops=previewTracks[id];
 let i=1;while(i<stops.length-1&&seconds>stops[i][0])i++;
 const [start,lo]=stops[i-1],[end,hi]=stops[i];
 const value=lo+(hi-lo)*smoothstep(seconds,start,end);
 return id==='codex'?{value,tasks:seconds<2.65?2:seconds<5.2?1:0}:{value}
}
let demoFrame=0,demoTime=0;
function dialsCard(){
 const labels={codex:'Codex 额度',weather:'降水概率',clock:'专注倒计时',system:'CPU 负载'};
 const faces=circularIds.map(id=>`<div class="specimen" role="img">${dialFace(id)}<span>${labels[id]}</span></div>`).join('');
 const ids=dialOptions();
 const use=ids.length?act('adoptDials','应用到'+modes[prefs.mode][0],'','btn primary'):act('open','编辑布局','plugins','btn primary');
 return `<div class="head"><h2>圆形组件</h2><span class="dial-hint">动态示例</span><div class="spacer"></div>${round('close','x','关闭')}</div>
 <div class="specimens">${faces}</div>
 <div class="dial-actions">${round('dialPlay','play','播放')}<input type="range" id="playhead" value="0" min="0" max="8" step=".01" aria-label="预览进度">
 ${use}</div>`
}
function seekDials(seconds,playing=false){
 demoTime=clamped(seconds,0,8);
 $('#playhead').value=demoTime;
 $('#playhead').setAttribute('aria-valuetext',demoTime.toFixed(1)+' 秒，共 8 秒');
 $('#playhead').style.setProperty('--elapsed',demoTime*12.5+'%');
 for(const face of $$('#panel .mini-dial')){
   const sample=dialSample(face.dataset.metric,demoTime);
   if(!playing)sample.value=Math.round(sample.value);
   paintDial(face,sample,playing);
   if(!playing){
     for(const a of face.getAnimations({subtree:true})){
       if(a.animationName==='drops'){a.pause();a.currentTime=demoTime*1000}
       else a.finish()
     }
   }
   const suffix=face.dataset.metric==='clock'?' 秒':'%';
   face.parentElement.setAttribute('aria-label',face.nextElementSibling.textContent+' '+Math.round(sample.value)+suffix+(sample.tasks!=null?'，'+sample.tasks+' 个任务':''))
 }
}
function dialControl(){
 const b=$('#panel [data-action=dialPlay]');if(!b)return;
 b.title=demoFrame?'暂停':demoTime>=8?'重播':'播放';
 b.setAttribute('aria-label',b.title);
 b.innerHTML=icon(demoFrame?'pause':demoTime>=8?'refresh':'play',16)
}
function stopDials(){
 cancelAnimationFrame(demoFrame);demoFrame=0;dialControl()
}
function playDials(restart=false){
 if(demoFrame&&!restart){stopDials();seekDials(demoTime);return}
 stopDials();
 if(restart||demoTime>=8)seekDials(reduce()&&restart?3.8:0);
 if(restart&&reduce())return;
 for(const a of panel.getAnimations({subtree:true}))if(a.animationName==='drops')a.play();
 const start=performance.now()-demoTime*1000;
 function play(now){
   if(state.open!=='dials'){stopDials();return}
   seekDials((now-start)/1000,true);
   if(demoTime>=8)stopDials();
   else demoFrame=requestAnimationFrame(play)
 }
 demoFrame=requestAnimationFrame(play);
 dialControl()
}
function presentDials(){
 playDials(true);
 if(reduce())return;
 panel.animate([{opacity:0,translate:'0 52px',scale:'.81'},{opacity:1,translate:'0 -2px',scale:'1.006',offset:.75},{opacity:1,translate:'none',scale:'1'}],
   {duration:480,easing:'cubic-bezier(.2,.8,.23,1)'});
 $$('#panel .specimen').forEach((el,i)=>el.animate(
   [{opacity:0,transform:'translateY(22px) scale(.84)'},{opacity:1,transform:'none'}],
   {duration:445,delay:42+i*48,fill:'backwards',easing:'cubic-bezier(.15,.85,.22,1.08)'}))
}
function adoptDials(){
 if(reduce()){closePanel();setDials(true);return}
 const panels=$$('#panel .mini-dial').map(face=>({face,id:face.dataset.metric,rect:face.getBoundingClientRect()}));
 const oldShells=pods.map(p=>p.shell.getBoundingClientRect()),before=measureTiles();
 closePanel();setDials(true,false);
 const targets=measureTiles();
 const easing='cubic-bezier(.22,.84,.22,1.06)';
 // Keep the glass edge in phase with neighbouring app icons as the group narrows.
 travelTiles(before);
 pods.forEach(({shell},i)=>{
    const a=oldShells[i],b=shell.getBoundingClientRect();if(!a?.width||!b.width)return;
    const dx=(a.left-b.left+(a.width-b.width)/2)/zoom;
    shell.animate([{transform:`translateX(${dx}px) scaleX(${a.width/b.width})`},{transform:'none'}],{duration:430,easing})
 });
 for(const [i,{face,id,rect:a}] of panels.entries()){
   const el=nodeFor(id),b=targets.get(id);
   if(!b?.width||!el?.classList.contains('compact'))continue;
   el.getAnimations().forEach(a=>a.cancel());
   const dx=(a.left-b.left+(a.width-b.width)/2)/zoom,dy=(a.top-b.top+(a.height-b.height)/2)/zoom;
   const duration=540,delay=i*29;
   // Carry each sample to its socket, then dissolve to the current data.
   face.classList.add('landing');
   const indicator=el.querySelector('.running');
   if(indicator)indicator.animate([{opacity:0},{opacity:1}],{duration:170,delay:375,fill:'backwards'});
   el.querySelector('.tile').append(face);
   const flight=el.animate([
     {translate:`${dx}px ${dy}px`,scale:String(a.width/b.width),transformOrigin:'center',zIndex:3},
     {translate:'0 0',scale:'1',transformOrigin:'center',zIndex:3}
   ],{duration,delay,easing:'cubic-bezier(.24,.71,.18,1.018)',fill:'backwards'});
   face.animate([{opacity:1},{opacity:1,offset:.48},{opacity:0}],{duration,delay,fill:'forwards'});
   flight.onfinish=flight.oncancel=()=>face.remove()
 }
 if(!peek.hidden)peek.animate([{opacity:0,translate:'0 8px',visibility:'hidden'},{opacity:1,translate:'none',visibility:'visible'}],
   {duration:250,delay:510,fill:'backwards',easing:'ease-out'})
}
