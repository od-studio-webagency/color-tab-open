import Foundation
import Testing
@testable import SwitcherCore

@Suite struct MemoryUsageTests {
    let MB: UInt64 = 1024 * 1024

    @Test func sumsAppAndAllDescendants() {
        // 100(앱) ← 101 ← 102(손자), 200(다른 앱) ← 201
        let parents: [Int32: Int32] = [101: 100, 102: 101, 201: 200, 100: 1, 200: 1]
        let fp: [Int32: UInt64] = [100: 100 * MB, 101: 50 * MB, 102: 25 * MB, 200: 10 * MB, 201: 5 * MB, 1: 999 * MB]
        let t = MemoryUsage.totals(roots: [100, 200], parents: parents, footprints: fp)
        #expect(t[100] == 175 * MB)
        #expect(t[200] == 15 * MB)
    }

    @Test func missingFootprintCountsZero() {
        let t = MemoryUsage.totals(roots: [5], parents: [6: 5], footprints: [6: 3 * MB])
        #expect(t[5] == 3 * MB)
    }

    @Test func cycleSafe() {
        let t = MemoryUsage.totals(roots: [1], parents: [1: 2, 2: 1], footprints: [1: MB, 2: MB])
        #expect(t[1] == 2 * MB)
    }

    @Test func labels() {
        #expect(MemoryUsage.label(412 * MB) == "412MB")
        #expect(MemoryUsage.label(1536 * MB) == "1.5GB")
        #expect(MemoryUsage.shortLabel(412 * MB) == "412M")
        #expect(MemoryUsage.shortLabel(1536 * MB) == "1.5G")
    }

    @Test func thresholdDefaultAndRoundTrip() throws {
        #expect(Config.empty.memoryWarningMB == 300)
        let d = try JSONDecoder().decode(Config.self, from: Data(#"{"memoryWarningMB": 500}"#.utf8))
        #expect(d.memoryWarningMB == 500)
        let old = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        #expect(old.memoryWarningMB == 300)
    }
}
