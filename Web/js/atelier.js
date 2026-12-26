'use strict';

// The hands are independent of the dial finish. Changing the enamel never resets a tick.
const finishes={pearl:['瓷白','#f4f2ed'],carbon:['石墨','#393f44'],terra:['陶土','#cc7754'],abyss:['深海','#1d5b76'],flare:['信号橙','#ff6625']};
// The dial is a cropped sector. Its centre and the hand rotation axes are the same point.
function timepiece(small=false){
 const angles=Array.from({length:60},(_,i)=>i*6);
 const ticks=angles.map(a=>{
   const major=a%30===0;
   return `<path d="M25 106.5V${major?115:109.7}" transform="rotate(${a+180} 25 50)" stroke="${major?'var(--lume)':'var(--ink)'}" opacity="${major?1:.62}" stroke-width="${major?1.6:.32}"/>`
 }).join('');
 const hours=[2,3,4].map(n=>`<text transform="rotate(${30*n} 25 50)" x="25" y="-18.5" fill="var(--ink)" font-size="4.2" font-weight="580" text-anchor="middle">${n}</text>`).join('');
 const rays=angles.filter(a=>a%30===0).map(a=>`<path d="M25 50V-5" transform="rotate(${a} 25 50)" stroke="var(--ink)" stroke-width=".18" opacity=".14"/>`).join('');
 const finish=Object.hasOwn(finishes,prefs.dial)?prefs.dial:'pearl';
 return `<span class="instrument" data-enamel="${finish}">
 <svg viewBox="0 0 100 100" aria-hidden="true">
 <g stroke-linecap="round">${rays}${ticks}</g>${hours}
 <g class="hands" stroke-linecap="round">
   <g class="h-hand"><path d="M25 50V26" stroke="#fff" stroke-width="2.7"/><path d="M25 39V27.5" stroke="var(--lume)" stroke-width=".93"/></g>
   <g class="m-hand"><path d="M25 50V3" stroke="#fff" stroke-width="2.15"/><path d="M25 25V4.4" stroke="var(--lume)" stroke-width=".85"/></g>
   <g class="s-hand" stroke="var(--trotter)"><path d="M25 60V-36" stroke-width=".39"/></g>
   <circle cx="25" cy="50" r="3.6" fill="#fff"/><circle cx="25" cy="50" r=".91" fill="var(--trotter)"/>
 </g>
 <g><rect x="7.5" y="9" width="39" height="14" rx="7" fill="var(--socket)" stroke="#fff" stroke-opacity=".78" stroke-width=".4"/>
 <text class="digital" x="12" y="18.95" font-size="8.6" font-weight="590" letter-spacing="-.45"><tspan fill="var(--ink)" class="hh"></tspan><tspan dx="2" fill="var(--digits)" class="mm"></tspan></text>
 <circle cx="41" cy="16" r="1.3" fill="var(--trotter)"/></g></svg></span>`
}
function clockTile(){return timepiece()}
function tickDials(d=new Date(),s=d.getSeconds()+d.getMilliseconds()/1000,m=d.getMinutes()+s/60){
 const read=d.toTimeString().slice(0,5);
 for(const el of $$('.instrument')){
   el.querySelector('.hh').textContent=read.slice(0,2);
   el.querySelector('.mm').textContent=read.slice(3);
   // The minute hand shortens when passing the cropped left edge.
   const angle=m*6;
   const length=Math.min(47,21.5/Math.max(.01,-Math.sin(angle*Math.PI/180)));
   el.querySelector('.h-hand').setAttribute('transform',`rotate(${d.getHours()*30+m/2} 25 50)`);
   el.querySelector('.m-hand').setAttribute('transform',`rotate(${angle} 25 50) translate(0 50) scale(1 ${length/47}) translate(0 -50)`);
   const sec=el.querySelector('.s-hand');
   if(reduce())sec.getAnimations().forEach(a=>a.cancel());
   if(reduce()||!sec.getAnimations().length){
    sec.setAttribute('transform',`rotate(${s*6} 25 50)`);
    if(!reduce())sec.animate([{transform:'rotate(0deg)'},{transform:'rotate(360deg)'}],{duration:60000,iterations:Infinity,delay:-s*1000})
   }
 }
}
function switchDial(id){
 if(!Object.keys(finishes).includes(id))return;
 prefs.dial=id;save();
 for(const el of $$('.instrument'))el.dataset.enamel=id;
 for(const el of $$('[data-action=dial]'))el.setAttribute('aria-pressed',String(el.dataset.arg===id));
 if($('#finishName'))$('#finishName').textContent=finishes[id][0];
}
function timerString(){return state.focusUntil?new Date(Math.max(0,state.focusUntil-Date.now())+999).toISOString().slice(14,19):'25:00'}
function updateTimer(){if($('#countdown'))$('#countdown').textContent=timerString()}
function clockCard(){
 const on=!!state.focusUntil;
 return head('时钟','',icon('clock'))+`<div class="clock-large">${timepiece()}</div><div class="dial-row"><span id="finishName">${esc(finishes[prefs.dial]?.[0])}</span>${Object.entries(finishes).map(([key,[name,color]])=>`<button title="${name}" aria-label="${name}" aria-pressed="${prefs.dial===key}" data-action="dial" data-arg="${key}" style="--paint:${color}"></button>`).join('')}</div>
 <div class="focus-line"><span><small>专注计时</small><b id="countdown">${timerString()}</b></span>${act('timer',on?'结束专注':'开始专注','','btn primary')}</div>`
}
const pigments=[
 ['冰川蓝','#4879EF'],['潮汐青','#21B5A5'],['梨黄','#F2CE65'],['日落橙','#FC794B'],['覆盆子','#E94773'],['紫藤','#9564DB']
];
function selectedPaint(){return pigments.find(p=>p[1]===prefs.paint)||pigments[0]}
function paintTile(){
 const [name,hex]=selectedPaint();
 return `<span class="widget paint-chip" style="--pigment:${hex}"><b>${esc(hex)}</b><span>${name}</span><i>${pigments.map(p=>`<em style="background:${p[1]}"></em>`).join('')}</i></span>`
}
function paintCard(){
 const [name,hex]=selectedPaint();
 return head('调色板','',icon('design',21))+`<div class="color-sample" style="--pigment:${hex}"><b>${hex}</b><span>${name}</span></div><div class="dial-row colors">${pigments.map(([n,h])=>`<button title="${n}" aria-label="${n}" aria-pressed="${h===hex}" data-action="swatch" data-arg="${h}" style="--paint:${h}"></button>`).join('')}</div>`+act('copyPaint','复制色值','','btn primary full')
}
function choosePaint(hex){
 if(!pigments.some(p=>p[1]===hex))return;
 prefs.paint=hex;save();refreshItem('palette');updatePanel('palette')
}
async function copyPaint(){
 const hex=selectedPaint()[1];
 if(native){post('copyColor',{hex});return}
 try{await navigator.clipboard.writeText(hex);toast('已复制 '+hex)}
 catch{const el=$('.color-sample b');if(!el)return;window.getSelection().selectAllChildren(el);toast('已选中色值，请按 ⌘C 复制')}
}

let glance='',hourIndex=0,positionX=0;
function systemGlance(id){
 const hot=prefs.showHeat?state.top.find(t=>state.hot.includes(t.id)):null;
 const app=id==='system'?hot:state.top.find(t=>t.id===id);
 const title=app?.name||names(id);
 const mem=app?(app.mem!=null?app.mem.toFixed(1)+' GB':'–'):percent(state.mem);
 const cpu=app?.cpu??(id==='system'?state.cpu:null);
 const label=app?'单核 CPU':'总 CPU';
 for(const t of items)t.el.classList.toggle('traced',id==='system'&&t.id===hot?.id);
 return `<div class="glance-title"><strong>${esc(title)}</strong>${app&&state.hot.includes(app.id)?`<small>${icon('pulse',14)}持续高负载</small>`:''}</div><div class="metrics"><span>${label} <b>${percent(cpu)}</b></span><span>内存 <b>${mem}</b></span></div>`
}
function startGlance(id,tip,el){
 glance=id;
 tip.className='glance';
 if(desks[id]){tip.className='';tip.textContent=deskTip(id,el)}
 else if(inspectLoads&&state.top.some(t=>t.id===id))tip.innerHTML=systemGlance(id);
 else if(id==='weather'&&state.weather){
  const w=state.weather;
  tip.innerHTML=hourlyGlance(w);
  inspectHour(0);
  readWeatherAt(positionX)
 }else if(inlineItem?.app===id&&id!=='codex'){
  tip.className='';tip.textContent=inlineItem.title+(inlineItem.short?' · '+inlineItem.short:'')
 }else if(progressFor(id)){
  const w=progressFor(id);
  tip.textContent=names(id)+' · '+(w.progress===100?'构建成功':w.value+' '+percent(w.progress))
 }else if(id==='chrome'&&state.automatic){
  tip.className='';tip.textContent='Google Chrome · 右键查看标签页'
 }else if(id==='chrome'&&state.tabs?.length){
  tip.innerHTML=`<div class="glance-title">Chrome<small>关注 ${state.tabs.length}</small></div>`+
     state.tabs.slice(0,3).map(t=>`<div class="tab-summary">${esc(t.title)}</div>`).join('')
 }else if(id==='idea'&&state.idea){
  tip.className='';tip.textContent='IntelliJ IDEA · '+ideStatus()
 }else if(id==='codex'){
  tip.innerHTML=quotaGlance(state.codex)
 }else if(id==='system'||(state.hot.includes(id)&&prefs.showHeat))tip.innerHTML=systemGlance(id);
 else if(id==='clock'){
  const d=new Date();
  tip.innerHTML=`<div class="glance-title">${d.toTimeString().slice(0,5)}<small>${d.toLocaleString('zh-CN',{month:'long',day:'numeric',weekday:'short'})}</small></div>`
 }else{
  tip.className='';tip.textContent=names(id);
 }
 document.body.classList.add('glancing');
 if(!reduce())tip.animate([{opacity:0,transform:'translate(-50%,4px)'},{opacity:1,transform:'translate(-50%,0)'}],{duration:235,easing:'cubic-bezier(.15,.85,.25,1)'})
}
function readWeatherAt(x){
 const el=nodeFor('weather'),n=state.weather?.hours?.length;
 if(!el||!n)return;
 const b=el.getBoundingClientRect(),i=clamped(Math.floor(n*(x-b.left)/b.width),0,n-1);
 if(i!==hourIndex){hourIndex=i;setHour(i)}
}
function steerGlance(e){
 positionX=e.clientX;
 if(glance==='weather')readWeatherAt(positionX)
}
function endGlance(){
 for(const t of items)t.el.classList.remove('traced');
 if(glance==='weather'){
    if(hourIndex)setHour(0);
    const el=nodeFor('weather');
    if(el){describeTile(el,'weather');if(usesDial('weather'))updateDial(el,'weather')}
 }
 glance='';hourIndex=0;document.body.classList.remove('glancing')
}
// The native bridge returns opaque indices only after a click. Never interpret a filename as a command.
const sampleDownloads=['湖光 · 日落.png','Dockit 交互动效.mov','设计评审.pdf','App Icons.zip','调色板.fig'];
function showDownloads(staging=false){
 state.staging=staging;
 state.filesUnavailable=false;state.files=native?null:sampleDownloads;
 show('folder','folder');
 if(native)post('downloads')
}
function fileFan(){
 const files=state.files;
 const link=state.staging?act('open',icon('left',14)+' 选择文件加入暂存夹','shelf','open-folder'):act('launchApp','在访达中打开下载'+icon('open',14),'folder','open-folder');
 if(!files?.length)return `<div class="fan-empty">${state.filesUnavailable?'无法读取下载目录，可在访达中查看':files?'没有可预览的下载项':'正在读取最近下载…'}</div>`+link;
 return `<div class="fan">${files.map((name,i)=>{
   const type=name.includes('.')?name.split('.').pop().slice(0,4).toUpperCase():'';
   const kind=({PDF:'pdf',PNG:'img',JPG:'img',JPEG:'img',HEIC:'img',ZIP:'zip',MOV:'mov',MP4:'mov',FIG:'fig'})[type]||'doc';
   return `<button class="leaf" data-action="${state.staging?'stageDownload':'revealFile'}" data-arg="${i}" style="--i:${i};--x:${i*i*2.8}px;--tilt:${3+i*4.3}deg"><span>${esc(name)}</span><i class="paper ${kind}"><em>${esc(type)}</em></i></button>`
 }).join('')}${link}</div>`
}
function revealDownload(id){
 if(!state.files?.[+id])return;
 if(native)post('revealFile',{index:+id});
 else toast('演示 · 在访达中显示 '+state.files[+id]);
 closePanel()
}


function showCompletion(){
 const target=nodeFor('codex')?.querySelector('.water-icon');
 if(!target||reduce())return;
 target.animate([{filter:'brightness(1)'},{filter:'brightness(1.17)',offset:.38},{filter:'brightness(1)'}],{duration:400,easing:'ease-out'})
}
