import OpenQuotaCore
import SwiftUI

/// One provider's Customize detail: Always Visible and On Demand cards, a star per metric (two per
/// provider, like the Mac), and drag-to-reorder within a section or across the divider.
///
/// The drag intentionally reorders only on drop. Moving the source row between the two `ForEach`es
/// mid-gesture tears its gesture down in SwiftUI (the Mac works around this with one container
/// gesture); leaving the list still keeps the drag alive, so a cross-section move is one clean write.
struct CustomizeProviderDetailView: View {
    let model: ViewerModel
    let providerID: String

    @State private var frames: [String: CGRect] = [:]
    @State private var sectionFrames: [String: CGRect] = [:]
    @State private var drag: MetricDrag?
    @State private var drop: RowDrop?
    @State private var dropY: CGFloat?
    @State private var dropX: CGFloat?
    @State private var dropWidth: CGFloat?

    private static let space = "customize-metrics"

    private var provider: LimitsLayout.Provider? { model.layout?.provider(id: providerID) }
    private var alwaysRows: [LimitsLayout.Row] { provider?.rows(in: .always) ?? [] }
    private var onDemandRows: [LimitsLayout.Row] { provider?.rows(in: .onDemand) ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RowMetrics.sectionSpacing) {
                if let notice = model.notice {
                    NoticeBanner(notice: notice) { model.dismissNotice() }
                }
                section("Always Visible", rows: alwaysRows, placement: .always)
                section("On Demand", rows: onDemandRows, placement: .onDemand)
                Text("Drag a metric by its handle to reorder it, or across the divider to move it behind the card's caret.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                Text("The switch shows or hides a metric on the dashboard, on both this phone and your Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }
            .padding(.horizontal, RowMetrics.pagePadding)
            .padding(.vertical, 12)
            .coordinateSpace(name: Self.space)
            .onPreferenceChange(MetricFrameKey.self) { frames = $0 }
            .onPreferenceChange(MetricSectionFrameKey.self) { sectionFrames = $0 }
            .overlay(alignment: .topLeading) { dropIndicator }
            .overlay(alignment: .topLeading) { liftPreview }
        }
        .background(Theme.tray)
        .scrollDisabled(drag != nil)
        .navigationTitle(provider?.displayName ?? "Metrics")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sections

    private func section(
        _ title: String, rows: [LimitsLayout.Row], placement: LimitsLayout.Row.Placement
    ) -> some View {
        VStack(alignment: .leading, spacing: RowMetrics.headerToCardSpacing) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            VStack(spacing: 0) {
                if rows.isEmpty {
                    emptyDropZone(placement: placement)
                } else {
                    ForEach(rows) { row in
                        metricRow(row)
                    }
                }
            }
            .background(Theme.cardShape.fill(Theme.card))
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: MetricSectionFrameKey.self,
                        value: [Self.sectionKey(placement): proxy.frame(in: .named(Self.space))]
                    )
                }
            }
        }
    }

    private func metricRow(_ row: LimitsLayout.Row) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: RowMetrics.touchTarget, height: RowMetrics.touchTarget)
                .contentShape(Rectangle())
                .gesture(dragGesture(for: row))
                .accessibilityLabel("Reorder \(row.title)")
            Text(row.title)
                .rowLabelFont()
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            starButton(row)
            enabledToggle(row)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .frame(minHeight: RowMetrics.touchTarget)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: MetricFrameKey.self,
                    value: [row.id: proxy.frame(in: .named(Self.space))]
                )
            }
        }
    }

    private func starButton(_ row: LimitsLayout.Row) -> some View {
        Button {
            if row.pinned {
                model.edit { $0.setPinned(false, rowID: row.id, in: providerID) }
            } else if model.layout?.pinnedCount(in: providerID) ?? 0 >= 2 {
                model.showPinCap()
            } else {
                model.edit { $0.setPinned(true, rowID: row.id, in: providerID) }
            }
        } label: {
            Image(systemName: row.pinned ? "star.fill" : "star")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(row.pinned ? Color.accentColor : Color.secondary)
                .frame(width: RowMetrics.touchTarget, height: RowMetrics.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.pinned ? "Unstar \(row.title)" : "Star \(row.title)")
    }

    /// On/off for one metric on the shared dashboard, the phone's copy of the Mac's Customize switch.
    /// A metric that is off stays listed here and on the Mac, so either side can turn it back on.
    private func enabledToggle(_ row: LimitsLayout.Row) -> some View {
        Toggle("", isOn: Binding(
            get: { row.isOnDashboard },
            set: { isOn in model.edit { $0.setRowEnabled(isOn, rowID: row.id, in: providerID) } }
        ))
        .labelsHidden()
        .accessibilityLabel(row.isOnDashboard ? "Hide \(row.title)" : "Show \(row.title)")
    }

    private func emptyDropZone(placement: LimitsLayout.Row.Placement) -> some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .foregroundStyle(.tertiary)
            .frame(height: 44)
            .padding(8)
            .overlay {
                Text("Drag metrics here")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .accessibilityLabel("Drag metrics here")
    }

    // MARK: - Drag

    private struct MetricDrag: Equatable {
        let rowID: String
        let title: String
        var location: CGPoint
    }

    private func dragGesture(for row: LimitsLayout.Row) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if drag == nil {
                    drag = MetricDrag(rowID: row.id, title: row.title, location: value.location)
                } else if var current = drag {
                    current.location = value.location
                    drag = current
                }
                updateDrop(at: value.location, dragging: row.id)
            }
            .onEnded { value in
                updateDrop(at: value.location, dragging: row.id)
                if let drop {
                    model.edit { layout in
                        layout.moveRow(row.id, in: providerID, to: drop)
                    }
                }
                drag = nil
                self.drop = nil
                dropY = nil
            }
    }

    /// Resolves the pointer to a section and an insertion row. A section's card frame is the hit area:
    /// its upper half inserts above a row, the lower half at the end. The gap between the two cards
    /// picks whichever card edge is closer, so a drag keeps a sensible target while crossing.
    private func updateDrop(at location: CGPoint, dragging rowID: String) {
        let placement = targetPlacement(at: location)
        let rows = placement == .always ? alwaysRows : onDemandRows
        let visible = rows.filter { $0.id != rowID }

        var before: String?
        for row in visible {
            guard let frame = frames[row.id] else { continue }
            if location.y < frame.midY {
                before = row.id
                break
            }
        }
        let target = RowDrop(placement: placement, before: before)
        guard target != drop else { return }
        drop = target

        let sectionFrame = sectionFrames[Self.sectionKey(placement)]
        let indicatorY: CGFloat?
        if let before, let frame = frames[before] {
            indicatorY = frame.minY
        } else if let last = visible.last, let frame = frames[last.id] {
            indicatorY = frame.maxY
        } else if let sectionFrame {
            indicatorY = sectionFrame.minY + 8
        } else {
            indicatorY = nil
        }
        dropY = indicatorY
        dropX = (sectionFrame?.minX ?? 0) + RowMetrics.rowHorizontalPadding
        dropWidth = max(0, (sectionFrame?.width ?? 0) - RowMetrics.rowHorizontalPadding * 2)
    }

    private func targetPlacement(at location: CGPoint) -> LimitsLayout.Row.Placement {
        let always = sectionFrames[Self.sectionKey(.always)]
        let onDemand = sectionFrames[Self.sectionKey(.onDemand)]
        if let always, always.contains(location) { return .always }
        if let onDemand, onDemand.contains(location) { return .onDemand }
        if let always, let onDemand {
            return abs(location.y - always.maxY) < abs(location.y - onDemand.minY) ? .always : .onDemand
        }
        return always != nil ? .always : .onDemand
    }

    private static func sectionKey(_ placement: LimitsLayout.Row.Placement) -> String {
        placement == .always ? "always" : "onDemand"
    }

    @ViewBuilder
    private var dropIndicator: some View {
        if let dropY, let dropX, let dropWidth, drag != nil {
            Capsule()
                .fill(Color.accentColor)
                .frame(width: dropWidth, height: 2)
                .offset(x: dropX, y: dropY - 1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var liftPreview: some View {
        if let drag {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(drag.title)
                    .rowLabelFont()
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: RowMetrics.touchTarget)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            .position(drag.location)
            .allowsHitTesting(false)
        }
    }
}

private struct MetricFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct MetricSectionFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}
