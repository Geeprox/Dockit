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
  b.dataset.connection=state.connection||''
 }
}
function currentTabButton(b){
 return !!b&&b.dataset.connection===(state.connection||'')&&state.tabs?.some(t=>String(t.id)===b.dataset.arg&&t.title===b.dataset.title)
}
function lockPanel(name){
 if(!receivingLive||!interacting(panel)||!['memo','warp','due','codex','ticket','connections','system','duo','pings','repos','library','mode','plugins','ai','task','external'].includes(name))return false;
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
     (['repoQuick','repoWarp'].includes(action)&&!desk.repos.items.some(r=>r.id===arg&&r.state==='ready')))b.disabled=true
 }
 for(const b of panel.querySelectorAll('[data-action=agentDismiss]:disabled,[data-action=repoRemove]:disabled')){
  const row=b.closest('.db-row');
  if(row){
   row.classList.add('ack');
   const label=row.querySelector('.db-row-main span:not(.db-icon)');
   if(label)label.textContent=b.dataset.action==='agentDismiss'?'提示已移除':'项目已移除'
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
 for(const row of review.querySelectorAll('article[data-identity]')){
  const valid=live.has(row.dataset.identity);
  row.classList.toggle('unavailable',!valid);
  for(const b of row.querySelectorAll('button'))b.disabled=!valid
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
