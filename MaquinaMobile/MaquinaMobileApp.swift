import AVFoundation
import IrohLib
import SwiftUI
import VisionKit

@main
struct MaquinaMobileApp: App {
    @StateObject private var connection = ConnectionModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if let client = connection.client {
                    HomeView(client: client, disconnect: connection.disconnect)
                        .id(client.credential.token)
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
    private var pending: (code: String, client: MobileClient)?

    func pair(link: String, name: String) async throws {
        let invite = try PairingCode(link)
        let initial: MobileClient
        if let pending, pending.code == invite.code, pending.client.credential.computer.id == invite.computer.id {
            initial = pending.client
        } else {
            initial = MobileClient(Credential(computer: invite.computer, token: invite.code, identity: SecretKey.generate().toBytes()))
            pending = (invite.code, initial)
        }
        let response: PairReply = try await initial.request("pair", body: PairRequest(name: name))
        guard PairingCode.isToken(response.token) else { throw ConnectionError.invalidReply }
        let paired = initial.paired(with: response.token)
        try paired.credential.save()
        client = paired
        pending = nil
    }

    func disconnect() async throws {
        if let client {
            let _: Acknowledgement? = try? await client.request("unpair", body: EmptyRequest())
        }
        try Credential.remove()
        client = nil
    }
}

/// The paired app: the PC's terminal, its bots and the connection settings.
private struct HomeView: View {
    let client: MobileClient
    let disconnect: () async throws -> Void
    @SceneStorage("home.section") private var section = "terminal"
    @State private var terminalAttention = 0
    @State private var botAttention = 0

    var body: some View {
        TabView(selection: $section) {
            TerminalsView(client: client) { terminalAttention = $0 }
                .tabItem { Label("Terminal", systemImage: "terminal") }
                .badge(terminalAttention)
                .tag("terminal")
            BotsView(client: client) { botAttention = $0 }
                .tabItem { Label("Bots", systemImage: "bubble.left.and.bubble.right") }
                .badge(botAttention)
                .tag("bots")
            SettingsView(client: client, disconnect: disconnect)
                .tabItem { Label("Ajustes", systemImage: "gearshape") }
                .tag("settings")
        }
    }
}

private struct ComputerInfo: Decodable, Sendable {
    let version: String
    let features: [String]
}

private struct SettingsView: View {
    let client: MobileClient
    let disconnect: () async throws -> Void
    @AppStorage("terminal.fitsPhone") private var fitsPhone = true
    @AppStorage("terminal.fontSize") private var fontSize = 12.0
    @State private var info: ComputerInfo?
    @State private var infoError: String?
    @State private var confirming = false
    @State private var disconnecting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Ordenador") {
                    LabeledContent("Identificador") {
                        Text(client.credential.computer.id.prefix(12) + "…").fontDesign(.monospaced)
                    }
                    if let info {
                        LabeledContent("Maquina", value: info.version)
                        LabeledContent("Conexión", value: "Cifrada de extremo a extremo")
                    } else if let infoError {
                        Label(infoError, systemImage: "wifi.exclamationmark").font(.callout).foregroundStyle(.orange)
                    } else {
                        ProgressView()
                    }
                }
                Section {
                    Toggle("Ajustar la terminal al iPhone", isOn: $fitsPhone)
                    Stepper(value: $fontSize, in: 7...24, step: 1) {
                        LabeledContent("Tamaño del texto", value: "\(Int(fontSize)) pt")
                    }
                } header: {
                    Text("Terminal")
                } footer: {
                    Text("Al ajustarla, la shell de la PC toma el tamaño de la pantalla del iPhone mientras la miras y recupera el suyo al salir. También puedes pellizcar la terminal para cambiar el tamaño del texto.")
                }
                Section {
                    Button("Desvincular iPhone", systemImage: "link.badge.minus", role: .destructive) { confirming = true }
                        .disabled(disconnecting)
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.red)
                    }
                } footer: {
                    Text("Podrás volver a conectarte con un código nuevo en Maquina → Ajustes → Conexiones.")
                }
            }
            .navigationTitle("Ajustes")
            .task {
                do {
                    info = try await client.request("info")
                } catch {
                    infoError = (error as? ConnectionError)?.isOutdatedComputer == true
                        ? "Actualiza Maquina en la PC para usar todas las funciones."
                        : readableError(error)
                }
            }
            .confirmationDialog("¿Desvincular este iPhone?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Desvincular iPhone", role: .destructive) {
                    disconnecting = true
                    Task {
                        defer { disconnecting = false }
                        do { try await disconnect() } catch { self.error = readableError(error) }
                    }
                }
            } message: {
                Text("Podrás volver a conectarte con un código nuevo en Maquina.")
            }
        }
    }
}

struct PairRequest: Encodable, Sendable { let name: String }
struct PairReply: Decodable, Sendable { let token: String }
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
                if case .barcode(let barcode) = item, let code = barcode.payloadStringValue, PairingCode.recognizes(code) {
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
    error.localizedDescription
}
