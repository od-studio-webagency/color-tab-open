import Testing
@testable import SwitcherCore

private func win(_ bundle: String, _ title: String, id: UInt64 = 1) -> WindowInfo {
    WindowInfo(id: WindowID(id), pid: 1, bundleID: bundle, appName: bundle, title: title,
               isMinimized: false, isAppHidden: false, isWindowless: false)
}
private let red = HexColor("#EC1337")!, lime = HexColor("#8CE31D")!, sky = HexColor("#4CC7F0")!
private let custom = HexColor("#123456")!

@Suite struct ColorResolverTests {
    var config: Config {
        var c = Config.empty
        c.apps["codex"] = AppColor(color: red, auto: false)
        c.windowRules = [
            WindowRule(bundleID: "codex", titleContains: "WORK", color: lime),
            WindowRule(bundleID: "codex", titleContains: "work personal", color: sky),
            WindowRule(bundleID: "other", titleContains: "personal", color: custom),
            WindowRule(bundleID: "codex", titleContains: "", color: custom),
        ]
        return c
    }

    @Test func ruleBeatsAppColorIgnoringCase() {
        #expect(ColorResolver.color(for: win("codex", "work · 메모"), in: config) == lime)
    }

    @Test func firstMatchingRuleWins() {
        #expect(ColorResolver.color(for: win("codex", "work personal"), in: config) == lime)
    }

    @Test func otherAppsRulesIgnored() {
        #expect(ColorResolver.color(for: win("codex", "personal 작업"), in: config) == red)
    }

    @Test func emptyRuleTextNeverMatches() {
        #expect(ColorResolver.color(for: win("codex", "아무 창"), in: config) == red)
    }

    @Test func emptyTitleUsesAppColor() {
        #expect(ColorResolver.color(for: win("codex", ""), in: config) == red)
    }

    @Test func unknownAppHasNoColor() {
        #expect(ColorResolver.color(for: win("new", "x"), in: config) == nil)
    }
}

@Suite struct AutoColorAssignerTests {
    @Test func emptyConfigStartsWithFirstPaletteColor() {
        #expect(AutoColorAssigner.nextColor(in: .empty) == red)
    }

    @Test func skipsUsedColors() {
        var c = Config.empty
        c.apps["a"] = AppColor(color: red, auto: true)
        #expect(AutoColorAssigner.nextColor(in: c) == lime)
    }

    @Test func countsRuleColorsAndManualColors() {
        var c = Config.empty
        c.apps["a"] = AppColor(color: red, auto: false)
        c.windowRules = [WindowRule(bundleID: "a", titleContains: "x", color: lime)]
        #expect(AutoColorAssigner.nextColor(in: c) == sky)
    }

    @Test func ignoresColorsOutsidePalette() {
        var c = Config.empty
        c.apps["a"] = AppColor(color: custom, auto: false)
        #expect(AutoColorAssigner.nextColor(in: c) == red)
    }

    @Test func cyclesWhenAllUsedOnce() {
        var c = Config.empty
        for (i, e) in Palette.entries.enumerated() { c.apps["app\(i)"] = AppColor(color: e.color, auto: true) }
        #expect(AutoColorAssigner.nextColor(in: c) == red)
        c.apps["more"] = AppColor(color: red, auto: true)
        #expect(AutoColorAssigner.nextColor(in: c) == lime)
    }

    @Test func ensuringColorAssignsOnceAndKeepsExisting() {
        let c1 = AutoColorAssigner.ensuringColor(for: "a", in: .empty)
        #expect(c1.apps["a"] == AppColor(color: red, auto: true))
        let c2 = AutoColorAssigner.ensuringColor(for: "a", in: c1)
        #expect(c2 == c1)
        let c3 = AutoColorAssigner.ensuringColor(for: "b", in: c2)
        #expect(c3.apps["b"]?.color == lime)
    }
}

@Suite struct WindowColorTests {
    private func numbered(_ n: UInt32?, title: String = "work") -> WindowInfo {
        WindowInfo(id: WindowID(1), pid: 1, bundleID: "browser", appName: "Browser", title: title,
                   isMinimized: false, isAppHidden: false, isWindowless: false, windowNumber: n)
    }

    var config: Config {
        var c = Config.empty
        c.apps["browser"] = AppColor(color: red, auto: true)
        c.windowRules = [WindowRule(bundleID: "browser", titleContains: "work", color: lime)]
        c.windowColors = [WindowColor(bundleID: "browser", windowNumber: 42, color: sky)]
        return c
    }

    @Test func exactWindowColorBeatsRulesAndApp() {
        #expect(ColorResolver.color(for: numbered(42), in: config) == sky)
    }

    @Test func otherWindowsFallBack() {
        #expect(ColorResolver.color(for: numbered(7), in: config) == lime)
        #expect(ColorResolver.color(for: numbered(nil, title: "x"), in: config) == red)
    }

    @Test func windowColorOfOtherAppIgnored() {
        var c = config
        c.windowColors = [WindowColor(bundleID: "other", windowNumber: 42, color: custom)]
        #expect(ColorResolver.color(for: numbered(42), in: c) == lime)
    }

    @Test func assignerCountsWindowColors() {
        var c = Config.empty
        c.windowColors = [WindowColor(bundleID: "a", windowNumber: 1, color: red)]
        #expect(AutoColorAssigner.nextColor(in: c) == lime)
    }

    @Test func pruneKeepsOnlyLiveWindows() {
        var c = config
        c.windowColors.append(WindowColor(bundleID: "browser", windowNumber: 99, color: lime))
        c.pruneWindowColors(keeping: [42])
        #expect(c.windowColors.map(\.windowNumber) == [42])
    }
}
