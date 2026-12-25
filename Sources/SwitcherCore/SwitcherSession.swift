import Foundation

/// 전환 화면에서 칸에 바로 하는 일
public enum WindowAction: Equatable, Sendable {
    case close, minimize, hide, quit
    /// 위치 고정 켜기·끄기
    case pin
    /// 고정한 칸을 앞(-1)·뒤(+1)로 옮기기
    case movePin(Int)
    /// 색 팔레트 열기(이 창 / 앱 전체)
    case paint(ColorScope)
    /// 창 없는 앱 칸에서도 할 수 있는지(나머지는 창이 있는 칸에서만)
    public var worksWithoutWindow: Bool { self == .hide || self == .quit }
}

public enum ColorScope: Equatable, Sendable { case window, app }

public struct PaletteState: Equatable, Sendable {
    public let tile: Int
    public let scope: ColorScope
    public var index: Int
}

public enum SwitcherInput: Equatable, Sendable {
    case cmdTab, tab, shiftTab, left, right, up, down, escape, cmdReleased
    case hover(Int), click(Int), timerFired
    /// ⌘ + 숫자 키. 1~9는 1~9번째 칸, 0은 10번째 칸
    case number(Int)
    /// ⌘ + W·M·H·Q: 선택한 칸에
    case action(WindowAction)
    /// 칸 위 버튼 클릭: 그 칸에
    case button(WindowAction, Int)
    /// Return: 팔레트에서 고른 색 적용
    case confirm
    /// 팔레트의 색 클릭
    case pickColor(Int)
    /// 마우스가 패널 밖으로 나감 = 전환하지 않겠다는 뜻
    case mouseLeft
    /// 패널 바깥 클릭 = 전환하지 않고 닫기(팔레트가 열려 있어도)
    case dismiss
}

public enum SwitcherEffect: Equatable, Sendable {
    case showPanel
    case updateSelection(Int)
    case activate(Int)
    case cancel
    case startTimer(TimeInterval)
    /// 칸에 창 닫기·최소화·숨기기·종료·핀·팔레트 열기를 한다. 세션은 이어진다.
    case perform(WindowAction, Int)
    case showPalette(tile: Int, scope: ColorScope, index: Int)
    case updatePalette(Int)
    case hidePalette
    case applyColor(tile: Int, scope: ColorScope, index: Int)
}

/// ⌘Tab 한 번의 흐름. 입력을 받아 선택 위치를 바꾸고 앱이 할 일을 돌려준다.
public struct SwitcherSession: Sendable {
    /// 이 시간 안에 ⌘을 떼면 패널 없이 직전 창으로 간다
    public static let panelDelay: TimeInterval = 0.15

    public private(set) var isActive = false
    public private(set) var isPanelVisible = false
    public private(set) var selection = 0
    /// 열려 있는 색 팔레트
    public private(set) var palette: PaletteState?
    public var count = 0
    /// 패널 그리드의 열 수(↑↓ 이동 폭)
    public var columns = 1
    /// 창이 있는 큰 칸 수. 그 뒤의 칸은 창 없음 앱의 작은 칸(아래 줄). nil이면 모두 큰 칸.
    public var mainCount: Int?
    /// ⌘Tab을 눌렀을 때 처음 고를 칸(핀으로 순서가 바뀌어도 "직전 창"을 고르게). nil이면 두 번째 칸.
    public var initialSelection: Int?
    /// 지금 쓰던 창(⌘Tab 누르기 전 창)의 칸. 마우스를 패널 밖으로 빼면 여기로 돌아간다.
    public var homeIndex: Int?
    /// 마우스를 패널 밖으로 뺀 뒤라 ⌘을 떼도 전환하지 않음. 키보드·마우스로 다시 고르면 풀린다.
    public private(set) var releaseCancels = false
    private var main: Int { min(mainCount ?? count, count) }

    public init() {}

    public mutating func handle(_ input: SwitcherInput) -> [SwitcherEffect] {
        guard isActive else {
            guard input == .cmdTab, count > 0 else { return [] }
            isActive = true
            isPanelVisible = false
            releaseCancels = false
            if let i = initialSelection, (0..<count).contains(i) { selection = i } else { selection = count > 1 ? 1 : 0 }
            return [.startTimer(Self.panelDelay)]
        }
        if input == .dismiss {
            let hadPalette = palette != nil
            end()
            return (hadPalette ? [.hidePalette] : []) + [.cancel]
        }
        if palette != nil, input != .timerFired { return handlePalette(input) }
        // 다시 고르기 시작하면 "전환 안 함" 상태를 푼다
        switch input {
        case .cmdTab, .tab, .shiftTab, .left, .right, .up, .down, .hover, .number, .click:
            releaseCancels = false
        default:
            break
        }
        switch input {
        case .mouseLeft:
            guard isPanelVisible else { return [] }
            releaseCancels = true
            if let h = homeIndex, (0..<count).contains(h) {
                selection = h
                return [.updateSelection(h)]
            }
            return [.updateSelection(-1)]
        case .confirm, .pickColor, .dismiss:
            return []
        case .timerFired:
            guard !isPanelVisible else { return [] }
            isPanelVisible = true
            return [.showPanel, .updateSelection(selection)]
        case .cmdTab, .tab, .right:
            return select((selection + 1) % count)
        case .shiftTab, .left:
            return select((selection - 1 + count) % count)
        case .down:
            guard selection < main else { return [] }
            if selection + columns < main { return select(selection + columns) }
            return count > main ? select(main) : []
        case .up:
            if selection >= main {
                guard main > 0 else { return [] }
                return select((main - 1) / columns * columns)
            }
            return selection - columns >= 0 ? select(selection - columns) : []
        case .hover(let i):
            guard isPanelVisible, (0..<count).contains(i), i != selection else { return [] }
            return select(i)
        case .action(let a):
            return perform(a, on: selection)
        case .button(let a, let i):
            return perform(a, on: i)
        case .number(let n):
            let i = n == 0 ? 9 : n - 1
            guard (0..<main).contains(i) else { return [] }
            end()
            return [.activate(i)]
        case .click(let i):
            guard (0..<count).contains(i) else { return [] }
            end()
            return [.activate(i)]
        case .escape:
            end()
            return [.cancel]
        case .cmdReleased:
            let cancel = releaseCancels
            end()
            return cancel ? [.cancel] : [.activate(selection)]
        }
    }

    /// 칸 번호 표시: 앞 10칸만 1~9, 0
    public static func numberLabel(for index: Int) -> String? {
        guard (0..<10).contains(index) else { return nil }
        return index == 9 ? "0" : String(index + 1)
    }

    /// 팔레트를 연다(시작 색은 앱이 현재 색으로 정해 준다)
    public mutating func openPalette(tile: Int, scope: ColorScope, index: Int) -> [SwitcherEffect] {
        guard isActive, (0..<count).contains(tile) else { return [] }
        palette = PaletteState(tile: tile, scope: scope, index: index)
        return [.showPalette(tile: tile, scope: scope, index: index)]
    }

    /// 목록 순서가 바뀐 뒤(핀 등) 같은 칸을 다시 고른다
    public mutating func select(index: Int) -> [SwitcherEffect] {
        guard isActive, (0..<count).contains(index) else { return [] }
        selection = index
        return [.updateSelection(index)]
    }

    private mutating func handlePalette(_ input: SwitcherInput) -> [SwitcherEffect] {
        guard var p = palette else { return [] }
        let n = Palette.entries.count
        func apply(_ index: Int) -> [SwitcherEffect] {
            palette = nil
            return [.applyColor(tile: p.tile, scope: p.scope, index: index), .hidePalette]
        }
        switch input {
        case .left, .shiftTab:
            p.index = (p.index - 1 + n) % n
        case .right, .tab, .cmdTab:
            p.index = (p.index + 1) % n
        case .confirm, .action(.paint):
            return apply(p.index)
        case .pickColor(let k):
            return (0..<n).contains(k) ? apply(k) : []
        case .escape:
            palette = nil
            return [.hidePalette]
        case .cmdReleased:
            let effects = apply(p.index)
            end()
            return effects + [.activate(selection)]
        case .click:
            palette = nil
            return [.hidePalette] + handle(input)
        default:
            return []
        }
        palette = p
        return [.updatePalette(p.index)]
    }

    private func perform(_ action: WindowAction, on i: Int) -> [SwitcherEffect] {
        guard (0..<count).contains(i), i < main || action.worksWithoutWindow else { return [] }
        return [.perform(action, i)]
    }

    /// 창을 닫거나 앱을 종료해 칸이 빠졌을 때. 선택은 같은 자리(없으면 마지막 칸)로, 다 빠지면 세션을 끝낸다.
    /// - Parameter mainRemoved: 빠진 칸 중 창이 있는 큰 칸 수
    public mutating func remove(indices: Set<Int>, mainRemoved: Int) -> [SwitcherEffect] {
        guard isActive else { return [] }
        let before = indices.filter { $0 < selection }.count
        let newMain = max(0, main - mainRemoved)
        count -= indices.count
        if mainCount != nil { mainCount = newMain }
        palette = nil
        guard count > 0 else {
            end()
            return [.cancel]
        }
        selection = min(selection - before, count - 1)
        return [.updateSelection(selection)]
    }

    private mutating func select(_ i: Int) -> [SwitcherEffect] {
        selection = i
        return isPanelVisible ? [.updateSelection(i)] : []
    }

    private mutating func end() {
        palette = nil
        isActive = false
        isPanelVisible = false
    }
}
