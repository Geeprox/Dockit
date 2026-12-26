"""Ordinary work on a seven-app setup. No real notes, account or TCC prompts."""
import base64
import json
import time
from playwright.sync_api import sync_playwright, expect
from browser import launch_browser, serve, errors, new_page

PRIVATE = '草稿 <img src=untrusted> 😸 & "\n\tstack > log'
TITLE = '内部页面 <script>1</script> & 链接'
LINK = 'https://example.org/fix?id=1#results'
PLACE = '私密项目 <img src=untrusted>'
BUNDLES = ['com.apple.Notes', 'com.apple.reminders', 'dev.warp.Warp-Stable']
RUN = ['run.' + base64.b64encode(b.encode()).decode().replace('/', '_') for b in BUNDLES]
FULL = ['finder', 'chrome', 'idea', 'codex', *RUN]
NAMES = ['Finder', 'Chrome', 'IntelliJ IDEA', 'Codex', '备忘录', '提醒事项', 'Warp']


class Dock:
    def __init__(self, page):
        self.page = page
        self.find = page.locator

    def until(self, expression):
        # CSP disables unsafe-eval. Poll as isolated test driver evaluations.
        for _ in range(75):
            if self.page.evaluate(expression):
                return
            self.page.wait_for_timeout(30)
        raise AssertionError(expression)

    def send(self, kind, **data):
        self.page.evaluate('([k,v])=>dockitReceive(k,v)', [kind, data])

    def action(self, name, where='#panel'):
        return self.find(f'{where} [data-action="{name}"]')

    def last(self, name):
        return self.page.evaluate("name=>outputs.filter(m=>m.action===name).at(-1)??null", name)

    def close(self):
        self.page.mouse.move(2, 2)
        self.send('close')
        self.until("!state.open")

    def show(self, name):
        self.send('show', name=name)

    def fit(self):
        self.page.set_viewport_size(dict(width=1650, height=640))
        self.send('ready', prefs=dict(motion=False, layouts={'all': {'visibility': {'chrome': False, 'weather': False}}}), hasKey=False)
        self.send('apps', installed=FULL, running=['idea', 'chrome', *RUN], art={},
                  apps=[dict(id=key, name=label, pinned=True) for key, label in zip(RUN, NAMES[4:])])
        self.show('matches')
        self.send('localTools', apps=[dict(id=k, name=n, category='应用', running=True, pinned=False)
                                      for k, n in zip(FULL, NAMES)], art={})
        expect(self.find('.day-strip .db-icon')).to_have_count(4)
        expect(self.find('.db-match:is([data-arg=memo],[data-arg=due],[data-arg=warp])')).to_have_count(0)
        self.action('dailyFit').click()
        assert self.page.evaluate("""() => ['finder','chrome','idea','codex'].every(id=>nodeFor(id))&&
            !nodeFor('weather')&&!prefs.codex&&!prefs.ai&&
            ['memo','due','warp'].every(id=>nodeFor(dailyKey(id))&&!nodeFor(id))""")
        self.action('dailyUndo').click()
        assert self.page.evaluate("""() => !nodeFor('chrome')&&!nodeFor('memo')&&!nodeFor('due')&&!nodeFor('warp')&&
           ['memo','due','warp'].every(id=>nodeFor(dailyKey(id)))&&
           !Object.hasOwn(arrangement().visibility, 'due')""")
        self.action('dailyFit').click()
        self.close()
        assert self.page.evaluate("""!outputs.some(m=>['reminderConnect','connect','noteSave','warpChoose',
            'noteCopy','warpOpen','analyze','pairing','pinTools'].includes(m.action))""")
        self.show('plugins')
        expect(self.find('#panel [data-action=plugin]:is([data-arg=memo],[data-arg=due],[data-arg=warp])')).to_have_count(0)
        self.send('warp',installed=True,position=None)
        self.show('library')
        expect(self.find('.db-extra .db-entry:visible')).to_have_count(0)
        self.find('.db-extra summary').click()
        for key in ('memo','due','warp'):
            self.find('#panel [data-action=libraryToggle][data-arg='+key+']').click()
        self.close()
        assert self.page.evaluate("['memo','due','warp'].every(id=>!nodeFor(dailyKey(id))&&!!nodeFor(id).querySelector('.running'))")
        print('PASS four core apps, ordinary icons, undo, optional cards behind disclosure and no implicit access')

    def notes(self):
        p = self.page
        field = self.find('#memo-text')
        self.send('connections', tabs=[dict(id=41, title=TITLE, active=True)], connection='initial')
        self.find('.id-memo .config').click()
        expect(field).to_be_focused()
        self.until("outputs.filter(m=>m.action==='rects').at(-1)?.typing")
        draft = '\n\n' + (PRIVATE + '\n') * 22
        field.fill(draft)
        position = "f=>[f.selectionStart,f.selectionEnd,f.selectionDirection,f.scrollTop]"
        field.evaluate("f=>{f.setSelectionRange(100,107,'backward');f.scrollTop=37}")
        prior = field.evaluate(position)
        assert prior[:2] == [100,107] and prior[3] == 37
        for move in ('due', 'close'):
            if move == 'due':
                self.find('.id-due .config').click()
            else:
                self.close()
            self.find('.id-memo .config').click()
            expect(field).to_be_focused()
            expect(field).to_have_value(draft)
            assert field.evaluate(position) == prior
        p.keyboard.insert_text('Δ')
        expect(field).to_have_value(p.evaluate('s=>s.slice(0,100)+"Δ"+s.slice(107)', draft))
        assert self.last('memoPresence') == {'action':'memoPresence','present':True}
        assert self.last('noteSave') is None
        assert p.evaluate("outputs.filter(m=>m.action==='memoPresence').length") == 1
        print('PASS leading line breaks, selection, scroll and typing after switching cards or closing')
        field.fill(PRIVATE)
        field.evaluate("f=>f.setSelectionRange(1,5)")
        paste = """(f,text)=>{const data=new DataTransfer();data.setData('text/plain',text);
          return f.dispatchEvent(new ClipboardEvent('paste',{bubbles:true,cancelable:true,clipboardData:data}))}"""
        assert field.evaluate(paste,'short')
        assert not field.evaluate(paste,'😀'*2048)
        expect(field).to_have_value(PRIVATE)
        assert field.evaluate("f=>[f.selectionStart,f.selectionEnd]")==[1,5]
        self.action('noteTab').click()
        expect(field).to_have_value(PRIVATE+'\n'+TITLE)
        self.send('connections', tabs=[dict(id=41, title='Changed', active=True)], connection='new')
        expect(self.action('noteTab')).to_be_disabled()
        expect(field).to_have_value(PRIVATE+'\n'+TITLE)
        assert self.find('img[src=untrusted]').count()==0
        self.close()
        expect(field).to_have_count(0)
        self.until("outputs.filter(m=>m.action==='rects').at(-1)?.typing===false")
        self.send('memoDrop', text=LINK)
        result=PRIVATE+'\n'+TITLE+'\n'+LINK
        expect(field).to_have_value(result)
        self.send('memoDrop', text='x'*4095)
        expect(field).to_have_value(result)
        self.action('noteClear').click()
        expect(field).to_have_value('')
        assert self.last('memoPresence') == {'action':'memoPresence','present':False}
        self.action('noteUndo').click()
        assert self.last('memoPresence') == {'action':'memoPresence','present':True}
        expect(field).to_have_value(result)
        field.press('Meta+Enter')
        save = self.last('noteSave')
        assert save['text']==result and len(save['rect'])==4
        expect(self.action('noteSave')).to_be_disabled()
        self.send('noteResult', action='noteSave', nonce='obsolete', status='shared', message='late')
        expect(field).to_have_value(result)
        self.send('noteResult', action='noteSave', nonce=save['nonce'], status='cancelled', message='取消')
        expect(field).to_have_value(result)
        for status in ('unavailable', 'unknown', 'failed'):
            self.action('noteSave').click()
            self.send('noteResult', action='noteSave', nonce=self.last('noteSave')['nonce'],status=status,message=status)
            expect(field).to_have_value(result)
        assert self.last('noteCopy') is None and self.last('noteOpen') is None
        self.action('noteCopyOpen').click()
        assert self.last('noteOpen') is None
        self.send('noteResult', action='noteCopy',nonce=self.last('noteCopy')['nonce'],status='copied',message='已复制')
        opened=self.last('noteOpen')
        assert sorted(opened)==['action','nonce']
        self.send('noteResult',action='noteOpen',nonce=opened['nonce'],status='opened',message='已打开')
        assert not p.evaluate('state.open')
        self.show('memo')
        expect(field).to_have_value(result)
        self.action('noteCopy').click()
        assert self.last('noteCopy')['text']==result
        self.send('noteResult', action='noteCopy', nonce=self.last('noteCopy')['nonce'], status='copied', message='已复制')
        self.action('noteSave').click()
        save = self.last('noteSave')
        field.fill('new')
        self.send('noteResult', action='noteSave', nonce=save['nonce'],status='shared',message='ok')
        expect(field).to_have_value('new')
        assert self.last('memoPresence')['present']
        self.action('noteSave').click()
        self.send('noteResult', action='noteSave', nonce=self.last('noteSave')['nonce'],status='shared',message='ok')
        expect(field).to_have_value('')
        assert not self.last('memoPresence')['present']
        assert self.last('noteOpen')==opened
        self.action('noteOpen').click()
        assert self.last('noteOpen')!=opened and sorted(self.last('noteOpen'))==['action','nonce']
        self.send('noteResult',action='noteOpen',nonce=self.last('noteOpen')['nonce'],status='opened',message='已打开')
        self.close()
        print('PASS notes, explicit source, draft preservation, share receipts, drop, clear/undo and copy')

    def reminders(self):
        self.find('.id-due .config').click()
        assert self.last('reminderConnect') is None
        self.action('reminderConnect').click()
        assert self.last('reminderConnect')=={'action':'reminderConnect'}
        for state in ('requesting','denied','restricted','error','loading'):
            self.send('reminders', state=state, enabled=False, items=[], total=0, overdue=0, today=0)
            expect(self.find('.day-time')).not_to_contain_text('0')
            expect(self.find('#panel')).not_to_contain_text('暂无')
            if state=='denied':
                expect(self.action('reminderSettings')).to_be_enabled()
                expect(self.action('reminderConnect')).to_be_enabled()
        upcoming = dict(title=TITLE, time=int(time.time()+86400), today=False, allDay=False, overdue=False)
        old = dict(title=PRIVATE, time=int(time.time()-86400), today=False, allDay=False, overdue=True)
        self.send('reminders', state='ready',enabled=True,overdue=1,today=0,total=2,items=[old,upcoming])
        expect(self.find('.day-time b')).to_have_text('明天')
        expect(self.find('.day-time .late')).to_contain_text('1')
        expect(self.find('.day-row').first).to_contain_text(TITLE)
        expect(self.find('.day-row')).to_have_count(2)
        assert not self.find('img[src=untrusted]').count()
        assert '内部页面' not in self.find('#dock').inner_html()
        self.close()
        assert '内部页面' not in self.find('#panel').inner_html()
        self.send('reminders', state='ready',enabled=True,overdue=0,today=1,total=1,items=[dict(upcoming,allDay=True,today=True)])
        expect(self.find('.day-time')).to_contain_text('全天')
        self.show('due')
        self.action('reminderRefresh').click()
        button=self.action('reminderRefresh').bounding_box()
        self.send('reminders',state='ready',enabled=True,overdue=0,today=0,total=0,items=[])
        expect(self.find('.day-row')).to_have_count(0)
        assert button==self.action('reminderRefresh').bounding_box()
        self.action('reminderDisconnect').click()
        assert self.last('reminderDisconnect')=={'action':'reminderDisconnect'}
        self.send('reminders',state='off',enabled=False,items=[])
        expect(self.find('.day-row')).to_have_count(0)
        self.close()
        print('PASS explicit reminders, denial/revocation, no stale titles, date-only and overdue states')

    def warp(self):
        p=self.page
        self.send('warp',installed=True,position=dict(id='where',name=PLACE,available=True))
        self.until("outputs.filter(m=>m.action==='rects').at(-1)?.warpRect?.length===4")
        self.send('warpHover',on=True)
        assert self.find('.id-warp.drop-ready').count()==1
        self.send('warpHover',on=False)
        self.find('.id-warp .day-app').click()
        assert self.last('launch')['id']==RUN[2]
        self.find('.id-warp .day-tab').click()
        assert self.last('warpOpen')==dict(action='warpOpen',id='where')
        for action in ('warpWindow','warpFinder','warpForget'):
            self.find('.id-warp .day-menu').click()
            self.action(action).click()
            assert self.last(action)==dict(action=action,id='where')
        self.send('warp',installed=True,position=None)
        self.action('warpChoose').click()
        assert self.last('warpChoose')==dict(action='warpChoose')
        self.send('repositories',items=[dict(id='project-id',name=PLACE,branch='main',state='ready',
                     changed=1,untracked=0,conflicts=0,staged=2)],editors=[])
        self.show('repos')
        self.action('repoWarp').click()
        assert self.last('repoWarp')==dict(action='repoWarp',id='project-id')
        for state in ('timeout','unsupported','unavailable'):
            row=dict(id='project-id',name=PLACE,state=state,canOpen=True)
            self.send('repositories',items=[row],editors=[])
            self.show('repos')
            expect(self.action('repoQuick')).to_be_enabled()
            expect(self.action('repoWarp')).to_be_enabled()
            self.show('warp')
            expect(self.action('repoWarp')).to_be_enabled()
            self.close()
            self.send('repositories',items=[dict(row,canOpen=False)],editors=[])
            self.show('repos')
            expect(self.action('repoQuick')).to_be_disabled()
            expect(self.action('repoWarp')).to_be_disabled()
            self.close()
        self.send('shelf',items=[dict(id='file-id',name=PRIVATE,available=True)])
        self.show('shelf')
        self.action('shelfWarp').click()
        assert self.last('shelfWarp')==dict(action='shelfWarp',id='file-id')
        self.send('warp',installed=False,position=None)
        self.until("outputs.filter(m=>m.action==='rects').at(-1)?.warpRect===null")
        self.show('repos')
        expect(self.action('repoWarp')).to_have_count(0)
        self.close()
        assert not self.find('img[src=untrusted]').count()
        print('PASS app/position/menu targets, Finder, Warp, repository and shelf use opaque IDs only')


    def focused_tabs(self):
        p=self.page
        p.mouse.move(5, 5)
        tabs=[dict(id=i,title=name,active=i==1) for i,name in enumerate(
            [TITLE,'Dockit · Actions','Dockit · Docs','SDK 中文','Window A','Window B'],start=1)]
        self.send('connections',tabs=tabs,connection='profile1')
        self.find('.tab-count').click()
        f=self.find('#tab-filter')
        expect(f).to_be_focused()
        self.until("outputs.filter(m=>m.action==='rects').at(-1)?.typing")
        expect(self.find('.tab-row')).to_have_count(6)
        assert self.find('#panel [data-action="connect"]').count()==0
        f.fill('doCKiT')
        expect(self.find('.tab-row:visible')).to_have_count(2)
        f.press('Enter')
        assert self.last('openTab') is None
        f.press('Escape')
        expect(f).to_have_value('')
        f.fill('中文')
        f.press('Enter')
        first=self.last('openTab')
        assert first==dict(action='openTab',id=4,title='SDK 中文',connection='profile1')
        self.find('.tab-count').click()
        f.fill('actions')
        # Same ID and same title from a different profile must not inherit a click.
        self.send('connections',tabs=tabs,connection='profile2')
        expect(self.find('.tab-row:visible')).to_be_disabled()
        assert 'Dockit · Actions' not in self.find('.watched-list').inner_html()
        f.press('Enter')
        assert self.last('openTab')==first
        expect(self.find('.tab-row:visible')).to_be_enabled()
        f.fill('SDK')
        row=self.find('.tab-row:visible')
        row.hover()
        p.mouse.down()
        self.send('connections',tabs=tabs[:3]+tabs[4:],connection='profile2')
        p.mouse.up()
        assert self.last('openTab')==first
        expect(row).to_be_disabled()
        f.fill('Window A')
        self.find('.db-tab:visible [data-action="pinTab"]').click()
        assert p.evaluate("desk.ticket.ref===5&&desk.ticket.connection==='profile2'")
        self.find('.tab-count').click()
        self.action('tabSettings').click()
        assert p.evaluate("state.open==='connections'&&service==='chrome'")
        self.close()
        self.send('connections',tabs=tabs[:2],connection='profile2')
        self.find('.tab-count').click()
        expect(f).to_have_count(0)
        self.find('.tab-row').first.click()
        assert self.last('openTab')==dict(action='openTab',id=1,title=TITLE,connection='profile2')
        self.close()
        print('PASS dedicated Chrome picker, unique keyboard match, connection changes, revoked rows and pinned targets')

    def quota(self):
        p=self.page
        p.evaluate("prefs.codex=true; renderDock()")
        a,b='019aaef2-c9d4-7c08-9991-111111111111','019aaef2-c9d4-7c08-9991-111111111112'
        one=dict(id=a, title=TITLE, waiting=True)
        two=dict(id=b, title='Build', waiting=False)
        def update(tasks,**kw):
            self.send('sample',external=[],hot=[],top=[],codex=dict(tasks=tasks,**kw))
        now=time.time()
        update([one,two],remaining=0,minutes=300,reset=now+600,secondary=100,secondaryReset=now+86400)
        self.show('codex')
        expect(self.find('.quota-window strong')).to_have_text(['0%','100%'])
        expect(self.find('.quota-window time')).to_have_count(2)
        expect(self.find('.run-row.waiting .progress')).to_have_text('待确认')
        pin=self.find('[data-action="pinThread"][data-arg="'+a+'"]')
        pin.hover()
        old=pin.bounding_box()
        p.mouse.down()
        update([two,dict(one,waiting=False)],remaining=41,minutes=300)
        expect(self.find('.quota-window strong')).to_have_text('41%')
        expect(self.find('.run-row.waiting')).to_have_count(0)
        assert pin.bounding_box()==old
        p.mouse.up()
        assert p.evaluate("desk.ticket.ref")==a
        assert self.last('pinThread')=={'action':'pinThread','id':a}
        self.show('codex')
        pin.hover()
        p.mouse.down()
        update([two],error='需要登录')
        expect(pin).to_be_disabled()
        expect(self.find('.account-strip')).to_contain_text('需要登录')
        p.mouse.up()
        assert p.evaluate("outputs.filter(m=>m.action==='pinThread').length")==1
        self.close()
        update([],secondary=72,error='本时段额度不可用。')
        self.show('codex')
        expect(self.find('.quota-window strong')).to_have_text('72%')
        expect(self.find('.account-strip')).to_contain_text('本时段额度不可用')
        expect(self.find('.run-heading')).to_contain_text('暂无活动')
        self.action('connect').click()
        assert self.last('connect')==dict(action='connect',service='codex')
        self.close()
        print('PASS separate quota windows, reset timestamps, in-place task status and one-click thread bookmark')


    def changing_targets(self):
        p=self.page

        def press(selector):
            box=self.find(selector).bounding_box()
            assert box,selector
            x,y=box['x']+box['width']*.44,box['y']+box['height']*.5
            p.mouse.move(x,y)
            assert p.evaluate('([x,y,s])=>!!document.elementFromPoint(x,y)?.closest(s)', [x,y,selector])
            p.mouse.down()

        def release(expected):
            p.mouse.up()
            sent=p.evaluate('''outputs.filter(m=>['warpOpen','warpWindow','warpFinder','warpForget','warpChoose',
                'reminderOpen','reminderConnect','reminderDisconnect','noteSave','noteOpen'].includes(m.action))
                .map(m=>[m.action,m.id||''])''')
            assert sent==expected,(sent,expected)
            p.mouse.move(3,3)
            p.evaluate('closePanel();document.activeElement?.blur();flushHeld();outputs.length=0')

        from time import time
        p.evaluate('outputs.length=0')
        for i in range(12):
            if i%3==0:
                p.set_viewport_size(dict(width=[1440,1120,1620,1280][i//3],height=730))
                p.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r())))')
            good=i%3==0
            position=dict(id=f'folder{i}',name=PLACE,available=True)
            self.send('warp',installed=True,position=position)
            press('.id-warp .day-tab')
            current=position if good else dict(position,available=False) if i%3==1 else dict(position,id='different')
            self.send('warp',installed=True,position=current)
            release([['warpOpen',position['id']]] if good else [])
            self.show('memo')
            p.evaluate("daily.memo.text='';syncMemo()")
            self.send('connections',tabs=[dict(id=i,title='known',active=True)],connection='known')
            self.show('memo')
            press('[data-action=noteTab]')
            self.send('connections',tabs=[dict(id=i,title='known' if i%3!=1 else 'replaced',active=True)],
                      connection='known' if i%3!=2 else 'other')
            release([])
            assert p.evaluate('daily.memo.text')==('known' if good else '')
            entry=dict(title=PRIVATE, time=int(time()+60),today=True,allDay=False,overdue=False)
            self.send('reminders',state='ready',enabled=True,items=[entry],today=1,overdue=0,total=1)
            self.show('due')
            press('#panel [data-action=reminderOpen]')
            if good:
                self.send('reminders',state='ready',enabled=True,items=[entry]*7,today=7,overdue=0,total=7)
                expect(self.find('.day-row')).to_have_count(7)
            else:
                self.send('reminders',state='denied',enabled=False,items=[])
                assert '草稿' not in self.find('#panel').inner_text()
            release([['reminderOpen','']] if good else [])
        print('PASS 36 input changes while pressing a target, including revocation, replacement and reconnect')


def standalone(page,url):
    page.goto(url+'#daily')
    expect(page.locator('#dock .brief-go, #dock .tab-count:visible')).to_have_count(0)
    expect(page.locator('#dock :is(.id-memo,.id-due,.id-warp,.id-ticket,.id-repos,.id-shelf)')).to_have_count(0)
    assert page.evaluate("['finder','chrome','idea','codex','clock'].every(id=>nodeFor(id))")
    page.evaluate("Object.assign(arrangement().visibility,{memo:true,due:true,warp:true});renderDock()")
    expect(page.locator('.id-due .day-time b')).to_have_count(1)
    def drop(kind,text):
        page.locator('.id-memo').evaluate("""(el,[k,v])=>{
          const dataTransfer=new DataTransfer();dataTransfer.setData(k,v);
          for(const type of ['dragover','drop'])el.dispatchEvent(new DragEvent(type,{dataTransfer,bubbles:true,cancelable:true}))
        }""", [kind,text])
    drop('text/uri-list','file:///tmp/prohibited')
    drop('text/uri-list','javascript:alert(1)')
    assert not page.evaluate('state.open')
    drop('text/uri-list',LINK)
    drop('text/plain',PRIVATE)
    expect(page.locator('#memo-text')).to_have_value(LINK+'\n'+PRIVATE)
    page.locator('[data-action=noteSave]').click()
    expect(page.locator('#memo-text')).to_have_value(LINK+'\n'+PRIVATE)
    page.keyboard.press('Escape')
    page.locator('.id-memo .config').click()
    expect(page.locator('#memo-text')).to_have_value(LINK+'\n'+PRIVATE)
    assert page.evaluate('!localStorage.length||!JSON.stringify(localStorage).includes("example.org")')
    page.reload()
    assert page.evaluate("daily.memo.text===''")
    print('PASS local preview drops only text / HTTP links and never persists or sends a draft')
    page.goto(url+'#tabs')
    field=page.locator('#tab-filter')
    expect(field).to_be_focused()
    field.fill('Actions')
    field.press('Enter')
    expect(page.locator('#toast')).to_contain_text('Dockit · Actions')
    page.goto(url+'#codex')
    expect(page.locator('.quota-window strong')).to_have_text(['37%','84%'])
    page.locator('#panel [data-action=pinThread]').first.click()
    assert page.evaluate("desk.ticket.ref==='demo-0'")
    print('PASS keyboard tab search and direct Codex bookmarks in the standalone preview')


if __name__=='__main__':
    with serve() as url, sync_playwright() as pw:
        browser=launch_browser(pw)
        try:
            dock=Dock(new_page(browser,url,True))
            dock.fit()
            dock.notes()
            dock.reminders()
            dock.warp()
            dock.changing_targets()
            dock.focused_tabs()
            dock.quota()
            saved=dock.page.evaluate("outputs.filter(m=>m.action==='prefs'||m.action==='analyze')")
            assert all(text not in json.dumps(saved,ensure_ascii=False) for text in [TITLE, LINK, PLACE, '草稿'])
            standalone(new_page(browser,url),url)
        finally:
            browser.close()
            if errors:
                print(errors)
        assert not errors
        print('PASS no JavaScript errors, private data in settings or unexpected network calls')
