'use strict';
// Live values never enter preferences. The only persisted choices on this
// surface are the user's layout, app keys, editor and selected project ID.
const desks={
 duo:{name:'往返',width:142,glyph:'exchange',copy:'两款常用应用，左右固定'},
 repos:{name:'项目',width:144,glyph:'branch',copy:'看改动，直接打开项目'},
 shelf:{name:'暂存夹',width:95,glyph:'tray',copy:'攒齐文件，一次拖走'},
 ticket:{name:'回程签',width:111,glyph:'back',copy:'给被打断的工作留个入口'},
 pings:{name:'许可提示',width:83,glyph:'bell',copy:'助手请求许可时亮灯'},
 desktops:{name:'桌面切换',width:112,glyph:'screens',copy:'点左边或右边切换桌面'}
};
Object.assign(glyphs,{
 exchange:'M3 7h17l-4-4M21 17H4l4 4',branch:'M6 8v8M6 16c0-6 12 0 12-8M6 2a3 3 0 1 0 .1 0M18 2a3 3 0 1 0 .1 0M6 16a3 3 0 1 0 .1 0',
 tray:'M3 7h7l2 2h9v11H3Zm0 0V4h7l2 2h7v3',back:'M9 3 2 10l7 7M3 10h11q7 0 7 6.5V20',
 screens:'M2 5h14v11H2Zm16 3h4v11H7v-1',copy:'M8 8h12v13H8ZM4 16H3V3h12v1',
 file:'M5 2h9l5 5v15H5ZM14 2v6h5M9 12h6M9 16h4',
 staged:'M12 3v18m-9-9h18',changed:'m4 15 12-12 5 5L9 20l-6 1zm10-10 5 5',
 warning:'M12 3 1.5 21h21ZM12 9v4m0 3v.4',marker:'M5 4q0-2 2-2h10q2 0 2 2v17l-7-5-7 5Z',
 minus:'M4 12h16',grip:'M9 5h.1M9 12h.1M9 19h.1M15 5h.1M15 12h.1M15 19h.1'
});
Object.assign(appNames,{library:'卡片库',pickTool:'选取应用'});
for(const [id,meta] of Object.entries(desks)){
 appNames[id]=meta.name;
 register(id,meta.name,1,meta.width,()=>deskFace(id));
 plugins.get(id).optional=true
}
const desk={
 catalog:[],pins:{},images:{},loaded:false,pairs:{enabled:false,current:'',previous:'',suggestions:[],names:{}},
 repos:{items:[],editors:[]},files:[],events:{items:[],enabled:[]},ticket:null,edit:'',draft:[],filter:'',
 lastAge:'',threads:{items:[],error:'',loading:false},types:{qoder:'Qoder',claude:'Claude Code'},page:''
};
const deskName=id=>desk.pins[id]||desk.pairs.names[id]||desk.catalog.find(v=>v.id===id)?.name||names(id);
const deskImage=id=>{
 if(!id)return icon('plus',20);
 if(desk.images[id])return `<img class="art system-art" draggable="false" src="${esc(desk.images[id])}" alt="">`;
 return art(id)
};
const miniArt=id=>`<span class="db-icon">${deskImage(id)}</span>`;
const pairIDs=()=>Array.isArray(prefs.duo)&&prefs.duo.length===2?prefs.duo:[];
const repoItem=()=>desk.repos.items.find(r=>r.id===prefs.repo)||desk.repos.items[0];
const repoEditor=()=>desk.repos.editors.find(e=>e.id===prefs.editor)||{id:'finder',name:'访达'};
const repoStates={unavailable:'检查本机 Git 或目录访问权限',unsupported:'暂不支持此仓库结构',timeout:'读取超时',loading:'正在检查'};
const fileArt=f=>f.art?`<img src="${esc(f.art)}" alt="" draggable="false">`:icon('file',22);
const deskCount=n=>n>99?'99+':String(n);
const repoFigures=[
 ['conflicts','warning','冲突'],['changed','changed','未暂存'],['staged','staged','已暂存'],['untracked','file','未跟踪']
];
const repoMeaning=r=>!r?'添加本地 Git 仓库':r.state!=='ready'?repoStates[r.state]||'无法读取':
 repoFigures.filter(([k])=>r[k]).map(([k,g,label])=>label+' '+r[k]).join(' · ')||'工作区干净';
function repoFace(r){
 const ready=r?.state==='ready',visible=ready?repoFigures.filter(([k])=>r[k]):[],conflict=ready&&!!r.conflicts;
 const marks=visible.slice(0,2).map(([k,g])=>`<i>${icon(g,13)}${deskCount(r[k])}</i>`).join('');
 const flag=!r?'plus':!ready?r.state==='loading'?'clock':'warning':'check';
 return `<span class="db-face db-repo ${conflict?'has-conflict':''}"><span class="db-graph">
  <svg aria-hidden="true" width="41" height="54" viewBox="0 0 41 54" fill="none">
   <path d="M10.5 8v38" stroke="currentColor" stroke-width="3.6"/>
   <path class="db-route" d="M10.5 44c0-19 20-8 20-27v-6" stroke="currentColor" stroke-width="3.6" stroke-linecap="round"/>
   <g fill="#fbffff" stroke="currentColor" stroke-width="3.3"><circle cx="10.5" cy="8" r="5.1"/><circle cx="10.5" cy="45" r="5.1"/><circle class="db-gem" cx="30.5" cy="11" r="5.4"/></g>
  </svg></span><span class="db-counts"><span dir="auto">${esc(ready?r.branch||r.name:r?.name||'Git')}</span>
  <span>${marks||icon(flag,19)}${visible.length>2?'<b>···</b>':''}</span></span></span>`
}
function duoFace(){
 const [a,b]=pairIDs();
 const one=id=>`<span class="db-key ${id?'':'empty'}">${miniArt(id)}</span>`;
 return `<span class="db-face db-duo">${one(a)}<i>${icon('exchange',16)}</i>${one(b)}</span>`
}
function shelfFace(){
 const files=desk.files.slice(-3),n=desk.files.length;
 return `<span class="db-face db-shelf ${n?'full':''}"><span class="db-back"></span>
  <span class="db-papers">${files.map((f,i)=>`<i class="db-sheet">${fileArt(f)}<b></b></i>`).join('')}</span>
  <span class="db-pocket">${n?`<strong>${n}</strong>`:icon('plus',19)}</span></span>`
}
function ticketAge(){
 const t=desk.ticket;
 if(!t)return '';
 if(t.expired)return '失效';
 const due=t.due-Date.now();
 if(t.due&&due<=0)return '到时';
 const min=t.due?Math.ceil(due/60000):Math.floor((Date.now()-t.since)/60000);
 return min<1?'刚刚':min<60?min+'m':Math.floor(min/60)+'h'
}
function ticketFace(){
 const t=desk.ticket,age=ticketAge();
 return `<span class="db-face db-ticket ${t?.expired?'expired':age==='到时'?'due':''}"><span class="db-stub">${t?miniArt(t.app):icon('marker',28)}</span><span class="db-perf"></span><span class="db-return">${icon(t?.expired?'x':t?'back':'plus',19)}<span>${esc(age)}</span></span></span>`
}
function pingFace(){
 const n=desk.events.items.length;
 return `<span class="db-face db-chime ${n?'listening':''}"><span class="db-inset"><i></i><i></i><i></i><i></i><i></i><i></i><i></i></span><span class="db-led"></span>${n?`<span class="db-num">${deskCount(n)}</span>`:''}</span>`
}
function desktopFace(){
 const side=dir=>`<span class="db-screen"><i></i>${icon(dir,19)}</span>`;
 return `<span class="db-face db-screens">${side('left')}${side('right')}</span>`
}
function deskFace(id){
 return ({duo:duoFace,repos:()=>repoFace(repoItem()),shelf:shelfFace,ticket:ticketFace,pings:pingFace,desktops:desktopFace})[id]()
}
function deskDescription(id){
 const r=repoItem(),t=desk.ticket,[a,b]=pairIDs();
 switch(id){
 case 'duo':return a&&b?deskName(a)+'  ⇄  '+deskName(b)+' · 点中间修改':'选择两款常用应用';
 case 'repos':{
  const others=desk.repos.items.filter(v=>v!==r&&v.state==='ready'&&v.conflicts>0);
  return (r?r.name+' · ':'')+repoMeaning(r)+(others.length?' · 另有 '+others.length+' 个项目冲突':'')
 }
 case 'shelf':return desk.files.length?'暂存了 '+desk.files.length+' 项 · 点开拖走':'把文件拖到这里，或点开选取';
 case 'ticket':return t?(t.expired?'已失效 · ':'回到 ')+t.name:'点左边记录前台应用，右边选标签或任务';
 case 'pings':return desk.events.items.length?'收到 '+desk.events.items.length+' 条许可提示':'Qoder 和 Claude Code 许可提示';
 case 'desktops':return '切到相邻桌面';
 default:return ''
 }
}
// Keep visual content independent of the buttons. Mutating a count or a
// bookmark must not replace focused controls or move their hit areas.
function deskControls(id){
 const hit=(key,label,arg,extra='')=>`<button data-action="${key}" data-arg="${esc(arg)}" class="db-hit ${extra}" aria-label="${esc(label)}"></button>`;
 const open=hit('open',desks[id].name,id,'config');
 if(id==='duo'&&pairIDs().length){
  const [a,b]=pairIDs();
  return hit('tool','打开 '+deskName(a),a)+open+hit('tool','打开 '+deskName(b),b)
 }
 if(id==='desktops')return hit('quickSpace','上一个桌面',-1)+hit('quickSpace','下一个桌面',1);
 if(id==='ticket'){
  const t=desk.ticket;
  if(t?.expired)return open;
  return hit(t?'resumeTicket':'rememberFront',t?'回到 '+t.name:'记录当前前台应用',t?.id||'','wide')+open
 }
 if(id==='repos'&&repoItem()?.state==='ready'){
  const r=repoItem();
  return hit('repoQuick','用'+repoEditor().name+'打开 '+r.name,r.id,'graph')+open
 }
 return open
}
function deskButton(p,cls,props){
 return `<div role="group" class="${cls} db-item" ${props}><span class="tile" aria-hidden="true">${deskFace(p.id)}</span><span class="db-controls">${deskControls(p.id)}</span></div>`
}
function refreshDesk(id,animate=false){
 const el=nodeFor(id);
 if(!el)return;
 const face=el.querySelector('.tile'),area=el.querySelector('.db-controls');
 const controls=deskControls(id);
 const test=document.createElement('template');test.innerHTML=controls;
 if(area.innerHTML!==test.innerHTML){
  if(receivingLive&&(interacting(el)||state.drag)){
   held.faces.add(id);
   if(id==='repos'&&repoItem()?.state!=='ready')area.querySelector('.graph')?.setAttribute('disabled','');
   if(id==='ticket'&&desk.ticket?.expired)area.querySelector('.wide')?.setAttribute('disabled','');
   return
  }
  const key=area.contains(document.activeElement)?document.activeElement.dataset.action:null;
  area.replaceChildren(test.content);
  if(key)(area.querySelector('[data-action="'+key+'"]')||area.lastElementChild)?.focus({preventScroll:true})
 }
 face.innerHTML=deskFace(id);
 describeTile(el,id);
 if(glance===id)$('#tip').textContent=deskDescription(id);
 if(animate&&!reduce()){
  const moving=face.querySelector('.db-papers,.db-icon,.db-counts,.db-inset,.db-led');
  moving?.animate([{translate:'0 4px',opacity:.45},{translate:'0 -0.6px',opacity:1,offset:.72},{translate:'0 0'}],{duration:345,easing:'cubic-bezier(.22,.7,.3,1)'})
 }
}
function shelfGeometry(){
 if(!native)return {};
 const get=el=>{
  if(!el||el.offsetWidth===0)return null;
  const {x,y,width,height}=el.getBoundingClientRect();
  return [x,y,width,height]
 };
 return {shelfRect:state.open==='shelf'?get($('.db-drop')):null,shelfTileRect:!state.review&&!state.fly?get(nodeFor('shelf')):null}
}
function ticketCheck(){
 const t=desk.ticket;
 if(!t)return;
 const prev=t.expired;
 if(t.kind==='tab')t.expired ||= t.connection!==state.connection||!state.tabs?.some(v=>v.id===t.ref&&v.title===t.name);
 if(t.kind==='thread')t.expired ||= native&&!prefs.codex;
 if(t.kind==='repo')t.expired ||= !desk.repos.items.some(v=>v.id===t.ref);
 const age=ticketAge();
 if(prev!==t.expired||age!==desk.lastAge){
  desk.lastAge=age;
  refreshDesk('ticket');updatePanel('ticket')
 }
}
