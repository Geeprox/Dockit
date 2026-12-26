"""Exercise the Web preview and simulated native messages using Playwright + Chromium.

Pass a local URL to check a bundled HTML file served over the loopback interface.
Without arguments this starts a temporary local server for Web/.
"""
import contextlib
import functools
import http.server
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


def new_page(browser, url, mock=False):
    page = browser.new_page(viewport={'width': 1440, 'height': 900}, reduced_motion='reduce')
    page.set_default_timeout(3600)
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
    expect(find('.id-codex .reading')).to_have_text('37%')
    expect(find('.hosting .jobs')).to_have_text('2')
    expect(find('.hosting')).not_to_contain_text('测试')
    find('.brief-copy').click()
    expect(find('#review')).to_be_visible()
    expect(find('#swell canvas')).to_be_hidden()
    press('Escape')
    find('.brief-copy').click()
    find('#review [data-action=snooze]').click()
    expect(find('#review .deferred-row')).to_have_count(1)
    find('#review [data-action=wake]').click()
    press('Escape')
    find('.brief-go').click()
    expect(find('#panel[data-name=handoff]')).to_be_visible()
    find('#panel [data-action=returnApp]').click()
    expect(find('#panel')).to_be_hidden()
    print('PASS review, defer, wake, handoff and return')
    page.mouse.move(10, 70)
    for scene, source in [('rush', 'chrome'), ('focus', None), ('quiet', None), ('test', 'codex')]:
        page.goto(url + '#' + scene)
        expect(find('.hosting')).to_have_count(int(bool(source)))
        if source:
            expect(find('.hosting')).to_have_attribute('data-id', source)
        if scene == 'rush':
            expect(find('.brief-copy')).to_contain_text('4m')
            find('.brief-go').click()
            press('Escape')
            page.mouse.move(10, 70)
            expect(find('.hosting')).to_have_attribute('data-id', 'codex')
    find('#bar [data-arg=demo]').click()
    find('#panel [data-action=heat]').click()
    expect(find('.id-chrome .load-strip svg')).to_have_count(1)
    page.keyboard.down('Alt')
    expect(find('.cpu-readout')).to_have_count(3)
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
        page.wait_for_timeout(90)
        assert page.evaluate('''[dock, ...document.querySelectorAll('.item,#peek,#bar')].every(el=>{
          const b=el.getBoundingClientRect();return !b.width||(b.left>=-1&&b.right<=innerWidth+1&&b.bottom<=innerHeight+1)
        })'''), width
    print('PASS desktop roller and responsive tray at 9 widths')


def simulated(page):
    find = page.locator
    def send(event, data):
        page.evaluate('([name,data])=>dockitReceive(name,data)', [event, data])
    send('ready', dict(prefs={}, hasKey=True, model='fixture'))
    send('apps', dict(installed=['chrome', 'messages', 'idea', 'codex'],
                      art={}, apps=[], running=['chrome', 'codex']))
    overlay = dict(id='idea', presentation='overlay', name='IDE', value='构建', progress=74, overlayApp='idea')
    sample = dict(external=[overlay], hot=[], cpu=21, mem=65, top=[], codex=dict(tasks=[], remaining=37))
    send('sample', sample)
    expect(find('.id-idea progress')).to_have_attribute('value', '74')
    send('sample', dict(sample, external=[]))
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
    find('#returnPoint button').click()
    assert page.evaluate("outputs.some(m=>m.action==='returnApp')")
    analyze(dict(chrome, kind='tab.active'), dict(codex, kind='app.completed'))
    assert page.evaluate("state.queue.every(t=>t.lane==='quiet')")
    analyze(dict(chrome, actionable=False))
    expect(go).to_have_count(0)
    analyze(chrome)
    find('.brief-copy').click()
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
    print('PASS simulated native overlay, stable target, invalidation, return and Space failure')


with serve() as url, sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=shutil.which('chromium'))
    try:
        demo(new_page(browser, url), url)
        simulated(new_page(browser, url, True))
    finally:
        browser.close()
        if errors:
            print(errors)
    assert not errors, errors
    print('PASS no JavaScript or console errors and no unexpected network requests')
