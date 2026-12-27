"""Exercise handoff decisions with synthetic event metadata and no API key."""
from pathlib import Path
from playwright.sync_api import expect, sync_playwright
from browser import errors, launch_browser, new_page, serve

THREAD = '019ac127-16d3-7915-89cb-111111111111'
TITLE = 'Review needed · Synthetic project'
TOKEN = 'E04D9C34-9940-46EC-A765-A6A4908E34A1'
CONNECTION = 'FE3460BB-C49F-4FC9-9B5D-30E5D807D3CE'

def handoffs(page):
    find, js = page.locator, page.evaluate
    send = lambda name, data: js('([key,data])=>dockitReceive(key,data)', [name,data])
    def moment(phase, front='idea', epoch=1):
        send('rhythm',dict(phase=phase,front=front,epoch=epoch))
    def chrome(tabs, **kw):
        send('connections',dict(registered=True, connected=True, modern=True, automatic=True,
             tabs=tabs, total=len(tabs), connection=CONNECTION, **kw))
    def sample(wait=True):
        tasks = [dict(id=THREAD, waiting=True, title='Local task label')] if wait else []
        send('sample',dict(cpu=8,mem=35,top=[],hot=[],external=[],codex=dict(tasks=tasks,remaining=54)))
    def analysis(*events):
        send('analysis', dict(mode='all',queue=events,pending=0,requestMs=120))
    def buttons():
        return js("Array.from(document.querySelectorAll('#dock .brief-go'),b=>b.dataset.arg)")
    def geom():
        return js("""() => [...document.querySelectorAll('#dock,#dock .item')].map(el=>{
        const r=el.getBoundingClientRect();return [r.x,r.y,r.width,r.height]})""")
    def release():
        page.mouse.move(9,9)
        page.wait_for_timeout(155)

    tab_id = f'tab-11.{CONNECTION}.{TOKEN}'
    tab = dict(id=11, title=TITLE, token=TOKEN, active=False)
    event = dict(id=tab_id,app='chrome',label='Chrome',title=TITLE,kind='tab',timing='change',
                 lane='now',priority=2.2,actionable=True,tabID=11,reason='Review requested')
    task = dict(id='local.codex.'+THREAD,app='codex',label='App',title='Codex',kind='app.needsInput',
                timing='pause',lane='now',priority=2.9,actionable=True,reason='Input required')
    build = dict(id='local.idea.B',app='idea',label='App',title='IDE',kind='app.failed',
                 timing='immediate',lane='now',priority=2.85,actionable=True,reason='Build failed')
    send('ready', dict(prefs=dict(codex=True,motion=False),model='gpt-6-luna',hasKey=True))
    apps = ['finder','idea','chrome','codex']
    send('apps',dict(apps=[],art={},running=apps,installed=apps))
    moment('engaged')
    chrome([tab])
    sample(False)
    expect(find('.tab-count')).to_be_hidden()
    assert not js("outputs.some(m=>m.action==='prefs'||m.action==='analyze')")
    send('show',dict(name='ai'))
    expect(find('[data-arg=aiTabs]')).to_have_attribute('aria-checked','false')
    expect(find('[data-arg=aiApps]')).to_have_attribute('aria-checked','false')
    find('[data-action=smartStart]').click()
    assert js("prefs.ai&&prefs.aiApps&&prefs.aiTabs&&!prefs.notifications&&!prefs.signals&&!prefs.auto")
    assert TITLE not in js('JSON.stringify(outputs)')
    page.keyboard.press('Escape')
    release()
    # The empty account only needs the app icon and an inset rail. Starting
    # a task adds its controls once; subsequent priority changes must not move them.
    idle=geom()
    assert find('.id-codex').bounding_box()['width']==90
    sample()
    base=geom()
    assert base[0][2]-idle[0][2]==112
    assert find('.id-codex').bounding_box()['width']==202
    assert not buttons() and js("state.queue[0].hold.includes('优先级')")
    analysis(event,task)
    assert js("state.queue.length===2&&rowsFor('later').length===2&&state.queue[0].label.endsWith('Local task label')")
    assert not buttons()
    moment('working')
    assert not buttons()
    moment('pause')
    assert buttons()==[task['id']] and base==geom()
    moment('engaged')
    assert buttons()==[task['id']]
    assert js("quotaGlance(state.codex).split('Local task label').length===2")
    moment('switching','codex',2)
    assert not buttons()
    moment('transition','codex',2)
    assert buttons()==[event['id']] and base==geom()
    assert js("rowsFor('later')[0].hold.includes('这个应用')")
    assert not js("outputs.some(m=>['analyze','take','launch','openTab'].includes(m.action))")
    print('PASS independent opt-in, source deduplication, stable placement, typing, pause, same app and app switch')
    find('.brief-go').click()
    receipt=js("outputs.find(m=>m.action==='take')")
    assert receipt['id']==event['id'] and receipt['nonce'] and 'title' not in receipt
    release()
    send('takeResult',dict(nonce='old',ok=True))
    assert buttons()
    send('takeResult',dict(nonce=receipt['nonce'],ok=False))
    assert buttons()
    find('.brief-go').click()
    receipt=js("outputs.filter(m=>m.action==='take').at(-1)")
    release()
    send('takeResult',dict(nonce=receipt['nonce'],ok=True))
    assert not buttons()
    analysis(event,task)
    assert not buttons() and js("state.queue.length===1")
    sample(False)
    analysis(task)
    assert not js("state.queue.length")
    assert geom()==idle
    print('PASS successful receipt required, stale receipt ignored, no repeat nudge and no resurrection of a finished task')

    moment('pause','finder',3)
    chrome([tab],idea=dict(id='B',phase='failed',count=1,started=0))
    assert not buttons()
    analysis(dict(build,lane='later',timing='inbox',actionable=False))
    assert js("state.queue.length===1&&state.queue[0].title==='构建失败'") and not buttons()
    analysis(build)
    assert buttons()==[build['id']]
    moment('away','finder',3)
    assert not buttons()
    moment('engaged','finder',3)
    assert not buttons()
    moment('working','finder',3)
    assert buttons()==[build['id']]
    chrome([tab],idea=dict(id='B',phase='succeeded',count=1,started=0))
    assert not buttons() and not js("state.queue.length")
    sample()
    assert not buttons()
    send('aiError',dict(text='Unavailable',manual=False))
    assert buttons()==[task['id']] and js("document.getElementById('toast').hidden")
    sample(False)
    assert not buttons()
    print('PASS model timing on a verified IDE failure, away hold and verified local fallback on transport failure')

    moment('pause','finder',4)
    js("prefs.mode='focus';renderDock()")
    near=dict(event, id='widget-near',timing='immediate',kind='notification',
              app='chrome',deadline=js('Date.now()+180000'))
    analysis(near)
    assert not buttons()
    js("routeNotices(Date.now()+62000)")
    assert js("firstNow()?.id==='widget-near'")
    analysis(dict(near,deadline=js('Date.now()+119000'),actionable=False,lane='later',timing='inbox'))
    assert not buttons()
    analysis(dict(near,deadline=js('Date.now()+119000')))
    assert buttons()==['widget-near']
    moment('away','finder',4)
    assert not buttons()
    js("prefs.mode='all';renderDock()")
    moment('pause','finder',5)
    analysis()
    print('PASS only a near structured actionable deadline can interrupt focus, never while away')

    send('show',dict(name='tabs'))
    btn=find('.tab-row')
    btn.hover()
    chrome([dict(tab,token='new-token')])
    expect(btn).to_be_disabled()
    assert TITLE not in find('#panel').inner_html()
    release()
    expect(btn).to_be_enabled()
    btn.click()
    direct=js("outputs.find(m=>m.action==='openTab')")
    assert direct==dict(action='openTab',title=TITLE,id=11,connection=CONNECTION,token='new-token')
    release()
    send('show',dict(name='tabs'))
    find('[data-action=pinTab]').click()
    release()
    assert js("desk.ticket.token==='new-token'")
    chrome([tab])
    assert js("desk.ticket.expired&&desk.ticket.name==='原标签页'")
    send('show',dict(name='ticket'))
    assert js("!document.querySelector('.db-now strong').textContent.includes('Synthetic')")
    page.keyboard.press('Escape')
    release()
    analysis(dict(event,timing='immediate'))
    send('show',dict(name='inbox'))
    row=find('#review article')
    row.hover()
    send('invalidate',dict(ids=[tab_id]))
    expect(row.locator('[data-action=take]')).to_be_disabled()
    assert TITLE not in find('#review').inner_html()
    page.keyboard.press('Escape')
    release()
    expect(find('.brief-go')).to_have_count(0)
    print('PASS same-title navigation guards in picker and return ticket, stable revoked review and exact tab token')

    chrome([dict(id=i,token=str(i),title=f'Window {i}',active=False) for i in range(256)])
    send('show',dict(name='connections'))
    find('[data-arg=chrome][data-action=service]').click()
    expect(find('#panel .tab-row')).to_have_count(0)
    find('#panel [data-action=tabs]').click()
    expect(find('.tab-row')).to_have_count(256)
    find('#tab-filter').fill('Window 255')
    find('#tab-filter').press('Enter')
    assert js("outputs.filter(m=>m.action==='openTab').at(-1).id===255")
    assert not js("outputs.some(m=>m.action==='prefs'&&JSON.stringify(m).includes('Window 255'))")
    print('PASS quiet auto discovery, 256 tabs excluded from setup UI and direct keyboard jump')

def preview(p,url):
    p.goto(url+'#attention')
    find=p.locator
    expect(find('#story')).to_be_visible()
    expect(find('#dock .brief-go')).to_have_count(0)
    expect(find('.tab-count')).to_be_hidden()
    assert p.evaluate("['memo','due','warp','ticket','shelf'].every(id=>!nodeFor(id))")
    before=find('#dock').bounding_box()
    for phase,app in [('pause','codex'),('change','chrome'),('focus',None),('engaged',None)]:
        find(f'[data-action=scene][data-arg={phase}]').click()
        if app:
            expect(find('.id-'+app+' .brief-go')).to_be_visible()
        else:
            expect(find('#dock .brief-go')).to_have_count(0)
        assert find('#dock').bounding_box()==before,phase
    find('[data-action=scene][data-arg=change]').click()
    find('.brief-go').click()
    expect(find('#sample-summary')).to_contain_text('Chrome · Dockit #48')
    expect(find('#panel')).to_be_hidden()
    go_back=find('#dock #returnPoint button')
    expect(go_back).to_have_accessible_name('回到 Codex')
    assert go_back.bounding_box()['y']==find('.id-chrome').bounding_box()['y']
    go_back.click()
    expect(find('#sample-summary')).to_contain_text('已回到 Codex')
    expect(find('#returnPoint')).to_be_hidden()
    expect(find('#toast')).to_be_hidden()
    p.keyboard.press('Escape')
    find('[data-action=closeStory]').click()
    expect(find('#story')).to_have_count(0)
    for w,h in [(320,600),(430,360),(680,530),(1280,720)]:
        p.set_viewport_size(dict(width=w,height=h))
        p.evaluate("startStory()")
        bounds=find('#story').bounding_box()
        assert bounds['x']>=0 and bounds['width']<=w and bounds['y']+bounds['height']<find('#dock').bounding_box()['y']
        p.evaluate("closeStory()")
    print('PASS local four-moment replay, stable tray, simulated handoff and responsive demo controls')

if __name__=='__main__':
    with serve() as url,sync_playwright() as pw:
        b=launch_browser(pw)
        p=new_page(b,url,True)
        handoffs(p)
        p.close()
        p=new_page(b,url)
        preview(p,url)
        p.close()
        b.close()
        assert not errors,errors[:6]
        print('PASS no console errors or unexpected network requests')
