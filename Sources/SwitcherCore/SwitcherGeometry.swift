import CoreGraphics

/// 전환 패널 안 칸 위치. 위쪽은 창이 있는 큰 칸 격자, 구분 간격 아래는 창 없음 앱의 작은 아이콘 줄,
/// 맨 아래는 선택한 작은 칸의 앱 이름·메모리를 보여 줄 캡션 줄. 그리기와 마우스 판정이 같은 값을 쓴다.
public struct SwitcherGeometry: Equatable, Sendable {
    public static let padding: CGFloat = 14
    public static let gap: CGFloat = 10
    public static let sectionGap: CGFloat = 14
    public static let smallGap: CGFloat = 8
    public static let captionHeight: CGFloat = 20

    /// 칸 순서대로(큰 칸 먼저, 작은 칸 나중) 패널 안 위치. 왼쪽 위 원점.
    public let frames: [CGRect]
    public let size: CGSize
    public let mainCount: Int
    public let mainColumns: Int
    /// 큰 칸과 작은 칸 사이 구분선 y. 둘 중 하나라도 없으면 nil.
    public let separatorY: CGFloat?
    /// 캡션 줄 위치(칸이 하나라도 있으면)
    public let captionFrame: CGRect?

    /// - Parameter minContentWidth: 패널 안쪽 최소 폭(맨 아래 상태 줄이 들어가게)
    public init(mainCount: Int, smallCount: Int, main: CGSize, small: CGSize, maxWidth: CGFloat, minContentWidth: CGFloat = 0) {
        let p = Self.padding
        let cols = mainCount == 0 ? 0 : max(1, min(mainCount, Int((maxWidth - 2 * p + Self.gap) / (main.width + Self.gap))))
        let mainWidth = cols == 0 ? 0 : CGFloat(cols) * main.width + CGFloat(cols - 1) * Self.gap
        var frames: [CGRect] = []
        for i in 0..<mainCount {
            let row = i / cols, col = i % cols
            frames.append(CGRect(x: p + CGFloat(col) * (main.width + Self.gap),
                                 y: p + CGFloat(row) * (main.height + Self.gap), width: main.width, height: main.height))
        }
        var bottom = frames.map(\.maxY).max() ?? p
        var separator: CGFloat?
        var caption: CGRect?
        var smallWidth: CGFloat = 0
        if smallCount > 0 {
            let avail = mainCount > 0 ? mainWidth : maxWidth - 2 * p
            let scols = max(1, min(smallCount, Int((avail + Self.smallGap) / (small.width + Self.smallGap))))
            smallWidth = CGFloat(scols) * small.width + CGFloat(scols - 1) * Self.smallGap
            let top = mainCount > 0 ? bottom + Self.sectionGap : p
            if mainCount > 0 { separator = bottom + Self.sectionGap / 2 }
            for i in 0..<smallCount {
                let row = i / scols, col = i % scols
                frames.append(CGRect(x: p + CGFloat(col) * (small.width + Self.smallGap),
                                     y: top + CGFloat(row) * (small.height + Self.smallGap), width: small.width, height: small.height))
            }
            bottom = frames.map(\.maxY).max()!
        }
        // 맨 아래 한 줄: 왼쪽은 선택한 작은 칸(창 없는 앱)의 이름·메모리, 오른쪽은 시스템 상태(칸이 있으면 항상)
        if !frames.isEmpty {
            caption = CGRect(x: p, y: bottom, width: max(mainWidth, smallWidth, minContentWidth), height: Self.captionHeight)
            bottom += Self.captionHeight
        }
        self.frames = frames
        self.mainCount = mainCount
        self.mainColumns = max(1, cols)
        self.separatorY = separator
        self.captionFrame = caption
        self.size = CGSize(width: 2 * p + max(mainWidth, smallWidth, frames.isEmpty ? 0 : minContentWidth), height: bottom + p)
    }

    public func index(at point: CGPoint) -> Int? {
        frames.firstIndex { $0.contains(point) }
    }

    /// 큰 칸을 끌어 놓을 자리(0...mainCount). 가장 가까운 큰 칸의 왼쪽 절반이면 그 앞, 오른쪽 절반이면 그 뒤.
    public func insertionIndex(at point: CGPoint) -> Int {
        let main = Array(frames.prefix(mainCount).enumerated())
        guard !main.isEmpty else { return 0 }
        // 커서와 세로로 가장 가까운 줄을 먼저 고르고, 그 줄에서 가로로 가장 가까운 칸
        func dy(_ f: CGRect) -> CGFloat { max(f.minY - point.y, 0, point.y - f.maxY) }
        func dx(_ f: CGRect) -> CGFloat { max(f.minX - point.x, 0, point.x - f.maxX) }
        let rowY = main.min { dy($0.element) < dy($1.element) }!.element.minY
        let (j, f) = main.filter { $0.element.minY == rowY }.min { dx($0.element) < dx($1.element) }!
        return point.x > f.midX ? j + 1 : j
    }

    /// 놓일 자리를 보여 주는 세로 막대(칸 사이 틈 가운데)
    public func insertionMarker(for insertion: Int) -> CGRect {
        guard mainCount > 0 else { return .zero }
        let width: CGFloat = 4
        if insertion < mainCount {
            let f = frames[insertion]
            return CGRect(x: f.minX - Self.gap / 2 - width / 2, y: f.minY, width: width, height: f.height)
        }
        let f = frames[mainCount - 1]
        return CGRect(x: f.maxX + Self.gap / 2 - width / 2, y: f.minY, width: width, height: f.height)
    }

}
