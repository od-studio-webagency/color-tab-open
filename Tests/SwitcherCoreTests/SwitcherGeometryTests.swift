import CoreGraphics
import Testing
@testable import SwitcherCore

@Suite struct SwitcherGeometryTests {
    let main = CGSize(width: 100, height: 80)
    let small = CGSize(width: 48, height: 48)

    @Test func mainGridThenSmallRowBelow() {
        let g = SwitcherGeometry(mainCount: 5, smallCount: 3, main: main, small: small, maxWidth: 400)
        // 폭 400 안에 100짜리 칸 3열
        #expect(g.mainColumns == 3)
        #expect(g.frames.count == 8)
        #expect(g.frames[0].origin == CGPoint(x: SwitcherGeometry.padding, y: SwitcherGeometry.padding))
        #expect(g.frames[3].minY == g.frames[0].maxY + SwitcherGeometry.gap)
        // 작은 칸은 큰 칸 아래, 구분 간격 뒤에서 시작
        let mainBottom = g.frames[0..<5].map(\.maxY).max()!
        #expect(g.frames[5].minY == mainBottom + SwitcherGeometry.sectionGap)
        #expect(g.frames[5].size == small)
        #expect(g.frames[6].minX == g.frames[5].maxX + SwitcherGeometry.smallGap)
        #expect(g.separatorY != nil)
        // 캡션 줄까지 포함한 높이
        #expect(g.size.height == g.frames[7].maxY + SwitcherGeometry.captionHeight + SwitcherGeometry.padding)
    }

    @Test func smallRowWrapsAtPanelWidth() {
        let g = SwitcherGeometry(mainCount: 2, smallCount: 6, main: main, small: small, maxWidth: 1000)
        // 큰 칸 2개 폭(210) 안에 작은 칸 3개(48*3+8*2=160)까지, 4개(216)는 넘침
        #expect(g.frames[2].minY == g.frames[4].minY)
        #expect(g.frames[5].minY > g.frames[4].minY)
    }

    @Test func onlySmallTiles() {
        let g = SwitcherGeometry(mainCount: 0, smallCount: 2, main: main, small: small, maxWidth: 400)
        #expect(g.frames[0].origin == CGPoint(x: SwitcherGeometry.padding, y: SwitcherGeometry.padding))
        #expect(g.separatorY == nil)
    }

    @Test func captionAlwaysBelowForSystemStats() {
        let g = SwitcherGeometry(mainCount: 2, smallCount: 0, main: main, small: small, maxWidth: 400)
        #expect(g.captionFrame?.minY == g.frames[1].maxY)
        #expect(g.size.height == g.frames[1].maxY + SwitcherGeometry.captionHeight + SwitcherGeometry.padding)
        #expect(g.separatorY == nil)
    }

    @Test func noTilesNoCaption() {
        let g = SwitcherGeometry(mainCount: 0, smallCount: 0, main: main, small: small, maxWidth: 400)
        #expect(g.captionFrame == nil)
    }

    @Test func hitTesting() {
        let g = SwitcherGeometry(mainCount: 2, smallCount: 1, main: main, small: small, maxWidth: 400)
        #expect(g.index(at: CGPoint(x: g.frames[1].midX, y: g.frames[1].midY)) == 1)
        #expect(g.index(at: CGPoint(x: g.frames[2].midX, y: g.frames[2].midY)) == 2)
        #expect(g.index(at: CGPoint(x: 1, y: 1)) == nil)
    }
}

@Suite struct InsertionTests {
    // 큰 칸 100×80, 3열 → 0 1 2 / 3 4
    let g = SwitcherGeometry(mainCount: 5, smallCount: 2, main: CGSize(width: 100, height: 80),
                             small: CGSize(width: 48, height: 48), maxWidth: 400)

    @Test func leftHalfInsertsBefore() {
        let f = g.frames[1]
        #expect(g.insertionIndex(at: CGPoint(x: f.minX + 10, y: f.midY)) == 1)
    }

    @Test func rightHalfInsertsAfter() {
        let f = g.frames[1]
        #expect(g.insertionIndex(at: CGPoint(x: f.maxX - 10, y: f.midY)) == 2)
    }

    @Test func gapsAndOutsideUseNearestTile() {
        let f = g.frames[4]
        #expect(g.insertionIndex(at: CGPoint(x: f.maxX + 60, y: f.midY)) == 5)
        #expect(g.insertionIndex(at: CGPoint(x: -50, y: -50)) == 0)
    }

    @Test func markerSitsInGapBeforeOrAfter() {
        let m1 = g.insertionMarker(for: 1)
        #expect(m1.midX == (g.frames[0].maxX + g.frames[1].minX) / 2)
        #expect(m1.minY == g.frames[1].minY && m1.height == g.frames[1].height)
        let mEnd = g.insertionMarker(for: 5)
        #expect(mEnd.minX > g.frames[4].maxX)
    }
}
