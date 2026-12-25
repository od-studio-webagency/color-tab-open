import Darwin
import Foundation
import IOKit
import IOKit.ps
import SwitcherCore

/// 시스템 상태(CPU·GPU·메모리·저장 공간·열·배터리·네트워크). ⌘Tab 세션 동안만 1초마다 읽고, 평소엔 쉬는다.
/// CPU와 네트워크는 두 시점의 차이라서 시작할 때 기준값을 먼저 잡고 0.15초 뒤 첫 값을 낸다.
@MainActor
final class SystemSampler {
    private struct Raw {
        let time: TimeInterval
        let ticks: CPUTicks?
        let inBytes: UInt64
        let outBytes: UInt64
        var summary: SystemSummary
    }

    /// 센서 목록은 한 번만 만들어 두고 다시 쓴다(MeasureThread에서만 접근)
    nonisolated(unsafe) private static var sensors: TemperatureSensors?
    private var previous: Raw?
    private var timer: Timer?
    private var generation = 0

    func start(onUpdate: @escaping @MainActor ([StatItem]) -> Void) {
        stop()
        generation += 1
        let gen = generation
        read { [weak self] raw in
            self?.previous = raw
            // 첫 값은 패널이 뜨는 시점(0.15초)에, 그다음은 1초마다
            self?.timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { _ in
                MainActor.assumeIsolated {
                    self?.tick(gen, onUpdate)
                    self?.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                        MainActor.assumeIsolated { self?.tick(gen, onUpdate) }
                    }
                }
            }
        }
    }

    func stop() {
        generation += 1
        timer?.invalidate()
        timer = nil
        previous = nil
    }

    private func tick(_ gen: Int, _ onUpdate: @escaping @MainActor ([StatItem]) -> Void) {
        read { [weak self] raw in
            guard let self, gen == self.generation else { return }
            var s = raw.summary
            if let p = self.previous {
                let dt = raw.time - p.time
                if let a = p.ticks, let b = raw.ticks { s.cpu = SystemStats.cpuUsage(from: a, to: b) }
                s.download = SystemStats.rate(from: p.inBytes, to: raw.inBytes, seconds: dt)
                s.upload = SystemStats.rate(from: p.outBytes, to: raw.outBytes, seconds: dt)
            }
            self.previous = raw
            onUpdate(SystemStats.items(s))
        }
    }

    private func read(_ done: @escaping @MainActor (Raw) -> Void) {
        MeasureThread.shared.run {
            let net = Self.networkBytes()
            var s = SystemSummary()
            s.gpu = Self.gpuUsage()
            s.memory = Self.memoryUsage()
            s.disk = Self.diskUsage()
            s.thermal = ProcessInfo.processInfo.thermalState.rawValue
            if Self.sensors == nil { Self.sensors = TemperatureSensors() }
            s.temperature = Self.sensors?.hottest()
            s.battery = Self.battery()
            let raw = Raw(time: ProcessInfo.processInfo.systemUptime, ticks: Self.cpuTicks(),
                          inBytes: net.in, outBytes: net.out, summary: s)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(raw) } }
        }
    }

    // MARK: - 읽기(모두 공개 API)

    nonisolated private static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        return CPUTicks(user: UInt64(t.0), system: UInt64(t.1), idle: UInt64(t.2), nice: UInt64(t.3))
    }

    /// 활동 모니터와 같은 기준: (앱 메모리 + 와이어드 + 압축) / 실제 메모리
    nonisolated private static func memoryUsage() -> Double? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &vm) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let page = UInt64(vm_kernel_page_size)
        let app = UInt64(vm.internal_page_count) - min(UInt64(vm.internal_page_count), UInt64(vm.purgeable_count))
        let used = (app + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * page
        return min(1, Double(used) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    nonisolated private static func diskUsage() -> Double? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity, total > 0, let free = v.volumeAvailableCapacityForImportantUsage else { return nil }
        return max(0, min(1, 1 - Double(free) / Double(total)))
    }

    nonisolated private static func battery() -> BatteryState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let charging = (d[kIOPSIsChargingKey] as? Bool) ?? false
            return BatteryState(percent: Int((Double(cur) / Double(max) * 100).rounded()), charging: charging || onAC)
        }
        return nil
    }

    /// Apple Silicon·인텔 GPU의 IOAccelerator 사용률
    nonisolated private static func gpuUsage() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any] else { continue }
            if let u = (stats["Device Utilization %"] as? Int) ?? (stats["GPU Activity(%)"] as? Int) {
                best = Swift.max(best ?? 0, Double(u) / 100)
            }
        }
        return best
    }

    /// 루프백을 뺀 모든 네트워크 인터페이스의 누적 받은·보낸 바이트(64비트 카운터)
    nonisolated private static func networkBytes() -> (in: UInt64, out: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return (0, 0) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let m = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if m.ifm_flags & IFF_LOOPBACK == 0 {
                        inBytes &+= m.ifm_data.ifi_ibytes
                        outBytes &+= m.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return (inBytes, outBytes)
    }
}
