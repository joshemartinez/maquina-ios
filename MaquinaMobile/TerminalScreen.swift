import CoreText
import SwiftTerm
import SwiftUI
import UIKit

struct GridSize: Equatable, Sendable {
    let cols: Int
    let rows: Int
}

struct ReadRequest: Encodable, Sendable {
    let id: String
    let since: UInt64?
    let wait: Bool
    /// This phone shows the shell at its own size: the PC keeps that size while the reads go on.
    var holds = false
}

struct TerminalChunk: Decodable, Sendable {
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
    var cols = 0
    var rows = 0
    var release = false
}

// MARK: - Terminal view

/// The PC's terminal already answers what programs ask the terminal (cursor position, colours…): this copy only
/// mirrors the screen, so its own answers must never reach the shell as if the user had typed them.
final class MirrorTerminalView: TerminalView {
    override func send(source: Terminal, data: ArraySlice<UInt8>) {}
}

/// Hosts the terminal. When the shell takes the phone's size (`fits`), the text keeps the user's size and this view says
/// how many columns and rows fill it, again each time the keyboard opens or closes. Otherwise it shows the PC's exact
/// grid with the largest text that fits, down to a readable minimum; wider shells scroll sideways.
final class TerminalHostView: UIView, UIGestureRecognizerDelegate {
    /// Smaller than this is unreadable on a phone: wide shells scroll sideways instead.
    static let minimumFont: CGFloat = 7

    let terminal: MirrorTerminalView
    private let scroller = UIScrollView()
    /// The shell's size on the PC (nil until the first output arrives).
    var grid: GridSize? { didSet { if grid != oldValue { setNeedsLayout() } } }
    /// The user's text size; smaller when the PC's grid would not fit, but never below the minimum.
    var fontSize: CGFloat = 12 { didSet { if fontSize != oldValue { setNeedsLayout() } } }
    var onFontSize: ((CGFloat) -> Void)?
    var fits = false { didSet { if fits != oldValue { setNeedsLayout() } } }
    /// What fills this view at the user's text size.
    private(set) var room: GridSize?
    var onRoom: ((GridSize) -> Void)?
    /// A swipe over a full-screen program, one step per few lines (its screen has no history to scroll here).
    var onWheel: ((_ up: Bool) -> Void)?
    private let wheel = UIPanGestureRecognizer()
    private var wheeled: CGFloat = 0
    private var pinchStart: CGFloat = 12
    /// Measured cells by text size (they only depend on the font and the screen).
    private var cells: [CGFloat: CGSize] = [:]
    private var appliedScheme: ColorScheme?

    init() {
        terminal = MirrorTerminalView(frame: CGRect(x: 0, y: 0, width: 320, height: 480), font: Self.font(12))
        super.init(frame: .zero)
        clipsToBounds = true
        terminal.allowMouseReporting = false
        terminal.optionAsMetaKey = true
        scroller.alwaysBounceVertical = false
        scroller.showsVerticalScrollIndicator = false
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.addSubview(terminal)
        addSubview(scroller)
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
        wheel.addTarget(self, action: #selector(wheelMoved(_:)))
        wheel.delegate = self
        addGestureRecognizer(wheel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func applyAppearance(_ scheme: ColorScheme) {
        guard appliedScheme != scheme else { return }
        appliedScheme = scheme
        let dark = scheme == .dark
        backgroundColor = dark ? .black : .white
        terminal.nativeBackgroundColor = dark ? .black : .white
        terminal.nativeForegroundColor = dark ? UIColor(white: 0.90, alpha: 1) : .black
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        terminal.caretColor = UIColor(Theme.accent).resolvedColor(with: traits)
        terminal.keyboardAppearance = dark ? .dark : .light
        terminal.setNeedsDisplay()
    }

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
        scroller.frame = bounds
        let laidOut = bounds.width > 40 && bounds.height > 40
        guard laidOut || grid != nil else { return }
        if laidOut {
            let cell = cell(at: fontSize)
            let filled = GridSize(cols: max(20, Int(bounds.width / cell.width)), rows: max(5, Int(bounds.height / cell.height)))
            if filled != room {
                room = filled
                onRoom?(filled)
            }
        }
        if fits, laidOut {
            fill()
            return
        }
        let target = grid ?? GridSize(cols: 80, rows: 24)
        // Before the screen has a size, output is still replayed at the PC's grid so nothing wraps wrongly.
        let available = laidOut ? bounds.size : CGSize(width: 100_000, height: 100_000)
        var size = fontSize
        var cell = cell(at: size)
        while size > Self.minimumFont,
              CGFloat(target.cols) * cell.width > available.width || CGFloat(target.rows) * cell.height > available.height {
            size = max(Self.minimumFont, size - 0.25)
            cell = self.cell(at: size)
        }
        if abs(terminal.font.pointSize - size) > 0.01 { terminal.font = Self.font(size) }
        let width = CGFloat(target.cols) * cell.width + 0.5
        let height = CGFloat(target.rows) * cell.height + 0.5
        let frame = CGRect(x: max(0, ((available.width - width) / 2).rounded(.down)), y: 0, width: width, height: height)
        if terminal.frame != frame { terminal.frame = frame }
        scroller.contentSize = CGSize(width: max(width, bounds.width), height: min(height, max(bounds.height, 1)))
    }

    /// The user's text size at the top left; while the shell changes size, its last lines stay in sight.
    private func fill() {
        let target = grid ?? room ?? GridSize(cols: 80, rows: 24)
        let cell = cell(at: fontSize)
        if abs(terminal.font.pointSize - fontSize) > 0.01 { terminal.font = Self.font(fontSize) }
        let height = CGFloat(target.rows) * cell.height + 0.5
        let frame = CGRect(x: 0, y: min(0, bounds.height - height + 0.5).rounded(.up), width: CGFloat(target.cols) * cell.width + 0.5, height: height)
        if terminal.frame != frame { terminal.frame = frame }
        if scroller.contentSize != bounds.size { scroller.contentSize = bounds.size }
        if scroller.contentOffset != .zero { scroller.contentOffset = .zero }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === wheel else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let speed = wheel.velocity(in: self)
        return terminal.getTerminal().isCurrentBufferAlternate && abs(speed.y) > abs(speed.x)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func wheelMoved(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began { wheeled = 0 }
        guard gesture.state == .changed else { return }
        let step = max(16, cell(at: fontSize).height * 1.6)
        let moved = gesture.translation(in: self).y
        while abs(moved - wheeled) >= step {
            let up = moved > wheeled
            wheeled += up ? step : -step
            onWheel?(up)
        }
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began: pinchStart = fontSize
        case .changed: fontSize = min(24, max(Self.minimumFont, (pinchStart * gesture.scale * 2).rounded() / 2))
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
        KeySounds.shared.keyBar()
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
        KeySounds.shared.keyBar()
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
        configuration.baseBackgroundColor = on ? UIColor(red: 0.33, green: 0.68, blue: 1, alpha: 1) : nil
        configuration.baseForegroundColor = on ? .black : nil
        button.configuration = configuration
    }

    @objc private func pasteClipboard() { terminal?.paste(nil) }
    @objc private func dismissKeyboard() { _ = terminal?.resignFirstResponder() }
}

// MARK: - Typing into a shell

/// Sends keys to one of the PC's shells in order: one request at a time, and what is typed meanwhile goes in the next.
@MainActor
final class PaneWriter {
    enum Piece: Equatable {
        case text(String)
        /// Enter on its own, once the program has taken the text: together, agents read a paste with a line break.
        case enter
    }

    let client: MobileClient
    let pane: String
    var onError: ((String) -> Void)?
    private var pieces: [Piece] = []
    private var sending = false

    init(client: MobileClient, pane: String) {
        self.client = client
        self.pane = pane
    }

    func type(_ text: String) {
        guard !text.isEmpty else { return }
        Self.add(text, to: &pieces)
        flush()
    }

    /// Sends a whole line, as a paste when asked (agents take pastes, so line breaks stay inside the message), then Enter.
    func sendLine(_ text: String, bracketed: Bool) {
        let line = text.replacingOccurrences(of: "\r\n", with: "\n")
        Self.add(bracketed ? "\u{1b}[200~\(line)\u{1b}[201~" : line.replacingOccurrences(of: "\n", with: "\r"), to: &pieces)
        pieces.append(.enter)
        flush()
    }

    static func add(_ text: String, to pieces: inout [Piece]) {
        if case let .text(before)? = pieces.last {
            pieces[pieces.count - 1] = .text(before + text)
        } else {
            pieces.append(.text(text))
        }
    }

    /// Takes the next request's worth of keys, without splitting a character.
    static func next(_ pieces: inout [Piece], limit: Int = 12_000) -> Piece? {
        guard let first = pieces.first else { return nil }
        guard case let .text(text) = first, text.utf8.count > limit else {
            pieces.removeFirst()
            return first
        }
        var chunk = ""
        var bytes = 0
        for character in text {
            let size = character.utf8.count
            if bytes + size > limit { break }
            chunk.append(character)
            bytes += size
        }
        pieces[0] = .text(String(text.dropFirst(chunk.count)))
        return .text(chunk)
    }

    private func flush() {
        guard !sending else { return }
        sending = true
        Task { [weak self, client, pane] in
            while let piece = self?.take() {
                do {
                    let data: String
                    switch piece {
                    case let .text(text): data = text
                    case .enter:
                        try await Task.sleep(for: .milliseconds(160))
                        data = "\r"
                    }
                    let _: Acknowledgement = try await client.request("terminal_input", body: InputRequest(id: pane, data: data))
                } catch {
                    // an Enter without its text would run something else
                    self?.pieces.removeAll()
                    self?.onError?(readableError(error))
                }
            }
            self?.sending = false
        }
    }

    private func take() -> Piece? { Self.next(&pieces) }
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
    /// Someone uses this terminal at the computer: it has the PC's size until the user asks for it again.
    @Published private(set) var takenBack = false
    /// The keyboard writes straight into the terminal.
    @Published private(set) var typing = false
    @Published var problem: String?
    /// The PC can give the shell the phone's size.
    private let fits: Bool
    private var held: GridSize?
    private var confirmed = false
    private var asking: Task<Void, Never>?
    private var offset: UInt64?
    private var reader: Task<Void, Never>?
    private let writer: PaneWriter
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    init(client: MobileClient, pane: String, fontSize: CGFloat, fits: Bool) {
        self.client = client
        self.pane = pane
        self.fits = fits
        writer = PaneWriter(client: client, pane: pane)
        host.fontSize = fontSize
        host.fits = fits
        writer.onError = { [weak self] message in self?.problem = message }
        host.onRoom = { [weak self] room in self?.ask(for: room) }
        host.onWheel = { [weak self] up in self?.wheel(up: up) }
        host.terminal.terminalDelegate = self
        host.terminal.inputAccessoryView = KeyBar(terminal: host.terminal)
    }

    func start() {
        guard reader == nil, !gone else { return }
        reader = Task { [weak self] in await self?.follow() }
        fitAgain()
    }

    func stop() {
        guard reader != nil else { return }
        reader?.cancel()
        reader = nil
        asking?.cancel()
        asking = nil
        if fits, !takenBack { release() }
        held = nil
        confirmed = false
    }

    /// Gives the shell the phone's size (again, when the computer had taken it back).
    func fitAgain() {
        guard fits else { return }
        takenBack = false
        host.fits = true
        if let room = host.room { ask(for: room) }
    }

    private func release() {
        Task { [client, pane] in
            let _: Acknowledgement? = try? await client.request("terminal_size", body: SizeRequest(id: pane, release: true))
        }
    }

    private func ask(for room: GridSize) {
        guard fits, !takenBack, reader != nil else { return }
        // until the PC answers, neither the old size nor the new one says who has the shell
        let first = held == nil && asking == nil
        asking?.cancel()
        held = nil
        confirmed = false
        asking = Task { [weak self, client, pane] in
            // the keyboard's animation passes through several sizes
            if !first { try? await Task.sleep(for: .milliseconds(120)) }
            for attempt in 1...8 {
                guard !Task.isCancelled else { return }
                do {
                    let _: Acknowledgement = try await client.request("terminal_size", body: SizeRequest(id: pane, cols: room.cols, rows: room.rows))
                    guard !Task.isCancelled else { return }
                    self?.held = room
                    self?.compare()
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled else { return }
                    if self?.confirmed == false { self?.mirror() }
                    return
                } catch {
                    // a shell just opened may not be running yet
                    try? await Task.sleep(for: .milliseconds(250 * attempt))
                }
            }
            if !Task.isCancelled { self?.mirror() }
        }
    }

    private func compare() {
        guard let held, let grid = host.grid else { return }
        if grid == held {
            confirmed = true
        } else if confirmed {
            mirror()
        }
    }

    /// The shell has the PC's size: show all of it.
    private func mirror() {
        takenBack = true
        held = nil
        confirmed = false
        host.fits = false
    }

    func keyboard(shown: Bool) {
        let now = shown && host.terminal.isFirstResponder
        if typing != now { typing = now }
    }

    private func follow() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                let chunk: TerminalChunk = try await client.request("terminal_read", body: ReadRequest(id: pane, since: offset, wait: offset != nil, holds: fits))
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

    func apply(_ chunk: TerminalChunk) {
        let terminal = host.terminal
        host.grid = GridSize(cols: chunk.cols, rows: chunk.rows)
        host.layoutIfNeeded()
        if chunk.reset {
            terminal.feed(text: "\u{1b}c")
            terminal.clearScrollback()
        }
        if !chunk.data.isEmpty { terminal.feed(text: chunk.data) }
        offset = chunk.end
        if running != chunk.running { running = chunk.running }
        if !ready { ready = true }
        compare()
    }

    func type(_ text: String) {
        guard !gone else { return }
        writer.type(text)
    }

    /// Sends a whole line, as a paste when the program asks for pastes (agents), then Enter. A `/` command is typed.
    func sendLine(_ text: String) {
        guard !gone else { return }
        let command = text.hasPrefix("/") && !text.contains("\n")
        writer.sendLine(text, bracketed: !command && host.terminal.getTerminal().bracketedPasteMode)
    }

    func arrow(up: Bool) {
        let application = host.terminal.getTerminal().applicationCursor
        type(up ? (application ? "\u{1b}OA" : "\u{1b}[A") : (application ? "\u{1b}OB" : "\u{1b}[B"))
    }

    /// As the wheel does on the PC: programs that take the mouse get it, the others get arrows.
    private func wheel(up: Bool) {
        let screen = host.terminal.getTerminal()
        if screen.mouseMode == .off {
            arrow(up: up)
        } else {
            type("\u{1b}[<\(up ? 64 : 65);\(max(1, screen.cols / 2));\(max(1, screen.rows / 2))M")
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
        let text = String(decoding: data, as: UTF8.self)
        KeySounds.shared.typed(bytes: text)
        type(text)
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
    func updateUIView(_ view: TerminalHostView, context: Context) {
        view.applyAppearance(context.environment.colorScheme)
    }
}

// MARK: - Screens

struct TerminalScreen: View {
    @ObservedObject var desk: DeskModel
    let route: TerminalRoute
    @Binding var path: NavigationPath
    /// The conversation of this shell's agent can be read instead.
    let conversation: Bool
    @State private var renaming = false
    @State private var newName = ""
    @State private var closingPane = false
    @Environment(\.dismiss) private var dismiss

    init(desk: DeskModel, route: TerminalRoute, path: Binding<NavigationPath>, conversation: Bool = true) {
        self.desk = desk
        self.route = route
        _path = path
        self.conversation = conversation
    }

    private var tab: DeskTab? { desk.layout?.tab(route.tab) }
    private var pane: DeskPane? { tab?.panes.first { $0.id == route.pane } }
    private var several: Bool { (tab?.sessionPanes.count ?? 0) > 1 }

    var body: some View {
        TerminalPaneView(desk: desk, pane: route.pane, agent: pane?.agent,
                         rename: { newName = pane?.shownName ?? ""; renaming = true },
                         close: several ? { closingPane = true } : nil)
            .navigationTitle(pane?.shownName ?? tab?.name ?? "Terminal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if several, let tab {
                    ToolbarItem(placement: .principal) {
                        Menu {
                            ForEach(tab.sessionPanes) { candidate in
                                Button {
                                    path.replaceLast(with: TerminalRoute(tab: route.tab, pane: candidate.id, terminal: candidate.isTerminal))
                                } label: {
                                    Label(candidate.shownName, systemImage: candidate.id == route.pane ? "checkmark" : AgentState.symbol(candidate.agent?.status))
                                }
                            }
                        } label: {
                            VStack(spacing: 0) {
                                Text(tab.name).font(.headline).lineLimit(1)
                                HStack(spacing: 3) {
                                    Text(pane?.shownName ?? "Panel").lineLimit(1)
                                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityLabel("Cambiar de panel")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if conversation, pane?.hasChat == true {
                        Button("Ver como chat", systemImage: "bubble.left.and.text.bubble.right") {
                            path.replaceLast(with: TerminalRoute(tab: route.tab, pane: route.pane))
                        }
                    }
                }
            }
            .alert("Renombrar", isPresented: $renaming) {
                TextField("Nombre", text: $newName)
                Button("Guardar") { Task { await desk.rename(pane: route.pane, tab: route.tab, to: newName) } }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("¿Cerrar este panel?", isPresented: $closingPane, titleVisibility: .visible) {
                Button("Cerrar panel", role: .destructive) {
                    let target = route.pane
                    if let next = tab?.sessionPanes.first(where: { $0.id != target }) {
                        path.replaceLast(with: TerminalRoute(tab: route.tab, pane: next.id, terminal: next.isTerminal))
                    }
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

extension NavigationPath {
    mutating func replaceLast(with route: TerminalRoute) {
        if !isEmpty { removeLast() }
        append(route)
    }
}

private struct TerminalPaneView: View {
    @StateObject private var link: TerminalLink
    @StateObject private var commands: CommandCatalog
    @AppStorage("terminal.fontSize") private var fontSize = 12.0
    @Environment(\.scenePhase) private var phase
    @State private var draft = ""
    @State private var listing = false
    @FocusState private var composing: Bool
    let agent: PaneAgent?
    let rename: () -> Void
    let close: (() -> Void)?

    init(desk: DeskModel, pane: String, agent: PaneAgent?, rename: @escaping () -> Void, close: (() -> Void)?) {
        self.rename = rename
        self.close = close
        let size = UserDefaults.standard.object(forKey: "terminal.fontSize") as? Double ?? 12
        let manages = desk.layout?.manage == true
        _link = StateObject(wrappedValue: TerminalLink(client: desk.client, pane: pane, fontSize: size, fits: manages))
        _commands = StateObject(wrappedValue: CommandCatalog(client: desk.client, pane: pane, available: manages))
        self.agent = agent
    }

    var body: some View {
        VStack(spacing: 0) {
            status
            TerminalHost(link: link)
                .overlay {
                    if !link.ready && link.problem == nil { ProgressView().tint(Theme.ink) }
                }
                .clipped()
            // with the keyboard in the terminal, its own keys are above it: every line left is for the shell
            if !link.typing {
                if composing {
                    CommandSuggestions(catalog: commands, draft: $draft)
                } else {
                    quickKeys
                }
                composer
            }
        }
        .background(Theme.background)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { options }
        }
        .sheet(isPresented: $listing) {
            CommandList(catalog: commands, agent: agent?.name ?? "la terminal") { command in
                draft = command.draft
                composing = true
            }
        }
        .onAppear {
            link.host.onFontSize = { size in fontSize = Double(size) }
            link.start()
        }
        .task(id: agent?.id) { if agent != nil { await commands.load() } }
        .onDisappear { link.stop() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in link.keyboard(shown: true) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in link.keyboard(shown: false) }
        .onChange(of: phase) { _, phase in
            if phase == .active { link.start() } else if phase == .background { link.stop() }
        }
        .onChange(of: fontSize) { _, size in link.host.fontSize = CGFloat(size) }
    }

    @ViewBuilder
    private var status: some View {
        if let problem = link.problem {
            Label(problem, systemImage: link.gone ? "xmark.octagon" : "wifi.exclamationmark")
                .font(.caption).foregroundStyle(Theme.warn)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.orange.opacity(0.12))
        } else if !link.running {
            Label("La shell terminó en la PC.", systemImage: "stop.circle")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
        } else if link.takenBack {
            HStack {
                Text("Tiene el tamaño de la PC.").foregroundStyle(.secondary)
                Spacer()
                Button("Ajustar al iPhone") { link.fitAgain() }.fontWeight(.semibold)
            }
            .font(.caption)
            .padding(.horizontal, 12).padding(.vertical, 6)
        } else if !link.typing, !composing, let agent, let label = AgentState.label(agent.status) {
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
            .background(Theme.ink.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if !commands.commands.isEmpty {
                Button { listing = true } label: {
                    Text("/").font(.title3.weight(.semibold).monospaced()).frame(width: 40, height: 40)
                        .background(Theme.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Comandos de \(agent?.name ?? "la terminal")")
            }
            TextField(agent == nil ? "Comando para la terminal" : "Mensaje para \(agent?.name ?? "el agente")", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($composing)
                .textInputAutocapitalization(agent == nil ? .never : .sentences)
                .autocorrectionDisabled(agent == nil)
                .padding(10)
                .background(Theme.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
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
            Section("Texto") {
                Button("Más grande", systemImage: "textformat.size.larger") { fontSize = min(24, fontSize + 1) }
                Button("Más pequeño", systemImage: "textformat.size.smaller") { fontSize = max(7, fontSize - 1) }
            }
            if link.takenBack { Button("Ajustar al iPhone", systemImage: "iphone") { link.fitAgain() } }
            Button("Pegar", systemImage: "doc.on.clipboard") { link.host.terminal.paste(nil) }
            Button("Abrir teclado", systemImage: "keyboard") { _ = link.host.terminal.becomeFirstResponder() }
            Divider()
            Button("Renombrar", systemImage: "pencil", action: rename)
            if let close { Button("Cerrar panel", systemImage: "rectangle.badge.xmark", role: .destructive, action: close) }
        } label: {
            Image(systemName: "ellipsis").accessibilityLabel("Opciones de la terminal")
        }
    }
}
