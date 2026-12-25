import AppKit
import ApplicationServices
import SwitcherCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let book = ColorBook(store: ConfigStore(url: ConfigStore.defaultURL))
    private let catalog = WindowCatalog()
    private let tap = HotkeyTap()
    private lazy var controller = SwitcherController(catalog: catalog, book: book)
    private lazy var settings = SettingsWindowController(book: book, catalog: catalog)
    private let status = StatusItem()
    private let guide = PermissionGuide()
    private var permissionTimer: Timer?
    private var started = false
    private var catalogStarted = false
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.onSettings = { [weak self] in self?.settings.show() }
        status.onOpenPermission = { PermissionGuide.openSystemSettings() }
        status.onOpenScreenPermission = {
            ThumbnailStore.requestPermission()
            ThumbnailStore.openSystemSettings()
        }
        status.setScreenPermissionMissing(!CGPreflightScreenCaptureAccess())
        installSignalHandlers()
        registerLoginItemOnFirstRun()
        book.startWatching()
        // 개발용: 설정 창만 띄우고 단축키·권한 요청은 건드리지 않는다
        if CommandLine.arguments.contains("--open-settings") {
            settings.show()
            return
        }
        if AXIsProcessTrusted() {
            startServices()
        } else {
            status.setPermissionMissing(true)
            guide.show()
            // 목록에 ColorTab을 올려 두는 시스템 요청(한 번)
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkPermission() }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NativeSwitcher.restoreIfNeeded()
    }

    private func checkPermission() {
        guard AXIsProcessTrusted() else { return }
        permissionTimer?.invalidate()
        permissionTimer = nil
        guide.close()
        status.setPermissionMissing(false)
        startServices()
    }

    private func startServices() {
        guard !started else { return }
        started = true
        if !catalogStarted {
            catalogStarted = true
            catalog.start()
        }
        tap.isSessionActive = { [weak self] in self?.controller.isActive ?? false }
        tap.handler = { [weak self] input in self?.controller.handle(input) }
        tap.isOutsidePanel = { [weak self] p in self?.controller.isOutsidePanel(p) ?? false }
        if tap.start() {
            NativeSwitcher.setEnabled(false)
            // 창 미리보기용 화면 기록 권한: 목록에 올려 두기만 한다(시스템 요청은 macOS가 한 번만 띄움)
            if !CGPreflightScreenCaptureAccess() { ThumbnailStore.requestPermission() }
        } else {
            // 권한이 막 생긴 직후엔 탭 생성이 잠깐 실패할 수 있다
            started = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.startServices() }
        }
    }

    /// 설치한 앱(.app)을 처음 실행하면 로그인 항목에 등록한다. 이후엔 설정 창 토글을 따른다.
    private func registerLoginItemOnFirstRun() {
        guard Bundle.main.bundlePath.hasSuffix(".app"),
              !FileManager.default.fileExists(atPath: book.store.url.path) else { return }
        let ok = LoginItem.set(true)
        book.update { $0.launchAtLogin = ok }
    }

    /// 종료 신호를 받아도 기본 ⌘Tab 전환기를 되살리고 끝낸다
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { NativeSwitcher.restoreIfNeeded() }
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
