import SwiftUI

/// Inter, bundled offline (OFL). Sizes are relative to a system text style so
/// Dynamic Type scales — never a fixed `.system(size:)` (docs/parity.md row 24).
extension Font {
    /// 32/700
    static let mosaicH1 = Font.custom("Inter-Bold", size: 32, relativeTo: .largeTitle)
    /// 24/600
    static let mosaicH2 = Font.custom("Inter-SemiBold", size: 24, relativeTo: .title2)
    /// 18/500
    static let mosaicH3 = Font.custom("Inter-Medium", size: 18, relativeTo: .headline)
    /// 16/400
    static let mosaicBody = Font.custom("Inter-Regular", size: 16, relativeTo: .body)
    /// 14/400
    static let mosaicSecondary = Font.custom("Inter-Regular", size: 14, relativeTo: .subheadline)
    /// 12/400
    static let mosaicTertiary = Font.custom("Inter-Regular", size: 12, relativeTo: .caption)
}
