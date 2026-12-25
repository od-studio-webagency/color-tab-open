/// 창 포커스 기록. 기록된 창은 최근순, 기록이 없는 창은 입력 순서를 유지하며 뒤에 둔다.
public struct RecencyList: Sendable {
    private var history: [WindowID] = []

    public init() {}

    public mutating func touch(_ id: WindowID) {
        history.removeAll { $0 == id }
        history.insert(id, at: 0)
    }

    public mutating func forget(_ id: WindowID) {
        history.removeAll { $0 == id }
    }

    public func ordered(_ windows: [WindowInfo]) -> [WindowInfo] {
        var rank: [WindowID: Int] = [:]
        for (i, id) in history.enumerated() { rank[id] = i }
        let touched = windows.filter { rank[$0.id] != nil }.sorted { rank[$0.id]! < rank[$1.id]! }
        return touched + windows.filter { rank[$0.id] == nil }
    }

    /// 전환 화면 순서: 창이 있는 칸을 최근순으로 먼저, 그다음 "창 없음" 칸(아래 작은 줄).
    /// 창 없음 칸끼리는 사용자가 직접 불러낸(summoned) 것을 최근순으로 앞에, 나머지는 원래 순서로.
    public func switcherOrder(_ windows: [WindowInfo], summoned: Set<WindowID>) -> [WindowInfo] {
        let all = ordered(windows)
        return all.filter { !$0.isWindowless }
            + all.filter { $0.isWindowless && summoned.contains($0.id) }
            + all.filter { $0.isWindowless && !summoned.contains($0.id) }
    }
}
