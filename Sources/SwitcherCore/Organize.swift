/// 위치 고정(핀). 창 번호로 고정하고, 그 창이 사라지면 같은 앱의 다른 창이 자리를 이어받는다(앱을 다시 켜도 유지).
public struct Pin: Codable, Equatable, Sendable {
    public var bundleID: String
    public var windowNumber: UInt32?

    public init(bundleID: String, windowNumber: UInt32?) {
        self.bundleID = bundleID; self.windowNumber = windowNumber
    }
}

public enum Pinning {
    public struct Result: Equatable, Sendable {
        /// 고정한 칸이 고정 순서대로 앞에, 나머지는 원래 순서
        public let windows: [WindowInfo]
        public let pinned: [WindowID]
        /// 칸 → 그 칸을 잡은 핀의 위치(Config.pins 인덱스)
        public let pinIndex: [WindowID: Int]
    }

    public static func apply(_ pins: [Pin], to list: [WindowInfo]) -> Result {
        var taken: Set<WindowID> = []
        var front: [WindowInfo] = []
        var index: [WindowID: Int] = [:]
        for (k, pin) in pins.enumerated() {
            let candidates = list.filter { !$0.isWindowless && $0.bundleID == pin.bundleID && !taken.contains($0.id) }
            guard let w = candidates.first(where: { pin.windowNumber != nil && $0.windowNumber == pin.windowNumber })
                    ?? candidates.first else { continue }
            taken.insert(w.id)
            front.append(w)
            index[w.id] = k
        }
        return Result(windows: front + list.filter { !taken.contains($0.id) }, pinned: front.map(\.id), pinIndex: index)
    }
}

extension Pinning {
    /// 핀 순서 바꾸기: `from` 자리의 핀(없으면 새 핀)을 `insertion` 자리(그 핀 앞)에 넣는다
    public static func reorder(_ pins: [Pin], dragged: Pin, from: Int?, to insertion: Int) -> [Pin] {
        var p = pins
        var at = insertion
        if let from, p.indices.contains(from) {
            p.remove(at: from)
            if from < at { at -= 1 }
        }
        p.insert(dragged, at: min(max(0, at), p.count))
        return p
    }
}

extension Config {
    /// 이 창의 핀을 켜고 끈다(같은 앱·같은 창 번호 기준)
    public mutating func togglePin(for window: WindowInfo) {
        let before = pins.count
        pins.removeAll { $0.bundleID == window.bundleID && $0.windowNumber == window.windowNumber }
        if pins.count == before { pins.append(Pin(bundleID: window.bundleID, windowNumber: window.windowNumber)) }
    }

    /// 전환 화면에서 숨긴 앱을 뺀 목록
    public func visible(_ list: [WindowInfo]) -> [WindowInfo] {
        list.filter { !hiddenApps.contains($0.bundleID) }
    }
}

extension AutoColorAssigner {
    /// "창마다 다른 색"을 켠 앱: 색 지정이 없는 창 하나는 앱 색을 쓰고, 나머지 창에는 덜 쓰인 색을 창별로 붙인다.
    public static func ensuringWindowColors(for list: [WindowInfo], in config: Config) -> Config {
        var c = config
        for bundle in config.perWindowColorApps {
            let windows = list.filter { $0.bundleID == bundle && !$0.isWindowless && $0.windowNumber != nil }
            let appColor = c.apps[bundle]?.color
            var appColorTaken = appColor != nil
                && windows.contains { c.windowColor(bundleID: bundle, windowNumber: $0.windowNumber) == appColor }
            for w in windows where c.windowColor(bundleID: bundle, windowNumber: w.windowNumber) == nil {
                if !appColorTaken {
                    appColorTaken = true
                    continue
                }
                c.windowColors.append(WindowColor(bundleID: bundle, windowNumber: w.windowNumber!, color: nextColor(in: c)))
            }
        }
        return c
    }
}
