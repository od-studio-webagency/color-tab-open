import AppKit
import SwiftUI
import SwitcherCore

/// 큰 칸(창 있음) 크기. 썸네일 모드는 화면 크기와 칸 수에 맞춰 썸네일 크기를 고른다.
/// 화면 기록 권한이 없으면 아이콘 모드. 칸 위치는 SwitcherGeometry가 계산한다.
struct TileLayout: Equatable {
    let width: CGFloat
    let height: CGFloat
    /// 썸네일 영역 크기. nil이면 아이콘 모드
    let thumb: CGSize?

    var size: CGSize { CGSize(width: width, height: height) }

    static let icon = TileLayout(width: 112, height: 112, thumb: nil)
    /// 창 없음 앱의 작은 아이콘 칸
    static let small = CGSize(width: 48, height: 48)

    static func thumbnails(width thumbWidth: CGFloat) -> TileLayout {
        let thumb = CGSize(width: thumbWidth, height: (thumbWidth * 0.62).rounded())
        return TileLayout(width: thumb.width + 16, height: thumb.height + 44, thumb: thumb)
    }

    /// 화면 폭 80%·높이 85% 안에 모두 들어가는 가장 큰 칸 크기와 그 배치
    static func fitting(mainCount: Int, smallCount: Int, in screen: CGRect, thumbnails: Bool) -> (layout: TileLayout, geometry: SwitcherGeometry) {
        func geometry(_ l: TileLayout) -> SwitcherGeometry {
            SwitcherGeometry(mainCount: mainCount, smallCount: smallCount, main: l.size, small: small,
                             maxWidth: screen.width * 0.8, minContentWidth: min(560, screen.width * 0.8 - 28))
        }
        guard thumbnails else { return (icon, geometry(icon)) }
        for w in [260, 230, 200, 175, 150, 130] as [CGFloat] {
            let l = TileLayout.thumbnails(width: w)
            let g = geometry(l)
            if g.size.height <= screen.height * 0.85 { return (l, g) }
        }
        let l = TileLayout.thumbnails(width: 130)
        return (l, geometry(l))
    }
}

struct Tile: Identifiable {
    let window: WindowInfo
    let color: HexColor
    let icon: NSImage
    var pinned = false
    var id: WindowID { window.id }

    var title: String {
        window.isWindowless || window.title.isEmpty ? window.appName : window.title
    }

    var subtitle: String {
        if window.isWindowless { return "창 없음" }
        var parts = [window.appName]
        if window.isMinimized { parts.append("최소화") } else if window.isAppHidden { parts.append("숨김") }
        return parts.joined(separator: " · ")
    }

    /// 썸네일 모드에서 제목 옆에 붙이는 상태 표시
    var badge: String? {
        if window.isWindowless { return "창 없음" }
        if window.isMinimized { return "최소화" }
        if window.isAppHidden { return "숨김" }
        return nil
    }
}

@MainActor
final class SwitcherModel: ObservableObject {
    @Published var tiles: [Tile] = []
    @Published var selection = 0
    @Published var layout = TileLayout.icon
    @Published var geometry = SwitcherGeometry(mainCount: 0, smallCount: 0, main: TileLayout.icon.size,
                                               small: TileLayout.small, maxWidth: 800)
    /// 창 번호 → 썸네일
    @Published var thumbnails: [UInt32: NSImage] = [:]
    /// 마우스를 올린 칸(버튼 표시용)
    @Published var hovered: Int?
    /// 열려 있는 색 팔레트
    @Published var palette: PaletteView.State?
    /// 끌고 있는 칸
    @Published var drag: DragState?
    /// 앱(pid)별 메모리, 경고 기준(바이트)
    @Published var memory: [Int32: UInt64] = [:]
    @Published var memoryWarning: UInt64 = 300 * 1_048_576
    /// 맨 아래 줄 오른쪽 시스템 상태
    @Published var system: [StatItem] = []

    struct DragState: Equatable {
        let from: Int
        var point: CGPoint
        var insertion: Int
    }
}

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        let g = model.geometry
        ZStack(alignment: .topLeading) {
            if let y = g.separatorY {
                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                    .frame(width: g.size.width - 2 * SwitcherGeometry.padding, height: 1)
                    .offset(x: SwitcherGeometry.padding, y: y)
            }
            ForEach(Array(model.tiles.enumerated()), id: \.element.id) { i, tile in
                if i < g.frames.count {
                    let f = g.frames[i]
                    tileView(i, tile)
                        .frame(width: f.width, height: f.height)
                        .opacity(model.drag?.from == i ? 0.3 : 1)
                        .offset(x: f.minX, y: f.minY)
                }
            }
            // 고정한 칸은 늘 핀 표시
            ForEach(Array(model.tiles.enumerated()).filter { $0.element.pinned && $0.offset != model.hovered && $0.offset < g.mainCount },
                    id: \.element.id) { i, _ in
                if let r = TileButtons.pinRect(for: g.frames[i]) {
                    PinMark(size: r.width).offset(x: r.minX, y: r.minY)
                }
            }
            if let h = model.hovered, h < g.frames.count, model.tiles.indices.contains(h), model.palette == nil {
                let small = h >= g.mainCount
                ForEach(TileButtons.rects(for: g.frames[h], small: small), id: \.rect.minX) { b in
                    TileButtonView(action: b.action, size: b.rect.width, active: b.action == .pin && model.tiles[h].pinned)
                        .offset(x: b.rect.minX, y: b.rect.minY)
                }
            }
            if let p = model.palette, p.tile < g.frames.count {
                let bar = PaletteBar.layout(tile: g.frames[p.tile], panel: g.size)
                PaletteView(state: p, layout: bar).offset(x: bar.frame.minX, y: bar.frame.minY)
            }
            // 끄는 중: 놓일 자리 막대 + 커서를 따라오는 칸
            if let d = model.drag, model.tiles.indices.contains(d.from), d.from < g.frames.count {
                let m = g.insertionMarker(for: d.insertion)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.primary)
                    .frame(width: m.width, height: m.height)
                    .offset(x: m.minX, y: m.minY)
                let f = g.frames[d.from]
                tileView(d.from, model.tiles[d.from])
                    .frame(width: f.width, height: f.height)
                    .scaleEffect(0.85)
                    .opacity(0.9)
                    .shadow(radius: 8)
                    .offset(x: d.point.x - f.width / 2, y: d.point.y - f.height / 2)
                    .allowsHitTesting(false)
            }
            if let cap = g.captionFrame {
                caption
                    .frame(width: cap.width, height: cap.height, alignment: .leading)
                    .offset(x: cap.minX, y: cap.minY)
            }
        }
        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func tileView(_ i: Int, _ tile: Tile) -> some View {
        let selected = i == model.selection
        if i >= model.geometry.mainCount {
            let bytes = model.memory[tile.window.pid]
            SmallTileView(tile: tile, selected: selected,
                          memoryBadge: bytes.flatMap { $0 >= model.memoryWarning ? MemoryUsage.shortLabel($0) : nil })
        } else if let thumb = model.layout.thumb {
            ThumbTileView(tile: tile, selected: selected, layout: model.layout, thumbSize: thumb,
                          image: tile.window.windowNumber.flatMap { model.thumbnails[$0] },
                          number: SwitcherSession.numberLabel(for: i), memory: memoryLabel(tile))
        } else {
            TileView(tile: tile, selected: selected, number: SwitcherSession.numberLabel(for: i), memory: memoryLabel(tile))
        }
    }

    /// 칸 제목 줄 오른쪽 메모리(앱 전체, 기준 이상이면 강조)
    private func memoryLabel(_ tile: Tile) -> MemoryLabel? {
        model.memory[tile.window.pid].map { MemoryLabel(text: MemoryUsage.label($0), warn: $0 >= model.memoryWarning) }
    }

    /// 선택한(키보드·마우스) 작은 칸의 앱 이름과 메모리
    private var caption: some View {
        let sel = model.selection
        // 창 있는 칸의 메모리는 칸 제목 줄 오른쪽에 있으니, 여기는 작은 칸(창 없는 앱)만
        let picked = model.tiles.indices.contains(sel) && sel >= model.geometry.mainCount ? model.tiles[sel] : nil
        let windowless = picked != nil
        return HStack(spacing: 4) {
            left(picked: picked, windowless: windowless)
            Spacer(minLength: 12)
            systemLine
        }
        .padding(.top, 4)
    }

    /// 시스템 상태 한 줄(오른쪽 정렬). 높은 값은 주황.
    private var systemLine: some View {
        model.system.enumerated().reduce(Text("")) { acc, pair in
            let (k, item) = pair
            let piece = Text(item.text).foregroundColor(item.warn ? .orange : .secondary)
            return k == 0 ? piece : acc + Text("  ·  ").foregroundColor(Color.secondary.opacity(0.5)) + piece
        }
        .font(.system(size: 11).monospacedDigit())
        .lineLimit(1)
        .truncationMode(.head)
        .layoutPriority(1)
    }

    @ViewBuilder
    private func left(picked: Tile?, windowless: Bool) -> some View {
        HStack(spacing: 4) {
            if let picked {
                Text(picked.window.appName).font(.system(size: 11, weight: .semibold))
                if windowless {
                    Text("· 창 없음").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if let bytes = model.memory[picked.window.pid] {
                    Text("· \(windowless ? "메모리" : "앱 메모리") \(MemoryUsage.label(bytes))").font(.system(size: 11))
                        .foregroundStyle(bytes >= model.memoryWarning ? Color.orange : Color.secondary)
                }
            } else if model.geometry.mainCount < model.tiles.count {
                Text("창 없는 앱").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
        .lineLimit(1)
    }
}

/// 평소: 얇은 색 테두리(2px) + 바깥 어두운 선(옅은 색도 보이게).
/// 선택: 두꺼운 색 테두리(7px) + 안쪽 밝은 선 + 같은 색 배경으로 확실히 구분.
struct ColorFrame: ViewModifier {
    let color: HexColor
    let selected: Bool
    var radius: CGFloat = 12
    var normal: CGFloat = Self.normalWidth
    var thick: CGFloat = Self.selectedWidth

    static let normalWidth: CGFloat = 2
    static let selectedWidth: CGFloat = 7

    func body(content: Content) -> some View {
        let c = color.swiftUI
        let border = selected ? thick : normal
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(selected ? c.opacity(0.22) : .clear))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
            .overlay(RoundedRectangle(cornerRadius: radius - 1).strokeBorder(c, lineWidth: border).padding(1))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: max(2, radius - 1 - border)).strokeBorder(Color.white.opacity(0.55), lineWidth: 1).padding(1 + border)
                }
            }
    }
}

/// 칸 왼쪽 위 번호(⌘ + 숫자로 바로 이동)
struct NumberBadge: View {
    let number: String?

    var body: some View {
        if let number {
            Text(number)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(minWidth: 20, minHeight: 20)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.62)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
        }
    }
}

/// 칸 제목 줄 오른쪽에 붙는 앱 메모리
struct MemoryLabel: Equatable {
    let text: String
    let warn: Bool
}

struct MemoryText: View {
    let label: MemoryLabel

    var body: some View {
        Text(label.text)
            .font(.system(size: 10, weight: label.warn ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(label.warn ? Color.orange : Color.secondary)
            .fixedSize()
            .help("앱 메모리(보조 프로세스 포함)")
    }
}

struct TileView: View {
    let tile: Tile
    let selected: Bool
    var number: String?
    var memory: MemoryLabel?

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: tile.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 48, height: 48)
            Text(tile.title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
            HStack(spacing: 3) {
                Text(tile.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let memory { MemoryText(label: memory) }
            }
        }
        .padding(.horizontal, 6 + ColorFrame.selectedWidth)
        .frame(width: TileLayout.icon.width, height: TileLayout.icon.height)
        .overlay(alignment: .topTrailing) { NumberBadge(number: number).padding(TileButtons.inset) }
        .modifier(ColorFrame(color: tile.color, selected: selected))
    }
}

/// 썸네일 칸: 위에 창 미리보기, 아래에 작은 앱 아이콘 + 창 제목
struct ThumbTileView: View {
    let tile: Tile
    let selected: Bool
    let layout: TileLayout
    let thumbSize: CGSize
    let image: NSImage?
    var number: String?
    var memory: MemoryLabel?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .opacity(tile.window.isMinimized ? 0.55 : 1)
                } else {
                    // 아직 못 찍었거나 찍을 수 없는 창(창 없음·최소화 등)은 큰 아이콘
                    Image(nsImage: tile.icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: min(64, thumbSize.height * 0.6), height: min(64, thumbSize.height * 0.6))
                        .opacity(0.9)
                }
            }
            .frame(width: thumbSize.width, height: thumbSize.height)

            HStack(spacing: 5) {
                Image(nsImage: tile.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 16, height: 16)
                Text(tile.title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let badge = tile.badge {
                    Text(badge)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                if let memory {
                    // 제목이 길면 제목이 잘리고 메모리는 늘 오른쪽 끝에
                    Spacer(minLength: 4)
                    MemoryText(label: memory)
                }
            }
            .frame(maxWidth: thumbSize.width)
        }
        .padding(.top, 8)
        .frame(width: layout.width, height: layout.height, alignment: .top)
        .overlay(alignment: .topTrailing) { NumberBadge(number: number).padding(TileButtons.inset) }
        .modifier(ColorFrame(color: tile.color, selected: selected))
    }
}

/// 창 없음 앱: 아래 줄의 작은 아이콘 칸(이름은 캡션 줄에)
struct SmallTileView: View {
    let tile: Tile
    let selected: Bool
    /// 메모리를 많이 쓰면 "412M" 같은 배지
    var memoryBadge: String?

    var body: some View {
        Image(nsImage: tile.icon)
            .resizable()
            .interpolation(.high)
            .frame(width: 30, height: 30)
            .opacity(selected ? 1 : 0.85)
            .frame(width: TileLayout.small.width, height: TileLayout.small.height)
            .modifier(ColorFrame(color: tile.color, selected: selected, radius: 10, normal: 1.5, thick: 4))
            .overlay(alignment: .bottomTrailing) {
                if let memoryBadge {
                    Text(memoryBadge)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color(.sRGB, red: 0.85, green: 0.35, blue: 0.1)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 0.5))
                        .offset(x: 4, y: 4)
                }
            }
            .help(tile.window.appName)
    }
}

/// 칸 위 버튼 모양(클릭은 HitView가 판정)
struct TileButtonView: View {
    let action: WindowAction
    let size: CGFloat
    var active = false

    var body: some View {
        Image(systemName: TileButtons.symbol(action, active: active))
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(glyph)
            .frame(width: size, height: size)
            .background(Circle().fill(fill))
            .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
            .help(TileButtons.help(action))
    }

    /// macOS 창 신호등과 같은 색(닫기 빨강, 최소화 노랑). 종료·핀·팔레트는 어두운 원.
    private var fill: Color {
        switch action {
        case .close: return Color(.sRGB, red: 1.0, green: 0.37, blue: 0.34)
        case .minimize: return Color(.sRGB, red: 1.0, green: 0.74, blue: 0.18)
        default: return Color.black.opacity(0.7)
        }
    }

    private var glyph: Color {
        switch action {
        case .close, .minimize: return Color.black.opacity(0.6)
        default: return .white
        }
    }
}

/// 고정한 칸의 핀 표시(번호 옆)
struct PinMark: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.black.opacity(0.7)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
            .help("위치 고정됨 (⌘P로 해제)")
    }
}

/// 칸 위에 뜨는 16색 팔레트(8×2). ←→로 고르고 Return 또는 클릭으로 적용.
enum PaletteBar {
    static let swatch: CGFloat = 14
    static let gap: CGFloat = 3
    static let pad: CGFloat = 8
    static let label: CGFloat = 16

    struct Layout {
        let frame: CGRect
        /// 패널 좌표의 색 칸 위치(팔레트 순서)
        let swatches: [CGRect]
    }

    static func layout(tile: CGRect, panel: CGSize) -> Layout {
        let w = 8 * swatch + 7 * gap + 2 * pad
        let h = pad + label + 2 * swatch + gap + pad
        let x = min(max(4, tile.midX - w / 2), max(4, panel.width - w - 4))
        let y = min(max(4, tile.midY - h / 2), max(4, panel.height - h - 4))
        let frame = CGRect(x: x, y: y, width: w, height: h)
        let swatches = (0..<Palette.entries.count).map { k in
            CGRect(x: x + pad + CGFloat(k % 8) * (swatch + gap), y: y + pad + label + CGFloat(k / 8) * (swatch + gap),
                   width: swatch, height: swatch)
        }
        return Layout(frame: frame, swatches: swatches)
    }
}

struct PaletteView: View {
    struct State: Equatable {
        let tile: Int
        let scope: ColorScope
        var index: Int
    }

    let state: State
    let layout: PaletteBar.Layout

    var body: some View {
        let f = layout.frame
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10).fill(.regularMaterial)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5))
            HStack(spacing: 4) {
                Text(state.scope == .window ? "이 창 색" : "앱 전체 색").font(.system(size: 11, weight: .semibold))
                Text(Palette.entries[state.index].name).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .offset(x: PaletteBar.pad, y: PaletteBar.pad - 1)
            ForEach(Palette.entries.indices, id: \.self) { k in
                let r = layout.swatches[k]
                RoundedRectangle(cornerRadius: 3)
                    .fill(Palette.entries[k].color.swiftUI)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.black.opacity(0.3), lineWidth: 0.5))
                    .frame(width: r.width, height: r.height)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary, lineWidth: k == state.index ? 2 : 0).padding(-2))
                    .offset(x: r.minX - f.minX, y: r.minY - f.minY)
            }
        }
        .frame(width: f.width, height: f.height, alignment: .topLeading)
    }
}
