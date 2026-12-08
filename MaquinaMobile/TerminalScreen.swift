import CoreText
import SwiftTerm
import SwiftUI
import UIKit

struct GridSize: Equatable, Sendable {
    let cols: Int
    let rows: Int
}

private struct ReadRequest: Encodable, Sendable {
    let id: String
    let since: UInt64?
    let wait: Bool
}

private struct TerminalChunk: Decodable, Sendable {
    let data: String
    let end: UInt64
    let reset: Bool
    let cols: Int
    let rows: Int
    let running: Bool
}

private struct InputRequest: Encodable, Sendable {
    let id: String
    let data: String
}

private struct SizeRequest: Encodable, Sendable {
    let id: String
    let cols: Int?
    let rows: Int?
}

// MARK: - Terminal view

/// The PC's terminal already answers what programs ask the terminal (cursor position, colours…): this copy only
/// mirrors the screen, so its own answers must never reach the shell as if the user had typed them.
final class MirrorTerminalView: TerminalView {
    override func send(source: Terminal, data: ArraySlice<UInt8>) {}
}

/// Hosts the terminal at the exact columns and rows of the PC's shell, choosing the largest font that fits.
final class TerminalHostView: UIView {
    static let background = UIColor(red: 0.047, green: 0.047, blue: 0.066, alpha: 1)

    let terminal: MirrorTerminalView
    /// The shell's size on the PC (nil until the first output arrives).
    var grid: GridSize? { didSet { if grid != oldValue { setNeedsLayout() } } }
    /// The user's text size; smaller only when the PC's grid would not fit.
    var fontSize: CGFloat = 12 { didSet { if fontSize != oldValue { setNeedsLayout() } } }
    /// Columns and rows that fit this screen at the user's text size.
    var onAvailableGrid: ((GridSize) -> Void)?
    var onFontSize: ((CGFloat) -> Void)?
    private var pinchStart: CGFloat = 12
    /// Measured cells by text size (they only depend on the font and the screen).
    private var cells: [CGFloat: CGSize] = [:]

    init() {
        terminal = MirrorTerminalView(frame: CGRect(x: 0, y: 0, width: 320, height: 480), font: Self.font(12))
        super.init(frame: .zero)
        backgroundColor = Self.background
        clipsToBounds = true
        terminal.nativeBackgroundColor = Self.background
        terminal.nativeForegroundColor = UIColor(white: 0.90, alpha: 1)
        terminal.caretColor = UIColor(red: 0.70, green: 0.59, blue: 0.98, alpha: 1)
        terminal.keyboardAppearance = .dark
        terminal.allowMouseReporting = false
        terminal.optionAsMetaKey = true
        addSubview(terminal)
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    static func font(_ size: CGFloat) -> UIFont { .monospacedSystemFont(ofSize: size, weight: .regular) }

    /// The cell the terminal draws at a text size, measured by the terminal itself (it snaps cells to the
    /// screen's pixels, so it is asked rather than computed). Leaves the terminal at that size.
    func cell(at size: CGFloat) -> CGSize {
        if let known = cells[size] { return known }
        if abs(terminal.font.pointSize - size) > 0.01 { terminal.font = Self.font(size) }
        let grid = terminal.getTerminal()
        let optimal = terminal.getOptimalFrameSize()
        let measured = CGSize(width: optimal.width / CGFloat(max(1, grid.cols)), height: optimal.height / CGFloat(max(1, grid.rows)))
        cells[size] = measured
        return measured
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let laidOut = bounds.width > 40 && bounds.height > 40
        guard laidOut || grid != nil else { return }
        // Before the screen has a size, output is still replayed at the PC's grid so nothing wraps wrongly.
        let available = laidOut ? bounds.size : CGSize(width: 100_000, height: 100_000)
        let preferred = cell(at: fontSize)
        let fits = GridSize(cols: max(20, Int(available.width / preferred.width)), rows: max(5, Int(available.height / preferred.height)))
        if laidOut { onAvailableGrid?(fits) }
        let target = grid ?? fits
        var size = fontSize
        var cell = preferred
        let scale = min(1, available.width / (CGFloat(target.cols) * cell.width), available.height / (CGFloat(target.rows) * cell.height))
        if scale < 1 {
            size = max(3, (fontSize * scale * 4).rounded(.down) / 4)
            cell = self.cell(at: size)
            while size > 3, CGFloat(target.cols) * cell.width > available.width || CGFloat(target.rows) * cell.height > available.height {
                size -= 0.25
                cell = self.cell(at: size)
            }
        }
        if abs(terminal.font.pointSize - size) > 0.01 { terminal.font = Self.font(size) }
        let width = CGFloat(target.cols) * cell.width + 0.5
        let height = CGFloat(target.rows) * cell.height + 0.5
        let frame = CGRect(x: max(0, ((available.width - width) / 2).rounded(.down)), y: 0, width: width, height: height)
        if terminal.frame != frame { terminal.frame = frame }
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began: pinchStart = fontSize
        case .changed: fontSize = min(24, max(7, (pinchStart * gesture.scale * 2).rounded() / 2))
        case .ended, .cancelled: onFontSize?(fontSize)
        default: break
        }
    }
}

// MARK: - Keys above the keyboard

final class KeyBar: UIInputView {
    private weak var terminal: TerminalView?
    private var controlButton: UIButton?
    private var altButton: UIButton?
    private var repeatTimer: Timer?
    private var repeatAction: Selector?

    init(terminal: TerminalView) {
        self.terminal = terminal
        super.init(frame: CGRect(x: 0, y: 0, width: 400, height: 46), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 46),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: 34),
        ])
        stack.addArrangedSubview(key("esc", #selector(escape)))
        stack.addArrangedSubview(key("tab", #selector(tab)))
        let control = key("ctrl", #selector(toggleControl))
        controlButton = control
        stack.addArrangedSubview(control)
        let alt = key("alt", #selector(toggleAlt))
        altButton = alt
        stack.addArrangedSubview(alt)
        stack.addArrangedSubview(repeating("arrow.up", #selector(up)))
        stack.addArrangedSubview(repeating("arrow.down", #selector(down)))
        stack.addArrangedSubview(repeating("arrow.left", #selector(left)))
        stack.addArrangedSubview(repeating("arrow.right", #selector(right)))
        stack.addArrangedSubview(key("⌃C", #selector(interrupt)))
        for text in ["|", "/", "~", "-", "_", "*", "$", "\\"] {
            let button = key(text, #selector(insert(_:)))
            button.accessibilityIdentifier = text
            stack.addArrangedSubview(button)
        }
        stack.addArrangedSubview(key(nil, #selector(pasteClipboard), symbol: "doc.on.clipboard"))
        stack.addArrangedSubview(key(nil, #selector(dismissKeyboard), symbol: "keyboard.chevron.compact.down"))
        NotificationCenter.default.addObserver(self, selector: #selector(modifiersChanged), name: .terminalViewControlModifierReset, object: terminal)
        NotificationCenter.default.addObserver(self, selector: #selector(modifiersChanged), name: .terminalViewMetaModifierReset, object: terminal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func key(_ title: String?, _ action: Selector, symbol: String? = nil) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.cornerStyle = .medium
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 11, bottom: 4, trailing: 11)
        if let title {
            var attributes = AttributeContainer()
            attributes.uiKit.font = UIFont.monospacedSystemFont(ofSize: 15, weight: .medium)
            configuration.attributedTitle = AttributedString(title, attributes: attributes)
        }
        if let symbol { configuration.image = UIImage(systemName: symbol) }
        let button = UIButton(configuration: configuration)
        button.tintColor = .label
        button.addTarget(self, action: action, for: .touchUpInside)
        button.accessibilityLabel = title ?? symbol
        return button
    }

    /// Arrow keys repeat while held, to move through an agent's menu or a long command.
    private func repeating(_ symbol: String, _ action: Selector) -> UIButton {
        let button = key(nil, action, symbol: symbol)
        button.removeTarget(self, action: action, for: .touchUpInside)
        button.addTarget(self, action: action, for: .touchDown)
        button.addTarget(self, action: #selector(stopRepeat), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return button
    }

    private func press(_ action: Selector) {
        guard repeatAction == nil else { return }
        repeatAction = action
        repeatTimer = Timer.scheduledTimer(timeInterval: 0.42, target: self, selector: #selector(beginRepeat), userInfo: nil, repeats: false)
    }

    @objc private func beginRepeat() {
        repeatTimer = Timer.scheduledTimer(timeInterval: 0.07, target: self, selector: #selector(repeatTick), userInfo: nil, repeats: true)
    }

    @objc private func repeatTick() {
        if let repeatAction { _ = perform(repeatAction) }
    }

    @objc private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
        repeatAction = nil
    }

    private func send(_ bytes: [UInt8]) {
        UIDevice.current.playInputClick()
        terminal?.send(bytes)
    }

    private func arrow(app: [UInt8], normal: [UInt8]) {
        guard let terminal else { return }
        send(terminal.getTerminal().applicationCursor ? app : normal)
    }

    @objc private func escape() { send([0x1b]) }
    @objc private func tab() { send([0x09]) }
    @objc private func interrupt() { send([0x03]) }
    @objc private func up() { if repeatAction == nil { press(#selector(up)) }; arrow(app: EscapeSequences.moveUpApp, normal: EscapeSequences.moveUpNormal) }
    @objc private func down() { if repeatAction == nil { press(#selector(down)) }; arrow(app: EscapeSequences.moveDownApp, normal: EscapeSequences.moveDownNormal) }
    @objc private func left() { if repeatAction == nil { press(#selector(left)) }; arrow(app: EscapeSequences.moveLeftApp, normal: EscapeSequences.moveLeftNormal) }
    @objc private func right() { if repeatAction == nil { press(#selector(right)) }; arrow(app: EscapeSequences.moveRightApp, normal: EscapeSequences.moveRightNormal) }

    @objc private func insert(_ sender: UIButton) {
        guard let text = sender.accessibilityIdentifier else { return }
        UIDevice.current.playInputClick()
        terminal?.insertText(text)
    }

    @objc private func toggleControl() {
        terminal?.controlModifier.toggle()
        modifiersChanged()
    }

    @objc private func toggleAlt() {
        terminal?.metaModifier.toggle()
        modifiersChanged()
    }

    @objc private func modifiersChanged() {
        style(controlButton, on: terminal?.controlModifier == true)
        style(altButton, on: terminal?.metaModifier == true)
    }

    private func style(_ button: UIButton?, on: Bool) {
        guard let button, var configuration = button.configuration else { return }
        configuration.baseBackgroundColor = on ? UIColor(red: 0.70, green: 0.59, blue: 0.98, alpha: 1) : nil
        configuration.baseForegroundColor = on ? .black : nil
        button.configuration = configuration
    }

    @objc private func pasteClipboard() { terminal?.paste(nil) }
    @objc private func dismissKeyboard() { _ = terminal?.resignFirstResponder() }
}

// MARK: - Live link to one shell

@MainActor
final class TerminalLink: ObservableObject {
    let client: MobileClient
    let pane: String
    let host = TerminalHostView()
    @Published private(set) var running = true
    @Published private(set) var ready = false
    @Published private(set) var gone = false
    @Published var problem: String?
    private var offset: UInt64?
    private var reader: Task<Void, Never>?
    private var pending = ""
    private var sending = false
    private var fitTask: Task<Void, Never>?
    private var fitted: GridSize?
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    /// Whether the PC's shell takes this screen's size while the phone shows it.
    var fitsPhone: Bool {
        didSet {
            guard fitsPhone != oldValue else { return }
            if fitsPhone {
                host.setNeedsLayout()
            } else {
                restoreSize()
            }
        }
    }

    init(client: MobileClient, pane: String, fitsPhone: Bool, fontSize: CGFloat) {
        self.client = client
        self.pane = pane
        self.fitsPhone = fitsPhone
        host.fontSize = fontSize
        host.terminal.terminalDelegate = self
        host.terminal.inputAccessoryView = KeyBar(terminal: host.terminal)
        host.onAvailableGrid = { [weak self] grid in self?.phoneFits(grid) }
    }

    func start() {
        guard reader == nil, !gone else { return }
        reader = Task { [weak self] in await self?.follow() }
        if fitsPhone {
            fitted = nil
            host.setNeedsLayout()
        }
    }

    func stop() {
        reader?.cancel()
        reader = nil
        restoreSize()
    }

    private func follow() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                let chunk: TerminalChunk = try await client.request("terminal_read", body: ReadRequest(id: pane, since: offset, wait: offset != nil))
                guard !Task.isCancelled else { return }
                apply(chunk)
                failures = 0
                problem = nil
            } catch {
                guard !Task.isCancelled else { return }
                if let failure = error as? ConnectionError, failure.isNotFound {
                    gone = true
                    problem = "Esta terminal se cerró en la PC."
                    return
                }
                failures += 1
                problem = readableError(error)
                try? await Task.sleep(for: .seconds(min(6, failures)))
            }
        }
    }

    private func apply(_ chunk: TerminalChunk) {
        let terminal = host.terminal
        host.grid = GridSize(cols: chunk.cols, rows: chunk.rows)
        host.layoutIfNeeded()
        if chunk.reset {
            terminal.feed(text: "\u{1b}c")
            terminal.clearScrollback()
        }
        if !chunk.data.isEmpty { terminal.feed(text: chunk.data) }
        offset = chunk.end
        running = chunk.running
        ready = true
    }

    // Typing: one request at a time keeps the order; what is typed meanwhile goes in the next one.

    func type(_ text: String) {
        guard !text.isEmpty, !gone else { return }
        pending += text
        flush()
    }

    /// Sends a whole line, as a paste when the program asks for pastes (agents), then Enter.
    func sendLine(_ text: String) {
        let line = text.replacingOccurrences(of: "\r\n", with: "\n")
        if host.terminal.getTerminal().bracketedPasteMode {
            type("\u{1b}[200~\(line)\u{1b}[201~")
        } else {
            type(line.replacingOccurrences(of: "\n", with: "\r"))
        }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            self?.type("\r")
        }
    }

    func arrow(up: Bool) {
        let application = host.terminal.getTerminal().applicationCursor
        type(up ? (application ? "\u{1b}OA" : "\u{1b}[A") : (application ? "\u{1b}OB" : "\u{1b}[B"))
    }

    private func flush() {
        guard !sending, !pending.isEmpty else { return }
        var chunk = ""
        var bytes = 0
        for character in pending {
            let size = character.utf8.count
            if bytes + size > 12_000 { break }
            chunk.append(character)
            bytes += size
        }
        pending.removeFirst(chunk.count)
        sending = true
        Task { [weak self, client, pane] in
            do {
                let _: Acknowledgement = try await client.request("terminal_input", body: InputRequest(id: pane, data: chunk))
            } catch {
                self?.problem = readableError(error)
            }
            self?.sending = false
            self?.flush()
        }
    }

    // Size: the shell follows the phone's screen while it is shown here, then goes back to the PC's size.

    private func phoneFits(_ grid: GridSize) {
        guard fitsPhone, reader != nil, grid != fitted else { return }
        fitted = grid
        fitTask?.cancel()
        fitTask = Task { [weak self, client, pane] in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            do {
                let _: Acknowledgement = try await client.request("terminal_size", body: SizeRequest(id: pane, cols: grid.cols, rows: grid.rows))
            } catch {
                self?.fitted = nil
            }
        }
    }

    private func restoreSize() {
        fitTask?.cancel()
        guard fitted != nil else { return }
        fitted = nil
        Task { [client, pane] in
            let _: Acknowledgement? = try? await client.request("terminal_size", body: SizeRequest(id: pane, cols: nil, rows: nil))
        }
    }

    func bell() { haptic.impactOccurred() }
}

extension TerminalLink: @preconcurrency TerminalViewDelegate {
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        type(String(decoding: data, as: UTF8.self))
    }

    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        guard let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        UIApplication.shared.open(url)
    }

    func bell(source: TerminalView) { bell() }

    func clipboardCopy(source: TerminalView, content: Data) {
        if let text = String(data: content, encoding: .utf8) { UIPasteboard.general.string = text }
    }
}

private struct TerminalHost: UIViewRepresentable {
    let link: TerminalLink

    func makeUIView(context: Context) -> TerminalHostView { link.host }
    func updateUIView(_ view: TerminalHostView, context: Context) {}
}

// MARK: - Screens

struct TerminalScreen: View {
    @ObservedObject var desk: DeskModel
    let route: TerminalRoute
    @State private var paneId: String
    @State private var closingPane = false
    @Environment(\.dismiss) private var dismiss

    init(desk: DeskModel, route: TerminalRoute) {
        self.desk = desk
        self.route = route
        _paneId = State(initialValue: route.pane)
    }

    private var tab: DeskTab? { desk.layout?.tab(route.tab) }
    private var pane: DeskPane? { tab?.panes.first { $0.id == paneId } }

    var body: some View {
        TerminalPaneView(client: desk.client, pane: paneId, agent: pane?.agent)
            .id(paneId)
            .navigationTitle(tab?.name ?? "Terminal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let tab, tab.terminalPanes.count > 1 {
                    ToolbarItem(placement: .principal) {
                        Menu {
                            ForEach(tab.terminalPanes) { candidate in
                                Button {
                                    paneId = candidate.id
                                } label: {
                                    Label(candidate.agent?.name ?? candidate.title, systemImage: candidate.id == paneId ? "checkmark" : AgentState.symbol(candidate.agent?.status))
                                }
                            }
                        } label: {
                            VStack(spacing: 0) {
                                Text(tab.name).font(.headline)
                                HStack(spacing: 3) {
                                    Text(pane?.agent?.name ?? pane?.title ?? "Panel")
                                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityLabel("Cambiar de panel")
                    }
                }
                if let tab, tab.terminalPanes.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Cerrar panel", systemImage: "rectangle.badge.xmark") { closingPane = true }
                    }
                }
            }
            .confirmationDialog("¿Cerrar este panel?", isPresented: $closingPane, titleVisibility: .visible) {
                Button("Cerrar panel", role: .destructive) {
                    let target = paneId
                    if let next = tab?.terminalPanes.first(where: { $0.id != target }) { paneId = next.id }
                    Task { await desk.run(TerminalCommand(op: "closePane", pane: target)) }
                }
            } message: {
                Text("Se cierra su shell en la PC.")
            }
            .onChange(of: desk.layout) { _, layout in
                // The tab was closed on the PC: go back to the list.
                if layout?.tab(route.tab) == nil, layout != nil { dismiss() }
            }
    }
}

private struct TerminalPaneView: View {
    @StateObject private var link: TerminalLink
    @AppStorage("terminal.fitsPhone") private var fitsPhone = true
    @AppStorage("terminal.fontSize") private var fontSize = 12.0
    @Environment(\.scenePhase) private var phase
    @State private var draft = ""
    @FocusState private var composing: Bool
    let agent: PaneAgent?

    init(client: MobileClient, pane: String, agent: PaneAgent?) {
        let fits = UserDefaults.standard.object(forKey: "terminal.fitsPhone") as? Bool ?? true
        let size = UserDefaults.standard.object(forKey: "terminal.fontSize") as? Double ?? 12
        _link = StateObject(wrappedValue: TerminalLink(client: client, pane: pane, fitsPhone: fits, fontSize: size))
        self.agent = agent
    }

    var body: some View {
        VStack(spacing: 0) {
            status
            TerminalHost(link: link)
                .overlay {
                    if !link.ready && link.problem == nil { ProgressView().tint(.white) }
                }
            quickKeys
            composer
        }
        .background(Color(uiColor: TerminalHostView.background))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { options }
        }
        .onAppear {
            link.host.onFontSize = { size in fontSize = Double(size) }
            link.start()
        }
        .onDisappear { link.stop() }
        .onChange(of: phase) { _, phase in
            if phase == .active { link.start() } else if phase == .background { link.stop() }
        }
        .onChange(of: fitsPhone) { _, fits in link.fitsPhone = fits }
        .onChange(of: fontSize) { _, size in link.host.fontSize = CGFloat(size) }
    }

    @ViewBuilder
    private var status: some View {
        if let problem = link.problem {
            Label(problem, systemImage: link.gone ? "xmark.octagon" : "wifi.exclamationmark")
                .font(.caption).foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.orange.opacity(0.12))
        } else if !link.running {
            Label("La shell terminó en la PC.", systemImage: "stop.circle")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
        } else if let agent, let label = AgentState.label(agent.status) {
            Label("\(agent.name) · \(label)", systemImage: AgentState.symbol(agent.status))
                .font(.caption.weight(.medium)).foregroundStyle(AgentState.color(agent.status))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(AgentState.color(agent.status).opacity(0.10))
        }
    }

    /// One-tap answers for what agents and shells usually wait for.
    private var quickKeys: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                quick("Enter", systemImage: "return") { link.type("\r") }
                quick("1") { link.type("1") }
                quick("2") { link.type("2") }
                quick("3") { link.type("3") }
                quick("Sí") { link.type("y") }
                quick("No") { link.type("n") }
                quick("Esc") { link.type("\u{1b}") }
                quick("⌃C") { link.type("\u{3}") }
                quick("Subir", systemImage: "arrow.up") { link.arrow(up: true) }
                quick("Bajar", systemImage: "arrow.down") { link.arrow(up: false) }
                quick("Tab") { link.type("\t") }
                quick("Teclado", systemImage: "keyboard") { _ = link.host.terminal.becomeFirstResponder() }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .background(.ultraThinMaterial)
        .disabled(link.gone)
    }

    private func quick(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage).accessibilityLabel(title)
                } else {
                    Text(title)
                }
            }
            .font(.callout.weight(.medium).monospaced())
            .padding(.horizontal, 11)
            .frame(minWidth: 34, minHeight: 32)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(agent == nil ? "Comando para la terminal" : "Mensaje para \(agent?.name ?? "el agente")", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($composing)
                .textInputAutocapitalization(agent == nil ? .never : .sentences)
                .autocorrectionDisabled(agent == nil)
                .padding(10)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
            }
            .accessibilityLabel("Enviar a la terminal")
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || link.gone)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial)
    }

    private func send() {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        draft = ""
        link.sendLine(text)
    }

    private var options: some View {
        Menu {
            Picker("Tamaño de la terminal", selection: $fitsPhone) {
                Label("Ajustar al iPhone", systemImage: "iphone").tag(true)
                Label("Igual que en la PC", systemImage: "desktopcomputer").tag(false)
            }
            Section("Texto") {
                Button("Más grande", systemImage: "textformat.size.larger") { fontSize = min(24, fontSize + 1) }
                Button("Más pequeño", systemImage: "textformat.size.smaller") { fontSize = max(7, fontSize - 1) }
            }
            Button("Pegar", systemImage: "doc.on.clipboard") { link.host.terminal.paste(nil) }
            Button("Abrir teclado", systemImage: "keyboard") { _ = link.host.terminal.becomeFirstResponder() }
        } label: {
            Image(systemName: "slider.horizontal.3").accessibilityLabel("Opciones de la terminal")
        }
    }
}
