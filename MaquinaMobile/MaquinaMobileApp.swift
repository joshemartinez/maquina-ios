import AVFoundation
import SwiftUI
import VisionKit

@main
struct MaquinaMobileApp: App {
    @StateObject private var connection = ConnectionModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if let client = connection.client {
                    BotsView(client: client, disconnect: connection.disconnect)
                } else {
                    PairingView(connection: connection)
                }
            }
            .tint(Color(red: 0.70, green: 0.59, blue: 0.98))
            .preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class ConnectionModel: ObservableObject {
    @Published private(set) var client = Credential.read().map(MobileClient.init)

    func pair(link: String, name: String) async throws {
        let invite = try PairingCode(link)
        let initial = MobileClient(Credential(endpoint: invite.endpoint, token: invite.code))
        let response: PairReply = try await initial.request("pair", body: PairRequest(name: name))
        guard PairingCode.secretData(response.token) != nil else { throw ConnectionError.invalidReply }
        let credential = Credential(endpoint: invite.endpoint, token: response.token)
        try credential.save()
        client = MobileClient(credential)
    }

    func disconnect() async throws {
        if let client {
            let _: Acknowledgement? = try? await client.request("unpair", body: EmptyRequest())
        }
        try Credential.remove()
        client = nil
    }
}

private struct PairRequest: Encodable, Sendable { let name: String }
private struct PairReply: Decodable, Sendable { let token: String }
struct Acknowledgement: Decodable, Sendable { let ok: Bool }
struct EmptyRequest: Encodable, Sendable {}

private struct PairingView: View {
    @ObservedObject var connection: ConnectionModel
    @State private var name = "iPhone"
    @State private var link = ""
    @State private var scanning = false
    @State private var pairing = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 14) {
                        Image(systemName: "terminal.fill")
                            .font(.system(size: 29, weight: .medium))
                            .foregroundStyle(.tint)
                            .frame(width: 64, height: 64)
                            .background(.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 17))
                            .accessibilityHidden(true)
                        Text("Conecta tu iPhone")
                            .font(.largeTitle.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("En tu ordenador, abre Maquina → Ajustes → Conexiones → App móvil y genera un código QR.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        LabeledContent("Nombre del dispositivo") {
                            TextField("iPhone", text: $name)
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.words)
                        }
                        Divider()
                        TextField("Enlace de emparejamiento", text: $link, axis: .vertical)
                            .lineLimit(1...3)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                        Button("Conectar con el enlace") { connect(link) }
                            .disabled(pairing || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(18)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))

                    if pairing {
                        ProgressView("Conectando con Maquina…")
                    } else {
                        Button {
                            Task { await openScanner() }
                        } label: {
                            Label("Escanear código QR", systemImage: "qrcode.viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(.black)
                    }

                    if let error {
                        Label(error, systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                }
                .padding(24)
            }
            .navigationTitle("Maquina")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $scanning) {
            NavigationStack {
                QRScanner(onCode: { code in
                    guard scanning else { return }
                    scanning = false
                    connect(code)
                }, onError: { message in
                    scanning = false
                    error = message
                })
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Escanear código QR")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { scanning = false } }
                }
            }
        }
    }

    private func connect(_ code: String) {
        guard !pairing else { return }
        pairing = true
        error = nil
        Task {
            defer { pairing = false }
            do {
                try await connection.pair(link: code, name: name)
                link = ""
            } catch let failure {
                error = readableError(failure)
            }
        }
    }

    private func openScanner() async {
        guard DataScannerViewController.isSupported else {
            error = "Este dispositivo no puede escanear el código. Puedes pegar el enlace de emparejamiento."
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video), DataScannerViewController.isAvailable else {
            error = "Activa el permiso de cámara en Ajustes o pega el enlace de emparejamiento."
            return
        }
        error = nil
        scanning = true
    }
}

private struct QRScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode, onError: onError) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        let onError = onError
        Task { @MainActor in
            do { try scanner.startScanning() }
            catch { onError("No se pudo abrir la cámara. Puedes pegar el enlace de emparejamiento.") }
        }
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        let onError: (String) -> Void

        init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
            self.onCode = onCode
            self.onError = onError
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let code = barcode.payloadStringValue, (try? PairingCode(code)) != nil {
                    scanner.stopScanning()
                    onCode(code)
                    return
                }
            }
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            onError("La cámara dejó de estar disponible. Puedes pegar el enlace de emparejamiento.")
        }
    }
}

func readableError(_ error: Error) -> String {
    guard let network = error as? URLError else { return error.localizedDescription }
    switch network.code {
    case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .secureConnectionFailed:
        return "No se pudo verificar la identidad del ordenador. Genera otro QR en Maquina."
    default:
        return "No se pudo contactar con Maquina. Revisa que esté abierta y conectada a la misma red o VPN."
    }
}
