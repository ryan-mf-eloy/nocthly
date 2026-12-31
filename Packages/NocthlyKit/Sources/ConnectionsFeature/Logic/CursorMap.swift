/// Moving with the arrow keys over a page made of lists and grids, one below the other.
nonisolated struct CursorMap<Item: Hashable> {
    enum Direction { case up, down, left, right }

    struct Section {
        var items: [Item]
        var columns = 1
    }

    var sections: [Section]

    init(_ sections: [Section]) { self.sections = sections.filter { !$0.items.isEmpty } }

    func next(from item: Item?, _ direction: Direction) -> Item? {
        guard let item, let (section, index) = find(item) else {
            return direction == .up ? sections.last?.items.last : sections.first?.items.first
        }
        let current = sections[section]
        let column = index % current.columns
        switch direction {
        case .left: return column > 0 ? current.items[index - 1] : item
        case .right:
            return column < current.columns - 1 && index + 1 < current.items.count ? current.items[index + 1] : item
        case .down:
            let isLastRow = index / current.columns == (current.items.count - 1) / current.columns
            if !isLastRow { return current.items[min(index + current.columns, current.items.count - 1)] }
            guard section + 1 < sections.count else { return item }
            let below = sections[section + 1]
            return below.items[min(column, below.columns - 1, below.items.count - 1)]
        case .up:
            if index >= current.columns { return current.items[index - current.columns] }
            guard section > 0 else { return item }
            let above = sections[section - 1]
            let rowStart = (above.items.count - 1) / above.columns * above.columns
            return above.items[min(rowStart + min(column, above.columns - 1), above.items.count - 1)]
        }
    }

    private func find(_ item: Item) -> (section: Int, index: Int)? {
        for (number, section) in sections.enumerated() {
            if let index = section.items.firstIndex(of: item) { return (number, index) }
        }
        return nil
    }
}
