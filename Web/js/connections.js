'use strict';
const phaseLabel={running:'构建中',failed:'构建失败',succeeded:'构建成功',cancelled:'已取消'};
const ideStatus=()=>state.idea?(phaseLabel[state.idea.phase]+(state.idea.count>1?' × '+state.idea.count:'')):'等待构建';
let service='';
function connectionsCard(){
 const tabs=state.tabs||[],d=state.codex;
 const rowButton=(id,title,detail,artwork)=>{
  const open=service===id;
  return `<button class="connection" data-action="service" data-arg="${id}" aria-expanded="${open}">${artwork}<span>${title}</span><small>${esc(detail)}</small>${icon(open?'down':'right',14)}</button>`
 };
 const connect=(id,title)=>act('connect',title,id,'btn full');
 const tabsList=tabs.map(t=>`<div class="db-tab"><button class="line tab-row" data-action="tab" data-arg="${t.id}" data-title="${esc(t.title)}">${icon(t.active?'check':'open',15)}<span>${esc(t.title)}</span></button>${deskIcon('pinTab','marker','留一张回程签',t.id)}</div>`).join('');
 const usage=d.remaining==null?(prefs.codex?d.error||'读取中…':'未启用'):'剩余 '+percent(d.remaining);
 return head('应用连接')+
 rowButton('codex','Codex',usage,brandIcon('codex'))+
 (service==='codex'?`<div class="service-body">${
   note('查询本机 Codex 账户额度，从近期会话识别任务起止和待输入事件。会话内容留在本机。')+
   toggle('toggle','读取本机状态',prefs.codex,'codex')+
   (prefs.codex?act('open','额度和任务','codex','btn full')+connect('codex','重新读取额度'):'')
 }</div>`:'')+
 rowButton('chrome','Chrome',tabs.length?tabs.length+' 个标签':state.registered?'等待授权':'未配置',brandIcon('chrome'))+
 (service==='chrome'?`<div class="service-body">${
   tabsList+note('在 chrome://extensions 开启开发者模式，点「加载已解压的扩展程序」，选择访达中选中的 Chrome 文件夹。点扩展图标关注当前标签，再点一次取消。')+
   connect('chrome',state.registered?'重新配置并显示文件夹':'配置本机连接并显示文件夹')
 }</div>`:'')+
 rowButton('idea','IntelliJ IDEA',ideStatus(),brandIcon('idea'))+
 (service==='idea'?`<div class="service-body">${
   note('IDEA 2024.3 及以上。在 Settings → Plugins → 齿轮菜单中选择 Install Plugin from Disk，选中 ZIP。执行 Build Project 后查看图标下沿。')+
   connect('idea','在访达中显示插件 ZIP')
 }</div>`:'')+
 rowButton('spaces','切换桌面',state.access?'已允许':'需辅助功能',`<span class="spaces-mark">${icon('widgets',17)}</span>`)+
 (service==='spaces'?`<div class="service-body">${
   note('在 Mission Control 建好相邻桌面，启用 ⌃ ← 和 ⌃ → 快捷键。在程序坞分隔线上滚动一次，或点开滚轮再切换。')+
   (state.access?act('open','试切桌面','spaces','btn full'):connect('access','打开辅助功能设置'))
 }</div>`:'')+
 go('open','提醒事项','clock','due')+go('open','匹配本机应用','widgets','matches')+
 go('open','Qoder 与 Claude Code 许可提示','bell','pings')+note('连接均可独立使用。按需在「OpenAI 智能」中配置标签分析。')
}
function connectionsChanged(data){
 const old=state.idea;
 state.registered=data.registered;state.access=data.access;
 state.tabs=data.tabs;state.connection=data.connection;ticketCheck();
 if(state.open==='memo'){
  for(const button of panel.querySelectorAll('[data-action=noteTab]'))button.disabled=!currentTabButton(button)
 }
 updatePanel('ticket');state.chromeConnected=!!data.tabs.length;
 const badge=nodeFor('chrome')?.querySelector('.tab-count');
 if(badge){
  badge.textContent=data.tabs.length||'';badge.hidden=!data.tabs.length;
  refreshItem('chrome')
 }
 if(glance==='chrome')hideTip();
 state.idea=data.idea||null;
 if(JSON.stringify(old)!==JSON.stringify(state.idea)){
   refreshItem('idea');
   if(glance==='idea')$('#tip').textContent='IntelliJ IDEA · '+ideStatus()
 }
 syncLocalNotices();updatePanel('connections');updatePanel('ai')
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
 const items=localNotices(),key=JSON.stringify(items.map(t=>t.id).sort());
 if(key===localKey)return;
 localKey=key;mergeNotices();refreshInbox()
}
function mergeNotices(){
 const incoming=[...localNotices(),...(state.modelEvents||[])];
 routeNotices(Date.now(),incoming);
 for(const t of incoming)updateDeadline(t,Date.now());
 const latest=new Map(incoming.map(t=>[keyOf(t),t]));
 for(const key of state.dismissed)if(!latest.has(key))state.dismissed.delete(key);
 state.snooze=state.snooze.flatMap(({t,until,focus})=>{
   const key=keyOf(t),current=latest.get(key);
   if(current?.lane!=='now')return [];
   latest.delete(key);
   return [{t:current,until,focus}]
 });
 state.queue=[...latest].filter(([key])=>!state.dismissed.has(key)).map(([,t])=>t)
}
