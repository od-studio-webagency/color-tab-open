import AppKit
import SwitcherCore

/// 키 입력 → SwitcherSession → 패널·창 이동. 세션이 시작될 때 창 목록을 고정해 두고 그 목록으로만 움직인다.
/// 목록은 "최근순 기본 목록(base)"에 핀을 적용해 만든다. 창 닫기·핀 등으로 바뀌면 base를 고치고 다시 만든다.
@MainActor
final class SwitcherController {
    private let catalog: WindowCatalog
    private let book: ColorBook
    private let panel = SwitcherPanel()
    let thumbnails = ThumbnailStore()
    private let memory = MemorySampler()
    private let system = SystemSampler()
    private var layout = TileLayout.icon
    private var geometry: SwitcherGeometry?
    private var session = SwitcherSession()
    /// 최근순(숨긴 앱 제외) 목록
    private var base: [WindowInfo] = []
    /// 핀을 적용해 화면에 보이는 순서
    private var items: [WindowInfo] = []
    private var pinIndex: [WindowID: Int] = [:]
    private var colors: [HexColor] = []
    private var timer: Timer?
    private var cmdWatch: Timer?

    init(catalog: WindowCatalog, book: ColorBook) {
        self.catalog = catalog
        self.book = book
        panel.onHover = { [weak self] i in self?.handle(.hover(i)) }
        panel.onClick = { [weak self] i in self?.handle(.click(i)) }
        panel.onButton = { [weak self] action, i in self?.handle(.button(action, i)) }
        panel.onPickColor = { [weak self] k in self?.handle(.pickColor(k)) }
        panel.onDismissPalette = { [weak self] in self?.handle(.escape) }
        panel.onDrag = { [weak self] from, point in self?.dragMoved(from: from, to: point) }
        panel.onDrop = { [weak self] from, point in self?.dropped(from: from, at: point) }
        panel.onExit = { [weak self] in self?.handle(.mouseLeft) }
    }

    var isActive: Bool { session.isActive }

    /// 전환 패널 바깥 클릭인지(패널이 아직 안 떴으면 어디든 바깥)
    func isOutsidePanel(_ p: CGPoint) -> Bool {
        !panel.contains(globalPoint: p)
    }

    func handle(_ input: SwitcherInput) {
        if !session.isActive && input == .cmdTab { begin() }
        for effect in session.handle(input) { run(effect) }
    }

    private func begin() {
        // 닫힌 창의 색 지정·썸네일 정리
        let live = WindowCatalog.liveWindowNumbers()
        book.pruneWindowColors(keeping: live)
        thumbnails.prune(keeping: live)

        base = book.config.visible(catalog.windows)
        rebuild()
        // 핀이 앞에 와도 처음 고르는 칸은 "직전 창"(최근순 두 번째)
        session.initialSelection = base.count > 1 ? items.firstIndex { $0.id == base[1].id } : nil

        // 패널이 뜨기 전(0.15초)부터 미리보기를 찍기 시작한다
        if let thumb = layout.thumb {
            let numbers = items.filter { !$0.isMinimized && !$0.isWindowless }.compactMap(\.windowNumber)
            thumbnails.refresh(numbers, pixelWidth: thumb.width * 2) { [weak self] number, image in
                self?.panel.model.thumbnails[number] = image
            }
        }
        // 앱 메모리: 백그라운드에서 읽고 도착하면 표시(패널은 기다리지 않음)
        panel.model.memoryWarning = UInt64(max(0, book.config.memoryWarningMB)) * 1_048_576
        let pids = Array(Set(items.map(\.pid)))
        memory.totals(for: pids) { [weak self] totals in
            self?.panel.model.memory = totals
        }
        // 시스템 상태: 세션 동안만 1초마다(첫 값은 패널이 뜰 때)
        panel.model.system = []
        system.start { [weak self] items in self?.panel.model.system = items }
        startCmdWatch()
    }

    /// base + 핀 → items, 칸 배치, 세션 칸 수
    private func rebuild() {
        let pinned = Pinning.apply(book.config.pins, to: base)
        items = pinned.windows
        pinIndex = pinned.pinIndex
        let mainCount = items.filter { !$0.isWindowless }.count
        let fit = TileLayout.fitting(mainCount: mainCount, smallCount: items.count - mainCount,
                                     in: SwitcherPanel.mouseScreen().visibleFrame, thumbnails: thumbnails.hasPermission)
        layout = fit.layout
        geometry = fit.geometry
        session.count = items.count
        session.columns = fit.geometry.mainColumns
        session.mainCount = mainCount
        // 지금 쓰던 창(최근순 첫 번째)의 칸: 마우스를 패널 밖으로 빼면 여기로
        session.homeIndex = base.first.flatMap { home in items.firstIndex { $0.id == home.id } }
    }

    /// 안전장치: ⌘ 떼기 이벤트를 어떤 이유로든 놓쳐도 세션이 끝나게.
    /// 정상적인 ⌘ 떼기는 HotkeyTap이 즉시 처리하고, 이건 0.5초 동안 계속 ⌘이 없을 때만 동작하는 대비책이다.
    private func startCmdWatch() {
        cmdWatch?.invalidate()
        var missingSince: Date?
        cmdWatch = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.session.isActive else { return }
                if CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) {
                    missingSince = nil
                } else if let since = missingSince {
                    if Date().timeIntervalSince(since) >= 0.5 { self.handle(.cmdReleased) }
                } else {
                    missingSince = Date()
                }
            }
        }
    }

    private func run(_ effect: SwitcherEffect) {
        switch effect {
        case .startTimer(let delay):
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.handle(.timerFired) }
            }
        case .showPanel:
            refreshPanel()
        case .updateSelection(let i):
            panel.model.selection = i
        case .activate(let i):
            finish()
            guard items.indices.contains(i) else { return }
            let w = items[i]
            WindowActivator.activate(w, element: catalog.element(for: w.id))
            catalog.noteActivated(w)
        case .cancel:
            finish()
        case .perform(let action, let i):
            perform(action, at: i)
        case .showPalette(let tile, let scope, let index):
            panel.model.palette = PaletteView.State(tile: tile, scope: scope, index: index)
        case .updatePalette(let index):
            panel.model.palette?.index = index
        case .hidePalette:
            panel.model.palette = nil
        case .applyColor(let tile, let scope, let index):
            applyColor(Palette.entries[index].color, to: tile, scope: scope)
        }
    }

    private func refreshPanel() {
        colors = book.colors(for: items)
        panel.model.tiles = zip(items, colors).map { w, c in
            Tile(window: w, color: c, icon: catalog.icon(for: w.pid) ?? NSWorkspace.shared.icon(for: .application),
                 pinned: pinIndex[w.id] != nil)
        }
        panel.model.layout = layout
        if let geometry { panel.model.geometry = geometry }
        panel.model.thumbnails = thumbnails.images
        panel.model.selection = session.selection
        if session.isPanelVisible { panel.show() }
    }

    /// 칸에 창 닫기·최소화·숨기기·종료·핀·팔레트를 하고, 세션은 이어 가며 목록만 고친다
    private func perform(_ action: WindowAction, at i: Int) {
        guard items.indices.contains(i) else { return }
        let target = items[i]
        switch action {
        case .paint(let scope):
            let current = colors.indices.contains(i) ? colors[i] : book.color(for: target)
            let index = Palette.entries.firstIndex { $0.color == current } ?? 0
            for e in session.openPalette(tile: i, scope: scope, index: index) { run(e) }
            return
        case .pin:
            book.update { c in
                if let k = pinIndex[target.id] { c.pins.remove(at: k) } else { c.togglePin(for: target) }
            }
            rebuild()
            if let j = items.firstIndex(where: { $0.id == target.id }) { _ = session.select(index: j) }
            refreshPanel()
            return
        case .movePin(let delta):
            // 옆 칸도 고정돼 있을 때만, 그 핀과 자리를 바꾼다
            let j = i + delta
            guard let k = pinIndex[target.id], items.indices.contains(j), let k2 = pinIndex[items[j].id] else { return }
            let pins = book.config.pins
            book.update { $0.pins = Pinning.reorder(pins, dragged: pins[k], from: k, to: delta > 0 ? k2 + 1 : k2) }
            rebuild()
            if let n = items.firstIndex(where: { $0.id == target.id }) { _ = session.select(index: n) }
            refreshPanel()
            return
        case .close, .minimize, .hide, .quit:
            WindowActions.perform(action, on: target, element: catalog.element(for: target.id))
        }
        var removedIDs: Set<WindowID> = []
        switch action {
        case .close: removedIDs = [target.id]
        case .quit: removedIDs = Set(items.filter { $0.pid == target.pid }.map(\.id))
        case .minimize: base = base.map { $0.id == target.id ? $0.with(minimized: true) : $0 }
        case .hide: base = base.map { $0.pid == target.pid ? $0.with(hidden: true) : $0 }
        default: break
        }
        if !removedIDs.isEmpty {
            let indices = Set(items.indices.filter { removedIDs.contains(items[$0].id) })
            let mainRemoved = indices.filter { !items[$0].isWindowless }.count
            base.removeAll { removedIDs.contains($0.id) }
            let selectedID = items.indices.contains(session.selection) ? items[session.selection].id : nil
            let effects = session.remove(indices: indices, mainRemoved: mainRemoved)
            if effects.contains(.cancel) {
                finish()
                return
            }
            rebuild()
            // 남은 칸 중 같은 창을 계속 고르고, 지워졌으면 세션이 정한 자리
            if let selectedID, let j = items.firstIndex(where: { $0.id == selectedID }) { _ = session.select(index: j) }
        } else {
            rebuild()
        }
        panel.model.hovered = nil
        refreshPanel()
    }

    // MARK: 끌어다 놓아 핀 순서 바꾸기

    private func dragMoved(from: Int, to point: CGPoint) {
        guard session.isActive, let geometry else { return }
        panel.model.hovered = nil
        panel.model.drag = SwitcherModel.DragState(from: from, point: point, insertion: geometry.insertionIndex(at: point))
    }

    /// 고정 구역(앞쪽 핀 칸들) 안에 놓으면 그 자리로 고정 순서를 바꾼다(고정 안 된 칸은 그 자리에 새로 고정).
    /// 고정 구역 밖: 고정된 칸은 맨 뒤 핀으로, 고정 안 된 칸은 그대로.
    private func dropped(from: Int, at point: CGPoint) {
        panel.model.drag = nil
        guard session.isActive, let geometry, items.indices.contains(from) else { return }
        let insertion = geometry.insertionIndex(at: point)
        let w = items[from]
        let pins = book.config.pins
        let current = pinIndex[w.id]
        let pinnedCount = items.prefix { pinIndex[$0.id] != nil }.count
        var updated = pins
        if insertion > pinnedCount {
            if let k = current { updated = Pinning.reorder(pins, dragged: pins[k], from: k, to: pins.count) }
        } else {
            // 화면의 놓일 자리 → 설정의 핀 위치(지금 안 보이는 핀이 섞여 있을 수 있음)
            let target = insertion < pinnedCount ? pinIndex[items[insertion].id]!
                : (pinnedCount > 0 ? pinIndex[items[pinnedCount - 1].id]! + 1 : 0)
            let pin = current.map { pins[$0] } ?? Pin(bundleID: w.bundleID, windowNumber: w.windowNumber)
            updated = Pinning.reorder(pins, dragged: pin, from: current, to: target)
        }
        if updated != pins {
            book.update { $0.pins = updated }
            rebuild()
            if let j = items.firstIndex(where: { $0.id == w.id }) { _ = session.select(index: j) }
        }
        refreshPanel()
    }

    private func applyColor(_ color: HexColor, to tile: Int, scope: ColorScope) {
        guard items.indices.contains(tile) else { return }
        let w = items[tile]
        book.update { c in
            if scope == .window, let number = w.windowNumber {
                c.windowColors.removeAll { $0.windowNumber == number }
                c.windowColors.append(WindowColor(bundleID: w.bundleID, windowNumber: number, color: color))
            } else {
                c.apps[w.bundleID] = AppColor(color: color, auto: false)
            }
        }
        refreshPanel()
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        cmdWatch?.invalidate()
        cmdWatch = nil
        panel.model.palette = nil
        panel.model.hovered = nil
        panel.model.drag = nil
        system.stop()
        panel.hide()
    }
}
