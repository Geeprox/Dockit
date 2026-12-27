'use strict';
const act=(action,label,arg='',cls='line',disabled=false)=>`<button class="${cls}" data-action="${action}" data-arg="${esc(arg)}" ${disabled?'disabled':''}>${label}</button>`;
const round=(action,glyph,title,arg='')=>`<button class="round" title="${title}" aria-label="${title}" data-action="${action}" data-arg="${esc(arg)}">${icon(glyph,16)}</button>`;
const more=icon('right',14);
const head=(title,extra='',lead='')=>`<div class="head">${lead}<h2>${esc(title)}</h2><div class="spacer"></div>${extra}${round('close','x','关闭')}</div>`;
const sub=title=>`<div class="sub">${esc(title)}</div>`;
const note=s=>`<p class="note">${esc(s)}</p>`;
const row=(s,b)=>`<div class="line static"><span>${s}</span><span class="end">${b}</span></div>`;
const go=(name,label,glyph='',arg='')=>act(name,(glyph?icon(glyph):'')+'<span>'+esc(label)+'</span>'+more,arg);
const toggle=(name,label,on,value='',disabled=false)=>act(name,`<span>${esc(label)}</span><i class="switch ${on?'on':''}" role="switch" aria-checked="${!!on}"></i>`,value,'line',disabled);
const brandIcon=id=>`<span class="small-icon">${art(id)}</span>`;
const foot=(a,b,c,d,target='')=>`<div class="actions">${act(a,b,'','btn')}${act(c,d,target,'btn primary')}</div>`;
function ring(n){
 return `<svg class="ring ${n==null?'busy':''}" width="21" height="21" viewBox="0 0 24 24" fill="none" stroke-width="2.8"><circle cx="12" cy="12" r="9.5" stroke="#ffffff30"/><circle pathLength="100" cx="12" cy="12" r="9.5" stroke="currentColor" stroke-dasharray="${n??30} 100" stroke-linecap="round" transform="rotate(-90 12 12)"/></svg>`;
}
// A color key is always paired with its period and numeric reading. Zero,
// a missing reading and a missing reset time represent different states.
function quotaInstrument(d){
 const label=d.minutes===10080?'7 天':d.minutes?d.minutes%60===0?d.minutes/60+' 小时':d.minutes+' 分钟':'当前窗口';
 const periods=[[label,d.remaining,d.reset,'window'],['7 天',d.secondary,d.secondaryReset,'week']].filter(p=>Number.isFinite(p[1]));
 if(!periods.length)return '';
 const rings=periods.map(([,n,,key],i)=>{
   const r=i?25:37,arc=clamped(n,0,100);
   const circle=`cx="45" cy="45" r="${r}" pathLength="100" fill="none"`;
   return `<circle ${circle} class="arc-bed"/><circle ${circle} class="arc" stroke="url(#quota-${key})" stroke-dasharray="${arc} 100" stroke-linecap="${arc<3||arc>97?'butt':'round'}" transform="rotate(-90 45 45)"/>`
 }).join('');
 const lines=periods.map(([name,n,reset,key])=>{
   const when=Number.isFinite(reset)?reset*1000>Date.now()?recentStamp(reset)+' 重置':'等待更新':'';
   return `<div class="quota-window ${key}"><div>${esc(name)}余量${when?'<time>'+esc(when)+'</time>':''}</div><strong>${percent(n)}</strong></div>`
 }).join('');
 return `<div class="quota-face">
  <svg width="90" height="90" viewBox="0 0 90 90" stroke-width="9.4" aria-hidden="true">
   <defs>${linear('quota-window','#72c6ff','#2859ed',.8)}${linear('quota-week','#54e5cb','#038e95',.8)}</defs>
   ${rings}
   <path d="M34 45h6l3.5-7 4 14 3-7H56" stroke="currentColor" stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round" fill="none"/>
  </svg><div>${lines}</div></div>`
}
function quotaSummary(d){
 return quotaInstrument(d)+(d.remaining==null?note(d.error||'正在读取本机额度…'):'')
}
function taskSummary(d){
 const running=taskCount(d),pending=d.tasks.length-running;
 return [running?running+' 运行中':'',pending?pending+' 待确认':''].filter(Boolean).join(' · ')||'暂无活动'
}
function taskSymbol(t){
 return t.waiting?icon('bell',16):ring(t.progress)
}
function taskProgress(t){
 return t.waiting?'待确认':t.progress==null?'运行中':percent(t.progress)
}
function usageSource(d){
 return [d.recorded?'额度更新于 '+recentStamp(d.recorded):d.source,d.status||'仅显示已观察到的本机任务'].filter(Boolean).join(' · ')
}
function codexCard(){
 const d=state.codex,linked=!native||prefs.codex;
 const reload=native&&linked?round('connect','refresh','重新读取额度','codex'):'';
 const top=head('Codex',reload+round('launchApp','open','打开 Codex','codex'),brandIcon('codex'));
 if(!linked)return top+note('授权后，从本机 Codex 读取余量和近期任务状态。不会上传会话内容。')+act('toggle','连接本机 Codex','codex','btn primary full');
 const tasks=d.tasks.map((t,i)=>{
   const mark=t.id?deskIcon('pinThread','marker','留回程签 · '+t.title,t.id):'';
   return `<div class="run-row${t.waiting?' waiting':''}">${act('task',taskSymbol(t)+`<span dir="auto">${esc(t.title)}</span><span class="progress">${taskProgress(t)}</span>`,t.id??i,'task')}${mark}</div>`
 }).join('');
 const source=native?note(usageSource(d)):'';
 return top+`<div class="account-strip">${quotaSummary(d)}</div><div class="run-heading">本机任务<span>${taskSummary(d)}</span></div>`+(tasks?'<div class="run-list">'+tasks+'</div>':'')+threadLink()+source
}
function systemCard(){
 const list=state.top.slice(0,5).map(t=>act('process',`<span>${esc(t.name)}</span><b class="${state.hot.includes(t.id)?'orange':''}">${percent(t.cpu)}</b><span>${t.mem?.toFixed(1)} GB</span>`,t.id,'proc',!native||!t.id||t.id.startsWith("pid-"))).join('');
 return head('系统负载',round('launchApp','open','活动监视器','monitor'),icon('pulse',23))+
 `<div class="vitals"><div>CPU <b>${percent(state.cpu)}</b></div><div>内存 <b>${percent(state.mem)}</b></div></div><div class="chart">${graph(true)}</div><div class="proc sub"><span>应用与进程</span><span>CPU</span><span>内存</span></div>${list}`+
 note('进程按单核 100% 计。连续 3 次达到单核 90% 或 4 GB 内存时提示。总 CPU 与内存为采样估值。')+
 (state.anchor&&state.anchor!=='system'?act('launchApp','打开 '+esc(names(state.anchor)),state.anchor,'btn full'):'')+
 (native?toggle('toggle','高负载动效',prefs.showHeat,'showHeat'):act('heat',state.simHot?'模拟负载恢复':'模拟 Chrome 高负载','','btn full'));
}
function weatherCard(){
 const w=state.weather;
 return head('天气',round('refreshWeather','refresh','更新天气'))+
 (w?`<div class="forecast"><span><b>${esc(w.city)}　${weatherName(w.code)}</b><strong>${temp(w.temp)}°</strong>最高 ${temp(w.high)}°　最低 ${temp(w.low)}°</span>${sky(w.code)}</div>`+hourStrip(w)+(w.hours?.length>1&&!reduce()?act('skyPreview',icon('sun',16)+' 预览天光变化','','btn full'):'' )+(w.rain==null?'':row('本小时降水概率',percent(w.rain)))+row('相对湿度',percent(w.humidity))+row('风速',temp(w.wind)+' km/h'):'')+
 `<label class="line">城市<select id="city" aria-label="城市">${Object.keys(cities).map(c=>'<option '+(prefs.city===c?'selected':'')+'>'+c+'</option>').join('')}</select></label>`+note(state.weatherStatus||(w?.sample?'示例天气 · 点击刷新或选择城市获取实况。':w?'Open-Meteo · 当地时间 '+w.time:'点击刷新以使用 Open-Meteo 获取所选城市的天气。'));
}
const settingsCard=()=>head('Dockit 设置','',brandIcon('dockit'))+
 (native?go('open','应用连接','widgets','connections'):'')+go('open','工作模式','moon','mode')+go('open','系统负载','pulse','system')+go('open','卡片库','widgets','library')+go('open','排列与显示','widgets','plugins')+go('open','智能接手','spark','ai')+
 sub('外观')+`<div class="finishes">${['ocean','graphite','peach'].map((f,i)=>act('finish','<i></i>'+['冰川','石墨','晚霞'][i],f,'finish '+f+(prefs.finish===f?' chosen':''))).join('')}</div>
 <label class="line">大小<input type="range" min=".78" max="1.18" step=".02" value="${prefs.size}" aria-label="大小" id="size"></label>`+
 toggle('toggle','分组玻璃底座',prefs.segmented,'segmented')+toggle('toggle','过渡与状态动效',prefs.motion,'motion')+toggle('toggle','在图标旁显示优先事项',prefs.peek,'peek')+toggle('toggle','高负载动效',prefs.showHeat,'showHeat')+
 (native?toggle('toggle','读取 Codex 额度和本机任务事件',prefs.codex,'codex'):'')+
 go('open','使用指南','info','help')+act('reset','恢复初始布局','','btn full');
function modeDial(mode){
 const [label,glyph]=modes[mode];
 return `<span class="mode-dial theme-${mode}">${icon(glyph,22)}<span>${label}</span></span>`
}
function modePreview(mode){
 const list=visiblePlugins(mode).filter(p=>p.id!=='mode');
 const samples=list.length>6?list.filter(p=>!['finder','inbox','folder','trash'].includes(p.id)):list;
 const widgets=samples.filter(p=>p.group>0).slice(0,3);
 const apps=samples.filter(p=>p.group===0).slice(0,6-widgets.length);
 const marks=[...apps,...widgets].map(({id})=>{
   const symbol=desks[id]?.glyph||({inbox:'dockit',weather:'sun',system:'pulse',palette:'design'})[id]||id;
   const glyph=['sun','pulse','design'].includes(symbol)?icon(symbol,14):art(symbol);
   return `<span class="miniature mini-${id.split('.')[0]}">${glyph}</span>`
 });
 if(list.length>marks.length)marks.push(`<small>+${list.length-marks.length}</small>`);
 return marks.join('')
}
function modesCard(){
 return head('工作模式','',icon('widgets',21))+
   Object.entries(modes).map(([id,[label,glyph]])=>`<button data-action="mode" data-arg="${id}" class="mode-option theme-${id}" aria-label="${label}" aria-pressed="${prefs.mode===id}"><i>${icon(glyph,17)}</i>${label}<span class="mini-dock">${modePreview(id)}</span>${prefs.mode===id?icon('check',16):''}</button>`).join('')+
   (state.suggestion&&state.suggestion!==prefs.mode&&prefs.mode!=='focus'?go('accept','建议切换到'+modes[state.suggestion][0]+'模式','spark',state.suggestion):'')+
   go('open','编辑'+modes[prefs.mode][0]+'布局','gear','plugins')+
   toggle('toggle','跟随智能建议切换',prefs.auto,'auto')+note(native?'开启智能分析后才会自动切换。':'在演示菜单中体验工作状态变化。')
}
function pluginsCard(){
 const list=[...plugins.values()].filter(p=>p.modes.length&&p.id!=='more'&&(!dailyBundles[p.id]||enabled(p)));
 return head(modes[prefs.mode][0]+'布局',native?round('addApp','plus','添加应用'):'',icon('widgets',22))+
 go('open','卡片库','widgets','library')+note('布局只影响当前模式。右键单个组件可调整宽度。')+dialSwitch()+
 list.map(p=>toggle('plugin',p.name,enabled(p),p.id,fixed(p.id))).join('')+
 act('restoreMode','恢复该模式的默认布局','','btn full')+
 (native?act('directory','打开插件目录','','btn full'):'')
}
const workCaption=()=>({engaged:'操作中，稍后提示',working:'正在工作',pause:'已停下输入',transition:'切换间隙',switching:'切换中',away:'已离开'})[rhythm.phase];
function aiCard(){
 const heading=head('智能接手','',icon('spark',21));
 if(!native)return heading+note('在示例里切换工作状态，看同一批事件何时亮起。这里不接收密钥，也不会发起分析请求。')+
  act('attentionDemo','体验自动接手','','btn primary full')+note('Mac 版使用 OpenAI Decisions。可选要分析的来源，密钥保存在系统钥匙串。');
 const tabs=prefs.aiTabs===true, apps=prefs.aiApps===true;
 const legacy=prefs.ai&&prefs.aiTabs==null&&prefs.aiApps==null&&!state.automatic&&state.tabs?.length;
 const manual=tabs||apps||prefs.signals||prefs.notifications||legacy||prefs.auto;
 const enabled=manual||prefs.aiPower;
 const first=prefs.aiTabs==null&&prefs.aiApps==null&&!prefs.ai&&!prefs.aiPower&&!prefs.signals&&!prefs.notifications;
 const status=state.automatic?(state.tabTotal>state.tabs.length?'自动发现 · '+state.tabs.length+'/'+state.tabTotal:'自动发现 · '+state.tabs.length+' 页'):
   state.chromeConnected?'手选模式':'未连接';
 const current=prefs.ai&&state.aiOffline?'等待重试':prefs.ai&&state.hasKey?(enabled?'自动判断中':'未选择来源'):'自动判断已关';
 const detail=esc(state.aiStatus||'OpenAI Decisions · '+state.model);
 const options=(id,title,description,on,artwork)=>`<button class="judge-opt" data-action="toggle" data-arg="${id}" role="switch" aria-checked="${on}">
    <i class="judge-art">${artwork}</i><span>${title}<small>${esc(description)}</small></span><i class="switch ${on?'on':''}"></i></button>`;
 const connected=[prefs.codex?'Codex 已连接':'Codex 未连接',state.idea?'已收到构建事件':'等待构建'].join(' · ');
 const key=state.hasKey?act('key','更换密钥','','db-text')+act('forget','移除','','db-text'):'';
 const primary=!state.hasKey?act('key',icon('lock',15)+'设置 OpenAI API 密钥','','btn primary full'):first?
  act('smartStart','启用两项来源并自动判断','','btn primary full'):toggle('toggle','自动判断何时提醒',prefs.ai,'ai',!enabled&&!prefs.ai);
 return heading+
  `<section class="judge-overview"><div><strong>${current}</strong><span>${workCaption()}</span></div><p role="status">${detail}</p></section>`+
  `<section class="judge-choices">${options('aiTabs','Chrome 标签标题',status+(legacy?' · 仅旧版手选可分析':''),tabs,brandIcon('chrome'))}
    ${options('aiApps','Codex 与 IntelliJ',apps?connected:'任务数、等待输入、构建状态',apps,brandIcon('codex')+brandIcon('idea'))}</section>`+
  (state.automatic?'':act('tabSettings','在 Chrome 开启自动发现'+icon('right',13),'','db-text judge-link'))+
  (apps&&(!prefs.codex||!state.idea)?act('open','检查应用连接'+icon('right',13),'connections','db-text judge-link'):'')+
  (legacy?note('旧版手选标题仍可参与判断。自动发现的标题需单独开启。'):'')+
  note('按用量计费。发送所选来源、前台应用名、工作模式、当地时间和操作阶段。标题可能含隐私。不会读取网页正文、按键内容或截图。')+
  primary+
  `<details class="judge-extra" ${state.advancedAI?'open':''}><summary>更多设置</summary>`+
  toggle('toggle','提前预判电量',!!prefs.aiPower,'aiPower')+
  note('仅在续航偏低时另发电量、预计分钟、可用的放电功率和工作状态。紧急提醒始终在本机判断。')+
  toggle('toggle','插件提供的任务状态',prefs.signals,'signals')+
  toggle('toggle','插件提供的通知标题',prefs.notifications,'notifications')+
  toggle('toggle','跟随建议切换模式',prefs.auto,'auto')+
  note('仅接收已连接应用与插件的事件，不读取系统通知中心。自动判断最多每 10 分钟 24 次。手动分析每次最多判断 96 项。')+
  act('analyze',state.analyzing?'分析中…':'分析一次','','btn full',!!state.analyzing||!state.hasKey||!manual)+
  `</details><div class="db-footer"><span>${state.hasKey?'已存入系统钥匙串':'密钥仅存入系统钥匙串'}</span>${key}</div>`+
  (state.suggestion&&state.suggestion!==prefs.mode?act('accept','切换到'+modes[state.suggestion][0]+'模式',state.suggestion,'btn full'):'')
}
panel.addEventListener('toggle',e=>{
 if(e.target.isConnected&&e.target.matches('.judge-extra')){
   state.advancedAI=e.target.open;positionPanel()
 }
},true);
function cardHTML(name){
 if(desks[name]||name==='library'||name==='pickTool')return workbenchCard(name);
 switch(name){
  case 'matches':return matchesCard();
  case 'threads':return threadsCard();
  case 'connections':return connectionsCard();
  case 'tabs':return watchedCard();
  case 'codex':return codexCard();
  case 'spaces':return spaceCard();
  case 'system':return systemCard();
  case 'switch':return switchCard();
  case 'ai':return aiCard();
  case 'weather':return weatherCard();
  case 'plugins':return pluginsCard();
  case 'mode':return modesCard();
  case 'settings':return settingsCard();
  case 'help':return head('Dockit 使用指南','',brandIcon('dockit'))+note('点击小组件查看详情，右键打开操作菜单。拖动同组图标可排序。')+
    note('按住 Option（Alt）可对比采样列表里各应用的单核 CPU 占用。图标下沿的曲线表示持续高负载。悬停看数值。点提醒文字查看原因，点箭头返回来源。天气可横向滑看，也可以聚焦后按 ↑，再按 ← → 选时。')+
    note(native?'用菜单栏的 Dockit 图标管理系统程序坞、应用和智能设置。':'此桌面使用演示数据。通过顶部「演示」体验不同场景，按 Esc 收起浮窗。')+go('open','打开设置','gear','settings');
  case 'dials':return native?pluginsCard():dialsCard();
  case 'clock':return clockCard();
  case 'palette':return paintCard();
  case 'folder':return fileFan();
  case 'task':{
    const t=state.thread?state.codex.tasks.find(t=>t.id===state.thread):state.codex.tasks[state.task];
    return head('任务详情',round('open','left','返回','codex'))+note(t?.title||'任务已结束')+(t?row('进度',t.waiting?'待确认':t.progress==null?'运行中':percent(t.progress)) :'')+(t?.id?act('openThread','回到这条会话　↗',t.id,'btn primary full')+act('pinThread','留一张回程签',t.id,'btn full'):act('launchApp','打开 Codex　↗','codex','btn primary full'))
  }
  case 'demo':return head('演示场景','',icon('play'))+go('attentionDemo','体验自动接手','spark')+go('dailyDemo','精简布局','widgets')+go('previewTabs','筛选已关注的标签页','search')+go('open','Codex 额度和任务','pulse','codex')+go('workDemo','项目与暂存夹','widgets')+go('replay','只看应用与进度','widgets','quiet')+go('replay','Codex 等待确认','code','test')+go('replay','同时有审核即将到期','bell','rush')+go('replay','专注时暂缓打断','moon','focus')+go('build',state.overlays[0]?.progress===100?'重新构建':'完成 IntelliJ 构建','check')+go('welcome','重播启动动效','spark')+go('open','预览圆形组件','clock','dials')+go('moonPreview','预览月升专注','moon')+go('skyPreview','预览天光变化','sun')+go('demoScene','切换表盘材质','clock','clock')+go('quotaDemo','切换 Codex 额度','pulse')+go('demoScene','最近下载','open','folder')+go('demoScene','设计调色板','design','palette')+go('inbox','展开接手提醒','spark')+go('demoFocus','专注时切换工作','moon')+go('heat',state.simHot?'负载恢复正常':'Chrome 持续高负载','pulse')+go('complete','Codex 完成一个任务','check')+go('context','切换到设计工作','design')+note('浏览器使用示例应用和任务，实况天气可手动更新。');
  case 'context':return head('切换到设计模式？','',brandIcon('figma'))+note('你正在 Figma 中处理界面。切换后会使用你保存的设计布局。')+`<div class="suggested-dock">${modePreview('design')}</div>`+foot('close','暂不切换','accept','切换模式','design');
  case 'app':{
    const id=state.anchor;
    const build=progressFor(id);
    return head(names(id),'',brandIcon(id))+(build?row(build.progress===100?'构建完成':esc(build.value),percent(build.progress)):'')+(state.hot.includes(id)?go('open','查看高负载详情','pulse','system'):'')+
    (state.queue.some(t=>t.app===id&&t.lane==='now')?go('open','需要接手的事项','bell','inbox'):'')+
    (native?act('launchApp','打开 '+esc(names(id)),id,'btn primary full'):note('桌面演示 · 在 Mac 上点击图标即可打开应用或切回窗口。'))+go('open','管理图标','widgets','plugins')
  }
  case 'more':return head('更多应用')+state.moreApps.map(a=>act('item',brandIcon(a.id)+esc(a.name)+more,a.id)).join('');
  case 'external':{
    const item=state.external.find(v=>'ext.'+v.id===state.anchor);
    return item?head(item.name)+row('当前',esc(item.value))+note(item.detail)+(item.progress!=null?row('进度',percent(item.progress)):''):head('已断开');
  }
  case 'handoff':{
    const t=state.handoff;
    return head(t.label,'',brandIcon(t.app))+'<h3>'+esc(t.title)+'</h3>'+note(t.reason)+row('已定位',esc(t.target||t.label))+note('演示会定位到对应任务。真实确认操作留在来源应用中。')+act('returnApp','回到 '+esc(t.origin||'IntelliJ IDEA'),'','btn primary full')+act('open','其他提醒','inbox','btn full')
  }
  case 'launch':return head('查找应用','',icon('search'))+'<input class="search" id="search" placeholder="输入应用或组件名称" aria-label="查找应用"><div id="results">'+results('')+'</div>';
  default:return head('Dockit');
 }
}
const results=q=>[...plugins.values()].filter(p=>(p.id!=='energy'||visiblePower())&&p.name.toLowerCase().includes(q.toLowerCase())).map(p=>act('item',esc(p.name)+more,p.id)).join('')||note('没有匹配的应用');
function positionPanel(){
 if(!state.open)return;
 const target=nodeFor(state.anchor),stageRect=stage.getBoundingClientRect();
 const rect=target?.getBoundingClientRect();
 const x=state.open==='spaces'?spaceAnchor:(rect&&rect.width)?rect.left+rect.width/2:innerWidth/2;
 const bottom=innerHeight-stageRect.top+(state.open==='spaces'?67:narrow()?14:24);
 const fan=state.open==='folder';
 const left=clamped(x-(fan?panel.offsetWidth-46:panel.offsetWidth/2),14,innerWidth-panel.offsetWidth-14);
 panel.style.left=left+'px';panel.style.bottom=bottom+'px';
 panel.style.maxHeight=Math.max(100,innerHeight-bottom-(native?14:48))+'px';
 panel.style.setProperty('--tip',clamped(x-left,27,panel.offsetWidth-27)+'px');
 panel.classList.toggle('anchored',!!rect&&rect.width>0&&!narrow());
 reportRects();
}
function updatePanel(name){
 if(state.open!==name||!name||lockPanel(name))return;
 held.panel='';
 const wasWriting=rememberMemoPosition();
 const y=panel.scrollTop;panel.innerHTML=cardHTML(name);panel.scrollTop=y;
 if(name==='memo')mountMemo(wasWriting);
 if(['connections','ticket','memo','tabs'].includes(name))markTabButtons();
 if(name==='threads')updateThreadBadges();
 if(name==='spaces')paintSpace();
 if(name==='clock')tickDials();
 if(name==='dials'&&!native)presentDials();
 positionPanel();
 if(name==='folder')panel.scrollTop=panel.scrollHeight;
}
function show(name,anchor=plugins.has(name)?name:''){
 if(name==='matches')desk.matchLoaded=!native;
 if(name==='threads'&&state.open!=='threads')desk.historyFrom=state.open;
 if(state.open==='threads'&&name!=='threads')desk.threads={items:[],error:'',loading:false};
 stopSky();if(name==='inbox'){openReview();return}
 if(state.review)foldReview(true);
 if(name!=='switch')cancelSwitch();
 closeFly();hideTip();releaseHover();
 if(name==='spaces'){
   const line=$('.space-grip')?.getBoundingClientRect();
   spaceAnchor=line?.width?line.x+line.width/2:innerWidth/2;
   if(!native&&demoSpaces.includes(prefs.mode))spaceIndex=demoSpaces.indexOf(prefs.mode)
 }
 state.anchor=anchor;state.open=name;
 syncPeek();panel.dataset.name=name;panel.hidden=false;panel.setAttribute('role','dialog');panel.setAttribute('aria-label',appNames[name]||'Dockit');
 panel.scrollTop=0;updatePanel(name);
 if(!reduce()&&name!=='folder'&&name!=='dials')panel.animate([{opacity:0,translate:'0 6px'},{opacity:1,translate:'0 0'}],{duration:318,easing:'cubic-bezier(.2,.8,.2,1)'});
 if(name==='codex'&&!reduce()){
  for(const arc of panel.querySelectorAll('.quota-face .arc')){
   arc.animate([{strokeDasharray:'0 100'},{strokeDasharray:arc.getAttribute('stroke-dasharray')}],{duration:550,easing:'cubic-bezier(.22,.75,.26,1)'})
  }
 }
 if(name==='launch')$('#search').focus();
 if(name==='tabs')$('#tab-filter')?.focus({preventScroll:true});
 if(name==='connections'&&native)reportRects();
 deskRequest(name);
 setTimeout(reportRects,345);
}
function closeFly(){fly.hidden=true;state.fly='';$$('#bar .active').forEach(el=>el.classList.remove('active'));syncPeek();reportRects()}
function closePanel(){
 if(state.open==='memo')rememberMemoPosition();
 if(['memo','due','tabs','connections'].includes(state.open))panel.replaceChildren();
 if(state.open==='threads'){desk.threads={items:[],error:'',loading:false};panel.replaceChildren()}
 if(state.open==='dials')stopDials();state.files=null;cancelSwitch();panel.hidden=true;state.open='';state.anchor='';closeFly();scheduleSlot()}
let toastTimeout;
function toast(message){
 const t=$('#toast');t.textContent=message;t.hidden=false;clearTimeout(toastTimeout);toastTimeout=setTimeout(()=>t.hidden=true,3000)
}
function menu(name,node,x,y){
 if(state.fly===name){closeFly();return}
 closeFly();hideTip();state.fly=name;syncPeek();
 const menus={
  dockit:go('open','卡片库','widgets','library')+go('open','Dockit 设置','gear','settings')+go('open','智能接手','spark','ai')+go('open','接手提醒','bell','inbox')+go('open','使用指南','info','help'),
  mode:Object.entries(modes).map(([id,[label,g]])=>act('mode',icon(g)+label+(prefs.mode===id?icon('check'):''),id)).join('')+go('open','模式设置','gear','mode')
 };
 const p=plugins.get(name);
 fly.innerHTML=menus[name]||((native?go('open','应用连接','widgets','connections'):'')+(name==='chrome'&&state.tabs?.length?go('tabs','浏览标签页','search'):'')+(name==='codex'?go('open','额度和任务','code','codex'):'')+go('open','接手提醒','bell','inbox')+(p?act('item',esc(p.name)+icon('open'),name):'')+(canFold(name)?act('compact',folded(name)?'展开为小组件':circularIds.includes(name)?'收为圆形组件':'收为图标',name):'')+(p&&!fixed(p.id)&&name!=='more'?act('plugin','从'+modes[prefs.mode][0]+'模式隐藏',name):'')+go('open','切换桌面','widgets','spaces')+go('open','工作模式','moon','mode')+go('open','卡片库','widgets','library')+go('open','Dockit 设置','gear','settings'));
 fly.hidden=false;node?.classList.add('active');
 fly.style.left=clamped(x??node.getBoundingClientRect().left,7,innerWidth-fly.offsetWidth-7)+'px';
 fly.style.top=clamped(y??35,7,innerHeight-fly.offsetHeight-9)+'px';
 reportRects()
}
