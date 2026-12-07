import SwiftUI

/// The line above the content for a layout write that needs the user's attention: a 409 refetch, a
/// refused edit, or the pin cap. Not an error state: the dashboard behind it is still usable.
struct NoticeBanner: View {
    let notice: LayoutNotice
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: notice.tone == .notice ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(notice.tone == .notice ? Theme.notice : Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.message)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                if let detail = notice.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.notice.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.cardCornerRadius))
    }
}
