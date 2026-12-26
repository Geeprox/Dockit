'use strict';
// Companion cards keep the existing application's bundle key. Opening or
// hiding a card never enables a connection or grants a data permission.
const dailyBundles={memo:'com.apple.Notes',due:'com.apple.reminders',warp:'dev.warp.Warp-Stable'};
const dailyKey=id=>native?'run.'+btoa(dailyBundles[id]).replaceAll('/','_'):id;
const daily={
 memo:{text:'',message:'',pending:null,undo:'',cursor:null,present:false},
 due:{state:'off',enabled:false,items:[]},warp:{installed:false,position:null},
 lastDue:'',undo:null
};
Object.assign(glyphs,{
 terminal:'M3 4h18v16H3ZM7 9l3 3-3 3m6 0h4',
 foldermini:'M2 7V5q0-1 2-1h5l2 3h9q2 0 2 2v9q0 2-2 2H4q-2 0-2-2ZM2 10h20',
 write:'M13 5H6q-3 0-3 3v10q0 3 3 3h10q3 0 3-3v-6M10 14l1-4L19 2l3 3-8 8Z',
 newtab:'M3 4h18v16H3ZM3 9h18M9 9V5m3 7v5m-2.5-2.5h5'
});
// Standalone artwork. On the Mac, NSWorkspace supplies the user's actual icons.
Object.assign(symbols,{
 memo:linear('parchment','#fff','#eef0f2')+linear('saffron','#ffe579','#ffbc0d')+tile('url(#parchment)')+
  '<path d="M0 29v-5Q0 0 24 0h52q24 0 24 24v5Z" fill="url(#saffron)"/><path d="M0 31h100" stroke="#d0a624" stroke-opacity=".25" stroke-width="2"/><path d="M0 35h100" stroke="#c3b38a" stroke-width="1.7" stroke-dasharray="3.3 2.6"/><path d="M0 50h100M0 66h100M2 82h96" fill="none" stroke="#bdc2cc" stroke-width="1.7"/>',
 due:linear('porcelain','#fff','#eff1f5')+tile('url(#porcelain)')+
  ['#078bff','#ff413d','#ffac03'].map((color,i)=>`<g transform="translate(24 ${24+i*26})"><circle r="9.1" fill="none" stroke="${color}" stroke-width="2.25"/><circle r="5.7" fill="${color}"/><path d="M18 0h43" stroke="#b5bac6" stroke-width="4.5" stroke-linecap="round"/></g>`).join('')
});
function dailyArt(id){
 const key=dailyKey(id);
 if(state.art[key]||desk.images[key])return deskImage(key);
 return id==='warp'?'<img class="art warp-preview" draggable="false" alt="" src="assets/warp-app.png">':art(id)
}
function dailyMark(id){
 const key=dailyKey(id);
 return `<span class="db-icon day-mark">${dailyArt(id)}${overlaysFor(key,state.hot.includes(key)&&prefs.showHeat)}</span>`
}
function dailyControls(id,hit,open){
 if(id==='memo')return hit('noteOpen','打开备忘录','','day-app')+hit('open',dailyDescription(id),id,'config');
 if(id==='due')return hit('reminderOpen','打开提醒事项','','day-app')+hit('open','查看到期提醒',id,'config');
 const {installed,position:p}=daily.warp;
 if(!installed)return open;
 const launch=hit('warpApp','打开 Warp','','day-app');
 return launch+(p?.available?hit('warpOpen','在 Warp 新标签打开 '+p.name,p.id,'day-tab')+hit('open','管理常用目录',id,'config day-menu'):open)
}
function dailyDescription(id){
 if(id==='memo')return daily.memo.text?'继续上次的速记':'写速记，或拖入文字和网页链接';
 if(id==='warp')return daily.warp.installed?'选择目录，或拖入一个访达文件夹':'设置常用目录';
 const d=daily.due;
 if(d.state==='ready'){
  const n=d.items.find(t=>!t.overdue);
  return [d.overdue?'已逾期 '+d.overdue+' 项':'',n?'下一项 · '+dueWhen(n):''].filter(Boolean).join('　')||'没有已设日期的未完成提醒'
 }
 return ({off:'连接提醒事项',loading:'正在读取提醒事项',requesting:'等待授权',denied:'检查提醒事项权限',restricted:'提醒事项访问受限',error:'提醒事项暂不可用'})[d.state]
}
const twoDigits=n=>String(n).padStart(2,'0');
function dueParts(t){
 const date=new Date(t.time*1000),today=new Date(),tomorrow=new Date(today);
 tomorrow.setDate(today.getDate()+1);
 const day=t.today?'今天':date.toDateString()===tomorrow.toDateString()?'明天':(date.getMonth()+1)+'/'+date.getDate();
 return {day,time:t.allDay?'全天':twoDigits(date.getHours())+':'+twoDigits(date.getMinutes())}
}
function dueWhen(t){
 const {day,time}=dueParts(t);
 const date=new Date(t.time*1000);
 return (date.getFullYear()!==new Date().getFullYear()&&!['今天','明天'].includes(day)?date.getFullYear()+'/':'')+day+' '+time
}
function dueDial(){
 const d=daily.due;
 if(d.state!=='ready'){
  const glyph=d.state==='off'?'plus':['requesting','loading'].includes(d.state)?'clock':d.state==='error'?'refresh':'lock';
  return `<span class="day-link">${icon(glyph,23)}</span>`
 }
 const n=d.items.find(t=>!t.overdue);
 if(!n)return d.overdue?`<b>${deskCount(d.overdue)}</b><small class="late">已逾期</small>`:`<span class="day-clear">${icon('check',24)}</span>`;
 const {day,time}=dueParts(n);
 const min=Math.ceil((n.time*1000-Date.now())/60000);
 const near=n.today&&!n.allDay&&min>0&&min<60;
 const main=n.allDay||(d.overdue&&!n.today)?day:time;
 const label=d.overdue?icon('warning',13)+' '+deskCount(d.overdue):n.allDay?'全天':near?min+' 分钟':day;
 return `<b>${main}</b><small class="${d.overdue?'late':near?'near':''}">${label}</small>`
}
function dailyFace(id){
 if(id==='memo')return `<span class="db-face day-memo${daily.memo.text?' inked':''}">${dailyMark(id)}
   <span class="day-pencil"><i></i><b></b></span><span class="day-stroke"></span></span>`;
 if(id==='due')return `<span class="db-face day-due">${dailyMark(id)}<span class="day-time">${dueDial()}</span></span>`;
 const p=daily.warp.position;
 const shortcut=p?.available&&daily.warp.installed;
 return `<span class="db-face day-warp">${dailyMark(id)}<span class="day-directory${p?'':' fresh'}">
  <span class="day-folder">${p?p.available?'<i></i>':icon('warning',17):icon('plus',16)}</span>
  ${p?`<b dir="auto">${esc(p.name)}</b>`:''}</span><span class="day-chevron">${icon(shortcut?'down':'right',13)}</span></span>`
}
function dailyCheck(){
 if(daily.due.state!=='ready')return;
 const stamp=dueDial();
 if(daily.lastDue===stamp)return;
 daily.lastDue=stamp;
 for(const el of document.querySelectorAll('.day-time'))el.innerHTML=stamp;
 if(glance==='due')$('#tip').textContent=deskTip('due',nodeFor('due'))
}
function dailyPanel(id){
 if(id==='due')return duePanel();
 if(id==='memo')return memoPanel();
 return warpPanel()
}
function dueContents(d){
  const row=t=>`<div class="day-row${t.overdue?' past':''}"><i></i><span dir="auto">${esc(t.title||'未命名提醒')}</span><time>${dueWhen(t)}</time></div>`;
  const past=d.items.filter(t=>t.overdue),next=d.items.filter(t=>!t.overdue);
  const section=(label,items)=>items.length?sub(label)+items.map(row).join(''):'';
  return `<div class="day-totals"><span><strong>${d.today}</strong>今天待办</span><span><strong>${d.overdue}</strong>已逾期</span></div>`+
    '<div class="day-scroll">'+section('接下来',next)+section('最近逾期',past)+
    (!d.total?note('暂无已设日期的未完成提醒。'):d.total>d.items.length?note('共 '+d.total+' 项，显示最近的 '+d.items.length+' 项。'):'')+'</div>'
}
function refreshDuePanel(){
 const feed=panel.querySelector('.day-feed');
 if(state.open!=='due'||daily.due.state!=='ready'||!feed)return false;
 // Always remove completed or deleted titles immediately. Keep the footer,
 // where Open and Disconnect live, fixed under the cursor until it leaves.
 const rows=feed.querySelector('.day-scroll');
 const top=rows.scrollTop,height=rows.getBoundingClientRect().height;
 feed.innerHTML=dueContents(daily.due);
 const next=feed.querySelector('.day-scroll');
 if(interacting(panel)){
  next.style.height=height+'px';held.panel='due'
 }
 next.scrollTop=top;
 positionPanel();return true
}
function duePanel(){
 const d=daily.due,ready=d.state==='ready';
 const busy=d.state==='requesting'||d.state==='loading';
 const refresh=d.enabled?deskIcon('reminderRefresh','refresh','刷新提醒','',busy):'';
 const open=act('reminderOpen','打开提醒事项'+icon('open',13),'','db-text');
 let body='';
 if(ready){
  body='<div class="day-feed">'+dueContents(d)+'</div>'
 }else{
  const hints={off:'在 Dock 看下一项到期时间。点开这张卡片才会显示标题。',denied:'没有提醒事项访问权限。可以在系统设置中重新允许 Dockit。',restricted:'这台 Mac 限制了提醒事项访问。',requesting:'请在系统弹窗中确认授权。',loading:'正在读取有到期日的提醒…',error:'暂时无法读取提醒事项。请稍后重试。'};
  body=note(hints[d.state]);
  if(!busy&&d.state!=='restricted'){
   if(d.state==='denied')body+=act('reminderSettings','打开系统设置','','btn full');
   body+=act(d.enabled?'reminderRefresh':'reminderConnect',d.state==='off'?'连接提醒事项':'重新连接','','btn primary full')
  }
  if(!d.enabled&&!busy&&d.state!=='restricted')body+=note(native?'macOS 要求完全访问。Dockit 仅读取未完成提醒的标题和日期，不会修改或发送给 AI。':'网页使用示例提醒，Mac 版需单独授权。')
 }
 return deskHeader('due',refresh)+body+`<div class="db-footer">${open}${d.enabled?act('reminderDisconnect','断开连接','','db-text'):''}</div>`
}
function warpPanel(){
 const {installed,position:p}=daily.warp,ok=p?.available;
 const badge=`<span class="day-badge">${dailyArt('warp')}</span>`;
 const title=p?esc(p.name):'常用文件夹';
 const detail=p&&!ok?'目录已失效，请重新选择':installed?p?'在此目录新开终端标签':'也可以拖文件夹到 Dock 上的 Warp':'未找到 Warp 稳定版，可用访达打开';
 const active=installed&&ok;
 const one=(action,title,glyph)=>act(action,icon(glyph,16)+title,p.id,'btn');
 const folder=p?`<div class="day-where">${ok?one('warpFinder','访达','foldermini'):''}${active?one('warpWindow','新窗口','screens')+act('warpOpen',icon('newtab',16)+'新标签',p.id,'btn primary'):''}</div>`:'';
 const repo=repoItem();
 const hint=installed&&repoOpenable(repo)?act('repoWarp',icon('branch',16)+`<span dir="auto">${esc(repoTitle(repo))}</span>`+icon('terminal',17),repo.id,'day-repo'):'';
 return deskHeader('warp',installed?deskIcon('warpApp','open','打开 Warp'):'')+
  `<div class="day-place">${badge}<div><strong dir="auto">${title}</strong><small>${detail}</small></div></div>`+folder+
  (!p?act('warpChoose',icon('foldermini',17)+'选择文件夹','','btn primary full'):
    `<div class="db-footer">${act('warpChoose','更换文件夹','','db-text')}${act('warpForget','取消固定',p.id,'db-text')}</div>`)+
  (hint?sub('从当前项目打开')+hint:'')+
  note('只传本机目录，不执行命令。拖入文件夹仅打开一次，保留原有固定目录。')
}

// Nothing here is part of prefs, requests to a model, or the app catalogue.
// A user selects each plain-text source. Browser URLs aren't available to Dockit.
function memoSources(){
 const picks=[],r=repoItem(),t=desk.ticket;
 const tabs=(state.tabs||[]).slice().sort((a,b)=>Number(!!b.active)-Number(!!a.active));
 for(const tab of tabs.slice(0,3))picks.push(['noteTab',tab.id,'chrome',tab.title]);
 if(t&&!t.expired&&!picks.some(p=>p[3]===t.name))picks.push(['notePoint',t.id,t.app,t.name]);
 if(r?.state==='ready')picks.push(['noteRepo',r.id,'branch',[repoTitle(r),r.branch].filter(Boolean).join(' · ')]);
 const file=desk.files.find(f=>f.available);
 if(file)picks.push(['noteFile',file.id,'file',file.name]);
 return picks
}
function memoButtons(){
 const picks=memoSources();
 const from=([action,id,app,text])=>`<button data-action="${action}" data-arg="${esc(id)}" data-text="${esc(text)}" title="${esc(text)}" class="memo-source">
  ${['branch','file'].includes(app)?icon(app,16):miniArt(app)}<span dir="auto">${esc(text)}</span>${icon('plus',13)}</button>`;
 return picks.length?sub('插入标题或名称')+`<div class="memo-picks">${picks.map(from).join('')}</div>`:''
}
function memoPanel(){
 const m=daily.memo,start=m.text.length,empty=!m.text.trim();
 return deskHeader('memo',deskIcon('noteOpen','open','打开备忘录','',!!m.pending))+
 `<div class="memo-sheet">
   <textarea id="memo-text" aria-label="速记内容" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" maxlength="4096" placeholder="写一句，或拖入文字和网页链接…" rows="4"></textarea>
   <footer><span class="memo-count">${start} / 4096</span>${act('noteClear','清空','','db-text',!start||!!m.pending)}${act('noteUndo','撤销清空','','db-text',!m.undo||!!m.pending)}</footer></div>`+
 memoButtons()+
 `<div class="memo-actions">${act('noteCopy',icon('copy',15)+'复制','','btn',empty||!!m.pending)}
  ${act('noteSave',icon('write',16)+'交给备忘录<kbd>⌘↵</kbd>','','btn primary',empty||!!m.pending)}</div>
  <p class="note memo-message" role="status">${esc(m.message||memoHint())}</p>
  <button class="db-text memo-fallback" data-action="noteCopyOpen" ${m.fallback?'':'hidden'} ${empty||m.pending?'disabled':''}>复制并打开备忘录 ${icon('open',13)}</button>`
}
function memoHint(){
 return native?'仅在本次运行中保留草稿。请在系统分享窗口确认保存。':'演示草稿只在本页保留。Mac 版可交给备忘录确认保存。'
}
// The HTML parser removes one initial line feed in a textarea. Always set
// its value as text, then return to the same line after switching cards.
function rememberMemoPosition(){
 const field=$('#memo-text'),m=daily.memo;
 if(!field||field.value!==m.text)return false;
 m.cursor={start:field.selectionStart,end:field.selectionEnd,direction:field.selectionDirection,top:field.scrollTop};
 return field===document.activeElement
}
function mountMemo(focus){
 const field=$('#memo-text'),m=daily.memo;
 if(!field)return;
 field.value=m.text;
 if(focus)field.focus({preventScroll:true});
 const c=m.cursor;
 field.setSelectionRange(c?.start??m.text.length,c?.end??m.text.length,c?.direction||'none');
 field.scrollTop=c?.top??field.scrollHeight
}
function syncMemo({focus=false,written=false}={}){
 const m=daily.memo,field=$('#memo-text');
 const present=!!m.text.trim();
 if(m.present!==present){
  m.present=present;
  if(native)post('memoPresence',{present})
 }
 if(!present||focus)m.cursor=null;
 if(field&&state.open==='memo'){
  if(field.value!==m.text)field.value=m.text;
  $('.memo-count').textContent=m.text.length+' / 4096';
  $('.memo-message').textContent=m.message||memoHint();
  $('.memo-fallback').hidden=!m.fallback;
  for(const button of panel.querySelectorAll('[data-action^=note]')){
   const action=button.dataset.action;
   if(!['noteSave','noteCopy','noteCopyOpen','noteClear','noteUndo','noteOpen'].includes(action))continue;
   const valid=action==='noteOpen'||(action==='noteUndo'?m.undo:action==='noteClear'?m.text:m.text.trim());
   button.disabled=!!m.pending||!valid
  }
  if(focus){field.focus({preventScroll:true});field.setSelectionRange(m.text.length,m.text.length);field.scrollTop=field.scrollHeight}
 }
 const tile=nodeFor('memo')?.querySelector('.day-memo');
 if(tile&&tile.classList.contains('inked')!==!!m.text){
   tile.classList.toggle('inked',!!m.text);describeTile(nodeFor('memo'),'memo');
   nodeFor('memo').querySelector('.config')?.setAttribute('aria-label',dailyDescription('memo'))
 }
 if(written&&!reduce())tile?.querySelector('.day-pencil')?.animate([{translate:'0 0'},{translate:'-4px 3px',offset:.35},{translate:'4px 2px',offset:.72},{translate:'0 0'}],{duration:430,easing:'ease-in-out'})
}
function insertMemo(action,id,node){
 const m=daily.memo;
 const choice=memoSources().find(([op,key])=>op===action&&String(key)===id);
 if(!choice||node.dataset.text!==String(choice[3])||(action==='noteTab'&&!currentTabButton(node))){
  m.message='来源已经变化，请重新选取。';updatePanel('memo');return
 }
 const next=m.text+(m.text&&!m.text.endsWith('\n')?'\n':'')+choice[3];
 if(next.length>4096){m.message='这条内容超过剩余长度，原稿已保留。';syncMemo();return}
 Object.assign(m,{text:next,undo:'',message:''});
 syncMemo({focus:true,written:true})
}
function sendMemo(action,node,copyAndOpen=false){
 const m=daily.memo;
 if(m.pending||(action!=='noteOpen'&&(!m.text.trim()||m.text.length>4096)))return;
 if(!native){
  if(action==='noteOpen'){demoTool('memo','打开备忘录');return}
  m.message=action==='noteCopy'?'演示未写入剪贴板。':'演示未写入备忘录。草稿已保留。';
  syncMemo({written:true});return
 }
 const nonce=crypto.randomUUID(),body={nonce};
 m.pending={nonce,action,text:m.text,copyAndOpen,panel:state.open};
 m.message='';syncMemo();
 if(action!=='noteOpen')body.text=m.text;
 if(action==='noteSave'){
  const {x,y,width,height}=node.getBoundingClientRect();
  body.rect=[x,y,width,height]
 }
 post(action,body)
}
function receiveNote(data){
 const m=daily.memo,p=m.pending;
 if(!p||p.nonce!==data.nonce||p.action!==data.action)return;
 m.message=data.message;
 if(data.status!=='pending')m.pending=null;
 const shared=p.action==='noteSave'&&data.status==='shared';
 if(p.action==='noteSave'&&data.status==='unavailable')m.fallback=true;
 if(p.action==='noteCopy'&&p.copyAndOpen&&data.status==='copied'&&state.open==='memo'&&m.text===p.text){
  // This step is available only through the explicitly labelled fallback.
  sendMemo('noteOpen',null,true);return
 }
 if(p.action==='noteOpen'&&data.status==='opened'&&state.open===p.panel&&m.text===p.text){
  m.message='';closePanel();
  if(p.copyAndOpen)toast('已复制，在备忘录中按 ⌘V 粘贴。');
  return
 }
 if(shared){
  m.fallback=false;
  if(m.text===p.text){m.text='';m.undo='';m.cursor=null}
  else m.message='已分享原稿，新修改仍在这里。'
 }
 syncMemo({written:shared});
 if(state.open==='memo')positionPanel();
 if(state.open!=='memo'&&data.status!=='pending'&&data.status!=='opened')toast(m.message)
}
panel.addEventListener('paste',e=>{
 const field=e.target;
 if(field.id!=='memo-text'||!e.clipboardData)return;
 const incoming=e.clipboardData.getData('text/plain').replace(/\r\n?/g,'\n');
 const size=field.value.length-(field.selectionEnd-field.selectionStart)+incoming.length;
 if(size<=field.maxLength)return;
 // WebKit would otherwise silently replace the selection with a truncated paste.
 e.preventDefault();
 daily.memo.message='超出 '+(size-field.maxLength)+' 个字符，未粘贴。原稿已保留。';syncMemo()
});
panel.addEventListener('input',e=>{
 if(e.target.id!=='memo-text')return;
 const m=daily.memo;
 m.text=e.target.value;m.undo='';
 if(!m.pending)m.message='';
 syncMemo()
});
panel.addEventListener('keydown',e=>{
 if(e.target.id!=='memo-text'||e.isComposing)return;
 if(e.key==='Enter'&&e.metaKey&&!e.repeat){
  e.preventDefault();panel.querySelector('[data-action=noteSave]')?.click()
 }
});

function dailyReceive(type,data){
 if(type==='noteResult'){receiveNote(data);return}
 if(type==='memoDrop'){dropClip(data.text);return}
 if(type==='memoHover'){memoHover(data.on);return}
 if(type==='warpHover'){nodeFor('warp')?.classList.toggle('drop-ready',data.on);return}
 if(type==='warp'){
  const prev=daily.warp;
  if(JSON.stringify(prev)===JSON.stringify(data))return;
  daily.warp=data;refreshDesk('warp');updateDeskPanel('warp');reportRects();
  if(prev.installed!==data.installed){updatePanel('repos');updatePanel('shelf')}
  return
 }
 if(type==='reminders'){
  daily.due=data.state==='ready'?data:{state:data.state,enabled:data.enabled,items:[]};
  daily.lastDue=dueDial();refreshDesk('due');
  if(!refreshDuePanel())updateDeskPanel('due')
 }
}
function dailyAction(action,arg,node){
 const w=daily.warp,p=w.position,m=daily.memo;
 switch(action){
 case 'dailyFit':fitDaily();break;
 case 'dailyUndo':undoDaily();break;
 case 'notePoint':case 'noteRepo':case 'noteFile':case 'noteTab':insertMemo(action,arg,node);break;
 case 'noteOpen':case 'noteCopy':case 'noteSave':sendMemo(action,node);break;
 case 'noteCopyOpen':
  if(state.open==='memo'&&m.fallback)sendMemo('noteCopy',node,true);
  break;
 case 'noteClear':case 'noteUndo':
  if(m.pending)return;
  if(action==='noteClear'){m.undo=m.text;m.text=''}
  else if(!m.text){m.text=m.undo;m.undo=''}
  m.message='';syncMemo({focus:true});break;
 case 'reminderConnect':case 'reminderDisconnect':case 'reminderRefresh':case 'reminderOpen':case 'reminderSettings':
  if(native){
   if(action==='reminderConnect')node.disabled=true;
   post(action);
   if(['reminderOpen','reminderSettings'].includes(action))closePanel()
  }else if(action==='reminderOpen'||action==='reminderSettings')demoTool('due','打开提醒事项');
  else dailyReceive('reminders',action==='reminderDisconnect'?{state:'off',enabled:false}:demoDue());
  break;
 case 'warpChoose':
  if(native)post(action);
  else dailyReceive('warp',{installed:true,position:{id:crypto.randomUUID(),name:p?.name==='Dockit'?'Source':'Dockit',available:true}});
  break;
 case 'warpApp':
  if(w.installed&&native){post('launch',{id:dailyKey('warp')});closePanel()}
  else if(!native)demoTool('warp');
  break;
 case 'warpForget':case 'warpWindow':case 'warpFinder':case 'warpOpen':
  if(!p||arg!==p.id)break;
  if(action==='warpForget'){
    if(native)post(action,{id:arg});else dailyReceive('warp',{...w,position:null});
    break
  }
  if(!p.available||(!w.installed&&action!=='warpFinder')){show('warp');break}
  if(native){post(action,{id:arg});closePanel()}
  else demoTool('warp',({warpOpen:'Warp 新标签',warpWindow:'Warp 新窗口',warpFinder:'访达'})[action]+' · '+p.name);
  break;
 case 'repoWarp':case 'shelfWarp':{
  const repo=action==='repoWarp';
  const source=repo?desk.repos.items.find(r=>r.id===arg&&repoOpenable(r)):desk.files.find(f=>f.id===arg&&f.available);
  if(!w.installed||!source){toast('此目录已不可用。');break}
  if(native){post(action,{id:arg});closePanel()}
  else demoTool('warp','Warp · '+(repo?repoTitle(source):source.name+' 所在目录'));
  break
 }
 }
}

// The bundle suggestions describe availability, never a guess at usage time.
function dailyMatches(apps){
 const keys=['finder','chrome','idea','codex','memo','due','warp'];
 return Object.fromEntries(keys.flatMap(id=>{
  const match=apps.find(a=>a.id===(dailyBundles[id]?dailyKey(id):id));
  return match?[[id,match]]:[]
 }))
}
function dailyOffer(apps){
 if(!apps.memo&&!apps.due&&!apps.warp)return '';
 const list=Object.keys(apps),pending=list.filter(id=>!enabled(plugins.get(id)));
 const icons=list.map(id=>`<span class="db-icon" title="${esc(apps[id].name)}">${dailyBundles[id]?dailyArt(id):deskImage(id)}</span>`).join('');
 const undo=daily.undo?.mode===prefs.mode;
 const button=undo?act('dailyUndo','撤销','','btn'):act('dailyFit',pending.length?'加入当前模式':'已加入','','btn primary',!pending.length);
 return `<div class="day-offer"><div><strong>${apps.codex||apps.idea||apps.warp?'日常开发':'常用组合'}</strong><div class="day-strip">${icons}</div></div>${button}</div>`
}
function fitDaily(){
 const ids=Object.keys(dailyMatches(desk.catalog)),v=arrangement().visibility;
 const entries=ids.filter(id=>!enabled(plugins.get(id))).map(id=>[id,v[id]]);
 if(!entries.length)return;
 daily.undo={mode:prefs.mode,entries};
 for(const [id] of entries)v[id]=true;
 apply(true);
 if(entries.some(([id])=>!nodeFor(id)))toast('空间不足的卡片已收入「更多应用」。')
}
function undoDaily(){
 if(!daily.undo||daily.undo.mode!==prefs.mode)return;
 const v=arrangement().visibility;
 for(const [id,original] of daily.undo.entries){
  if(v[id]!==true)continue;
  if(original===undefined)delete v[id];else v[id]=original
 }
 daily.undo=null;apply(true)
}

function demoDue(){
 const start=new Date(),next=new Date(start);
 next.setMinutes(start.getMinutes()+25,0,0);
 const item=(title,offset,allDay=false)=>{
   const d=new Date(next.getTime()+offset*60000);
   return {title,time:d.getTime()/1000,allDay,overdue:false,today:start.toDateString()===d.toDateString()}
 };
 const items=[item('核对构建结果',0),item('整理这次的排查记录',105),item('发出体验版',1440,true)];
 return {state:'ready',enabled:true,today:items.filter(t=>t.today).length,total:3,overdue:0,updated:Date.now()/1000,items}
}
function dailyDemoData(reset){
 if(native||(!reset&&daily.sampled))return;
 daily.sampled=true;
 daily.due=demoDue();
 daily.warp={installed:true,position:{id:'demo-place',name:'Dockit',available:true}};
 if(!state.running.includes('warp'))state.running.push('warp')
}

// Keep a drop editable. It must never open a site, write a note or launch an
// application on its own. Native drags come from ShelfWebView after mouse-up.
function dropClip(clip){
 memoHover(false);
 if(typeof clip!=='string'||!clip.trim()||state.review||state.fly)return;
 const m=daily.memo;
 const next=m.text+(m.text&&!m.text.endsWith('\n')?'\n':'')+clip;
 if(next.length>4096){toast('速记空间不足，已保留原稿。');return}
 Object.assign(m,{text:next,undo:'',message:'已放入草稿，请核对内容后再分享。'});
 if(state.open!=='memo')show('memo');
 syncMemo({focus:true,written:true})
}
function memoHover(on){
 nodeFor('memo')?.classList.toggle('drop-ready',on);
 $('#memo-text')?.classList.toggle('drop-ready',on)
}
if(!native){
 const overMemo=e=>e.target.closest('#dock .id-memo,#memo-text');
 document.addEventListener('dragover',e=>{
  if(!overMemo(e))return;
  e.preventDefault();
  const types=Array.from(e.dataTransfer.types);
  const ok=!types.includes('Files')&&types.some(t=>['text/plain','text/uri-list'].includes(t));
  e.dataTransfer.dropEffect=ok?'copy':'none';
  memoHover(ok)
 });
 document.addEventListener('dragleave',e=>{
  if(overMemo(e)&&!e.relatedTarget?.closest?.('#dock .id-memo,#memo-text'))memoHover(false)
 });
 document.addEventListener('drop',e=>{
  if(!overMemo(e))return;
  e.preventDefault();memoHover(false);
  const data=e.dataTransfer;
  if(data.files.length)return;
  const links=data.getData('text/uri-list').split(/\r?\n/).filter(s=>s&&!s.startsWith('#'));
  const text=links.length?links[0]:data.getData('text/plain').replace(/\r\n?/g,'\n');
  if(links.length){
    try{
      const u=new URL(text);
      if(links.length!==1||!['http:','https:'].includes(u.protocol)||u.username||u.password||/\s/.test(text))throw Error();
    }catch{toast('请拖入一个 HTTP 网页链接。');return}
  }
  dropClip(text)
 })
}
