'use strict';
function deskHeader(id,extra=''){
 const added=enabled(plugins.get(id));
 return head(desks[id].name,extra+deskIcon('libraryToggle',added?'minus':'plus',added?'从当前模式移除':'添加到当前模式',id),deskIcon('open','left','返回卡片库','library'))
}
function deskIcon(action,glyph,label,arg='',disabled=false){
 return `<button class="db-ctl" title="${esc(label)}" aria-label="${esc(label)}" data-action="${action}" data-arg="${esc(arg)}" ${disabled?'disabled':''}>${icon(glyph,16)}</button>`
}
function libraryCard(){
 const entries=list=>list.map(id=>{
  const meta=desks[id];
  const on=enabled(plugins.get(id));
  return `<section class="db-entry${on?' on':''}">
   <button class="db-demo" data-action="open" data-arg="${id}" aria-label="设置${meta.name}"><span style="width:${meta.width}px">${deskFace(id)}</span></button>
   <div>${act('open',meta.name,id,'db-link')}${deskIcon('libraryToggle',on?'check':'plus',(on?'移除':'添加')+meta.name,id)}</div>
   <p>${meta.copy}</p></section>`
 }).join('');
 return head('卡片库',`<span class="db-mode">${modes[prefs.mode][0]}模式</span>`+act('open',icon('widgets',14)+(native?'匹配本机应用':'应用搭配'),'matches','db-match-link'))+
 `<div class="db-grid">${entries(['duo','repos','shelf','ticket','pings','desktops'])}</div>
 <details class="db-extra" ${desk.moreTools?'open':''}><summary>更多工具</summary><div class="db-grid">${entries(Object.keys(dailyBundles))}</div></details><div class="db-footer">${act('open','排列与显示'+icon('right',13),'plugins','db-text')}${native?act('open','应用连接'+icon('right',13),'connections','db-text'):act(prefs.workshop==='daily'?'dailyDemo':'workDemo','恢复演示','','db-text')}</div>`
}
panel.addEventListener('toggle',e=>{
 if(e.target.isConnected&&e.target.matches('.db-extra')){
  desk.moreTools=e.target.open;positionPanel()
 }
},true);
// Deliberate capability lookup. Installation enables a recipe. Only an
// actual, opt-in transition count may be presented as a usage preference.
function matchesCard(){
 const header=head('应用搭配',deskIcon('open','refresh','重新匹配','matches',!desk.matchLoaded),deskIcon('open','left','返回卡片库','library'));
 if(!desk.matchLoaded)return header+note('正在查找可搭配的本机应用…');
 const rank=a=>(a.running?2:0)+(a.pinned?1:0);
 const apps=desk.catalog.slice().sort((a,b)=>rank(b)-rank(a));
 const named=id=>apps.find(a=>a.id===id);
 const editor=apps.find(a=>a.editor),codex=named('codex'),chrome=named('chrome');
 const chat=apps.find(a=>a.category==='协作'),design=apps.find(a=>a.category==='设计');
 const qoder=apps.find(a=>a.editor==='qoder'),rows=[];
 function entry(id,sources,label,detail,fix=false){
  const on=enabled(plugins.get(id));
  const marks=sources.map(a=>miniArt(a.id)).join('');
  const action=fix?`data-action="fitPair" data-arg="${esc(sources[0].id)}" data-second="${esc(sources[1].id)}"`:`data-action="fitCard" data-arg="${id}"`;
  return `<button class="db-match" ${action}><span class="db-marks">${marks}</span><span><strong>${esc(label)}</strong><small>${esc(detail)}</small></span><b>${fix?'固定':on?'设置':'添加'}</b></button>`
 }
 const trend=desk.pairs.enabled&&desk.pairs.suggestions.find(s=>named(s.a)&&named(s.b));
 const both=([a,b])=>a&&b&&a.running&&b.running&&a.id!==b.id;
 const pair=trend?[named(trend.a),named(trend.b)]:[[editor,codex],[editor,chrome],[design,chat],[editor,chat],[codex,chrome]].find(both);
 if(pair&&!pairIDs().length){
  rows.push(entry('duo',pair,deskName(pair[0].id)+' ⇄ '+deskName(pair[1].id),
   trend?'近 30 分钟内共切换 '+trend.count+' 次':'两款应用都在运行，可固定在左右两侧',true))
 }
 const target=codex||chrome;
 if(codex&&chrome){
  const hasCodex=prefs.codex||!native,hasTab=!!state.tabs?.length;
  const hint=hasCodex&&hasTab?'从最近会话或浏览器标签留一个入口':
    hasCodex?'可选最近会话。标签需另接 Chrome 扩展':
    hasTab?'可选浏览器标签。会话需另接本机 Codex':'连接 Codex 或 Chrome 后可选会话或标签';
  rows.push(entry('ticket',[codex,chrome],'Codex 与 Chrome · 回程签',hint))
 }else if(target){
  const isCodex=target===codex;
  const connected=isCodex?(prefs.codex||!native):state.tabs?.length;
  const line=isCodex?(connected?'从最近会话选一条留在 Dock':'连接本机 Codex 后可选最近会话'):(connected?'从浏览器标签里保留一个入口':'连接 Chrome 后可保留入口');
  rows.push(entry('ticket',[target],target.name+' · 回程签',line))
 }
 if(editor)rows.push(entry('repos',[editor],editor.name+' · 项目','选一个本机 Git 仓库，查看改动并直接打开'));
 if(qoder)rows.push(entry('pings',[qoder],'Qoder · 许可提示','需手动配置 hooks，收到提示时亮灯'));
 const receiver=chat||design||named('finder');
 if(receiver)rows.push(entry('shelf',[receiver],receiver.name+' · 暂存夹','攒齐日志和截图，再手动拖到目标窗口'));
 const dailyApps=dailyMatches(apps);
 if(!rows.length)return header+note('暂时没找到能直接搭配的应用。仍可从访达选择两款应用。')+act('open','选择两款应用','duo','btn full');
 return header+dailyOffer(dailyApps)+rows.join('')+
  note(native?'在本机匹配常见、运行中和固定的应用。添加卡片不会开启数据连接，固定往返会保存所选组合。':'此处用示例应用。Mac 版在本机匹配，连接需另行开启。')
}
function appList(){
 const picked=desk.edit==='duo'?desk.draft:[prefs.hosts?.[desk.edit]];
 const candidates=desk.catalog.filter(a=>!desk.filter||(desk.filter==='正在运行'?a.running:desk.filter==='已固定'?a.pinned:a.category===desk.filter));
 return `<div class="db-apps">${candidates.map(a=>{
  const index=picked.indexOf(a.id);
  return `<button class="db-app" aria-pressed="${index>=0}" data-action="pickTool" data-arg="${esc(a.id)}" title="${esc(a.name)}">
   ${miniArt(a.id)}<span>${esc(a.name)}</span>${index>=0?'<b>'+ (desk.edit==='duo'?index+1:'✓')+'</b>':a.running?'<i></i>':''}</button>`
 }).join('')||note(desk.loaded?'没有匹配的应用。':'正在查找本机应用…')}</div>`
}
function pickerCard(){
 const duo=desk.edit==='duo';
 const categories=[...new Set(desk.catalog.map(a=>a.category))];
 const filters=['','正在运行','已固定',...categories];
 const back=duo?'duo':'pings';
 const title=duo?'选择两款应用':(desk.types[desk.edit]||'助手')+' 的返回应用';
 return head(title,deskIcon('chooseTool','plus','从访达选择其他应用','',!native),deskIcon('open','left','返回',back))+
 `<div class="db-filter">${filters.map(f=>act('filterTools',esc(f||'全部'),f,'db-chip'+(f===desk.filter?' selected':''))).join('')}</div>`+
 appList()+(duo?`<div class="db-save">${miniArt(desk.draft[0])}${deskIcon('flipDraft','exchange','对调位置','',desk.draft.length!==2)}${miniArt(desk.draft[1])}
  <div class="spacer"></div>${act('savePair','固定这一对','','btn primary',desk.draft.length!==2)}</div>`:
 note('选择正在运行助手的 IDE 或终端。点击提示只会打开这个应用。'))
}
function suggestDuo(){
 const list=desk.catalog;
 const known=category=>list.filter(a=>a.category===category);
 const unique=([a,b])=>a&&b&&a.id!==b.id&&!(pairIDs().includes(a.id)&&pairIDs().includes(b.id));
 const rank=a=>(a.running?2:0)+(a.pinned?1:0);
 const best=category=>known(category).sort((a,b)=>rank(b)-rank(a))[0];
 const ide=known('开发').filter(a=>a.id!=='codex').sort((a,b)=>rank(b)-rank(a))[0];
 const chat=best('协作'),web=best('浏览器'),design=best('设计'),term=best('终端');
 const combos=[[ide,web],[chat,ide],[term,web],[design,chat]].filter(unique).slice(0,2);
 return combos.map(([a,b])=>suggestRow(a.id,b.id,'固定')).join('')
}
function suggestRow(a,b,caption){
 return `<button class="db-suggest" data-action="pinPair" data-arg="${esc(a)}" data-second="${esc(b)}">${miniArt(a)}${miniArt(b)}<span>${esc(deskName(a))} · ${esc(deskName(b))}</span><em>${esc(caption)}</em>${icon('plus',14)}</button>`
}
function duoCard(){
 const pair=pairIDs(),{enabled:on,suggestions,previous}=desk.pairs;
 const current=pair.length?`<div class="db-choice">${pair.map(id=>act('tool',miniArt(id)+'<span>'+esc(deskName(id))+'</span>',id,'db-part')).join(deskIcon('flipPair','exchange','对调位置'))}</div>`:'';
 const guided=suggestions.filter(({a,b})=>!pair.includes(a)||!pair.includes(b)).map(({a,b,count})=>suggestRow(a,b,count+' 次切换')).join('');
 const presets=guided||suggestDuo();
 return deskHeader('duo')+current+act('pick','选择两款应用','duo','btn primary full')+
 (pair.length?toggle('mergePair','收起重复的普通图标',!!arrangement().mergePair):'')+
 (presets?sub(guided?'最近常往返':'可固定的组合')+presets:'')+
 toggle('enablePairs','本次运行中学习往返',on)+
 (on?`<div class="db-footer">${previous?act('swap','返回 '+esc(deskName(previous)),previous,'db-text'):''}${act('clearPairs','清空记录','','db-text')}</div>`:'')+
 note(on?'只在内存中比较前台应用，30 分钟后过期。需手动固定，不会自动换位。':'点两侧直接打开应用，点中间修改。目录来自常见、运行中和已固定的应用。')
}
function repoBadge(item){
 const [k,g,label]=repoFigures.find(([k])=>item[k])||[];
 return k?`<span class="db-status ${k==='conflicts'?'warning':''}" aria-label="${label} ${item[k]}" title="${label} ${item[k]}">${icon(g,13)} ${deskCount(item[k])}</span>`:''
}
function repoPanel(){
 const {items,editors}=desk.repos,r=repoItem();
 const entry=item=>`<div class="db-row">
  ${act('selectRepo',icon(item===r?'check':'branch',17)+`<span title="${esc(item.name)}"><strong dir="auto">${esc(repoTitle(item))}</strong><small dir="auto">${esc(item.state==='ready'?item.branch:repoMeaning(item))}</small></span>`,item.id,'db-row-main'+(item===r?' active':''))}
  ${item.state==='ready'?repoBadge(item):''}
  ${repoOpenable(item)?deskIcon('pinRepo','marker','留一张回程签',item.id,repoEditor(item).missing):''}${deskIcon('repoRemove','minus','从列表移除',item.id)}
 </div>`;
 let details='';
 if(r?.state==='ready'){
  const counts=repoFigures.map(([k,g,l])=>`<span><b>${r[k]}</b>${l}</span>`).join('');
  const cached=Number.isFinite(r.ahead)&&Number.isFinite(r.behind)?'与本机缓存的上游相比　↑ '+r.ahead+'　↓ '+r.behind:'没有可比较的上游记录';
  details=`<div class="db-stats">${counts}</div><div class="db-upstream">${esc(cached)}</div>`
 }else if(r)details=note(repoMeaning(r)+'。');
 const active=repoEditor(r);
 const editorList=[finderEditor,...editors,...(active.missing?[active]:[])];
 return deskHeader('repos',deskIcon('repoRefresh','refresh','刷新'))+
  (r?items.map(entry).join('')+details+
  `<div class="db-opener">${deskIcon('repoLabel','changed','设置 Dock 中的项目简称',r.id)}<select id="repo-editor" data-project="${esc(r.id)}" aria-label="打开项目的应用">${editorList.map(e=>`<option value="${esc(e.id)}" ${active.id===e.id?'selected':''} ${e.missing?'disabled':''}>${esc(e.name)}</option>`).join('')}</select>${enabled(plugins.get('warp'))&&daily.warp.installed?deskIcon('repoWarp','terminal','在 Warp 中打开项目目录',r.id,!repoOpenable(r)):''}${act('repoQuick','打开项目',r.id,'btn primary',!repoOpenable(r)||active.missing)}</div>`:
  note('选择有 .git 目录的本地仓库。点分支图案直接用指定的编辑器打开，点右侧查看和切换项目。'))+
  (items.length<4?act('repoAdd',icon('plus',16)+' 添加本机仓库','',r?'btn full':'btn primary full'):'')+
  note('最多四个仓库。只在本机读取，每 30 秒更新，不执行 fetch。未跟踪目录合并计数。')
}
function shelfCard(){
 const files=desk.files,valid=files.filter(f=>f.available).length;
 const line=f=>`<div class="db-row">
  ${act('shelfReveal',fileArt(f)+`<span title="${esc(f.name)}">${esc(f.name)}${!f.available?'<small>原文件不可用</small>':''}</span>`,f.id,'db-row-main',!f.available)}
  ${enabled(plugins.get('warp'))&&daily.warp.installed?deskIcon('shelfWarp','terminal','在 Warp 打开文件所在目录',f.id,!f.available):''}${deskIcon('copyItem','copy','复制文件',f.id,!f.available)}${deskIcon('shelfRemove','x','从暂存夹移除',f.id)}
 </div>`;
 const label=valid?'拖出 '+valid+' 项，或点此再选':'拖入文件，或点此选取';
 return deskHeader('shelf',files.length?act('shelfClear','清空','','db-text'):'')+
  `<button class="db-drop" data-action="shelfAdd">${icon(valid?'grip':'plus',20)}<span>${label}</span></button>`+
  (files.length?`<div class="db-list">${files.map(line).join('')}</div><div class="actions">${act('copyPaths','复制路径','','btn',!valid)}${act('copyAll','复制文件','','btn primary',!valid)}</div>`:'')+
  `<div class="db-footer">${act('fromDownloads','从最近下载添加'+icon('right',14),'','db-text')}<span>${files.length} / 12</span></div>`+
  note('只在本次运行保留引用。点文件名在访达中显示，移除不会删除原文件。')
}
function sourcesCard(){
 const t=desk.ticket;
 const tabs=(state.tabs||[]).filter(v=>t?.kind!=='tab'||t.expired||t.ref!==v.id).sort((a,b)=>Number(!!b.active)-Number(!!a.active));
 const tasks=(state.codex.tasks||[]).filter(v=>v.id&&(t?.kind!=='thread'||t.expired||t.ref!==v.id)).sort((a,b)=>Number(!!b.waiting)-Number(!!a.waiting));
 const source=(action,ref,id,name)=>act(action,miniArt(id)+'<span dir="auto">'+esc(name)+'</span>'+icon('marker',16),ref,'db-source');
 const current=t?`<div class="db-now">${miniArt(t.app)}<span><strong dir="auto">${esc(t.name)}</strong><small>${t.expired?'原目标已变化，请重新选择':t.kind==='app'?'返回应用':'返回'+({thread:'会话',tab:'标签页',repo:'项目'})[t.kind]}</small></span>${deskIcon('clearTicket','x','移除回程签')}</div>`+
 (!t.expired?`<div class="db-footer">${[0,10,25].map(n=>act('ticketTimer',n?n+' 分钟':'不计时',n,'db-chip'+((t.minutes||0)===n?' selected':''))).join('')}${act('resumeTicket','返回'+icon('back',14),t.id,'btn primary')}</div>`:''):'';
 return deskHeader('ticket')+current+
  act('rememberFront',icon('marker',15)+(t?'改为当前前台应用':'记录前台应用'),'',t?'btn full':'btn primary full')+
  threadLink()+
  ((tabs.length||tasks.length)?sub('或选择已连接的目标')+
   '<div class="db-sources">'+tasks.map(task=>source('pinThread',task.id,'codex',task.title)).join('')+
   tabs.slice(0,6).map(tab=>source('pinTab',tab.id,'chrome',tab.title)).join('')+'</div>'+
   (tabs.length>6?go('tabs','从所有标签页选取','search'):''):
   (native&&!prefs.codex&&!state.tabs?.length?go('open','连接 Chrome 或 Codex','widgets','connections'):''))+
  (native?toggle('toggle','接手成功时自动留位',!!prefs.keepReturn,'keepReturn'):'')+
  note('左边返回，右边改签。计时到点只改变卡面，退出后清除。'+(native?'自动留位只用空签，保留原应用，不指定窗口。':''))
}
function agentPanel(){
 const body=Object.entries(desk.types).map(([source,label])=>{
  const on=desk.events.enabled.includes(source),host=prefs.hosts?.[source];
  const events=desk.events.items.filter(e=>e.source===source);
  const warning=desk.events.unavailable?.includes(source)?note('本机提示记录不可用。请检查目录权限，再重新启用。'):'';
  const rows=events.map(e=>`<div class="db-row">${act('openAgent',host?miniArt(host):icon('bell',17),e.id,'db-agent-mark')}${act('openAgent',`<span>收到许可提示<small>${new Date(e.time*1000).toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit'})} · ${host?'回到 '+esc(deskName(host)):'选择返回应用'}</small></span>`,e.id,'db-row-main')}${deskIcon('agentDismiss','x','忽略这条提示',e.id)}</div>`).join('');
  return `<section class="db-agent"><div><strong>${label}</strong><div class="spacer"></div>${act('agentSetup',on?'复制配置':'启用并复制配置',source,'db-text')}${on?act('agentDisable','停用',source,'db-text'):''}</div>${warning}${rows}${on?act('pick',(host?miniArt(host):icon('open',16))+'<span>'+(host?esc(deskName(host)):'选择返回的 IDE 或终端')+'</span>'+more,source,'db-source'):''}</section>`
 }).join('');
 return deskHeader('pings')+body+note('把复制的 hooks 合并进项目的 settings.local.json，重启助手。已有配置请保留。只接收最近 10 分钟内发来的许可提示，可能已处理。不会代你授权。')+
  (native?note('Qoder 使用 .qoder/settings.local.json，Claude Code 使用 .claude/settings.local.json。停用后也可移除对应配置。'):'')
}
function workbenchCard(id){
 switch(id){
  case 'memo':case 'due':case 'warp':return dailyPanel(id);
  case 'library':return libraryCard();
  case 'pickTool':return pickerCard();
  case 'duo':return duoCard();
  case 'repos':return repoPanel();
  case 'shelf':return shelfCard();
  case 'ticket':return sourcesCard();
  case 'pings':return agentPanel();
  case 'desktops':return deskHeader(id)+act('open','打开桌面滚轮','spaces','btn primary full')+note('点左、右切换相邻桌面。请启用 Mission Control 中相应的快捷键。')+(native&&!state.access?act('connect','允许辅助功能','access','btn full'):'')
 }
}

appNames.threads='最近会话';
function threadLink(){
 return native&&!prefs.codex?'':go('open','最近的 Codex 会话','clock','threads')
}
function recentStamp(epoch){
 const date=new Date(epoch*1000);
 if(!Number.isFinite(+date))return '';
 const time=date.toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit',hour12:false});
 return (date.toDateString()===new Date().toDateString()?'':(date.getMonth()+1)+'/'+date.getDate()+'  ')+time
}
function requestThreads(){
 if(!native)return;
 desk.threads={items:[],error:'',loading:true};updatePanel('threads');post('recentThreads')
}
function forgetThreadNames(){
 desk.threads={items:[],error:'',loading:false};
 const t=desk.ticket;
 if(t?.kind==='thread'){
  t.name='会话 · '+t.ref.slice(-6);
  refreshDesk('ticket');updatePanel('ticket')
 }
}
function recentRows(){
 if(native)return desk.threads.items;
 const sample=state.codex.tasks.concat([{title:'测试工具 · 已结束',id:'demo-done'}]);
 return sample.map((t,i)=>({...t,id:t.id||'demo-'+i,time:Date.now()/1000-([120,360,33600][i]||i*600)}))
}
// A history hit only has a status if it also has a matching live signal.
// Keep row geometry and the user's search string untouched during updates.
function updateThreadBadges(){
 if(state.open!=='threads')return;
 for(const badge of panel.querySelectorAll('[data-thread-status]')){
  const task=state.codex.tasks.find(t=>t.id===badge.dataset.threadStatus);
  badge.textContent=task?(task.waiting?'待确认':'运行中'):'';
  badge.classList.toggle('waiting',!!task?.waiting)
 }
}
function filterThreads(q){
 const query=q.trim().toLocaleLowerCase();
 const list=panel.querySelector('.db-history');
 list.style.height=list.offsetHeight+'px';
 let shown=0;
 for(const row of panel.querySelectorAll('.db-history .db-row')){
   const title=row.querySelector('strong').textContent;
   const time=row.querySelector('small').textContent;
   const code=row.querySelector('[data-action=openThread]').dataset.arg.slice(-6);
   row.hidden=![title,time,code].some(v=>v.toLocaleLowerCase().includes(query));
   if(!row.hidden)shown++
 }
 $('.db-history').scrollTop=0;
 $('#no-thread').hidden=!!shown
}
function threadsCard(){
 const back=desk.historyFrom==='ticket'?'ticket':'codex';
 const headRow=head('最近会话',deskIcon('refreshThreads','refresh','刷新','',desk.threads.loading),deskIcon('open','left','返回'+(back==='ticket'?'回程签':' Codex'),back));
 if(native&&!prefs.codex)return headRow+go('open','连接本机 Codex','code','codex');
 const items=recentRows(),{loading,error}=desk.threads;
 const row=t=>`<div class="db-row">
  ${act('openThread',icon('open',15)+`<span title="${esc(t.title)}"><strong dir="auto">${esc(t.title)}</strong><small>${esc(recentStamp(t.time))}</small></span><em data-thread-status="${esc(t.id)}"></em>`,t.id,'db-row-main')}
  ${deskIcon('pinThread','marker','留一张回程签',t.id)}
 </div>`;
 const hint=native&&!prefs.threadNames?'按时间或编号查找':'按名称、时间或编号查找';
 const search=items.length>1?`<input id="thread-filter" type="search" placeholder="${hint}" aria-label="${hint}" autocapitalize="off" autocomplete="off" spellcheck="false" maxlength="100">`:'';
 return headRow+(loading?note('正在查询本机索引…'):error?note(error):items.length?search+`<div class="db-history">${items.map(row).join('')}<p id="no-thread" class="note" hidden>没有匹配的会话</p></div>`:note('没有最近会话。'))+
 (native?toggle('threadNames','在本机显示会话名称',prefs.threadNames):'')+
 note('最近更新的 24 条未归档会话。点标题返回，点书签留在 Dock 中。')
}
