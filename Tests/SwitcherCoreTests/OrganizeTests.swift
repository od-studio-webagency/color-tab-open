import Foundation
import Testing
@testable import SwitcherCore

private func win(_ id: UInt64, _ bundle: String, number: UInt32?, windowless: Bool = false) -> WindowInfo {
    WindowInfo(id: WindowID(id), pid: Int32(id), bundleID: bundle, appName: bundle, title: "t\(id)",
               isMinimized: false, isAppHidden: false, isWindowless: windowless, windowNumber: number)
}

@Suite struct PinTests {
    @Test func pinnedWindowsComeFirstInPinOrder() {
        let list = [win(1, "a", number: 10), win(2, "b", number: 20), win(3, "c", number: 30)]
        let pins = [Pin(bundleID: "c", windowNumber: 30), Pin(bundleID: "a", windowNumber: 10)]
        let r = Pinning.apply(pins, to: list)
        #expect(r.windows.map(\.id.raw) == [3, 1, 2])
        #expect(r.pinned == [WindowID(3), WindowID(1)])
    }

    @Test func closedPinnedWindowFallsBackToSameApp() {
        let list = [win(1, "a", number: 11), win(2, "b", number: 20), win(3, "a", number: 12)]
        let pins = [Pin(bundleID: "a", windowNumber: 99)]
        let r = Pinning.apply(pins, to: list)
        #expect(r.windows.first?.id.raw == 1)
    }

    @Test func eachWindowTakenOnce() {
        let list = [win(1, "a", number: 11), win(2, "a", number: 12)]
        let pins = [Pin(bundleID: "a", windowNumber: 12), Pin(bundleID: "a", windowNumber: 99)]
        let r = Pinning.apply(pins, to: list)
        #expect(r.windows.map(\.id.raw) == [2, 1])
        #expect(r.pinned.count == 2)
    }

    @Test func windowlessNeverPinned() {
        let list = [win(1, "a", number: nil, windowless: true), win(2, "b", number: 20)]
        let r = Pinning.apply([Pin(bundleID: "a", windowNumber: nil)], to: list)
        // 고정할 창이 없으면 순서는 그대로
        #expect(r.windows.map(\.id.raw) == [1, 2])
        #expect(r.pinned.isEmpty)
    }

    @Test func togglePin() {
        var c = Config.empty
        c.togglePin(for: win(1, "a", number: 10))
        #expect(c.pins == [Pin(bundleID: "a", windowNumber: 10)])
        c.togglePin(for: win(1, "a", number: 10))
        #expect(c.pins.isEmpty)
    }
}

@Suite struct PerWindowAutoColorTests {
    @Test func firstWindowKeepsAppColorOthersGetNewColors() {
        var c = Config.empty
        c.apps["br"] = AppColor(color: Palette.entries[0].color, auto: true)
        c.perWindowColorApps = ["br"]
        let list = [win(1, "br", number: 10), win(2, "br", number: 20), win(3, "other", number: 30)]
        let out = AutoColorAssigner.ensuringWindowColors(for: list, in: c)
        #expect(out.windowColor(bundleID: "br", windowNumber: 10) == nil)
        let second = out.windowColor(bundleID: "br", windowNumber: 20)
        #expect(second != nil && second != Palette.entries[0].color)
        #expect(out.windowColors.count == 1)
    }

    @Test func appWithoutColorYetStillKeepsOneWindowOnAppColor() {
        var c = Config.empty
        c.perWindowColorApps = ["br"]
        let list = [win(1, "br", number: 10), win(2, "br", number: 20)]
        #expect(AutoColorAssigner.ensuringWindowColors(for: list, in: c).windowColors.count == 1)
    }

    @Test func untouchedWhenOptionOff() {
        var c = Config.empty
        c.apps["br"] = AppColor(color: Palette.entries[0].color, auto: true)
        let list = [win(1, "br", number: 10), win(2, "br", number: 20)]
        #expect(AutoColorAssigner.ensuringWindowColors(for: list, in: c) == c)
    }

    @Test func existingWindowColorsKept() {
        var c = Config.empty
        c.apps["br"] = AppColor(color: Palette.entries[0].color, auto: true)
        c.perWindowColorApps = ["br"]
        c.windowColors = [WindowColor(bundleID: "br", windowNumber: 20, color: Palette.entries[5].color)]
        let list = [win(1, "br", number: 10), win(2, "br", number: 20)]
        #expect(AutoColorAssigner.ensuringWindowColors(for: list, in: c) == c)
    }
}

@Suite struct HiddenAppTests {
    @Test func hiddenAppsFiltered() {
        var c = Config.empty
        c.hiddenApps = ["b"]
        let list = [win(1, "a", number: 1), win(2, "b", number: 2)]
        #expect(c.visible(list).map(\.id.raw) == [1])
    }

    @Test func newFieldsRoundTripAndDefault() throws {
        let decoded = try JSONDecoder().decode(Config.self, from: Data(#"{"apps":{}}"#.utf8))
        #expect(decoded.pins.isEmpty && decoded.hiddenApps.isEmpty && decoded.perWindowColorApps.isEmpty)
        var c = Config.empty
        c.pins = [Pin(bundleID: "a", windowNumber: 3)]
        c.hiddenApps = ["x"]
        c.perWindowColorApps = ["y"]
        let again = try JSONDecoder().decode(Config.self, from: try JSONEncoder().encode(c))
        #expect(again == c)
    }
}

@Suite struct PinReorderTests {
    let a = Pin(bundleID: "a", windowNumber: 1), b = Pin(bundleID: "b", windowNumber: 2), c = Pin(bundleID: "c", windowNumber: 3)
    let d = Pin(bundleID: "d", windowNumber: 4)

    @Test func moveForward() {
        // a b c 에서 a를 c 앞(삽입 위치 2)으로 → b a c
        #expect(Pinning.reorder([a, b, c], dragged: a, from: 0, to: 2) == [b, a, c])
    }

    @Test func moveToEnd() {
        #expect(Pinning.reorder([a, b, c], dragged: a, from: 0, to: 3) == [b, c, a])
    }

    @Test func moveBackward() {
        #expect(Pinning.reorder([a, b, c], dragged: c, from: 2, to: 0) == [c, a, b])
    }

    @Test func newPinInserted() {
        #expect(Pinning.reorder([a, b], dragged: d, from: nil, to: 1) == [a, d, b])
    }

    @Test func insertionClamped() {
        #expect(Pinning.reorder([a], dragged: d, from: nil, to: 9) == [a, d])
    }
}
