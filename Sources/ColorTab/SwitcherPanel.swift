import AppKit
import SwiftUI
import SwitcherCore

/// 포커스를 빼앗지 않는 전환 화면 패널. 마우스가 있는 화면 가운데에 띄운다.
@MainActor
final class SwitcherPanel {
    let model = SwitcherModel()
    var onHover: (Int) -> Void = { _ in }
    var onClick: (Int) -> Void = { _ in }
    var onButton: (WindowAction, Int) -> Void = { _, _ in }
    var onPickColor: (Int) -> Void = { _ in }
    var onDismissPalette: () -> Void = {}
    var onDrag: (Int, CGPoint) -> Void = { _, _ in }
    var onDrop: (Int, CGPoint) -> Void = { _, _ in }
    var onExit: () -> Void = {}

    private lazy var panel: NSPanel = makePanel()
    private var hitView: HitView!

    var isVisible: Bool { panel.isVisible }

    func show() {
        let screen = Self.mouseScreen()
        let size = model.geometry.size
        let vf = screen.visibleFrame
        let origin = CGPoint(x: (vf.midX - size.width / 2).rounded(), y: (vf.midY - size.height / 2).rounded())
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        hitView.geometry = model.geometry
        hitView.model = model
        panel.orderFrontRegardless()
    }

    /// 화면 좌표(CG, 왼쪽 위 원점)의 점이 패널 안인지. 패널이 안 떠 있으면 false.
    func contains(globalPoint p: CGPoint) -> Bool {
        guard panel.isVisible, let primary = NSScreen.screens.first else { return false }
        let cocoa = CGPoint(x: p.x, y: primary.frame.maxY - p.y)
        return panel.frame.contains(cocoa)
    }

    func hide() {
        panel.orderOut(nil)
    }

    static func mouseScreen() -> NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func makePanel() -> NSPanel {
        let p = NonKeyPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.acceptsMouseMovedEvents = true

        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 16
        effect.layer?.masksToBounds = true

        let host = NSHostingView(rootView: SwitcherView(model: model))
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)

        let hit = HitView()
        hit.translatesAutoresizingMaskIntoConstraints = false
        hit.onHover = { [weak self] i in self?.onHover(i) }
        hit.onClick = { [weak self] i in self?.onClick(i) }
        hit.onButton = { [weak self] a, i in self?.onButton(a, i) }
        hit.onPickColor = { [weak self] k in self?.onPickColor(k) }
        hit.onDismissPalette = { [weak self] in self?.onDismissPalette() }
        hit.onDrag = { [weak self] i, p in self?.onDrag(i, p) }
        hit.onDrop = { [weak self] i, p in self?.onDrop(i, p) }
        hit.onExit = { [weak self] in self?.onExit() }
        hit.model = model
        hit.onHoverChange = { [weak self] i in
            if self?.model.hovered != i { self?.model.hovered = i }
        }
        effect.addSubview(hit)
        hitView = hit

        for v in [host, hit] {
            NSLayoutConstraint.activate([
                v.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                v.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                v.topAnchor.constraint(equalTo: effect.topAnchor),
                v.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            ])
        }
        p.contentView = effect
        return p
    }
}

private final class NonKeyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 앱이 활성 상태가 아니어도 마우스 이동·클릭을 받는 투명 뷰
private final class HitView: NSView {
    var geometry: SwitcherGeometry?
    var onHover: (Int) -> Void = { _ in }
    var onClick: (Int) -> Void = { _ in }
    var onButton: (WindowAction, Int) -> Void = { _, _ in }
    var onHoverChange: (Int?) -> Void = { _ in }
    var onPickColor: (Int) -> Void = { _ in }
    var onDismissPalette: () -> Void = {}
    var onDrag: (Int, CGPoint) -> Void = { _, _ in }
    var onDrop: (Int, CGPoint) -> Void = { _, _ in }
    var onExit: () -> Void = {}
    weak var model: SwitcherModel?
    /// 누른 칸과 위치. 조금이라도 끌면 드래그(핀 순서 바꾸기), 그냥 떼면 클릭(그 창으로 이동)
    private var press: (index: Int, point: CGPoint)?
    private var dragging = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let i = index(event)
        onHoverChange(i)
        if let i { onHover(i) }
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange(nil)
        // 끄는 중이 아니면, 패널 밖으로 나간 것 = 전환하지 않겠다는 뜻
        if !dragging { onExit() }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        // 팔레트가 열려 있으면 팔레트가 먼저: 색 클릭은 적용, 바깥 클릭은 팔레트만 닫기
        if let model, let state = model.palette, state.tile < model.geometry.frames.count {
            let bar = PaletteBar.layout(tile: model.geometry.frames[state.tile], panel: model.geometry.size)
            if let k = bar.swatches.firstIndex(where: { $0.insetBy(dx: -1.5, dy: -1.5).contains(p) }) {
                onPickColor(k)
            } else if !bar.frame.contains(p) {
                onDismissPalette()
            }
            return
        }
        // 마우스를 올린 칸의 버튼이 먼저
        if let geometry {
            for (i, frame) in geometry.frames.enumerated() {
                let small = i >= geometry.mainCount
                if let hit = TileButtons.rects(for: frame, small: small).first(where: { $0.rect.contains(p) }), frame.insetBy(dx: -4, dy: -4).contains(p) {
                    onButton(hit.action, i)
                    return
                }
            }
        }
        guard let i = index(event) else { return }
        // 창 없는 작은 칸은 끌 수 없으니 바로 클릭
        if let geometry, i >= geometry.mainCount {
            onClick(i)
            return
        }
        press = (i, p)
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        let p = convert(event.locationInWindow, from: nil)
        if !dragging && hypot(p.x - press.point.x, p.y - press.point.y) < 4 { return }
        dragging = true
        onDrag(press.index, p)
    }

    override func mouseUp(with event: NSEvent) {
        defer { press = nil; dragging = false }
        guard let press else { return }
        if dragging {
            onDrop(press.index, convert(event.locationInWindow, from: nil))
        } else {
            onClick(press.index)
        }
    }

    private func index(_ event: NSEvent) -> Int? {
        geometry?.index(at: convert(event.locationInWindow, from: nil))
    }
}
