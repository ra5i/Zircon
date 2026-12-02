// Charts APIs from iOS 17 for iOS 16. Exported under the Charts names.
// (BuilderTuple uses parameter packs, which the iOS 16 Swift runtime cannot
// instantiate; build.sh exports trapping stubs for it instead.)
import Charts
import SwiftUI

extension ChartProxy {
    public var plotFrame: Anchor<CGRect>? { plotAreaFrame }
}
