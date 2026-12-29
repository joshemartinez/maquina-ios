import AVFoundation
import SwiftUI
import VisionKit

/// First launch, and adding another computer: how to connect, the QR, and done.
struct OnboardingView: View {
    enum Step: Equatable { case welcome, way, tailscale, scan, connecting, ready }

    let adding: Bool
    var close: () -> Void = {}
    @State private var step: Step
    @State private var way = ConnectionWay.direct
    @State private var link = ""
    @State private var problem: String?
    @State private var lastInvite: PairingCode?
    private let app = AppModel.shared

    init(adding: Bool, link: String? = nil, step: Step? = nil, close: @escaping () -> Void = {}) {
        self.adding = adding
        self.close = close
        _step = State(initialValue: step ?? (adding || link != nil ? .way : .welcome))
        _link = State(initialValue: link ?? "")
    }

    var body: some View {
        ZStack {
            Backdrop()
            Group {
                switch step {
                case .welcome: welcome
                case .way: ways
                case .tailscale: tailscale
                case .scan: ScanStep(link: $link, problem: $problem, onCode: connect, back: { step = way == .direct ? .way : .tailscale })
                case .connecting: connecting
                case .ready: ready
                }
            }
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 14)), removal: .opacity))
        }
        .animation(.smooth(duration: 0.35), value: step)
        .themed()
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer()
            BotFamily().padding(.bottom, 8)
            Text("Tu equipo, en el bolsillo").font(.ui(.largeTitle, .heavy)).multilineTextAlignment(.center).padding(.top, 26)
            Text("Habla con tus agentes, aprueba lo que necesitan y sigue tus terminales. Todo ocurre en tu computadora.")
                .foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 12)
            Spacer()
            IconLabel("Cifrado de extremo a extremo", systemImage: "lock.fill").font(.ui(.footnote, .medium)).foregroundStyle(Theme.good).padding(.bottom, 18)
            Button("Conectar mi computadora") { step = .way }.buttonStyle(WideButtonStyle())
        }
        .padding(24)
    }

    private var ways: some View {
        StepPage(title: "¿Cómo quieres conectarte?", detail: "Puedes cambiarlo cuando quieras, sin volver a escanear.", back: adding ? close : { step = .welcome }) {
            card(.direct, symbol: "globe", title: "Desde cualquier lugar", tag: "Lo más fácil",
                 detail: "Funciona con cualquier Wi‑Fi o datos móviles, sin instalar nada más. Nadie en el camino puede leer lo que envías.")
            card(.privateNetwork, symbol: "point.3.connected.trianglepath.dotted", title: "Solo por mi red privada", tag: "Con Tailscale",
                 detail: "Nada pasa por servidores de enlace: el iPhone y la computadora hablan únicamente dentro de tu red de Tailscale.")
        } action: {
            Button("Continuar") {
                if way == .privateNetwork { step = .tailscale } else { advance() }
            }
            .buttonStyle(WideButtonStyle())
        }
    }

    private func card(_ option: ConnectionWay, symbol: String, title: String, tag: String, detail: String) -> some View {
        let chosen = way == option
        return Button {
            Haptics.tap()
            way = option
        } label: {
            HStack(alignment: .top, spacing: 16) {
                Icon(symbol).font(.system(size: 20)).foregroundStyle(Theme.accent).frame(width: 30).padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.ui(.headline))
                    Text(detail).font(.ui(.subheadline)).foregroundStyle(Theme.muted)
                    Text(tag).font(.ui(.caption, .strong)).foregroundStyle(Theme.accent).padding(.top, 2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Icon(chosen ? "checkmark.circle.fill" : "circle").font(.ui(.title3)).foregroundStyle(chosen ? Theme.accent : Theme.muted)
            }
            .padding(18)
            .panel(14, line: chosen ? Theme.accent : Theme.line)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var tailscale: some View {
        StepPage(title: "Prepara tu red privada", detail: "Los dos equipos deben usar la misma cuenta de Tailscale.", back: { step = .way }) {
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                let here = Tailnet.isConnected
                PanelSection {
                    InfoRow(symbol: here ? "checkmark.circle.fill" : "iphone", title: here ? "Tailscale activo en este iPhone" : "Activa Tailscale en este iPhone",
                            detail: here ? nil : "Instálalo, inicia sesión y enciende el interruptor.", tint: here ? Theme.good : Theme.warn) { EmptyView() }
                    RowLine()
                    InfoRow(symbol: "desktopcomputer", title: "Y en tu computadora", detail: "Con Tailscale conectado antes de generar el QR.") { EmptyView() }
                }
            }
            Link(destination: URL(string: "https://apps.apple.com/app/tailscale/id1470499037")!) {
                IconLabel("Abrir Tailscale en el App Store", systemImage: "arrow.up.forward.app")
            }
            .buttonStyle(PillButtonStyle())
        } action: {
            Button("Continuar") { advance() }.buttonStyle(WideButtonStyle())
        }
    }

    private var connecting: some View {
        VStack(spacing: 26) {
            Spacer()
            if let problem {
                Icon("wifi.exclamationmark").font(.system(size: 44)).foregroundStyle(Theme.warn)
                Text("No se pudo conectar").font(.ui(.title2, .strong))
                Text(problem).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Spacer()
                if let lastInvite { Button("Reintentar") { connect(lastInvite) }.buttonStyle(WideButtonStyle()) }
                if way == .privateNetwork, let lastInvite, lastInvite.computer.offers(.direct) {
                    Button("Usar la conexión directa") { way = .direct; connect(lastInvite) }.buttonStyle(WideButtonStyle(kind: .plain))
                }
                Button("Escanear otro código") { self.problem = nil; step = .scan }.buttonStyle(WideButtonStyle(kind: .plain))
            } else {
                Image("bot-rocket").resizable().scaledToFit().frame(width: 130, height: 130)
                VoiceBars(level: 0.6, active: true).frame(width: 250, height: 34)
                Text("Conectando con \(lastInvite?.name ?? "tu computadora")…").font(.ui(.title3, .strong)).multilineTextAlignment(.center)
                Text("Creando las claves de este iPhone").foregroundStyle(Theme.muted)
                Spacer()
            }
        }
        .padding(24)
    }

    private var ready: some View {
        VStack(spacing: 18) {
            Spacer()
            Icon("checkmark.seal.fill").font(.system(size: 64)).foregroundStyle(Theme.good).symbolEffect(.bounce, value: step)
            Text("Conectado a \(lastInvite?.name ?? "tu computadora")").font(.ui(.title, .strong)).multilineTextAlignment(.center)
            Text("¿Quieres que te avise cuando un agente termine o necesite tu permiso?").foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            Spacer()
            Button("Activar avisos") { Task { await Notices.shared.requestPermission(); close() } }.buttonStyle(WideButtonStyle())
            Button("Ahora no") { close() }.buttonStyle(WideButtonStyle(kind: .plain))
        }
        .padding(24)
    }

    /// The app was opened from a pairing link: there is nothing to scan.
    private func advance() {
        if let invite = try? PairingCode(link) { connect(invite) } else { step = .scan }
    }

    private func connect(_ invite: PairingCode) {
        lastInvite = invite
        problem = nil
        step = .connecting
        Task {
            do {
                try await app.pair(invite, way: way)
                Haptics.success()
                link = ""
                step = .ready
            } catch {
                Haptics.warning()
                problem = readableError(error)
            }
        }
    }
}

/// Some of Maquina's bots, together.
private struct BotFamily: View {
    /// Name, place across and down (0 to 1) and size
    private static let members: [(String, Double, Double, CGFloat)] = [
        ("star", 0.12, 0.14, 48), ("sprout", 0.32, 0.09, 54), ("rocket", 0.52, 0.08, 58), ("heart", 0.71, 0.10, 52), ("cloud", 0.89, 0.15, 48),
        ("mug", 0.15, 0.47, 64), ("cat", 0.39, 0.45, 80), ("brain", 0.64, 0.47, 68), ("duck", 0.87, 0.49, 58),
        ("deepseek", 0.11, 0.84, 58), ("clawd", 0.31, 0.85, 60), ("minimax", 0.51, 0.86, 58), ("mistral", 0.71, 0.85, 56), ("pi", 0.89, 0.84, 54),
    ]
    @State private var arrived = false

    var body: some View {
        GeometryReader { area in
            ForEach(Array(Self.members.enumerated()), id: \.offset) { index, member in
                Image("bot-\(member.0)").resizable().scaledToFit().frame(width: member.3, height: member.3)
                    .scaleEffect(arrived ? 1 : 0.6).opacity(arrived ? 1 : 0)
                    .animation(.spring(duration: 0.5, bounce: 0.35).delay(Double(index) * 0.03), value: arrived)
                    .position(x: area.size.width * member.1, y: area.size.height * member.2)
            }
        }
        .frame(maxWidth: 350).frame(height: 250)
        .onAppear { arrived = true }
        .accessibilityHidden(true)
    }
}

/// A step with a title, its content and one main button at the bottom.
private struct StepPage<Content: View, Action: View>: View {
    let title: String
    let detail: String
    let back: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let action: Action

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: back) { IconTile(symbol: "chevron.left") }.buttonStyle(.plain).accessibilityLabel("Atrás")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(title).font(.ui(.title, .heavy)).fixedSize(horizontal: false, vertical: true)
                    Text(detail).foregroundStyle(Theme.muted).padding(.bottom, 8)
                    content
                }
                .padding(.top, 26)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            action
        }
        .padding(24)
    }
}

private struct ScanStep: View {
    @Binding var link: String
    @Binding var problem: String?
    let onCode: (PairingCode) -> Void
    let back: () -> Void
    @State private var camera: Bool?
    @State private var pasting = false

    var body: some View {
        ZStack {
            if camera == true {
                QRScanner { text in read(text) } onError: { _ in camera = false }.ignoresSafeArea()
                ScanFrame().ignoresSafeArea()
            }
            VStack(spacing: 18) {
                HStack {
                    Button(action: back) { IconTile(symbol: "chevron.left") }.buttonStyle(.plain).accessibilityLabel("Atrás")
                    Spacer()
                }
                Text("Escanea el QR").font(.ui(.title, .heavy))
                Spacer()
                if camera == false {
                    VStack(spacing: 14) {
                        Icon("camera.fill").font(.ui(.largeTitle)).foregroundStyle(Theme.accent)
                        Text("La cámara no está disponible").font(.ui(.headline))
                        Text("Activa su permiso en Ajustes o pega el enlace.").font(.ui(.subheadline)).foregroundStyle(Theme.muted)
                        Button("Abrir Ajustes") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                            .buttonStyle(PillButtonStyle())
                    }
                    Spacer()
                }
                if let problem { ProblemLabel(problem) }
                VStack(alignment: .leading, spacing: 10) {
                    hint(1, "Abre Maquina en tu computadora")
                    hint(2, "Ajustes → Conexiones → App móvil")
                    hint(3, "Pulsa «Generar código QR»")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .panel(14)
                Button("Pegar el enlace") { pasting = true }.buttonStyle(PillButtonStyle())
            }
            .padding(24)
        }
        .task {
            guard DataScannerViewController.isSupported else { camera = false; return }
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            camera = allowed && DataScannerViewController.isAvailable
        }
        .alert("Pegar el enlace", isPresented: $pasting) {
            TextField("maquina-mobile://…", text: $link).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button("Conectar") { read(link) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("En la computadora, usa «Copiar enlace de emparejamiento».")
        }
    }

    private func hint(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(number)").font(.ui(.footnote, .strong)).frame(width: 24, height: 24).foregroundStyle(Theme.accentInk).background(Theme.accent, in: Theme.shape(7))
            Text(text).font(.ui(.subheadline))
        }
    }

    private func read(_ text: String) {
        do {
            onCode(try PairingCode(text))
        } catch {
            problem = readableError(error)
        }
    }
}

/// The camera dimmed around a rounded window.
private struct ScanFrame: View {
    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width - 90, 270)
            let center = CGPoint(x: area.size.width / 2, y: area.size.height * 0.40)
            Rectangle().fill(.black.opacity(0.55))
                .mask {
                    Rectangle().overlay {
                        Theme.shape(24).frame(width: side, height: side).position(center).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
            Theme.shape(24).strokeBorder(Theme.accent, lineWidth: 3).frame(width: side, height: side).position(center)
        }
        .allowsHitTesting(false)
    }
}

private struct QRScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode, onError: onError) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced,
            recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isGuidanceEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        let onError = onError
        Task { @MainActor in
            do { try scanner.startScanning() } catch { onError(error.localizedDescription) }
        }
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) { controller.stopScanning() }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        let onError: (String) -> Void
        private var last: String?

        init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
            self.onCode = onCode
            self.onError = onError
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let code = barcode.payloadStringValue, code != last, PairingCode.recognizes(code) {
                    last = code
                    onCode(code)
                    return
                }
            }
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            onError(error.localizedDescription)
        }
    }
}

enum Tailnet {
    /// Whether this iPhone has a VPN address of a Tailscale network (100.64.0.0/10).
    static var isConnected: Bool {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return false }
        defer { freeifaddrs(first) }
        var next = first
        while let entry = next {
            next = entry.pointee.ifa_next
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: entry.pointee.ifa_name).hasPrefix("utun") else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            if ip >> 22 == 0x6440_0000 >> 22 { return true }
        }
        return false
    }
}
