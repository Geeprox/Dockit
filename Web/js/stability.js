'use strict';
// Incoming samples may invalidate an action now, but they must never put
// another action beneath a resting mouse or a keyboard user's focus.
let receivingLive=0,mouseOutside=false;
const held={inventory:false,peek:false,review:false,panel:'',faces:new Set()};
function passiveUpdate(body){
 receivingLive++;
 try{return body()}finally{receivingLive--}
}
function interacting(root){
 return !!root&&!root.hidden&&((!mouseOutside&&root.matches(':hover'))||
  !!root.querySelector('button:focus-visible,select:focus,input:focus,textarea:focus,summary:focus-visible'))
}
function markTabButtons(){
 for(const b of panel.querySelectorAll('[data-action=tab],[data-action=pinTab],[data-action=noteTab]')){
  const tab=state.tabs?.find(t=>String(t.id)===b.dataset.arg);
  if(!tab){b.disabled=true;continue}
  b.dataset.title=tab.title;
  b.dataset.token=tab.token||'';
  b.dataset.connection=state.connection||''
 }
}
function currentTabButton(b){
 return !!b&&b.dataset.connection===(state.connection||'')&&state.tabs?.some(t=>String(t.id)===b.dataset.arg&&t.title===b.dataset.title&&(t.token||'')===b.dataset.token)
}
function lockPanel(name){
 if(!receivingLive||!interacting(panel)||!['memo','warp','due','codex','ticket','connections','tabs','system','duo','pings','repos','library','mode','plugins','ai','task','external'].includes(name))return false;
 held.panel=name;
 // Mark rows which no longer have a valid destination as unavailable.
 for(const b of panel.querySelectorAll('button[data-action]')){
  const {action,arg}=b.dataset;
  if((action==='task'&&!state.codex.tasks.some(t=>t.id===arg))||
     (action==='pinThread'&&!state.codex.tasks.some(t=>t.id===arg)&&!desk.threads.items.some(t=>t.id===arg))||
     (action==='process'&&arg!=='monitor'&&!state.running.includes(arg))||
     (['tab','pinTab','noteTab'].includes(action)&&!currentTabButton(b))||
     (['openAgent','agentDismiss'].includes(action)&&!desk.events.items.some(t=>t.id===arg))||
     (['repoRemove','selectRepo','pinRepo'].includes(action)&&!desk.repos.items.some(r=>r.id===arg))||
     (action==='warpOpen'&&(!daily.warp.installed||daily.warp.position?.id!==arg||!daily.warp.position?.available))||
     (['repoQuick','repoWarp'].includes(action)&&!desk.repos.items.some(r=>r.id===arg&&repoOpenable(r))))b.disabled=true
 }
 for(const b of panel.querySelectorAll('[data-action=agentDismiss]:disabled,[data-action=repoRemove]:disabled')){
  const row=b.closest('.db-row');
  if(row){
   row.classList.add('ack');
   const label=row.querySelector('.db-row-main span:not(.db-icon)');
   if(label)label.textContent=b.dataset.action==='agentDismiss'?'提示已移除':'项目已移除'
  }
 }
 if(name==='codex'){
  // Update the readings without moving buttons. Admit new rows once the
  // pointer and keyboard focus have left the list.
  const d=state.codex,strip=panel.querySelector('.account-strip');
  if(strip){
   strip.style.height=strip.getBoundingClientRect().height+'px';
   strip.innerHTML=quotaSummary(d);
   panel.querySelector('.run-heading span').textContent=taskSummary(d);
   const source=panel.querySelector(':scope>.note');
   if(source)source.textContent=usageSource(d);
   for(const row of panel.querySelectorAll('.run-row')){
    const btn=row.querySelector('button.task'),task=d.tasks.find(t=>t.id===btn.dataset.arg);
    row.classList.toggle('waiting',!!task?.waiting);
    const progress=btn.querySelector('.progress');
    if(!task){
     btn.disabled=true;
     const pin=row.querySelector('[data-action=pinThread]');
     if(pin)pin.disabled=true;
     progress.textContent='已结束';
     btn.querySelector('svg').outerHTML=icon('check',16);
     continue
    }
    progress.textContent=taskProgress(task);
    btn.querySelector('svg').outerHTML=taskSymbol(task)
   }
  }
 }
 if(name==='memo'||name==='ticket'){
  for(const b of panel.querySelectorAll('button[data-action=pinTab]:disabled,button[data-action=noteTab]:disabled')){
   b.removeAttribute('title');
   for(const key of ['title','text','token'])delete b.dataset[key];
   const label=b.querySelector('span[dir=auto]');
   if(label)label.textContent='标签已变化'
  }
  if(name==='ticket'&&desk.ticket?.kind==='tab'&&desk.ticket.expired){
   const label=panel.querySelector('.db-now strong');
   if(label)label.textContent='原标签页';
   const jump=panel.querySelector('[data-action=resumeTicket]');
   if(jump)jump.disabled=true
  }
 }
 if(name==='tabs'||name==='connections'){
  for(const row of panel.querySelectorAll('.db-tab')){
   const button=row.querySelector('.tab-row');
   if(!button)continue;
   if(button.disabled){
    button.removeAttribute('title');delete button.dataset.title;
    button.querySelector('span').textContent='标签已变化';
    const pin=row.querySelector('[data-action=pinTab]');
    if(pin){pin.removeAttribute('title');pin.setAttribute('aria-label','标签已变化');delete pin.dataset.title}
   }else{
    const tab=state.tabs.find(t=>String(t.id)===button.dataset.arg);
    if(tab)button.querySelector('svg').outerHTML=icon(tab.active?'check':'open',15)
   }
  }
 }
 if(name==='system'){
  for(const row of panel.querySelectorAll('button.proc')){
   const process=state.top.find(p=>p.id===row.dataset.arg);
   if(!process)continue;
   const cpu=row.querySelector('b');
   cpu.textContent=percent(process.cpu);cpu.classList.toggle('orange',state.hot.includes(process.id));
   row.lastElementChild.textContent=process.mem?.toFixed(1)+' GB'
  }
  const [cpu,mem]=panel.querySelectorAll('.vitals b');
  if(cpu&&mem){cpu.textContent=percent(state.cpu);mem.textContent=percent(state.mem)}
  const chart=panel.querySelector('.chart');
  if(chart)chart.innerHTML=graph(true)
 }
 return true
}
function preserveReview(){
 if(!receivingLive||!interacting(review))return false;
 held.review=true;
 const live=new Set(state.queue.map(keyOf));
 for(const row of review.querySelectorAll('.deferred-row')){
  const id=row.querySelector('[data-action=wake]')?.dataset.arg;
  if(state.snooze.some(s=>s.t.id===id))continue;
  row.querySelector('strong').textContent='来源已变化';
  row.querySelector('small').textContent='';
  for(const b of row.querySelectorAll('button'))b.disabled=true
 }
 for(const row of review.querySelectorAll('article[data-identity]')){
  const valid=live.has(row.dataset.identity);
  row.classList.toggle('unavailable',!valid);
  for(const b of row.querySelectorAll('button'))b.disabled=!valid;
  if(!valid){
   // Strip a revoked title even while preserving the row's geometry.
   row.style.height=row.getBoundingClientRect().height+'px';delete row.dataset.identity;
   for(const e of row.querySelectorAll('.origin span:not(.small-icon),.why span,p,small'))e.textContent='';
   const heading=row.querySelector('h3');if(heading)heading.textContent='来源已变化'
  }
 }
 return true
}
function flushHeld(){
 if(state.afterFocus&&canReflow()){const target=state.afterFocus;state.afterFocus='';changeMode(target)}
 if(held.peek&&!interacting(peek)){
  held.peek=false;syncPeek()
 }
 if(held.review&&!interacting(review)){
  held.review=false;if(state.review)drawInbox()
 }
 if(held.panel&&!interacting(panel)){
  const name=held.panel;held.panel='';
  if(name===state.open)updateDeskPanel(name)
 }
 for(const id of held.faces){
  if(interacting(nodeFor(id))||state.drag)continue;
  held.faces.delete(id);refreshDesk(id)
 }
 if(held.inventory&&canReflow()){
  held.inventory=false;refreshInventory()
 }
}
for(const root of [panel,review,dock,peek]){
 root.addEventListener('pointerleave',scheduleSlot);
 root.addEventListener('focusout',scheduleSlot)
}
for(const event of ['pointerdown','pointermove','pointerover']){
 document.addEventListener(event,()=>{mouseOutside=false},{passive:true,capture:true})
}

// Only a positive receipt may acknowledge a handoff. Receiving focus is not
// proof of answering a Codex prompt, so the live prompt stays until resolved.
let transfer=null;
function beginTake(t){
 const key=keyOf(t);
 if(transfer?.key===key)return;
 if(transfer)clearTimeout(transfer.timer);
 const nonce=crypto.randomUUID();
 transfer={key,nonce,timer:setTimeout(()=>endTake({nonce,ok:false,timeout:true}),13000)};
 if(state.review)foldReview(true);
 closePanel();post('take',{id:t.id,nonce})
}
function endTake({nonce,ok,timeout}){
 if(!transfer||transfer.nonce!==nonce)return;
 const {key,timer}=transfer;
 clearTimeout(timer);transfer=null;
 if(!ok){if(timeout)toast('未收到切换确认，已保留提醒。');return}
 const t=state.queue.find(row=>keyOf(row)===key);
 if(returnToken&&prefs.keepReturn&&nodeFor('ticket')&&!desk.ticket)post('pinReturn',{token:returnToken,automatic:true});
 if(!t||t.id.startsWith('local.codex.'))return;
 state.dismissed.add(key);
 state.queue=state.queue.filter(v=>keyOf(v)!==key);
 passiveUpdate(()=>refreshInbox())
}
