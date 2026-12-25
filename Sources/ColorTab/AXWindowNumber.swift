import ApplicationServices

// 손쉬운 사용 창 요소 → macOS 창 번호(CGWindowID). 비공개 함수지만 AltTab·Rectangle·yabai·Hammerspoon이 오래 써 온 것이다.
// 같은 크기로 겹친 창(최대화한 브라우저 창 두 개 등)은 위치로는 구분할 수 없어 이 번호가 필요하다.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

extension AXUIElement {
    var windowNumber: UInt32? {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(self, &id) == .success, id != 0 else { return nil }
        return id
    }
}
