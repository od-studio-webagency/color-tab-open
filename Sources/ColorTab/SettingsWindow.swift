import AppKit
import SwiftUI
import SwitcherCore

struct AppRow: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let icon: NSImage
    var id: String { bundleID }
}

/// 설정 창이 보여 줄 앱 목록과 열린 창을 공급한다(스냅샷에서는 가짜 값으로 바꾼다)
@MainActor
final class SettingsModel: ObservableObject {
    let book: ColorBook
    let rowsProvider: () -> [AppRow]
    let windowsProvider: () -> [WindowInfo]
    @Published var rows: [AppRow] = []
    @Published var openWindows: [WindowInfo] = []
    @Published var selected: String?
    @Published var loginError = false

    /// 왼쪽 목록 맨 위 "고정한 칸" 항목
    static let pinsTag = "__pins__"

    init(book: ColorBook, rows: @escaping () -> [AppRow], windows: @escaping () -> [WindowInfo]) {
        self.book = book
        self.rowsProvider = rows
        self.windowsProvider = windows
    }

    func reload() {
        rows = rowsProvider()
        openWindows = windowsProvider()
        // 실행 중인 앱은 모두 색을 갖고 있게(자동 배정)
        let missing = rows.filter { book.config.apps[$0.bundleID] == nil }
        if !missing.isEmpty {
            book.update { c in for r in missing { c = AutoColorAssigner.ensuringColor(for: r.bundleID, in: c) } }
        }
        if selected != Self.pinsTag, selected == nil || !rows.contains(where: { $0.bundleID == selected }) {
            selected = book.config.pins.isEmpty ? rows.first?.bundleID : Self.pinsTag
        }
    }

    /// 실행 중인 일반 앱 ∪ 직접 지정한 앱 ∪ 규칙이 있는 앱
    static func liveRows(config: Config) -> [AppRow] {
        var rows: [String: AppRow] = [:]
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != getpid() {
            guard let id = app.bundleIdentifier else { continue }
            rows[id] = AppRow(bundleID: id, name: app.localizedName ?? id, icon: app.icon ?? NSImage())
        }
        let saved = config.apps.filter { !$0.value.auto }.map(\.key) + config.windowRules.map(\.bundleID)
        for id in saved where rows[id] == nil {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            rows[id] = AppRow(bundleID: id, name: FileManager.default.displayName(atPath: url.path)
                                .replacingOccurrences(of: ".app", with: ""),
                              icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        return rows.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

@MainActor
final class SettingsWindowController {
    private let model: SettingsModel
    private var window: NSWindow?

    init(book: ColorBook, catalog: WindowCatalog) {
        model = SettingsModel(book: book, rows: { SettingsModel.liveRows(config: book.config) }, windows: { catalog.windows })
    }

    func show() {
        model.reload()
        if window == nil {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 760, height: 520),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "ColorTab 설정"
            w.isReleasedWhenClosed = false
            w.minSize = CGSize(width: 680, height: 440)
            w.contentView = NSHostingView(rootView: SettingsView(model: model, book: model.book))
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var book: ColorBook

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                appList
                Divider()
                if model.selected == SettingsModel.pinsTag {
                    PinListView(book: book, windows: model.openWindows)
                } else if let id = model.selected, let row = model.rows.first(where: { $0.bundleID == id }) {
                    AppDetail(row: row, book: book, windows: model.openWindows.filter { $0.bundleID == id })
                        .id(id)
                } else {
                    Text("왼쪽에서 앱을 고르세요").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            HStack {
                Toggle("로그인 시 자동 실행", isOn: Binding(
                    get: { book.config.launchAtLogin },
                    set: { on in
                        if LoginItem.set(on) { book.update { $0.launchAtLogin = on }; model.loginError = false }
                        else { model.loginError = true }
                    }))
                if model.loginError {
                    Text("로그인 항목을 바꾸지 못했어요. /Applications에 설치된 앱에서 다시 시도해 주세요.")
                        .font(.system(size: 11)).foregroundStyle(.red)
                }
                Stepper(value: Binding(get: { book.config.memoryWarningMB },
                                       set: { v in book.update { $0.memoryWarningMB = v } }),
                        in: 100...4000, step: 100) {
                    Text("창 없는 앱 메모리 표시 기준 \(book.config.memoryWarningMB)MB").font(.system(size: 12))
                }
                .fixedSize()
                .padding(.leading, 12)
                Spacer()
                Text(book.store.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 11)).foregroundStyle(.tertiary).textSelection(.enabled)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .frame(minWidth: 680, minHeight: 440)
    }

    private var appList: some View {
        List(selection: $model.selected) {
            HStack(spacing: 8) {
                Image(systemName: "pin.fill").frame(width: 20)
                Text("고정한 칸")
                Spacer(minLength: 4)
                Text("\(book.config.pins.count)").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .tag(SettingsModel.pinsTag)
            ForEach(model.rows) { row in
                HStack(spacing: 8) {
                    Image(nsImage: row.icon).resizable().frame(width: 20, height: 20)
                    Text(row.name).lineLimit(1)
                    Spacer(minLength: 4)
                    if let tag = tag(for: row.bundleID) {
                        Text(tag).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Swatch(color: book.config.apps[row.bundleID]?.color, size: 14)
                }
                .tag(row.bundleID)
            }
        }
        .listStyle(.sidebar)
        .frame(width: 240)
    }

    private func tag(for id: String) -> String? {
        if book.config.hiddenApps.contains(id) { return "숨김" }
        let rules = book.config.windowRules.filter { $0.bundleID == id }.count
        if rules > 0 { return "규칙 \(rules)" }
        return book.config.apps[id]?.auto == true ? "자동" : nil
    }
}

private struct AppDetail: View {
    let row: AppRow
    @ObservedObject var book: ColorBook
    let windows: [WindowInfo]

    private var appColor: HexColor? { book.config.apps[row.bundleID]?.color }
    private var rules: [WindowRule] { book.config.windowRules.filter { $0.bundleID == row.bundleID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("\(row.name) 앱 색") {
                    HStack(spacing: 6) {
                        ForEach(Palette.entries.indices, id: \.self) { i in
                            let e = Palette.entries[i]
                            Button { setAppColor(e.color) } label: {
                                Swatch(color: e.color, size: 22, selected: appColor == e.color)
                            }
                            .buttonStyle(.plain)
                            .help(e.name)
                        }
                    }
                    HStack(spacing: 12) {
                        ColorPicker("직접 고르기", selection: customColor, supportsOpacity: false)
                        Button("자동으로") { resetToAuto() }
                        if let c = appColor {
                            Text(book.config.apps[row.bundleID]?.auto == true ? "자동 · \(Palette.name(of: c) ?? c.hex)" : (Palette.name(of: c) ?? c.hex))
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                }

                section("전환 화면") {
                    Toggle("창마다 다른 색 자동 지정 (브라우저처럼 창이 여러 개인 앱)", isOn: listBinding(\.perWindowColorApps))
                    Toggle("전환 화면에서 숨기기", isOn: listBinding(\.hiddenApps))
                }

                section("창 제목 규칙 (위에 있는 규칙이 먼저)") {
                    if rules.isEmpty {
                        Text("같은 앱의 창을 제목으로 나눠 다른 색을 줄 수 있어요. 예: 제목에 work가 있으면 살구색")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        List {
                            ForEach(rules) { rule in RuleRow(rule: rule, book: book) }
                                .onMove(perform: moveRules)
                        }
                        .listStyle(.bordered(alternatesRowBackgrounds: false))
                        .frame(height: CGFloat(rules.count) * 34 + 8)
                    }
                    Button("규칙 추가") { addRule() }
                }

                section("지금 열린 \(row.name) 창") {
                    let real = windows.filter { !$0.isWindowless }
                    if real.isEmpty {
                        Text("현재 Space에 열린 창이 없어요").font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        Text("제목이 자주 바뀌는 창(브라우저 등)은 여기서 창마다 색을 고르세요. 창을 닫으면 지정도 지워져요.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    ForEach(real, id: \.id) { w in
                        HStack(spacing: 8) {
                            Swatch(color: ColorResolver.color(for: w, in: book.config) ?? appColor, size: 14)
                            Text(w.title.isEmpty ? "(제목 없음)" : w.title).font(.system(size: 12)).lineLimit(1)
                            Spacer(minLength: 8)
                            if let number = w.windowNumber {
                                WindowColorMenu(book: book, bundleID: row.bundleID, windowNumber: number)
                            }
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            content()
        }
    }

    /// 번들 ID 목록(perWindowColorApps·hiddenApps)에 이 앱을 넣고 빼는 스위치
    private func listBinding(_ key: WritableKeyPath<Config, [String]>) -> Binding<Bool> {
        Binding(get: { book.config[keyPath: key].contains(row.bundleID) },
                set: { on in
                    book.update { c in
                        c[keyPath: key].removeAll { $0 == row.bundleID }
                        if on { c[keyPath: key].append(row.bundleID) }
                    }
                })
    }

    private var customColor: Binding<Color> {
        Binding(get: { (appColor ?? Palette.entries[0].color).swiftUI },
                set: { if let c = HexColor(nsColor: NSColor($0)) { setAppColor(c) } })
    }

    private func setAppColor(_ color: HexColor) {
        book.update { $0.apps[row.bundleID] = AppColor(color: color, auto: false) }
    }

    private func resetToAuto() {
        book.update { c in
            c.apps[row.bundleID] = nil
            c = AutoColorAssigner.ensuringColor(for: row.bundleID, in: c)
        }
    }

    private func addRule() {
        book.update { c in
            let color = AutoColorAssigner.nextColor(in: c)
            c.windowRules.append(WindowRule(bundleID: row.bundleID, titleContains: "", color: color))
        }
    }

    /// 이 앱 규칙들 사이에서만 순서를 바꾸고, 다른 앱 규칙의 자리는 그대로 둔다
    private func moveRules(from source: IndexSet, to destination: Int) {
        book.update { c in
            let slots = c.windowRules.indices.filter { c.windowRules[$0].bundleID == row.bundleID }
            var mine = slots.map { c.windowRules[$0] }
            mine.move(fromOffsets: source, toOffset: destination)
            for (slot, rule) in zip(slots, mine) { c.windowRules[slot] = rule }
        }
    }
}

private struct RuleRow: View {
    let rule: WindowRule
    @ObservedObject var book: ColorBook

    var body: some View {
        HStack(spacing: 8) {
            Text("제목에").font(.system(size: 12))
            TextField("work", text: Binding(
                get: { rule.titleContains },
                set: { text in edit { $0.titleContains = text } }))
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
            Text("포함").font(.system(size: 12))
            Menu {
                ForEach(Palette.entries.indices, id: \.self) { i in
                    Button(Palette.entries[i].name) { edit { $0.color = Palette.entries[i].color } }
                }
            } label: {
                Text(Palette.name(of: rule.color) ?? rule.color.hex)
            }
            .frame(width: 90)
            Swatch(color: rule.color, size: 16)
            Spacer()
            Button { book.update { c in c.windowRules.removeAll { $0.id == rule.id } } } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("규칙 삭제")
        }
        .padding(.vertical, 2)
    }

    private func edit(_ change: (inout WindowRule) -> Void) {
        book.update { c in
            if let i = c.windowRules.firstIndex(where: { $0.id == rule.id }) { change(&c.windowRules[i]) }
        }
    }
}

struct Swatch: View {
    let color: HexColor?
    var size: CGFloat
    var selected = false

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28)
            .fill(color?.swiftUI ?? Color.clear)
            .overlay(RoundedRectangle(cornerRadius: size * 0.28).strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
            .frame(width: size, height: size)
            .padding(2)
            .overlay(RoundedRectangle(cornerRadius: size * 0.28 + 2).strokeBorder(Color.primary, lineWidth: selected ? 2 : 0))
    }
}

/// 창 하나에 색 지정 / 해제
private struct WindowColorMenu: View {
    @ObservedObject var book: ColorBook
    let bundleID: String
    let windowNumber: UInt32

    private var current: HexColor? { book.config.windowColor(bundleID: bundleID, windowNumber: windowNumber) }

    var body: some View {
        Menu {
            Button("앱 색·규칙 따르기") { set(nil) }
            Divider()
            ForEach(Palette.entries.indices, id: \.self) { i in
                Button(Palette.entries[i].name) { set(Palette.entries[i].color) }
            }
        } label: {
            Text(current.map { "이 창: " + (Palette.name(of: $0) ?? $0.hex) } ?? "이 창 색 지정")
        }
        .fixedSize()
    }

    private func set(_ color: HexColor?) {
        book.update { c in
            c.windowColors.removeAll { $0.windowNumber == windowNumber }
            if let color { c.windowColors.append(WindowColor(bundleID: bundleID, windowNumber: windowNumber, color: color)) }
        }
    }
}

/// 고정한 칸 목록: 끌어서 순서 바꾸기, 핀 풀기. 순서가 곧 ⌘Tab 번호(앞에서부터 1, 2, 3…).
private struct PinListView: View {
    @ObservedObject var book: ColorBook
    let windows: [WindowInfo]

    var body: some View {
        let pins = book.config.pins
        let matched = Pinning.apply(pins, to: windows)
        let windowForPin = Dictionary(uniqueKeysWithValues: matched.pinIndex.map { ($0.value, $0.key) })
        VStack(alignment: .leading, spacing: 10) {
            Text("고정한 칸").font(.system(size: 13, weight: .semibold))
            Text("끌어서 순서를 바꾸면 ⌘Tab 화면의 번호도 그 순서가 돼요. ⌘Tab 화면에서 칸을 끌어다 놓거나 ⌘⌥←→로도 바꿀 수 있어요.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if pins.isEmpty {
                Text("아직 고정한 칸이 없어요. ⌘Tab 화면에서 칸의 핀 버튼이나 ⌘P로 고정하세요.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(Array(pins.enumerated()), id: \.offset) { k, pin in
                        PinRow(number: k + 1, pin: pin,
                               window: windowForPin[k].flatMap { id in windows.first { $0.id == id } },
                               color: windowForPin[k].flatMap { id in windows.first { $0.id == id } }
                                   .flatMap { ColorResolver.color(for: $0, in: book.config) } ?? book.config.apps[pin.bundleID]?.color) {
                            book.update { $0.pins.remove(at: k) }
                        }
                    }
                    .onMove { from, to in book.update { $0.pins.move(fromOffsets: from, toOffset: to) } }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct PinRow: View {
    let number: Int
    let pin: Pin
    let window: WindowInfo?
    let color: HexColor?
    let onUnpin: () -> Void

    var body: some View {
        let app = Self.appInfo(pin.bundleID)
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.1)))
            Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
            Swatch(color: color, size: 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button(action: onUnpin) { Image(systemName: "pin.slash") }
                .buttonStyle(.borderless)
                .help("고정 풀기")
        }
        .padding(.vertical, 3)
    }

    private var detail: String {
        guard let window else { return "지금 열린 창 없음 · 앱을 열면 이 자리로" }
        let title = window.title.isEmpty ? "(제목 없음)" : window.title
        return window.windowNumber == pin.windowNumber ? title : "\(title) · 원래 창 대신"
    }

    static func appInfo(_ bundleID: String) -> (name: String, icon: NSImage) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            return (app.localizedName ?? bundleID, app.icon ?? NSImage())
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return (FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                    NSWorkspace.shared.icon(forFile: url.path))
        }
        return (bundleID, NSWorkspace.shared.icon(for: .application))
    }
}
