import AppKit
import ApplicationServices
import SwitcherCore

/// 전환 화면에서 칸에 바로 하는 일: 창 닫기·최소화, 앱 숨기기·종료
@MainActor
enum WindowActions {
    static func perform(_ action: WindowAction, on window: WindowInfo, element: AXUIElement?) {
        let app = NSRunningApplication(processIdentifier: window.pid)
        switch action {
        case .close:
            // 창의 닫기 버튼을 누른다(저장 확인이 필요하면 앱이 물어본다)
            guard let element, let raw = element.copy(kAXCloseButtonAttribute) else { return }
            AXUIElementPerformAction(raw as! AXUIElement, kAXPressAction as CFString)
        case .minimize:
            guard let element else { return }
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        case .hide:
            app?.hide()
        case .quit:
            app?.terminate()
        case .pin, .paint, .movePin:
            break
        }
    }
}

extension WindowInfo {
    func with(minimized: Bool? = nil, hidden: Bool? = nil) -> WindowInfo {
        WindowInfo(id: id, pid: pid, bundleID: bundleID, appName: appName, title: title,
                   isMinimized: minimized ?? isMinimized, isAppHidden: hidden ?? isAppHidden,
                   isWindowless: isWindowless, windowNumber: windowNumber)
    }
}

/// 마우스를 올린 칸의 버튼 위치. 그리기(SwitcherView)와 클릭 판정(HitView)이 같이 쓴다.
enum TileButtons {
    static let size: CGFloat = 18
    static let smallSize: CGFloat = 16
    static let gap: CGFloat = 3
    /// 번호 배지 크기·여백(오른쪽 위)
    static let badge: CGFloat = 20
    static let inset: CGFloat = 12

    /// 마우스를 올린 칸의 버튼. macOS 창처럼 왼쪽 위에 닫기·최소화·종료(신호등 순서),
    /// 오른쪽 위에 ColorTab 기능(팔레트·핀, 맨 끝은 번호).
    static func rects(for frame: CGRect, small: Bool) -> [(action: WindowAction, rect: CGRect)] {
        if small {
            return [(.quit, CGRect(x: frame.minX + 1, y: frame.minY + 1, width: smallSize, height: smallSize))]
        }
        var result: [(WindowAction, CGRect)] = []
        // 왼쪽도 오른쪽 번호와 같은 여백, 세로는 번호 배지 가운데에 맞춘다
        var x = frame.minX + inset
        let y = frame.minY + inset + (badge - size) / 2
        for action in [WindowAction.close, .minimize, .quit] {
            result.append((action, CGRect(x: x, y: y, width: size, height: size)))
            x += size + gap
        }
        if let pin = pinRect(for: frame) {
            result.append((.pin, pin))
            // 가장 작은 칸에서는 왼쪽 버튼과 겹치지 않게 팔레트 버튼을 빼고 ⌘C로만
            if frame.width >= 160 {
                result.append((.paint(.window), CGRect(x: pin.minX - 4 - size, y: pin.minY, width: size, height: size)))
            }
        }
        return result
    }

    /// 번호 배지 자리(오른쪽 위 끝)
    static func numberRect(for frame: CGRect) -> CGRect {
        CGRect(x: frame.maxX - inset - badge, y: frame.minY + inset, width: badge, height: badge)
    }

    /// 번호 왼쪽 핀 자리(좁은 칸은 없음 — ⌘P로)
    static func pinRect(for frame: CGRect) -> CGRect? {
        guard frame.width >= 140 else { return nil }
        let n = numberRect(for: frame)
        return CGRect(x: n.minX - 4 - size, y: n.minY + (badge - size) / 2, width: size, height: size)
    }

    static func symbol(_ action: WindowAction, active: Bool = false) -> String {
        switch action {
        case .close: return "xmark"
        case .minimize: return "minus"
        case .hide: return "eye.slash"
        case .quit: return "power"
        case .pin: return active ? "pin.slash" : "pin"
        case .paint: return "paintpalette.fill"
        case .movePin(let d): return d < 0 ? "arrow.left" : "arrow.right"
        }
    }

    static func help(_ action: WindowAction) -> String {
        switch action {
        case .close: return "창 닫기 (⌘W)"
        case .minimize: return "최소화 (⌘M)"
        case .hide: return "앱 숨기기 (⌘H)"
        case .quit: return "앱 종료 (⌘Q)"
        case .pin: return "위치 고정 켜기·끄기 (⌘P)"
        case .paint: return "색 지정 (⌘C 이 창, ⌘⇧C 앱 전체)"
        case .movePin: return "고정 순서 옮기기 (⌘⌥←→)"
        }
    }
}
