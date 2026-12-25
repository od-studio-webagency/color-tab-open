import Foundation

// macOS 기본 ⌘Tab 전환기를 켜고 끄는 비공개 함수. 이 프로젝트에서 쓰는 유일한 비공개 API다(AltTab도 같은 방식).
@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ isEnabled: Bool) -> Int32

@MainActor
enum NativeSwitcher {
    private static let commandTab: Int32 = 1
    private static let commandShiftTab: Int32 = 2

    /// ColorTab이 끈 적이 있을 때만 종료하며 되살린다(권한 없이 실행·종료한 경우 다른 앱의 설정을 건드리지 않게)
    private(set) static var disabledByUs = false

    static func setEnabled(_ enabled: Bool) {
        if !enabled { disabledByUs = true }
        _ = CGSSetSymbolicHotKeyEnabled(commandTab, enabled)
        _ = CGSSetSymbolicHotKeyEnabled(commandShiftTab, enabled)
    }
}

extension NativeSwitcher {
    static func restoreIfNeeded() {
        if disabledByUs { setEnabled(true) }
    }
}
