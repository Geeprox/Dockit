'use strict';
const bridge=window.webkit?.messageHandlers?.dockit;
const native=!!bridge;
const post=(action,payload={})=>bridge?.postMessage({action,...payload});
const $=s=>document.querySelector(s);
const $$=s=>[...document.querySelectorAll(s)];
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const clamped=(v,a,b)=>Math.min(Math.max(v,a),Math.max(a,b));
const defaults={motion:true,segmented:false,layouts:{},dial:'pearl',peek:true,showHeat:true,mode:'all',size:1,city:'上海',finish:'ocean',auto:false,ai:false,codex:false,signals:false,notifications:false};
const modes={all:['日常','widgets'],dev:['开发','code'],design:['设计','design'],focus:['专注','moon']};
const cities={'上海':[31.23,121.47],'北京':[39.9,116.4],'深圳':[22.54,114.06],'广州':[23.13,113.26],'杭州':[30.27,120.15],'成都':[30.57,104.07],'南京':[32.06,118.8],'重庆':[29.56,106.55],'香港':[22.32,114.17],'台北':[25.04,121.56],'东京':[35.68,139.7],'新加坡':[1.35,103.82],'旧金山':[37.77,-122.42],'伦敦':[51.5,-.12],'纽约':[40.71,-74.01]};
function newLayout(){return {visibility:{},density:{},order:[]}}
function restoreSettings(raw={}){
  const {hide=[],compact=[],expanded=[],order=[],layouts,...settings}=raw;
  const restored={...defaults,...settings,layouts:{}};
  for(const mode of Object.keys(modes)){
    const layout=newLayout();
    if(layouts?.[mode]){
      Object.assign(layout,layouts[mode])
    }else{
      for(const id of hide)layout.visibility[id]=false;
      for(const id of compact)layout.density[id]='small';
      for(const id of expanded)layout.density[id]='wide';
      layout.order=order.slice()
    }
    restored.layouts[mode]=layout;
  }
  return restored
}
function readSettings(){
  if(native)return restoreSettings();
  try{return restoreSettings(JSON.parse(localStorage.getItem('dockitPrefs')||'{}'))}
  catch{return restoreSettings()}
}
let prefs=readSettings();
const arrangement=(mode=prefs.mode)=>prefs.layouts[mode];
const fixed=id=>id==='finder';
function enabled(p,mode=prefs.mode){
  if(fixed(p.id))return true;
  if(!p.modes.length)return false;
  const hidden=p.optional||mode==='all'&&['safari','figma','system','folder','mode','inbox'].includes(p.id);
  return arrangement(mode).visibility[p.id]??(!hidden&&p.modes.includes(mode))
}
function save(){
  if(!native&&(rehearsal||signalDemo))return;
  if(native) post('prefs',{prefs});
  else try{localStorage.setItem('dockitPrefs',JSON.stringify(prefs))}catch{}
}
const demoQueue=()=>{
 return [
  {id:'test',lane:'now',kind:'app.needsInput',priority:2.92,actionable:true,app:'codex',label:'Codex · 单元测试',title:'运行本机测试',body:'允许在本机运行这次测试吗？',reason:'构建已就绪，测试步骤需要你的授权。另两项任务仍在运行。',target:'Codex · 本机测试',cta:'回到 Codex'},
  {id:'msg-31',lane:'later',app:'messages',label:'信息 · 小林',title:'看看新版图标',reason:'小林发来了备选图标，没有截止时间。',target:'信息 · 发布组',cta:'查看消息'},
  {id:'tab-104',lane:'later',app:'chrome',label:'Chrome · GitHub',title:'Dock 动效优化等你审核',reason:'12 项检查已通过，合并前需要你的审核。没有明确截止时间。',target:'Chrome · 标签页 4',cta:'返回标签页'},
  {id:'figma-1',lane:'later',app:'figma',label:'Figma · 设计组',title:'选择小组件的深色版本',reason:'两套方案已就绪，可以等到下一次设计评审。',target:'Figma · 小组件',cta:'查看设计'},
  {id:'tab-26',lane:'quiet',app:'chrome',label:'Chrome · Apple Developer',title:'NSPanel · Developer Documentation',reason:'这是当前工作用到的参考资料，没有需要你处理的请求。',target:'Chrome · 标签页 6',cta:'返回标签页'}
 ];
};
const demoCodex=()=>({remaining:37,minutes:300,reset:Date.now()/1000+7200,secondary:84,secondaryReset:Date.now()/1000+241920,tasks:[{id:'demo-0',title:'优化 Dock 弹簧动画',progress:76},{id:'demo-1',title:'接入天气小组件',progress:42}],completed:[]});
const sample=n=>Array.from({length:n},(_,i)=>[32,29,30,27,25,38,34,41,36,30,32,45,62,43,45,42,37,41,52,49,66,64,65,73,64,69,46,50,47,52,46,60,61,56,55,73,64,70,69,72][i%40]);
const state={
  overlays:native?[]:[{overlayApp:'idea',progress:63,value:'构建中'}],loadSamples:new Map(),
  art:{}, running:native?[]:['finder','chrome','figma','codex','messages'], extras:[],moreApps:[],external:[],
  queue:[],snooze:[],dismissed:new Set(), codex:native?{tasks:[]}:demoCodex(),
  cpu:native?null:23,mem:native?null:67,history:native?[]:sample(40),
  hot:[], top:native?[]:[{name:'Google Chrome',cpu:18,mem:3.4,id:'chrome'},{name:'IntelliJ IDEA',cpu:36,mem:1.8,id:'idea'},{name:'Codex',cpu:21,mem:1.1,id:'codex'}],
  weather:native?null:{temp:23,code:1,rain:24,high:26,low:17,city:'上海',sample:true,wind:9,humidity:64,time:'16:00',day:1,
    hours:[23,23,22,21,20,19].map((temp,i)=>({temp,time:(16+i)+':00',day:i<3,rain:[24,36,64,81,46,19][i],code:[1,2,61,61,2,2][i]}))},weatherStatus:'',
  model:'gpt-6-luna',hasKey:false,aiStatus:'',suggestion:null,front:'',permissions:false,
  open:'',anchor:'',fly:'',task:null,menu:'',drag:null,simHot:false,focusUntil:0,chromeConnected:false
};
const appNames={connections:'应用连接',spaces:'切换桌面',idea:'IntelliJ IDEA',finder:'访达',safari:'Safari',messages:'信息',chrome:'Google Chrome',figma:'Figma',codex:'Codex',weather:'天气',clock:'时钟',system:'系统负载',folder:'下载',trash:'废纸篓',inbox:'接手提醒',settings:'Dockit 设置',mode:'工作模式',plugins:'小组件',help:'使用指南',demo:'演示场景',dials:'圆形组件',launch:'打开应用',ai:'智能接手',more:'更多应用'};
const tileSize=72;
const plugins=new Map();
function register(id,name,group,width,draw,action=id,modes=['all','dev','design','focus']){
  plugins.set(id,{id,name,group,width,draw,action,modes});
}
const appIcon=id=>`<span class="app-icon">${art(id)}</span>`;
const names=id=>plugins.get(id)?.name||appNames[id]||id;
const temp=n=>n==null?'–':Math.round(n);
const percent=n=>n==null?'–':Math.round(n)+'%';
const weatherName=c=>c===0?'晴朗':c===1?'大部晴朗':c===2?'局部多云':c===3?'阴天':c<49?'有雾':c<68?'有雨':c<78?'有雪':c<90?'阵雨':'雷雨';
const remainingTime=(stamp,now=Date.now()/1000)=>{
  if(!stamp)return '暂无重置时间';
  const n=Math.ceil((stamp-now)/60);
  if(n<=0)return '等待新额度';
  return (n>=60?Math.floor(n/60)+' 小时 ':'')+(n%60? n%60+' 分钟':'')+'后重置';
};
function graph(large=false) {
  const data=state.history;
  const points=data.map((n,i)=>[i*200/Math.max(1,data.length-1),49-n*.47]);
  const path=points.map(([x,y],i)=>i?'L'+x+' '+y:'M'+x+' '+y).join(' ');
  const tag=large?'largeLine':'tinyLine';
  return `<svg class="trace" preserveAspectRatio="none" viewBox="0 0 200 52" aria-hidden="true"><defs><linearGradient id="${tag}" x2="0" y2="1"><stop stop-color="currentColor" stop-opacity=".55"/><stop offset="1" stop-color="currentColor" stop-opacity="0"/></linearGradient></defs>${path?`<path d="${path} L200 52H0Z" fill="url(#${tag})"/><path d="${path}" fill="none" stroke="currentColor" vector-effect="non-scaling-stroke" stroke-width="${large?2:1.55}" stroke-linejoin="round"/>`:''}</svg>`;
}
register('mode','工作模式',0,48,()=>modeDial(prefs.mode));
for(const id of ['finder','safari','messages','chrome','idea','figma']){
  register(id,appNames[id],0,tileSize,()=>appIcon(id),'app',({idea:['all','dev'],messages:['all','design'],figma:['all','design','dev'],safari:['all','design','focus']})[id]);
}
register('codex','Codex',1,tileSize,()=>codexTile(),'codex',['all','dev','focus']);
register('inbox','接手提醒',1,tileSize,()=>lens());
register('clock','时钟',2,tileSize,()=>clockTile());
register('weather','天气',2,147,()=>weatherTile(),'weather',['all','design']);
register('system','系统负载',2,119,()=>systemTile(),'system',['all','dev']);
register('palette','调色板',1,141,()=>paintTile(),'palette',['design']);
for(const id of ['folder','trash'])register(id,appNames[id],3,tileSize,()=>appIcon(id),'app',['all','dev','design']);
const canFold=id=>['codex','weather','clock','system','palette'].includes(id);
function adaptiveWidth(){
 if(innerWidth<720&&!native)return 0;
 return innerWidth<860?3:innerWidth<995?2:innerWidth<1120?1:0
}
function folded(id,mode=prefs.mode){
  const density=arrangement(mode).density[id];
  if(density)return density==='small';
  if(id==='clock'&&mode==='focus'&&state.focusUntil&&state.beforeTimer&&arrangement(state.beforeTimer).density.clock==='small')return true;
  return (({clock:4,system:2,codex:4,palette:3})[id]??4)<=adaptiveWidth()
}
function visiblePlugins(mode){
  const order=arrangement(mode).order;
  // Only collapse ordinary duplicate launchers, never a privileged source,
  // a status overlay, or the system Finder anchor.
  const pair=arrangement(mode).mergePair&&enabled(plugins.get('duo'),mode)?pairIDs():[];
  const mirrors=Object.keys(dailyBundles).filter(id=>enabled(plugins.get(id),mode)).map(dailyKey);
  const duplicate=p=>p.action==='app'&&mirrors.includes(p.id)||pair.includes(p.id)&&p.action==='app'&&!['finder','idea','chrome',connectionsLive.qoder.id,connectionsLive.ding.id].includes(p.id)&&!progressFor(p.id);
  const rank=p=>p.id==='mode'?-1:order.includes(p.id)?order.indexOf(p.id):order.length;
  return [...plugins.values()].filter(p=>p.id!=='more'&&enabled(p,mode)&&!duplicate(p))
   .sort((a,b)=>a.group-b.group||rank(a)-rank(b))
   .map(p=>folded(p.id,mode)?{...p,width:tileSize}:p)
}
// A new screen can have a different usable width without crossing a style
// breakpoint. Recompute overflow independently of the compact/wide layout.
function trayCapacity(){
  return native?Math.max(5,Math.floor((innerWidth/Math.min(prefs.size,.79)-110)/79)):0
}
let renderedCapacity=0;
function activePlugins(){
  const tray=statusTray(visiblePlugins(prefs.mode));
  if(native){
    const capacity=renderedCapacity=trayCapacity();
    const limited=tray.reduce((sum,p)=>sum+(statusWidth(p)+13)/79,0)>capacity;
    if(!limited){state.moreApps=[];return tray}
    let budget=capacity-1;
    const priority=p=>p.id==='energy'||p.id===signals.owner||p.id===contextOwner||balanceOf(p.id)!=null?-1:fixed(p.id)||p.optional||['chrome','idea','codex'].includes(p.id)?0:p.group===1?1:p.group===2?2:p.id==='trash'?3:p.id==='folder'?4:5;
    const kept=new Set();
    for(const p of [...tray].sort((a,b)=>priority(a)-priority(b))){
       const cost=(statusWidth(p)+13)/79;
       if(budget>=cost||p.id==='energy'||p.id===signals.owner||p.id===contextOwner||balanceOf(p.id)!=null||p.id==='finder'){kept.add(p.id);budget-=cost}
    }
    state.moreApps=tray.filter(p=>!kept.has(p.id));
    const result=tray.filter(p=>kept.has(p.id));
    const firstWidget=result.findIndex(p=>p.group!==0);
    if(plugins.has('more'))result.splice(firstWidget<0?result.length:firstWidget,0,plugins.get('more'));
    return result;
  }
  return tray;
}
function addExternal(items){
  for(const id of plugins.keys()) if(id.startsWith('ext.'))plugins.delete(id);
  state.external=items;
  for(const p of items){
    const id='ext.'+p.id;
    register(id,p.name,1,p.presentation==='trend'?158:145,()=>externalTile(state.external.find(v=>v.id===p.id)),'external');
  }
}
async function forecast(city){
  if(!cities[city])return;
  prefs.city=city;prefs.weatherEnabled=true;save();
  const [lat,lon]=cities[city];
  state.weatherStatus='正在更新…';updatePanel('weather');
  try{
    const res=await fetch('https://api.open-meteo.com/v1/forecast?latitude='+lat+'&longitude='+lon+'&current=temperature_2m,weather_code,wind_speed_10m,relative_humidity_2m,is_day&hourly=temperature_2m,weather_code,is_day,precipitation_probability&daily=temperature_2m_max,temperature_2m_min&forecast_days=2&timezone=auto',{signal:AbortSignal.timeout(11000)});
    if(!res.ok)throw Error();
    const {current:c,daily:d,hourly:h}=await res.json();
    const upcoming=h?.time?.findIndex(time=>time>c.time)??-1;
    const rainAt=i=>Number.isFinite(h?.precipitation_probability?.[i])?h.precipitation_probability[i]:null;
    const rain=rainAt(h?.time?.findIndex(time=>time.slice(0,13)===c.time.slice(0,13)));
    const hours=[{time:'现在',rain,day:c.is_day??1,code:c.weather_code,temp:c.temperature_2m}];
    if(upcoming>=0)for(let i=upcoming;i<Math.min(h.time.length,upcoming+5);i++){
      hours.push({rain:rainAt(i),time:h.time[i].slice(-5),temp:h.temperature_2m[i],day:h.is_day[i],code:h.weather_code[i]})
    }
    if(city!==prefs.city)return;
    state.weather={city,hours,rain,day:c.is_day??1,code:c.weather_code,temp:c.temperature_2m,wind:c.wind_speed_10m,humidity:c.relative_humidity_2m,high:d.temperature_2m_max[0],low:d.temperature_2m_min[0],time:c.time.slice(-5)};
    state.weatherStatus='';refreshItem('weather');
  }catch{if(city===prefs.city)state.weatherStatus='更新失败，请检查网络后重试。'}
  updatePanel('weather');
}
