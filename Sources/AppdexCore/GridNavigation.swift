/// Keyboard movement through a row-major grid of `count` items.
public enum GridNavigation {
    public enum Direction: Sendable { case up, down, left, right }

    /// The index selected after moving from `index`, or `index` unchanged when
    /// the move would leave the grid.
    ///
    /// - Up on the top row stays put (it doesn't jump to the first item).
    /// - Down from a column the last, partial row doesn't reach lands on the
    ///   last item, so you can always reach the end with ↓.
    /// - Left/right wrap across row ends, stopping at the first/last item.
    public static func move(from index: Int, _ direction: Direction, count: Int, columns: Int) -> Int {
        guard count > 0, columns > 0 else { return 0 }
        let index = min(max(index, 0), count - 1)
        switch direction {
        case .left:
            return max(index - 1, 0)
        case .right:
            return min(index + 1, count - 1)
        case .up:
            return index >= columns ? index - columns : index
        case .down:
            let lastRow = (count - 1) / columns
            guard index / columns < lastRow else { return index }
            return min(index + columns, count - 1)
        }
    }
}
