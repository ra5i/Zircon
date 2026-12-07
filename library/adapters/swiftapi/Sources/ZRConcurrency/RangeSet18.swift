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
