'use strict';
// In-card context uses the same pending-layout guard as battery and memory.
// A target is invalidated immediately, but its replacement waits for pointer exit.
let connectionsLive={idea:{},qoder:{},ding:{}},contextOwner='';
function balanceOf(id){
 const q=connectionsLive.qoder;
 const n=id==='codex'?state.codex.remaining:id&&id===q.id?q.remaining:null;
 return Number.isFinite(n)&&n>=0&&n<=100?n:null
}
function contextualOwner(active){
 const {idea,ding}=connectionsLive;
 const has=id=>id&&leadNotice()?.app!==id&&active.some(p=>p.id===id);
 const target=idea.items?.[0]?.kind;
 if(growthCandidate())return '';
 const ij=has('idea')&&!['running','failed'].includes(state.idea?.phase);
 if(ij&&target==='return')return 'idea';
 if(has(ding.id)&&ding.item?.kind==='mention')return ding.id;
 if(ij&&target==='related')return 'idea';
 if(has(ding.id)&&ding.item&&(!ij||!target||ding.item.kind==='unread')&&!(rhythm.front==='idea'&&idea.series?.length&&ding.item.kind==='recent'))return ding.id;
 return ij&&(target||idea.series?.length)?'idea':''
}
function contextStamp(){
 const {idea,ding,qoder}=connectionsLive;
 return JSON.stringify([idea.items?.map(i=>[i.id,i.kind]),idea.name,!!idea.series?.length,state.idea?.phase,
   ding.id,ding.item?.id,ding.item?.kind, qoder.id, balanceOf(qoder.id)!=null, balanceOf('codex')!=null,sideMeter()])
}
function contextWidth(p){
 const rail=narrow()||balanceOf(p.id)==null?0:18;
 if(p.id===contextOwner)return rail+(p.id==='idea'&&connectionsLive.idea.items?.length===1&&connectionsLive.idea.items[0].kind==='favorite'?91:154);
 return rail
}
function contextChanged(data){
 const last=connectionsLive;
 connectionsLive=data;
 const live=new Set([...(data.idea.items||[]),data.ding.item].filter(Boolean).map(it=>it.id));
 for(const b of dock.querySelectorAll('.context-link'))b.disabled=!live.has(b.dataset.arg);
 if(JSON.stringify([last.idea.status,last.ding.status,last.qoder.status,last.trusted,last.qoder.team])!==
   JSON.stringify([data.idea.status,data.ding.status,data.qoder.status,data.trusted,data.qoder.team]))updatePanel('connections');
 syncStatus()
}
function quotaRail(id){
 const n=balanceOf(id);
 if(n==null||narrow())return '';
 return `<span class="balance" data-brand="${id==='codex'?'codex':'qoder'}" role="meter" aria-label="剩余额度" aria-valuemin="0" aria-valuemax="100"><i></i></span><span class="reading" aria-hidden="true"></span>`
}
let folderSeq=0;
function projectGlyph(index){
 const tag='prj'+(++folderSeq);
 const [top,bottom,stroke]=index?['#cbccff','#8181f3','#4d51c7']:['#b3e6ff','#60bcff','#1261ad'];
 return `<svg class="context-folder" viewBox="0 0 46 38" aria-hidden="true">
  <defs><linearGradient id="${tag}" x2="0" y2="1"><stop stop-color="${top}"/><stop offset="1" stop-color="${bottom}"/></linearGradient></defs>
  <path fill="${stroke}" d="M2 9Q2 3 7 3H16L21 6H39Q44 6 44 11V29H2Z"/>
  <rect x="4" y="8" width="38" height="19" rx="4" fill="#fff"/>
  <rect x="1" y="10" width="44" height="25" rx="5.5" fill="url(#${tag})" stroke="#ffffff94" stroke-width=".85"/>
  <path d="${index?'M14 23l9-5 9 5-9 5zM14 26l9 5 9-5':'M16 27l7-11m0 0 7 11M14 24h18'}" fill="none" stroke="${stroke}" stroke-linejoin="round" stroke-linecap="round" stroke-width="1.65"/>
 </svg>`
}
function contextTail(id){
 const {idea,ding}=connectionsLive;
 if(contextOwner!==id)return '';
 const chat=id===ding.id,list=chat?[ding.item]:idea.items||[];
 if(!list.length)return `<button class="idea-usage brief" data-action="openGrowth" aria-label="打开活动监视器">
  <span><small>${esc(idea.name)}</small><b></b></span><span class="rss-plot"></span></button>`;
 return `<div class="context-actions brief">${list.map((it,i)=>{
  const favorite=it.kind==='favorite',back=it.kind==='return';
  const subtitle=back?'返回第 '+it.line+' 行':({mention:'有人 @ 你',unread:'未读会话',recent:'最近联系',related:'关联工程'})[it.kind];
  const art=chat?`<span class="context-avatar">${esc(Array.from(it.name)[0])}${it.kind==='mention'?'<i>@</i>':''}</span>`:projectGlyph(back?0:favorite?i:1);
  return `<button class="context-link ${favorite?'favorite':''}" data-action="${chat?'openChat':'openProject'}" data-arg="${esc(it.id)}" aria-label="${esc(it.name+'，'+(subtitle||'打开常用工程'))}">
   ${art}<span><b>${esc(it.name)}</b>${favorite?'':'<small>'+esc(subtitle)+'</small>'}</span></button>`
 }).join('')}</div>`
}
function contextButton(p,cls,name,props,extra=''){
 const rail=quotaRail(p.id), tail=contextTail(p.id);
 const idea=p.id==='idea'&&connectionsLive.idea.series?.length&&!['running','failed'].includes(state.idea?.phase);
 const mini=idea&&!tail.includes('idea-usage')&&p.id!==signals.owner;
 if(!rail&&!tail&&!mini&&!extra)return '';
 const face=`<button class="source-icon" data-action="item" data-arg="${esc(p.id)}" aria-label="打开 ${esc(p.name)}">${innerTile(p)}</button>`;
 return `<div role="group" class="${cls} context-card ${rail||tail||extra?'expanded':''}" ${name} ${props}>
   ${face}${mini?'<span class="mini-rss"></span>':''}${rail}${tail}${extra}</div>`
}
function paintContext(){
 const {idea,qoder}=connectionsLive;
 for(const id of ['codex',qoder.id]){
   if(!id)continue;
   const el=nodeFor(id),rail=el?.querySelector('.balance');
   if(!rail)continue;
   const n=balanceOf(id);
   rail.hidden=n==null;
   const label=el.querySelector('.reading');
   label.hidden=n==null;
   if(n==null)continue;
   rail.setAttribute('aria-valuenow',String(Math.round(n)));
   rail.dataset.low=String(n<=15);
   rail.firstElementChild.style.height=n>0?'max(3px,'+n+'%)':'0';
   label.textContent=percent(n)
 }
 const root=nodeFor('idea'), series=idea.series||[];
 if(!root)return;
 const rss=series.at(-1),unit=rss>=1?'GB':'MB',number=rss>=1?rss.toFixed(1):Math.round(rss*1000);
 const mini=root.querySelector('.mini-rss');
 if(mini)mini.textContent=rss?number+' '+unit:'';
 const usage=root.querySelector('.idea-usage');
 if(!usage)return;
 const num=usage.querySelector('b'), plot=usage.querySelector('.rss-plot');
 num.innerHTML=rss?number+'<em>'+unit+'</em>':'—';
 usage.setAttribute('aria-label','IDEA 主进程 '+num.textContent+'，打开活动监视器');
 const stamp=JSON.stringify(series);
 if(plot.dataset.trace===stamp)return;
 plot.dataset.trace=stamp;
 if(series.length<2){plot.replaceChildren();return}
 const low=Math.min(...series),high=Math.max(...series);
 const span=Math.max(.10,high-low),middle=(high+low)/2;
 const xy=series.map((n,i)=>[i*55/(series.length-1)+1,22-34*(n-middle)/span]);
 const path=xy.map(([x,y],i)=>{
   if(!i)return 'M'+x+' '+y;
   const [u,v]=xy[i-1],m=(x+u)/2;
   return `C${m} ${v} ${m} ${y} ${x} ${y}`
 }).join(' ');
 plot.innerHTML=`<svg viewBox="0 0 60 46" aria-hidden="true"><defs><linearGradient id="rss-ink" x2="0" y2="1"><stop stop-color="#777dff" stop-opacity=".43"/><stop offset="1" stop-color="#929fff" stop-opacity="0"/></linearGradient></defs>
 <path d="${path}V46H1Z" fill="url(#rss-ink)"/><path d="${path}" fill="none" stroke="#5368ea" stroke-width="1.7" stroke-linecap="round"/><circle cx="56" cy="${xy.at(-1)[1]}" r="2.8" fill="#435afb" stroke="white" stroke-width="1"/></svg>`
}
