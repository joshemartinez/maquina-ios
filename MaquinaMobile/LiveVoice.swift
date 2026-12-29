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

/// The voice as thin bars of the accent colour, moving with who speaks.
struct VoiceBars: View {
    let level: Double
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || !active)) { timeline in
            let time = still ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let count = 40, step = 6.0, left = (size.width - Double(count) * step) / 2
                for index in 0..<count {
                    let x = Double(index)
                    let wave = abs(sin(time * 5.1 + x * 0.55) * sin(time * 2.3 + x * 0.21))
                    let loud = active ? level * wave * sin(.pi * (x + 0.5) / Double(count)) : 0
                    let height = 3 + loud * (size.height - 3)
                    let bar = CGRect(x: left + x * step, y: (size.height - height) / 2, width: 3, height: height)
                    context.fill(Path(roundedRect: bar, cornerRadius: Theme.radius(1.5)), with: .color(Theme.accent.opacity(0.35 + loud * 0.65)))
                }
            }
        }
        .accessibilityHidden(true)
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
                Spacer()
                Button { live.tap() } label: {
                    VStack(spacing: 18) {
                        AgentPicture(hub: chat.hub, agent: chat.agent, size: 168)
                        Text(chat.name).font(.ui(.title2, .strong))
                        VoiceBars(level: level, active: live.phase != .paused).frame(width: 250, height: 44)
                    }
                    .contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .animation(.smooth, value: level)
                    .accessibilityLabel(live.phase == .speaking ? "Interrumpir" : "Pausar o seguir")
                Text(live.label).font(.ui(.body)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).lineLimit(4).contentTransition(.opacity)
                if live.phase == .speaking {
                    ScrollView { Text(live.said).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity) }.frame(maxHeight: 130)
                }
                if live.phase == .thinking, let request = chat.page?.requests.first { RequestCard(hub: chat.hub, request: request) }
                if let problem = chat.problem { ProblemLabel(problem) }
                Spacer()
                HStack(spacing: 30) {
                    Button { live.tap() } label: { IconTile(symbol: live.phase == .paused ? "mic.slash.fill" : "mic.fill", size: 58) }
                        .accessibilityLabel(live.phase == .paused ? "Seguir" : "Pausar")
                    Button { dismiss() } label: { IconTile(symbol: "xmark", size: 58, kind: .danger) }.accessibilityLabel("Terminar")
                }
                .buttonStyle(.plain)
            }
            .padding(24)
        }
        .themed()
        .onAppear {
            #if DEBUG
            if Demo.requested != nil { return }
            #endif
            live.start()
        }
        .onDisappear { live.stop() }
    }
}
