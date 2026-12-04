import SwiftUI
import UIKit

struct ShareImage: Identifiable {
    let id = UUID()
    let url: URL
}

/// Renders a provider card as a credential-free PNG for the share sheet.
@MainActor
enum ProviderShareRenderer {
    static func render(_ provider: ProviderRows, scheme: ColorScheme) -> ShareImage? {
        let renderer = ImageRenderer(content: ProviderShareCard(provider: provider, scheme: scheme).frame(width: 360))
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { return nil }
        let name = provider.name.replacingOccurrences(of: " ", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("OpenQuota-\(name).png")
        do { try data.write(to: url) } catch { return nil }
        return ShareImage(url: url)
    }
}

struct ProviderShareCard: View {
    let provider: ProviderRows
    let scheme: ColorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ProviderIcon(id: provider.id, size: 24)
                Text(provider.name).font(.headline)
                if let plan = provider.plan { Text(plan).font(.subheadline).foregroundStyle(.secondary) }
            }
            QuotaRowList(rows: provider.rows)
            HStack(spacing: 5) {
                ProviderIcon(id: "openquota", size: 12)
                Text("OpenQuota").font(.caption2.weight(.medium))
            }
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(20)
        .background(scheme == .dark ? Color(white: 0.11) : Color.white)
        .foregroundStyle(scheme == .dark ? Color.white : Color.black)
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
