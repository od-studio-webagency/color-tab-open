import Foundation
import Testing
@testable import SwitcherCore

@Suite struct SystemStatsTests {
    @Test func cpuUsageFromTickDelta() {
        let a = CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let b = CPUTicks(user: 160, system: 70, idle: 920, nice: 0)
        // 바쁜 80 / 전체 150
        #expect(abs(SystemStats.cpuUsage(from: a, to: b)! - 80.0 / 150.0) < 0.0001)
        #expect(SystemStats.cpuUsage(from: b, to: b) == nil)
    }

    @Test func rateFromByteDeltaIgnoresReset() {
        #expect(SystemStats.rate(from: 1_000, to: 3_000, seconds: 2) == 1_000)
        #expect(SystemStats.rate(from: 5_000, to: 100, seconds: 1) == nil)
        #expect(SystemStats.rate(from: 1, to: 2, seconds: 0) == nil)
    }

    @Test func rateLabels() {
        #expect(SystemStats.rateLabel(512) == "512B/s")
        #expect(SystemStats.rateLabel(56_900) == "56.9KB/s")
        #expect(SystemStats.rateLabel(1_600_000) == "1.6MB/s")
    }

    @Test func summaryTextsAndWarnings() {
        var s = SystemSummary()
        s.cpu = 0.569; s.gpu = 0.85; s.memory = 0.825; s.disk = 0.727
        s.thermal = 0; s.battery = BatteryState(percent: 71, charging: false)
        s.upload = 56_900; s.download = 1_600_000
        let items = SystemStats.items(s)
        #expect(items.map(\.text) == ["CPU 57%", "GPU 85%", "메모리 83%", "저장 73%", "열 정상", "배터리 71%", "↑56.9KB/s ↓1.6MB/s"])
        #expect(items.map(\.warn) == [false, true, false, false, false, false, false])
    }

    @Test func warningsForMemoryDiskThermalBattery() {
        var s = SystemSummary()
        s.memory = 0.95; s.disk = 0.93; s.thermal = 2; s.battery = BatteryState(percent: 15, charging: false)
        #expect(SystemStats.items(s).map(\.warn) == [true, true, true, true])
        s.battery = BatteryState(percent: 15, charging: true)
        #expect(SystemStats.items(s).last?.text == "배터리 15% 충전 중")
        #expect(SystemStats.items(s).last?.warn == false)
    }

    @Test func missingValuesOmitted() {
        #expect(SystemStats.items(SystemSummary()).isEmpty)
        var s = SystemSummary()
        s.download = 2_000
        #expect(SystemStats.items(s).map(\.text) == ["↓2.0KB/s"])
    }

    @Test func temperatureShownLikeRunCat() {
        var s = SystemSummary()
        s.temperature = 62.63; s.thermal = 0
        #expect(SystemStats.items(s).map(\.text) == ["온도 62.6°C"])
        #expect(SystemStats.items(s).first?.warn == false)
    }

    @Test func temperatureWithPressureAndWarning() {
        var s = SystemSummary()
        s.temperature = 88.04; s.thermal = 1
        #expect(SystemStats.items(s).first == StatItem(text: "온도 88.0°C 열 보통", warn: true))
        s.temperature = 70; s.thermal = 2
        #expect(SystemStats.items(s).first == StatItem(text: "온도 70.0°C 열 높음", warn: true))
    }

    @Test func thermalStateFallbackWithoutSensor() {
        var s = SystemSummary()
        s.thermal = 0
        #expect(SystemStats.items(s).map(\.text) == ["열 정상"])
    }
}
