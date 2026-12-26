"""Interactions and target stability in Chromium, with a simulated AppKit bridge."""
from pathlib import Path
import shutil
from playwright.sync_api import sync_playwright, expect
from browser import serve, errors, new_page

IDS = ("duo", "repos", "shelf", "ticket", "pings", "desktops")
THREAD = "019aaef2-c9d4-7c08-9991-11b9f1cb1234"
PRIVATE = 'Private " <img src=untrusted> & 专用'


def assert_geometry(page, *, native):
    page.mouse.move(1, 1)
    sizes = page.evaluate("""() => {
      const controls=[...dock.querySelectorAll('.db-item')];
      const b=dock.getBoundingClientRect(), k=zoom;
      return controls.map(el=>{
        const tile=el.getBoundingClientRect(), face=el.querySelector('.db-face').getBoundingClientRect();
        const hits=[...el.querySelectorAll('.db-hit')].map(t=>t.getBoundingClientRect().width);
        return [el.dataset.id, tile.height/k, (tile.top-b.top)/k, (b.bottom-tile.bottom)/k,
              face.height/k,hits.reduce((a,n)=>a+n,0)-tile.width]
      })
    }""")
    assert len(sizes) == len(IDS), sizes
    for _, height, top, bottom, face, hits in sizes:
        assert abs(height - 72) < .1 and abs(height - face) < .1, sizes
        assert abs(top-13) < .1 and abs(bottom-13) < .1, sizes
        assert abs(hits)<.1, sizes
    for id_ in IDS:
        tile = page.locator('.id-'+id_)
        before = tile.bounding_box()
        tile.hover()
        assert before == tile.bounding_box()
    page.mouse.move(1, 1)
    print('PASS', 'bridge' if native else 'preview', 'six equal-height faces, 12 pt margins and stationary targets')


def exercise(page):
    find = page.locator
    send = lambda name, data: page.evaluate('([k,v])=>dockitReceive(k,v)', [name, data])
    last = lambda name: page.evaluate("name=>outputs.filter(m=>m.action===name).at(-1)", name)
    show = lambda name: send('show', dict(name=name))

    def off():
        page.mouse.move(5, 5)
        page.keyboard.press("Escape")
        page.wait_for_timeout(205)

    def act(key, arg=None):
        suffix = '' if arg is None else f'[data-arg="{arg}"]'
        return find(f'#panel [data-action="{key}"]'+suffix)

    def signal(tasks, order=('idea', 'chrome')):
        return dict(external=[], hot=[], cpu=11, mem=13, top=[
            dict(id=id_, name=id_, cpu=70-i, mem=1.3) for i, id_ in enumerate(order)],
            codex=dict(tasks=tasks, remaining=38))

    inv = dict(installed=['finder','idea','codex','chrome'], running=['idea','codex','chrome'], apps=[],art={})
    send('ready', dict(prefs=dict(motion=False,codex=True), hasKey=False))
    send('apps', inv)
    send('sample', signal([]))
    assert find('.db-item').count()==0
    show('library')
    expect(find('.db-entry')).to_have_count(6)
    assert last('catalog') is None
    for id_ in IDS:
        if id_ == 'duo':
            continue
        act('libraryToggle',id_).click()
        if page.evaluate("state.open!=='library'"):
            act('open','library').click()
    act('libraryToggle','duo').click()
    assert last('catalog')
    catalog=[dict(id=id_,name=name,category=category,running=True,pinned=False)
             for id_,name,category in [('idea','IntelliJ IDEA','开发'),('chrome','Chrome','浏览器'),
                                        ('run.chat',PRIVATE,'协作')]]
    send('localTools',dict(apps=catalog,art={}))
    act('pick','duo').click()
    act('pickTool','idea').click()
    act('pickTool','run.chat').click()
    act('flipDraft').click()
    act('savePair').click()
    assert last('pinTools')['ids']==['run.chat','idea']
    assert find('img[src=untrusted]').count()==0
    act('enablePairs').click()
    assert last('pairing')['enabled']
    send('pairs',dict(enabled=True,current='chrome',previous='idea',suggestions=[],names={}))
    expect(act('enablePairs').locator('.switch')).to_have_attribute('aria-checked','true')
    off()
    assert_geometry(page, native=True)
    find('.id-duo button').first.click()
    assert last('tool')['id']=='run.chat'
    print('PASS permissions by action, deliberate pinning and stable pair positions')

    def data_repo(i):
        return dict(id=f'p{i}',name=PRIVATE,branch='main',state='ready',changed=2,
                    staged=1,conflicts=i,untracked=0,ahead=2,behind=0)
    repos=dict(items=[data_repo(0),data_repo(1)],editors=[dict(id="idea",name="IntelliJ IDEA")])
    send('repositories',repos)
    find('.id-repos .config').click()
    expect(find('.db-status.warning')).to_have_count(1)
    expect(find('.id-repos .db-counts')).to_contain_text('1 ·')
    act('selectRepo','p1').click()
    expect(find('.id-repos .db-counts')).to_contain_text('2 ·')
    find('#repo-editor').select_option('idea')
    act('repoLabel','p1').click()
    find('#project-name').fill('API')
    find('#project-name').press('Enter')
    expect(find('.id-repos .db-counts')).to_contain_text('API')
    act('selectRepo','p0').click()
    expect(find('#repo-editor')).to_have_value('finder')
    act('selectRepo','p1').click()
    expect(find('#repo-editor')).to_have_value('idea')
    off()
    find('.id-repos .graph').click()
    assert last('repoOpen')==dict(action='repoOpen',id='p1',editor='idea')
    show('repos')
    act('pinRepo','p1').click()
    find('.id-ticket .wide').click()
    assert last('repoOpen')['id']=='p1'
    off()
    send('repositories',{**repos,'editors':[]})
    expect(find('.id-repos .graph')).to_have_count(0)
    send('repositories',dict(items=[data_repo(0)],editors=[]))
    assert page.evaluate("!prefs.repoSetup.p1")
    assert page.evaluate('desk.ticket.expired')
    print('PASS project switching, other-project conflicts, editor choice and revoked bookmarks')

    off()
    show('shelf')
    files=[dict(id='f'+str(i),name=PRIVATE,available=i<11,art='') for i in range(12)]
    send('shelf',dict(items=files))
    page.wait_for_timeout(90)
    expect(act('copyItem','f11')).to_be_disabled()
    rect=last('rects')
    assert len(rect['shelfRect'])==4 and len(rect['shelfTileRect'])==4
    act('copyItem','f0').click()
    assert last('shelfCopy')==dict(action='shelfCopy',all=False,id='f0',paths=False)
    act('copyPaths').click()
    assert last('shelfCopy')['paths'] and last('shelfCopy')['all']
    act('fromDownloads').click()
    send('downloads',dict(files=['sample.pdf'],unavailable=False))
    act('stageDownload','0').click()
    assert last('shelfDownload')==dict(action='shelfDownload',index=0,name='sample.pdf')
    off()
    assert last('rects').get('shelfRect') is None
    send('shelfHover',dict(on=True))
    assert page.evaluate("nodeFor('shelf').classList.contains('drop-ready')")
    send('shelfHover',dict(on=False))
    print('PASS shelf hit regions, unavailable files, latest downloads, copy paths and individual IDs')

    show('ticket')
    act('rememberFront').click()
    send('bookmark',dict(name=PRIVATE,id='return-id',app='idea'))
    act('ticketTimer','10').click()
    page.evaluate('desk.ticket.due=Date.now()-10;ticketCheck()')
    assert last('resumeApp') is None
    off()
    find('.id-ticket .wide').click()
    assert last('resumeApp')['id']=='return-id'
    send('bookmarkExpired',dict(id='return-id'))
    assert page.evaluate('desk.ticket.expired')
    off()
    tabs=lambda conn:dict(registered=True,access=True,connection=conn,tabs=[dict(id=5,title=PRIVATE,active=False)])
    send('connections',tabs('one'))
    show('ticket')
    old=act('pinTab','5')
    old.hover()
    send('connections',tabs('two'))
    expect(old).to_be_disabled()
    off()
    show('ticket')
    act('pinTab','5').click()
    off()
    find('.id-ticket .wide').click()
    assert last('openTab')==dict(action='openTab',id=5,title=PRIVATE,connection='two')
    send('connections',tabs('three'))
    assert page.evaluate('desk.ticket.expired')
    print('PASS explicit return, silent deadline, app exit and Chrome ID reuse')

    off()
    show('threads')
    assert last('recentThreads') and not page.evaluate('!!prefs.threadNames')
    reply=dict(items=[dict(id=THREAD,time=1800000000,title=PRIVATE)],showNames=True,error='')
    send('recentThreads',reply)
    assert PRIVATE not in find('#panel').inner_text()
    act('threadNames').click()
    send('recentThreads',reply)
    act('pinThread',THREAD).click()
    assert last('pinThread')['id']==THREAD
    send('sample',signal([]))
    assert not page.evaluate('desk.ticket.expired')
    show('threads')
    act('threadNames').click()
    send('recentThreads',reply)
    assert PRIVATE not in page.evaluate('desk.ticket.name')
    off()
    find('.id-ticket .wide').click()
    assert last('openThread')['id']==THREAD
    send('threadExpired',dict(id=THREAD))
    assert page.evaluate('desk.ticket.expired')
    print('PASS completed-thread return, opt-in names, late results and revocation')

    off()
    events=lambda seq:dict(items=[dict(id='e'+str(i),time=1800000000-i,source='qoder') for i in seq],enabled=['qoder'])
    send('agentEvents',{**events([1,2,3]),'unavailable':['claude']})
    show('pings')
    expect(find('#panel')).to_contain_text('本机提示记录不可用')
    ignore=act('agentDismiss','e2')
    ignore.hover()
    before=ignore.bounding_box()
    send('agentEvents',events([0,1,2,3]))
    assert before==ignore.bounding_box()
    ignore.click()
    assert last('agentDismiss')['id']=='e2'
    send('agentEvents',events([0,1,3]))
    expect(ignore).to_be_disabled()
    assert page.evaluate("!outputs.some(m=>/approv|allow|grant/i.test(m.action))")
    off()
    find('.id-desktops button').last.click()
    assert last('space')['direction']==1
    send('spaceResult',dict(ok=True,direction=1))
    show('spaces')
    find('.id-idea').hover()
    page.mouse.wheel(0,90)
    assert page.evaluate("outputs.filter(m=>m.action==='space').length")==1
    off()
    assert not page.evaluate("text=>outputs.some(m=>m.action==='prefs'&&JSON.stringify(m).includes(text))",PRIVATE)
    assert find('img[src=untrusted]').count()==0
    print('PASS permission events stay passive, unambiguous scrolling, private fields excluded from preferences')


def preview(page):
    page.goto(page.url.split('#')[0]+'#cards')
    expect(page.locator('.db-entry')).to_have_count(6)
    page.evaluate("closePanel();for(const id of Object.keys(desks))arrangement().visibility[id]=true;renderDock()")
    assert_geometry(page, native=False)
    for width in [320,375,390,600,720,860,1280,1660]:
        page.set_viewport_size(dict(width=width,height=720))
        # Chromium delivers the resize event on the next rendering update.
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r())))")
        assert page.evaluate("""() => {
          const bounds=dock.getBoundingClientRect()
          return [...dock.querySelectorAll('.item')].every(el=>{
           const r=el.getBoundingClientRect()
           return r.x>=-1&&r.right<=innerWidth+1&&r.bottom<=innerHeight+1&&
            Math.abs(r.height-el.querySelector('.tile').getBoundingClientRect().height)<.2
          })}"""),width
        for key in ('library',*IDS):
            page.evaluate("name=>show(name)",key)
            assert page.evaluate("panel.scrollWidth<=panel.clientWidth+1"),(width,key)
        page.evaluate("closePanel()")
    print('PASS gallery and six expanded cards at eight viewport widths')


if __name__ == '__main__':
    with serve() as url, sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=shutil.which('chromium'))
        try:
            preview(new_page(browser,url))
            page=new_page(browser,url,True)
            page.set_viewport_size(dict(width=1780,height=640))
            exercise(page)
        finally:
            browser.close()
            if errors:
                print(errors)
        assert not errors,errors
        print('PASS no console errors or unexpected network requests')
