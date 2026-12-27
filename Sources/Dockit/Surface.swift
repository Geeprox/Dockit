import AppKit
import WebKit
import DockitCore

final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class Surface: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let panel = DockPanel(contentRect: .zero, styleMask:[.borderless, .nonactivatingPanel], backing:.buffered, defer:false)
    let shelf = FileShelf()
    var openDroppedDirectory: ((URL) -> Void)?
    private var dropMouseDown: NSPoint?
    private var hasOpenDropTarget: Bool { shelf.handleVisible || web?.noteTextRect != nil }
    private var glass: [NSView] = []
    var usesSystemGlass: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }
    private var web: ShelfWebView!
    private var regions: [NSRect] = []
    var receive: (String, [String:Any]) -> Void = { _,_ in }
    private var timer: Timer?
    private var outside: Any?
    private var expanded = false
    private var verifying = false
    private var hasKeyFocus = false
    private var immersive = false
    private var optionDown = false
    private var lastPointer = CGPoint.zero
    private var wasPressed = false

    func start() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self, name: "dockit")
        web = ShelfWebView(frame:.zero,configuration:config)
        web.shelf = shelf
        web.shelfHover = { [weak self] on in self?.send("shelfHover", ["on": on]) }
        web.warpHover = { [weak self] on in self?.send("warpHover", ["on": on]) }
        web.warpDrop = { [weak self] url in self?.openDroppedDirectory?(url) }
        web.noteHover = { [weak self] on in self?.send("memoHover", ["on": on]) }
        web.noteDrop = { [weak self] text, link in
            guard let clip = NoteDraft(dropped: text, link: link) else {
                self?.send("toast", ["text": "请拖入不超过 4096 字符的纯文本或 HTTP 网页链接。"])
                return
            }
            self?.send("memoDrop", ["text": clip.text])
        }
        web.navigationDelegate = self
        web.setValue(false,forKey:"drawsBackground")
        panel.isOpaque = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        let content = NSView(frame:.zero)
        panel.contentView = content
        web.autoresizingMask = [.width,.height]
        content.addSubview(web)
        reposition()
        panel.orderFrontRegardless()
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Web") else { return }
        web.loadFileURL(dir.appendingPathComponent("index.html"), allowingReadAccessTo:dir)
        NotificationCenter.default.addObserver(self, selector:#selector(reposition),name:NSApplication.didChangeScreenParametersNotification, object:nil)
        let timer = Timer(timeInterval:1.0/30,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.hitTest() }
        }
        RunLoop.main.add(timer,forMode:.common)
        self.timer = timer
        outside = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.leftMouseUp,.rightMouseDown]) { [weak self] event in
            guard let self, self.expanded else { return }
            // A drag begins in another app. Wait until mouse-up before
            // deciding whether it was an outside click or a transfer.
            if event.type == .leftMouseDown && self.hasOpenDropTarget {
                self.dropMouseDown = NSEvent.mouseLocation
                return
            }
            if event.type == .leftMouseUp {
                defer { self.dropMouseDown = nil }
                guard let p = self.dropMouseDown, self.hasOpenDropTarget,
                      hypot(NSEvent.mouseLocation.x - p.x, NSEvent.mouseLocation.y - p.y) < 4 else { return }
            }
            self.send("close")
        }
    }

    // One material per toolbar. WebKit owns the controls and text above
    // the glass. Do not add another backdrop to individual readings.
    private func trayMaterial() -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let view = NSGlassEffectView(frame:.zero)
            view.style = .regular
            return view
        }
        #endif
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.layer?.cornerCurve = .continuous
        return view
    }

    private func layoutGlass(_ count: Int) {
        guard let content = panel.contentView else { return }
        let trays = regions.prefix(min(4,max(count,0)))
        while glass.count < trays.count {
            let view = trayMaterial()
            content.addSubview(view, positioned:.below, relativeTo:web)
            glass.append(view)
        }
        for (i,view) in glass.enumerated() {
            view.isHidden = i >= trays.count
            if !view.isHidden {
                view.frame = trays[i]
                let radius = trays[i].height * 30 / 98
                #if compiler(>=6.2)
                if #available(macOS 26.0, *), let material = view as? NSGlassEffectView {
                    material.cornerRadius = radius
                    continue
                }
                #endif
                view.layer?.cornerRadius = radius
            }
        }
    }

    @objc func reposition() {
        guard let screen = NSScreen.screens.first else { return }
        let base = NativeDock.ownsReplacement ? screen.frame : screen.visibleFrame
        var frame = base
        if !immersive { frame.size.height = min(base.height, 640) }
        panel.setFrame(frame,display:true)
        web.frame = panel.contentView?.bounds ?? .zero
    }

    func send(_ type:String, _ payload:[String:Any] = [:]) {
        guard web != nil, JSONSerialization.isValidJSONObject(payload) else { return }
        web.callAsyncJavaScript("window.dockitReceive?.(type, payload)", arguments:["type":type,"payload":payload],in:nil,in:.page,completionHandler:nil)
    }
    /// Exercise the actual file URL, WebKit bridge and measured toolbar on the build Mac.
    func verifyLayout() {
        guard !verifying else { return }
        verifying = true
        let check = """
        (() => {
          const items = [...document.querySelectorAll('#dock .item')].filter(el=>el.offsetWidth)
          const boxes = items.map(el=>el.getBoundingClientRect())
          const aligned = !!window.webkit.messageHandlers.dockit && document.body.classList.contains('native')
            && boxes.length > 1 && boxes.every(b=>b.height>0 &&
              Math.abs(b.top-boxes[0].top)<0.5 && Math.abs(b.height-boxes[0].height)<0.5)
          if (!aligned) return false
          // Exercise all nine controls in the shipped WebKit, without opening a
          // picker, contacting a service, changing a setting or saving a layout.
          const ids = ['memo','due','warp','duo','repos','shelf','ticket','pings','desktops']
          const saved = prefs
          try {
            prefs = restoreSettings({motion:false})
            for (const p of plugins.values()) arrangement().visibility[p.id] = false
            for (const id of ids) {
              arrangement().visibility[id] = true
              renderDock()
              const cell = nodeFor(id), face = cell?.querySelector('.db-face')
              if (!face || !cell.querySelector('button') || Math.abs(face.getBoundingClientRect().height - nodeFor('finder').getBoundingClientRect().height) > .5) return false
              if (cardHTML(id).indexOf('db-ctl') < 0) return false
              arrangement().visibility[id] = false
            }
            const probe = document.createElement('div')
            probe.innerHTML = libraryCard()
            if (probe.querySelectorAll('.db-demo').length !== ids.length ||
                probe.querySelectorAll('.db-extra:not([open]) .db-demo').length !== 3) return false
            // Verify the live routing in packaged WKWebView. No real site,
            // authorization, API key or process activation is involved.
            const savedQueue = state.queue, moment = {...rhythm}, usage = state.codex
            const growth = signals.growth, energy = signals.power
            const chrome = plugins.get('chrome'), modes = chrome.modes
            try {
              chrome.modes = ['all']; arrangement().visibility.chrome = true
              Object.assign(rhythm,{front:'idea',epoch:5,phase:'engaged'})
              state.queue = [{id:'fixture',label:'Chrome',title:'Review',kind:'tab',app:'chrome',
                              lane:'now',timing:'pause',actionable:true,priority:2.4}]
              renderDock()
              const chromeBox = () => nodeFor('chrome').getBoundingClientRect()
              const before = chromeBox()
              if (firstNow() || nodeFor('chrome').querySelector('.brief-go')) return false
              rhythm.phase = 'pause'; renderDock()
              const after = chromeBox()
              if (!nodeFor('chrome').querySelector('.brief-go') ||
                  Math.abs(before.left-after.left) > 0.5 || Math.abs(before.width-after.width) > 0.5) return false
              prefs.mode = 'focus'; routeNotices()
              if (firstNow()) return false
              prefs.mode = 'all'; prefs.codex = true
              arrangement().visibility.codex = true
              state.queue = []
              state.codex = {remaining:37,tasks:[{id:'a'},{id:'b',waiting:true}],completed:[{id:'c'}]}
              signals.growth = [{id:'chrome',delta:1.4,series:[1,1.6,2.4],minutes:10}]
              signals.power = {level:'reserve',percent:18,minutes:26}
              renderDock()
              const counters = [...dock.querySelectorAll('.job-link b')]
              const cells = ['chrome','energy','codex'].map(id=>nodeFor(id)?.getBoundingClientRect())
              if (counters.map(b=>b.textContent).join('') !== '111' ||
                  !dock.querySelector('.growth-line path') || !dock.querySelector('.reserve-meter') ||
                  !cells.every(b=>b && b.height>0 && Math.abs(b.height-cells[0].height)<0.5 &&
                    Math.abs(b.top-cells[0].top)<0.5) || !panel.hidden || !peek.hidden) return false
              offerReturn('IntelliJ IDEA','fixture','idea')
              const back = dock.querySelector('#returnPoint [data-action=returnApp]')
              const rect = back?.getBoundingClientRect(), row = chromeBox()
              if (!rect || !back.querySelector('.small-icon') || !panel.hidden || !fly.hidden ||
                  Math.abs(row.top-rect.top) > .5 || Math.abs(row.height-rect.height) > .5) return false
              clearReturn()
              const rail = nodeFor('codex')?.querySelector('.balance')
              if (!rail || rail.offsetHeight !== 54 || rail.offsetTop !== 9 || rail.getAttribute('aria-valuenow') !== '37' ||
                  nodeFor('codex').querySelector('.water')) return false
              const idea = plugins.get('idea'), savedModes = idea.modes, priorContext = connectionsLive
              try {
                idea.modes = ['all']; arrangement().visibility.idea = true
                signals.growth = []
                connectionsLive = {idea:{name:'Fixture',series:[1.1,1.3],items:[{kind:'return',name:'Previous',line:143,id:'test'}]},qoder:{},ding:{}}
                renderDock()
                const link = nodeFor('idea')?.querySelector('[data-action=openProject]')
                if (!link || !link.textContent.includes('143') || link.closest('.item').offsetHeight !== 72) return false
              } finally { idea.modes = savedModes; connectionsLive = priorContext }
              if (!quickActions.hidden || !tip.hidden) return false
              return ['aiTabs','aiApps','aiPower'].every(key=>cardHTML('ai').includes(key))
            } finally {
              chrome.modes = modes; state.queue = savedQueue; state.codex = usage
              signals.growth = growth; signals.power = energy
              Object.assign(rhythm,moment); retireArrivals(new Set(state.queue.map(keyOf)))
            }
          } finally { prefs = saved; renderDock() }
        })()
        """
        web.evaluateJavaScript(check) { result, error in
            guard result as? Bool == true, error == nil else {
                NSLog("Dockit failed to mount its toolbar. %@", String(describing:error))
                exit(1)
            }
            NSLog("Dockit WebKit bridge, aligned toolbar and nine optional cards verified, including quiet input, pause and fixed-width handoff")
            NSLog("Verified inline growth, Codex counters, power and return action together. System glass = %@", self.usesSystemGlass ? "yes" : "no")
            NSApp.terminate(nil)
        }
    }
    private func hitTest(force:Bool = false) {
        let cursor = NSEvent.mouseLocation
        let down = !panel.ignoresMouseEvents && NSEvent.modifierFlags.contains(.option)
        if down != optionDown {
            optionDown = down
            send("option",["down":down])
        }
        let pressed = NSEvent.pressedMouseButtons != 0
        guard force || cursor != lastPointer || pressed != wasPressed else { return }
        wasPressed = pressed
        lastPointer = cursor
        if pressed && !panel.ignoresMouseEvents { return }
        let point = panel.convertPoint(fromScreen:cursor)
        let outside = !regions.contains { $0.insetBy(dx:-3,dy:-3).contains(point) }
        if panel.ignoresMouseEvents != outside {
            panel.ignoresMouseEvents = outside
            if outside { send("leave") }
        }
    }
    func userContentController(_ c:WKUserContentController,didReceive message:WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true,
              let obj = message.body as? [String:Any], let action = obj["action"] as? String else { return }
        if action == "immersive" {
            immersive = obj["enabled"] as? Bool == true
            reposition()
            if immersive && obj["passive"] as? Bool != true {
                panel.makeKey()
                panel.makeFirstResponder(web)
            } else {
                panel.resignKey()
            }
        } else if action == "rects" {
            let needsKeys = obj["spaces"] as? Bool == true || obj["typing"] as? Bool == true
            if needsKeys && !hasKeyFocus {
                panel.makeKey()
                panel.makeFirstResponder(web)
            } else if !needsKeys && hasKeyFocus && !immersive { panel.resignKey() }
            hasKeyFocus = needsKeys
            expanded = obj["expanded"] as? Bool ?? false
            regions = (obj["rects"] as? [[Double]] ?? []).compactMap { rect in
                guard rect.count == 4 else { return nil }
                return NSRect(x:rect[0],y:panel.frame.height-rect[1]-rect[3],width:rect[2],height:rect[3])
            }
            web.noteTileRect = obj["memoRect"] as? [Double]
            web.canEditText = obj["typing"] as? Bool == true
            web.noteTextRect = needsKeys ? obj["memoTextRect"] as? [Double] : nil
            web.warpTileRect = obj["warpRect"] as? [Double]
            web.shelfTileRect = obj["shelfTileRect"] as? [Double]
            shelf.place(in: panel.contentView, rect: expanded ? obj["shelfRect"] as? [Double] : nil)
            if !hasOpenDropTarget { dropMouseDown = nil }
            layoutGlass(obj["trays"] as? Int ?? 1)
            hitTest(force:true)
        } else { receive(action,obj) }
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,
                 decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        decisionHandler(action.request.url?.isFileURL == true ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NativeDock.apply(false)
        NSApp.terminate(nil)
    }
}
