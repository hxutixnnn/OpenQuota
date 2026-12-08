import OpenQuotaCore
import SwiftUI
import UIKit

struct ShareImage: Identifiable {
    let id = UUID()
    let url: URL
}

/// Renders a provider card as a credential-free PNG for the share sheet. The card is the dashboard's
/// own anatomy, fed by the Mac's layout rows, so an export cannot drift from what's on screen.
@MainActor
enum ProviderShareRenderer {
    static func render(
        provider: LimitsLayout.Provider, plan: String?, scheme: ColorScheme, expanded: Bool
    ) -> ShareImage? {
        let renderer = ImageRenderer(
            content: ProviderShareCard(
                provider: provider, plan: plan, scheme: scheme, expanded: expanded
            ).frame(width: 360)
        )
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { return nil }
        let name = provider.displayName.replacingOccurrences(of: " ", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("OpenQuota-\(name).png")
        do { try data.write(to: url) } catch { return nil }
        return ShareImage(url: url)
    }
}

struct ProviderShareCard: View {
    let provider: LimitsLayout.Provider
    let plan: String?
    let scheme: ColorScheme
    /// The phone's own caret state, so an export matches the card on screen.
    let expanded: Bool

    private var dark: Bool { scheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: RowMetrics.headerToCardSpacing) {
            HStack(spacing: 5) {
                ProviderIcon(id: provider.id, size: 16)
                Text(provider.displayName).sectionHeaderFont().lineLimit(1)
                if let plan, !plan.isEmpty {
                    Text(plan).planBadgeFont().foregroundStyle(.secondary).lineLimit(1)
                }
            }
            VStack(spacing: 0) {
                MetricRows(rows: provider.alwaysVisible)
                if expanded, !provider.onDemand.isEmpty {
                    Divider()
                        .padding(.horizontal, RowMetrics.rowHorizontalPadding)
                        .padding(.vertical, 5)
                    MetricRows(rows: provider.onDemand)
                }
            }
            .padding(.vertical, RowMetrics.cardGutter)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
                    .fill(dark ? Color(white: 0.17) : Color(white: 0.96))
            )
            HStack(spacing: 5) {
                ProviderIcon(id: "openquota", size: 12)
                Text("OpenQuota").font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(20)
        .background(dark ? Color(white: 0.11) : Color.white)
        .foregroundStyle(dark ? Color.white : Color.black)
        .environment(\.colorScheme, scheme)
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
