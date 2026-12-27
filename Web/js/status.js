'use strict';
// The Dock owns a single widening memory slot. A noisy process cannot push all
// other apps aside. The battery position is independent of the current mode.
const signals={growth:[],power:null,charging:0,shown:'',pending:false,owner:'',seen:new Set(),last:{},jump:null};
const laneWidth=112, growthWidth=136;
register('energy','电池',2,110,()=>powerFace(),'powerSettings',[]);
function visiblePower(){return ['reserve','critical','ac'].includes(signals.power?.level)}
function growthCandidate(){
 if(!prefs.showHeat)return null;
 return signals.growth.find(v=>{
   const p=plugins.get(v.id);
   return p&&enabled(p)&&!p.optional&&(p.action==='app'||p.id==='codex')
 })||null
}
function signalSignature(){return [contextStamp(),growthCandidate()?.id||'',visiblePower()?'power':''].join('|')}
function statusWidth(p){
 return p.width+contextWidth(p)+(p.id==='codex'&&sideMeter()?laneWidth:0)+(p.id===signals.owner?growthWidth:0)
}
function statusTray(tray){
 const owner=growthCandidate()?.id;
 signals.owner=tray.some(p=>p.id===owner)?owner:'';
 contextOwner=contextualOwner(tray);
 signals.shown=signalSignature();signals.pending=false;
 if(visiblePower()){
  const at=tray.findIndex(p=>p.group>=2);
  tray.splice(at<0?tray.length:at,0,plugins.get('energy'))
 }
 return tray
}
function sampleStatus(growth,energy){
 if(Array.isArray(growth))signals.growth=growth.filter(g=>g.delta>0&&g.series?.length>=2&&g.series.every(Number.isFinite));
 if(energy){
  if(energy.level==='ac'){
   if(visiblePower()&&signals.power.level!=='ac'){
    signals.power=energy;
    clearTimeout(signals.charging);
    signals.charging=setTimeout(()=>{if(signals.power?.level==='ac'){signals.power=null;syncStatus()}},3050)
   }
  }else{clearTimeout(signals.charging);signals.power=energy}
 }
 syncStatus()
}
function syncStatus(){
 const changed=signals.shown!==signalSignature();
 if(changed&&canReflow()){renderDock(true);return}
 signals.pending=changed;
 paintContext();
 const tail=dock.querySelector('.growth-tail');
 if(tail){
  const g=growthCandidate();
  const stale=!g||g.id!==signals.owner;
  tail.disabled=stale;
  if(!stale)updateGrowth(tail,g)
 }
 const power=nodeFor('energy');
 if(power){
  power.disabled=!visiblePower();
  if(!power.disabled)updatePower(power)
 }
}
// Area and contour share the same samples. Use a monotone horizontal tangent
// at each point, so the drawing can't invent peaks between minute minima.
function risePath(g){
 const lo=Math.min(...g.series),span=Math.max(.001,Math.max(...g.series)-lo);
 const xy=g.series.map((n,i)=>[+(62*i/(g.series.length-1)).toFixed(2),+(45-34*(n-lo)/span).toFixed(2)]);
 const path=xy.map(([x,y],i)=>{
  if(!i)return 'M'+x+' '+y;
  const [a,b]=xy[i-1],mid=(x+a)/2;
  return `C${mid} ${b} ${mid} ${y} ${x} ${y}`
 }).join(' ');
 const y=xy.at(-1)[1];
 return `<svg viewBox="0 0 76 60" aria-hidden="true">
  <defs><linearGradient id="growth-fade" x2="0" y2="1"><stop stop-color="currentColor" stop-opacity=".55"/><stop offset="1" stop-color="currentColor" stop-opacity=".02"/></linearGradient>
  <linearGradient id="growth-ink"><stop stop-color="currentColor" stop-opacity=".16"/><stop offset=".58" stop-color="currentColor"/><stop offset="1" stop-color="var(--hot)"/></linearGradient></defs>
  <path d="${path}V60H0Z" fill="url(#growth-fade)"/>
  <path class="signal-trace" pathLength="1" d="${path}" fill="none" stroke="url(#growth-ink)" stroke-width="2.1" stroke-linecap="round"/>
  <g transform="translate(62,${y})" fill="var(--hot)"><circle class="echo" r="7.4" opacity=".19"/><circle r="3.65" stroke="#fff" stroke-width="1.55"/></g>
 </svg>`
}
function updateGrowth(btn,g){
 const absolute=inspectLoads&&Number.isFinite(g.current);
 const next=JSON.stringify([g,absolute]);if(btn.dataset.sample===next)return;
 btn.dataset.sample=next;btn.dataset.urgent=String(!!g.urgent);
 const gb=(absolute?g.current:g.delta)*1073741824/1e9;
 const value=gb<1?Math.round(gb*1000):Number(gb.toFixed(1)),unit=gb<1?'MB':'GB';
 const caption=absolute?'当前内存':'内存 · '+Math.round(g.minutes)+' 分钟';
 btn.setAttribute('aria-label',names(g.id)+' '+caption+(absolute?' ':'增加 ')+value+' '+unit+'，打开活动监视器');
 btn.querySelector('.growth-number').innerHTML=(absolute?'':'+')+value+'<small>'+unit+'</small>';
 btn.querySelector('.growth-time').textContent=caption;
 const line=btn.querySelector('.growth-line'),series=JSON.stringify(g.series);
 if(line.dataset.series!==series){
  line.classList.toggle('arrived',!line.dataset.series);
  line.dataset.series=series;
  line.innerHTML=risePath(g)
 }
}
function mountGrowth(){
 const root=nodeFor(signals.owner),g=growthCandidate();if(!root||!g)return;
 root.dataset.growth='true';
 root.style.width=statusWidth(plugins.get(g.id))+'px';
 root.insertAdjacentHTML('beforeend','<button class="growth-tail" data-action="openGrowth"><span class="growth-detail"><span class="growth-time"></span><strong class="growth-number"></strong><span class="growth-line"></span></span></button>');
 updateGrowth(root.querySelector('.growth-tail'),g)
}
function powerFace(){
 const ticks=Array.from({length:36},(_,i)=>`<path style="--phase:${i}" d="M26 3v${i%3===0?4.8:3.4}" transform="rotate(${215+i*290/35} 26 26)"/>`).join('');
 return `<span class="power-shell">
   <svg class="reserve-meter" viewBox="0 0 52 52" fill="none" aria-hidden="true">
    <g stroke-linecap="round" stroke-width="1.9">${ticks}</g>
    <g stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><rect x="15.5" y="20" width="19" height="11.5" rx="3"/><path d="M36.9 24.9v1.7"/></g>
    <rect class="charge-fluid" x="17.4" y="21.9" rx="1.35" width="3" height="7.7" fill="currentColor"/>
    <path class="charge-bolt" d="M29 15.5 20.2 27.7h5l-2.1 8.3L32 23.7h-5z" fill="currentColor" stroke="#fff" stroke-width="1.1"/>
   </svg><span class="power-values"><strong></strong><small></small></span>
 </span>`
}
function updatePower(root){
 const p=signals.power;if(!p||!root)return;
 const el=root.querySelector('.power-shell');if(!el)return;
 const pct=clamped(Math.round(p.percent),0,100);
 const reason=p.level==='ac'?'已接电':p.minutes?'约 '+Math.round(p.minutes)+' 分钟':p.level==='critical'?'立即接电':'电量偏低';
 const watts=inspectLoads&&p.watts&&p.level!=='ac';
 const stamp=JSON.stringify([p,!!watts]);
 if(el.dataset.sample===stamp)return;
 el.dataset.sample=stamp;el.dataset.level=p.level;
 el.querySelector('.charge-fluid').setAttribute('width',Math.max(1.65,15.2*pct/100));
 const ticks=el.querySelectorAll('.reserve-meter g:first-child path');
 ticks.forEach((part,i)=>part.classList.toggle('filled',i<Math.max(1,Math.round(pct*ticks.length/100))));
 el.querySelector('strong').innerHTML=watts?p.watts+'<small> W</small>':pct+'<small>%</small>';
 const time=p.minutes>99?Math.floor(p.minutes/60)+'小时':Math.round(p.minutes)+' 分钟';
 el.querySelector('.power-values>small').textContent=p.minutes&&p.level!=='ac'?time:reason;
 root.setAttribute('aria-label','电量 '+pct+'%，'+reason+(p.watts?'，放电约 '+p.watts+' 瓦':'')+'，打开电池设置')
}

// Each of the three controls is a direct route, never a disclosure. A thread
// resuming in the same session has a different turn token.
const jobLabels={running:'运行',waiting:'待答',completed:'完成'};
const jobKey=job=>JSON.stringify([job.id,job.turn||'']);
function taskGroups(){
 const d=state.codex,completed=d.completed||[];
 for(const key of signals.seen)if(!completed.some(t=>jobKey(t)===key))signals.seen.delete(key);
 return {running:d.tasks.filter(t=>!t.waiting),waiting:d.tasks.filter(t=>t.waiting),
         completed:completed.filter(t=>!signals.seen.has(jobKey(t)))}
}
const jobMarks={
 running:'<svg viewBox="0 0 32 32" aria-hidden="true"><circle cx="16" cy="16" r="13" stroke="currentColor" stroke-width="2.5" opacity=".15" fill="none"/><circle cx="16" cy="16" r="13" stroke="currentColor" stroke-linecap="round" stroke-width="2.5" stroke-dasharray="53 29" fill="none"/></svg>',
 completed:'<svg viewBox="0 0 32 32" aria-hidden="true"><circle cx="16" cy="16" r="14.5" fill="currentColor" opacity=".13"/><path d="M9 16.5l4.5 4.5 9.5-10" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="2.8" fill="none"/></svg>'
};
const questionShape='<svg viewBox="0 0 40 36" aria-hidden="true"><path fill="currentColor" d="M20 1.5C9.4 1.5 1.5 7.8 1.5 16.6c0 5.3 2.9 9.6 7.7 12.3.05 1.85-1.13 4.68-2.83 6 4.3.1 7.55-1.51 9.94-3.27a24 24 0 0 0 3.69.29c10.6 0 18.5-6.35 18.5-15.32C38.5 7.8 30.6 1.5 20 1.5Z"/></svg>';
function workStrip(){
 return '<div class="brief work-strip">'+Object.entries(jobLabels).map(([k,v])=>
  `<button class="job-link" data-kind="${k}" data-action="workLink">
     <span class="job-stat">${k==='waiting'?questionShape:jobMarks[k]}<b class="${k==='running'?'jobs':'job-count'}"></b></span><span class="job-label">${v}</span>
   </button>`).join('')+'</div>'
}
function syncWork(root=nodeFor('codex')){
 if(!root?.classList.contains('work-card'))return;
 const groups=taskGroups(),t=inlineItem?.app==='codex'&&
  state.queue.some(a=>keyOf(a)===keyOf(inlineItem)&&a.lane==='now')?inlineItem:null;
 const pct=root.querySelector('.reading');
 if(pct){pct.textContent=percent(state.codex.remaining);pct.hidden=state.codex.remaining==null}
 const counts=[];
 for(const b of root.querySelectorAll('.job-link')){
   const kind=b.dataset.kind,rows=groups[kind],notice=kind==='waiting'&&t;
   const last=rows.findIndex(r=>jobKey(r)===signals.last[kind]);
   const priority=notice&&rows.find(r=>notice.taskID===r.id||notice.id==='local.codex.'+r.id);
   const target=last<0?(priority||rows[0]):rows[(last+1)%rows.length];
   const count=rows.length||Number(!!notice);
   const label=count+' 项'+jobLabels[kind];
   counts.push(label);
   const n=b.querySelector('b');
   if(n.textContent!==String(count)){
    if(n.textContent&&!reduce()&&rhythm.phase!=='engaged'&&prefs.mode!=='focus'){
     const sign=Number(n.textContent)<count?1:-1;
     n.animate([{opacity:.12,translate:'0 '+(7*sign)+'px'},{opacity:1,translate:'0 0'}],{duration:260,easing:'cubic-bezier(.21,.78,.24,1)'})
    }
    n.textContent=String(count);
   }
   const key=target?jobKey(target):notice?keyOf(notice):'';
   const held=b.dataset.key&&b.dataset.key!==key&&(b.matches(':hover,:focus-visible')||b===pressedJob);
   b.disabled=!!held||!count;
   b.setAttribute('aria-label',held?'状态已更新':label+(count?'，直达会话':''));
   b.dataset.count=String(count);
   if(kind==='waiting')b.classList.toggle('invited',!!notice||!!signalDemo);
   if(!held){
    b.dataset.key=key;
    b.dataset.arg=notice?t.id:kind;
    b.classList.toggle('brief-go',!!notice)
   }
 }
 root.setAttribute('aria-label','Codex，'+counts.join('，')+(!pct||pct.hidden?'':'，剩余额度 '+pct.textContent))
}
let pressedJob=null;
dock.addEventListener('pointerdown',e=>{pressedJob=e.target.closest('.job-link')},true);
for(const event of ['pointerup','pointercancel'])window.addEventListener(event,()=>{pressedJob=null},true);
dock.addEventListener('pointerout',e=>{const b=e.target.closest('.job-link');if(b&&!b.contains(e.relatedTarget))requestAnimationFrame(()=>syncWork())});
function jumpJob(b){
 const kind=b.dataset.kind,rows=taskGroups()[kind];
 const target=rows?.find(t=>jobKey(t)===b.dataset.key);
 if(b.disabled)return;
 if(!target){
    if(b.classList.contains('brief-go')&&inlineItem&&keyOf(inlineItem)===b.dataset.key)onAction('take',inlineItem.id,b);
    return
 }
 if(signals.jump)clearTimeout(signals.jump.timer);
 const nonce=crypto.randomUUID();
 signals.jump={nonce,kind,key:jobKey(target),timer:setTimeout(()=>finishJob({nonce,ok:false}),13000)};
 closePanel();hideTip();
 if(native){
   post('openThread',{id:target.id,kind,turn:target.turn,nonce})
 }else{
   finishJob({nonce,ok:true});
   sampleResult('已定位到「'+target.title+'」')
 }
}
function finishJob({nonce,ok}){
 const job=signals.jump;if(!job||job.nonce!==nonce)return;
 clearTimeout(job.timer);signals.jump=null;
 if(!ok)return;
 signals.last[job.kind]=job.key;
 if(job.kind==='completed')signals.seen.add(job.key);
 // A confirmed jump is an intentional advance. A passive update while
 // hovering or pressing must never change the destination under a pointer.
 const b=nodeFor('codex')?.querySelector('.job-link[data-kind="'+job.kind+'"]');
 if(b&&b!==pressedJob&&b.dataset.key===job.key)delete b.dataset.key;
 syncWork()
}
