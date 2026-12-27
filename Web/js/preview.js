'use strict';
// Only for the standalone file. The four snapshots reuse the production
// routing logic. This page never samples the machine or submits an API call.
const scenes={
 engaged:['输入中','idea','正在 IntelliJ IDEA 写代码','两个请求都可以等。先把这行写完。'],
 pause:['停下来','codex','已停下输入 6 秒','Codex 在等授权。点待答，回到那条任务。'],
 change:['切应用','chrome','已切到 Codex','Chrome 里有一项审核。点铃铛，直达原标签。'],
 focus:['专注','moon','进入专注模式','没有临近的截止时间。两个请求都留在「稍后」。']
};
let rehearsal=null;
function stopStory(){
 if(!rehearsal)return;
 clearTimeout(rehearsal.timer);
 rehearsal.timer=null;
 const b=$('#story [data-action=playStory]');
 if(b){b.setAttribute('aria-label','按顺序播放');b.innerHTML=icon('play',15)}
}
function closeStory(redraw=true){
 if(!rehearsal)return;
 stopStory();
 $('#story')?.remove();
 const before=rehearsal;
 rehearsal=null;arrivals.clear();
 Object.assign(rhythm,before.rhythm);prefs=before.prefs;
 Object.assign(state,before.state);
 desk.ticket=before.ticket;mutedPeek='';
 if(redraw){closePanel();hideTip();renderDock();menubar()}
}
function startStory(){
 if(native)return;
 if(state.review)foldReview(true);
 closePanel();closeFly();clearReturn();
 if(!rehearsal){
  const fields=['handoff','queue','snooze','dismissed','codex','tabs','connection','automatic','running','focusUntil','overlays','idea','peek','tabTotal'];
  rehearsal={prefs, ticket:desk.ticket,rhythm:{...rhythm},
   state:Object.fromEntries(fields.map(k=>[k,state[k]]))};
  prefs=restoreSettings({finish:prefs.finish,motion:prefs.motion,size:prefs.size,peek:true});
  // Freeze just the sample layout across the four examples so the change in
  // delivery, rather than a change of theme, can be observed.
  for(const mode of ['all','focus']){
   for(const p of plugins.values()){
    arrangement(mode).visibility[p.id]=['finder','chrome','idea','codex','clock','trash'].includes(p.id)
   }
  }
  const tabs=Object.entries(scenes).map(([k,v])=>`<button data-action="scene" data-arg="${k}" aria-pressed="false">${v[0]}</button>`).join('');
  $('main').insertAdjacentHTML('afterbegin',`<section id="story" aria-label="工作状态演示">
   <header><span>智能接手 · 示例</span><div></div>
     <button data-action="playStory" aria-label="按顺序播放">${icon('play',15)}</button>
     <button data-action="closeStory" aria-label="结束演示">${icon('x',14)}</button>
   </header>
   <div class="story-copy" aria-live="polite"></div>
   <nav aria-label="模拟工作状态"><i></i>${tabs}</nav>
  </section>`)
 }
 showScene('engaged')
}
function showScene(id,playing=false){
 if(!rehearsal||!scenes[id])return;
 if(!playing)stopStory();
 if(state.review)foldReview(true);
 closePanel();clearReturn();mutedPeek='';hideTip();
 const story=$('#story'),index=Object.keys(scenes).indexOf(id);
 const [,app,title,why]=scenes[id];
 rehearsal.id=id;
 story.style.setProperty('--scene',String(index));
 for(const b of story.querySelectorAll('[data-action=scene]'))b.setAttribute('aria-pressed',String(b.dataset.arg===id));
 const copy=story.querySelector('.story-copy');
 copy.innerHTML=`<span class="story-icon">${app==='moon'?icon('moon',24):art(app)}</span><span><strong>${title}</strong><p>${why}</p></span>`;
 if(!reduce())copy.animate([{opacity:.48,translate:'0 3px'},{opacity:1,translate:'0 0'}],{duration:260,easing:'ease-out'});
 state.running=['finder','idea','chrome','codex'];
 state.automatic=true;
 state.connection='preview';
 state.tabs=[{id:5,title:'Review requested · Dockit #48',active:false},{id:8,title:'SwiftUI · Apple Developer',active:false}];
 state.tabTotal=2;
 state.codex=demoCodex();
 state.codex.tasks.push({id:'demo-check',waiting:true,title:'运行集成测试'});
 state.overlays=[];state.idea=null;
 state.focusUntil=0;state.dismissed=new Set();state.snooze=[];
 prefs.mode='all';
 const list=demoQueue();
 const codex={...list[0],label:'Codex · Dockit',timing:'pause',taskID:'demo-check',title:'运行集成测试',reason:'Codex 需要你确认测试权限，当前步骤已暂停。',target:'Codex · 运行集成测试'};
 const chrome={...list[2],id:'tab-5',kind:'tab',tabID:5,lane:'now',timing:'change',priority:2.3,actionable:true,
  title:state.tabs[0].title,reason:'有人请求审核这次改动，可以等手头的开发工作告一段落。',target:'Chrome · Dockit #48'};
 const docs={...list[4],id:'tab-8',app:'chrome',kind:'tab',title:state.tabs[1].title,timing:'inbox'};
 state.queue=[codex,chrome,docs];
 // Recreate the same initial arrivals for random-access playback.
 arrivals.clear();
 Object.assign(rhythm,{phase:'engaged',front:'idea',epoch:0});
 routeNotices();
 if(id==='focus')prefs.mode='focus';
 Object.assign(rhythm,{phase:id==='engaged'?'engaged':id==='change'?'transition':'pause',
    front:id==='change'?'codex':'idea',epoch:index>=2?1:0});
 renderDock(true);menubar()
}
function playStory(){
 if(!rehearsal)return;
 if(rehearsal.timer){stopStory();return}
 const b=$('#story [data-action=playStory]');
 b.setAttribute('aria-label','暂停播放');
 b.innerHTML='<svg width="15" height="15" viewBox="0 0 16 16" fill="currentColor"><rect x="3" y="2" width="3.5" height="12" rx="1.4"/><rect x="9.5" y="2" width="3.5" height="12" rx="1.4"/></svg>';
 const list=Object.keys(scenes);
 function play(i){
  showScene(list[i],true);
  rehearsal.timer=setTimeout(()=>{
   if(!rehearsal||state.review||state.open||state.fly||!canReflow()||i===list.length-1){stopStory();return}
   play(i+1)
  },3900)
 }
 play(0)
}
