'use strict';
// This rehearsal is local-only. It reuses the production controls and never
// requests power data, file access or an API key.
let signalDemo=null;
const acts={
 stable:['内存平稳','Chrome 正常运行','短暂尖峰回落后，保留原图标。'],
 rise:['持续增长','按住 ⌥ 查看当前内存','10 分钟增加 1.5 GB。点曲线打开活动监视器。'],
 settle:['恢复','内存已回落','读数收起，常用图标回到原位。'],
 active:['运行','Codex 正在处理 3 个任务','点运行数字，直接回到对应的会话。'],
 ask:['待答','一个任务停下来等你','另两个继续运行。点待答数字，直达问题。'],
 done:['完成','一份结果可以看了','点完成数字直达会话，成功打开后减一。'],
 read:['阅读','阅读　4 W · 18% · 约 2 小时','约 4 W，还能用 2 小时。此时不占用 Dock。'],
 build:['构建','构建　22 W · 18% · 约 26 分钟','持续约 22 W，预计还能用 26 分钟。'],
 urgent:['告急','剩余 6% · 建议立即接电','仅剩约 8 分钟。点电池模拟接上电源。'],
 plug:['接电','已连接电源','短暂确认接电，随后自动收起。']
};
const sections={memory:['内存',['stable','rise','settle']],tasks:['Codex',['active','ask','done']],battery:['电量',['read','build','urgent','plug']]};
function stopSamples(){
 if(!signalDemo)return;
 clearTimeout(signalDemo.intro);clearTimeout(signalDemo.timer);signalDemo.timer=0;
 const b=$('#sample-play');
 if(b){b.innerHTML=icon('play',14);b.setAttribute('aria-label','连续播放')}
}
function closeSamples(redraw=true){
 if(!signalDemo)return;
 stopSamples();clearTimeout(signals.charging);
 const old=signalDemo;signalDemo=null;
 $('#samples')?.remove();
 signals.growth=[];signals.power=null;signals.seen.clear();signals.last={};
 Object.assign(state,old.state);prefs=old.prefs;desk.ticket=old.ticket;
 if(redraw){renderDock(true);menubar()}
}
function openSamples(id='rise'){
 if(native)return;
 closeStory(false);closePanel();if(state.review)foldReview(true);
 if(!signalDemo){
  const fields=['queue','snooze','dismissed','codex','running','overlays','idea','tabs','connection','automatic','focusUntil','hot','simHot'];
  signalDemo={prefs,ticket:desk.ticket,state:Object.fromEntries(fields.map(k=>[k,state[k]]))};
  prefs=restoreSettings({finish:prefs.finish,motion:prefs.motion,size:prefs.size});
  for(const p of plugins.values())arrangement().visibility[p.id]=['finder','chrome','idea','codex','clock','trash'].includes(p.id);
  desk.ticket=null;
  Object.assign(state,{tabs:[],queue:[],automatic:true,hot:[],simHot:false,idea:null,focusUntil:0,overlays:[],
   running:['finder','idea','chrome','codex'],dismissed:new Set(),snooze:[]});
  document.body.insertAdjacentHTML('beforeend',`<section id="samples" class="demo-bar" aria-label="动态状态演示">
   <header><strong>Dockit</strong><span>模拟数据</span></header>
   <nav>${Object.entries(sections).map(([k,[name,list]])=>`<button data-action="sampleGroup" data-arg="${k}">${name}</button>`).join('')}</nav>
   <footer></footer>
   <div id="sample-summary" class="sample-summary" role="status"></div>
   <div class="sample-actions"><button id="sample-play" data-action="samplePlay" aria-label="连续播放">${icon('play',14)}</button><button data-action="closeSamples" aria-label="退出状态演示">${icon('x',14)}</button></div>
  </section>`)
 }
 nextSample(id)
}
function sampleTasks(id){
 const tasks=['校准时钟指针','确认测试范围','构建通用安装包'].map((title,n)=>({id:'s'+n,title,turn:'1'}));
 let completed=[];
 if(id!=='active')tasks[1].waiting=true;
 if(id!=='ask'&&id!=='active')completed=[tasks.pop()];
 if(!sections.tasks[1].includes(id))tasks.push({id:'s3',turn:'1',title:'接入内存监测'});
 return {...demoCodex(),tasks,completed}
}
function sampleResult(text){
 const node=$('#sample-summary');
 if(!node)return;
 node.textContent=text;
 if(!reduce())node.animate([{opacity:.25},{opacity:1}],{duration:180})
}
function nextSample(id,playing=false){
 if(!signalDemo||!acts[id])return;
 if(!playing)stopSamples();
 const box=$('#samples'), [group,[,choices]]=Object.entries(sections).find(([,v])=>v[1].includes(id));
 const sub=box.querySelector('footer');
 if(signalDemo.group!==group){
  for(const b of box.querySelectorAll('nav button'))b.setAttribute('aria-pressed',b.dataset.arg===group);
  sub.innerHTML=choices.map(k=>`<button data-action="sampleStep" data-arg="${k}" aria-description="${esc(acts[k][2])}">${acts[k][0]}</button>`).join('')
 }
 for(const b of sub.children)b.setAttribute('aria-pressed',b.dataset.arg===id);
 const sameGroup=signalDemo.group===group;
 signalDemo.group=group;signalDemo.id=id;
 sampleResult(acts[id][1]);
 const row={id:'chrome',series:[2.02,2.05,2.12,2.27,2.30,2.5,2.52,2.69,2.82,3.18,3.42],delta:1.4,current:3.56,minutes:10};
 const battery={build:{level:'reserve',percent:18,minutes:26,watts:22},urgent:{level:'critical',percent:6,minutes:8,watts:24},plug:{level:'ac',percent:6}};
 signals.seen.clear();signals.last={};
 state.codex=sampleTasks(id);
 state.idea=id==='build'?{phase:'running',count:1}:null;
 signals.growth=id==='rise'?[row]:[];
 signals.power=battery[id]||null;
 clearTimeout(signals.charging);
 if(id==='plug')signals.charging=setTimeout(()=>{
  if(signalDemo?.id==='plug'){signals.power=null;syncStatus()}
 },3050);
 if(sameGroup&&group==='tasks')syncWork();
 else if(sameGroup&&group==='battery'&&signalSignature()===signals.shown){
  refreshItem('idea');syncStatus();syncWork()
 }else renderDock(true)
}
function playSamples(){
 if(!signalDemo)return;
 clearTimeout(signalDemo.intro);
 if(signalDemo.timer){stopSamples();return}
 const stages=Object.keys(acts);let n=0;
 const b=$('#sample-play');
 b.innerHTML='<svg width="14" height="14" viewBox="0 0 16 16" fill="currentColor"><rect x="3" y="2" width="3.4" height="12" rx="1.5"/><rect x="9.6" y="2" width="3.4" height="12" rx="1.5"/></svg>';b.setAttribute('aria-label','暂停');
 function advance(){
  if(!signalDemo)return;
  if(n===stages.length||!canReflow()){stopSamples();return}
  nextSample(stages[n++],true);
  signalDemo.timer=setTimeout(advance,2920)
 }
 advance()
}
