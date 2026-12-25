import AppKit

@MainActor
final class StatusItem: NSObject {
    var onSettings: () -> Void = {}
    var onOpenPermission: () -> Void = {}
    var onOpenScreenPermission: () -> Void = {}
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let permissionItem = NSMenuItem(title: "손쉬운 사용 권한 열기…", action: #selector(openPermission), keyEquivalent: "")
    private let screenItem = NSMenuItem(title: "창 미리보기 켜기(화면 기록 권한)…", action: #selector(openScreenPermission), keyEquivalent: "")

    override init() {
        super.init()
        let menu = NSMenu()
        let settings = NSMenuItem(title: "설정…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        permissionItem.target = self
        permissionItem.isHidden = true
        menu.addItem(settings)
        menu.addItem(permissionItem)
        screenItem.target = self
        screenItem.isHidden = true
        menu.addItem(screenItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "ColorTab 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        setPermissionMissing(false)
    }

    func setPermissionMissing(_ missing: Bool) {
        let name = missing ? "exclamationmark.triangle" : "rectangle.on.rectangle"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "ColorTab")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = missing ? "ColorTab: 손쉬운 사용 권한이 필요해요" : "ColorTab"
        permissionItem.isHidden = !missing
    }

    /// 화면 기록 권한이 없으면 메뉴에 "창 미리보기 켜기"를 보여 준다
    func setScreenPermissionMissing(_ missing: Bool) {
        screenItem.isHidden = !missing
    }

    @objc private func openScreenPermission() { onOpenScreenPermission() }
    @objc private func openSettings() { onSettings() }
    @objc private func openPermission() { onOpenPermission() }
}
