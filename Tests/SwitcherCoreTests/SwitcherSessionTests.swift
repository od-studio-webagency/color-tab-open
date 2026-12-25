import Testing
@testable import SwitcherCore

private func session(_ count: Int, columns: Int = 8) -> SwitcherSession {
    var s = SwitcherSession()
    s.count = count; s.columns = columns
    return s
}

@Suite struct SwitcherSessionTests {
    @Test func cmdTabSelectsPreviousWindowAndStartsTimer() {
        var s = session(3)
        #expect(s.handle(.cmdTab) == [.startTimer(SwitcherSession.panelDelay)])
        #expect(s.isActive && !s.isPanelVisible && s.selection == 1)
    }

    @Test func timerShowsPanel() {
        var s = session(3)
        _ = s.handle(.cmdTab)
        #expect(s.handle(.timerFired) == [.showPanel, .updateSelection(1)])
        #expect(s.isPanelVisible)
    }

    @Test func quickReleaseActivatesWithoutPanel() {
        var s = session(3)
        _ = s.handle(.cmdTab)
        #expect(s.handle(.cmdReleased) == [.activate(1)])
        #expect(!s.isActive)
        #expect(s.handle(.timerFired) == [])
    }

    @Test func tabCyclesAndWraps() {
        var s = session(3)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.tab) == [.updateSelection(2)])
        #expect(s.handle(.cmdTab) == [.updateSelection(0)])
        #expect(s.handle(.tab) == [.updateSelection(1)])
    }

    @Test func tabBeforePanelChangesSelectionSilently() {
        var s = session(3)
        _ = s.handle(.cmdTab)
        #expect(s.handle(.tab) == [])
        #expect(s.selection == 2)
        #expect(s.handle(.timerFired) == [.showPanel, .updateSelection(2)])
    }

    @Test func keyRepeatKeepsAdvancing() {
        var s = session(4)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        for _ in 0..<5 { _ = s.handle(.tab) }
        #expect(s.selection == 2)
    }

    @Test func shiftTabAndLeftGoBackwards() {
        var s = session(3)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.shiftTab) == [.updateSelection(0)])
        #expect(s.handle(.left) == [.updateSelection(2)])
        #expect(s.handle(.right) == [.updateSelection(0)])
    }

    @Test func shiftTabCanStartSessionFromLast() {
        var s = session(3)
        #expect(s.handle(.shiftTab) == [])
        #expect(!s.isActive)
    }

    @Test func upDownMoveByRowAndStayInRange() {
        var s = session(6, columns: 4)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.down) == [.updateSelection(5)])
        #expect(s.handle(.down) == [])
        #expect(s.handle(.up) == [.updateSelection(1)])
        #expect(s.handle(.up) == [])
    }

    @Test func escapeCancels() {
        var s = session(3)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.escape) == [.cancel])
        #expect(!s.isActive && !s.isPanelVisible)
    }

    @Test func releaseAfterPanelActivatesSelection() {
        var s = session(3)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired); _ = s.handle(.tab)
        #expect(s.handle(.cmdReleased) == [.activate(2)])
        #expect(!s.isPanelVisible)
    }

    @Test func hoverOnlyWhenPanelVisible() {
        var s = session(3)
        _ = s.handle(.cmdTab)
        #expect(s.handle(.hover(0)) == [])
        #expect(s.selection == 1)
        _ = s.handle(.timerFired)
        #expect(s.handle(.hover(0)) == [.updateSelection(0)])
        #expect(s.handle(.hover(7)) == [])
    }

    @Test func clickActivates() {
        var s = session(3)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.click(2)) == [.activate(2)])
        #expect(!s.isActive)
    }

    @Test func singleWindowSelectsIt() {
        var s = session(1)
        _ = s.handle(.cmdTab)
        #expect(s.selection == 0)
        #expect(s.handle(.cmdReleased) == [.activate(0)])
    }

    @Test func noWindowsDoesNothing() {
        var s = session(0)
        #expect(s.handle(.cmdTab) == [])
        #expect(!s.isActive)
    }

    @Test func inputsIgnoredWhenInactive() {
        var s = session(3)
        for input: SwitcherInput in [.tab, .escape, .cmdReleased, .left, .timerFired, .click(1)] {
            #expect(s.handle(input) == [])
        }
    }

    @Test func numberKeyActivatesThatTile() {
        var s = session(12)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.number(3)) == [.activate(2)])
        #expect(!s.isActive)
    }

    @Test func zeroMeansTenth() {
        var s = session(12)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.number(0)) == [.activate(9)])
    }

    @Test func numberBeyondCountIgnored() {
        var s = session(3)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.number(5)) == [])
        #expect(s.isActive)
    }

    @Test func numberWorksBeforePanelShows() {
        var s = session(3)
        _ = s.handle(.cmdTab)
        #expect(s.handle(.number(1)) == [.activate(0)])
    }

    @Test func numberIgnoredWhenInactive() {
        var s = session(3)
        #expect(s.handle(.number(1)) == [])
    }

    @Test func tileNumberLabels() {
        #expect(SwitcherSession.numberLabel(for: 0) == "1")
        #expect(SwitcherSession.numberLabel(for: 8) == "9")
        #expect(SwitcherSession.numberLabel(for: 9) == "0")
        #expect(SwitcherSession.numberLabel(for: 10) == nil)
    }

    // 창 있음 6칸(4열) + 창 없음 3칸
    private func mixed() -> SwitcherSession {
        var s = session(9, columns: 4)
        s.mainCount = 6
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        return s
    }

    @Test func downFromLastMainRowGoesToSmallRow() {
        var s = mixed()
        _ = s.handle(.down)   // 1 → 5
        #expect(s.handle(.down) == [.updateSelection(6)])
        #expect(s.handle(.down) == [])
    }

    @Test func upFromSmallRowGoesToLastMainRow() {
        var s = mixed()
        _ = s.handle(.hover(7))
        #expect(s.handle(.up) == [.updateSelection(4)])
    }

    @Test func numbersOnlyForMainTiles() {
        var s = mixed()
        #expect(s.handle(.number(7)) == [])
        #expect(s.handle(.number(6)) == [.activate(5)])
    }

    // MARK: 창 닫기·최소화·숨기기·종료

    @Test func actionKeysTargetSelection() {
        var s = mixed()   // 선택 1
        #expect(s.handle(.action(.close)) == [.perform(.close, 1)])
        #expect(s.handle(.action(.quit)) == [.perform(.quit, 1)])
        #expect(s.isActive)
    }

    @Test func closeAndMinimizeIgnoredOnWindowlessTile() {
        var s = mixed()
        _ = s.handle(.hover(7))
        #expect(s.handle(.action(.close)) == [])
        #expect(s.handle(.action(.minimize)) == [])
        #expect(s.handle(.action(.quit)) == [.perform(.quit, 7)])
        #expect(s.handle(.action(.hide)) == [.perform(.hide, 7)])
    }

    @Test func buttonActsOnGivenTile() {
        var s = mixed()
        #expect(s.handle(.button(.minimize, 3)) == [.perform(.minimize, 3)])
        #expect(s.handle(.button(.close, 8)) == [])
    }

    @Test func actionsIgnoredWhenInactive() {
        var s = session(3)
        #expect(s.handle(.action(.close)) == [])
    }

    @Test func removingBeforeSelectionShiftsIt() {
        var s = mixed()
        _ = s.handle(.hover(4))
        #expect(s.remove(indices: [1], mainRemoved: 1) == [.updateSelection(3)])
        #expect(s.count == 8 && s.mainCount == 5)
    }

    @Test func removingSelectedKeepsSamePosition() {
        var s = mixed()
        _ = s.handle(.hover(4))
        #expect(s.remove(indices: [4], mainRemoved: 1) == [.updateSelection(4)])
    }

    @Test func removingLastSelectsNewLast() {
        var s = mixed()
        _ = s.handle(.hover(8))
        #expect(s.remove(indices: [8], mainRemoved: 0) == [.updateSelection(7)])
    }

    @Test func removingEverythingCancels() {
        var s = session(2)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.remove(indices: [0, 1], mainRemoved: 2) == [.cancel])
        #expect(!s.isActive)
    }

    // MARK: 핀·팔레트

    @Test func pinActionOnlyForWindowTiles() {
        var s = mixed()
        #expect(s.handle(.action(.pin)) == [.perform(.pin, 1)])
        _ = s.handle(.hover(7))
        #expect(s.handle(.action(.pin)) == [])
    }

    @Test func selectAfterReorder() {
        var s = mixed()
        #expect(s.select(index: 0) == [.updateSelection(0)])
        #expect(s.selection == 0)
    }

    @Test func paletteMovesWrapsAndApplies() {
        var s = mixed()
        #expect(s.handle(.action(.paint(.window))) == [.perform(.paint(.window), 1)])
        #expect(s.openPalette(tile: 1, scope: .window, index: 15) == [.showPalette(tile: 1, scope: .window, index: 15)])
        #expect(s.handle(.right) == [.updatePalette(0)])
        #expect(s.handle(.left) == [.updatePalette(15)])
        #expect(s.handle(.tab) == [.updatePalette(0)])
        #expect(s.handle(.confirm) == [.applyColor(tile: 1, scope: .window, index: 0), .hidePalette])
        #expect(s.isActive && s.palette == nil)
    }

    @Test func paletteEscapeClosesOnlyPalette() {
        var s = mixed()
        _ = s.openPalette(tile: 1, scope: .app, index: 3)
        #expect(s.handle(.escape) == [.hidePalette])
        #expect(s.isActive)
    }

    @Test func pickColorByClick() {
        var s = mixed()
        _ = s.openPalette(tile: 2, scope: .app, index: 3)
        #expect(s.handle(.pickColor(7)) == [.applyColor(tile: 2, scope: .app, index: 7), .hidePalette])
    }

    @Test func releasingCmdWithPaletteAppliesThenSwitches() {
        var s = mixed()
        _ = s.openPalette(tile: 1, scope: .window, index: 4)
        #expect(s.handle(.cmdReleased) == [.applyColor(tile: 1, scope: .window, index: 4), .hidePalette, .activate(1)])
    }

    @Test func paletteIgnoresNumbersAndUpDown() {
        var s = mixed()
        _ = s.openPalette(tile: 1, scope: .window, index: 4)
        #expect(s.handle(.number(2)) == [])
        #expect(s.handle(.down) == [])
    }

    @Test func initialSelectionOverridesDefault() {
        var s = session(4)
        s.initialSelection = 3
        _ = s.handle(.cmdTab)
        #expect(s.selection == 3)
        #expect(s.handle(.cmdReleased) == [.activate(3)])
    }

    @Test func movePinActionForMainTiles() {
        var s = mixed()
        #expect(s.handle(.action(.movePin(1))) == [.perform(.movePin(1), 1)])
        _ = s.handle(.hover(7))
        #expect(s.handle(.action(.movePin(-1))) == [])
    }

    // MARK: 마우스를 패널 밖으로 = 전환 안 함

    @Test func leavingPanelReturnsToCurrentWindowAndCancelsOnRelease() {
        var s = session(4)
        s.homeIndex = 0
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        _ = s.handle(.hover(3))
        #expect(s.handle(.mouseLeft) == [.updateSelection(0)])
        #expect(s.handle(.cmdReleased) == [.cancel])
        #expect(!s.isActive)
    }

    @Test func keyboardAfterLeavingSwitchesAgain() {
        var s = session(4)
        s.homeIndex = 0
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        _ = s.handle(.mouseLeft)
        #expect(s.handle(.tab) == [.updateSelection(1)])
        #expect(s.handle(.cmdReleased) == [.activate(1)])
    }

    @Test func hoverAfterLeavingSwitchesAgain() {
        var s = session(4)
        s.homeIndex = 0
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        _ = s.handle(.mouseLeft)
        _ = s.handle(.hover(2))
        #expect(s.handle(.cmdReleased) == [.activate(2)])
    }

    @Test func leavingWithoutHomeHidesSelectionAndCancels() {
        var s = session(4)
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired)
        #expect(s.handle(.mouseLeft) == [.updateSelection(-1)])
        #expect(s.handle(.cmdReleased) == [.cancel])
    }

    @Test func mouseLeftIgnoredBeforePanelShows() {
        var s = session(4)
        s.homeIndex = 0
        _ = s.handle(.cmdTab)
        #expect(s.handle(.mouseLeft) == [])
        #expect(s.handle(.cmdReleased) == [.activate(1)])
    }

    @Test func newSessionResetsLeaveState() {
        var s = session(4)
        s.homeIndex = 0
        _ = s.handle(.cmdTab); _ = s.handle(.timerFired); _ = s.handle(.mouseLeft); _ = s.handle(.escape)
        _ = s.handle(.cmdTab)
        #expect(s.handle(.cmdReleased) == [.activate(1)])
    }

    // MARK: 바깥 클릭 = 닫기

    @Test func outsideClickClosesWithoutSwitching() {
        var s = mixed()
        #expect(s.handle(.dismiss) == [.cancel])
        #expect(!s.isActive)
        #expect(s.handle(.cmdReleased) == [])
    }

    @Test func outsideClickClosesEvenWithPaletteOpen() {
        var s = mixed()
        _ = s.openPalette(tile: 1, scope: .window, index: 0)
        #expect(s.handle(.dismiss) == [.hidePalette, .cancel])
        #expect(!s.isActive && s.palette == nil)
    }

    @Test func dismissIgnoredWhenInactive() {
        var s = session(3)
        #expect(s.handle(.dismiss) == [])
    }
}
