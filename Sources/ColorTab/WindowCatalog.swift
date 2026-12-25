import AppKit
import ApplicationServices
import SwitcherCore

/// 실행 중인 일반 앱의 창을 손쉬운 사용 API로 미리 모아 두고, 변경 알림이 올 때마다 그 앱만 다시 읽는다.
/// ⌘Tab을 누르면 모아 둔 목록에서 현재 Space에 있는 창만 골라 최근순으로 돌려준다.
@MainActor
final class WindowCatalog {
    fileprivate struct Tracked {
        let element: AXUIElement
        let id: WindowID
        var title: String
        var isMinimized: Bool
        var frame: CGRect
        /// macOS 창 번호(CGWindowID)
        var number: UInt32?
    }

    fileprivate final class AppEntry {
        let app: NSRunningApplication
        let element: AXUIElement
        var observer: AXObserver?
        var windows: [Tracked] = []
        let windowlessID: WindowID

        init(app: NSRunningApplication, windowlessID: WindowID) {
            self.app = app
            self.element = AXUIElementCreateApplication(app.processIdentifier)
            self.windowlessID = windowlessID
            AXUIElementSetMessagingTimeout(element, 0.1)
        }
    }

    private var apps: [pid_t: AppEntry] = [:]
    /// 최근 활성화된 앱이 앞
    private var appOrder: [pid_t] = []
    private var recency = RecencyList()
    /// 사용자가 ColorTab에서 직접 고른 "창 없음" 칸. 이것만 최근 순서에 들어가고 나머지 창 없음 칸은 맨 뒤.
    private var summoned: Set<WindowID> = []
    private var nextID: UInt64 = 1
    private var workspaceTokens: [NSObjectProtocol] = []
    var onChange: () -> Void = {}

    // MARK: - 시작

    func start() {
        // 창 요소에도 적용되도록 전역 응답 제한을 건다(느린 앱이 메인 스레드와 키 입력을 붙잡지 않게)
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.1)
        for app in NSWorkspace.shared.runningApplications { add(app) }
        seedOrderFromScreen()
        let nc = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ body: @escaping @MainActor (NSRunningApplication) -> Void) {
            workspaceTokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                MainActor.assumeIsolated { body(app) }
            })
        }
        on(NSWorkspace.didLaunchApplicationNotification) { [weak self] app in
            // 실행 직후엔 창이 아직 없을 수 있어 잠시 뒤 한 번 더 읽는다
            self?.add(app)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.refresh(app.processIdentifier) }
        }
        on(NSWorkspace.didTerminateApplicationNotification) { [weak self] app in self?.remove(app.processIdentifier) }
        on(NSWorkspace.didActivateApplicationNotification) { [weak self] app in self?.activated(app) }
        on(NSWorkspace.didHideApplicationNotification) { [weak self] _ in self?.onChange() }
        on(NSWorkspace.didUnhideApplicationNotification) { [weak self] app in self?.refresh(app.processIdentifier) }
    }

    // MARK: - 조회

    /// 전환 화면에 보여 줄 칸 목록(최근순)
    var windows: [WindowInfo] {
        let onScreen = Set(cgWindows([.optionOnScreenOnly, .excludeDesktopElements]).map(\.number))
        var list: [WindowInfo] = []
        let pids = appOrder + apps.keys.filter { !appOrder.contains($0) }.sorted()
        for pid in pids {
            guard let entry = apps[pid] else { continue }
            let app = entry.app
            let name = app.localizedName ?? app.bundleIdentifier ?? "?"
            let bundleID = app.bundleIdentifier ?? "pid.\(pid)"
            for i in entry.windows.indices where entry.windows[i].number == nil {
                entry.windows[i].number = entry.windows[i].element.windowNumber
            }
            let visible = entry.windows.filter { w in
                w.isMinimized || app.isHidden || (w.number.map(onScreen.contains) ?? false)
            }
            if entry.windows.isEmpty {
                list.append(WindowInfo(id: entry.windowlessID, pid: pid, bundleID: bundleID, appName: name,
                                       title: "", isMinimized: false, isAppHidden: app.isHidden, isWindowless: true))
            }
            for w in visible {
                list.append(WindowInfo(id: w.id, pid: pid, bundleID: bundleID, appName: name, title: w.title,
                                       isMinimized: w.isMinimized, isAppHidden: app.isHidden, isWindowless: false,
                                       windowNumber: w.number))
            }
        }
        return recency.switcherOrder(list, summoned: summoned)
    }

    func element(for id: WindowID) -> AXUIElement? {
        for entry in apps.values {
            if let w = entry.windows.first(where: { $0.id == id }) { return w.element }
        }
        return nil
    }

    func icon(for pid: pid_t) -> NSImage? {
        apps[pid]?.app.icon
    }

    /// 전환 직후 최근 순서를 바로 반영한다(포커스 알림을 기다리지 않음)
    func noteActivated(_ window: WindowInfo) {
        if window.isWindowless { summoned.insert(window.id) }
        recency.touch(window.id)
        moveToFront(window.pid)
    }

    // MARK: - 앱 추가·제거

    private func add(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != getpid(), apps[pid] == nil else { return }
        let entry = AppEntry(app: app, windowlessID: newID())
        apps[pid] = entry
        observe(entry)
        readWindows(entry)
        if app.isActive { moveToFront(pid) }
        onChange()
    }

    private func remove(_ pid: pid_t) {
        guard let entry = apps.removeValue(forKey: pid) else { return }
        for w in entry.windows { recency.forget(w.id) }
        recency.forget(entry.windowlessID)
        summoned.remove(entry.windowlessID)
        if let obs = entry.observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
        appOrder.removeAll { $0 == pid }
        onChange()
    }

    private func activated(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        if apps[pid] == nil { add(app) }
        moveToFront(pid)
        // 바로 읽으면 올라오기 전의 창이 기록될 수 있다
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.touchFocusedWindow(pid) }
    }

    private func moveToFront(_ pid: pid_t) {
        appOrder.removeAll { $0 == pid }
        appOrder.insert(pid, at: 0)
    }

    private func newID() -> WindowID {
        defer { nextID += 1 }
        return WindowID(nextID)
    }

    // MARK: - 창 읽기

    func refresh(_ pid: pid_t) {
        guard let entry = apps[pid] else { return }
        readWindows(entry)
        onChange()
    }

    private func readWindows(_ entry: AppEntry) {
        guard let elements = entry.element.copy(kAXWindowsAttribute) as? [AXUIElement] else { return }
        var next: [Tracked] = []
        for el in elements {
            let subrole = el.copy(kAXSubroleAttribute) as? String
            let minimized = el.copy(kAXMinimizedAttribute) as? Bool ?? false
            guard subrole == kAXStandardWindowSubrole as String || minimized else { continue }
            let old = entry.windows.first(where: { CFEqual($0.element, el) })
            let id = old?.id ?? newID()
            next.append(Tracked(element: el, id: id, title: el.copy(kAXTitleAttribute) as? String ?? "",
                                isMinimized: minimized, frame: el.frame ?? .zero, number: old?.number ?? el.windowNumber))
            if !entry.windows.contains(where: { $0.id == id }) { observeWindow(el, in: entry) }
        }
        for old in entry.windows where !next.contains(where: { $0.id == old.id }) { recency.forget(old.id) }
        // 창이 생기면 "창 없음" 칸은 사라진다. 나중에 창을 다 닫으면 다시 맨 뒤에서 시작하게 불러낸 기록을 지운다.
        if !next.isEmpty { summoned.remove(entry.windowlessID); recency.forget(entry.windowlessID) }
        entry.windows = next
    }

    private func touchFocusedWindow(_ pid: pid_t) {
        guard let entry = apps[pid] else { return }
        // 창 없이 활성화된 앱(알림 등으로 뒤에서 잠깐 활성화)은 순서에 반영하지 않는다
        guard let raw = entry.element.copy(kAXFocusedWindowAttribute) else { return }
        let focused = raw as! AXUIElement
        if !entry.windows.contains(where: { CFEqual($0.element, focused) }) { readWindows(entry) }
        if let w = entry.windows.first(where: { CFEqual($0.element, focused) }) { recency.touch(w.id) }
        onChange()
    }

    // MARK: - 알림

    private func observe(_ entry: AppEntry) {
        var observer: AXObserver?
        guard AXObserverCreate(entry.app.processIdentifier, axCallback, &observer) == .success, let observer else { return }
        entry.observer = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        registerAppNotifications(entry, attempt: 0)
    }

    /// 막 실행된 앱은 등록이 실패할 수 있어 잠시 뒤 다시 시도한다(최대 10번)
    private func registerAppNotifications(_ entry: AppEntry, attempt: Int) {
        guard let observer = entry.observer, apps[entry.app.processIdentifier] === entry else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var failed = false
        for n in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification] {
            let r = AXObserverAddNotification(observer, entry.element, n as CFString, refcon)
            if r != .success && r != .notificationAlreadyRegistered { failed = true }
        }
        guard failed, attempt < 10 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.registerAppNotifications(entry, attempt: attempt + 1)
            self?.refresh(entry.app.processIdentifier)
        }
    }

    private func observeWindow(_ el: AXUIElement, in entry: AppEntry) {
        guard let observer = entry.observer else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXUIElementDestroyedNotification, kAXTitleChangedNotification, kAXWindowMiniaturizedNotification,
                  kAXWindowDeminiaturizedNotification] {
            AXObserverAddNotification(observer, el, n as CFString, refcon)
        }
    }

    fileprivate func handle(notification: String, element: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        switch notification {
        case kAXFocusedWindowChangedNotification:
            touchFocusedWindow(pid)
        default:
            refresh(pid)
        }
    }

    // MARK: - 현재 Space 판별

    /// 지금 존재하는 모든 창 번호(다른 Space·최소화 포함)
    static func liveWindowNumbers() -> Set<UInt32> {
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return Set(list.compactMap { $0[kCGWindowNumber as String] as? UInt32 })
    }

    fileprivate struct CGWin { let number: UInt32; let pid: pid_t; let frame: CGRect }

    /// 일반 창(layer 0)의 번호·pid·위치. 창 제목은 쓰지 않는다. 앞쪽 창이 먼저 온다.
    private func cgWindows(_ options: CGWindowListOption) -> [CGWin] {
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let number = info[kCGWindowNumber as String] as? UInt32,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let b = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b) else { return nil }
            return CGWin(number: number, pid: pid, frame: rect)
        }
    }

    /// 처음 실행할 때 화면 앞뒤 순서로 최근 순서를 대신 채운다
    private func seedOrderFromScreen() {
        var seen: [WindowID] = []
        var pids: [pid_t] = []
        for item in cgWindows([.optionOnScreenOnly, .excludeDesktopElements]) {
            guard let entry = apps[item.pid] else { continue }
            if !pids.contains(item.pid) { pids.append(item.pid) }
            if let w = entry.windows.first(where: { $0.number == item.number }), !seen.contains(w.id) {
                seen.append(w.id)
            }
        }
        for id in seen.reversed() { recency.touch(id) }
        appOrder = pids
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier { moveToFront(front) }
    }
}

private func axCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let catalog = Unmanaged<WindowCatalog>.fromOpaque(refcon).takeUnretainedValue()
    let name = notification as String
    MainActor.assumeIsolated { catalog.handle(notification: name, element: element) }
}

extension AXUIElement {
    func copy(_ attribute: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    var frame: CGRect? {
        guard let p = copy(kAXPositionAttribute), let s = copy(kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
}

extension CGRect {
    func isClose(to other: CGRect, tolerance: CGFloat = 2) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}
