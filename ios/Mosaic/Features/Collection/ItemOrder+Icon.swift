import MosaicCore

extension ItemOrder {
    /// The ported Flutter SVG for this order; used both as the toolbar glyph and
    /// inside the sort menu rows (docs/ios-plan.md §9.4).
    var iconName: String {
        switch self {
        case .addedAsc: "SortCalendarAscending"
        case .addedDesc: "SortCalendarDescending"
        case .modifiedAsc: "SortClockAscending"
        case .modifiedDesc: "SortClockDescending"
        }
    }
}
