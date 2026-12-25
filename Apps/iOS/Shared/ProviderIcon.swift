import SwiftUI
import UIKit

/// The provider's brand mark from the bundled asset catalog, or an SF Symbol for unknown providers.
struct ProviderIcon: View {
    let id: String
    var size: CGFloat = 18

    /// Account cards (`copilot@ab12cd34`) share their family's icon.
    private var family: String { id.split(separator: "@").first.map(String.init) ?? id }

    var body: some View {
        Group {
            if UIImage(named: "provider-\(family)") != nil {
                Image("provider-\(family)").resizable().scaledToFit()
            } else {
                Image(systemName: Self.fallbackSymbol(family)).resizable().scaledToFit().padding(size * 0.1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    static func fallbackSymbol(_ id: String) -> String {
        switch id {
        case "antigravity": "paperplane"
        case "claude": "sparkle"
        case "codex": "circle.hexagongrid"
        case "cursor": "cube"
        case "grok": "bolt.fill"
        case "mistral": "wind"
        case "ollama": "cloud"
        case "opencode": "chevron.left.forwardslash.chevron.right"
        case "openai": "brain"
        case "openrouter": "point.3.connected.trianglepath.dotted"
        case "qoder": "q.circle.fill"
        case "zai": "z.signal"
        default: "app.dashed"
        }
    }
}
