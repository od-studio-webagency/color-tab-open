/// 앱 쪽에서 창 요소를 처음 볼 때 붙이는 일련번호
public struct WindowID: Hashable, Sendable, CustomStringConvertible {
    public let raw: UInt64
    public init(_ raw: UInt64) { self.raw = raw }
    public var description: String { "#\(raw)" }
}

/// 전환 화면의 칸 하나. 창이 없는 앱은 `isWindowless` 칸 하나로 나타낸다.
public struct WindowInfo: Hashable, Sendable {
    public let id: WindowID
    public let pid: Int32
    public let bundleID: String
    public let appName: String
    /// 창이 없는 앱이거나 제목이 없는 창이면 빈 문자열
    public let title: String
    public let isMinimized: Bool
    public let isAppHidden: Bool
    public let isWindowless: Bool
    /// macOS 창 번호(CGWindowID). 창이 살아 있는 동안 바뀌지 않아 창별 색·썸네일의 기준이 된다. 모르면 nil.
    public let windowNumber: UInt32?

    public init(id: WindowID, pid: Int32, bundleID: String, appName: String, title: String,
                isMinimized: Bool, isAppHidden: Bool, isWindowless: Bool, windowNumber: UInt32? = nil) {
        self.id = id; self.pid = pid; self.bundleID = bundleID; self.appName = appName; self.title = title
        self.isMinimized = isMinimized; self.isAppHidden = isAppHidden; self.isWindowless = isWindowless
        self.windowNumber = windowNumber
    }
}
