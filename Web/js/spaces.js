'use strict';
// The web preview has three known workspaces. macOS reports Space changes,
// but its public notification does not include an absolute desktop number.
const demoSpaces=['all','dev','design'];
let spaceIndex=0,spaceWaiting=false,wheelSum=0,lastWheel=0,spaceEdge=0;
let spaceAnchor;
function spaceDivider(){
 return '<span class="divide"><button class="space-grip" data-action="open" data-arg="spaces" title="切换桌面" aria-label="切换桌面" aria-haspopup="dialog"></button></span>'
}
function paper(){
 const nums=native?['←','•','→']:['1','2','3'];
 return `<div aria-hidden="true" class="space-tape">${nums.map(n=>'<b>'+n+'</b>').join('')}</div>`
}
function spaceCard(){
 const idx=native?1:spaceIndex;
 const roller=`<div class="space-roll" style="--position:${idx}" aria-hidden="true">
  <div class="space-tail">${paper()}</div><div class="space-shaft"><div class="space-aperture">${paper()}</div></div>
 </div>`;
 const step=(dir,label)=>`<button data-action="step" aria-label="${label}" title="${label}" data-arg="${dir}"><svg width="12" height="7" viewBox="0 0 12 7" fill="currentColor"><path d="M1 1Q.4.2 1.6.2H10.4Q11.6.2 11 1L6.8 6Q6 7 5.2 6Z"/></svg></button>`;
 return `<div class="space-control">${roller}<div class="space-keys">${step(-1,'上一个桌面')}${step(1,'下一个桌面')}</div>
 <div class="space-meta" aria-live="polite"><strong></strong><span></span></div>${round('close','x','关闭')}</div>`
}
function paintSpace(message=''){
 if(state.open!=='spaces')return;
 const roller=$('.space-roll');
 roller.style.setProperty('--position',native?1:spaceIndex);
 $('.space-meta strong').textContent=native?'切换桌面':'桌面 '+(spaceIndex+1)+' · '+modes[demoSpaces[spaceIndex]][0];
 $('.space-meta span').textContent=message||(native?(spaceWaiting?'等待系统切换…':'使用 ⌃ ← 或 ⌃ →'):'演示 · 滚动或按 ↑ ↓');
 for(const btn of $$('.space-keys button')){
  const i=spaceIndex+Number(btn.dataset.arg);
  btn.disabled=native?spaceWaiting:i<0||i>=demoSpaces.length
 }
}
function stepSpace(dir){
 if(state.open!=='spaces'||![-1,1].includes(dir)||spaceWaiting)return;
 if(native){
   spaceWaiting=true;
   paintSpace();
   post('space',{direction:dir});
   return
 }
 const next=spaceIndex+dir;
 if(next<0||next>=demoSpaces.length)return;
 spaceIndex=next;
 if(prefs.mode!=='focus'){
   prefs.mode=demoSpaces[next];
   save();renderDock(true);menubar()
 }
 paintSpace(prefs.mode==='focus'?'专注期间保留布局':'');
}
function spaceResult(data){
 spaceWaiting=false;
 if(state.open!=='spaces')return;
 paintSpace(data.text||'');
 const roller=$('.space-roll');
 if(data.access===false)$('.space-meta span').innerHTML=act('connect','点此允许辅助功能','access','access-link');
 if(data.ok&&!reduce()){
   for(const tape of roller.querySelectorAll('.space-tape')){
    tape.animate([{translate:'0 0'},{translate:'0 '+(-data.direction*50)+'px',offset:.64},{translate:'0 0'}],
     {duration:460,easing:'cubic-bezier(.17,.79,.23,1)'})
   }
 }
}
function scrollSpaces(e){
 const grip=!!e.target.closest('.space-grip');
 if((!grip&&(state.open!=='spaces'||!e.target.closest('.space-control')))||state.review||e.ctrlKey||e.metaKey||e.altKey||!e.deltaY||Math.abs(e.deltaX)>Math.abs(e.deltaY))return;
 e.preventDefault();
 const now=performance.now();
 const gap=now-lastWheel;lastWheel=now;
 if(gap>170)wheelSum=0;
 if(now<spaceEdge||(gap<=170&&wheelSum===null))return;
 wheelSum+=e.deltaY*(e.deltaMode?24:1);
 if(Math.abs(wheelSum)<25)return;
 if(grip&&(signalDemo||rehearsal)){
   sampleResult(wheelSum<0?'切到左侧桌面':'切到右侧桌面');wheelSum=null;spaceEdge=now+410;return
 }
 if(grip&&state.open!=='spaces')show('spaces');
 stepSpace(Math.sign(wheelSum));wheelSum=null;spaceEdge=now+410
}
panel.addEventListener('wheel',scrollSpaces,{passive:false});
dock.addEventListener('wheel',scrollSpaces,{passive:false});
document.addEventListener('keydown',e=>{
 if(state.open!=='spaces'||e.ctrlKey||e.metaKey||e.altKey)return;
 if(!['ArrowDown','ArrowUp','ArrowLeft','ArrowRight'].includes(e.key))return;
 e.preventDefault();
 if(!e.repeat)stepSpace(['ArrowUp','ArrowLeft'].includes(e.key)?-1:1)
},true);
// The action stays still. A light under its glass follows the pointer.
dock.addEventListener('pointermove',e=>{
 const go=e.target.closest('.brief-go');
 if(!go||reduce())return;
 const r=go.getBoundingClientRect();
 go.style.setProperty('--glint',100*(e.clientX-r.x)/r.width+'%')
});
