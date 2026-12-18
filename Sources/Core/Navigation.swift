/// The row cursor moves independently of persistent Commander marks.
public struct Navigation<ID: Hashable> {
    public private(set) var cursor: ID?
    public private(set) var marks: Set<ID> = []
    public private(set) var selected: Set<ID> = []
    public var targets: Set<ID> { marks.isEmpty ? selected : marks }

    public init() {}

    public mutating func reload(_ ids: [ID], sameFolder: Bool, returningTo: ID? = nil) {
        let available = Set(ids)
        if sameFolder {
            marks.formIntersection(available)
            selected.formIntersection(available)
        } else {
            marks.removeAll()
            selected.removeAll()
        }
        let preferred = sameFolder ? cursor : returningTo
        cursor = preferred.flatMap { available.contains($0) ? $0 : nil } ?? selected.first ?? ids.first
        if let cursor, selected.isEmpty { selected = [cursor] }
    }

    public mutating func select(_ ids: Set<ID>) {
        cursor = ids.subtracting(selected).first ?? ids.first
        selected = ids
    }

    public mutating func move(_ step: Int, in ids: [ID]) {
        guard !ids.isEmpty else { return }
        let index = cursor.flatMap { ids.firstIndex(of: $0) }
        let next = index.map { min(max(0, $0 + step), ids.count - 1) } ?? 0
        cursor = ids[next]
        selected = [ids[next]]
    }

    public mutating func toggle(in ids: [ID]) {
        guard let cursor else { move(0, in: ids); return }
        if marks.remove(cursor) == nil { marks.insert(cursor) }
        move(1, in: ids)
    }

    public mutating func clear() {
        marks.removeAll()
        selected = Set([cursor].compactMap { $0 })
    }
}
