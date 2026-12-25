import Darwin
import Foundation
import SwitcherCore

/// 앱별 메모리(자식 프로세스 포함)를 백그라운드에서 읽는다. 결과는 5초 동안 다시 쓴다.
/// 이 맥의 모든 프로세스를 읽어도 수 ms라 패널을 기다리게 하지 않는다.
@MainActor
final class MemorySampler {
    private var cached: (at: Date, totals: [Int32: UInt64])?
    private var running = false

    func totals(for roots: [Int32], completion: @escaping @MainActor ([Int32: UInt64]) -> Void) {
        guard !roots.isEmpty else { return }
        if let cached, Date().timeIntervalSince(cached.at) < 5, roots.allSatisfy({ cached.totals[$0] != nil }) {
            completion(cached.totals)
            return
        }
        guard !running else { return }
        running = true
        DispatchQueue.global(qos: .userInitiated).async {
            let (parents, footprints) = Self.readProcesses()
            let totals = MemoryUsage.totals(roots: roots, parents: parents, footprints: footprints)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.running = false
                    self.cached = (Date(), totals)
                    completion(totals)
                }
            }
        }
    }

    /// 모든 프로세스의 부모 pid와 실제 메모리(phys_footprint)
    nonisolated static func readProcesses() -> ([Int32: Int32], [Int32: UInt64]) {
        var pids = [pid_t](repeating: 0, count: 8192)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var parents: [Int32: Int32] = [:]
        var footprints: [Int32: UInt64] = [:]
        for pid in pids.prefix(max(0, n)) where pid > 0 {
            var bsd = proc_bsdinfo()
            if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 {
                parents[pid] = Int32(bsd.pbi_ppid)
            }
            var info = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &info) { p in
                p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            if r == 0 { footprints[pid] = info.ri_phys_footprint }
        }
        return (parents, footprints)
    }
}
