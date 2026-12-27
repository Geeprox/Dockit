"""Exercise the Mac WebKit bridge without an account or installed apps."""
from browser import serve, new_page, errors, launch_browser
from playwright.sync_api import expect, sync_playwright


def test(page):
    def send(event, **data):
        page.evaluate("([k,v])=>dockitReceive(k,v)", [event,data])

    art = {}
    send('ready',prefs=dict(ideaContext=True,codex=True,qoderScreen=True,dingLocal=True,motion=False,
        layouts={'all':dict(order=['finder','run.d','chrome','run.q','idea'],visibility={'weather':False},density={})}),hasKey=False)
    send('apps',apps=[dict(id='run.d',name='钉钉'),dict(id='run.q',name='Qoder')],art=art,
         installed=['finder','chrome','codex','idea','run.q','run.d'],running=['idea','run.d','run.q','codex'])
    send('rhythm',phase='pause',front='idea',epoch=1)
    send('sample',hot=[],external=[],growth=[],codex=dict(tasks=[],completed=[],remaining=66))
    q = dict(id='run.q',remaining=27)
    def update(idea,chat=None):
        send('contextUpdate',idea=idea,qoder=q,ding=dict(id='run.d',item=chat),trusted=True)
    def leave():
        page.mouse.move(10,10)
        page.wait_for_timeout(320)
    def check(label):
        if errors:
            raise AssertionError(errors)
        geo = page.evaluate("""() => {
          let b=n=>n.getBoundingClientRect(),r=b(dock);
          let cells=Array.from(dock.querySelectorAll('.item'),n=>[n.dataset.id,b(n).y-r.y,b(n).height]);
          let rails=Array.from(dock.querySelectorAll('.balance'),n=>[b(n).y-b(n.parentElement).y,b(n).height]);
          return {cells,rails,panel:state.open,fly:state.fly}
        }""")
        assert all(abs(y-13)<0.1 and h==72 for name,y,h in geo['cells']),geo
        assert geo['rails']==[[9,54],[9,54]],geo
        assert not geo['panel'] and not geo['fly']
        for b in page.locator('#dock .context-link,#dock .idea-usage').all():
            assert b.evaluate("b=>{let r=b.getBoundingClientRect();return b.contains(document.elementFromPoint(r.left+r.width/2,r.top+r.height/2))}")
    update(dict(items=[dict(name='ShopApp',id='A',kind='favorite'),dict(name='PayCore',id='B',kind='favorite')]))
    check('1')
    page.locator('.favorite').last.click()
    assert page.evaluate("outputs.filter(x=>x.action==='openProject').at(-1).id")=='B'
    leave()
    memory=dict(name='ShopApp',series=[2.1,2.18,2.16,2.23,2.24,2.33,2.28,2.34,2.38,2.39])
    update(memory)
    check('2')
    page.locator('.idea-usage').click()
    assert page.evaluate("outputs.filter(x=>x.action==='launch').at(-1).id")=='monitor'
    leave()
    update(dict(**memory,items=[dict(name='PayCore',id='C',kind='related')]))
    check('3')
    page.locator('.context-link').hover()
    update(dict(**memory,items=[dict(name='ShopApp',id='D',kind='return',line=143)]))
    expect(page.locator('.context-link')).to_be_disabled()
    leave()
    expect(page.locator('.context-link')).to_contain_text('返回第 143 行')
    check('4')
    update(memory,dict(name='支付联调',id='E',kind='mention'))
    check('5')
    page.locator('.context-link').click()
    assert page.evaluate("outputs.filter(x=>x.action==='openChat').at(-1).id")=='E'
    leave()
    send('sample',hot=[],external=[],growth=[],codex=dict(tasks=[dict(id=str(i),waiting=i>10) for i in range(16)],completed=[dict(id='x')],remaining=9))
    check('6')
    send('option',down=True)
    expect(page.locator('#dock .reading:visible')).to_have_count(2)
    send('option',down=False)
    q['remaining']=0
    update(memory)
    expect(page.locator('[data-brand=qoder]')).to_have_attribute('aria-valuenow','0')
    del q['remaining']
    update(memory)
    expect(page.locator('[data-brand=qoder]')).to_have_count(0)
    assert not page.locator('#dock .water').count()
    send('ready',prefs=dict(ideaContext=True,aiProjects=True),hasKey=True)
    assert page.evaluate("cardHTML('ai').includes('data-arg=\"ai\"') && !cardHTML('ai').includes('smartStart')")
    send('show',name='connections')
    for target in ['idea','ding','qoder']:
        page.locator(f'[data-action=service][data-arg={target}]').click()
        expect(page.locator('.service-body')).to_be_visible()
    assert not errors,errors
    print('PASS native context, 72pt cards, 9pt insets, 16 jobs, stale pointer, direct actions, settings and unknown balance')


if __name__=='__main__':
    with serve() as url, sync_playwright() as pw:
        b=launch_browser(pw)
        test(new_page(b,url,True))
        b.close()
