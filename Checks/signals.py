"""Drive all in-card actions with synthetic samples. No device data or API keys."""
import re
from playwright.sync_api import expect, sync_playwright
from browser import errors, launch_browser, new_page, serve

RUN = '.job-link[data-kind=running]'
WAIT = '.job-link[data-kind=waiting]'
DONE = '.job-link[data-kind=completed]'
QUIET = dict(level='quiet', percent=18, minutes=120, watts=4)
RESERVE = dict(level='reserve', percent=18, minutes=26, watts=22)
CRITICAL = dict(level='critical', percent=6, minutes=8, watts=24)
GROWTH = dict(id='chrome', series=[2,2.08,2.2,2.4,2.5,2.6,2.7,2.8,3,3.3,3.4], minutes=10, current=3.56, delta=1.4)
APP = ['finder','idea','chrome','codex']


def no_layer(page):
    shown = page.evaluate("""() => ['#tip','#peek','#panel','#fly','#returnPoint','#review'].filter(s=>{
       const r=document.querySelector(s).getBoundingClientRect();return r.width>0 && r.height>0
    })""")
    assert not shown,shown
    assert page.evaluate('!state.open && !state.fly && !state.review')


def geometry(page):
    return page.evaluate("""() => [...document.querySelectorAll('#dock,#dock .item')].map(el=>{
          const r=el.getBoundingClientRect();return [r.x,r.y,r.width,r.height]})""")


def exercise(page):
    find, js = page.locator, page.evaluate
    def send(name, data):
        js('([k,v])=>dockitReceive(k,v)',[name,data])

    def posts(action):
        return js('k=>outputs.filter(x=>x.action===k)',action)

    def ack(ok=True, nonce=None):
        send('takeResult',dict(ok=ok,nonce=nonce or posts('openThread')[-1]['nonce']))

    def leave():
        page.mouse.move(30,50)
        page.wait_for_timeout(280)

    def sample(growth=None, energy=QUIET, wait='A', turn='t1', hot=False):
        tasks = [dict(id=k,turn=k+'1',title=k,waiting=False) for k in ('R','S')]
        if wait:
            tasks.append(dict(id=wait,turn='w1',title='waiting',waiting=True))
        codex=dict(tasks=tasks,remaining=37,completed=[dict(id='C',turn=turn)])
        send('sample',dict(cpu=8,top=[],mem=25,hot=['codex'] if hot else [],external=[],
                           codex=codex,energy=energy,growth=growth or []))

    send('ready', dict(prefs=dict(codex=True,motion=False),hasKey=False,systemGlass=True))
    send('apps',dict(apps=[],art={},running=APP,installed=APP))
    send('rhythm',dict(phase='pause',front='idea',epoch=1))
    sample()
    base=geometry(page)
    # The white running marks also need a dark boundary on white desktops.
    assert js("""Array.from(dock.querySelectorAll('.running'),el=>{
        const style=getComputedStyle(el);
        return style.boxShadow!=='none' && style.backgroundColor==='rgb(255, 255, 255)'
    }).filter(Boolean).length>=3""")
    expect(find('.job-link b')).to_have_text(['2','1','1'])
    expect(find('.id-codex .reading')).to_be_hidden()
    expect(find('.balance')).to_have_attribute('aria-valuenow','37')
    send('option',dict(down=True))
    expect(find('.reading:visible')).to_have_text('37%')
    send('option',dict(down=False))
    expect(find('.id-energy,.growth-tail')).to_have_count(0)
    expect(find('body')).to_have_class(re.compile('system-glass'))
    for sel in (RUN,WAIT,DONE,'.id-codex .source-icon','.id-idea'):
        find(sel).hover()
        page.wait_for_timeout(315)
        no_layer(page)
        assert geometry(page)==base
    for kind,sel,token in [('running',RUN,'R'),('running',RUN,'S'),('waiting',WAIT,'A'),('completed',DONE,'C')]:
        find(sel).click()
        msg=posts('openThread')[-1]
        assert (msg['id'],msg['kind'])==(token,kind),msg
        assert msg['turn'] and len(msg['nonce'])==36
        if token!='C':
            ack()
        no_layer(page)
    ack(False)
    expect(find(DONE+' b')).to_have_text('1')
    find(DONE).click()
    ack(True, msg['nonce'])
    expect(find(DONE+' b')).to_have_text('1')
    ack()
    expect(find(DONE)).to_be_disabled()
    expect(find(DONE+' b')).to_have_text('0')
    leave()
    sample(hot=True)
    expect(find(DONE+' b')).to_have_text('0')
    sample(turn='t2')
    expect(find(DONE+' b')).to_have_text('1')
    assert not posts('take') and not posts('analyze')
    print('PASS single-click rotating routes, exact turns, confirmed completions and no automatic layers')

    find(WAIT).hover()
    page.mouse.down()
    count=len(posts('openThread'))
    sample([GROWTH], RESERVE, wait='B')
    expect(find(WAIT)).to_be_disabled()
    assert geometry(page)==base
    page.mouse.up()
    assert len(posts('openThread'))==count
    leave()
    expect(find(WAIT)).to_be_enabled()
    expect(find('.growth-tail')).to_have_count(1)
    expect(find('.id-energy')).to_have_count(1)
    find(WAIT).click()
    assert posts('openThread')[-1]['id']=='B'
    ack()
    leave()
    sample([GROWTH,dict(GROWTH,id='idea')], RESERVE,wait='B')
    expect(find('.growth-tail')).to_have_count(1)
    geom=geometry(page)
    assert all(abs(t[1]-geom[0][1]-13)<.1 and t[3]==72 for t in geom[1:]),geom
    expect(find('.growth-number')).to_have_text('+1.5GB')
    expect(find('.id-energy .power-values>small')).to_have_text('26 分钟')
    send('option',dict(down=True))
    expect(find('.growth-number')).to_have_text('3.8GB')
    expect(find('.id-energy strong')).to_have_text('22 W')
    no_layer(page)
    assert geometry(page)==geom
    send('option',dict(down=False))
    expect(find('.growth-number')).to_have_text('+1.5GB')
    expect(find('.id-energy strong')).to_have_text('18%')
    for sel in ('.growth-tail','.id-energy'):
        find(sel).hover()
        page.wait_for_timeout(340)
        no_layer(page)
        find(sel).click()
        no_layer(page)
    assert posts('launch')[-1]['id']=='monitor' and len(posts('powerSettings'))==1
    sample([GROWTH],CRITICAL,wait='B')
    assert geometry(page)==geom
    expect(find('.power-shell')).to_have_attribute('data-level','critical')
    expect(find('.power-values>small')).to_have_text('8 分钟')
    leave()
    sample([],dict(level='ac',percent=6),wait='B')
    expect(find('.power-shell')).to_have_attribute('data-level','ac')
    sample([],dict(level='ac',percent=7),wait='B')
    expect(find('.id-energy')).to_have_count(0,timeout=6100)
    assert geometry(page)==base
    sample(energy=CRITICAL)
    sample(energy=dict(level='absent'))
    expect(find('.id-energy')).to_have_count(0)
    no_layer(page)
    print('PASS stale pointer target blocked, one memory trail, reserve to critical, AC and no-battery recovery')


def preview(page, url):
    page.goto(url+'#rise')
    find=page.locator
    expect(find('#samples')).to_be_visible()
    assert page.evaluate('document.querySelector("#samples").getBoundingClientRect().bottom<120')
    find('.growth-tail').click()
    expect(find('#sample-summary')).to_contain_text('活动监视器')
    def step(stage):
        find('#samples [data-arg='+stage+']').click()
        no_layer(page)
    step('settle')
    expect(find('.growth-tail')).to_have_count(0)
    step('tasks')
    pos=geometry(page)
    for name,counts in [('active','300'),('ask','210'),('done','111')]:
        step(name)
        expect(find('.job-link b')).to_have_text(list(counts))
        assert geometry(page)==pos
    find(DONE).click()
    no_layer(page)
    expect(find(DONE+' b')).to_have_text('0')
    step('battery')
    step('read')
    expect(find('.id-energy')).to_have_count(0)
    step('build')
    expect(find('.id-energy strong')).to_have_text('18%')
    step('urgent')
    expect(find('.id-energy strong')).to_have_text('6%')
    find('.id-energy').click()
    no_layer(page)
    expect(find('.power-values>small')).to_have_text('已接电')
    step('memory')
    for w,h in [(1440,900),(1112,700),(836,502),(715,505),(390,843),(320,568)]:
        page.set_viewport_size({'width':w,'height':h})
        page.wait_for_timeout(155)
        step('rise')
        expect(find(WAIT)).to_be_visible()
        dock=geometry(page)[0]
        assert dock[1]>find('#samples').bounding_box()['height']
        assert dock[0]>=0 and dock[2]+dock[0]<=w+.5
        assert page.evaluate("""() => [...document.querySelectorAll('.job-link,.growth-tail')].every(b=>{
           const r=b.getBoundingClientRect();return b.contains(document.elementFromPoint(r.left+r.width/2,r.top+r.height/2))
         })"""),w
    page.set_viewport_size({'width':1440,'height':900})
    page.wait_for_timeout(220)
    find('#sample-play').click()
    expect(find('#sample-play')).to_have_attribute('aria-label','暂停')
    find('#sample-play').click()
    find('[data-action=closeSamples]').click()
    expect(find('#samples,.growth-tail,.id-energy')).to_have_count(0)
    print('PASS offline controls above the desktop, no central overlays, direct actions and six viewport sizes')


if __name__=='__main__':
    with serve() as url, sync_playwright() as pw:
        b=launch_browser(pw)
        exercise(new_page(b,url,True))
        preview(new_page(b,url),url)
        b.close()
        assert not errors,errors
        print('PASS no console errors or unexpected network calls')
