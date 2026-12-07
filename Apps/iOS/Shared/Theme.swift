import SwiftUI

/// The Mac popover's palette and regular-density metrics, ported to iOS. The reference points come
/// from Sources/OpenUsage/Support/Theme.swift and Sources/OpenUsage/Stores/DensitySetting.swift so the
/// two surfaces read the same; fonts go through `@ScaledMetric` (see the modifiers below) so Dynamic
/// Type still grows them, and touch-only chrome gets a 44pt target where the Mac can use 14.
enum Theme {
    static func meterFill(_ severity: MeterSeverity?) -> Color {
        switch severity {
        case .normal: Color(uiColor: .systemBlue)
        case .warning: Color(uiColor: .systemYellow)
        case .critical: Color(uiColor: .systemRed)
        case nil: Color(uiColor: .systemGray)
        }
    }

    static let notice = Color.orange
    static let positive = Color(uiColor: .systemGreen)

    static let cardCornerRadius: CGFloat = 12
    static var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
    }

    /// The page tray behind the grouped cards (`textBackgroundColor` on the Mac).
    static var tray: Color { Color(uiColor: .systemBackground) }
    /// The subtle grouped fill that lifts a card off the tray.
    static var card: Color { Color(uiColor: .secondarySystemBackground) }
}

/// The Mac's `"normal" | "warning" | "critical"` wire names.
enum MeterSeverity: String {
    case normal, warning, critical

    init?(wire: String?) {
        guard let wire else { return nil }
        self.init(rawValue: wire)
    }
}

/// Regular-density row geometry from `DensitySetting`.
enum RowMetrics {
    static let barRowPadding: CGFloat = 10
    static let meterHeight: CGFloat = 5
    static let trendChartHeight: CGFloat = 18
    static let textRowPadding: CGFloat = 6
    static let condensedTextRowTopPadding: CGFloat = 2
    static let rowInnerSpacing: CGFloat = 4
    static let sectionSpacing: CGFloat = 14
    static let headerToCardSpacing: CGFloat = 4
    static let cardGutter: CGFloat = 5
    static let controlRowPadding: CGFloat = 9
    static let pagePadding: CGFloat = 16
    static let rowHorizontalPadding: CGFloat = 14
    static let caretTouchHeight: CGFloat = 44
    static let touchTarget: CGFloat = 44
    static let paceTickWidth: CGFloat = 2
    static let paceTickOverhang: CGFloat = 4
}

// MARK: - Type scale (Mac point sizes, scaled by Dynamic Type)

/// Metric row label and the provider name: 14pt semibold, the Mac's headline step.
private struct RowLabelFont: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 14

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .semibold))
    }
}

/// Under-bar readings, resets, warnings, text-row values: 12pt regular.
private struct RowSupportingFont: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 12

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .regular))
    }
}

/// Text-row label: 12pt semibold, like `WidgetRowView.labelColumn`.
private struct RowTextLabelFont: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 12

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .semibold))
    }
}

/// Provider name in a section header: 14pt semibold.
private struct SectionHeaderFont: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 14

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .semibold))
    }
}

/// Plan badge and the chart note: 11pt, one step below supporting.
private struct PlanBadgeFont: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 11

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .regular))
    }
}

/// Text-row subtitle: 11pt caption.
private struct RowSubtitleFont: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 11

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .regular))
    }
}

extension View {
    func rowLabelFont() -> some View { modifier(RowLabelFont()) }
    func rowSupportingFont() -> some View { modifier(RowSupportingFont()) }
    func rowTextLabelFont() -> some View { modifier(RowTextLabelFont()) }
    func sectionHeaderFont() -> some View { modifier(SectionHeaderFont()) }
    func planBadgeFont() -> some View { modifier(PlanBadgeFont()) }
    func rowSubtitleFont() -> some View { modifier(RowSubtitleFont()) }
}
