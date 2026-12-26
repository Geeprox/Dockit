"""Test the packaged popup with a synthetic Chrome runtime, without a browser profile."""
from pathlib import Path
from browser import launch_browser
from playwright.sync_api import expect, sync_playwright

root = Path(__file__).resolve().parents[1]/'Extensions/Chrome'
base = 'http://127.0.0.1:17967/'
assets = {base+name:root/name for name in ('popup.html','popup.css','popup.js')}
with sync_playwright() as pw:
    b=launch_browser(pw)
    p=b.new_page(viewport={'width':332,'height':530}, reduced_motion='reduce')
    errors=[]
    def serve(route):
        name = route.request.url
        if name in assets:
            return route.fulfill(path=assets[name])
        errors.append(name)
        route.abort()
    p.route('**/*',serve)
    p.on('pageerror',lambda e:errors.append(str(e)))
    p.add_init_script("""
    const events=window.events=[], model=window.model={
      allow:false,automatic:false,reachable:false,count:0,total:0,domain:'example.test',id:33
    };
    const ask=async (key,permission)=>{
      events.push({key,permission,active:navigator.userActivation?.isActive});
      if(!model.allow)return false;
      model.automatic=key==='grant';model.reachable=model.automatic;model.count=model.automatic?13:0;
      model.total=model.count;return true
    };
    Object.assign(window.chrome??(window.chrome={}),{
      permissions:{request:p=>ask('grant',p),remove:p=>ask('remove',p)},
      runtime:{sendMessage:async ({op,id,domain})=>{
        events.push({op,id,domain});
        if(op==='exclude')model.skipped=!model.skipped;
        if(op==='manual')model.selected=!model.selected;
        return {...model}
      }}
    })""")
    p.goto(base+'popup.html')
    find=p.locator
    expect(find('#access')).to_have_attribute('aria-checked','false')
    assert p.evaluate("events.every(e=>!e.key)")
    find('#manual').click()
    expect(find('#manual')).to_have_text('移除此标签')
    find('#manual').click()
    find('#access').click()
    expect(find('#message')).to_contain_text('未允许')
    expect(find('#manual')).to_be_visible()
    p.evaluate("model.allow=true")
    find('#access').click()
    expect(find('#access')).to_have_attribute('aria-checked','true')
    expect(find('#manual')).to_be_hidden()
    expect(find('#status')).to_contain_text('13 个标签已连接')
    find('#site').click()
    expect(find('#option')).to_have_text('恢复此网站')
    expect(find('#message')).to_contain_text('不会发给')
    find('#site').click()
    expect(find('#option')).to_have_text('排除此网站')
    find('#access').click()
    expect(find('#access')).to_have_attribute('aria-checked','false')
    expect(find('#manual')).to_be_visible()
    assert p.evaluate("events.filter(e=>e.key).map(e=>e.key).join(',')==='grant,grant,remove'")
    assert p.evaluate("events.filter(e=>e.key).every(e=>e.active!==false&&JSON.stringify(e.permission)===JSON.stringify({permissions:['tabs']}))")
    assert p.evaluate("events.filter(e=>e.op==='exclude'||e.op==='manual').every(e=>e.domain==='example.test'&&e.id===33)")
    assert p.evaluate("document.body.scrollWidth<=332")
    assert errors==[],errors
    print('PASS popup actions, direct user gestures, denial, manual selection, site exception, revoke and no network')
    p.close()
    b.close()
