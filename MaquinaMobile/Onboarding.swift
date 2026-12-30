import AVFoundation
import SwiftUI
import VisionKit

/// First launch, and adding another computer: how to connect, the QR, and done.
struct OnboardingView: View {
    enum Step: Equatable { case welcome, way, tailscale, scan, connecting, ready }

    let adding: Bool
    var close: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var logoRevealed = false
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
    }

    private var welcome: some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Image("MaquinaLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 156, height: 156)
                        .scaleEffect(logoRevealed || reduceMotion ? 1 : 0.92)
                        .offset(y: logoRevealed || reduceMotion ? 0 : 8)
                        .opacity(logoRevealed || reduceMotion ? 1 : 0.65)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.85), value: logoRevealed)
                        .onAppear { logoRevealed = true }
                        .accessibilityHidden(true)
                    Text("Maquina")
                        .font(.system(size: 46, weight: .bold))
                        .tracking(-1.2)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 28)
                    Text("Controla tus agentes y terminales desde tu bolsillo.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 320)
                        .padding(.top, 12)
                    Spacer(minLength: 36)
                    Label("Cifrado de extremo a extremo", systemImage: "lock.fill")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.good)
                        .padding(.bottom, 18)
                    Button("Conectar computadora") { step = .way }
                        .buttonStyle(WideButtonStyle())
                }
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(minHeight: area.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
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
                Image(systemName: symbol).font(.system(size: 21, weight: .semibold)).foregroundStyle(chosen ? Theme.ink : Theme.accent).frame(width: 30).padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    Text(tag).font(.caption.weight(.semibold)).foregroundStyle(chosen ? Theme.ink : Theme.accent).padding(.top, 2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(chosen ? Theme.accent : .secondary)
            }
            .padding(18)
            .glass(24, tint: chosen ? Theme.glassStrong : Theme.glass)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.accent, lineWidth: chosen ? 1.5 : 0))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var tailscale: some View {
        StepPage(title: "Prepara tu red privada", detail: "Los dos equipos deben usar la misma cuenta de Tailscale.", back: { step = .way }) {
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                let here = Tailnet.isConnected
                GlassSection {
                    InfoRow(symbol: here ? "checkmark.circle.fill" : "iphone", title: here ? "Tailscale activo en este iPhone" : "Activa Tailscale en este iPhone",
                            detail: here ? nil : "Instálalo, inicia sesión y enciende el interruptor.", tint: here ? Theme.good : Theme.warn) { EmptyView() }
                    RowLine()
                    InfoRow(symbol: "desktopcomputer", title: "Y en tu computadora", detail: "Con Tailscale conectado antes de generar el QR.") { EmptyView() }
                }
            }
            Link(destination: URL(string: "https://apps.apple.com/app/tailscale/id1470499037")!) {
                Label("Abrir Tailscale en el App Store", systemImage: "arrow.up.forward.app")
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
                Image(systemName: "wifi.exclamationmark").font(.system(size: 44)).foregroundStyle(Theme.warn)
                Text("No se pudo conectar").font(.title2.bold())
                Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer()
                if let lastInvite { Button("Reintentar") { connect(lastInvite) }.buttonStyle(WideButtonStyle()) }
                if way == .privateNetwork, let lastInvite, lastInvite.computer.offers(.direct) {
                    Button("Usar la conexión directa") { way = .direct; connect(lastInvite) }.buttonStyle(WideButtonStyle(tint: Theme.glass))
                }
                Button("Escanear otro código") { self.problem = nil; step = .scan }.buttonStyle(WideButtonStyle(tint: Theme.glass))
            } else {
                Orb(level: 0.6, active: true).frame(width: 170, height: 170)
                Text("Conectando con \(lastInvite?.name ?? "tu computadora")…").font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                Text("Creando las claves de este iPhone").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(24)
    }

    private var ready: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.system(size: 64)).foregroundStyle(Theme.good).symbolEffect(.bounce, value: step)
            Text("Conectado a \(lastInvite?.name ?? "tu computadora")").font(.title.bold()).multilineTextAlignment(.center)
            Text("¿Quieres que te avise cuando un agente termine o necesite tu permiso?").foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
            Button("Activar avisos") { Task { await Notices.shared.requestPermission(); close() } }.buttonStyle(WideButtonStyle())
            Button("Ahora no") { close() }.buttonStyle(WideButtonStyle(tint: Theme.glass))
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

/// A step with a title, its content and one main button at the bottom.
private struct StepPage<Content: View, Action: View>: View {
    let title: String
    let detail: String
    let back: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let action: Action

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: back) { RoundIcon(symbol: "chevron.left") }.buttonStyle(.plain).accessibilityLabel("Atrás")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(title).font(.system(size: 30, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    Text(detail).foregroundStyle(.secondary).padding(.bottom, 8)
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
                    Button(action: back) { RoundIcon(symbol: "chevron.left") }.buttonStyle(.plain).accessibilityLabel("Atrás")
                    Spacer()
                }
                Text("Escanea el QR").font(.system(size: 28, weight: .bold))
                Spacer()
                if camera == false {
                    VStack(spacing: 14) {
                        Image(systemName: "camera.fill").font(.largeTitle).foregroundStyle(Theme.accent)
                        Text("La cámara no está disponible").font(.headline)
                        Text("Activa su permiso en Ajustes o pega el enlace.").font(.subheadline).foregroundStyle(.secondary)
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
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
            Text("\(number)").font(.footnote.bold()).foregroundStyle(.white).frame(width: 24, height: 24).background(Theme.action, in: Circle())
            Text(text).font(.subheadline)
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
                        RoundedRectangle(cornerRadius: 32, style: .continuous).frame(width: side, height: side).position(center).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
            RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3).frame(width: side, height: side).position(center)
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
