import Testing
@testable import AppdexCore

@Suite struct GridNavigationTests {
    // A 7-column grid of 17 items:
    //  0  1  2  3  4  5  6
    //  7  8  9 10 11 12 13
    // 14 15 16
    private func move(_ index: Int, _ direction: GridNavigation.Direction) -> Int {
        GridNavigation.move(from: index, direction, count: 17, columns: 7)
    }

    @Test func upOnTopRowStaysPut() {
        #expect(move(3, .up) == 3)
        #expect(move(0, .up) == 0)
        #expect(move(10, .up) == 3)
    }

    @Test func downMovesARowAndClampsIntoPartialLastRow() {
        #expect(move(3, .down) == 10)
        #expect(move(8, .down) == 15)
        // Column 5 doesn't exist in the last row: land on the last item.
        #expect(move(12, .down) == 16)
        // Already on the last row: stay put.
        #expect(move(15, .down) == 15)
    }

    @Test func leftRightWrapRowsAndStopAtEnds() {
        #expect(move(6, .right) == 7)
        #expect(move(7, .left) == 6)
        #expect(move(0, .left) == 0)
        #expect(move(16, .right) == 16)
    }

    @Test func emptyGridAndOutOfRangeIndexAreSafe() {
        #expect(GridNavigation.move(from: 5, .down, count: 0, columns: 7) == 0)
        #expect(GridNavigation.move(from: 99, .left, count: 3, columns: 7) == 1)
    }
}
