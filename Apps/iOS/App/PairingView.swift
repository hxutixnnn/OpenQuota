import SwiftUI

struct PairingView: View {
    let model: ViewerModel
    @State private var browser = BonjourBrowser()
    @State private var link = ""
    @State private var host = ""
    @State private var port = String(Pairing.defaultPort)
    @State private var token = ""
    @State private var remote = ""
    @State private var showScanner = false
    @State private var message: String?
    @State private var isChecking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Turn on Share With iPhone in OpenQuota on your Mac, then scan the QR code shown there.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Scan QR Code", systemImage: "qrcode.viewfinder") { showScanner = true }
                }
                Section("Pairing Link") {
                    TextField("openquota://pair?…", text: $link)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Pair With Link") { submit(Pairing(link: link)) }.disabled(link.isEmpty)
                }
                Section("Macs On This Network") {
                    if browser.macs.isEmpty {
                        Text("Searching…").foregroundStyle(.secondary)
                    }
                    ForEach(browser.macs) { mac in
                        Button(mac.name) {
                            Task {
                                if let endpoint = await browser.resolve(mac) { host = endpoint.host; port = String(endpoint.port) }
                            }
                        }
                    }
                }
                Section("Manual") {
                    TextField("Host (my-mac.local)", text: $host)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Port", text: $port).keyboardType(.numberPad)
                    SecureField("Token", text: $token)
                    TextField("Remote / Tailscale Host (Optional)", text: $remote, prompt: Text("100.x.y.z or mac.ts.net"))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Pair") {
                        submit(Int(port).map { Pairing(host: host, port: $0, token: token, remoteHost: remote) })
                    }.disabled(host.isEmpty || token.isEmpty)
                }
                if let message {
                    Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .navigationTitle("Pair With Mac")
            .disabled(isChecking)
            .overlay { if isChecking { ProgressView() } }
        }
        .sheet(isPresented: $showScanner) {
            NavigationStack {
                QRScannerView { code in
                    showScanner = false
                    submit(Pairing(link: code))
                }
                .ignoresSafeArea()
                .navigationTitle("Scan QR Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { showScanner = false } }
                }
            }
        }
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
    }

    private func submit(_ pairing: Pairing?) {
        guard let pairing else { message = "That isn't a valid OpenQuota pairing link."; return }
        isChecking = true
        message = nil
        Task {
            if let failure = await model.validate(pairing) {
                message = failure.message
            } else {
                model.pair(pairing)
            }
            isChecking = false
        }
    }
}
