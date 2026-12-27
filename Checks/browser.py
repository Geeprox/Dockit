"""Exercise the Web preview and simulated native messages using Playwright.

Pass a local URL to check a bundled HTML file served over the loopback interface.
Without arguments this starts a temporary local server for Web/.
Set DOCKIT_BROWSER=webkit to exercise WebKit instead of Chromium.
"""
import contextlib
import functools
import http.server
import os
from pathlib import Path
import shutil
import sys
import threading
from playwright.sync_api import sync_playwright, expect


class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


@contextlib.contextmanager
def serve():
    if len(sys.argv) > 1:
        yield sys.argv[1]
        return
    directory = Path(__file__).resolve().parents[1] / 'Web'
    handler = functools.partial(Handler, directory=str(directory))
    with http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            yield f'http://127.0.0.1:{server.server_port}/'
        finally:
            server.shutdown()


errors = []


def launch_browser(playwright):
    engine = os.environ.get("DOCKIT_BROWSER", "chromium")
    if engine == "webkit":
        return playwright.webkit.launch()
    if engine == "chromium":
        return playwright.chromium.launch(executable_path=shutil.which('chromium'))
    raise ValueError("Expected DOCKIT_BROWSER to be chromium or webkit")


def new_page(browser, url, mock=False):
    page = browser.new_page(viewport={'width': 1440, 'height': 900}, reduced_motion='reduce')
    page.set_default_timeout(6400 if browser.browser_type.name == 'webkit' else 3600)
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.on('console', lambda e: errors.append(e.text) if e.type == 'error' else None)
    page.on('request', lambda r: errors.append('unexpected request ' + r.url[:80])
            if r.url.startswith('http') and not r.url.startswith(url) else None)
    if mock:
        page.add_init_script('''window.outputs=[];
           window.webkit={messageHandlers:{dockit:{postMessage:m=>outputs.push(m)}}}''')
    page.goto(url + ('#test' if not mock else ''))
    return page


def demo(page, url):
    find = page.locator
    press = page.keyboard.press
    def geometry():
        return page.evaluate("""() => [...document.querySelectorAll('#dock, #dock .item, #dock .tile')]
            .map(el=>{let r=el.getBoundingClientRect();return [r.x,r.y,r.width,r.height]})""")
    base=geometry()
    assert base[0][3]==98
    assert all(abs(a[1]-base[0][1]-13)<.01 and a[3]==72 for a in base[1:])
    assert base[1][0]-base[0][0]==13 and base[0][0]+base[0][2]-base[-1][0]-base[-1][2]==13
    for cell in ['.id-chrome','.id-codex .job-link[data-kind=running]','.id-clock','.id-weather']:
        find(cell).hover()
        page.wait_for_timeout(290)
        assert geometry()==base,cell
    page.mouse.move(10,60)
    expect(find('.id-codex .reading')).to_have_text('37%')
    assert find('.id-codex').bounding_box()['width']==202
    print('PASS stable 72 pt cards, 12 pt inner gutters and no magnification')
    expect(find('.hosting .jobs')).to_have_text('2')
    expect(find('.hosting')).not_to_contain_text('测试')
    find('#bar [data-action=open][data-arg=inbox]').click()
    expect(find('#review')).to_be_visible()
    expect(find('#swell canvas')).to_be_hidden()
    press('Escape')
    find('#bar [data-action=open][data-arg=inbox]').click()
    find('#review [data-action=snooze]').click()
    expect(find('#review .deferred-row')).to_have_count(1)
    find('#review [data-action=wake]').click()
    press('Escape')
    find('.brief-go').click()
    assert page.evaluate("state.handoff.app==='codex' && state.handoff.id==='test'")
    expect(find('#panel')).to_be_hidden()
    expect(find('#returnPoint button')).to_have_count(0)
    print('PASS review, defer, wake and direct handoff without a second surface')
    page.mouse.move(10, 70)
    for scene, source in [('rush', 'chrome'), ('focus', None), ('quiet', None), ('test', 'codex')]:
        page.goto(url + '#' + scene)
        expect(find('.hosting')).to_have_count(int(bool(source)))
        if source:
            expect(find('.hosting')).to_have_attribute('data-id', source)
        if scene == 'rush':
            expect(find('.flagged .brief-go')).to_contain_text('4m')
            find('.brief-go').click()
            expect(find('#panel')).to_be_hidden()
            page.mouse.move(10, 70)
            expect(find('.hosting')).to_have_attribute('data-id', 'codex')
    find('#bar [data-arg=demo]').click()
    find('#panel [data-action=heat]').click()
    expect(find('.id-chrome .load-strip svg')).to_have_count(1)
    page.keyboard.down('Alt')
    expect(find('.cpu-readout')).to_have_count(2)
    expect(find('.id-codex .reading')).to_be_visible()
    page.keyboard.up('Alt')
    expect(find('.cpu-readout')).to_have_count(0)
    find('.id-clock').click()
    find('#panel [data-arg=terra]').click()
    expect(find('.id-clock .instrument')).to_have_attribute('data-enamel', 'terra')
    press('Escape')
    find('.id-weather').focus()
    press('ArrowUp')
    press('ArrowRight')
    assert page.evaluate('hourIndex') == 1
    press('Escape')
    expect(find('#tip')).to_be_hidden()
    print('PASS deadlines, focus policy, CPU, enamel and hourly weather')
    find('.space-grip').click()
    expect(find('#panel[data-name=spaces]')).to_be_visible()
    press('ArrowDown')
    expect(find('#dock')).to_have_attribute('data-mode', 'dev')
    press('ArrowDown')
    expect(find('.space-meta strong')).to_contain_text('桌面 3')
    expect(find('.space-keys button').last).to_be_disabled()
    press('ArrowUp')
    press('ArrowUp')
    expect(find('#dock')).to_have_attribute('data-mode', 'all')
    find('.space-control').hover()
    page.mouse.wheel(0, 80)
    expect(find('#dock')).to_have_attribute('data-mode', 'dev')
    press('ArrowUp')
    press('Escape')
    for width in (320, 390, 719, 720, 860, 1024, 1098, 1440, 1920):
        page.set_viewport_size({'width': width, 'height': 810})
        # Wait for the layout pass that consumes the resize event, including
        # when WebKit coalesces multiple viewport changes on a slow display.
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r())))")
        assert page.evaluate('''[dock, ...document.querySelectorAll('.item,#peek,#bar')].every(el=>{
          const b=el.getBoundingClientRect();return !b.width||(b.left>=-1&&b.right<=innerWidth+1&&b.bottom<=innerHeight+1)
        })'''), width
        assert page.evaluate("""() => {
          const sizes=[...document.querySelectorAll('#dock .item, #dock .tile, #dock .tile>*:first-child')]
            .map(el=>el.getBoundingClientRect().height).filter(n=>n>0);
          return Math.max(...sizes)-Math.min(...sizes)<0.15
        }"""),width
    print('PASS desktop roller and responsive tray at 9 widths')


def simulated(page):
    find = page.locator
    def send(event, data):
        page.evaluate('([name,data])=>dockitReceive(name,data)', [event, data])
    send('ready', dict(prefs={'codex':True}, hasKey=True, model='fixture'))
    send('apps', dict(installed=['chrome', 'messages', 'idea', 'codex'],
                      art={}, apps=[], running=['chrome', 'codex']))
    overlay = dict(id='idea', presentation='overlay', name='IDE', value='构建', progress=74, overlayApp='idea')
    sample = dict(external=[overlay], hot=[], cpu=21, mem=65, top=[], codex=dict(tasks=[], remaining=37))
    send('sample', sample)
    expect(find('.id-idea progress')).to_have_attribute('value', '74')
    sample['external']=[]
    send('sample', sample)
    expect(find('.id-idea progress')).to_have_count(0)
    codex = dict(id='a', lane='now', label='Codex', title='等待确认', app='codex',
                 priority=2.95, actionable=True, kind='app.needsInput')
    chrome = dict(codex, id='b', lane='later', app='chrome', title='需要审核', label='Chrome',
                  priority=2.1, deadline=page.evaluate('Date.now()+240000'))
    def analyze(*events):
        send('analysis', dict(mode='all', queue=events))
    analyze(codex)
    go = find('.brief-go')
    go.hover()
    analyze(codex, chrome)
    expect(go).to_have_attribute('data-arg', 'a')
    page.mouse.move(10, 60)
    expect(go).to_have_attribute('data-arg', 'b')
    go.hover()
    send('invalidate', {'ids': ['b']})
    expect(go).to_be_disabled()
    page.mouse.move(10, 60)
    expect(go).to_have_attribute('data-arg', 'a')
    go.click()
    assert page.evaluate("outputs.filter(m=>m.action==='take').map(m=>m.id)") == ['a']
    page.mouse.move(10, 60)
    send('returnApp', {'name': 'IDE'})
    target=find('#dock #returnPoint button')
    expect(target).to_be_visible()
    target.click()
    assert page.evaluate("outputs.some(m=>m.action==='returnApp') && quickActions.hidden")
    # The return button now occupies the Dock itself. Leave to allow the next reflow.
    page.mouse.move(10, 60)
    analyze(dict(chrome, kind='tab.active'), dict(codex, kind='app.completed'))
    assert page.evaluate("state.queue.every(t=>t.lane==='quiet')")
    analyze(dict(chrome, actionable=False))
    expect(go).to_have_count(0)
    analyze(chrome)
    expect(find('.flagged .brief-go')).to_be_visible()
    find('.id-chrome').click(button='right')
    find('#fly [data-arg=inbox]').click()
    find('#review [data-action=snooze]').click()
    analyze(chrome)
    expect(find('#review .deferred-row')).to_have_count(1)
    assert page.evaluate('!firstNow()')
    page.keyboard.press('Escape')
    send('invalidate', {'ids':['b']})
    assert page.evaluate('state.snooze.length===0')
    sample['top'] = [dict(id='chrome', name='Chrome', cpu=110, mem=3.5)]
    send('sample', sample)
    send('option', dict(down=True))
    expect(find('.id-chrome .cpu-readout')).to_have_text('110%')
    sample['top'][0]['cpu'] = 96
    send('sample', sample)
    expect(find('.id-chrome .cpu-readout')).to_have_text('96%')
    send('option', dict(down=False))
    send('show', dict(name='spaces'))
    page.keyboard.press('ArrowLeft')
    assert page.evaluate("outputs.filter(m=>m.action==='space').map(m=>m.direction)") == [-1]
    expect(find('.space-keys button').last).to_be_disabled()
    send('spaceResult', dict(text='未检测到桌面切换'))
    expect(find('.space-meta')).to_contain_text('未检测到桌面切换')
    expect(find('.space-keys button').last).to_be_enabled()
    send('spaceResult',dict(access=False,text='需授权'))
    find('.access-link').click()
    assert page.evaluate("outputs.some(m=>m.action==='connect'&&m.service==='access')")
    page.keyboard.press('Escape')
    find('.space-grip').hover()
    page.mouse.wheel(0,70)
    expect(find('.space-keys button').last).to_be_disabled()
    assert page.evaluate("outputs.filter(m=>m.action==='space').map(m=>m.direction)") == [-1,1]
    send('spaceResult',dict(ok=True,direction=1,text='桌面已切换'))
    page.keyboard.press('Escape')
    print('PASS simulated native overlay, stable target, invalidation, return and Space feedback')
    page.mouse.move(10,60)
    send('cleared',{})
    watched=dict(id=42,title='PR <fix> & "Review"',active=False)
    links=dict(registered=True,access=True,tabs=[watched],idea=dict(id='x',phase='running',count=1))
    send('connections',links)
    expect(find('.id-idea .build-live')).to_be_visible()
    expect(find('.tab-count')).to_have_text('1')
    find('.tab-count').click()
    expect(find('.tab-row')).to_have_text(watched['title'])
    find('.tab-row').click()
    assert page.evaluate("outputs.find(m=>m.action==='openTab')")==dict(action='openTab',id=42,title=watched['title'])
    page.mouse.move(10,60)
    links['idea']['phase']='failed'
    send('connections',links)
    expect(find('.id-idea .failed')).to_be_visible()
    expect(find('.brief-go')).to_have_attribute('data-arg','local.idea.x')
    send('connections',dict(registered=True,access=True,tabs=[]))
    expect(find('.tab-count')).to_be_hidden()
    expect(find('.brief-go')).to_have_count(0)
    sample['codex'].update(tasks=[dict(id='wait',waiting=True,title='本机任务'),dict(id='run',waiting=False,title='本机任务')])
    send('sample',sample)
    expect(find('.brief-go')).to_have_attribute('data-arg','local.codex.wait')
    expect(find('.id-codex .jobs')).to_have_text('1')
    send('cleared',{})
    expect(find('.brief-go')).to_have_attribute('data-arg','local.codex.wait')
    analyze(codex)
    sample['codex']['tasks']=[]
    send('sample',sample)
    expect(find('.brief-go')).to_have_attribute('data-arg','a')
    send('cleared',{})
    expect(find('.brief-go')).to_have_count(0)
    for layout in ['all','dev','focus','design']:
        for split in [False,True]:
            assert page.evaluate("""([mode,split])=>{
              prefs.mode=mode;prefs.segmented=split;renderDock();
              const bounds=dock.getBoundingClientRect()
              return [...document.querySelectorAll('#dock .item, #dock .tile, #dock .tile>*:first-child')].every(el=>{
                const r=el.getBoundingClientRect()
                return !r.width||(Math.abs(r.height-72)<.1 && Math.abs(r.top-bounds.top-13)<.1)
              })
            }""",[layout,split]),(layout,split)
    print('PASS tab selection, IDE events, local Codex requests, independent AI opt-out, 4 modes and split trays')


def display_change(page):
    page.mouse.move(5, 5)
    page.set_viewport_size(dict(width=1920, height=640))
    page.evaluate("""()=>{
      dockitReceive('ready',{prefs:{motion:false,codex:true,layouts:{all:{visibility:{memo:true,due:true,warp:true}}}}});
      dockitReceive('sample',{hot:[],growth:[],external:[],codex:{tasks:[{id:'fixture'}],remaining:51}});
      const ids=Array.from({length:13},(_,i)=>'run.fixture'+i);
      dockitReceive('apps',{installed:['finder','chrome','idea','codex',...ids],running:ids,art:{},apps:ids.map(id=>({id,name:id,pinned:true}))})
    }""")
    for split in (False, True):
        page.evaluate("split=>{prefs.segmented=split;renderDock()}", split)
        counts = {}
        for width in (1920,1200,1440,1920,1680,1280,2560):
            page.set_viewport_size(dict(width=width, height=640))
            page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r())))")
            row = page.evaluate("""()=>{
              const shown=items.map(t=>t.id).filter(k=>k!=='more');
              const all=shown.concat(state.moreApps.map(p=>p.id));
              const box=dock.getBoundingClientRect();
              return {count:shown.length, more:state.moreApps.length, visible:shown,
                complete:all.sort().join()===visiblePlugins('all').map(p=>p.id).sort().join(),
                fits:box.left>=0&&box.right<=innerWidth&&items.every(t=>{
                   const b=t.el.getBoundingClientRect();
                   return b.height>=52&&Math.abs(b.height-zoom*72)<.15
                })}
            }""")
            assert row['fits'] and row['complete'], (width, split, row)
            assert {'finder','chrome','idea','codex','memo','due','warp'} <= set(row['visible'])
            assert counts.setdefault(width,row['count']) == row['count'], row
        assert counts[1200] < counts[1440] < counts[1920] < counts[2560]
        assert row['more'] == 0
    print('PASS 23 entries across simulated native display widths, with no lost or duplicate targets')


if __name__ == '__main__':
    with serve() as url, sync_playwright() as playwright:
        browser = launch_browser(playwright)
        try:
            demo(new_page(browser, url), url)
            simulated(new_page(browser, url, True))
            display_change(new_page(browser, url, True))
        finally:
            browser.close()
            if errors:
                print(errors)
        assert not errors, errors
        print('PASS no JavaScript or console errors and no unexpected network requests')
