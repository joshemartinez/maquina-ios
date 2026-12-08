import SwiftUI

struct Bot: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let role: String
    let status: String
    let waiting: Int

    var statusLabel: String {
        if waiting > 0 { return waiting == 1 ? "1 solicitud pendiente" : "\(waiting) solicitudes pendientes" }
        return status == "working" ? "Trabajando" : "Disponible"
    }

    var statusColor: Color {
        if waiting > 0 { return .orange }
        return status == "working" ? .mint : .secondary
    }
}

private struct BotList: Decodable, Sendable { let bots: [Bot] }

struct BotsView: View {
    let client: MobileClient
    let disconnect: () async throws -> Void
    @Environment(\.scenePhase) private var phase
    @State private var bots: [Bot]?
    @State private var path: [Bot] = []
    @State private var error: String?
    @State private var showingDisconnect = false
    @State private var disconnecting = false

    private var shouldRefresh: Bool { phase == .active && path.isEmpty && !disconnecting }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    if let error {
                        Label(error, systemImage: "wifi.exclamationmark")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                    if let bots, bots.isEmpty {
                        ContentUnavailableView("Sin bots", systemImage: "bubble.left.and.bubble.right",
                                               description: Text("Crea un bot en Maquina para chatear desde el iPhone."))
                    } else if let bots {
                        ForEach(bots) { bot in
                            NavigationLink(value: bot) { botRow(bot) }
                        }
                    } else if error == nil {
                        ProgressView("Cargando bots…")
                    }
                } header: {
                    Label("Maquina · \(client.credential.computer.id.prefix(8))", systemImage: "desktopcomputer")
                        .textCase(nil)
                        .fontDesign(.monospaced)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Bots")
            .navigationDestination(for: Bot.self) { bot in ChatView(bot: bot, client: client) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Actualizar", systemImage: "arrow.clockwise") { Task { await refresh() } }
                        Button("Desvincular iPhone", systemImage: "link.badge.minus", role: .destructive) { showingDisconnect = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("Conexión con Maquina")
                    }
                    .disabled(disconnecting)
                }
            }
            .refreshable { await refresh() }
            .confirmationDialog("¿Desvincular este iPhone?", isPresented: $showingDisconnect, titleVisibility: .visible) {
                Button("Desvincular iPhone", role: .destructive) {
                    disconnecting = true
                    Task {
                        defer { disconnecting = false }
                        do { try await disconnect() }
                        catch { self.error = readableError(error) }
                    }
                }
            } message: {
                Text("Podrás volver a conectarte con un código nuevo en Maquina.")
            }
            .task(id: shouldRefresh) {
                guard shouldRefresh else { return }
                while !Task.isCancelled {
                    await refresh()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
    }

    private func botRow(_ bot: Bot) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "bubble.left.fill")
                .foregroundStyle(.tint)
                .frame(width: 45, height: 45)
                .background(.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(bot.name).font(.headline)
                if !bot.role.isEmpty { Text(bot.role).font(.subheadline).foregroundStyle(.secondary) }
                Label(bot.statusLabel, systemImage: bot.waiting > 0 ? "bell.fill" : "circle.fill")
                    .font(.caption)
                    .foregroundStyle(bot.statusColor)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    private func refresh() async {
        do {
            let list: BotList = try await client.request("bots")
            guard !Task.isCancelled else { return }
            bots = list.bots
            error = nil
        } catch {
            if !Task.isCancelled { self.error = readableError(error) }
        }
    }
}

private struct Lane: Encodable, Hashable, Sendable {
    let agent: String
    let thread: String
}

private struct SendMessage: Encodable, Sendable {
    let agent: String
    let thread: String
    let requestId: UUID
    let text: String
}

private struct Answer: Encodable, Sendable {
    let id: String
    var allow: Bool?
    var text: String?
}

private struct ChatSnapshot: Decodable, Sendable {
    struct Thread: Decodable, Identifiable, Sendable {
        let id: String
        let title: String
        let status: String
    }

    struct Message: Decodable, Identifiable, Sendable {
        let id: String
        let from: String
        let kind: String
        let text: String
        let at: Double
        let queued: Bool?
    }

    struct Question: Decodable, Identifiable, Sendable {
        let id: String
        let kind: String
        let question: String
        let options: [String]
        let details: String?
        let desktopOnly: Bool
    }

    let threads: [Thread]
    let messages: [Message]
    let requests: [Question]
    let running: Bool
}

private struct ChatView: View {
    let bot: Bot
    let client: MobileClient
    @Environment(\.scenePhase) private var phase
    @State private var thread = ""
    @State private var threads: [ChatSnapshot.Thread] = []
    @State private var chat: ChatSnapshot?
    @State private var draft = ""
    @State private var requestId = UUID()
    @State private var activeRequest = false
    @State private var refreshVersion = 0
    @State private var error: String?
    @State private var networkError: String?

    private var lane: Lane { Lane(agent: bot.id, thread: thread) }
    private var poll: Lane? { phase == .active ? lane : nil }
    private var threadTitle: String { threads.first(where: { $0.id == thread })?.title ?? "Conversación principal" }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if let chat {
                        if chat.messages.isEmpty && chat.requests.isEmpty && !chat.running {
                            ContentUnavailableView("Empieza la conversación", systemImage: "bubble.left.and.bubble.right")
                        }
                        ForEach(chat.messages) { message in messageRow(message) }
                        ForEach(chat.requests) { question in
                            RequestCard(question: question, busy: activeRequest, answer: answer)
                        }
                        if chat.running && chat.requests.isEmpty {
                            HStack { ProgressView(); Text("\(bot.name) está trabajando…").font(.footnote).foregroundStyle(.secondary); Spacer() }
                        }
                    } else if networkError == nil {
                        ProgressView("Cargando conversación…")
                    }
                    Color.clear.frame(height: 1).id("chat-end").accessibilityHidden(true)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .onChange(of: chat?.messages.last?.id, initial: true) { _, _ in reader.scrollTo("chat-end", anchor: .bottom) }
            .onChange(of: chat?.requests.first?.id) { _, next in
                if next != nil { reader.scrollTo("chat-end", anchor: .bottom) }
            }
        }
        .navigationTitle(bot.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Conversación principal", systemImage: thread.isEmpty ? "checkmark" : "bubble.left") { select("") }
                    ForEach(threads) { other in
                        Button(other.title, systemImage: other.status == "waiting" ? "bell.fill" : (other.id == thread ? "checkmark" : "bubble.left")) {
                            select(other.id)
                        }
                    }
                } label: {
                    Image(systemName: "bubble.left.and.bubble.right").accessibilityLabel(threadTitle)
                }
                .disabled(activeRequest || threads.isEmpty)
            }
        }
        .task(id: poll) {
            guard let target = poll else { return }
            while !Task.isCancelled {
                await refresh(target)
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = error ?? networkError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Mensaje para \(bot.name)", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(10)
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .onChange(of: draft) { _, _ in requestId = UUID() }
                if chat?.running == true {
                    Button(action: stop) { Image(systemName: "stop.fill").frame(width: 40, height: 40) }
                        .accessibilityLabel("Parar tarea")
                        .disabled(activeRequest)
                }
                Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)).frame(width: 44, height: 44) }
                    .accessibilityLabel("Enviar mensaje")
                    .disabled(activeRequest || chat == nil || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .background(.regularMaterial)
    }

    private func messageRow(_ message: ChatSnapshot.Message) -> some View {
        let fromMe = message.from == "user"
        return HStack {
            if fromMe { Spacer(minLength: 24) }
            VStack(alignment: .leading, spacing: 6) {
                Text(fromMe ? "Tú" : (message.from == "maquina" ? "Maquina" : bot.name))
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(verbatim: message.text).textSelection(.enabled)
                    .foregroundStyle(message.kind == "error" ? .orange : .primary)
                if message.queued == true {
                    Label("En cola", systemImage: "clock").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text(Date(timeIntervalSince1970: message.at / 1000), style: .time)
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(fromMe ? Color.accentColor.opacity(0.19) : Color(uiColor: .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 14))
            if !fromMe { Spacer(minLength: 24) }
        }
    }

    private func select(_ id: String) {
        guard thread != id else { return }
        thread = id
        chat = nil
        error = nil
        networkError = nil
        requestId = UUID()
    }

    private func refresh(_ target: Lane) async {
        refreshVersion += 1
        let version = refreshVersion
        do {
            let snapshot: ChatSnapshot = try await client.request("chat", body: target)
            guard !Task.isCancelled, lane == target, version == refreshVersion else { return }
            chat = snapshot
            threads = snapshot.threads
            networkError = nil
        } catch {
            if !Task.isCancelled && lane == target && version == refreshVersion { networkError = readableError(error) }
        }
    }

    private func send() {
        let text = draft
        let id = requestId
        perform("send", body: SendMessage(agent: bot.id, thread: thread, requestId: id, text: text)) {
            if draft == text { draft = ""; requestId = UUID() }
        }
    }

    private func stop() { perform("stop", body: lane) }

    private func answer(_ response: Answer) { perform("answer", body: response) }

    private func perform(_ action: String, body: any Encodable & Sendable, success: @escaping () -> Void = {}) {
        guard !activeRequest else { return }
        activeRequest = true
        error = nil
        let target = lane
        Task {
            defer { activeRequest = false }
            do {
                let _: Acknowledgement = try await client.request(action, body: body)
                success()
                await refresh(target)
            } catch {
                self.error = readableError(error)
            }
        }
    }
}

private struct RequestCard: View {
    let question: ChatSnapshot.Question
    let busy: Bool
    let answer: (Answer) -> Void
    @State private var draft = ""
    @State private var detailsExpanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(question.kind == "approve" ? "Permiso solicitado" : "Pregunta del bot", systemImage: "bell.badge")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
            Text(verbatim: question.question).textSelection(.enabled)
            if question.desktopOnly {
                Text("Abre Maquina en el ordenador para responder.").foregroundStyle(.secondary)
            } else if question.kind == "approve" {
                if let details = question.details, details != "{}" {
                    DisclosureGroup("Detalles", isExpanded: $detailsExpanded) {
                        ScrollView { Text(verbatim: details).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                            .frame(maxHeight: 180)
                    }
                }
                HStack {
                    Button("Permitir una vez") { answer(Answer(id: question.id, allow: true)) }
                    Button("Rechazar", role: .destructive) { answer(Answer(id: question.id, allow: false)) }
                }
                .buttonStyle(.bordered)
            } else {
                ForEach(Array(question.options.enumerated()), id: \.offset) { _, option in
                    Button { answer(Answer(id: question.id, text: option)) } label: { Text(verbatim: option) }
                        .buttonStyle(.bordered)
                }
                TextField("Tu respuesta", text: $draft, axis: .vertical).textFieldStyle(.roundedBorder)
                Button("Responder") { answer(Answer(id: question.id, text: draft)) }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        .disabled(busy)
    }
}
