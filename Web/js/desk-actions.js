'use strict';
function deskRequest(name){
 if(name==='memo')requestAnimationFrame(()=>{
  if(state.open!=='memo'||panel.contains(document.activeElement))return;
  const field=$('#memo-text');
  if(!field)return;
  const top=field.scrollTop;
  field.focus({preventScroll:true});field.scrollTop=top
 });
 if(!native)return;
 if(name==='warp'||name==='repos'||name==='shelf')post('warpRefresh');
 if(name==='due'&&daily.due.enabled)post('reminderRefresh');
 if(name==='threads'&&prefs.codex)requestThreads();
 if(name==='duo'||name==='matches'||name==='pickTool'&&!desk.loaded)post('catalog');
 if(name==='shelf')post('shelfSend');
 if(name==='repos')post('repoRefresh')
}
function updateDeskPanel(name){
 if(state.open!=='library'&&state.open!==name)return;
 const row=document.activeElement;
 const key=panel.contains(row)?[row.dataset.action,row.dataset.arg]:null;
 const scroll=[...panel.querySelectorAll('.db-apps,.db-filter,.db-list,.db-sources')].map(el=>[el.scrollLeft,el.scrollTop]);
 updatePanel(state.open);
 if(key&&key[0])Array.from(panel.querySelectorAll('button')).find(b=>b.dataset.action===key[0]&&b.dataset.arg===key[1])?.focus({preventScroll:true});
 panel.querySelectorAll('.db-apps,.db-filter,.db-list,.db-sources').forEach((el,i)=>{if(scroll[i])el.scrollTo(...scroll[i])})
}
function deskReceive(type,data){
 switch(type){
 case 'memoDrop':case 'memoHover':case 'reminders':case 'warp':case 'warpHover':case 'noteResult':dailyReceive(type,data);break;
 case 'recentThreads':
  if(state.open==='threads'&&prefs.codex&&!!data.showNames===!!prefs.threadNames){
   desk.threads={...data,loading:false};updatePanel('threads')
  }
  break;
 case 'threadExpired':
  if(desk.ticket?.kind==='thread'&&desk.ticket.ref===data.id){
    desk.ticket.expired=true;refreshDesk('ticket');updateDeskPanel('ticket')
  }
  break;
 case 'localTools':
  desk.catalog=data.apps;desk.loaded=true;desk.matchLoaded=true;Object.assign(desk.images,data.art);
  updateDeskPanel(['matches','pickTool'].includes(state.open)?state.open:'duo');break;
 case 'chosenTool':
  if(!desk.catalog.some(v=>v.id===data.id))desk.catalog.unshift(data);
  if(data.art)desk.images[data.id]=data.art;
  if(state.open==='pickTool'){desk.filter='';deskAction('pickTool',data.id)}
  break;
 case 'pinned':
  desk.pins=data.names;refreshDesk('pings');Object.assign(desk.images,data.art);
  refreshDesk('duo');updateDeskPanel('duo');updatePanel('pings');break;
 case 'pairs':
  desk.pairs=data;updateDeskPanel('duo');break;
 case 'repositories':{
  if(JSON.stringify(desk.repos)===JSON.stringify(data))return;
  const a=repoItem();desk.repos=data;const b=repoItem();
  for(const e of data.editors)if(e.art)desk.images[e.id]=e.art;
  if(prefs.repoSetup){
   const ids=new Set(data.items.map(r=>r.id));
   const removed=Object.keys(prefs.repoSetup).filter(id=>!ids.has(id));
   if(removed.length){for(const id of removed)delete prefs.repoSetup[id];save()}
  }
  refreshDesk('repos',!!b&&b.state==='ready'&&JSON.stringify(a)!==JSON.stringify(b));
  updateDeskPanel('repos');updatePanel('warp');ticketCheck();break
 }
 case 'shelf':{
  const n=desk.files.length;
  desk.files=data.items;
  refreshDesk('shelf',n!==desk.files.length);
  updateDeskPanel('shelf');break
 }
 case 'shelfHover':nodeFor('shelf')?.classList.toggle('drop-ready',data.on);break;
 case 'agentEvents':{
  const fresh=data.items.some(v=>!desk.events.items.some(old=>old.id===v.id));
  desk.events=data;refreshDesk('pings',fresh);updateDeskPanel('pings');break
 }
 case 'bookmark':
  if(data.automatic&&(desk.ticket||!prefs.keepReturn||!nodeFor('ticket')))break;
  setTicket({kind:'app',app:data.app,id:data.id,name:data.name,automatic:!!data.automatic});
  break;
 case 'bookmarkExpired':
  if(data.id===desk.ticket?.id){desk.ticket.expired=true;refreshDesk('ticket');updateDeskPanel('ticket')}
  break
 }
}
function pinTools(){
 const ids=[...new Set([...pairIDs(),...Object.values(prefs.hosts||{})])];
 if(native)post('pinTools',{ids});
 save()
}
function installDesk(id){
 if(!desks[id]||enabled(plugins.get(id)))return;
 arrangement().visibility[id]=true;
 apply(true);
 if(!nodeFor(id)&&native)toast('空间不足，已放入「更多应用」。')
}
function setPair(a,b){
 if(!a||!b||a===b)return;
 prefs.duo=[a,b];
 pinTools();installDesk('duo');
 if(arrangement().mergePair)renderDock(true);
 refreshDesk('duo',true);
 if(state.open==='pickTool')show('duo');else updateDeskPanel('duo')
}
function setTicket(target){
 const prior=desk.ticket;
 if(prior&&!prior.expired&&target.kind!=='app'&&target.kind===prior.kind&&target.ref===prior.ref&&
    target.editor===prior.editor&&target.connection===prior.connection&&target.token===prior.token&&
    (target.kind!=='tab'||target.name===prior.name)){
  if(target.kind==='thread'){prior.name=target.name;refreshDesk('ticket')}
  installDesk('ticket');closePanel();toast('已在回程签中，保留原计时。');return
 }
 if(target.kind!=='app'&&native)post('forgetApp');
 if(native&&(target.kind==='thread'||desk.ticket?.kind==='thread'))post('pinThread',{id:target.kind==='thread'?target.ref:null});
 desk.ticket={id:crypto.randomUUID(),since:Date.now(),expired:false,...target};
 desk.lastAge=ticketAge();
 if(target.automatic){
  passiveUpdate(()=>{refreshDesk('ticket',true);updateDeskPanel('ticket')});
  return
 }
 installDesk('ticket');refreshDesk('ticket',true);
 if(state.open==='ticket')updatePanel('ticket');
 else{closePanel();toast('已留回程签 · '+target.name)}
}
function demoTool(id,label){
 closePanel();toast('演示 · '+(label||'打开 '+deskName(id)))
}
function deskLaunch(id){
 if(!native){demoTool(id);return}
 post('tool',{id});closePanel()
}
function resumeTicket(id){
 ticketCheck();
 const t=desk.ticket;
 if(!t||t.id!==id||t.expired){show('ticket');return}
 if(!native){demoTool(t.app,'回到 '+t.name);return}
 switch(t.kind){
  case 'app':post('resumeApp',{id:t.id});break;
  case 'tab':post('openTab',{id:t.ref,title:t.name,connection:t.connection,...(t.token?{token:t.token}:{})});break;
  case 'thread':post('openThread',{id:t.ref});break;
  case 'repo':post('repoOpen',{id:t.ref,editor:t.editor});break
 }
 closePanel()
}
function workStep(direction){
 if(spaceWaiting||![-1,1].includes(direction))return;
 closePanel();
 if(native){spaceWaiting=true;post('space',{direction});return}
 const next=spaceIndex+direction;
 if(next<0||next>=demoSpaces.length){toast('演示 · 已在最外侧桌面');return}
 spaceIndex=next;
 workSpaceResult({ok:true,direction},true);
 toast('演示 · 桌面 '+(next+1))
}
function workSpaceResult(data,demo=false){
 if(!demo&&state.open==='spaces')return;
 if(!data.ok){if(data.text&&data.access!==false)toast(data.text);return}
 if(reduce())return;
 nodeFor('desktops')?.querySelectorAll('.db-screen i').forEach(el=>{
  el.animate([{translate:'0 0'},{translate:(data.direction*-29)+'px 0',offset:.68},{translate:'0 0'}],
  {duration:450,easing:'cubic-bezier(.2,.72,.2,1)'})
 })
}
function demoFile(name){
 if(desk.files.some(f=>f.name===name)||desk.files.length>=12){toast('文件已在暂存夹中，或暂存夹已满');return}
 deskReceive('shelf',{items:[...desk.files,{id:crypto.randomUUID(),name,available:true}]})
}
function deskAction(action,arg,node){
 switch(action){
 case 'fitCard':{
  if(!desks[arg])break;
  installDesk(arg);show(arg);break
 }
 case 'fitPair':{
  const ids=[arg,node.dataset.second];
  if(pairIDs().length||ids.some(id=>!desk.catalog.some(app=>app.id===id))){show('duo');break}
  setPair(...ids);show('duo');break
 }
 case 'libraryToggle':{
  if(!desks[arg])break;
  const on=enabled(plugins.get(arg));
  if(on){arrangement().visibility[arg]=false;apply(true)}
  else installDesk(arg);
  if(state.open==='library'&&!on&&((arg==='duo'&&!pairIDs().length)||(arg==='repos'&&!repoItem())||(arg==='pings'&&!desk.events.enabled.length)))show(arg);
  break
 }
 case 'mergePair':arrangement().mergePair=!arrangement().mergePair;apply(true);break;
 case 'pick':
  desk.edit=arg;desk.draft=pairIDs().slice();desk.filter='';show('pickTool',arg==='duo'?'duo':'pings');break;
 case 'filterTools':desk.filter=arg;updateDeskPanel('pickTool');$('.db-apps').scrollTop=0;break;
 case 'chooseTool':if(native)post('chooseTool');break;
 case 'pickTool':
  if(!desk.catalog.some(v=>v.id===arg))break;
  if(desk.edit==='duo'){
   if(desk.draft.includes(arg))desk.draft=desk.draft.filter(id=>id!==arg);
   else desk.draft=[...desk.draft.slice(-1),arg];
   updateDeskPanel('pickTool')
  }else if(desk.types[desk.edit]){
   prefs.hosts={...prefs.hosts,[desk.edit]:arg};pinTools();refreshDesk('pings');show('pings')
  }
  break;
 case 'savePair':setPair(...desk.draft);break;
 case 'pinPair':setPair(arg,node.dataset.second);break;
 case 'flipPair':setPair(...pairIDs().slice().reverse());break;
 case 'flipDraft':desk.draft.reverse();updateDeskPanel('pickTool');break;
 case 'tool':deskLaunch(arg);break;
 case 'swap':
  if(native){post('swap',{id:arg});closePanel()}else demoTool(arg);
  break;
 case 'clearPairs':case 'enablePairs':{
  const enabled=action==='clearPairs'?desk.pairs.enabled:!desk.pairs.enabled;
  if(native){post(action==='clearPairs'?'resetPairs':'pairing',{enabled});break}
  deskReceive('pairs',{enabled,current:'',previous:'',names:{},suggestions:[]});break
 }
 case 'repoLabel':{
  const r=repoItem();
  if(!r||r.id!==arg)break;
  const box=panel.querySelector('.db-opener');
  box.innerHTML=`<input id="project-name" maxlength="16" placeholder="留空恢复默认" value="${esc(repoPref(r).label||'')}" aria-label="Dock 中的项目简称">${deskIcon('cancelLabel','x','取消修改')}${act('saveLabel','保存',arg,'btn primary')}`;
  $('#project-name').select();
  break
 }
 case 'cancelLabel':updatePanel('repos');break;
 case 'saveLabel':{
  const r=repoItem(),field=$('#project-name');
  if(field&&r&&r.id===arg)repoChoice(r,{label:field.value.trim().slice(0,16)});
  break
 }
 case 'selectRepo':
  if(desk.repos.items.some(r=>r.id===arg)){prefs.repo=arg;save();refreshDesk('repos',true);updateDeskPanel('repos')}
  break;
 case 'repoRefresh':
  if(native)post('repoRefresh');else toast('演示 · 本机分支已更新');break;
 case 'repoAdd':case 'repoRemove':
  if(native){if(action==='repoRemove')node.disabled=true;post(action,{id:arg});break}
  if(action==='repoAdd'){
   const r=sampleRepos().find(v=>!desk.repos.items.some(item=>item.id===v.id));
   if(r)deskReceive('repositories',{...desk.repos,items:[...desk.repos.items,r]})
  }else deskReceive('repositories',{...desk.repos,items:desk.repos.items.filter(r=>r.id!==arg)});
  break;
 case 'repoQuick':{
  const r=desk.repos.items.find(v=>v.id===arg);
  if(!repoOpenable(r)||repoEditor(r).missing){show('repos');break}
  if(native){post('repoOpen',{id:arg,editor:repoEditor(r).id});closePanel()}
  else demoTool('',repoEditor(r).name+' · '+repoTitle(r));
  break
 }
 case 'pinRepo':{
  const r=desk.repos.items.find(v=>v.id===arg);
  if(repoOpenable(r)&&!repoEditor(r).missing)setTicket({kind:'repo',ref:r.id,name:repoTitle(r),app:repoEditor(r).id,editor:repoEditor(r).id});
  break
 }
 case 'shelfClear':case 'shelfRemove':case 'shelfAdd':case 'shelfReveal':
  if(native){post(action,{id:arg});if(action==='shelfReveal')closePanel();break}
  if(action==='shelfReveal'){demoTool('finder','在访达中显示文件');break}
  if(action==='shelfAdd'){demoFile('预览 '+(desk.files.length+1)+'.png');break}
  deskReceive('shelf',{items:action==='shelfClear'?[]:desk.files.filter(f=>f.id!==arg)});break;
 case 'copyAll':case 'copyPaths':case 'copyItem':
  if(native)post('shelfCopy',{all:action!=='copyItem',id:arg,paths:action==='copyPaths'});
  else toast('演示 · Mac 版将复制'+(action==='copyPaths'?'路径':'文件'));
  break;
 case 'fromDownloads':showDownloads(true);break;
 case 'stageDownload':{
  const name=state.files?.[+arg];
  if(!name)break;
  if(native)post('shelfDownload',{index:+arg,name});else demoFile(name);
  show('shelf');break
 }
 case 'rememberFront':
  if(native)post('rememberApp');else setTicket({kind:'app',name:'IntelliJ IDEA',app:'idea'});break;
 case 'clearTicket':if(native&&desk.ticket?.kind==='thread')post('pinThread');desk.ticket=null;if(native)post('forgetApp');refreshDesk('ticket');updatePanel('ticket');break;
 case 'ticketTimer':
  if(!desk.ticket||![0,10,25].includes(+arg))break;
  desk.ticket.minutes=+arg;desk.ticket.due=arg==='0'?0:Date.now()+(+arg)*60000;
  ticketCheck();updatePanel('ticket');break;
 case 'pinTab':{
  if(!currentTabButton(node)){toast('标签页已变化，请重新选择。');updatePanel(state.open);break}
  const tab=state.tabs?.find(t=>t.id===+arg);
  if(tab)setTicket({kind:'tab',ref:tab.id,app:'chrome',name:tab.title,connection:state.connection,token:tab.token});
  break
 }
 case 'pinThread':{
  const t=(state.open==='threads'?recentRows():state.codex.tasks).find(v=>v.id===arg);
  if(t)setTicket({kind:'thread',ref:t.id,app:'codex',name:t.title});
  break
 }
 case 'resumeTicket':resumeTicket(arg);break;
 case 'refreshThreads':requestThreads();break;
 case 'threadNames':
  prefs.threadNames=!prefs.threadNames;
  forgetThreadNames();save();requestThreads();break;
 case 'openThread':
  if(native){post('openThread',{id:arg});closePanel()}
  else demoTool('codex');
  break;
 case 'agentSetup':case 'agentDisable':case 'agentDismiss':{
  if(native){if(action==='agentDismiss')node.disabled=true;post(action,action==='agentDismiss'?{id:arg}:{source:arg});break}
  const {enabled,items}=desk.events;
  if(action==='agentSetup'){
   deskReceive('agentEvents',{enabled:[...new Set([...enabled,arg])],items:[{id:crypto.randomUUID(),source:arg,time:Date.now()/1000},...items]});
   toast('演示 · 模拟收到一条许可提示')
  }else if(action==='agentDisable')deskReceive('agentEvents',{enabled:enabled.filter(v=>v!==arg),items:items.filter(v=>v.source!==arg)});
  else deskReceive('agentEvents',{enabled,items:items.filter(v=>v.id!==arg)});
  break
 }
 case 'openAgent':{
  const e=desk.events.items.find(v=>v.id===arg);
  if(!e)break;
  const host=prefs.hosts?.[e.source];
  if(host)deskLaunch(host);else deskAction('pick',e.source);
  break
 }
 case 'quickSpace':workStep(Number(arg));break;
 case 'workDemo':workPreview(true);break;
 case 'dailyDemo':workPreview(true,true);break;
 default:dailyAction(action,arg,node)
 }
}
document.addEventListener('change',e=>{
 if(e.target.id==='repo-editor'){
  const r=repoItem();
  if(r?.id===e.target.dataset.project)repoChoice(r,{editor:e.target.value})
 }
});
panel.addEventListener('input',e=>{if(e.target.id==='thread-filter')filterThreads(e.target.value)});
panel.addEventListener('keydown',e=>{
 if(e.isComposing)return;
 if(e.target.id==='thread-filter'&&e.key==='Escape'&&e.target.value){
  e.preventDefault();e.target.value='';filterThreads('');return
 }
 if(e.target.id!=='project-name')return;
 if(e.key==='Enter'){e.preventDefault();panel.querySelector('[data-action=saveLabel]').click()}
 if(e.key==='Escape'){e.preventDefault();updatePanel('repos')}
});
panel.addEventListener('scroll',()=>{if(state.open==='shelf'||state.open==='memo')reportRects(true)},{passive:true});
// The preview is self-contained. None of these samples is installed on Mac.
function sampleRepos(){
 return ['Dockit','Companion','Sketchbook','Workbench'].map((name,i)=>({
  id:'sample-'+i,name,branch:['main','fix/sync','trunk','dev'][i],state:'ready',
  changed:[3,1,0,4][i],staged:[2,0,0,2][i],untracked:i===1?1:0,conflicts:i===1?1:0,ahead:i,behind:0
 }))
}
function workPreview(reset=false,day=false){
 if(native)return;
 if(reset)closePanel();
 state.automatic=true;
 if(day){
  state.queue=[];arrivals.clear();state.snooze=[];state.dismissed.clear();mutedPeek='';
  state.codex=demoCodex()
 }
 state.tabs=[{id:5,title:'Dockit · Pull requests',active:false},{id:8,title:'AppKit · Apple Developer',active:true}];
 state.connection='preview';
 state.codex.tasks.forEach((t,i)=>{t.id='demo-'+i});
 desk.catalog=['messages','figma','chrome','idea','codex','safari','finder'].map((id,i)=>({
   id,name:names(id),editor:id==='idea'?'idea':null,category:['协作','设计','浏览器','开发','开发','浏览器','文件'][i],running:i<5,pinned:i<3
 }));
 desk.catalog.push(...Object.keys(dailyBundles).map(id=>({id,name:desks[id].name,category:{memo:'笔记',due:'日程',warp:'终端'}[id],running:id==='warp'})));
 desk.loaded=true;
 dailyDemoData(reset);
 desk.repos={items:sampleRepos().slice(0,2),editors:[{id:'idea',name:'IntelliJ IDEA'}]};
 desk.files=['构建报告.pdf','时间线.png','日志.zip'].map((name,i)=>({id:'f'+i,name,available:true}));
 desk.events={items:[{id:'sample',source:'qoder',time:Date.now()/1000}],enabled:['qoder']};
 const preset=day?'daily':'work';
 if(reset||prefs.workshop!==preset){
  prefs.duo=['messages','figma'];prefs.repoSetup={'sample-0':{editor:'idea'},'sample-1':{editor:'idea'}};prefs.repo='sample-0';prefs.mode='all';
  Object.assign(arrangement().visibility,{duo:false,messages:false,figma:false,safari:false,clock:true,weather:true,pings:false,desktops:false,shelf:true,ticket:true,repos:true});
  Object.assign(arrangement().visibility,{memo:false,due:false,warp:false,ticket:!day,weather:!day,shelf:!day,repos:!day,chrome:true,codex:true,idea:true});
  prefs.workshop=preset
 }
 desk.ticket=day?null:{kind:'tab',ref:5,name:state.tabs[0].title,app:'chrome',connection:state.connection,since:Date.now()-180000,id:'preview-tab'};
 renderDock();menubar()
}
