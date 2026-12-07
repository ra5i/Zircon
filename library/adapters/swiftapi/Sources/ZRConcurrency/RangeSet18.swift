// Swift.RangeSet (iOS 18 standard library), as far as apps' SwiftUI text selection uses it.
public struct RangeSet<Bound: Comparable>: Equatable {
    public struct Ranges: Equatable {
        var items: [Range<Bound>]
        public var count: Int { items.count }
    }
    var _ranges: Ranges
    public var ranges: Ranges { _ranges }

    public init() { _ranges = Ranges(items: []) }
    public init(_ range: Range<Bound>) { _ranges = Ranges(items: range.isEmpty ? [] : [range]) }
    /// Sorted, merged, without empty ranges, as the standard library keeps them.
    public init<S: Sequence>(_ ranges: S) where S.Element == Range<Bound> {
        var out: [Range<Bound>] = []
        for r in ranges.filter({ !$0.isEmpty }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = out.last, r.lowerBound <= last.upperBound {
                out[out.count - 1] = last.lowerBound..<Swift.max(last.upperBound, r.upperBound)
            } else {
                out.append(r)
            }
        }
        _ranges = Ranges(items: out)
    }
    public var isEmpty: Bool { _ranges.items.isEmpty }
    public func contains(_ value: Bound) -> Bool { _ranges.items.contains { $0.contains(value) } }
}

// Set algebra on RangeSet; results stay sorted and merged through init(_:).
extension RangeSet {
    public mutating func formUnion(_ other: __owned RangeSet<Bound>) {
        self = RangeSet(_ranges.items + other._ranges.items)
    }
    public func union(_ other: __owned RangeSet<Bound>) -> RangeSet<Bound> {
        RangeSet(_ranges.items + other._ranges.items)
    }
    public func subtracting(_ other: RangeSet<Bound>) -> RangeSet<Bound> {
        var out: [Range<Bound>] = []
        for r in _ranges.items {
            var pieces = [r]
            for cut in other._ranges.items {
                pieces = pieces.flatMap { p -> [Range<Bound>] in
                    guard p.overlaps(cut) else { return [p] }
                    var keep: [Range<Bound>] = []
                    if p.lowerBound < cut.lowerBound { keep.append(p.lowerBound..<cut.lowerBound) }
                    if cut.upperBound < p.upperBound { keep.append(cut.upperBound..<p.upperBound) }
                    return keep
                }
            }
            out += pieces
        }
        return RangeSet(out)
    }
    public func isSubset(of other: RangeSet<Bound>) -> Bool {
        _ranges.items.allSatisfy { r in other._ranges.items.contains { $0.lowerBound <= r.lowerBound && r.upperBound <= $0.upperBound } }
    }
}
