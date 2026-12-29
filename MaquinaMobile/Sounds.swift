import AVFoundation
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Every recording of the button-sounds pack (MIT, Sounds/button-sounds-license.txt), the same catalogue as Maquina
/// on the PC: its 57 controls (take n pressed at n s for 190 ms, let go 200 ms later for 790 ms), its ticks and
/// notes (one-shot pieces) and its effects.
struct ButtonSound: Identifiable, Sendable {
    let id: String
    let label: String
    let group: String
    let file: String
    let takes: Int
    var slices: [(start: Double, length: Double)]? = nil
}

struct SoundGroup: Identifiable, Sendable {
    let id: String
    let label: String
}

struct SoundEffect: Identifiable, Sendable {
    let id: String
    let label: String
    let file: String
    let volume: Float
}

enum ButtonSounds {
    /// Leaves typing to the iPhone's own keyboard click; for a done agent, no sound.
    static let system = "sistema"

    static let groups: [SoundGroup] = [
        SoundGroup(id: "keyboard", label: "Teclados"),
        SoundGroup(id: "mouse", label: "Ratones"),
        SoundGroup(id: "controller", label: "Mandos y botones"),
        SoundGroup(id: "switch", label: "Interruptores"),
        SoundGroup(id: "object", label: "Objetos"),
        SoundGroup(id: "synth", label: "Sintetizados"),
        SoundGroup(id: "tick", label: "Ticks y notas"),
    ]

    static let all: [ButtonSound] = [
        ButtonSound(id: "asus-kbd-soft", label: "ASUS Keyboard (suave)", group: "keyboard", file: "asus-kbd-soft", takes: 8),
        ButtonSound(id: "asus-kbd-medium", label: "ASUS Keyboard (medio)", group: "keyboard", file: "asus-kbd-medium", takes: 6),
        ButtonSound(id: "asus-kbd-hard", label: "ASUS Keyboard (fuerte)", group: "keyboard", file: "asus-kbd-hard", takes: 5),
        ButtonSound(id: "asus-kbd-space", label: "ASUS Keyboard (espacio)", group: "keyboard", file: "asus-kbd-space", takes: 6),
        ButtonSound(id: "halo-soft", label: "NuPhy Halo75 V2 (suave)", group: "keyboard", file: "halo-soft", takes: 6),
        ButtonSound(id: "halo-hard", label: "NuPhy Halo75 V2 (enérgico)", group: "keyboard", file: "halo-hard", takes: 6),
        ButtonSound(id: "halo-shift", label: "NuPhy Halo75 V2 (shift)", group: "keyboard", file: "halo-shift", takes: 7),
        ButtonSound(id: "halo-space", label: "NuPhy Halo75 V2 (espacio)", group: "keyboard", file: "halo-space", takes: 7),
        ButtonSound(id: "hi75-soft", label: "EPOMAKER x LEOBOG Hi75 (suave)", group: "keyboard", file: "hi75-soft", takes: 7),
        ButtonSound(id: "hi75-medium", label: "EPOMAKER x LEOBOG Hi75 (medio)", group: "keyboard", file: "hi75-medium", takes: 8),
        ButtonSound(id: "hi75-hard", label: "EPOMAKER x LEOBOG Hi75 (fuerte)", group: "keyboard", file: "hi75-hard", takes: 6),
        ButtonSound(id: "hi75-space", label: "EPOMAKER x LEOBOG Hi75 (espacio)", group: "keyboard", file: "hi75-space", takes: 6),
        ButtonSound(id: "hi75-knob", label: "EPOMAKER x LEOBOG Hi75 (perilla)", group: "keyboard", file: "hi75-knob", takes: 8),
        ButtonSound(id: "uhk-soft", label: "UHK60 (suave)", group: "keyboard", file: "uhk-soft", takes: 6),
        ButtonSound(id: "uhk-medium", label: "UHK60 (medio)", group: "keyboard", file: "uhk-medium", takes: 7),
        ButtonSound(id: "uhk-space", label: "UHK60 (espacio)", group: "keyboard", file: "uhk-space", takes: 4),
        ButtonSound(id: "asus-mouse", label: "ASUS Mouse", group: "mouse", file: "asus-mouse", takes: 7),
        ButtonSound(id: "rival-3", label: "SteelSeries Rival 3 (clic izquierdo)", group: "mouse", file: "rival-3", takes: 7),
        ButtonSound(id: "rival-3-middle", label: "SteelSeries Rival 3 (botón central)", group: "mouse", file: "rival-3-middle", takes: 6),
        ButtonSound(id: "mx-master-3", label: "Logitech MX Master 3", group: "mouse", file: "mx-master-3", takes: 4),
        ButtonSound(id: "ergo-mx", label: "Logitech MX Ergo (trackball)", group: "mouse", file: "ergo-mx", takes: 6),
        ButtonSound(id: "ps5-clicky", label: "PS5 (clicky)", group: "controller", file: "ps5-clicky", takes: 7),
        ButtonSound(id: "ps5-snappy", label: "PS5 (seco)", group: "controller", file: "ps5-snappy", takes: 8),
        ButtonSound(id: "ps5-dull", label: "PS5 (apagado)", group: "controller", file: "ps5-dull", takes: 7),
        ButtonSound(id: "ps5-double", label: "PS5 (doble)", group: "controller", file: "ps5-double", takes: 8),
        ButtonSound(id: "ps5-paddle", label: "PS5 (paleta)", group: "controller", file: "ps5-paddle", takes: 6),
        ButtonSound(id: "sd-standard", label: "Steam Deck (estándar)", group: "controller", file: "sd-standard", takes: 7),
        ButtonSound(id: "sd-clicky", label: "Steam Deck (clicky)", group: "controller", file: "sd-clicky", takes: 4),
        ButtonSound(id: "sd-metallic", label: "Steam Deck (metálico)", group: "controller", file: "sd-metallic", takes: 7),
        ButtonSound(id: "sd-resonant", label: "Steam Deck (resonante)", group: "controller", file: "sd-resonant", takes: 6),
        ButtonSound(id: "sd-squelchy", label: "Steam Deck (blando)", group: "controller", file: "sd-squelchy", takes: 6),
        ButtonSound(id: "sd-distorted", label: "Steam Deck (distorsionado)", group: "controller", file: "sd-distorted", takes: 5),
        ButtonSound(id: "iidx", label: "Beatmania IIDX", group: "controller", file: "iidx", takes: 4),
        ButtonSound(id: "kvm-switch", label: "KVM Switch", group: "switch", file: "kvm-switch", takes: 5),
        ButtonSound(id: "guitar-toggle-on", label: "Guitar Toggle (encender)", group: "switch", file: "guitar-toggle-on", takes: 6),
        ButtonSound(id: "guitar-toggle-off", label: "Guitar Toggle (apagar)", group: "switch", file: "guitar-toggle-off", takes: 6),
        ButtonSound(id: "led-blacklight", label: "LED Blacklight", group: "switch", file: "led-blacklight", takes: 4),
        ButtonSound(id: "heated-blanket", label: "Heated Blanket", group: "switch", file: "heated-blanket", takes: 7),
        ButtonSound(id: "raddy-low", label: "Raddy (grave)", group: "switch", file: "raddy-low", takes: 5),
        ButtonSound(id: "raddy-medium", label: "Raddy (medio)", group: "switch", file: "raddy-medium", takes: 6),
        ButtonSound(id: "raddy-high", label: "Raddy (agudo)", group: "switch", file: "raddy-high", takes: 6),
        ButtonSound(id: "lock-open", label: "Lock (abierto)", group: "object", file: "lock-open", takes: 6),
        ButtonSound(id: "lock-closed", label: "Lock (cerrado)", group: "object", file: "lock-closed", takes: 5),
        ButtonSound(id: "lock-closed-old", label: "Lock (cerrado, versión anterior)", group: "object", file: "lock-closed-old", takes: 5),
        ButtonSound(id: "camera-latch", label: "Camera Latch", group: "object", file: "camera-latch", takes: 5),
        ButtonSound(id: "carson-microflip", label: "Carson MicroFlip", group: "object", file: "carson-microflip", takes: 5),
        ButtonSound(id: "popper-dice", label: "Dice Popper", group: "object", file: "popper-dice", takes: 5),
        ButtonSound(id: "popper-empty", label: "Dice Popper (vacío)", group: "object", file: "popper-empty", takes: 5),
        ButtonSound(id: "treadmill-sharp", label: "Treadmill Remote (agudo)", group: "object", file: "treadmill-sharp", takes: 4),
        ButtonSound(id: "treadmill-pitched", label: "Treadmill Remote (tonal)", group: "object", file: "treadmill-pitched", takes: 4),
        ButtonSound(id: "treadmill-flinty", label: "Treadmill Remote (áspero)", group: "object", file: "treadmill-flinty", takes: 4),
        ButtonSound(id: "low-thumps", label: "Rubber Buttons", group: "object", file: "low-thumps", takes: 6),
        ButtonSound(id: "synth-on", label: "Botón sintetizado (encender)", group: "synth", file: "synth-on", takes: 8),
        ButtonSound(id: "synth-off", label: "Botón sintetizado (apagar)", group: "synth", file: "synth-off", takes: 8),
        ButtonSound(id: "tonal-on", label: "Tonal (encender)", group: "synth", file: "tonal-on", takes: 4),
        ButtonSound(id: "tonal-off", label: "Tonal (apagar)", group: "synth", file: "tonal-off", takes: 4),
        ButtonSound(id: "bonus-synth-cracks-trills", label: "Bonus: Synth Cracks & Trills", group: "synth", file: "bonus-synth-cracks-trills", takes: 3),
        ButtonSound(id: "tick-sprite", label: "Tick", group: "tick", file: "tick-sprite", takes: 6, slices: [(0.088, 0.04), (0.14, 0.04), (0.182, 0.04), (0.224, 0.04), (0.294, 0.04), (0.352, 0.04)]),
        ButtonSound(id: "heavier-tick-sprite", label: "Tick fuerte", group: "tick", file: "heavier-tick-sprite", takes: 7, slices: [(0.052, 0.03), (0.088, 0.03), (0.125, 0.03), (0.163, 0.03), (0.198, 0.03), (0.236, 0.03), (0.28, 0.03)]),
        ButtonSound(id: "easter-egg-notes-final", label: "Notas musicales", group: "tick", file: "easter-egg-notes-final", takes: 4, slices: [(0, 0.999), (1, 0.999), (2, 0.999), (3, 0.999)]),
        ButtonSound(id: "easter-egg-notes-new", label: "Notas musicales (variante)", group: "tick", file: "easter-egg-notes-new", takes: 8, slices: [(0, 0.9), (1, 0.9), (2, 0.9), (3, 0.9), (4, 0.9), (5, 0.9), (6, 0.9), (7, 0.9)]),
        ButtonSound(id: "easter-egg-notes", label: "Notas musicales (primera versión)", group: "tick", file: "easter-egg-notes", takes: 10, slices: [(0, 0.9), (1, 0.9), (2, 0.9), (3, 0.9), (4, 0.9), (5, 0.9), (6, 0.9), (8, 0.9), (9, 0.9), (10, 0.9)]),
    ]

    static let effects: [SoundEffect] = [
        SoundEffect(id: "win-arp", label: "Arpegio de victoria", file: "win-arp", volume: 0.6),
        SoundEffect(id: "sparklers", label: "Destellos", file: "sparklers", volume: 0.5),
        SoundEffect(id: "actuator-intro", label: "Actuator (intro)", file: "actuator-intro", volume: 0.6),
        SoundEffect(id: "notes-melody", label: "Melodía de notas", file: "easter-egg-notes-final", volume: 0.6),
    ]

    static func sound(_ id: String) -> ButtonSound? { all.first { $0.id == id } }
    static func effect(_ id: String) -> SoundEffect? { effects.first { $0.id == id } }

    /// The space bar plays its keyboard's own recording when the keyboard has one.
    static func keySound(_ id: String, space: Bool) -> String {
        guard space, !id.hasSuffix("-space"), sound(id)?.slices == nil, let dash = id.lastIndex(of: "-") else { return id }
        let candidate = id[..<dash] + "-space"
        return sound(String(candidate)) == nil ? id : String(candidate)
    }

    /// Where a take starts and how long it lasts, in seconds. One-shot pieces have no release.
    static func span(take: Int, release: Bool, of sound: ButtonSound? = nil) -> (start: Double, length: Double)? {
        if let slices = sound?.slices {
            return release || slices.isEmpty ? nil : slices[(take - 1) % slices.count]
        }
        return release ? (Double(take) + 0.2, 0.79) : (Double(take), 0.19)
    }

    /// The pack's retro option: fewer bits and a held sample rate, for an 8-bit crunch.
    static func crush(_ samples: UnsafeMutablePointer<Float>, count: Int, bits: Int = 4, keep: Double = 0.25) {
        let step = Float(pow(0.5, Double(bits)))
        var phase = 0.0
        var held: Float = 0
        for i in 0..<count {
            if phase <= 1e-9 {
                held = step * (samples[i] / step + 0.5).rounded(.down)
                phase += 1
            }
            phase -= keep
            samples[i] = held
        }
    }

    /// A playback rate within ±variation (0–0.5).
    static func pitchRate(_ variation: Double, random: Double = .random(in: 0...1)) -> Float {
        Float(1 + (random * 2 - 1) * min(0.5, max(0, variation)))
    }
}

/// The saved sound choices, shared by Settings and the player.
enum SoundSettings {
    static let typing = "sounds.typing"
    static let keyboard = "sounds.keyboard"
    static let taps = "sounds.taps"
    static let tap = "sounds.tap"
    static let volume = "sounds.volume"
    static let lofi = "sounds.lofi"
    static let pitch = "sounds.pitch"
    static let done = "sounds.done"

    static func register() {
        UserDefaults.standard.register(defaults: [
            typing: true, keyboard: ButtonSounds.system, taps: false, tap: "asus-mouse", volume: 0.7,
            lofi: false, pitch: 0.1, done: ButtonSounds.system,
        ])
    }
}

/// Plays key and tap sounds: a press and its release, from a small pool of players so fast typing overlaps.
@MainActor
final class KeySounds: NSObject {
    enum Key { case printable, space, delete, enter }

    static let shared = KeySounds()

    /// A whole decoded file; slices are cut from it as they play.
    private final class Decoded: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
    }

    private struct Voice {
        let player: AVAudioPlayerNode
        let speed: AVAudioUnitVarispeed
    }

    private let engine = AVAudioEngine()
    private var pools: [String: [Voice]] = [:]
    private var turn = 0
    private var files: [String: AVAudioPCMBuffer] = [:]
    private var crushed: [String: AVAudioPCMBuffer] = [:]
    private var loading: Set<String> = []
    private var lengths: [ObjectIdentifier: Int] = [:]
    private var watching = false

    private var defaults: UserDefaults { .standard }
    private var volume: Float { Float(min(1, max(0, defaults.double(forKey: SoundSettings.volume)))) }
    private var lofi: Bool { defaults.bool(forKey: SoundSettings.lofi) }
    private var pitch: Double { defaults.double(forKey: SoundSettings.pitch) }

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
        if ButtonSounds.effect(id) != nil { effect(id) } else { tap(id, hold: 0.12) }
    }

    /// An agent finished its reply while its chat is open.
    func agentDone() {
        let id = defaults.string(forKey: SoundSettings.done) ?? ButtonSounds.system
        if id != ButtonSounds.system { effect(id) }
    }

    /// Decodes the chosen sounds ahead of the first key.
    func prepareChoices() {
        for key in [SoundSettings.keyboard, SoundSettings.tap] {
            if let id = defaults.string(forKey: key), let sound = ButtonSounds.sound(id) {
                load(sound.file)
                if let space = ButtonSounds.sound(ButtonSounds.keySound(id, space: true)) { load(space.file) }
            }
        }
        if let id = defaults.string(forKey: SoundSettings.done), let effect = ButtonSounds.effect(id) { load(effect.file) }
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
        guard let sound = ButtonSounds.sound(id), let span = ButtonSounds.span(take: take, release: release, of: sound) else { return }
        guard let whole = buffer(sound.file) else {
            load(sound.file)
            return
        }
        guard let part = Self.slice(whole, start: span.start, length: span.length) else { return }
        schedule(part, volume: volume, rate: ButtonSounds.pitchRate(pitch))
    }

    /// The note melody climbs the four notes and the cancel; the other effects play whole.
    private func effect(_ id: String) {
        guard let effect = ButtonSounds.effect(id) else { return }
        guard let whole = buffer(effect.file) else {
            load(effect.file)
            return
        }
        let level = min(1, volume * effect.volume * 1.4)
        guard id == "notes-melody" else {
            schedule(whole, volume: level, rate: 1)
            return
        }
        let file = effect.file
        for (index, start) in [0.0, 1, 2, 3, 4].enumerated() {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(140 * index))
                // each note is cut on the main actor from the cached file
                if let whole = self.buffer(file), let note = Self.slice(whole, start: start, length: 0.45) {
                    self.schedule(note, volume: level, rate: 1)
                }
            }
        }
    }

    /// The decoded file, crunched when the retro effect is on.
    private func buffer(_ file: String) -> AVAudioPCMBuffer? {
        guard let clean = files[file] else { return nil }
        guard lofi else { return clean }
        if let rough = crushed[file] { return rough }
        guard let rough = AVAudioPCMBuffer(pcmFormat: clean.format, frameCapacity: clean.frameLength),
              let from = clean.floatChannelData, let to = rough.floatChannelData else { return clean }
        rough.frameLength = clean.frameLength
        for channel in 0..<Int(clean.format.channelCount) {
            to[channel].update(from: from[channel], count: Int(clean.frameLength))
            ButtonSounds.crush(to[channel], count: Int(clean.frameLength))
        }
        crushed[file] = rough
        return rough
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, volume: Float, rate: Float) {
        guard let voice = voice(for: buffer.format) else { return }
        voice.player.volume = volume
        voice.speed.rate = rate
        voice.player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !voice.player.isPlaying { voice.player.play() }
    }

    /// Players of one audio format; mixes with other apps' audio and keeps quiet when the phone is on silent.
    private func voice(for format: AVAudioFormat) -> Voice? {
        let session = AVAudioSession.sharedInstance()
        // dictating: the microphone owns the audio session
        if session.category == .record { return nil }
        if session.category != .ambient { try? session.setCategory(.ambient, options: [.mixWithOthers]) }
        let key = "\(format.sampleRate)-\(format.channelCount)"
        var pool = pools[key] ?? []
        if pool.isEmpty {
            for _ in 0..<6 {
                let voice = Voice(player: AVAudioPlayerNode(), speed: AVAudioUnitVarispeed())
                engine.attach(voice.player)
                engine.attach(voice.speed)
                engine.connect(voice.player, to: voice.speed, format: format)
                engine.connect(voice.speed, to: engine.mainMixerNode, format: format)
                pool.append(voice)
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

    private func load(_ file: String) {
        guard files[file] == nil, !loading.contains(file),
              let url = Bundle.main.url(forResource: file, withExtension: "mp3") else { return }
        loading.insert(file)
        Task.detached(priority: .utility) {
            let decoded = Self.decode(url)
            await MainActor.run {
                KeySounds.shared.loading.remove(file)
                if let decoded { KeySounds.shared.files[file] = decoded.buffer }
            }
        }
    }

    private nonisolated static func decode(_ url: URL) -> Decoded? {
        guard let file = try? AVAudioFile(forReading: url),
              let whole = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: whole)) != nil else { return nil }
        return Decoded(whole)
    }

    /// A piece of a decoded file, with a short fade so a cut take never ends in a click.
    static func slice(_ whole: AVAudioPCMBuffer, start: Double, length: Double) -> AVAudioPCMBuffer? {
        let rate = whole.format.sampleRate
        let from = Int(start * rate)
        let count = min(Int(length * rate), Int(whole.frameLength) - from)
        guard count > 0, let source = whole.floatChannelData,
              let part = AVAudioPCMBuffer(pcmFormat: whole.format, frameCapacity: AVAudioFrameCount(count)),
              let target = part.floatChannelData else { return nil }
        part.frameLength = AVAudioFrameCount(count)
        let fade = min(count, Int(rate * 0.006))
        for channel in 0..<Int(whole.format.channelCount) {
            target[channel].update(from: source[channel] + from, count: count)
            for i in 0..<fade { target[channel][count - fade + i] *= Float(fade - i) / Float(fade) }
        }
        return part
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
    @AppStorage(SoundSettings.lofi) private var lofi = false
    @AppStorage(SoundSettings.pitch) private var pitch = 0.1
    @AppStorage(SoundSettings.done) private var done = ButtonSounds.system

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
                LabeledContent("Variación de tono") {
                    Slider(value: $pitch, in: 0...0.5, step: 0.05, onEditingChanged: { editing in
                        if !editing { KeySounds.shared.preview(taps ? tap : keyboard) }
                    })
                    .frame(maxWidth: 180)
                }
                Toggle("Efecto retro (lofi)", isOn: $lofi)
                    .onChange(of: lofi) { _, _ in KeySounds.shared.preview(taps ? tap : keyboard) }
            }
            Picker("Agente terminado", selection: $done) {
                Text("Sin sonido").tag(ButtonSounds.system)
                ForEach(ButtonSounds.effects) { effect in Text(effect.label).tag(effect.id) }
            }
            .onChange(of: done) { _, id in
                KeySounds.shared.prepareChoices()
                KeySounds.shared.preview(id)
            }
            NavigationLink("Licencia de las grabaciones") { SoundLicenseView() }
        } header: {
            Text("Sonidos")
        } footer: {
            Text("Suenan al escribir en los chats, los campos de texto y la terminal, y al tocar la pantalla (desplazarte no suena). «Agente terminado» suena cuando un agente acaba su respuesta en el chat abierto. Respetan el modo silencio del iPhone.")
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
                .font(.ui(.footnote))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Licencia")
        .navigationBarTitleDisplayMode(.inline)
    }
}
