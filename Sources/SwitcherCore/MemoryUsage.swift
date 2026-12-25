import Foundation

/// 앱 하나가 쓰는 메모리 = 앱 프로세스 + 그 자식·손자 프로세스(Electron 보조 프로세스 등)의 합
public enum MemoryUsage {
    public static func totals(roots: [Int32], parents: [Int32: Int32], footprints: [Int32: UInt64]) -> [Int32: UInt64] {
        var children: [Int32: [Int32]] = [:]
        for (child, parent) in parents { children[parent, default: []].append(child) }
        var result: [Int32: UInt64] = [:]
        for root in roots {
            var seen: Set<Int32> = []
            var stack = [root]
            var sum: UInt64 = 0
            while let pid = stack.popLast() {
                guard seen.insert(pid).inserted else { continue }
                sum += footprints[pid] ?? 0
                stack.append(contentsOf: children[pid] ?? [])
            }
            result[root] = sum
        }
        return result
    }

    /// 412MB, 1.5GB
    public static func label(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        return mb >= 1024 ? String(format: "%.1fGB", mb / 1024) : String(format: "%.0fMB", mb)
    }

    /// 칸 배지용: 412M, 1.5G
    public static func shortLabel(_ bytes: UInt64) -> String {
        String(label(bytes).dropLast())
    }
}
