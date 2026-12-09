import AVFoundation
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// One recorded control of the button-sounds pack (MIT, Sounds/button-sounds-license.txt): 4 to 8 takes per file,
/// take n pressed at n seconds (190 ms) and let go 200 ms later (790 ms). The same catalogue as Maquina on the PC.
struct ButtonSound: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let group: String
    let takes: Int
}

struct SoundGroup: Identifiable, Sendable {
    let id: String
    let label: String
}

enum ButtonSounds {
    /// Leaves typing to the iPhone's own keyboard click.
    static let system = "sistema"

    static let groups: [SoundGroup] = [
        SoundGroup(id: "keyboard", label: "Teclados"),
        SoundGroup(id: "mouse", label: "Ratones"),
        SoundGroup(id: "controller", label: "Mandos y botones"),
        SoundGroup(id: "switch", label: "Interruptores"),
        SoundGroup(id: "object", label: "Objetos"),
        SoundGroup(id: "synth", label: "Sintetizados"),
    ]

    static let all: [ButtonSound] = [
        ButtonSound(id: "asus-kbd-soft", label: "Teclado ASUS · suave", group: "keyboard", takes: 8),
        ButtonSound(id: "asus-kbd-medium", label: "Teclado ASUS · medio", group: "keyboard", takes: 6),
        ButtonSound(id: "asus-kbd-hard", label: "Teclado ASUS · fuerte", group: "keyboard", takes: 5),
        ButtonSound(id: "asus-kbd-space", label: "Teclado ASUS · espacio", group: "keyboard", takes: 6),
        ButtonSound(id: "halo-soft", label: "Teclado Halo · suave", group: "keyboard", takes: 6),
        ButtonSound(id: "halo-hard", label: "Teclado Halo · fuerte", group: "keyboard", takes: 6),
        ButtonSound(id: "halo-shift", label: "Teclado Halo · mayúsculas", group: "keyboard", takes: 7),
        ButtonSound(id: "halo-space", label: "Teclado Halo · espacio", group: "keyboard", takes: 7),
        ButtonSound(id: "hi75-soft", label: "Teclado HI75 · suave", group: "keyboard", takes: 7),
        ButtonSound(id: "hi75-medium", label: "Teclado HI75 · medio", group: "keyboard", takes: 8),
        ButtonSound(id: "hi75-hard", label: "Teclado HI75 · fuerte", group: "keyboard", takes: 6),
        ButtonSound(id: "hi75-space", label: "Teclado HI75 · espacio", group: "keyboard", takes: 6),
        ButtonSound(id: "hi75-knob", label: "Teclado HI75 · perilla", group: "keyboard", takes: 8),
        ButtonSound(id: "uhk-soft", label: "Teclado UHK · suave", group: "keyboard", takes: 6),
        ButtonSound(id: "uhk-medium", label: "Teclado UHK · medio", group: "keyboard", takes: 7),
        ButtonSound(id: "uhk-space", label: "Teclado UHK · espacio", group: "keyboard", takes: 4),
        ButtonSound(id: "asus-mouse", label: "Ratón ASUS", group: "mouse", takes: 7),
        ButtonSound(id: "mx-master-3", label: "Ratón MX Master 3", group: "mouse", takes: 4),
        ButtonSound(id: "ergo-mx", label: "Ratón MX Ergo", group: "mouse", takes: 6),
        ButtonSound(id: "rival-3", label: "Ratón Rival 3", group: "mouse", takes: 7),
        ButtonSound(id: "rival-3-middle", label: "Ratón Rival 3 · rueda", group: "mouse", takes: 6),
        ButtonSound(id: "ps5-clicky", label: "Mando PS5 · clic", group: "controller", takes: 7),
        ButtonSound(id: "ps5-snappy", label: "Mando PS5 · seco", group: "controller", takes: 8),
        ButtonSound(id: "ps5-dull", label: "Mando PS5 · sordo", group: "controller", takes: 7),
        ButtonSound(id: "ps5-double", label: "Mando PS5 · doble", group: "controller", takes: 8),
        ButtonSound(id: "ps5-paddle", label: "Mando PS5 · paleta", group: "controller", takes: 6),
        ButtonSound(id: "iidx", label: "Botón de arcade", group: "controller", takes: 4),
        ButtonSound(id: "sd-standard", label: "Botonera · normal", group: "controller", takes: 7),
        ButtonSound(id: "sd-clicky", label: "Botonera · clic", group: "controller", takes: 4),
        ButtonSound(id: "sd-metallic", label: "Botonera · metálico", group: "controller", takes: 7),
        ButtonSound(id: "sd-resonant", label: "Botonera · resonante", group: "controller", takes: 6),
        ButtonSound(id: "sd-squelchy", label: "Botonera · blando", group: "controller", takes: 6),
        ButtonSound(id: "sd-distorted", label: "Botonera · distorsionado", group: "controller", takes: 5),
        ButtonSound(id: "kvm-switch", label: "Conmutador KVM", group: "switch", takes: 5),
        ButtonSound(id: "guitar-toggle-on", label: "Selector de guitarra · encender", group: "switch", takes: 6),
        ButtonSound(id: "guitar-toggle-off", label: "Selector de guitarra · apagar", group: "switch", takes: 6),
        ButtonSound(id: "led-blacklight", label: "Luz LED", group: "switch", takes: 4),
        ButtonSound(id: "heated-blanket", label: "Manta eléctrica", group: "switch", takes: 7),
        ButtonSound(id: "raddy-low", label: "Radio · grave", group: "switch", takes: 5),
        ButtonSound(id: "raddy-medium", label: "Radio · medio", group: "switch", takes: 6),
        ButtonSound(id: "raddy-high", label: "Radio · agudo", group: "switch", takes: 6),
        ButtonSound(id: "camera-latch", label: "Cierre de cámara", group: "object", takes: 5),
        ButtonSound(id: "carson-microflip", label: "Lupa plegable", group: "object", takes: 5),
        ButtonSound(id: "lock-open", label: "Candado · abrir", group: "object", takes: 6),
        ButtonSound(id: "lock-closed", label: "Candado · cerrar", group: "object", takes: 5),
        ButtonSound(id: "popper-dice", label: "Burbuja con dado", group: "object", takes: 5),
        ButtonSound(id: "popper-empty", label: "Burbuja vacía", group: "object", takes: 5),
        ButtonSound(id: "treadmill-flinty", label: "Caminadora · áspero", group: "object", takes: 4),
        ButtonSound(id: "treadmill-pitched", label: "Caminadora · tonal", group: "object", takes: 4),
        ButtonSound(id: "treadmill-sharp", label: "Caminadora · agudo", group: "object", takes: 4),
        ButtonSound(id: "low-thumps", label: "Golpes graves", group: "object", takes: 6),
        ButtonSound(id: "synth-on", label: "Sintetizador · encender", group: "synth", takes: 8),
        ButtonSound(id: "synth-off", label: "Sintetizador · apagar", group: "synth", takes: 8),
        ButtonSound(id: "tonal-on", label: "Tono · encender", group: "synth", takes: 4),
        ButtonSound(id: "tonal-off", label: "Tono · apagar", group: "synth", takes: 4),
    ]

    static func sound(_ id: String) -> ButtonSound? { all.first { $0.id == id } }

    /// The space bar plays its keyboard's own recording when the keyboard has one.
    static func keySound(_ id: String, space: Bool) -> String {
        guard space, !id.hasSuffix("-space"), let dash = id.lastIndex(of: "-") else { return id }
        let candidate = id[..<dash] + "-space"
        return sound(String(candidate)) == nil ? id : String(candidate)
    }

    /// Where a take starts and how long it lasts, in seconds.
    static func span(take: Int, release: Bool) -> (start: Double, length: Double) {
        release ? (Double(take) + 0.2, 0.79) : (Double(take), 0.19)
    }
}

/// The saved sound choices, shared by Settings and the player.
enum SoundSettings {
    static let typing = "sounds.typing"
    static let keyboard = "sounds.keyboard"
    static let taps = "sounds.taps"
    static let tap = "sounds.tap"
    static let volume = "sounds.volume"

    static func register() {
        UserDefaults.standard.register(defaults: [
            typing: true, keyboard: ButtonSounds.system, taps: false, tap: "asus-mouse", volume: 0.7,
        ])
    }
}

/// Plays key and tap sounds: a press and its release, from a small pool of players so fast typing overlaps.
@MainActor
final class KeySounds: NSObject {
    enum Key { case printable, space, delete, enter }

    static let shared = KeySounds()

    private struct Take {
        let press: AVAudioPCMBuffer
        let release: AVAudioPCMBuffer
    }

    private final class Decoded: @unchecked Sendable {
        let takes: [Take]
        init(_ takes: [Take]) { self.takes = takes }
    }

    private let engine = AVAudioEngine()
    private var pools: [String: [AVAudioPlayerNode]] = [:]
    private var turn = 0
    private var sounds: [String: [Take]] = [:]
    private var loading: Set<String> = []
    private var lengths: [ObjectIdentifier: Int] = [:]
    private var watching = false

    private var defaults: UserDefaults { .standard }
    private var volume: Float { Float(min(1, max(0, defaults.double(forKey: SoundSettings.volume)))) }

    /// Every text field and text view of the app rings as it is typed in.
    func watchTyping() {
        guard !watching else { return }
        watching = true
        for name in [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(textChanged(_:)), name: name, object: nil)
        }
        prepareChoices()
    }

    /// UIKit posts text changes on the main thread, as the user types.
    @objc private func textChanged(_ note: Notification) {
        let object = note.object as AnyObject?
        let text: String?
        if let field = object as? UITextField {
            guard !field.isSecureTextEntry else { return }
            text = field.text
        } else if let view = object as? UITextView {
            text = view.text
        } else {
            return
        }
        guard let object, let text else { return }
        let id = ObjectIdentifier(object)
        let before = lengths[id] ?? 0
        lengths[id] = text.count
        typed(text.count < before ? .delete : text.last == " " ? .space : text.last == "\n" ? .enter : .printable)
    }

    /// Typing in the terminal: what the keyboard sent to the shell.
    func typed(bytes: String) {
        switch bytes {
        case "\u{7f}", "\u{08}": typed(.delete)
        case " ": typed(.space)
        case "\r", "\n": typed(.enter)
        // one key, a control key or an escape sequence (arrows, Esc); a paste stays silent
        default: if bytes.count <= 2 || bytes.hasPrefix("\u{1b}") && bytes.count <= 8 { typed(.printable) }
        }
    }

    func typed(_ key: Key) {
        guard defaults.bool(forKey: SoundSettings.typing) else { return }
        let choice = defaults.string(forKey: SoundSettings.keyboard) ?? ButtonSounds.system
        // the iPhone keyboard clicks on its own
        guard choice != ButtonSounds.system else { return }
        tap(ButtonSounds.keySound(choice, space: key == .space), hold: 0.07)
    }

    /// The terminal's key bar clicks like the iPhone keyboard; a chosen keyboard rings when the key reaches the shell.
    func keyBar() {
        let choice = defaults.string(forKey: SoundSettings.keyboard) ?? ButtonSounds.system
        if !defaults.bool(forKey: SoundSettings.typing) || choice == ButtonSounds.system {
            UIDevice.current.playInputClick()
        }
    }

    /// A finger came down: the press now, the release when it lifts (if it did not scroll).
    func touchDown() -> (id: String, take: Int)? {
        guard defaults.bool(forKey: SoundSettings.taps), let id = defaults.string(forKey: SoundSettings.tap),
              let sound = ButtonSounds.sound(id) else { return nil }
        let take = Int.random(in: 1...sound.takes)
        play(id, take: take, release: false)
        return (id, take)
    }

    func touchUp(_ press: (id: String, take: Int)) {
        play(press.id, take: press.take, release: true)
    }

    /// Plays a choice from Settings.
    func preview(_ id: String) {
        tap(id, hold: 0.12)
    }

    /// Decodes the chosen sounds ahead of the first key.
    func prepareChoices() {
        for key in [SoundSettings.keyboard, SoundSettings.tap] {
            if let id = defaults.string(forKey: key), id != ButtonSounds.system {
                load(id)
                load(ButtonSounds.keySound(id, space: true))
            }
        }
    }

    private func tap(_ id: String, hold: Double) {
        guard let sound = ButtonSounds.sound(id) else { return }
        let take = Int.random(in: 1...sound.takes)
        play(id, take: take, release: false)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(hold))
            self.play(id, take: take, release: true)
        }
    }

    private func play(_ id: String, take: Int, release: Bool) {
        guard let takes = sounds[id] else {
            load(id)
            return
        }
        guard take >= 1, take <= takes.count else { return }
        let buffer = release ? takes[take - 1].release : takes[take - 1].press
        guard let player = player(for: buffer.format) else { return }
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    /// Players of one audio format; mixes with other apps' audio and keeps quiet when the phone is on silent.
    private func player(for format: AVAudioFormat) -> AVAudioPlayerNode? {
        let session = AVAudioSession.sharedInstance()
        // dictating: the microphone owns the audio session
        if session.category == .record { return nil }
        if session.category != .ambient { try? session.setCategory(.ambient, options: [.mixWithOthers]) }
        let key = "\(format.sampleRate)-\(format.channelCount)"
        var pool = pools[key] ?? []
        if pool.isEmpty {
            for _ in 0..<6 {
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: format)
                pool.append(node)
            }
            pools[key] = pool
        }
        if !engine.isRunning {
            try? session.setActive(true)
            engine.prepare()
            do { try engine.start() } catch { return nil }
        }
        turn = (turn + 1) % pool.count
        return pool[turn]
    }

    private func load(_ id: String) {
        guard let sound = ButtonSounds.sound(id), sounds[id] == nil, !loading.contains(id),
              let url = Bundle.main.url(forResource: id, withExtension: "mp3") else { return }
        loading.insert(id)
        let takes = sound.takes
        Task.detached(priority: .utility) {
            let decoded = Self.decode(url, takes: takes)
            await MainActor.run {
                KeySounds.shared.loading.remove(id)
                if let decoded { KeySounds.shared.sounds[id] = decoded.takes }
            }
        }
    }

    private nonisolated static func decode(_ url: URL, takes: Int) -> Decoded? {
        guard let file = try? AVAudioFile(forReading: url),
              let whole = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: whole)) != nil else { return nil }
        let rate = file.processingFormat.sampleRate
        func slice(_ span: (start: Double, length: Double)) -> AVAudioPCMBuffer? {
            let start = Int(span.start * rate)
            let count = min(Int(span.length * rate), Int(whole.frameLength) - start)
            guard count > 0, let source = whole.floatChannelData,
                  let part = AVAudioPCMBuffer(pcmFormat: whole.format, frameCapacity: AVAudioFrameCount(count)),
                  let target = part.floatChannelData else { return nil }
            part.frameLength = AVAudioFrameCount(count)
            let fade = min(count, Int(rate * 0.006))
            for channel in 0..<Int(whole.format.channelCount) {
                target[channel].update(from: source[channel] + start, count: count)
                // a short fade so a cut take never ends in a click
                for i in 0..<fade { target[channel][count - fade + i] *= Float(fade - i) / Float(fade) }
            }
            return part
        }
        var result: [Take] = []
        for take in 1...max(1, takes) {
            guard let press = slice(ButtonSounds.span(take: take, release: false)),
                  let release = slice(ButtonSounds.span(take: take, release: true)) else { break }
            result.append(Take(press: press, release: release))
        }
        return result.isEmpty ? nil : Decoded(result)
    }
}

/// Watches every finger on the window without taking it from buttons, lists or the keyboard.
final class TouchSoundRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private var pressed: [ObjectIdentifier: (start: CGPoint, sound: (id: String, take: Int)?)] = [:]

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            pressed[ObjectIdentifier(touch)] = (touch.location(in: view), KeySounds.shared.touchDown())
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            guard let down = pressed[ObjectIdentifier(touch)] else { continue }
            let now = touch.location(in: view)
            // a scroll or a drag is not a tap: no release
            if hypot(now.x - down.start.x, now.y - down.start.y) > 10 { pressed[ObjectIdentifier(touch)]?.sound = nil }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            if let sound = pressed.removeValue(forKey: ObjectIdentifier(touch))?.sound { KeySounds.shared.touchUp(sound) }
        }
        if pressed.isEmpty { state = .failed }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { pressed.removeValue(forKey: ObjectIdentifier(touch)) }
        if pressed.isEmpty { state = .failed }
    }

    override func reset() {
        pressed.removeAll()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Puts the tap watcher on the app's window once and starts the typing sounds.
struct SoundHooks: UIViewRepresentable {
    final class Anchor: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, !(window.gestureRecognizers ?? []).contains(where: { $0 is TouchSoundRecognizer }) else { return }
            window.addGestureRecognizer(TouchSoundRecognizer(target: nil, action: nil))
            KeySounds.shared.watchTyping()
        }
    }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: Anchor, context: Context) {}
}

/// Settings → Sonidos.
struct SoundSettingsSection: View {
    @AppStorage(SoundSettings.typing) private var typing = true
    @AppStorage(SoundSettings.keyboard) private var keyboard = ButtonSounds.system
    @AppStorage(SoundSettings.taps) private var taps = false
    @AppStorage(SoundSettings.tap) private var tap = "asus-mouse"
    @AppStorage(SoundSettings.volume) private var volume = 0.7

    var body: some View {
        Section {
            Toggle("Sonido al escribir", isOn: $typing)
            if typing {
                Picker("Teclado", selection: $keyboard) {
                    Text("Teclado del iPhone").tag(ButtonSounds.system)
                    choices
                }
                .pickerStyle(.navigationLink)
                .onChange(of: keyboard) { _, id in
                    KeySounds.shared.prepareChoices()
                    KeySounds.shared.preview(id)
                }
            }
            Toggle("Sonido al tocar", isOn: $taps)
            if taps {
                Picker("Toque", selection: $tap) { choices }
                    .pickerStyle(.navigationLink)
                    .onChange(of: tap) { _, id in
                        KeySounds.shared.prepareChoices()
                        KeySounds.shared.preview(id)
                    }
            }
            if typing || taps {
                LabeledContent("Volumen") {
                    Slider(value: $volume, in: 0.05...1, onEditingChanged: { editing in
                        if !editing { KeySounds.shared.preview(taps ? tap : keyboard) }
                    })
                    .frame(maxWidth: 180)
                }
            }
            NavigationLink("Licencia de las grabaciones") { SoundLicenseView() }
        } header: {
            Text("Sonidos")
        } footer: {
            Text("Suenan al escribir en los chats, los campos de texto y la terminal, y al tocar la pantalla (desplazarte no suena). Respetan el modo silencio del iPhone.")
        }
        .onChange(of: typing) { _, _ in KeySounds.shared.prepareChoices() }
        .onChange(of: taps) { _, _ in KeySounds.shared.prepareChoices() }
    }

    @ViewBuilder private var choices: some View {
        ForEach(ButtonSounds.groups) { group in
            Section(group.label) {
                ForEach(ButtonSounds.all.filter { $0.group == group.id }) { sound in
                    Text(sound.label).tag(sound.id)
                }
            }
        }
    }
}

private struct SoundLicenseView: View {
    private var text: String {
        Bundle.main.url(forResource: "button-sounds-license", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    var body: some View {
        ScrollView {
            Text("Las grabaciones de teclas y clics vienen del paquete «button-sounds».\n\n" + text)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Licencia")
        .navigationBarTitleDisplayMode(.inline)
    }
}
