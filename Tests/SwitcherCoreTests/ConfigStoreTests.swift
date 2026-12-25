import Foundation
import Testing
@testable import SwitcherCore

@Suite struct ConfigStoreTests {
    let dir: URL
    let store: ConfigStore

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = ConfigStore(url: dir.appendingPathComponent("config.json"))
    }

    @Test func missingFileIsEmpty() {
        #expect(store.load() == .empty)
    }

    @Test func roundTrip() throws {
        var c = Config.empty
        c.apps["com.openai.codex"] = AppColor(color: HexColor("#FDC795")!, auto: false)
        c.windowRules = [WindowRule(bundleID: "com.openai.codex", titleContains: "personal", color: HexColor("#00C8B0")!)]
        c.launchAtLogin = true
        try store.save(c)
        #expect(store.load() == c)
    }

    @Test func savedFileUsesHexStrings() throws {
        var c = Config.empty
        c.apps["a"] = AppColor(color: HexColor("#EC1337")!, auto: true)
        try store.save(c)
        let text = try String(contentsOf: store.url, encoding: .utf8)
        #expect(text.contains("\"#EC1337\""))
        #expect(!text.contains("\"id\""))
    }

    @Test func brokenFileIsBackedUp() throws {
        try "not json".write(to: store.url, atomically: true, encoding: .utf8)
        #expect(store.load() == .empty)
        let backup = dir.appendingPathComponent("config.broken.json")
        #expect(try String(contentsOf: backup, encoding: .utf8) == "not json")
        #expect(!FileManager.default.fileExists(atPath: store.url.path))
    }

    @Test func badColorDropsOnlyThatEntry() throws {
        let json = """
        {
          "apps": { "good": { "color": "#EC1337", "auto": true }, "bad": { "color": "#12", "auto": false } },
          "windowRules": [
            { "bundleID": "x", "titleContains": "a", "color": "nope" },
            { "bundleID": "x", "titleContains": "b", "color": "#8CE31D" }
          ]
        }
        """
        try json.write(to: store.url, atomically: true, encoding: .utf8)
        let c = store.load()
        #expect(Array(c.apps.keys) == ["good"])
        #expect(c.windowRules.map(\.titleContains) == ["b"])
        #expect(c.launchAtLogin == false)
    }
}

@Suite struct ConfigWindowColorTests {
    @Test func windowColorsRoundTripAndOldFilesLoad() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        let store = ConfigStore(url: url)
        try #"{"apps":{},"windowRules":[]}"#.write(to: url, atomically: true, encoding: .utf8)
        #expect(store.load().windowColors.isEmpty)
        var c = Config.empty
        c.windowColors = [WindowColor(bundleID: "browser", windowNumber: 42, color: HexColor("#00C8B0")!)]
        try store.save(c)
        #expect(store.load() == c)
    }
}
