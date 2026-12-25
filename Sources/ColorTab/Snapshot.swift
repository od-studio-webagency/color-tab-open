import AppKit
import SwiftUI
import SwitcherCore

/// 개발용: `--snapshot <png>`로 실행하면 가짜 창 목록으로 전환 화면과 설정 창을
/// 라이트·다크 PNG(`-switcher-light.png` 등)로 저장하고 종료한다. 권한이 필요 없다.
@MainActor
enum Snapshot {
    private struct Fake {
        let path: String, bundleID: String, app: String, title: String
        var windowless = false, minimized = false
    }

    private static let fakes = [
        Fake(path: "/Applications/ChatGPT.app", bundleID: "com.openai.codex", app: "ChatGPT", title: "work · 기획 메모"),
        Fake(path: "/Applications/ChatGPT.app", bundleID: "com.openai.codex", app: "ChatGPT", title: "personal · API 정리"),
        Fake(path: "/Applications/Claude.app", bundleID: "com.anthropic.claudefordesktop", app: "Claude", title: "Claude"),
        Fake(path: "/Applications/Cursor.app", bundleID: "com.todesktop.230313mzl4w4u92", app: "Cursor", title: "color-tab — SwitcherView.swift"),
        Fake(path: "/Applications/Google Chrome.app", bundleID: "com.google.Chrome", app: "Chrome", title: "회의록 - Google Docs", minimized: true),
        Fake(path: "/System/Library/CoreServices/Finder.app", bundleID: "com.apple.finder", app: "Finder", title: "", windowless: true),
        Fake(path: "/System/Applications/Calendar.app", bundleID: "com.apple.iCal", app: "캘린더", title: "", windowless: true),
        Fake(path: "/System/Applications/Preview.app", bundleID: "com.apple.Preview", app: "미리보기", title: "", windowless: true),
        Fake(path: "/System/Applications/Notes.app", bundleID: "com.apple.Notes", app: "메모", title: "", windowless: true),
    ]

    static func run(path: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("colortab-snapshot-\(getpid())")
        let book = ColorBook(store: ConfigStore(url: dir.appendingPathComponent("config.json")))
        book.update { c in
            c.pins = [Pin(bundleID: "com.openai.codex", windowNumber: 100),
                      Pin(bundleID: "com.anthropic.claudefordesktop", windowNumber: 999),
                      Pin(bundleID: "com.apple.Safari", windowNumber: 5)]
            c.windowRules = [
                WindowRule(bundleID: "com.openai.codex", titleContains: "work", color: HexColor("#FDC795")!),
                WindowRule(bundleID: "com.openai.codex", titleContains: "personal", color: HexColor("#00C8B0")!),
            ]
        }
        let windows = fakes.enumerated().map { i, f in
            WindowInfo(id: WindowID(UInt64(i + 1)), pid: Int32(i + 1), bundleID: f.bundleID, appName: f.app,
                       title: f.title, isMinimized: f.minimized, isAppHidden: false, isWindowless: f.windowless,
                       windowNumber: f.windowless ? nil : UInt32(100 + i))
        }
        let colors = book.colors(for: windows)
        let model = SwitcherModel()
        model.tiles = zip(zip(windows, colors), fakes).map { pair, f in
            Tile(window: pair.0, color: pair.1, icon: NSWorkspace.shared.icon(forFile: f.path), pinned: pair.0.id.raw == 1)
        }
        model.selection = 1
        var stats = SystemSummary()
        stats.cpu = 0.569; stats.gpu = 0.55; stats.memory = 0.825; stats.disk = 0.727; stats.thermal = 0
        stats.battery = BatteryState(percent: 71, charging: false); stats.upload = 56_900; stats.download = 1_600_000
        model.system = SystemStats.items(stats)
        // 창 없는 앱 중 하나는 메모리를 많이 쓰는 것으로
        model.memory = Dictionary(uniqueKeysWithValues: windows.map { w in
            (w.pid, UInt64(w.isWindowless ? (w.appName == "캘린더" ? 1600 : 40) : 200 + Int(w.pid) * 70) * 1_048_576)
        })
        for (i, w) in windows.enumerated() where !w.isWindowless && i != 4 {
            model.thumbnails[w.windowNumber!] = fakeWindowImage(seed: i)
        }

        let rows = Dictionary(grouping: fakes, by: \.bundleID).compactMap { id, fs -> AppRow? in
            guard let f = fs.first else { return nil }
            return AppRow(bundleID: id, name: f.app, icon: NSWorkspace.shared.icon(forFile: f.path))
        }.sorted { $0.name < $1.name }
        let settings = SettingsModel(book: book, rows: { rows }, windows: { windows })
        settings.reload()
        settings.selected = "com.openai.codex"

        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let mainCount = windows.filter { !$0.isWindowless }.count
            let cases: [(String, TileLayout, Int, Int?, PaletteView.State?)] = [
                ("icon", .icon, 1, nil, nil), ("thumb", .thumbnails(width: 200), 1, nil, nil),
                ("thumb-hover", .thumbnails(width: 200), 2, 2, nil),
                ("thumb-palette", .thumbnails(width: 200), 2, nil, PaletteView.State(tile: 2, scope: .window, index: 5)),
                ("thumb-drag", .thumbnails(width: 200), 3, nil, nil),
                ("thumb-small-selected", .thumbnails(width: 200), mainCount + 1, mainCount + 1, nil),
            ]
            for (mode, layout, selection, hovered, palette) in cases {
                model.layout = layout
                model.selection = selection
                model.hovered = hovered
                model.palette = palette
                if mode == "thumb-drag" {
                    let g = SwitcherGeometry(mainCount: mainCount, smallCount: windows.count - mainCount,
                                             main: layout.size, small: TileLayout.small, maxWidth: 760)
                    let p = CGPoint(x: g.frames[1].minX + 30, y: g.frames[1].midY + 10)
                    model.drag = SwitcherModel.DragState(from: 3, point: p, insertion: g.insertionIndex(at: p))
                } else {
                    model.drag = nil
                }
                model.geometry = SwitcherGeometry(mainCount: mainCount, smallCount: windows.count - mainCount,
                                                  main: layout.size, small: TileLayout.small,
                                                  maxWidth: layout.thumb == nil ? 900 : 760, minContentWidth: 560)
                let size = model.geometry.size
                let switcher = SwitcherView(model: model)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color(nsColor: .windowBackgroundColor)))
                    .padding(24)
                write(switcher, size: CGSize(width: size.width + 48, height: size.height + 48), appearance: appearance,
                      to: path.replacingOccurrences(of: ".png", with: "-switcher-\(mode)-\(suffix).png"))
            }
            write(SettingsView(model: settings, book: book), size: CGSize(width: 760, height: 520), appearance: appearance,
                  to: path.replacingOccurrences(of: ".png", with: "-settings-\(suffix).png"))
            settings.selected = SettingsModel.pinsTag
            write(SettingsView(model: settings, book: book), size: CGSize(width: 760, height: 520), appearance: appearance,
                  to: path.replacingOccurrences(of: ".png", with: "-settings-pins-\(suffix).png"))
            settings.selected = "com.openai.codex"
            write(PermissionGuideView(), size: CGSize(width: 420, height: 190), appearance: appearance,
                  to: path.replacingOccurrences(of: ".png", with: "-permission-\(suffix).png"))
        }
        try? FileManager.default.removeItem(at: dir)
        exit(0)
    }

    /// 가짜 창 미리보기: 제목 막대와 글줄 몇 개
    private static func fakeWindowImage(seed: Int) -> NSImage {
        let size = NSSize(width: 800, height: 500)
        return NSImage(size: size, flipped: true) { rect in
            NSColor(white: seed % 2 == 0 ? 0.97 : 0.18, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
            NSColor(white: 0.5, alpha: 0.25).setFill()
            NSRect(x: 0, y: 0, width: size.width, height: 44).fill()
            for (j, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                c.setFill(); NSBezierPath(ovalIn: NSRect(x: CGFloat(18 + j * 22), y: 15, width: 13, height: 13)).fill()
            }
            NSColor(white: 0.5, alpha: 0.35).setFill()
            for line in 0..<7 {
                let w = CGFloat(300 + ((seed * 97 + line * 53) % 380))
                NSBezierPath(roundedRect: NSRect(x: 40, y: CGFloat(80 + line * 52), width: w, height: 18), xRadius: 6, yRadius: 6).fill()
            }
            return true
        }
    }

    /// 화면 밖 창에 그려 AppKit 컨트롤까지 포함해 캡처한다
    private static func write<V: View>(_ view: V, size: CGSize, appearance: NSAppearance.Name, to path: String) {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -10000, y: -10000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.backgroundColor = .windowBackgroundColor
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        window.orderOut(nil)
    }
}

/// 개발용: `--dump-windows`로 실행하면 지금 모은 창 목록을 출력하고 종료한다(손쉬운 사용 권한 필요)
@MainActor
enum DumpWindows {
    static func run() {
        guard AXIsProcessTrusted() else { print("손쉬운 사용 권한 없음"); exit(1) }
        let catalog = WindowCatalog()
        catalog.start()
        let (parents, footprints) = MemorySampler.readProcesses()
        let mem = MemoryUsage.totals(roots: catalog.windows.map(\.pid), parents: parents, footprints: footprints)
        for w in catalog.windows {
            print("\(w.id)\tCG \(w.windowNumber.map(String.init) ?? "-")\t\(w.appName)\t\(w.title)\(w.isMinimized ? "\t[최소화]" : "")\(w.isAppHidden ? "\t[숨김]" : "")\(w.isWindowless ? "\t[창 없음] 메모리 \(MemoryUsage.label(mem[w.pid] ?? 0))" : "")")
        }
        exit(0)
    }
}

/// 개발용: `--dump-system`으로 실행하면 시스템 상태 줄을 1초 동안 재서 출력하고 종료한다
@MainActor
enum DumpSystem {
    static func run() {
        let sampler = SystemSampler()
        var last: [StatItem] = []
        sampler.start { last = $0 }
        RunLoop.main.run(until: Date().addingTimeInterval(1.3))
        print(last.map { $0.text + ($0.warn ? "(!)" : "") }.joined(separator: "  ·  "))
        exit(0)
    }
}
