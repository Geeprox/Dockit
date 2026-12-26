'use strict';
const peek=$('#peek'),swell=$('#swell'),review=$('#review');
const lanes={now:'现在',later:'稍后',quiet:'静默'};
const rowsFor=lane=>{
 const now=Date.now();
 return state.queue.filter(t=>t.lane===lane).sort((a,b)=>compareNotices(a,b,now))
};
const keyOf=t=>JSON.stringify([t.id,t.title,t.label,t.deadline??null]);
const firstNow=()=>rowsFor('now')[0]||null;
const laneFor=()=>state.snooze.length?'now':Object.keys(lanes).find(l=>rowsFor(l).length)||'now';
let displayed='',mutedPeek='',peekTimeout,tidalFrame;
// Reserve at least two minutes for action when a structured deadline is available.
// Never infer a clock time from notification text.
const recall=$('#recall');
let recallTimer;
function laterPlan(t,quick=false,now=Date.now()){
 const latest=Number.isFinite(t.deadline)?t.deadline-120000:Infinity;
 if(latest-now<15000)return null;
 if(quick&&state.focusUntil>now+15000&&state.focusUntil<=latest){
   return {until:state.focusUntil,label:'专注结束时提醒',focus:true}
 }
 if(latest<now+300000||(quick&&latest<=now+900000)){
   return {until:latest,label:t.id==='msg-31'?'发布前 2 分钟提醒':'截止前 2 分钟提醒'}
 }
 return {until:now+300000,label:'5 分钟后提醒'}
}
function deferButton(t,quick=false){
 const plan=laterPlan(t,quick);
 return plan?act('snooze',plan.label,t.id,quick?'lazy':'btn'):''
}
function hideRecall(){
 clearTimeout(recallTimer);
 if(!recall.hidden){recall.hidden=true;recall.replaceChildren();reportRects()}
}
// Collapse the visible ticket into its real anchor. The outgoing layer never participates
// in layout, hit testing or accessibility and is discarded on interruption.
function tuckReminder(){
 if(reduce()||peek.hidden||document.hidden)return;
 const a=peek.querySelector('.peek-open'),b=nodeFor('inbox')?.getBoundingClientRect();
 if(!a||!b)return;
 const r=a.getBoundingClientRect(),piece=document.createElement('div');
 piece.className='tucking';piece.inert=true;piece.setAttribute('aria-hidden','true');
 piece.append(...a.children);
 Object.assign(piece.style,{top:r.top+'px',left:r.left+'px',width:r.width+'px',height:r.height+'px'});
 document.body.append(piece);
 const x=b.left+b.width/2-r.left-r.width/2,y=b.top+b.height/2-r.top-r.height/2;
 const move=piece.animate([{opacity:1,transform:'none'},
   {opacity:.95,transform:`translate(${x*.48}px,${y*.36}px) scale(.58,.71)`,offset:.5},
   {opacity:0,transform:`translate(${x}px,${y}px) scale(.1,.32)`}
 ],{duration:295,fill:'forwards',easing:'cubic-bezier(.26,.19,.3,1)'});
 move.onfinish=move.oncancel=()=>piece.remove()
}
function showRecall(t,until){
 if(firstNow()||state.open||state.review)return;
 recall.innerHTML=`${icon('check',15)}<span>已暂缓</span>${act('wake','撤销',t.id,'undo-defer')}`;
 recall.setAttribute('aria-label',clockLabel(until)+' 再提醒');
 recall.hidden=false;
 placePeek();reportRects();
 if(!reduce()){
   recall.animate([{opacity:0,translate:'0 6px'},{opacity:1,translate:'0 0'}],{duration:230,delay:150,fill:'backwards',easing:'cubic-bezier(.18,.78,.24,1)'});
   nodeFor('inbox')?.querySelector('.dockit-mark')?.animate([{opacity:.3},{opacity:1}],{duration:310,delay:110,fill:'backwards',easing:'ease-out'})
 }
 clearTimeout(recallTimer);
 recallTimer=setTimeout(function expire(){
   if(recall.matches(':hover,:focus-within')){recallTimer=setTimeout(expire,1000);return}
   hideRecall()
 },6500)
}
// A quiet dockit mark becomes a clock for the nearest postponed item.
function lens(){
 const n=rowsFor('now').length;
 const wake=!n&&state.snooze.length?Math.min(...state.snooze.map(s=>s.until)):0;
 const lines=Array.from({length:7},(_,i)=>`<path style="--i:${i}" opacity="${1-.09*i}" d="M${10+i*.9} ${30+i*2.65} C${25+i*1.7} ${37+i*2.7} ${26+i*1.6} ${9+i*3.1} ${54-i*.8} ${23+i*3}"/>`).join('');
 return `<span class="dockit-mark" aria-hidden="true">${wake?icon('clock',21)+'<b>'+clockLabel(wake)+'</b>':`<svg viewBox="0 0 64 64" fill="none" stroke="currentColor" stroke-linecap="round" stroke-width="1.8">${lines}</svg>`}</span>${n?`<span class="priority">${n}</span>`:''}`
}
function peekCopy(t){
 const label=[t.label,t.title,t.short].filter(Boolean).join('，');
 return `<button class="peek-open" data-action="inbox" aria-label="${esc(label)}，展开接手提醒">${brandIcon(t.app)}<span class="summary"><small>${esc(t.label)}<em>${esc(t.short||'需要接手')}</em></small><strong>${esc(t.title)}</strong></span><span class="expand">${icon('right',15)}</span></button>
 <div class="peek-options"><div>${deferButton(t,true)}${act('take',esc(t.cta||'去处理'),t.id,'now')}</div></div>`
}
function updatePeek(t){
 if(displayed!==keyOf(t)||interacting(peek))return;
 const group=peek.querySelector('.peek-options>div');
 if(!group)return;
 const button=group.querySelector('.lazy'),plan=laterPlan(t,true);
 if(!plan)button?.remove();
 else if(!button)group.insertAdjacentHTML('afterbegin',deferButton(t,true));
 else if(button.textContent!==plan.label)button.textContent=plan.label;
 const stamp=peek.querySelector('em');
 if(stamp.textContent!==(t.short||'需要接手'))stamp.textContent=t.short||'需要接手';
 const buttonLabel=[t.label,t.title,t.short,'展开接手提醒'].filter(Boolean).join('，');
 const open=peek.querySelector('.peek-open');
 if(open.getAttribute('aria-label')!==buttonLabel)open.setAttribute('aria-label',buttonLabel)
}
function anchor(){
 return {x:tileCenter(inlineItem?.app||firstNow()?.app||'inbox'),y:dock.getBoundingClientRect().top+6*zoom};
}
function placePeek(){
 placeReturn();
 if(interacting(peek))return;
 const {x,y}=anchor();
 if(!recall.hidden){
    recall.style.left=clamped(x-recall.offsetWidth/2,10,innerWidth-recall.offsetWidth-10)+'px';
    recall.style.bottom=(innerHeight-y+19*zoom)+'px'
 }
 const core=(peek.firstElementChild?.offsetWidth||peek.offsetWidth)+2;
 const toLeft=innerWidth-core/2-x<240&&!narrow()&&!matchMedia('(hover:none)').matches;
 const base=clamped(x-core/2,10,innerWidth-core-10);
 const left=clamped(base-(toLeft?peek.offsetWidth-core:0),10,innerWidth-peek.offsetWidth-10);
 peek.classList.toggle('to-left',toLeft);
 peek.style.left=left+'px';
 peek.style.bottom=(innerHeight-y+19*zoom)+'px';
 peek.style.setProperty('--pin',clamped(x-left,24,peek.offsetWidth-24)+'px');
 placeModeNotice();
}
function syncPeek(force=false){
 placeReturn();
 const item=firstNow();
 const key=item?keyOf(item):'';
 if(!force&&!state.review&&!state.open&&!state.fly&&interacting(peek)){
  held.peek=true;
  const valid=state.queue.some(t=>t.lane==='now'&&keyOf(t)===displayed);
  for(const b of peek.querySelectorAll('button'))b.disabled=!valid;
  if(!valid){
   const label=peek.querySelector('.summary');
   if(label){label.style.width=label.offsetWidth+'px';label.textContent='来源已变化'}
   displayed=''
  }
  return
 }
 for(const b of peek.querySelectorAll('.peek-options button'))b.disabled=false;
 if(key||state.review||state.open)for(const piece of $$('.tucking'))piece.remove();
 if(!key){mutedPeek='';displayed='';peek.replaceChildren()}
 const blocked=!night.hidden||!horizon.hidden||!item||!prefs.peek||state.open||state.fly||state.review||inlineItem||inlineSource(items.map(t=>plugins.get(t.id)).filter(Boolean))||(!force&&key===mutedPeek);
 peek.hidden=blocked;
 if(!state.snooze.some(s=>recall.querySelector('button')?.dataset.arg===s.t.id)||item||state.open||state.review||state.fly||!horizon.hidden||!night.hidden||!state.snooze.length)hideRecall();
 document.body.classList.toggle('has-peek',!blocked);
 if(blocked){placeReturn();placeModeNotice();reportRects();return}
 acknowledgeCue(item);
 if(displayed===key&&!force)updatePeek(item);
 if(displayed!==key||force){
   displayed=key;
   peek.innerHTML=peekCopy(item);
   if(!reduce()){
     peek.getAnimations().forEach(a=>a.cancel());
     peek.animate([
       {clipPath:'inset(72% 35% 0 35% round 28px)',opacity:0},
       {clipPath:'inset(12% 6% 0 6% round 25px)',opacity:.96,offset:.55},
       {clipPath:'inset(-30% -20% -30% -20% round 23px)',opacity:1}
     ],{duration:330,easing:'cubic-bezier(.16,.73,.22,1)'});
     peek.querySelectorAll('.small-icon,.summary,.expand').forEach((el,i)=>el.animate([
       {transform:'translateY(7px)',opacity:0},
       {transform:'translateY(-.4px)',opacity:1,offset:.64},
       {transform:'none',opacity:1}
     ],{duration:270,delay:35+i*23,fill:'backwards',easing:'cubic-bezier(.16,.72,.23,1)'}))
   }
   clearTimeout(peekTimeout);
   if(native)peekTimeout=setTimeout(function expire(){
     if(displayed!==key)return;
     if(peek.matches(':hover,:focus-within')){peekTimeout=setTimeout(expire,1500);return}
     mutedPeek=key;syncPeek()
   },8500);
 }
 placePeek();reportRects();
}
if(typeof ResizeObserver==='function'){
 const monitor=new ResizeObserver(()=>{if(!peek.hidden){placePeek();reportRects()}});
 monitor.observe(peek);
}
function updateDeadline(t,now){
 if(!Number.isFinite(t.deadline))return false;
 const minutes=Math.ceil((t.deadline-now)/60000);
 const release=t.id==='msg-31';
 const short=release?(minutes>0?minutes+' 分钟后发布':'已到发布时间'):
   minutes>90?new Date(t.deadline).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'})+' 截止':
   minutes>0?minutes+' 分钟后截止':'已到截止时间';
 if(t.short===short)return false;
 t.short=short;
 if(release)t.reason=minutes>0?'离发布只剩 '+minutes+' 分钟，小林还在等你的回复。':'已到约定时间，建议先核对发布状态。';
 return true
}
function wakeReminders(now,id){
 const due=s=>id===undefined?(s.until<=now||(s.focus&&!state.focusUntil)):s.t.id===id;
 const ready=state.snooze.filter(due);
 if(!ready.length)return;
 state.snooze=state.snooze.filter(s=>!due(s));
 for(const {t} of ready)updateDeadline(t,now);
 state.queue.unshift(...ready.map(s=>s.t));
 mutedPeek='';
 refreshInbox()
}
function clockLabel(stamp){
 return new Date(stamp).toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit',hour12:false})
}
function deferredRows(){
 if(!state.snooze.length)return '';
 return `<section class="deferred" aria-label="已暂缓">
   <h4>${icon('clock',15)} 已暂缓 <span>${state.snooze.length}</span></h4>${state.snooze.map(({t,until})=>
    `<div class="deferred-row">${brandIcon(t.app)}<div><small>${esc(t.label)}　${clockLabel(until)} 提醒</small><strong>${esc(t.title)}</strong></div>
    ${act('wake','现在提醒',t.id,'wake')}${round('skipWake','x','不再提醒',t.id)}</div>`
   ).join('')}</section>`
}
let inboxRenderKey='';
function drawInbox(){
 const lane=state.lane;
 const signature=JSON.stringify([lane,prefs.mode,state.hasKey,state.queue,state.snooze]);
 const stack=review.querySelector('.stack');
 if(stack&&signature===inboxRenderKey&&!held.review)return;
 if(stack&&preserveReview())return;
 const sameLane=review.querySelector('nav [aria-pressed=true]')?.dataset.arg===lane;
 const scroll=sameLane?stack?.scrollTop||0:0;
 const prevFocus=document.activeElement;
 const preserveFocus=review.contains(prevFocus)&&prevFocus!==review;
 const anchor=sameLane&&stack?[...stack.querySelectorAll('article')].find(a=>a.getBoundingClientRect().bottom>stack.getBoundingClientRect().top):null;
 const offset=anchor?.getBoundingClientRect().top;
 const expanded=new Set([...review.querySelectorAll('article:has(details[open])')].map(a=>a.dataset.identity));
 held.review=false;inboxRenderKey=signature;
 const notices=rowsFor(lane);

 const tabs=Object.entries(lanes).map(([id,label])=>
  `<button data-action="lane" data-arg="${id}" aria-pressed="${id===lane}">${label}<span>${rowsFor(id).length}</span>${id==='now'&&state.snooze.length?icon('clock',12):''}</button>`).join('');
 const cards=notices.map(t=>`<article data-identity="${esc(keyOf(t))}">
  <div class="origin">${brandIcon(t.app)}<div><span>${esc(t.label)}</span><h3>${esc(t.title)}</h3></div>${t.short?`<small>${icon('clock',13)}${esc(t.short)}</small>`:''}</div>
  ${t.body?`<p class="message">${esc(t.body)}</p>`:''}
  ${t.body?`<details class="reason"><summary>${icon('spark',14)} 为什么提醒我</summary><p>${esc(t.hold||t.reason)}</p></details>`:`<p class="why">${icon('spark',15)}<span>${esc(t.hold||t.reason)}</span></p>`}
  <div class="actions">${lane==='now'?deferButton(t):act('dismiss','忽略',t.id,'btn')}${act('take',esc(t.cta||'前往处理')+icon('open',14),t.id,'btn primary')}</div>
 </article>`).join('');
 const paused=lane==='now'?deferredRows():'';
 const empty=`<div class="caught-up">${icon('check',24)}<h3>${lane==='now'?'现在可以专心工作了':'这里暂时没有事项'}</h3><p>${native&&!state.hasKey?'连接 Codex 或 IntelliJ 即可接收本机提醒。':'没有需要打断你的新消息。'}</p>
 ${native?act('reviewSources','应用连接','','btn'):act('demoReset','重播提醒','','btn')}</div>`;
 review.innerHTML=`<div class="review-head"><div class="mode-label">${icon(modes[prefs.mode][1],16)}${modes[prefs.mode][0]}模式</div>
 <div class="spacer"></div>${round('reviewSettings','gear','智能设置')}${round('fold','x','收回 Dock')}</div>
 <h2>接手提醒</h2><nav aria-label="提醒分类">${tabs}</nav>
 <div class="stack">${cards+paused||empty}</div>
 <div class="review-foot">${native?state.modelEvents?.length?'本机与智能分析':'本机信号':'演示数据'}<i></i>${lane==='now'?'仅提醒需要尽快回应的事项':lane==='later'?'等工作告一段落再看':'保留记录，不主动提醒'}</div>`;
 const next=review.querySelector('.stack');
 const rows=[...next.querySelectorAll('article')];
 for(const row of rows)if(expanded.has(row.dataset.identity))row.querySelector('details')?.setAttribute('open','');
 next.scrollTop=scroll;
 const target=anchor&&rows.find(a=>a.dataset.identity===anchor.dataset.identity);
 if(target)next.scrollTop+=target.getBoundingClientRect().top-offset;
 if(preserveFocus){
  const b=[...review.querySelectorAll('button')].find(el=>el.dataset.arg===prevFocus.dataset.arg&&el.dataset.action===prevFocus.dataset.action);
  (b||review).focus({preventScroll:true})
 }
}
function selectLane(lane){
 if(!lanes[lane]||state.lane===lane)return;
 const dir=Object.keys(lanes).indexOf(lane)>Object.keys(lanes).indexOf(state.lane)?1:-1;
 state.lane=lane;drawInbox();
 review.querySelector('[aria-pressed="true"]').focus({preventScroll:true});
 if(!reduce())$('.stack').animate([{opacity:0,transform:'translateX('+dir*18+'px)'},{opacity:1,transform:'none'}],{duration:230,easing:'ease-out'});
}
function openReview(lane=laneFor()){
 stopSky();stopNight();cancelAnimationFrame(tidalFrame);swell.classList.remove('starting');
 if(state.review){selectLane(lane);return}
 if(state.pending)cancelSwitch();
 releaseHover();closePanel();

 state.review=true;state.lane=lane;
 document.body.classList.add('reviewing');
 syncPeek();swell.hidden=false;
 $('#stage').inert=true;$('#bar').inert=true;

 drawInbox();review.focus({preventScroll:true});
 playSwell(true);reportRects();
}
function foldReview(immediate=false){
 if(!state.review)return;
 const finish=()=>{
   state.review=false;swell.hidden=true;review.replaceChildren();
   surface.width=surface.height=1;
   $('#stage').inert=false;$('#bar').inert=false;
   document.body.classList.remove('reviewing');
   scheduleSlot();
   syncPeek();reportRects();

 };
 cancelAnimationFrame(tidalFrame);
 if(immediate)finish();else playSwell(false,finish);
}
swell.addEventListener('click',e=>{if(!review.contains(e.target))foldReview()});
swell.addEventListener('keydown',e=>{
 if(e.key!=='Tab')return;
 const actions=[...review.querySelectorAll('button:not(:disabled),summary')];
 const index=actions.indexOf(document.activeElement);
 if(e.shiftKey&&index<=0){e.preventDefault();actions.at(-1)?.focus()}
 else if(index===actions.length-1&&!e.shiftKey){e.preventDefault();actions[0]?.focus()}
});

// Camera and highlight positions for the one-shot launch animation.
// Repaint only during the transition or on resize. Coordinates are in CSS points.
const surface=swell.querySelector('canvas'),paint=surface.getContext('2d');
const smoothstep=(x,a,b)=>{const t=clamped((x-a)/(b-a),0,1);return t*t*(3-2*t)};
const seeds=Array.from({length:64},(_,j)=>{
 const rand=k=>{const a=Math.sin(j*147.63+k*93.7)*8647.5;return a-Math.floor(a)};
 return {angle:(rand(1)-.5)*2.78,speed:rand(2),size:rand(3),offset:rand(4)};
});
function geometry(){
 const {x,y}=anchor();
 const w=innerWidth,h=innerHeight,dpr=Math.min(1.6,devicePixelRatio,1960/w);
 surface.width=w*dpr;surface.height=h*dpr;
 paint.setTransform(dpr,0,0,dpr,0,0);

 const top=Math.min(y-18,h*.94);
 swell.style.setProperty('--h',top+'px');
 const size=review.offsetHeight;
 const cy=Math.max(size/2+10,top*.52);

 return {x,y,w,h,cy,top,size};
}
function emitLight(g,x,y,r,ratio,colors){
 g.save();g.translate(x,y);g.scale(1,ratio);
 const grd=g.createRadialGradient(0,0,0,0,0,r);
 for(const [p,color] of colors)grd.addColorStop(p,color);
 g.fillStyle=grd;g.fillRect(-r,-r,2*r,2*r);g.restore();
}
function drawDockit(p,geo){
 const {w,h,x,y}=geo,g=paint;
 const bloom=Math.pow(Math.sin(p*Math.PI),2);
 const rise=smoothstep(p,.12,.87);
 const origin=x+(w*.5-x)*rise;
 const radius=30+Math.hypot(w*.55,h*.7)*(1-(1-p)**2.1);
 g.clearRect(0,0,w,h);
 g.globalCompositeOperation='lighter';
 g.globalAlpha=smoothstep(p,0,.17)*(.27+.65*bloom);
 emitLight(g,origin,y,radius,.84,[[0,'#bddae468'],[.26,'#82acba40'],[.76,'#6e97b71a'],[1,'#53749500']]);
 emitLight(g,x,y,50+radius*.45,.42,[[0,'#f6feffbf'],[.12,'#c5e8ef7c'],[.58,'#b0d6df24'],[1,'#7289a200']]);
 // Seven phase-offset lines unfold from the seven strokes of the Dockit mark.
 // Uneven separation reveals a highlight on folds without a full-screen flash.
 const width=25+w*(.05*smoothstep(p,0,.18)+.71*rise);
 const hue=g.createLinearGradient(origin-width,0,origin+width,0);
 for(const [at,c] of [[0,'#a4bac600'],[.23,'#afcfe2'],[.35,'#eff6f2'],[.5,'#b6dcec'],[.67,'#f9e9d5'],[.77,'#b6ccde'],[1,'#a5b5cc00']])hue.addColorStop(at,c);
 const fade=smoothstep(p,.52,1);
 for(let k=0;k<7;k++){
   const z=k/6;
   const leading=smoothstep(p-.055*z,.06,.76);
   g.beginPath();
   for(let n=0;n<=112;n++){
     const a=n/56-1,l=1-a*a;
     const theta=a*3.3+z*1.76+p*3.4;
     const lift=leading*(.53-.23*fade)*Math.min(h,w)*Math.pow(l,.91);
     const wobble=h*.092*l*leading*Math.sin(theta)*Math.cos(a*2.3-p*3.5);
     const px=origin+a*width,py=y+4-lift+wobble+z*(8+h*.106*leading*Math.cos(theta+.63));
     if(n)g.lineTo(px,py);else g.moveTo(px,py);
   }
   g.strokeStyle=hue;
   const light=smoothstep(p,.02,.17)*(.17+.46*bloom)*(1-.67*z);
   g.globalAlpha=light*.095;g.lineWidth=7+12*z;g.stroke();
   g.globalAlpha=light;g.lineWidth=k===0?1.25:.8;g.stroke()
 }
 for(const s of seeds){
   const f=clamped((p-.17*s.offset)*1.26,0,1);
   const travel=(1-(1-f)**2.8)*(.09+.81*s.speed)*Math.min(h,w*.86);
   const px=origin+Math.sin(s.angle)*travel+18*Math.sin(f*6+s.speed*19)*f;
   const py=y-Math.cos(s.angle)*travel+f*f*58;
   g.globalAlpha=f*bloom*.66*s.offset;
   g.fillStyle=s.size>.72?'#fff':'#86dbff';
   g.beginPath();g.arc(px,py,.35+1.12*s.size,0,2*Math.PI);g.fill();
 }
 g.globalAlpha=1;g.globalCompositeOperation='source-over';
}
// Only the optional launch flourish owns a display-size canvas.
function reframe(){
 if(!state.review)return;
 const box=dock.getBoundingClientRect();
 review.style.setProperty('--h',Math.max(128,box.top-(native?0:34))+'px');
 review.style.bottom=innerHeight-box.top+14+'px';
 const anchorX=tileCenter(inlineItem?.app||'inbox');
 review.style.left=clamped(anchorX-review.offsetWidth/2,12,innerWidth-review.offsetWidth-12)+'px'
}
function playSwell(open,finish){
 reframe();
 for(const a of review.getAnimations())a.cancel();
 if(reduce()){finish?.();return}
 const a=review.animate([{opacity:0,translate:'0 8px'},{opacity:1,translate:'0 0'}],
   {direction:open?'normal':'reverse',duration:open?220:150,easing:'cubic-bezier(.15,.76,.26,1)'});
 if(finish)a.onfinish=finish
}
function welcome(){
 if(reduce()||state.review)return;
 cancelAnimationFrame(tidalFrame);
 const geo=geometry();

 swell.classList.add('starting');swell.hidden=false;
 const start=performance.now();
 function tick(time){
   if(state.review||state.open||reduce()||time-start>940){
     swell.classList.remove('starting');
     if(!state.review)swell.hidden=true;
     surface.height=surface.width=1;
     return
   }
   drawDockit(clamped((time-start)/940,0,1),geo);
   tidalFrame=requestAnimationFrame(tick)
 }
 tick(start)
}
window.addEventListener('resize',()=>{placePeek();if(state.review)requestAnimationFrame(reframe)});
new ResizeObserver(()=>{if(state.review)reframe()}).observe(review);
