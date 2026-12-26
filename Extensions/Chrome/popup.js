'use strict';
const el=id=>document.getElementById(id);
const access=el('access');
const permission={permissions:['tabs']};
let state=null,version=0;
async function refresh(op='read',override=''){
 const request=++version;
 try{
  const next=await chrome.runtime.sendMessage({op,id:state?.id,domain:state?.domain});
  if(version!==request)return;
  if(!next||next.error)throw new Error();
  state=next;
  access.disabled=false;
  access.setAttribute('aria-checked',String(state.automatic));
  el('status').dataset.live=String(state.reachable);
  const active=state.automatic||state.selected||state.count;
  el('status').textContent=state.reachable?(state.total>state.count?state.count+' / '+state.total:state.count)+' 个标签已连接':active?'等待本机连接':'仅手选';
  el('site').hidden=!state.automatic||!state.domain;
  el('host').textContent=state.domain;
  el('option').textContent=state.skipped?'恢复此网站':'排除此网站';
  el('manual').hidden=state.automatic||!state.domain||state.blocked&&!state.selected;
  el('manual').textContent=state.selected?'移除此标签':'只连接当前标签';
  el('message').textContent=override||state.message||(state.skipped?'这个网站的标签不会发给 Dockit。':
   !state.domain?'此标签不参与判断。':state.blocked?'页面正在加载或已被过滤。':
   active&&!state.reachable?'请在 Mac 的「应用连接」中配置 Chrome，然后重新加载扩展。':'')
 }catch{el('message').textContent='请重新打开扩展，检查本机连接。';access.disabled=false}
}
access.addEventListener('click',async()=>{
 if(!state)return;
 access.disabled=true;
 const enable=!state.automatic;
 try{
  // Invoke directly inside this click to satisfy Chrome's user-gesture rule.
  const granted=enable?await chrome.permissions.request(permission):await chrome.permissions.remove(permission);
  await refresh('refresh',granted?'':enable?'未允许自动发现，仍可手选标签。':'权限未更改，请检查扩展设置。');
  if(granted&&enable)setTimeout(()=>refresh(),460)
 }catch{await refresh('read','未能更改权限，请检查浏览器设置。')}
});
el('site').addEventListener('click',()=>refresh('exclude'));
el('manual').addEventListener('click',()=>refresh('manual'));
refresh().then(()=>{if(state?.automatic&&!state.reachable)setTimeout(()=>refresh(),600)});
