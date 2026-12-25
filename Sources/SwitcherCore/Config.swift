import Foundation

public struct AppColor: Codable, Equatable, Sendable {
    public var color: HexColor
    /// true면 자동 배정된 색, false면 사용자가 직접 고른 색
    public var auto: Bool

    public init(color: HexColor, auto: Bool) {
        self.color = color; self.auto = auto
    }
}

public struct WindowRule: Equatable, Sendable, Identifiable {
    /// 화면 편집용 식별자. 파일에는 쓰지 않는다.
    public var id = UUID()
    public var bundleID: String
    public var titleContains: String
    public var color: HexColor

    public init(bundleID: String, titleContains: String, color: HexColor) {
        self.bundleID = bundleID; self.titleContains = titleContains; self.color = color
    }

    public static func == (a: WindowRule, b: WindowRule) -> Bool {
        a.bundleID == b.bundleID && a.titleContains == b.titleContains && a.color == b.color
    }
}

extension WindowRule: Codable {
    enum CodingKeys: String, CodingKey { case bundleID, titleContains, color }
}

/// 창 하나에 직접 지정한 색. 제목이 바뀌는 창(브라우저 등)을 구분할 때 쓴다. 창이 닫히면 지운다.
public struct WindowColor: Codable, Equatable, Sendable {
    public var bundleID: String
    public var windowNumber: UInt32
    public var color: HexColor

    public init(bundleID: String, windowNumber: UInt32, color: HexColor) {
        self.bundleID = bundleID; self.windowNumber = windowNumber; self.color = color
    }
}

public struct Config: Equatable, Sendable {
    /// 번들 ID → 앱 색
    public var apps: [String: AppColor]
    /// 위에 있는 규칙이 먼저 적용된다
    public var windowRules: [WindowRule]
    public var windowColors: [WindowColor] = []
    /// 위치 고정한 칸(앞에서부터 1, 2, 3…)
    public var pins: [Pin] = []
    /// 전환 화면에 보이지 않을 앱(번들 ID)
    public var hiddenApps: [String] = []
    /// 창마다 다른 색을 자동으로 붙일 앱(번들 ID)
    public var perWindowColorApps: [String] = []
    /// 창 없는 앱이 이 값(MB) 이상 메모리를 쓰면 작은 칸에 표시
    public var memoryWarningMB: Int = 300
    public var launchAtLogin: Bool

    public init(apps: [String: AppColor], windowRules: [WindowRule], launchAtLogin: Bool) {
        self.apps = apps; self.windowRules = windowRules; self.launchAtLogin = launchAtLogin
    }

    public static let empty = Config(apps: [:], windowRules: [], launchAtLogin: false)
}

extension Config: Codable {
    enum CodingKeys: String, CodingKey { case apps, windowRules, windowColors, pins, hiddenApps, perWindowColorApps, memoryWarningMB, launchAtLogin }

    /// 항목 하나가 잘못돼도 그 항목만 버리고 나머지는 살린다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawApps = try c.decodeIfPresent([String: Lossy<AppColor>].self, forKey: .apps) ?? [:]
        apps = rawApps.compactMapValues(\.value)
        let rawRules = try c.decodeIfPresent([Lossy<WindowRule>].self, forKey: .windowRules) ?? []
        windowRules = rawRules.compactMap(\.value)
        let rawWindows = try c.decodeIfPresent([Lossy<WindowColor>].self, forKey: .windowColors) ?? []
        windowColors = rawWindows.compactMap(\.value)
        let rawPins = (try? c.decodeIfPresent([Lossy<Pin>].self, forKey: .pins)) ?? []
        pins = rawPins.compactMap(\.value)
        hiddenApps = (try? c.decodeIfPresent([String].self, forKey: .hiddenApps)) ?? []
        perWindowColorApps = (try? c.decodeIfPresent([String].self, forKey: .perWindowColorApps)) ?? []
        memoryWarningMB = (try? c.decodeIfPresent(Int.self, forKey: .memoryWarningMB)) ?? 300
        launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? false
    }
}

private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension Config {
    /// 닫힌 창의 색 지정을 지운다
    public mutating func pruneWindowColors(keeping live: Set<UInt32>) {
        windowColors.removeAll { !live.contains($0.windowNumber) }
    }

    public func windowColor(bundleID: String, windowNumber: UInt32?) -> HexColor? {
        guard let windowNumber else { return nil }
        return windowColors.first { $0.bundleID == bundleID && $0.windowNumber == windowNumber }?.color
    }
}
