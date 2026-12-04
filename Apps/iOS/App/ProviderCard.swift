import SwiftUI

struct ProviderCard: View {
    let provider: ProviderRows
    let isCollapsed: Bool
    let toggle: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var shareImage: ShareImage?
    @State private var shareFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !isCollapsed {
                QuotaRowList(rows: provider.rows, animated: true)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        .clipped()
        .sheet(item: $shareImage) { ActivityView(url: $0.url).presentationDetents([.medium, .large]) }
        .alert("Couldn't Create Image", isPresented: $shareFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("OpenQuota couldn't render this card. Try again.")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ProviderIcon(id: provider.id, size: 22)
            Text(provider.name).font(.headline).lineLimit(1)
            if let plan = provider.plan { Text(plan).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            Spacer(minLength: 4)
            if provider.stale { Image(systemName: "clock.badge.exclamationmark").foregroundStyle(.orange) }
            if isCollapsed, let primary = provider.primary { collapsedSummary(primary) }
            Button("Share Card", systemImage: "camera", action: share)
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.snappy) { toggle() } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isCollapsed ? "Expands the card" : "Collapses the card")
    }

    private func collapsedSummary(_ primary: QuotaRow) -> some View {
        HStack(spacing: 3) {
            if primary.isDepleted { Image(systemName: "flame.fill").font(.caption2) }
            Text(primary.percentLeft.map { "\($0)% left" } ?? primary.headline).font(.subheadline.monospacedDigit()).lineLimit(1)
        }
        .foregroundStyle(primary.severity.color)
    }

    private func share() {
        if let image = ProviderShareRenderer.render(provider, scheme: colorScheme) { shareImage = image } else { shareFailed = true }
    }
}

/// A provider's quota rows with hairline dividers, shared by the dashboard card and the shared image.
struct QuotaRowList: View {
    let rows: [QuotaRow]
    var animated = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Divider() }
                QuotaRowView(row: row, animated: animated)
            }
        }
    }
}

struct QuotaRowView: View {
    let row: QuotaRow
    var animated = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var stacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            adaptive {
                Text(row.title).font(.subheadline)
                if !stacked { Spacer() }
                headline
            }
            if row.fractionUsed != nil { QuotaBar(row: row, animated: animated) }
            if let reset = row.resetText {
                adaptive {
                    Text(reset)
                    if !stacked { Spacer() }
                    if let clock = row.resetClock { Text(clock).monospacedDigit() }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var headline: some View {
        HStack(spacing: 4) {
            if row.isDepleted { Image(systemName: "flame.fill").font(.caption) }
            Text(row.headline).font(.subheadline.monospacedDigit())
        }
        .foregroundStyle(row.isDepleted ? AnyShapeStyle(row.severity.color) : AnyShapeStyle(.secondary))
    }

    private func adaptive<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout { content() }
    }
}
