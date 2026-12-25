public struct PaletteEntry: Sendable {
    public let name: String
    public let color: HexColor
}

/// 색상·명도·채도를 섞어 고른 16색. 배열 순서가 자동 배정 순서(서로 가장 먼 색부터)다.
public enum Palette {
    public static let entries: [PaletteEntry] = [
        ("빨강", "#EC1337"), ("연두", "#8CE31D"), ("하늘", "#4CC7F0"), ("남색", "#161D69"),
        ("살구", "#FDC795"), ("보라", "#B742E4"), ("올리브", "#858016"), ("분홍", "#FF91BC"),
        ("갈색", "#825126"), ("청록", "#00C8B0"), ("파랑", "#0E57E2"), ("초록", "#1D963E"),
        ("자주", "#B1176C"), ("노랑", "#FFE01A"), ("연보라", "#C1ADF8"), ("주황", "#FC7431"),
    ].map { PaletteEntry(name: $0.0, color: HexColor($0.1)!) }

    public static func name(of color: HexColor) -> String? {
        entries.first { $0.color == color }?.name
    }
}
