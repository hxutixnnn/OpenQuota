import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct IPhoneShareSettingsSection: View {
    @Bindable var share: IPhoneShareStore
    @Environment(LayoutStore.self) private var layout
    @AppStorage(DensitySetting.key) private var density = DensitySetting.regular
    @State private var showsPairing = false
    @State private var confirmsReset = false
    @State private var copyResult: String?

    var body: some View {
        VStack(alignment: .leading, spacing: density.headerToCardSpacing) {
            Text("iPhone")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Share With iPhone").accessibilityHidden(true)
                    Spacer(minLength: 8)
                    Toggle("Share With iPhone", isOn: $share.enabled)
                        .settingsSwitchStyle()
                }
                Text("Shares quota limits with a paired iPhone on the same Wi-Fi or over Tailscale. Use trusted Wi-Fi only because local traffic isn’t encrypted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if share.enabled {
                    if let error = share.error {
                        Text(error).font(.caption).foregroundStyle(Theme.notice)
                    } else if !share.isReady {
                        Text("Starting local sharing…").font(.caption).foregroundStyle(.secondary)
                    }

                    if share.isReady, let token = share.token {
                        Divider()
                        HStack {
                            Button(showsPairing ? "Hide Pairing Details" : "Show Pairing Details") {
                                if !showsPairing { share.refreshPairingDetails() }
                                showsPairing.toggle()
                            }
                            Spacer(minLength: 4)
                            Button(role: .destructive) {
                                confirmsReset = true
                            } label: {
                                Text("Reset Token").foregroundStyle(Color.red)
                            }
                        }
                        if showsPairing { pairingDetails(token: token) }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, density.controlRowPadding)
            .cardSurface()
        }
        .onChange(of: share.enabled) { _, _ in clearPairingDetails() }
        .onChange(of: share.token) { _, _ in clearPairingDetails() }
        .onChange(of: layout.screen) { _, screen in
            if screen != .settings { clearPairingDetails() }
        }
        .onDisappear { clearPairingDetails() }
        .alert("Reset Pairing Token?", isPresented: $confirmsReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset Token", role: .destructive) { share.resetToken() }
        } message: {
            Text("Previously paired iPhones will need to pair again.")
        }
    }

    private func pairingDetails(token: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let url = share.pairingURL, let code = qrCode(url) {
                Image(decorative: code, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 128, height: 128)
                    .padding(8)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("iPhone pairing QR code")
                Text("Scan the code in OpenQuota on your iPhone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("The pairing code is unavailable. Use the Mac’s local address and this token to pair manually.")
                    .font(.caption)
                    .foregroundStyle(Theme.notice)
            }
            HStack(alignment: .top, spacing: 8) {
                Text(token)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .privacySensitive()
                Spacer(minLength: 0)
                Button("Copy Token") { copyPairingValue(token, isLink: false) }
                    .accessibilityLabel("Copy Pairing Token")
            }
            if let url = share.pairingURL {
                if let remoteHost = share.remoteHost {
                    Text("Tailscale fallback: \(remoteHost)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Copy Link") { copyPairingValue(url.absoluteString, isLink: true) }
                    .accessibilityLabel("Copy Pairing Link")
            }
            if let copyResult { Text(copyResult).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func copyPairingValue(_ value: String, isLink: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(value, forType: .string) {
            copyResult = isLink ? "Pairing link copied." : "Token copied."
        } else {
            AppLog.error(.localAPI, "Couldn’t copy iPhone pairing details")
            copyResult = isLink ? "Couldn’t copy the pairing link." : "Couldn’t copy the token."
        }
    }

    private func qrCode(_ url: URL) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }

    private func clearPairingDetails() {
        showsPairing = false
        confirmsReset = false
        copyResult = nil
    }
}
