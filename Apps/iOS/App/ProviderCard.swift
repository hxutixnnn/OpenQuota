import OpenQuotaCore
import SwiftUI

/// A provider section on the dashboard, mirroring the Mac popover: a header (mark, name, plan) above a
/// grouped card of the Mac's rows, with the Always Visible rows always drawn and the On Demand rows
/// behind a centered caret when the Mac's layout says they exist.
///
/// Everything here is an action the Mac also offers, reachable the way a phone expects: tap a row to
/// open its Customize detail, press and hold for the Mac's right-click menu (hide, star, refresh), and
/// drag the header to reorder providers. Expansion is the phone's own state (`isExpanded`), never the
/// Mac's.
struct ProviderCard: View {
    let provider: LimitsLayout.Provider
    let plan: String?
    let stale: Bool
    let isExpanded: Bool
    let onToggleExpanded: () -> Void
    let onCustomize: () -> Void
    let onHideProvider: () -> Void
    let onRefresh: () -> Void
    let onHideRow: (LimitsLayout.Row) -> Void
    let onToggleRowPin: (LimitsLayout.Row) -> Void
    /// Live header drag in `ProviderCard.dragSpace`: called with (location, finished).
    let onHeaderDrag: (CGPoint, Bool) -> Void

    /// The coordinate space the dashboard's card frames live in; the header drag reports locations in it.
    static let dragSpace = "ios-dashboard"

    @Environment(\.colorScheme) private var colorScheme
    @State private var shareImage: ShareImage?
    @State private var shareFailed = false

    private var hasOnDemand: Bool { !provider.onDemand.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: RowMetrics.headerToCardSpacing) {
            header
            card
        }
        .sheet(item: $shareImage) { ActivityView(url: $0.url).presentationDetents([.medium, .large]) }
        .alert("Couldn't Create Image", isPresented: $shareFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("OpenQuota couldn't render this card. Try again.")
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            ProviderIcon(id: provider.id, size: 16)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(provider.displayName)
                    .sectionHeaderFont()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let plan, !plan.isEmpty {
                    Text(plan)
                        .planBadgeFont()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if stale {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel("Outdated")
                }
            }
            Spacer(minLength: 8)
            Button {
                share()
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: RowMetrics.touchTarget, height: RowMetrics.touchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share \(provider.displayName) Card")
        }
        .padding(.horizontal, 8)
        // 44pt target, 20pt visual row: the extra hit area sits in the header/card gutter.
        .padding(.vertical, -10)
        .contentShape(Rectangle())
        .onTapGesture(perform: onCustomize)
        .gesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.dragSpace))
                .onChanged { onHeaderDrag($0.location, false) }
                .onEnded { onHeaderDrag($0.location, true) }
        )
        .contextMenu {
            Button("Customize \(provider.displayName)", systemImage: "slider.horizontal.3", action: onCustomize)
            Divider()
            Button("Refresh \(provider.displayName)", systemImage: "arrow.clockwise", action: onRefresh)
            Divider()
            Button("Hide \(provider.displayName)", systemImage: "eye.slash", action: onHideProvider)
        }
        .accessibilityHint("Opens this provider's Customize detail")
    }

    private var card: some View {
        VStack(spacing: 0) {
            MetricRows(
                rows: provider.alwaysVisible,
                providerName: provider.displayName,
                onTap: onCustomize,
                onHide: onHideRow,
                onTogglePin: onToggleRowPin,
                onRefresh: onRefresh,
                onCustomize: onCustomize
            )
            if hasOnDemand {
                if isExpanded {
                    Divider()
                        .padding(.horizontal, RowMetrics.rowHorizontalPadding)
                        .padding(.vertical, 5)
                    MetricRows(
                        rows: provider.onDemand,
                        providerName: provider.displayName,
                        onTap: onCustomize,
                        onHide: onHideRow,
                        onTogglePin: onToggleRowPin,
                        onRefresh: onRefresh,
                        onCustomize: onCustomize
                    )
                }
                caret
            }
        }
        .padding(.vertical, RowMetrics.cardGutter)
        .background(Theme.cardShape.fill(Theme.card))
    }

    private var caret: some View {
        Button(action: onToggleExpanded) {
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: RowMetrics.caretTouchHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Keep the touch target while matching the Mac's compact caret row.
        .padding(.vertical, -10)
        .accessibilityLabel(isExpanded ? "Show less" : "Show more")
    }

    private func share() {
        if let image = ProviderShareRenderer.render(
            provider: provider, plan: plan, scheme: colorScheme, expanded: isExpanded
        ) {
            shareImage = image
        } else {
            shareFailed = true
        }
    }
}

/// A run of rows in card order. Text rows pull up when the row above is also text, like the Mac's
/// `condensedTextRowOffsets`; the rule never crosses the Always/On Demand divider because each run is
/// its own `MetricRows`.
///
/// Each row answers a tap (open Customize) and a press-and-hold (the Mac's right-click menu), so the
/// phone reaches the same verbs the Mac's dashboard does.
struct MetricRows: View {
    let rows: [LimitsLayout.Row]
    var providerName: String = ""
    var onTap: () -> Void = {}
    var onHide: (LimitsLayout.Row) -> Void = { _ in }
    var onTogglePin: (LimitsLayout.Row) -> Void = { _ in }
    var onRefresh: () -> Void = {}
    var onCustomize: () -> Void = {}

    var body: some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            MetricRowView(row: row, condensedTop: isCondensed(index))
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
                .contextMenu {
                    if row.pinned {
                        Button("Unstar", systemImage: "star.slash") { onTogglePin(row) }
                    } else {
                        Button("Star for menu bar", systemImage: "star") { onTogglePin(row) }
                    }
                    Button("Hide \(row.title)", systemImage: "eye.slash") { onHide(row) }
                    Divider()
                    Button("Refresh \(providerName)", systemImage: "arrow.clockwise", action: onRefresh)
                    Button("Customize…", systemImage: "slider.horizontal.3", action: onCustomize)
                }
                .accessibilityHint("Opens \(providerName) in Customize")
        }
    }

    private func isCondensed(_ index: Int) -> Bool {
        guard index > 0 else { return false }
        return rows[index].kind == .text && rows[index - 1].kind == .text
    }
}
