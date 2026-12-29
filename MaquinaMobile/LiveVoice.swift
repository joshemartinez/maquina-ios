@preconcurrency import AVFoundation
import NaturalLanguage
import Observation
import SwiftUI

/// A spoken conversation with an agent: it listens, sends what it heard when the user stops, and reads the answer aloud.
@MainActor
@Observable
final class LiveVoice {
    enum Phase { case listening, thinking, speaking, paused, denied }

    private(set) var phase = Phase.listening
    private(set) var heard = ""
    private(set) var said = ""
    @ObservationIgnored private let chat: AgentChatModel
    @ObservationIgnored private let dictation = Dictation()
    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    @ObservationIgnored private var task: Task<Void, Never>?
    private static let silence: TimeInterval = 1.4

    init(chat: AgentChatModel) { self.chat = chat }

    var label: String {
        switch phase {
        case .listening: heard.isEmpty ? "Te escucho" : heard
        case .thinking: "Pensando…"
        case .speaking: "Hablando"
        case .paused: "En pausa"
        case .denied: "Activa el micrófono y el reconocimiento de voz en Ajustes"
        }
    }

    func start() {
        guard task == nil else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task { [weak self] in
            guard await Dictation.authorized() else { self?.phase = .denied; return }
            while !Task.isCancelled { await self?.turn() }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        dictation.stop()
        voice.stopSpeaking(at: .immediate)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// The orb: interrupts the voice, or pauses and resumes listening.
    func tap() {
        Haptics.tap()
        switch phase {
        case .speaking: voice.stopSpeaking(at: .immediate)
        case .listening:
            phase = .paused
            dictation.stop()
        case .paused: phase = .listening
        case .thinking, .denied: break
        }
    }

    private func turn() async {
        guard let question = await listen() else { return }
        phase = .thinking
        said = ""
        guard let answer = await chat.ask(question), !Task.isCancelled else { return }
        await speak(answer)
    }

    private func listen() async -> String? {
        phase = .listening
        heard = ""
        var changed = Date()
        var started = Date.distantPast
        while !Task.isCancelled {
            if phase != .paused {
                // the recognizer ends by itself after a while without speech
                if !dictation.listening, heard.isEmpty, Date().timeIntervalSince(started) > 1.5 {
                    dictation.start(after: "")
                    started = Date()
                }
                if dictation.listening, dictation.transcript != heard, !dictation.transcript.isEmpty {
                    heard = dictation.transcript
                    changed = Date()
                }
                if !heard.isEmpty, Date().timeIntervalSince(changed) > Self.silence {
                    dictation.stop()
                    return heard
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    private func speak(_ markdown: String) async {
        let text = Self.spoken(markdown)
        guard !text.isEmpty else { return }
        said = text
        phase = .speaking
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        let language = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue ?? "es"
        utterance.voice = Self.bestVoice(language)
        voice.speak(utterance)
        try? await Task.sleep(for: .milliseconds(300))
        while voice.isSpeaking, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(80)) }
    }

    /// The most natural voice installed for a language, in the user's region when there is one.
    static func bestVoice(_ language: String) -> AVSpeechSynthesisVoice? {
        let here = Locale.current.identifier(.bcp47)
        return AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language) }
            .max { ($0.quality.rawValue, $0.language == here ? 1 : 0) < ($1.quality.rawValue, $1.language == here ? 1 : 0) }
    }

    /// What is worth hearing: no code, tables or marks.
    static func spoken(_ markdown: String) -> String {
        Markdown.parse(markdown).compactMap { block -> String? in
            switch block {
            case let .heading(_, text), let .paragraph(text), let .quote(text): String(Markdown.inline(text).characters)
            case let .bullets(items), let .numbered(items): items.map { String(Markdown.inline($0.text).characters) }.joined(separator: ". ")
            case .code: "Te dejo el código en la conversación."
            case .table: "Te dejo la tabla en la conversación."
            case .rule: nil
            }
        }
        .joined(separator: ". ")
    }
}

/// A living sphere of light.
struct Orb: View {
    let level: Double
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 40, paused: still || !active)) { timeline in
            let time = still ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let side = min(size.width, size.height)
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = side * 0.29 * (1 + 0.05 * level * sin(time * 2.4))
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius: side * 0.06))
                    glow.fill(Path(ellipseIn: Self.circle(center, radius * (1.05 + 0.13 * level))), with: .color(Theme.action.opacity(0.75)))
                }
                context.clip(to: Path(ellipseIn: Self.circle(center, radius)))
                context.fill(Path(ellipseIn: Self.circle(center, radius)), with: .radialGradient(
                    Gradient(colors: [Color(red: 0.72, green: 0.89, blue: 1), Theme.action, Color(red: 0.01, green: 0.12, blue: 0.30)]),
                    center: CGPoint(x: center.x - radius * 0.3, y: center.y - radius * 0.4), startRadius: 0, endRadius: radius * 1.7))
                context.addFilter(.blur(radius: side * 0.05))
                let lights: [(Color, Double, Double)] = [(Color(red: 0.55, green: 0.95, blue: 0.95), 0.7, 0), (Color(red: 0.45, green: 0.78, blue: 1), -0.9, 2.1), (.white, 0.5, 4.2)]
                for (color, speed, offset) in lights {
                    let angle = time * speed * (0.6 + level) + offset
                    let spot = CGPoint(x: center.x + cos(angle) * radius * 0.52, y: center.y + sin(angle * 1.3) * radius * 0.5)
                    context.fill(Path(ellipseIn: Self.circle(spot, radius * 0.42)), with: .color(color.opacity(0.42)))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private static func circle(_ center: CGPoint, _ radius: Double) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }
}

struct LiveVoiceScreen: View {
    let chat: AgentChatModel
    @State private var live: LiveVoice
    @Environment(\.dismiss) private var dismiss

    init(chat: AgentChatModel) {
        self.chat = chat
        _live = State(initialValue: LiveVoice(chat: chat))
    }

    private var level: Double {
        switch live.phase {
        case .speaking: 1
        case .thinking: 0.7
        case .listening: live.heard.isEmpty ? 0.3 : 0.8
        case .paused, .denied: 0.05
        }
    }

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 24) {
                HStack(spacing: 10) {
                    AgentPicture(hub: chat.hub, agent: chat.agent, size: 30)
                    Text(chat.name).font(.headline)
                }
                .padding(.leading, 7).padding(.trailing, 16).padding(.vertical, 7)
                .glass(22)
                Spacer()
                Button { live.tap() } label: { Orb(level: level, active: live.phase != .paused).frame(width: 290, height: 290) }
                    .buttonStyle(.plain)
                    .animation(.smooth, value: level)
                    .accessibilityLabel(live.phase == .speaking ? "Interrumpir" : "Pausar o seguir")
                Text(live.label).font(.title3.weight(.medium)).multilineTextAlignment(.center).lineLimit(4).contentTransition(.opacity)
                if live.phase == .speaking {
                    ScrollView { Text(live.said).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity) }.frame(maxHeight: 130)
                }
                if live.phase == .thinking, let request = chat.page?.requests.first { RequestCard(hub: chat.hub, request: request) }
                if let problem = chat.problem { ProblemLabel(problem) }
                Spacer()
                HStack(spacing: 30) {
                    Button { live.tap() } label: { RoundIcon(symbol: live.phase == .paused ? "mic.slash.fill" : "mic.fill", size: 62) }
                        .accessibilityLabel(live.phase == .paused ? "Seguir" : "Pausar")
                    Button { dismiss() } label: { RoundIcon(symbol: "xmark", size: 62, tint: Theme.bad.opacity(0.75)) }.accessibilityLabel("Terminar")
                }
                .buttonStyle(.plain)
            }
            .padding(24)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            #if DEBUG
            if Demo.requested != nil { return }
            #endif
            live.start()
        }
        .onDisappear { live.stop() }
    }
}
