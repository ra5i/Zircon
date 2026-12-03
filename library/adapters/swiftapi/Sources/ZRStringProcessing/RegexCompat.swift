// _StringProcessing additions from Swift 6 (iOS 18) for iOS 16.
//
// _RegexFactory.ignoreCapturesInTypedOutput(_:) builds a Regex<Substring> from
// a component. iOS 16's factory builds the same matching program with a
// single-branch orderedChoice. Difference: captures inside the component stay
// in the program (iOS 18 marks them ignored), so matching, ranges and
// wholeMatch behave the same, while reading a match's typed `output` for a
// component that contains captures may fail where iOS 18 returns the substring.
import _StringProcessing

extension _RegexFactory {
    public func ignoreCapturesInTypedOutput<R: RegexComponent>(_ component: R) -> Regex<Substring> {
        orderedChoice(component)
    }
}
