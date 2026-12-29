import Observation
import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

// MARK: - What the computer sends of a conversation

struct ChatFile: Decodable, Hashable, Sendable {
    let name: String
    let size: Int
    let mime: String
}

struct TurnWork: Decodable, Hashable, Sendable {
    let steps: [String]
    let ms: Double
}

struct AgentMessage: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let from: String
    let kind: String
    let text: String
    let at: Double
    let queued: Bool
    let quiet: Bool
    let files: [ChatFile]
    let work: TurnWork?
}

struct AgentPage: Decodable, Sendable {
    struct Turn: Decodable, Sendable {
        let steps: [String]
        let since: Double
    }

    let threads: [BotThread]
    let messages: [AgentMessage]
    let requests: [BotRequest]
    let running: Bool
    let more: Bool
    let turn: Turn?
}

/// One thing an agent did, as a name and a detail.
struct WorkStep: Hashable {
    let name: String
    let detail: String

    init(_ line: String) {
        if let split = line.range(of: ": "), line.distance(from: line.startIndex, to: split.lowerBound) <= 44 {
            name = String(line[..<split.lowerBound])
            detail = String(line[split.upperBound...])
        } else {
            name = line
            detail = ""
        }
    }

    var symbol: String {
        let key = name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { key.contains($0) } }
        if has("web", "fetch", "browser", "navega", "http") { return "globe" }
        if has("grep", "glob", "search", "find", "busca") { return "magnifyingglass" }
        if has("edit", "write", "patch", "file_change", "escrib") { return "pencil" }
        if has("read", "view", "lee", "list") { return "doc.text" }
        if has("bash", "shell", "command", "exec", "terminal", "powershell") { return "terminal" }
        if has("memor", "remember") { return "brain" }
        if has("agent", "task", "delegat", "team") { return "person.2" }
        if has("todo", "plan") { return "checklist" }
        if has("image", "screen") { return "photo" }
        return "wrench.and.screwdriver"
    }
}

private struct ChatRequest: Encodable, Sendable {
    let agent: String
    let thread: String
    let limit: Int
}

struct ThreadRequest: Encodable, Sendable {
    let agent: String
    let thread: String
    let op: String
    var title: String?
    var message: String?
}

private struct BranchReply: Decodable, Sendable { let thread: String }

struct UploadRequest: Encodable, Sendable {
    let owner: String
    let id: String
    let name: String
    let data: String
}

struct FileRequest: Encodable, Sendable {
    let owner: String
    let id: String
    var thread = ""
    let message: String
    let index: Int
}

struct FileReply: Decodable, Sendable { let data: String }

/// A file chosen on the phone, before it is sent.
struct Draft: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
    let thumbnail: UIImage?
    static let limit = 4 * 1024 * 1024

    init(name: String, data: Data) throws {
        guard data.count <= Self.limit else { throw ConnectionError.server("«\(name)» pesa más de 4 MB.", status: 413) }
        self.name = name
        self.data = data
        thumbnail = UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 160, height: 160))
    }

    /// A photo, small enough to travel fast and big enough to read.
    static func photo(_ photo: UIImage) -> Draft? {
        let scale = min(1, 2_000 / max(photo.size.width, photo.size.height, 1))
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.84) else { return nil }
        return try? Draft(name: "foto-\(Int(Date().timeIntervalSince1970)).jpg", data: data)
    }

    @MainActor
    func upload(owner: String, id: String, with client: MobileClient) async throws -> SentFile {
        try await client.request("bot_upload", body: UploadRequest(owner: owner, id: id, name: name, data: data.base64EncodedString()), within: .seconds(60))
    }
}

// MARK: - One conversation

@MainActor
@Observable
final class AgentChatModel {
    struct Outgoing: Identifiable {
        let id = UUID()
        let text: String
        let files: Int
        var failed = false
    }

    let hub: MachineHub
    let agent: String
    private(set) var thread: String
    private(set) var page: AgentPage?
    private(set) var outgoing: [Outgoing] = []
    var problem: String?
    private var limit = 40
    @ObservationIgnored private var parsed: [String: [MarkdownBlock]] = [:]

    init(hub: MachineHub, agent: String, thread: String) {
        self.hub = hub
        self.agent = agent
        self.thread = thread
    }

    var bot: Bot? { hub.bot(agent) }
    var name: String { bot?.name ?? "Agente" }
    var isNew: Bool { thread == "new" }
    var running: Bool { page?.running == true }
    var title: String? { thread.isEmpty ? nil : isNew ? "Conversación nueva" : page?.threads.first { $0.id == thread }?.title }

    func blocks(_ message: AgentMessage) -> [MarkdownBlock] {
        if let known = parsed[message.id] { return known }
        let blocks = Markdown.parse(message.text)
        parsed[message.id] = blocks
        return blocks
    }

    func follow() async {
        while !Task.isCancelled {
            let seen = hub.tick
            await refresh()
            var waited = 0
            // changes arrive through the hub; the slow refresh is only a safety net
            while hub.tick == seen, waited < 150, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                waited += 1
            }
        }
    }

    func refresh() async {
        guard !isNew else { return }
        let target = thread
        do {
            let next: AgentPage = try await hub.client.request("chat", body: ChatRequest(agent: agent, thread: target, limit: limit))
            guard !Task.isCancelled, target == thread else { return }
            if page?.running == true, !next.running { KeySounds.shared.agentDone() }
            page = next
            problem = nil
            if next.threads.first(where: { $0.id == target })?.unread == true {
                try? await hub.act("bot_thread", ThreadRequest(agent: agent, thread: target, op: "read"))
            }
        } catch {
            if !Task.isCancelled, target == thread { problem = readableError(error) }
        }
    }

    func loadMore() async {
        limit = min(400, limit + 60)
        await refresh()
    }

    func select(_ next: String) {
        guard next != thread else { return }
        thread = next
        page = nil
        limit = 40
        problem = nil
        Task { await refresh() }
    }

    @discardableResult
    func send(_ text: String, files: [Draft] = [], mode: String = "soft") async -> Bool {
        let message = Outgoing(text: text, files: files.count)
        outgoing.append(message)
        problem = nil
        do {
            var sent: [SentFile] = []
            for file in files { sent.append(try await file.upload(owner: "agent", id: agent, with: hub.client)) }
            let request = SendRequest(agent: agent, thread: thread, requestId: message.id, text: text, files: sent, mode: mode)
            let reply: SendReply
            do {
                reply = try await hub.client.request("send", body: request)
            } catch let error as ConnectionError where error.isLostConnection {
                // the same id again: the computer ignores it when the first one did arrive
                reply = try await hub.client.request("send", body: request)
            }
            if isNew { thread = reply.thread }
            await refresh()
            outgoing.removeAll { $0.id == message.id }
            return true
        } catch {
            problem = readableError(error)
            outgoing.removeAll { $0.id == message.id }
            return false
        }
    }

    /// Sends a question and waits for its answer (the spoken conversation).
    func ask(_ text: String) async -> String? {
        let before = Set(page?.messages.map(\.id) ?? [])
        guard await send(text) else { return nil }
        while !Task.isCancelled {
            if let page, !page.running, page.requests.isEmpty,
               let answer = page.messages.last(where: { ["out", "error"].contains($0.kind) && !before.contains($0.id) }) { return answer.text }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    func stop() { act("stop", ThreadRequest(agent: agent, thread: thread, op: "stop")) }
    func manage(_ op: String, title: String? = nil, message: String? = nil) {
        act("bot_thread", ThreadRequest(agent: agent, thread: thread, op: op, title: title, message: message))
        if ["archive", "delete"].contains(op) { select("") }
    }

    func branch(from message: String) {
        Task {
            do {
                let reply: BranchReply = try await hub.client.request("bot_thread", body: ThreadRequest(agent: agent, thread: thread, op: "branch", message: message))
                select(reply.thread)
            } catch { problem = readableError(error) }
        }
    }

    private func act(_ action: String, _ body: any Encodable & Sendable) {
        Task {
            do {
                try await hub.act(action, body)
                await refresh()
            } catch { problem = readableError(error) }
        }
    }
}

struct AgentChatScreen: View {
    @State private var chat: AgentChatModel
    @State private var speaking = false
    @State private var renaming = false
    @State private var deleting = false
    @State private var newTitle = ""
    @State private var picksModel = false
    @Environment(\.scenePhase) private var phase

    init(hub: MachineHub, agent: String, thread: String) {
        _chat = State(initialValue: AgentChatModel(hub: hub, agent: agent, thread: thread))
    }

    private var place: Place { .chat(machine: chat.hub.id, agent: chat.agent, thread: chat.thread) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) { conversation }
                .padding(.horizontal, 18).padding(.vertical, 14)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let problem = chat.problem { ProblemLabel(problem) }
                AgentComposer(name: chat.name, running: chat.running, onStop: chat.stop, onVoice: { speaking = true }) { text, files, mode in
                    await chat.send(text, files: files, mode: mode)
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 8).padding(.top, 14)
            .background(LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .center).ignoresSafeArea())
        }
        .background(Backdrop())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { header; options }
        .task(id: phase == .active) { if phase == .active { await chat.follow() } }
        .onAppear { AppModel.shared.viewing = place }
        .onChange(of: chat.thread) { AppModel.shared.viewing = place }
        .onDisappear { if AppModel.shared.viewing == place { AppModel.shared.viewing = nil } }
        .fullScreenCover(isPresented: $speaking) { LiveVoiceScreen(chat: chat) }
        .sheet(isPresented: $picksModel) { ModelPicker(hub: chat.hub, agent: chat.agent) }
        .alert("Renombrar conversación", isPresented: $renaming) {
            TextField("Título", text: $newTitle)
            Button("Guardar") { chat.manage("rename", title: newTitle) }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("¿Eliminar esta conversación?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) { chat.manage("delete") }
        } message: { Text("También se elimina en la computadora.") }
    }

    @ToolbarContentBuilder
    private var header: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            NavigationLink(value: Place.agent(machine: chat.hub.id, id: chat.agent)) {
                HStack(spacing: 10) {
                    AgentPicture(hub: chat.hub, agent: chat.agent, size: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(chat.name).font(.headline).lineLimit(1)
                        Text(chat.title ?? (chat.hub.isOnline ? chat.bot?.statusLabel ?? "" : chat.hub.linkLabel)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: 230, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
    }

    @ToolbarContentBuilder
    private var options: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Conversación nueva", systemImage: "square.and.pencil") { chat.select("new") }
                Button("Modelo", systemImage: "cpu") { picksModel = true }
                if let threads = chat.page?.threads.filter({ !$0.archived }), !threads.isEmpty || !chat.thread.isEmpty {
                    Section("Conversaciones") {
                        Button("Principal", systemImage: chat.thread.isEmpty ? "checkmark" : "bubble.left") { chat.select("") }
                        ForEach(threads.sorted { $0.updatedAt > $1.updatedAt }.prefix(12)) { thread in
                            Button(thread.title, systemImage: thread.id == chat.thread ? "checkmark" : thread.unread ? "circle.fill" : "bubble.left") { chat.select(thread.id) }
                        }
                    }
                }
                Section {
                    if chat.thread.isEmpty {
                        Button("Empezar de cero aquí", systemImage: "arrow.counterclockwise") { chat.manage("fresh") }
                    } else if !chat.isNew {
                        Button("Renombrar", systemImage: "pencil") { newTitle = chat.title ?? ""; renaming = true }
                        Button("Archivar", systemImage: "archivebox") { chat.manage("archive") }
                        Button("Eliminar", systemImage: "trash", role: .destructive) { deleting = true }
                    }
                }
            } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("Opciones")
        }
    }

    @ViewBuilder
    private var conversation: some View {
        if let page = chat.page {
            if page.more {
                Button("Ver mensajes anteriores") { Task { await chat.loadMore() } }.buttonStyle(PillButtonStyle()).frame(maxWidth: .infinity)
            }
            if page.messages.isEmpty, chat.outgoing.isEmpty { greeting }
            ForEach(page.messages.filter { !$0.queued }) { message in row(message) }
            if page.running {
                WorkRow(steps: page.turn?.steps ?? [], since: page.turn?.since, ms: nil)
            }
            ForEach(page.requests) { RequestCard(hub: chat.hub, request: $0) }
            ForEach(page.messages.filter(\.queued)) { message in row(message) }
        } else if chat.isNew {
            if chat.outgoing.isEmpty { greeting }
        } else if chat.problem == nil {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
        }
        ForEach(chat.outgoing) { message in
            UserMessage(text: message.text.isEmpty ? "\(message.files) archivos" : message.text, caption: message.files > 0 ? "Subiendo…" : "Enviando…").opacity(0.6)
        }
    }

    private var greeting: some View {
        VStack(spacing: 14) {
            AgentPicture(hub: chat.hub, agent: chat.agent, size: 96)
            Text("Hola, soy \(chat.name)").font(.title2.bold())
            if let role = chat.bot?.role, !role.isEmpty { Text(role).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    @ViewBuilder
    private func row(_ message: AgentMessage) -> some View {
        switch message.kind {
        case "in" where message.from == "user":
            VStack(alignment: .trailing, spacing: 8) {
                FileStrip(hub: chat.hub, owner: "agent", id: chat.agent, thread: chat.thread, message: message.id, files: message.files)
                UserMessage(text: message.text, caption: message.queued ? "En cola" : When.long(message.at))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .contextMenu {
                Button("Copiar", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text }
                if message.queued { Button("Quitar de la cola", systemImage: "xmark", role: .destructive) { chat.manage("unqueue", message: message.id) } }
            }
        case "out" where !message.quiet:
            VStack(alignment: .leading, spacing: 14) {
                if let work = message.work { WorkRow(steps: work.steps, since: nil, ms: work.ms) }
                MarkdownView(blocks: chat.blocks(message)).textSelection(.enabled)
                FileStrip(hub: chat.hub, owner: "agent", id: chat.agent, thread: chat.thread, message: message.id, files: message.files)
                ReplyActions(text: message.text, at: message.at) { chat.branch(from: message.id) }
            }
        case "error":
            ProblemLabel(message.text)
        case "in", "sent":
            Note(symbol: "arrow.left.arrow.right", text: message.kind == "in" ? "Mensaje de \(chat.hub.bot(message.from)?.name ?? "Maquina")" : "Escribió a un compañero", detail: message.text)
        default:
            if !message.text.isEmpty, !message.quiet { Note(symbol: "info.circle", text: message.text, detail: nil) }
        }
    }
}

// MARK: - Pieces of a conversation

struct UserMessage: View {
    let text: String
    let caption: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if !text.isEmpty {
                Text(verbatim: text).font(ChatStyle.body).textSelection(.enabled)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            Text(caption).font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 44)
    }
}

private struct Note: View {
    let symbol: String
    let text: String
    let detail: String?
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy) { open.toggle() } } label: {
                Label(text, systemImage: symbol).font(.footnote).foregroundStyle(.secondary).lineLimit(open ? nil : 2).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            if open, let detail { Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary).padding(12).glass(14) }
        }
    }
}

private struct ReplyActions: View {
    let text: String
    let at: Double
    let branch: () -> Void
    @State private var copied = false

    var body: some View {
        HStack(spacing: 22) {
            Button {
                UIPasteboard.general.string = text
                copied = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
            } label: { Image(systemName: copied ? "checkmark" : "square.on.square") }
            .accessibilityLabel("Copiar respuesta")
            ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Compartir")
            Button(action: branch) { Image(systemName: "arrow.triangle.branch") }.accessibilityLabel("Continuar aparte desde aquí")
            Text(When.long(at)).font(.caption).foregroundStyle(.tertiary)
        }
        .font(.system(size: 15))
        .foregroundStyle(.secondary)
        .buttonStyle(.plain)
    }
}

/// «Trabajó 18 s · 3 herramientas», and what each one did when opened.
struct WorkRow: View {
    let steps: [String]
    let since: Double?
    let ms: Double?
    @State private var open = false
    @State private var all = false

    private var count: String { steps.count == 1 ? "1 herramienta" : "\(steps.count) herramientas" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.snappy) { open.toggle() }
            } label: {
                HStack(spacing: 7) {
                    if let since {
                        ProgressView().controlSize(.small)
                        TimelineView(.periodic(from: .now, by: 1)) { now in
                            Text("Trabajando \(When.duration(now.date.timeIntervalSince1970 * 1000 - since))" + (steps.isEmpty ? "" : " · \(count)"))
                        }
                    } else {
                        Text("Trabajó \(When.duration(ms ?? 0)) · \(count)")
                    }
                    if !steps.isEmpty { Image(systemName: "chevron.down").font(.caption2.bold()).rotationEffect(.degrees(open ? 180 : 0)) }
                }
                .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(steps.isEmpty)
            if open {
                tree
            } else if since != nil, let last = steps.last {
                pill(WorkStep(last), done: false).transition(.opacity)
            }
        }
    }

    private var tree: some View {
        let shown = all ? steps : Array(steps.suffix(12))
        return VStack(alignment: .leading, spacing: 7) {
            if shown.count < steps.count {
                Button("Ver las \(steps.count)") { withAnimation(.snappy) { all = true } }.font(.footnote.weight(.medium)).buttonStyle(.plain).foregroundStyle(Theme.accent).padding(.leading, 26)
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { index, step in
                HStack(spacing: 8) {
                    VStack(spacing: 0) {
                        Rectangle().fill(index == 0 ? .clear : Theme.tool.opacity(0.6)).frame(width: 1.5)
                        Circle().fill(Theme.tool).frame(width: 7, height: 7)
                        Rectangle().fill(index == shown.count - 1 ? .clear : Theme.tool.opacity(0.6)).frame(width: 1.5)
                    }
                    .frame(width: 14)
                    pill(WorkStep(step), done: since == nil || index < shown.count - 1)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func pill(_ step: WorkStep, done: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: step.symbol).font(.footnote).foregroundStyle(Theme.good).frame(width: 18)
            Text(step.name).font(.subheadline.weight(.semibold)).lineLimit(1).layoutPriority(1)
            if !step.detail.isEmpty { Text(step.detail).font(.footnote.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: 0)
            if done { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Theme.good.opacity(0.8)) }
        }
        .padding(.horizontal, 13).frame(minHeight: 38)
        .glass(19, tint: Theme.tool.opacity(0.22))
    }
}

/// The files of a message: pictures shown, the rest to open.
struct FileStrip: View {
    let hub: MachineHub
    let owner: String
    let id: String
    var thread = ""
    let message: String
    let files: [ChatFile]

    var body: some View {
        if !files.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(files.enumerated()), id: \.offset) { index, file in
                        FileTile(hub: hub, file: file, request: FileRequest(owner: owner, id: id, thread: thread, message: message, index: index))
                    }
                }
            }
            .scrollClipDisabled()
        }
    }
}

private struct FileTile: View {
    let hub: MachineHub
    let file: ChatFile
    let request: FileRequest
    @State private var image: UIImage?
    @State private var preview: URL?
    @State private var loading = false
    @State private var problem: String?

    private var isPicture: Bool { file.mime.hasPrefix("image/") && file.mime != "image/svg+xml" }

    var body: some View {
        Button { Task { await open() } } label: {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 190, height: 150).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                HStack(spacing: 10) {
                    if loading { ProgressView() } else { Image(systemName: isPicture ? "photo" : "doc.fill").foregroundStyle(Theme.accent) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.name).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(problem ?? ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)).font(.caption).foregroundStyle(problem == nil ? .secondary : Theme.warn)
                    }
                }
                .padding(.horizontal, 14).frame(maxWidth: 240, minHeight: 54).glass(18)
            }
        }
        .buttonStyle(.plain)
        .quickLookPreview($preview)
        .task { if isPicture, file.size < 3_000_000, let data = try? await load() { image = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 760, height: 600)) } }
    }

    private func load() async throws -> Data {
        let reply: FileReply = try await hub.client.request("bot_file", body: request, within: .seconds(60))
        guard let data = Data(base64Encoded: reply.data) else { throw ConnectionError.invalidReply }
        return data
    }

    private func open() async {
        loading = true
        defer { loading = false }
        do {
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appending(path: file.name.replacingOccurrences(of: "/", with: "-"))
            try await load().write(to: target, options: .completeFileProtection)
            preview = target
        } catch { problem = readableError(error) }
    }
}

// MARK: - Writing

/// The glass capsule at the bottom of every conversation.
struct AgentComposer: View {
    let name: String
    var running = false
    var onStop: () -> Void = {}
    var onVoice: (() -> Void)?
    /// Text, files and how to deliver it while the agent works; true when it was sent
    let send: @MainActor (String, [Draft], String) async -> Bool
    @StateObject private var dictation = Dictation()
    @State private var draft = ""
    @State private var files: [Draft] = []
    @State private var picksPhotos = false
    @State private var picksFiles = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var ready: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.warn).padding(.horizontal, 12) }
            if !files.isEmpty { attachments }
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button("Fotos", systemImage: "photo.on.rectangle") { picksPhotos = true }
                    Button("Archivos", systemImage: "folder") { picksFiles = true }
                    if UIPasteboard.general.hasImages {
                        Button("Pegar imagen", systemImage: "doc.on.clipboard") { if let image = UIPasteboard.general.image, let file = Draft.photo(image) { files.append(file) } }
                    }
                } label: { RoundIcon(symbol: "plus") }
                .accessibilityLabel("Adjuntar")
                TextField(dictation.listening ? "Te escucho…" : "Escribe a \(name)", text: $draft, axis: .vertical)
                    .font(ChatStyle.body).lineLimit(1...7).focused($focused).padding(.vertical, 10)
                trailing
            }
        }
        .padding(7)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .glass(28)
        .photosPicker(isPresented: $picksPhotos, selection: $photos, maxSelectionCount: 6, matching: .images)
        .fileImporter(isPresented: $picksFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in add(result) }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data), let file = Draft.photo(image) { files.append(file) }
                }
            }
        }
        .onChange(of: dictation.transcript) { _, text in if dictation.listening { draft = dictation.prefix + text } }
        .onDisappear { if dictation.listening { dictation.stop() } }
    }

    private var attachments: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(files) { file in
                    Group {
                        if let image = file.thumbnail {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            VStack(spacing: 4) { Image(systemName: "doc.fill"); Text(file.name).font(.caption2).lineLimit(1) }.padding(6)
                        }
                    }
                    .frame(width: 66, height: 66).glass(16).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Button { files.removeAll { $0.id == file.id } } label: { Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.7)).padding(4) }
                            .buttonStyle(.plain).accessibilityLabel("Quitar \(file.name)")
                    }
                }
            }
            .padding(4)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if ready {
            Menu {
                if running, files.isEmpty {
                    Button("Interrumpir y enviar", systemImage: "bolt.fill") { submit("now") }
                    Button("Poner en cola", systemImage: "clock") { submit("queue") }
                }
            } label: { RoundIcon(symbol: "arrow.up", tint: Theme.action) } primaryAction: { submit("soft") }
            .accessibilityLabel("Enviar")
        } else if running, !dictation.listening {
            Button(action: onStop) { RoundIcon(symbol: "stop.fill") }.buttonStyle(.plain).accessibilityLabel("Parar")
        } else {
            Button {
                if dictation.listening { dictation.stop() } else { dictation.start(after: draft) }
            } label: { RoundIcon(symbol: dictation.listening ? "waveform" : "mic.fill", tint: dictation.listening ? Theme.action : Theme.glassStrong) }
                .buttonStyle(.plain).accessibilityLabel(dictation.listening ? "Dejar de dictar" : "Dictar")
            if let onVoice, !dictation.listening {
                Button(action: onVoice) { RoundIcon(symbol: "waveform", tint: Theme.action) }.buttonStyle(.plain).accessibilityLabel("Conversar en voz alta")
            }
        }
    }

    private func submit(_ mode: String) {
        if dictation.listening { dictation.stop() }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines), sending = files
        draft = ""
        files = []
        problem = nil
        Haptics.tap()
        Task {
            // what could not be sent comes back to try again
            if !(await send(text, sending, mode)) {
                if draft.isEmpty { draft = text }
                files = sending + files
            }
        }
    }

    private func add(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else { return }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { files.append(try Draft(name: url.lastPathComponent, data: Data(contentsOf: url))) } catch { problem = readableError(error) }
        }
    }
}

// MARK: - Groups

private struct GroupRequest: Encodable, Sendable { let id: String }

private struct GroupPage: Decodable, Sendable {
    struct Message: Decodable, Identifiable, Sendable {
        let id: String
        let from: String
        let kind: String
        let text: String
        let at: Double
        let files: [ChatFile]
    }

    let messages: [Message]
    let working: [String]
    let members: [String]
}

private struct GroupMessage: Encodable, Sendable {
    let id: String
    let requestId: UUID
    let text: String
    let files: [SentFile]
}

struct GroupChatScreen: View {
    let hub: MachineHub
    let group: String
    @State private var page: GroupPage?
    @State private var problem: String?
    @Environment(\.scenePhase) private var phase

    private var info: BotGroup? { hub.board?.groups.first { $0.id == group } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if let page {
                    if page.messages.isEmpty {
                        ContentUnavailableView("Empieza la conversación", systemImage: "person.3", description: Text("Escribe a todos, o a uno con @nombre."))
                    }
                    ForEach(page.messages) { row($0) }
                    ForEach(page.working, id: \.self) { agent in
                        HStack(spacing: 10) {
                            AgentPicture(hub: hub, agent: agent, size: 28)
                            ProgressView().controlSize(.small)
                            Text("\(hub.bot(agent)?.name ?? "Un agente") está trabajando").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    ForEach((hub.board?.requests ?? []).filter { page.members.contains($0.agent) }) { RequestCard(hub: hub, request: $0, showsAgent: true) }
                } else if problem == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let problem { ProblemLabel(problem) }
                AgentComposer(name: info?.name ?? "el grupo") { text, files, _ in await send(text, files) }
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
        }
        .background(Backdrop())
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 10) {
                    if let info { GroupPicture(hub: hub, members: info.members, size: 34) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(info?.name ?? "Grupo").font(.headline).lineLimit(1)
                        Text("\(info?.members.count ?? 0) agentes").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task(id: phase == .active) {
            while phase == .active, !Task.isCancelled {
                let seen = hub.tick
                await refresh()
                var waited = 0
                while hub.tick == seen, waited < 150, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)); waited += 1 }
            }
        }
        .onAppear { AppModel.shared.viewing = .group(machine: hub.id, id: group) }
        .onDisappear { AppModel.shared.viewing = nil }
    }

    @ViewBuilder
    private func row(_ message: GroupPage.Message) -> some View {
        if message.from == "user" {
            VStack(alignment: .trailing, spacing: 8) {
                FileStrip(hub: hub, owner: "group", id: group, message: message.id, files: message.files)
                UserMessage(text: message.text, caption: When.long(message.at))
            }
        } else if message.kind == "message" {
            HStack(alignment: .top, spacing: 12) {
                AgentPicture(hub: hub, agent: message.from, size: 32)
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(hub.bot(message.from)?.name ?? "Maquina").font(.subheadline.weight(.semibold)); Text(When.short(message.at)).font(.caption).foregroundStyle(.tertiary) }
                    MarkdownView(blocks: Markdown.parse(message.text)).textSelection(.enabled)
                    FileStrip(hub: hub, owner: "group", id: group, message: message.id, files: message.files)
                }
            }
        } else {
            Text(message.text).font(.footnote).foregroundStyle(message.kind == "error" ? Theme.warn : .secondary).frame(maxWidth: .infinity)
        }
    }

    private func refresh() async {
        do {
            page = try await hub.client.request("group", body: GroupRequest(id: group))
            problem = nil
        } catch { if !Task.isCancelled { problem = readableError(error) } }
    }

    private func send(_ text: String, _ files: [Draft]) async -> Bool {
        do {
            var sent: [SentFile] = []
            for file in files { sent.append(try await file.upload(owner: "group", id: group, with: hub.client)) }
            try await hub.act("group_send", GroupMessage(id: group, requestId: UUID(), text: text, files: sent))
            await refresh()
            return true
        } catch {
            problem = readableError(error)
            return false
        }
    }
}
