import AppKit
import EventKit
import DockitCore

/// Local, read-only projection. The only persisted value is the opt-in switch.
/// EventKit offers full access or none for reminders on macOS 14 and later.
@MainActor
final class RemindersBridge {
    var publish: ([String: Any]) -> Void = { _ in }
    var report: (String) -> Void = { _ in }

    private enum State: String {
        case off, requesting, loading, ready, denied, restricted, error
    }

    private static let preference = "localRemindersEnabled.v1"
    private var running = false
    private var enabled = false
    private var state: State = .off
    private var store: EKEventStore?
    private var visible: UpcomingReminders?
    private var generation = UUID()
    private var fetchToken: Any?
    private var fetchStarted: TimeInterval?
    private var nextRefresh = Date.distantFuture
    private var zone = TimeZone.current
    private var deferred: Task<Void, Never>?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    func ready() {
        guard !running else { tick(); send(); return }
        running = true
        guard UserDefaults.standard.bool(forKey: Self.preference) else { send(); return }
        // Restoring an existing grant never presents a system prompt.
        guard authorized() else { return }
        begin(EKEventStore())
    }

    func tick() {
        guard running, enabled, authorized() else { return }
        let now = Date()
        if zone != TimeZone.current || (visible?.updated ?? .distantPast) > now {
            reloadSoon(clear: true)
        } else if let start = fetchStarted {
            if ProcessInfo.processInfo.systemUptime - start >= 20 {
                cancelFetch()
                unavailable()
            }
        } else if deferred == nil && now >= nextRefresh {
            fetch(clear: state != .ready || now >= (visible?.nextChange ?? .distantFuture))
        }
    }

    func stop() {
        running = false
        releaseStore()
        state = .off
    }

    func handle(_ action: String, _ obj: [String: Any]) {
        guard running else { return }
        switch action {
        case "reminderConnect":
            connect()
        case "reminderDisconnect":
            disconnect(.off)
            report("已断开并清空本机卡片。系统授权可在“隐私与安全性”里撤销。")
        case "reminderRefresh":
            if enabled { refresh() } else { send() }
        case "reminderOpen":
            // EventKit exposes no documented URL for revealing an arbitrary item
            // in Reminders. Never use the reminder's own user-supplied URL.
            openSystemApp("com.apple.reminders", name: "提醒事项")
        case "reminderSettings":
            openSystemApp("com.apple.systempreferences", name: "系统设置")
            report("在“系统设置 → 隐私与安全性 → 提醒事项”中管理 Dockit。")
        default: break
        }
    }

    private func connect() {
        guard state != .requesting else { return }
        if enabled { refresh(); return }
        guard let explanation = Bundle.main.object(forInfoDictionaryKey: "NSRemindersFullAccessUsageDescription") as? String,
              !explanation.isEmpty else {
            state = .error
            send()
            report("这个版本缺少提醒事项权限说明，请使用完整的应用安装包。")
            return
        }
        let access = EKEventStore.authorizationStatus(for: .reminder)
        if access == .fullAccess { begin(EKEventStore()); return }
        guard access == .notDetermined else { denied(access); return }
        let candidate = EKEventStore()
        store = candidate
        state = .requesting
        send()
        let token = UUID()
        generation = token
        candidate.requestFullAccessToReminders { [weak self] granted, _ in
            Task { @MainActor in
                guard let self, self.running, self.generation == token, let store = self.store else { return }
                let current = EKEventStore.authorizationStatus(for: .reminder)
                if granted && current == .fullAccess { self.begin(store) }
                else if current == .notDetermined { self.disconnect(.error) }
                else { self.denied(current) }
            }
        }
    }

    private func begin(_ source: EKEventStore) {
        store = source
        enabled = true
        UserDefaults.standard.set(true, forKey: Self.preference)
        observe(.EKEventStoreChanged, center: .default, clear: false)
        observe(.NSSystemTimeZoneDidChange, center: .default, clear: true)
        observe(.NSSystemClockDidChange, center: .default, clear: true)
        observe(.NSCalendarDayChanged, center: .default, clear: true)
        observe(NSWorkspace.didWakeNotification, center: NSWorkspace.shared.notificationCenter, clear: true)
        fetch(clear: true)
    }

    private func authorized() -> Bool {
        let access = EKEventStore.authorizationStatus(for: .reminder)
        if access == .fullAccess { return true }
        denied(access)
        return false
    }

    private func denied(_ status: EKAuthorizationStatus) {
        // A privacy reset (or a replacement build) can return an earlier grant
        // to notDetermined. Offer Connect again without prompting on startup.
        switch status {
        case .notDetermined: disconnect(.off)
        case .restricted: disconnect(.restricted)
        default: disconnect(.denied)
        }
    }

    private func disconnect(_ newState: State) {
        UserDefaults.standard.removeObject(forKey: Self.preference)
        releaseStore()
        state = newState
        send()
    }

    private func releaseStore() {
        enabled = false
        deferred?.cancel()
        deferred = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        cancelFetch()
        store = nil
        visible = nil
        nextRefresh = .distantFuture
    }

    private func observe(_ name: Notification.Name, center: NotificationCenter, clear: Bool) {
        // Let the poster return immediately. The main actor performs all work.
        let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor in self?.reloadSoon(clear: clear) }
        }
        observers.append((center, token))
    }

    private func reloadSoon(clear: Bool) {
        guard running, enabled, authorized() else { return }
        cancelFetch()
        if clear && visible != nil { visible = nil; state = .loading; send() }
        guard deferred == nil else { return }
        deferred = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
            self?.deferred = nil
            self?.fetch(clear: false)
        }
    }

    private func cancelFetch() {
        generation = UUID()
        if let fetchToken { store?.cancelFetchRequest(fetchToken) }
        fetchToken = nil
        fetchStarted = nil
    }

    // Opening the panel also requests a refresh. Avoid restarting a pending
    // query on every click, especially for a large collection.
    private func refresh() {
        guard fetchStarted == nil else { tick(); return }
        fetch(clear: visible == nil)
    }

    private func fetch(clear: Bool) {
        guard running, enabled, authorized(), let store else { return }
        deferred?.cancel()
        deferred = nil
        cancelFetch()
        if clear || visible == nil { visible = nil; state = .loading; send() }
        let token = generation
        let local = TimeZone.current
        zone = local
        fetchStarted = ProcessInfo.processInfo.systemUptime
        // Nil bounds select all incomplete reminders, including old overdue
        // ones and dates far ahead. Undated records are skipped before titles.
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        fetchToken = store.fetchReminders(matching: predicate) { @Sendable [weak self] reminders in
            // Do not take EventKit objects across isolation boundaries.
            let projection: UpcomingReminders?
            if let reminders, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess {
                projection = UpcomingReminders.select(
                    reminders, timeZone: local, completed: { $0.isCompleted },
                    due: { $0.dueDateComponents }, title: { $0.title }
                )
            } else { projection = nil }
            Task { @MainActor in self?.received(projection, token: token) }
        }
    }

    private func received(_ snapshot: UpcomingReminders?, token: UUID) {
        guard running, enabled, generation == token, authorized() else { return }
        fetchToken = nil
        fetchStarted = nil
        guard let snapshot else { unavailable(); return }
        let now = Date()
        guard zone == TimeZone.current, now < snapshot.nextChange else {
            reloadSoon(clear: true)
            return
        }
        visible = snapshot
        state = .ready
        nextRefresh = min(snapshot.nextChange, now.addingTimeInterval(300))
        send()
    }

    private func unavailable() {
        state = .error
        visible = nil
        nextRefresh = Date().addingTimeInterval(60)
        send()
    }

    private func send() {
        let rows: [[String: Any]] = visible?.items.map(\.payload) ?? []
        publish(["state": state.rawValue, "enabled": enabled, "items": rows,
                 "total": visible?.total ?? 0, "overdue": visible?.overdue ?? 0,
                 "today": visible?.today ?? 0, "updated": Int(visible?.updated.timeIntervalSince1970 ?? 0)])
    }

    private func openSystemApp(_ identifier: String, name: String) {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: identifier),
              url.resolvingSymlinksInPath().path.hasPrefix("/System/Applications/"),
              Bundle(url: url)?.bundleIdentifier == identifier else {
            report("未找到系统应用“\(name)”。")
            return
        }
        workspace.openApplication(at: url, configuration: .init()) { [weak self] application, error in
            if error != nil || application == nil {
                Task { @MainActor in self?.report("无法打开“\(name)”，请手动打开。") }
            }
        }
    }
}
