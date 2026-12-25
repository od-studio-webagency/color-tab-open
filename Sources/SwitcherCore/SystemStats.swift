import Foundation

/// CPU 누적 틱(모든 코어 합)
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64, system: UInt64, idle: UInt64, nice: UInt64
    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user; self.system = system; self.idle = idle; self.nice = nice
    }
}

public struct BatteryState: Equatable, Sendable {
    public var percent: Int
    public var charging: Bool
    public init(percent: Int, charging: Bool) { self.percent = percent; self.charging = charging }
}

/// 패널 맨 아래 줄 오른쪽에 보여 줄 시스템 상태. 비율은 0~1, 속도는 바이트/초. 모르는 값은 nil.
public struct SystemSummary: Equatable, Sendable {
    public var cpu: Double?
    public var gpu: Double?
    public var memory: Double?
    public var disk: Double?
    /// ProcessInfo.ThermalState 값(0 정상, 1 보통, 2 높음, 3 심각)
    public var thermal: Int?
    /// 가장 뜨거운 센서 온도(°C). 못 읽으면 nil이고, 그때는 열 압박 상태만 보여 준다.
    public var temperature: Double?
    public var battery: BatteryState?
    public var upload: Double?
    public var download: Double?
    public init() {}
}

public struct StatItem: Equatable, Sendable {
    public let text: String
    public let warn: Bool
}

public enum SystemStats {
    /// 두 시점 사이 CPU 사용률(0~1). 시간이 흐르지 않았으면 nil.
    public static func cpuUsage(from a: CPUTicks, to b: CPUTicks) -> Double? {
        let busy = Double((b.user &- a.user) &+ (b.system &- a.system) &+ (b.nice &- a.nice))
        let total = busy + Double(b.idle &- a.idle)
        return total > 0 ? busy / total : nil
    }

    /// 누적 바이트 차이 → 초당 바이트. 카운터가 줄었거나(재설정) 시간이 0이면 nil.
    public static func rate(from a: UInt64, to b: UInt64, seconds: Double) -> Double? {
        guard seconds > 0, b >= a else { return nil }
        return Double(b - a) / seconds
    }

    public static func rateLabel(_ bytesPerSecond: Double) -> String {
        switch bytesPerSecond {
        case ..<1_000: return String(format: "%.0fB/s", bytesPerSecond)
        case ..<1_000_000: return String(format: "%.1fKB/s", bytesPerSecond / 1_000)
        default: return String(format: "%.1fMB/s", bytesPerSecond / 1_000_000)
        }
    }

    static let thermalNames = ["정상", "보통", "높음", "심각"]

    /// 표시 순서: CPU · GPU · 메모리 · 저장 · 열 · 배터리 · 네트워크. 값이 높으면 warn.
    public static func items(_ s: SystemSummary) -> [StatItem] {
        func pct(_ v: Double) -> Int { Int((v * 100).rounded()) }
        var out: [StatItem] = []
        if let v = s.cpu { out.append(StatItem(text: "CPU \(pct(v))%", warn: v >= 0.8)) }
        if let v = s.gpu { out.append(StatItem(text: "GPU \(pct(v))%", warn: v >= 0.8)) }
        if let v = s.memory { out.append(StatItem(text: "메모리 \(pct(v))%", warn: v >= 0.9)) }
        if let v = s.disk { out.append(StatItem(text: "저장 \(pct(v))%", warn: v >= 0.9)) }
        if let c = s.temperature {
            // RunCat처럼 최고 센서 온도. 열 압박이 정상이 아니면 상태를 덧붙인다.
            let state = s.thermal.flatMap { $0 > 0 && thermalNames.indices.contains($0) ? " 열 \(thermalNames[$0])" : nil } ?? ""
            out.append(StatItem(text: String(format: "온도 %.1f°C", c) + state, warn: c >= 85 || (s.thermal ?? 0) >= 2))
        } else if let t = s.thermal, thermalNames.indices.contains(t) {
            out.append(StatItem(text: "열 \(thermalNames[t])", warn: t >= 2))
        }
        if let b = s.battery {
            out.append(StatItem(text: "배터리 \(b.percent)%" + (b.charging ? " 충전 중" : ""), warn: !b.charging && b.percent <= 20))
        }
        let net = [s.upload.map { "↑" + rateLabel($0) }, s.download.map { "↓" + rateLabel($0) }].compactMap { $0 }
        if !net.isEmpty { out.append(StatItem(text: net.joined(separator: " "), warn: false)) }
        return out
    }
}
