"""Click the original screen coordinates after injecting a conflicting native event."""
from playwright.sync_api import expect, sync_playwright
from browser import launch_browser, serve, new_page, errors

THREAD_ID='019ac127-16d3-7915-89cb-111111111111'


def run(page):
    find=page.locator
    send=lambda k,v: page.evaluate('([k,v])=>dockitReceive(k,v)',[k,v])
    last=lambda k: page.evaluate('k=>outputs.filter(m=>m.action===k).at(-1)',k)
    show=lambda name: send('show',dict(name=name))

    def reset():
        page.mouse.move(5,5)
        page.keyboard.press('Escape')
        page.wait_for_timeout(210)

    def hover(selector):
        target=find(selector)
        target.hover()
        box=target.bounding_box()
        return [box['x']+box['width']/2,box['y']+box['height']/2]

    def over(xy):
        return page.evaluate("""([x,y])=>{
          const e=document.elementFromPoint(x,y)?.closest('button');
          return [e?.dataset.id||e?.dataset.action,e?.dataset.arg]
        }""",xy)

    def inventory(extra=False):
        apps=['codex','idea','finder','chrome']
        helper=[dict(id='run.other',name='Synthetic app',pinned=False)] if extra else []
        return dict(art={},apps=helper,installed=apps+(['run.other'] if extra else []),running=apps)

    def sample(tasks, order=('chrome','idea')):
        send('sample',dict(external=[],hot=[],cpu=23,mem=35,top=[
            dict(id=id_,name=id_,cpu=120-50*i,mem=2.1-i) for i,id_ in enumerate(order)],
            codex=dict(tasks=tasks,remaining=38)))

    def events(rows):
        send('analysis',dict(mode='all',queue=rows))

    def item(i,app='codex'):
        return dict(id='s'+str(i),app=app,priority=10-.01*i,lane='now',kind='app.needsInput',
                    title=f'Item {i}',label='Known source',reason='Check target',actionable=True,cta='切回应用')

    vis={id_:True for id_ in ['system','ticket','repos']}
    send('ready',dict(prefs=dict(codex=True,keepReturn=True,motion=False,layouts=dict(all=dict(visibility=vis))),hasKey=True))
    send('apps',inventory())
    sample([])
    xy=hover('.id-codex .source-icon')
    xy[0]-=15
    page.mouse.move(*xy)
    send('apps',inventory(True))
    assert over(xy)==['item','codex']
    page.mouse.click(*xy)
    assert last('launch')['id']=='codex'
    reset()
    xy=hover('[data-id="run.other"]')
    page.mouse.down()
    page.mouse.move(xy[0]+38,xy[1],steps=3)
    send('apps',inventory())
    assert page.evaluate("state.drag==='run.other' && !!dock.querySelector('.moving')")
    page.mouse.up()
    reset()
    assert page.evaluate("!state.drag && !nodeFor('run.other')")
    print('PASS launching, quitting and dragging an app cannot retarget a click')

    show('system')
    xy=hover('[data-action=process][data-arg=chrome]')
    sample([],['idea','chrome'])
    assert over(xy)==['process','chrome']
    assert find('[data-action=process][data-arg=chrome] b').inner_text()=='70%'
    page.mouse.click(*xy)
    assert last('launch')['id']=='chrome'
    reset()

    tasks=[dict(id='t'+str(i),title='Task '+str(i),waiting=False) for i in range(8)]
    for name,action in [('ticket','pinThread'),('codex','task')]:
        sample(tasks)
        show(name)
        target=f'[data-action={action}][data-arg=t2]'
        xy=hover(target)
        sample([dict(id='new',title='New task',waiting=False)]+tasks)
        assert over(xy)==[action,'t2']
        page.mouse.click(*xy)
        assert page.evaluate('desk.ticket.ref' if name=='ticket' else 'state.thread')=='t2'
        if name=='ticket':
            find('[data-action=clearTicket]').click()
        reset()
    print('PASS process readings update in place and tasks use identity instead of row number')

    events([item(i) for i in range(12)])
    show('inbox')
    selector='#review [data-action=take][data-arg=s7]'
    find(selector).focus()
    xy=hover(selector)
    before=page.evaluate("document.querySelector('.stack').scrollTop")
    events([item(i) for i in range(12)])
    events([item(-1)]+[item(i) for i in range(12)])
    assert over(xy)==['take','s7']
    assert page.evaluate("document.activeElement.dataset.arg==='s7'")
    assert page.evaluate("document.querySelector('.stack').scrollTop")==before
    page.mouse.click(*xy)
    receipt=last('take')
    assert receipt['id']=='s7'
    send('takeResult',dict(nonce=receipt['nonce'],ok=False))
    assert page.evaluate("state.queue.some(v=>v.id==='s7')")
    reset()
    events([item(1,'run.missing')])
    find('#peek').hover()
    xy=hover('#peek [data-action=take]')
    events([item(1,'run.missing'),item(0,'run.remote')])
    assert over(xy)==['take','s1']
    page.mouse.click(*xy)
    receipt=last('take')
    send('takeResult',dict(nonce='stale',ok=True))
    assert page.evaluate('state.queue.length===2')
    send('returnApp',dict(name='Application',token='source-1'))
    send('takeResult',dict(nonce=receipt['nonce'],ok=True))
    assert last('pinReturn')==dict(action='pinReturn',token='source-1',automatic=True)
    assert page.evaluate("state.queue.length===1&&state.queue[0].id==='s0'")
    send('bookmark',dict(name='Application',app='idea',id='return-1',automatic=True))
    send('returnApp',{})
    assert page.evaluate("desk.ticket.id==='return-1'")
    reset()
    events([])
    sample([dict(id=THREAD_ID,waiting=True,title='Task')])
    for ok in [False,True]:
        find('.brief-go').click()
        send('takeResult',dict(nonce=last('take')['nonce'],ok=ok))
        assert page.evaluate("state.queue.length===1 && !state.dismissed.size")
    sample([])
    assert page.evaluate("!state.queue.length && desk.ticket.id==='return-1'")
    reset()
    print('PASS scrolling, focused rows, reminders, failed handoffs and explicit return tickets')

    loading=dict(id='r',state='loading',name='Project')
    send('repositories',dict(items=[loading],editors=[]))
    xy=hover('.id-repos .config')
    xy[0]-=40
    page.mouse.move(*xy)
    send('repositories',dict(items=[dict(loading,state='ready',branch='main',changed=0,staged=2,
                                         conflicts=0,untracked=0)],editors=[]))
    page.mouse.click(*xy)
    assert not last('repoOpen') and page.evaluate("state.open==='repos'")
    reset()
    show('clock')
    find('[data-action=timer]').click()
    reset()
    show('system')
    xy=hover('[data-action=process][data-arg=chrome]')
    page.evaluate('state.focusUntil=Date.now()+20')
    page.wait_for_timeout(1130)
    assert page.evaluate("!state.focusUntil&&state.open==='system'")
    assert over(xy)==['process','chrome']
    reset()
    assert page.evaluate("prefs.mode==='all'")
    print('PASS completed loading and expired focus timer preserve the current interaction')


def quick_actions(page):
    """Routine handoff, return and undo commands stay in the same 72 pt row."""
    find=page.locator
    js=page.evaluate
    def send(k,v):
        js('([k,v])=>dockitReceive(k,v)',[k,v])

    def visible(id_):
        button=find('#dock #quickActions #'+id_+' button:first-child')
        expect(button).to_be_visible()
        assert js("""id=>{
          const action=document.getElementById(id),r=action.getBoundingClientRect(),
            b=dock.querySelector('.item').getBoundingClientRect();
          return Math.abs(r.y-b.y)<.5&&Math.abs(r.height-b.height)<.5&&
            quickActions.querySelectorAll(':scope > :not([hidden])').length===1&&
            !quickActions.querySelector('[title]')&&panel.hidden&&fly.hidden&&tip.hidden&&
            !state.review&&document.querySelector('#toast').hidden
        }""",id_),id_
        return button

    page.mouse.move(5,5)
    send('ready',dict(prefs=dict(codex=True,motion=False),hasKey=True))
    send('apps',dict(art={},apps=[],installed=['finder','chrome','idea','codex'],running=['chrome','idea']))
    event=dict(id='remote',app='run.other',priority=2,lane='now',kind='app.needsInput',
               title='Do not render this title',label='Terminal',actionable=True)
    send('analysis',dict(mode='all',queue=[event]))
    visible('peek')
    assert 'Do not render' not in find('#peek').inner_text()
    find('#peek [data-action=snooze]').click()
    visible('recall').click()
    visible('peek')
    assert js('!state.snooze.length&&firstNow().id==="remote"')
    page.mouse.move(5,5)
    send('analysis',dict(mode='all',queue=[]))
    assert js('quickActions.hidden')
    for split in [True,False]:
        js('split=>{prefs.segmented=split;renderDock()}',split)
        send('returnApp',dict(name='IntelliJ IDEA',app='idea',token='source-1'))
        button=visible('returnPoint')
        expect(button).to_have_attribute('aria-label','回到 IntelliJ IDEA')
        expect(button.locator('.small-icon')).to_have_count(1)
        button.hover()
        before=js("outputs.filter(m=>m.action==='returnApp').length")
        page.mouse.down()
        send('returnApp',dict(name='Google Chrome',app='chrome',token='source-2'))
        page.mouse.up()
        assert js("outputs.filter(m=>m.action==='returnApp').length")==before
        visible('returnPoint').click()
        assert js("quickActions.hidden&&outputs.filter(m=>m.action==='returnApp').at(-1).token==='source-2'")
        page.mouse.move(5,5)
    js("changeMode('dev',true)")
    visible('modeNotice').click()
    assert js("prefs.mode==='all'&&quickActions.hidden&&document.querySelector('#toast').hidden")
    print('PASS app-less reminders, snooze and undo, original return icon, stale target and automatic mode undo all inside the Dock')


if __name__=='__main__':
    with serve() as url,sync_playwright() as playwright:
        browser=launch_browser(playwright)
        try:
            page=new_page(browser,url,True)
            page.set_viewport_size(dict(width=1440,height=640))
            run(page)
            page.close()
            quick_actions(new_page(browser,url,True))
        finally:
            browser.close()
            if errors:
                print(errors)
        assert not errors,errors
        print('PASS no JavaScript or console errors')
