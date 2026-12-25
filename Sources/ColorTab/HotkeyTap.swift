import AppKit
import CoreGraphics
import SwitcherCore

/// ⌘Tab과 세션 중 키 입력을 가로챈다. 콜백은 메인 런루프에서 돈다.
/// `handler`가 true를 돌려주면 그 이벤트를 삼킨다.
@MainActor
final class HotkeyTap {
    var isSessionActive: () -> Bool = { false }
    var handler: (SwitcherInput) -> Void = { _ in }
    /// 클릭 위치(화면 좌표, 왼쪽 위 원점)가 전환 패널 밖인지
    var isOutsidePanel: (CGPoint) -> Bool = { _ in false }
    /// 바깥 클릭으로 닫았을 때, 뒤따르는 버튼 떼기도 아래 앱에 넘기지 않는다
    private var swallowMouseUp = false
    private var tap: CFMachPort?

    private enum Key {
        static let tab: Int64 = 48, escape: Int64 = 53
        /// 숫자 키 코드 → 숫자(미국·한국 배열 공통 위치)
        static let digits: [Int64: Int] = [29: 0, 18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
        /// ⌘ + W·M·H·Q: 칸에 바로 하는 일
        static let actions: [Int64: WindowAction] = [13: .close, 46: .minimize, 4: .hide, 12: .quit, 35: .pin]
        static let paint: Int64 = 8          // C
        static let returnKeys: Set<Int64> = [36, 76]
        static let left: Int64 = 123, right: Int64 = 124, down: Int64 = 125, up: Int64 = 126
    }

    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// 손쉬운 사용 권한이 없으면 실패한다
    func start() -> Bool {
        if tap != nil { return true }
        let mouse: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp]
        let mask = mouse.reduce((1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.flagsChanged.rawValue)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: CGEventMask(mask), callback: tapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    fileprivate func process(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // 끊긴 사이 ⌘을 뗐을 수 있다
            if isSessionActive() && !CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) {
                handler(.cmdReleased)
            }
            return false
        case .flagsChanged:
            if isSessionActive() && !event.flags.contains(.maskCommand) { handler(.cmdReleased) }
            return false
        case .keyDown:
            return keyDown(event)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // 전환 화면이 떠 있을 때 바깥을 클릭하면 Esc처럼 닫고, 그 클릭은 아래 앱에 넘기지 않는다
            guard isSessionActive(), isOutsidePanel(event.location) else { return false }
            handler(.dismiss)
            swallowMouseUp = true
            return true
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            guard swallowMouseUp else { return false }
            swallowMouseUp = false
            return true
        default:
            return false
        }
    }

    private func keyDown(_ event: CGEvent) -> Bool {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let cmd = event.flags.contains(.maskCommand)
        let shift = event.flags.contains(.maskShift)
        let active = isSessionActive()
        if code == Key.tab && cmd {
            if active {
                handler(shift ? .shiftTab : .tab)
            } else {
                handler(.cmdTab)
                // ⌘⇧Tab으로 시작하면 맨 끝 칸부터
                if shift { handler(.shiftTab); handler(.shiftTab) }
            }
            return true
        }
        guard active else { return false }
        if !cmd {
            // ⌘ 떼기 이벤트를 놓친 경우: 세션을 끝내고 이 키는 앱에 넘긴다
            handler(.cmdReleased)
            return false
        }
        // ⌘⌥←→: 고정한 칸 순서 옮기기
        if event.flags.contains(.maskAlternate), code == Key.left || code == Key.right {
            handler(.action(.movePin(code == Key.left ? -1 : 1)))
            return true
        }
        if code == Key.paint {
            handler(.action(.paint(shift ? .app : .window)))
            return true
        }
        if Key.returnKeys.contains(code) {
            handler(.confirm)
            return true
        }
        if let action = Key.actions[code] {
            handler(.action(action))
            return true
        }
        if let n = Key.digits[code] {
            handler(.number(n))
            return true
        }
        switch code {
        case Key.escape: handler(.escape)
        case Key.left: handler(.left)
        case Key.right: handler(.right)
        case Key.up: handler(.up)
        case Key.down: handler(.down)
        default: break
        }
        // 세션 중에는 다른 키도 앱에 넘기지 않는다(⌘Q 등 사고 방지)
        return true
    }
}

private func tapCallback(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<HotkeyTap>.fromOpaque(refcon).takeUnretainedValue()
    let swallow = MainActor.assumeIsolated { tap.process(type: type, event: event) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
