'use strict';
const phaseLabel={running:'构建中',failed:'构建失败',succeeded:'构建成功',cancelled:'已取消'};
const ideStatus=()=>state.idea?(phaseLabel[state.idea.phase]+(state.idea.count>1?' × '+state.idea.count:'')):'等待构建';
let service='';
function connectionsCard(){
 const tabs=state.tabs||[],d=state.codex;
 const {idea,qoder,ding,trusted}=connectionsLive;
 const rowButton=(id,title,detail,artwork)=>{
  const open=service===id;
  return `<button class="connection" data-action="service" data-arg="${id}" aria-expanded="${open}">${artwork}<span>${title}</span><small>${esc(detail)}</small>${icon(open?'down':'right',14)}</button>`
 };
 const connect=(id,title)=>act('connect',title,id,'btn full');
 const tabsList=state.automatic||tabs.length>4?go('tabs','浏览已连接的标签页','search'):tabs.map(watchedRow).join('');
 const chromeState=state.automatic?'自动发现 · '+tabs.length:tabs.length?'手选 · '+tabs.length:state.registered?'等待连接':'未配置';
 const usage=d.remaining==null?(prefs.codex?d.error||'读取中…':'未启用'):'剩余 '+percent(d.remaining);
 return head('应用连接')+
 rowButton('codex','Codex',usage,brandIcon('codex'))+
 (service==='codex'?`<div class="service-body">${
   note('查询本机 Codex 账户额度，从近期会话识别任务起止和待输入事件。会话内容留在本机。')+
   toggle('toggle','读取本机状态',prefs.codex,'codex')+
   (prefs.codex?act('open','额度和任务','codex','btn full')+connect('codex','重新读取额度'):'')
 }</div>`:'')+
 (native?rowButton('qoder','Qoder',qoder.status||'未启用',qoder.id?brandIcon(qoder.id):brandIcon('code'))+
 (service==='qoder'?`<div class="service-body">${
   (qoder.team?note('读取团队成员总额度，不代表共享上限。')+
    connect('qoderRefresh','重新读取')+connect('qoderRemove','移除团队连接'):
    note('个人版仅识别 Qoder 窗口中向辅助功能开放的套餐用量。请展开用量界面。未能识别或超过三分钟时收起余量条。')+
    toggle('toggle','读取可见用量',prefs.qoderScreen,'qoderScreen')+
    (prefs.qoderScreen&&!trusted?connect('access','打开辅助功能设置'):''))+
   connect('qoderSetup',qoder.team?'更新团队连接':'使用团队 OpenAPI')
 }</div>`:'')+
 rowButton('ding','钉钉',ding.status||'未启用',ding.id?brandIcon(ding.id):brandIcon('messages'))+
 (service==='ding'?`<div class="service-body">${
   note('通过辅助功能识别可见会话名、选中和提醒标记。本机临时排序，退出后清除。不会发送消息。部分阿里钉版本不开放会话列表。')+
   toggle('toggle','建议可能要打开的会话',prefs.dingLocal,'dingLocal')+
   (prefs.dingLocal&&!trusted?connect('access','打开辅助功能设置'):'')
 }</div>`:''):'')+
 rowButton('chrome','Chrome',chromeState,brandIcon('chrome'))+
 (service==='chrome'?`<div class="service-body">${
   tabsList+(state.automatic?
    note('自动发现已开启。可点 Chrome 中的扩展图标排除某个网站，或切回手选。'):
    note(state.modern?'点击 Chrome 工具栏的 Dockit，开启「自动发现」并允许读取标签。无需逐个关注。':'配置后在 chrome://extensions 开启开发者模式，加载访达中选中的文件夹。升级请重新配置并点「重新加载」，再点扩展图标开启「自动发现」。'))+
   go('open','设置智能接手','spark','ai')+
   connect('chrome',state.registered?'重新配置并显示文件夹':'配置本机连接并显示文件夹')
 }</div>`:'')+
 rowButton('idea','IntelliJ IDEA',prefs.ideaContext&&idea.status?idea.status:ideStatus(),brandIcon('idea'))+
 (service==='idea'?`<div class="service-body">${
   note('IDEA 2024.3 及以上。在 Settings → Plugins → 齿轮菜单中选择 Install Plugin from Disk，选中 ZIP。每次启动 IDE 后在 Tools 中勾选 Dockit Context。')+
   (native?toggle('toggle','工程感知与本机历史',prefs.ideaContext,'ideaContext')+
   (prefs.ideaContext?note('最近三分钟的行号轨迹留在内存。工程位置、文件指纹与切换偏好保存在本机。')+
    toggle('toggle','通过 Decisions 判断关联',prefs.aiProjects,'aiProjects')+
    (prefs.aiProjects?note('启用智能接手并设置密钥后，将临时编号、行号、停留与匹配强度发送至 OpenAI，可能产生费用。不发送路径和源码。')+
     (!prefs.ai||!state.hasKey?go('open','设置智能接手','spark','ai'):''):'')+
     connect('clearProjects','清除工程学习记录'):''):'')+
   connect('idea','在访达中显示插件 ZIP')
 }</div>`:'')+
 rowButton('spaces','切换桌面',state.access?'已允许':'需辅助功能',`<span class="spaces-mark">${icon('widgets',17)}</span>`)+
 (service==='spaces'?`<div class="service-body">${
   note('在 Mission Control 建好相邻桌面，启用 ⌃ ← 和 ⌃ → 快捷键。在程序坞分隔线上滚动一次，或点开滚轮再切换。')+
   (state.access?act('open','试切桌面','spaces','btn full'):connect('access','打开辅助功能设置'))
 }</div>`:'')+
 (daily.due.enabled?go('open','提醒事项','clock','due'):'')+go('open','匹配本机应用','widgets','matches')+
 go('open','Qoder 与 Claude Code 许可提示','bell','pings')+note('连接均可独立使用。在「智能接手」中单独选择允许 OpenAI 分析的来源。')
}
function connectionsChanged(data){
 const old=state.idea;
 state.registered=data.registered;state.access=data.access;
 state.automatic=!!data.automatic;state.modern=!!data.modern;state.tabTotal=data.total??data.tabs.length;
 state.tabs=data.tabs;state.connection=data.connection;ticketCheck();
 if(state.open==='memo'){
  for(const button of panel.querySelectorAll('[data-action=noteTab]')){
   if(currentTabButton(button))continue;
   button.disabled=true;button.removeAttribute('title');
   for(const key of ['title','text','token'])delete button.dataset[key];
   const label=button.querySelector('span[dir=auto]');if(label)label.textContent='标签已变化'
  }
 }
 updatePanel('ticket');state.chromeConnected=data.connected??!!data.tabs.length;
 const badge=nodeFor('chrome')?.querySelector('.tab-count');
 if(badge){
  badge.hidden=state.automatic||!data.tabs.length;badge.textContent=badge.hidden?'':data.tabs.length;
  refreshItem('chrome')
 }
 if(glance==='chrome')hideTip();
 state.idea=data.idea||null;
 if(JSON.stringify(old)!==JSON.stringify(state.idea)){
   syncStatus();refreshItem('idea');
   if(glance==='idea')$('#tip').textContent='IntelliJ IDEA · '+ideStatus()
 }
 syncLocalNotices();updatePanel('connections');updatePanel('tabs');updatePanel('ai')
}
function localNotices(){
 const items=[];
 if(state.idea?.phase==='failed')items.push({
  id:'local.idea.'+state.idea.id,app:'idea',kind:'app.failed',lane:'now',priority:2.4,actionable:true,
  title:'构建失败',label:'IntelliJ IDEA',reason:'请在 Build 窗口查看错误。',cta:'回到 IntelliJ IDEA'
 });
 if(prefs.codex)for(const task of state.codex.tasks.filter(t=>t.waiting))items.push({
  id:'local.codex.'+task.id,app:'codex',kind:'app.needsInput',lane:'now',priority:2.6,actionable:true,
  title:'需要输入',label:'Codex · '+task.title,reason:'检测到尚未回复的输入或授权请求，请回到原会话查看。',cta:'回到 Codex'
 });
 return items
}
let localKey='';
function syncLocalNotices(){
 const items=localNotices(),key=JSON.stringify(items.map(t=>[t.id,t.label]).sort());
 if(key===localKey)return;
 localKey=key;mergeNotices();refreshInbox()
}
function mergeNotices(){
 // Keep the verified local action, name and destination. Decisions only
 // contributes priority and timing. A stale verdict cannot revive a task.
 const models=state.modelEvents||[];
 const byID=new Map(models.map(t=>[t.id,t]));
 const locals=localNotices().map(t=>{
  const score=byID.get(t.id);
  if(!score)return t;
  return {...t,lane:score.lane,priority:score.priority,timing:score.timing,actionable:score.actionable,
    scored:true,reason:score.lane==='now'?t.reason:score.reason||t.reason}
 });
 const incoming=[...locals,...models.filter(t=>!t.id.startsWith('local.')).map(t=>({...t}))];
 retireArrivals(new Set(incoming.map(keyOf)));
 routeNotices(Date.now(),incoming);
 for(const t of incoming)updateDeadline(t,Date.now());
 const latest=new Map(incoming.map(t=>[keyOf(t),t]));
 for(const key of state.dismissed)if(!latest.has(key))state.dismissed.delete(key);
 state.snooze=state.snooze.flatMap(({t,until,focus})=>{
   const key=keyOf(t),current=latest.get(key);
   if(!current||current.lane==='quiet')return [];
   latest.delete(key);
   return [{t:current,until,focus}]
 });
 state.queue=[...latest].filter(([key])=>!state.dismissed.has(key)).map(([,t])=>t)
}

// The badge is a short route back to permitted tabs. Setup stays behind a
// separate control. This view never requests a broader browser permission.
appNames.tabs='Chrome 标签页';
function previewWatched(){
 if(native)return;
 workPreview(true,true);
 state.automatic=false;
 state.tabs.push({id:11,title:'EventKit · Apple Developer',active:false},
   {id:14,title:'Dockit · Actions',active:false},{id:15,title:'Platform SDK · JetBrains',active:false});
 renderDock();show('tabs','chrome')
}
function watchedRow(t){
 const label=esc(t.title);
 return `<div class="db-tab"><button class="line tab-row" data-action="tab" data-arg="${t.id}" data-title="${label}" title="${label}">${icon(t.active?'check':'open',15)}<span dir="auto">${label}</span></button>${deskIcon('pinTab','marker','留回程签 · '+t.title,t.id)}</div>`
}
function watchedList(){
 const tabs=state.tabs||[];
 return tabs.map(watchedRow).join('')+'<p class="note tab-empty" hidden>没有匹配的标签。</p>'
}
function watchedCard(){
 const tabs=state.tabs||[];
 const action=native?round('tabSettings','gear','Chrome 连接设置'):'';
 const input=tabs.length>4?'<input type="search" id="tab-filter" aria-label="筛选标签标题" placeholder="筛选标题，唯一匹配时按回车" autocapitalize="off" autocomplete="off" spellcheck="false">':'';
 const bound=state.automatic&&state.tabTotal>tabs.length?note('共 '+state.tabTotal+' 页，显示最近活动或有变化的 '+tabs.length+' 页。'):'';
 return head(state.automatic?'Chrome 标签页':'已关注的标签页',action,brandIcon('chrome'))+bound+
  (tabs.length?input+`<div class="watched-list">${watchedList()}</div>`:note('暂无可用标签，请检查 Chrome 连接。'))
}
function filterWatched(field){
 const list=panel.querySelector('.watched-list');
 if(!list)return;
 // Typing deliberately opts into the latest tab set. A passive browser
 // event is never allowed to swap in a different row mid-click.
 list.innerHTML=watchedList();markTabButtons();
 const q=field.value.trim().toLocaleLowerCase();
 let count=0;
 for(const row of list.querySelectorAll('.db-tab')){
  row.hidden=!row.querySelector('.tab-row').dataset.title.toLocaleLowerCase().includes(q);
  if(!row.hidden)count++
 }
 list.querySelector('.tab-empty').hidden=count>0;
 list.scrollTop=0;positionPanel()
}
panel.addEventListener('input',e=>{if(e.target.id==='tab-filter')filterWatched(e.target)});
panel.addEventListener('keydown',e=>{
 if(e.target.id!=='tab-filter'||e.isComposing||e.repeat)return;
 const field=e.target;
 if(e.key==='Escape'&&field.value){
  e.preventDefault();field.value='';filterWatched(field);return
 }
 if(e.key!=='Enter'||!field.value.trim())return;
 e.preventDefault();
 const rows=panel.querySelectorAll('.db-tab:not([hidden]) .tab-row:not(:disabled)');
 const q=field.value.trim().toLocaleLowerCase();
 const hits=(state.tabs||[]).filter(t=>t.title.toLocaleLowerCase().includes(q));
 if(rows.length===1&&hits.length===1&&currentTabButton(rows[0])&&String(hits[0].id)===rows[0].dataset.arg){
  rows[0].click()
 }else if(rows.length!==hits.length||!currentTabButton(rows[0])){
  filterWatched(field)
 }
});
