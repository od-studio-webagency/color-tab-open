import AppKit
import ApplicationServices
import SwitcherCore

/// 고른 창으로 이동한다. macOS 14부터 백그라운드 앱의 `activate()`는 거절될 수 있어,
/// 손쉬운 사용 API로 앱을 맨 앞에 두고(`kAXFrontmostAttribute`) 창을 올린다.
@MainActor
enum WindowActivator {
    static func activate(_ window: WindowInfo, element: AXUIElement?) {
        guard let app = NSRunningApplication(processIdentifier: window.pid) else { return }
        if app.isHidden { app.unhide() }
        let appElement = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(appElement, 0.2)
        if let element, !window.isWindowless {
            AXUIElementSetMessagingTimeout(element, 0.2)
            if window.isMinimized {
                AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        app.activate()
        // unhide·복원은 비동기라 창이 돌아온 뒤 한 번 더 올린다
        if let element, !window.isWindowless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            }
        }
    }
}
