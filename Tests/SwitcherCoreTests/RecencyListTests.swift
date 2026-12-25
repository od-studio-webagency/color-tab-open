import Testing
@testable import SwitcherCore

private func w(_ id: UInt64) -> WindowInfo {
    WindowInfo(id: WindowID(id), pid: 1, bundleID: "a", appName: "a", title: "\(id)",
               isMinimized: false, isAppHidden: false, isWindowless: false)
}

@Suite struct RecencyListTests {
    @Test func touchedWindowsComeFirstNewestFirst() {
        var r = RecencyList()
        r.touch(WindowID(3)); r.touch(WindowID(1))
        #expect(r.ordered([w(1), w(2), w(3), w(4)]).map(\.id.raw) == [1, 3, 2, 4])
    }

    @Test func retouchMovesToFront() {
        var r = RecencyList()
        r.touch(WindowID(1)); r.touch(WindowID(2)); r.touch(WindowID(1))
        #expect(r.ordered([w(2), w(1)]).map(\.id.raw) == [1, 2])
    }

    @Test func forgetRemoves() {
        var r = RecencyList()
        r.touch(WindowID(1)); r.touch(WindowID(2)); r.forget(WindowID(2))
        #expect(r.ordered([w(2), w(1)]).map(\.id.raw) == [1, 2])
    }

    @Test func historyForMissingWindowsIgnored() {
        var r = RecencyList()
        r.touch(WindowID(9)); r.touch(WindowID(1))
        #expect(r.ordered([w(2), w(1)]).map(\.id.raw) == [1, 2])
    }
}

@Suite struct SwitcherOrderTests {
    private func windowless(_ id: UInt64) -> WindowInfo {
        WindowInfo(id: WindowID(id), pid: Int32(id), bundleID: "a\(id)", appName: "a", title: "",
                   isMinimized: false, isAppHidden: false, isWindowless: true)
    }

    @Test func windowlessGoToBackEvenIfRecent() {
        var r = RecencyList()
        r.touch(WindowID(1)); r.touch(WindowID(10))
        let list = r.switcherOrder([windowless(10), w(1), w(2)], summoned: [])
        #expect(list.map(\.id.raw) == [1, 2, 10])
    }

    @Test func summonedWindowlessLeadTheWindowlessGroup() {
        var r = RecencyList()
        r.touch(WindowID(1)); r.touch(WindowID(10))
        let list = r.switcherOrder([windowless(11), windowless(10), w(1), w(2)], summoned: [WindowID(10)])
        #expect(list.map(\.id.raw) == [1, 2, 10, 11])
    }
}
