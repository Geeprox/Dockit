'use strict';
function menubar(){
 if(native)return;
 $('#bar').innerHTML=`<button data-action="menu" data-arg="dockit" aria-label="Dockit 菜单"><svg width="16" height="19" viewBox="0 0 24 26" fill="currentColor"><path d="M17.7 0c0 3.7-2.8 6.2-5.7 6.1C11.9 3.6 14.2.4 17.7 0ZM21 8.5c-4.1 2.3-3.4 8 1 9.5-1 3.1-3.5 7.1-5.7 7.1-1.5 0-2.4-.9-4.1-.9-1.6 0-3 .9-4.2.9C5.1 25.1 1 18.5 1 13.6 1 8.8 4 6 7.6 6c1.8 0 3.2 1.1 4.5 1.1C13.4 7.1 15 6 17 6c1.6 0 3 .8 4 2.5Z"/></svg></button>`+
 act('open','Dockit','settings','brand')+act('menu','工作模式','mode','')+act('open','待处理','inbox','')+act('samples','状态演示','','wide')+act('attentionDemo','智能接手','','wide')+act('open','桌面','spaces','wide')+act('open','卡片库','library','')+act('open','演示','demo','')+
 '<span class="spacer"></span>'+act('open',icon(modes[prefs.mode][1],15)+modes[prefs.mode][0],'mode','wide')+
 `<span class="status wide"><svg viewBox="0 0 28 14" width="26" height="14" fill="currentColor"><rect x="1" y="1" width="23" height="12" rx="3" stroke="currentColor" fill="none"/><rect x="3" y="3" width="17" height="8" rx="1.4"/><path d="M26 5q3 2 0 4"/></svg></span>
 <span class="status wide"><svg width="17" height="15" viewBox="0 0 20 16" stroke="currentColor" stroke-width="2.6" fill="none"><path d="M.9 5Q10-2 19.1 5M4 8.5Q10 4 16 8.5M7 12Q10 9.7 13 12M9.4 14.1h1.2"/></svg></span>
 <button class="wide" data-action="open" data-arg="launch" aria-label="搜索">${icon('search',18)}</button>
 <button data-action="open" data-arg="settings" aria-label="设置"><svg width="16" height="16" viewBox="0 0 20 20" fill="white" fill-rule="evenodd"><path d="M4 1h12a4 4 0 0 1 0 8H4a4 4 0 0 1 0-8m1 1.7a2.3 2.3 0 0 0 0 4.6 2.3 2.3 0 1 0 0-4.6M4 11h12a4 4 0 0 1 0 8H4a4 4 0 0 1 0-8m11 1.7a2.3 2.3 0 0 0 0 4.6 2.3 2.3 0 1 0 0-4.6"/></svg></button>
 <button id="time" data-action="open" data-arg="clock"></button>`;
 updateTime();
}
function apply(move=false){save();renderDock(move);menubar();syncPeek();updatePanel(state.open)}
const modeNotice=$('#modeNotice');
let undoMode=null,autoAfter=0;
function dismissModeNotice(){
 clearTimeout(undoMode?.timer);
 undoMode=null;modeNotice.hidden=true;
 reportRects()
}
function placeModeNotice(){
 if(!undoMode)return;
 modeNotice.hidden=!!(state.open||state.fly||state.review||!night.hidden||!horizon.hidden);
 if(modeNotice.hidden)return;
 const left=clamped(tileCenter('mode')-32*zoom,10,innerWidth-modeNotice.offsetWidth-10);
 const other=(peek.hidden?recall:peek).getBoundingClientRect();
 const overlap=(!peek.hidden||!recall.hidden)&&left+modeNotice.offsetWidth+12>other.left&&left<other.right+12;
 modeNotice.style.left=left+'px';
 modeNotice.style.bottom=innerHeight-(overlap?other.top:dock.getBoundingClientRect().top)+13+'px'
}
function changeMode(v,automatic=false){
 if(!modes[v])return;
 state.afterFocus='';
 dismissModeNotice();closePanel();
 state.deferredMode=null;
 const from=prefs.mode;
 prefs.mode=v;apply(true);
 if(!automatic){toast('已切换到'+modes[v][0]+'模式');return}
 autoAfter=Date.now()+120000;
 undoMode={from,timer:setTimeout(dismissModeNotice,12000)};
 modeNotice.innerHTML=`<i class="theme-${v}">${icon(modes[v][1],16)}</i><span>已切到${modes[v][0]}模式</span>${act('undoMode','撤销','','undo-mode')}`;
 placeModeNotice();reportRects()
}
function suggestMode(mode){
 state.suggestion=mode;
 if(!prefs.auto||mode===prefs.mode||prefs.mode==='focus'||state.focusUntil||Date.now()<autoAfter)return;
 if(['engaged','switching','away'].includes(rhythm.phase)){
  state.deferredMode={mode,epoch:rhythm.epoch};return
 }
 if(!horizon.hidden||!night.hidden||!canReflow())return;
 changeMode(mode,true)
}
function switchCard(){
 const pending=state.pending;
 if(!pending)return '';
 return head('离开专注模式？','',icon('moon',21))+note('将在 '+Math.max(1,Math.ceil((pending.until-Date.now())/1000))+' 秒后进入'+modes[pending.mode][0]+'模式。')+
  foot('leaveFocus','立即切换','close','继续专注');
}
function cancelSwitch(){clearInterval(state.pending?.timer);state.pending=null}
function leaveFocus(){
 if(!state.pending)return;
 const mode=state.pending.mode;state.focusUntil=0;changeMode(mode)
}
function requestMode(mode){
 if(prefs.mode!=='focus'||mode==='focus'){changeMode(mode);return}
 cancelSwitch();
 state.pending={mode,until:Date.now()+8000,timer:setInterval(()=>{
   if(Date.now()>=state.pending.until)leaveFocus();else updatePanel('switch')
 },1000)};
 show('switch','inbox')
}
function itemAction(id){
 const p=plugins.get(id);
 if(!p)return;
 if(id==='energy'){
   if(visiblePower()){if(native)post('powerSettings');else if(signalDemo)nextSample('plug');else toast('演示 · 打开电池设置')}
   return
 }
 if(state.open&&state.anchor===id){closePanel();return}
 if(signalDemo||rehearsal){sampleResult('打开 '+names(id));return}
 if(id==='codex'&&!native){showCompletion();return}
 if(id==='codex'&&native&&state.installed?.has('codex')){post('launch',{id});closePanel();return}
 if(id==='folder'){showDownloads();return}
 if(id==='more'){show('more',id);return}
 if(p.action==='app'){
   if(!native&&state.hot.includes(id)&&prefs.showHeat)show('system',id);
   else if(native){post('launch',{id});closePanel()}
   else show('app',id);
 }else show(p.action,id);
}
function finishFocus(){state.focusUntil=0;changeMode(state.beforeTimer||'all')}
function refreshInbox(force=false){
 updateSlot(force);
 refreshItem('inbox');refreshItem('codex');
 layout();syncPeek();if(state.review)drawInbox();
}
function revealForDemo(id){
 if(id==='palette')changeMode('design');
 else if(!nodeFor(id))changeMode('all');
 if(!enabled(plugins.get(id))){arrangement().visibility[id]=true;apply(true)}
}
function onAction(action,arg,node){
 if(action!=='menu')closeFly();
 if((signalDemo||rehearsal)&&action==='open'&&arg==='spaces'){
   sampleResult('左右切换桌面');return
 }
 if(signalDemo&&!['samplePlay','sampleStep','sampleGroup'].includes(action)){
   stopSamples();
   if(['attentionDemo','workDemo','dailyDemo','replay','mode','demoReset','previewTabs','demoFocus','build','heat','switch'].includes(action)||action==='open'&&['settings','demo','mode','library','launch'].includes(arg))closeSamples()
 }
 if(rehearsal&&!['scene','playStory'].includes(action)){
  stopStory();
  if((['replay','dailyDemo','workDemo','previewTabs','mode','demoReset','attentionDemo','build','demoFocus','context'].includes(action)||action==='open'&&['demo','library','settings','mode','spaces','launch'].includes(arg)))closeStory()
 }
 switch(action){
 case 'samples':openSamples();break;
 case 'samplePlay':playSamples();break;
 case 'sampleStep':nextSample(arg);break;
 case 'sampleGroup':nextSample(({tasks:'active',memory:'rise',battery:'read'})[arg]);break;
 case 'closeSamples':closeSamples();break;
 case 'workLink':jumpJob(node);break;
 case 'openGrowth':
   if(growthCandidate()?.id!==node.closest('[data-id]')?.dataset.id)break;
   if(native)post('launch',{id:'monitor'});else if(signalDemo)sampleResult('打开活动监视器');
   break;
 case 'attentionDemo':startStory();break;
 case 'scene':showScene(arg);break;
 case 'closeStory':closeStory();break;
 case 'playStory':playStory();break;
 case 'menu':menu(arg,node);break;
 case 'open':show(arg);break;
 case 'service':
   service=service===arg?'':arg;updatePanel('connections');break;
 case 'connect':
   if(native)post('connect',{service:arg});
   if(arg==='codex')toast('正在刷新 Codex 额度…');
   break;
 case 'tabs':show('tabs','chrome');break;
 case 'previewTabs':previewWatched();break;
 case 'tabSettings':service='chrome';show('connections','chrome');break;
 case 'tab':
   if(!currentTabButton(node)){toast('标签页已变化，请重新选择。');updatePanel('connections');break}
   if(native)post('openTab',{id:Number(arg),title:node.dataset.title,...(node.dataset.token?{token:node.dataset.token}:{}),...(state.connection?{connection:state.connection}:{})});
   else toast('演示 · 切回 '+node.dataset.title);
   closePanel();break;
 case 'step':stepSpace(Number(arg));break;
 case 'item':if(!node?.classList.contains('source-icon')||Date.now()-lastDrag>250)itemAction(arg);break;
 case 'close':closePanel();break;
 case 'mode':requestMode(arg);break;
 case 'leaveFocus':leaveFocus();break;
 case 'undoMode':
   if(undoMode){
     autoAfter=Date.now()+120000;
     changeMode(undoMode.from);
     toast('已恢复'+modes[prefs.mode][0]+'布局，2 分钟内不自动切换')
   }
   break;
 case 'compact':
   if(canFold(arg)){
     arrangement().density[arg]=folded(arg)?'wide':'small';
     apply(true)
   }
   break;
 case 'dial':switchDial(arg);break;
 case 'roundLayout':setDials(!dialOptions().every(id=>folded(id)));break;
 case 'dialPlay':playDials();break;
 case 'adoptDials':adoptDials();break;
 case 'swatch':choosePaint(arg);break;
 case 'copyPaint':copyPaint();break;
 case 'revealFile':revealDownload(arg);break;
 case 'quotaDemo':
   if(native)break;
   closePanel();
   revealForDemo('codex');
   state.codex.remaining=state.codex.remaining>50?18:89;
   refreshItem('codex');
   break;
 case 'replay':arbDemo(arg);break;
 case 'pinReturn':
  if(native&&returnToken&&returnToken===arg&&!desk.ticket)post('pinReturn',{token:arg});
  break;
 case 'returnApp':
  if(native)post('returnApp',{token:arg});
  else{closePanel();toast('演示 · 已回到 '+(state.handoff?.origin||'IntelliJ IDEA'))}
  clearReturn();break;
 case 'welcome':closePanel();welcome();break;
 case 'build':
   if(native)break;
   closePanel();
   state.overlays[0].progress=state.overlays[0].progress===100?26:100;
   refreshItem('idea');break;
 case 'demoScene':
   revealForDemo(arg);
   itemAction(arg);break;
 case 'demoFocus':changeMode('focus');requestMode('dev');break;
 case 'inbox':openReview();break;
 case 'fold':foldReview();break;
 case 'lane':selectLane(arg);break;
 case 'reviewSources':foldReview(true);show('connections');break;
 case 'reviewSettings':foldReview(true);show('ai','inbox');break;
 case 'key':case 'forget':case 'directory':case 'addApp':post(action);break;
 case 'smartStart':
   if(native&&state.hasKey&&prefs.aiTabs==null&&prefs.aiApps==null){
    Object.assign(prefs,{aiTabs:true,aiApps:true,ai:true});apply()
   }
   break;
 case 'toggle':
   prefs[arg]=!prefs[arg];
   if(arg==='aiApps')prefs.aiTabs??=false;
   if(arg==='aiTabs')prefs.aiApps??=false;
   if(arg==='ai'){
    prefs.aiTabs??=false;prefs.aiApps??=false;
    if(!prefs.ai)state.deferredMode=null
   }
   if(native&&arg==='codex'&&!prefs.codex){prefs.threadNames=false;forgetThreadNames();state.codex={tasks:[]};ticketCheck();syncLocalNotices()}
   apply(arg==='segmented');
   if(native&&arg==='auto'&&prefs.auto&&!prefs.ai)toast('开启自动分析或手动分析后生效');
   break;
 case 'plugin':
   if(!plugins.has(arg)||fixed(arg))break;
   arrangement().visibility[arg]=!enabled(plugins.get(arg));
   apply(true);break;
 case 'restoreMode':
   prefs.layouts[prefs.mode]=newLayout();apply(true);toast('已恢复'+modes[prefs.mode][0]+'布局');break;
 case 'finish':prefs.finish=arg;apply();break;
 case 'reset':forgetThreadNames();if(native)post('pinTools',{ids:[]});dismissModeNotice();state.focusUntil=0;prefs=restoreSettings({city:prefs.city,weatherEnabled:!!prefs.weatherEnabled,ai:prefs.ai,aiApps:prefs.aiApps,aiTabs:prefs.aiTabs,codex:prefs.codex,signals:prefs.signals,notifications:prefs.notifications});apply();toast('已恢复初始布局');break;
 case 'launchApp':case 'process':
   if(native){post('launch',{id:arg});closePanel()}else toast('桌面演示 · 打开'+(arg==='monitor'?'活动监视器':names(arg)));break;
 case 'task':{
   const i=state.codex.tasks.findIndex((v,index)=>String(v.id??index)===arg);
   if(i<0){toast('任务已更新，请重新选择。');updatePanel('codex');break}
   state.task=i;state.thread=state.codex.tasks[i]?.id;show('task','codex');break
 }
 case 'skyPreview':playSky();break;
 case 'moonPreview':moonrise(true);break;
 case 'timer':
   if(state.focusUntil){finishFocus()}else{state.focusUntil=Date.now()+1500000;state.beforeTimer=prefs.mode;changeMode('focus');$('#toast').hidden=true;show('clock')}break;
 case 'refreshWeather':forecast(prefs.city);break;
 case 'demoReset':
   if(state.review)foldReview(true);
   closePanel();mutedPeek='';state.dismissed.clear();state.queue=demoQueue();state.snooze=[];state.codex=demoCodex();
   prefs.peek=true;refreshInbox(true);syncPeek(true);break;
 case 'complete':{
   if(!state.codex.tasks.length)state.codex=demoCodex();
   const t=state.codex.tasks.shift();(state.codex.completed??=[]).unshift(t);syncWork();
   state.queue.push({id:String(Date.now()),lane:'later',app:'codex',label:'Codex',title:t.title+'已完成',reason:'改动已准备好，等你查看。',target:'Codex · 工作区',cta:'检查结果'});
   closePanel();refreshInbox();
   showCompletion();break;
 }
 case 'heat':
   state.simHot=!state.simHot;state.hot=state.simHot?['chrome']:[];
   state.cpu=state.simHot?72:21;state.top[0].cpu=state.simHot?126:18;
   state.loadSamples.set('chrome',sample(16).concat([68,101,84,115,126]).slice(-16));closePanel();refreshItem('chrome');refreshItem('system');break;
 case 'wake':wakeReminders(Date.now(),arg);break;
 case 'skipWake':{
   const entry=state.snooze.find(s=>s.t.id===arg);
   if(!entry)break;
   state.dismissed.add(keyOf(entry.t));
   state.snooze=state.snooze.filter(s=>s!==entry);
   refreshInbox();break
 }
 case 'take':case 'snooze':case 'dismiss':{
   const t=state.queue.find(t=>t.id===arg);
   const identity=node?.closest('article[data-identity]')?.dataset.identity;
   if(!t||identity&&identity!==keyOf(t)||node?.closest('#peek')&&displayed!==keyOf(t)||node?.classList.contains('brief-go')&&(!inlineItem||keyOf(inlineItem)!==keyOf(t))){
    toast('这条提醒已更新。');refreshInbox();break
   }
   const plan=action==='snooze'?laterPlan(t,!!node?.closest('#peek')):null;
   if(action==='snooze'&&(!plan||(node&&node.textContent!==plan.label))){
     refreshInbox();break
   }
   if(action==='take'&&native){beginTake(t);break}
   state.queue=state.queue.filter(item=>item.id!==arg);
   if(action==='snooze'){
    if(!state.review)tuckReminder();
    state.snooze.push({t,until:plan.until,focus:!!plan.focus});mutedPeek='';
   }else{
    state.dismissed.add(keyOf(t));
    if(action==='dismiss'){refreshInbox(true);break}
    foldReview(true);
    state.handoff={...t,origin:rehearsal&&rhythm.front==='codex'?'Codex':'IntelliJ IDEA'};
    sampleResult('已定位到 '+(t.target||t.label));
    if(t.app==='codex')showCompletion()
   }
   refreshInbox(true);
   if(plan)showRecall(t,plan.until);
   break
 }
 case 'analyze':
  if(native){state.analyzing=true;state.aiStatus='正在分析…';post('analyze');updatePanel('ai')}
  else {state.suggestion='dev';openReview()}break;
 case 'context':
   closePanel();
   suggestMode('design');
   if(prefs.mode==='focus')toast('正在专注，已保留当前布局');
   else if(prefs.mode!=='design')show('context','figma');
   break;
 case 'accept':requestMode(arg);break;
 default:deskAction(action,arg,node)
 }
}
document.addEventListener('click',e=>{
 if(swell.contains(e.target)&&!review.contains(e.target))return;
 const button=e.target.closest('button');if(button?.disabled)return;
 if(button?.classList.contains('db-hit')&&Date.now()-lastDrag<250)return;
 if(button?.dataset.id){if(Date.now()-lastDrag>250)itemAction(button.dataset.id)}
 else if(button?.dataset.action)onAction(button.dataset.action,button.dataset.arg,button);
 else if(!e.target.closest('#panel,#fly,#dock'))closePanel()
});
document.addEventListener('contextmenu',e=>{
 if(e.target.closest('#panel')||state.review)return;
 e.preventDefault();
 if(signalDemo||rehearsal)return;
 const id=e.target.closest('[data-id]')?.dataset.id;
 if(id==='energy'){if(native&&visiblePower())post('powerSettings');return}
 menu(id||'options',null,e.clientX,e.clientY)
});
document.addEventListener('keydown',e=>{
 if(e.isComposing)return;
 if(e.key==='Escape'&&!e.defaultPrevented){
  if(!state.review&&!state.open&&!state.fly&&dock.contains(document.activeElement))document.activeElement.blur();
  if(state.review)foldReview();else if(state.fly)closeFly();else if(!modeNotice.hidden)dismissModeNotice();else if(!recall.hidden)hideRecall();else if(!state.open&&(!peek.hidden||inlineItem)&&firstNow()){mutedPeek=keyOf(firstNow());updateSlot(true);syncPeek()}else closePanel()}
 if(e.metaKey&&e.key===','){e.preventDefault();show('settings')}
 if(!e.defaultPrevented&&e.target.closest('#dock')&&['ArrowLeft','ArrowRight'].includes(e.key)){
   const nodes=$$('#dock button:not(:disabled)').filter(n=>n.offsetWidth);
   nodes[(nodes.indexOf(e.target)+(e.key==='ArrowLeft'?-1:1)+nodes.length)%nodes.length].focus()
 }
});
panel.addEventListener('pointerdown',e=>{
 if(e.target.id==='playhead'&&demoFrame)playDials()
});
document.addEventListener('input',e=>{
 if(e.target.id==='playhead'){stopDials();seekDials(+e.target.value);dialControl()}
 if(e.target.id==='size'){
  prefs.size=+e.target.value;
  if(native&&trayCapacity()!==renderedCapacity)refreshInventory();
  layout();positionPanel();save()
 }
 if(e.target.id==='search')$('#results').innerHTML=results(e.target.value)
});
document.addEventListener('change',e=>{if(e.target.id==='city')forecast(e.target.value)});
let lastNarrow=narrow(),lastLayout=adaptiveWidth();
window.addEventListener('resize',()=>{
 if(narrow()!==lastNarrow||lastLayout!==adaptiveWidth()||trayCapacity()!==renderedCapacity){
   lastNarrow=narrow();lastLayout=adaptiveWidth();
   // Hold a live pointer or open menu to its existing target until release.
   if(native)refreshInventory();else renderDock()
 }
 stage.style.width='';hideTip();layout();updateSlot(!native);positionPanel();closeFly()});
setInterval(()=>{
 updateTime();
 const now=Date.now();
 passiveUpdate(ticketCheck);dailyCheck();
 if(state.snooze.length)wakeReminders(now);
 if(routeNotices(now))passiveUpdate(()=>refreshInbox());
 for(const t of rowsFor('now')){
     if(!updateDeadline(t,now))continue;
     if(state.review&&state.lane==='now')passiveUpdate(drawInbox);
 }
 if(!peek.hidden&&firstNow())updatePeek(firstNow());
 if(inlineItem||firstNow())updateSlot();
 if(state.focusUntil&&Date.now()>=state.focusUntil){
  state.focusUntil=0;state.afterFocus=state.beforeTimer||'all';
  updatePanel('clock');flushHeld()
 }
 if(state.focusUntil&&state.open==='clock')updateTimer();
},1000);
setInterval(()=>{
 if(document.hidden)return;
 if(!native){
  state.cpu=clamped(state.cpu+Math.random()*14-7,state.simHot?60:12,state.simHot?88:35);
  state.history.push(state.cpu);state.history=state.history.slice(-40);
  state.top[0].cpu=state.simHot?Math.round(90+Math.random()*50):18;
  trackLoad();if(state.simHot&&!inspectLoads)refreshItem('chrome');
  refreshItem('system');passiveUpdate(()=>updatePanel('system'))
 }
},2400);
setInterval(()=>{if(state.weather&&!state.weather.sample)forecast(prefs.city)},900000);
renderDock();menubar();
if(native)post('ready');else{
 syncPeek(true);
 const previewRoute=()=>{
  const route=location.hash.slice(1);
  closeSamples(false);
  if(!route||route==='signals'||acts[route]){
   workPreview(false,true);
   const intro=!route&&!reduce();
   openSamples(intro?'stable':acts[route]?route:'rise');
   if(intro)signalDemo.intro=setTimeout(()=>{if(signalDemo&&canReflow())nextSample('rise')},850);
   return
  }
  if(route==='attention'){startStory();return}
  closeStory(false);
  if(!route||route==='daily'||route==='work'||route==='cards'||route==='matches'||desks[route]){workPreview(false,!route||route==='daily'||!!dailyBundles[route]);if(dailyBundles[route]){arrangement().visibility[route]=true;renderDock()}if(route==='cards'||route==='matches'||desks[route])show(route==='cards'?'library':route)}
  else if(route==='tabs')previewWatched();
  else if(route==='codex'){workPreview(false,true);show('codex')}
  else if(route==='dials')show('dials');
  else if(['quiet','rush','focus','test'].includes(route))arbDemo(route);
  else if(route==='spaces')show('spaces');
  else if(route==='launch')welcome()
 };
 window.addEventListener('hashchange',previewRoute);
 window.addEventListener('load',previewRoute,{once:true});

 if(location.hash==='#moon')window.addEventListener('load',()=>moonrise(true),{once:true});
}
