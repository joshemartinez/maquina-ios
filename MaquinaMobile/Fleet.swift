import IrohLib
import Observation
import SwiftUI
import UIKit

// MARK: - What a computer tells about its agents

struct Bot: Decodable, Identifiable, Hashable, Sendable {
    struct Last: Decodable, Hashable, Sendable {
        let text: String
        let from: String
        let at: Double
    }

    let id: String
    let name: String
    let role: String
    let status: String
    let waiting: Int
    let queued: Int
    let running: [String]
    let paused: Bool
    let picture: String?
    let engine: String
    let model: String
    let last: Last?

    var isWorking: Bool { status == "working" || !running.isEmpty }

    var statusLabel: String {
        if waiting > 0 { return "Te necesita" }
        if paused { return "En pausa" }
        return isWorking ? "Trabajando" : "Disponible"
    }

    var statusColor: Color {
        if waiting > 0 { return Theme.warn }
        if paused { return .secondary }
        return isWorking ? Theme.accent : Theme.good
    }
}

struct BotThread: Decodable, Identifiable, Hashable, Sendable {
    let agent: String
    let id: String
    let title: String
    let status: String
    let archived: Bool
    let updatedAt: Double
    let unread: Bool
}

struct BotGroup: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let purpose: String
    let members: [String]
    let at: Double
    let unread: Bool
}

/// Something an agent waits for: a permission or an answer.
struct BotRequest: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let agent: String
    let thread: String
    let kind: String
    let question: String
    let options: [String]
    let tool: String?
    let details: String?
    let desktopOnly: Bool
    let always: Bool
}

struct Board: Decodable, Sendable {
    let bots: [Bot]
    let threads: [BotThread]
    let groups: [BotGroup]
    let requests: [BotRequest]
}

struct News: Decodable, Sendable {
    let kind: String
    let agent: String
    let thread: String
    let text: String
}

struct Pulse: Decodable, Sendable {
    let session: String
    let version: UInt64
    let news: [News]
}

struct PulseRequest: Encodable, Sendable {
    let session: String?
    let since: UInt64
    let wait: Bool
}

struct AnswerRequest: Encodable, Sendable {
    let id: String
    var allow: Bool?
    var always: Bool?
    var text: String?
}

struct AgentRequest: Encodable, Sendable { let agent: String }

struct SendRequest: Encodable, Sendable {
    let agent: String
    let thread: String
    let requestId: UUID
    let text: String
    var files: [SentFile] = []
    var mode = "queue"
}

struct SendReply: Decodable, Sendable { let thread: String }

/// A file already stored on the computer, as the upload returned it.
struct SentFile: Codable, Hashable, Sendable {
    let name: String
    let path: String
    let size: Int
    let mime: String
}

private struct PictureReply: Decodable, Sendable { let data: String }

struct PairRequest: Encodable, Sendable { let name: String }
struct PairReply: Decodable, Sendable { let token: String }
struct Acknowledgement: Decodable, Sendable { let ok: Bool }
struct EmptyRequest: Encodable, Sendable {}

func readableError(_ error: Error) -> String { error.localizedDescription }

// MARK: - One computer, followed live

@MainActor
@Observable
final class MachineHub: Identifiable {
    enum Link: Equatable {
        case connecting, online, offline(String), revoked
    }

    let id: String
    let client: MobileClient
    var name: String
    private(set) var link = Link.connecting
    private(set) var board: Board?
    private(set) var path: LinkPath?
    /// Grows with every change on the computer; open screens refresh when it does.
    private(set) var tick = 0
    private(set) var pictures: [String: UIImage] = [:]
    @ObservationIgnored private var fetching: Set<String> = []
    @ObservationIgnored private var follower: Task<Void, Never>?
    @ObservationIgnored private var caughtUp = false

    init(machine: Machine, client: MobileClient? = nil) {
        id = machine.id
        name = machine.name
        self.client = client ?? MobileClient(machine.credential)
    }

    var bots: [Bot] { board?.bots ?? [] }
    func bot(_ id: String) -> Bot? { bots.first { $0.id == id } }
    var isOnline: Bool { link == .online }

    var linkLabel: String {
        switch link {
        case .connecting: "Conectando…"
        case .online: path.map { $0.isDirect ? "En línea · directa" : "En línea" } ?? "En línea"
        case .offline: "Sin conexión"
        case .revoked: "Desvinculada"
        }
    }

    var linkColor: Color {
        switch link {
        case .connecting: Theme.warn
        case .online: Theme.good
        case .offline, .revoked: Theme.bad
        }
    }

    func start() {
        guard follower == nil else { return }
        caughtUp = false
        follower = Task { [weak self] in await self?.follow() }
    }

    func stop() {
        follower?.cancel()
        follower = nil
        let client = client
        Task { await client.reconnect() }
    }

    private func follow() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                try await refresh()
                let mark = Seen.read(id)
                let pulse: Pulse = try await client.request("pulse", body: PulseRequest(session: mark?.session, since: mark?.version ?? 0, wait: caughtUp))
                guard !Task.isCancelled else { return }
                if link != .online { link = .online }
                let changed = pulse.session != mark?.session || pulse.version != mark?.version
                Seen.save(Seen(session: pulse.session, version: pulse.version), id)
                // what happened while the app was closed is already on screen
                if caughtUp { Notices.shared.announce(pulse.news, from: self) }
                if changed || !caughtUp { tick += 1 }
                caughtUp = true
                failures = 0
                let path = await client.path()
                if path?.isDirect != self.path?.isDirect || self.path == nil { self.path = path }
                // a busy agent changes many times a second
                try? await Task.sleep(for: .milliseconds(changed ? 250 : 20))
            } catch ConnectionError.unauthorized {
                link = .revoked
                return
            } catch {
                guard !Task.isCancelled else { return }
                failures += 1
                if failures > 1 || board == nil { link = .offline(readableError(error)) }
                await client.reconnect()
                try? await Task.sleep(for: .seconds(min(12, failures * 2)))
            }
        }
    }

    func refresh() async throws {
        let next: Board = try await client.request("bots")
        guard !Task.isCancelled else { return }
        let known = Set(board?.requests.map(\.id) ?? next.requests.map(\.id))
        board = next
        for request in next.requests where !known.contains(request.id) { Notices.shared.ask(request, from: self) }
        Notices.shared.clearAnswered(open: next.requests, machine: id)
        for bot in next.bots { fetchPicture(of: bot) }
    }

    private func fetchPicture(of bot: Bot) {
        guard let key = bot.picture, pictures[key] == nil, !fetching.contains(key) else { return }
        fetching.insert(key)
        Task { [client] in
            let reply: PictureReply? = try? await client.request("bot_picture", body: AgentRequest(agent: bot.id))
            fetching.remove(key)
            if let reply, let data = Data(base64Encoded: reply.data), let image = UIImage(data: data) { pictures[key] = image }
        }
    }

    func picture(of agent: String) -> UIImage? { bot(agent)?.picture.flatMap { pictures[$0] } }

    func answer(_ answer: AnswerRequest) async throws {
        let _: Acknowledgement = try await client.request("answer", body: answer)
        try? await refresh()
        tick += 1
    }

    /// Runs an action and shows its effect at once.
    func act(_ action: String, _ body: any Encodable & Sendable) async throws {
        let _: Acknowledgement = try await client.request(action, body: body)
        try? await refresh()
        tick += 1
    }
}

/// How far this iPhone has followed the news of a computer.
struct Seen: Codable {
    let session: String
    let version: UInt64

    static func read(_ machine: String) -> Seen? {
        UserDefaults.standard.data(forKey: "seen.\(machine)").flatMap { try? JSONDecoder().decode(Seen.self, from: $0) }
    }

    static func save(_ seen: Seen, _ machine: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(seen), forKey: "seen.\(machine)")
    }
}

// MARK: - The app

enum Place: Hashable {
    case chat(machine: String, agent: String, thread: String)
    case group(machine: String, id: String)
    case agent(machine: String, id: String)
}

enum AppTab: String { case code, agents, routines, settings }

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var machines: [Machine]
    private(set) var hubs: [MachineHub] = []
    var tab = AppTab.agents
    var path: [Place] = []
    /// What is on screen: no notice is needed for it.
    var viewing: Place?
    /// A pairing link that opened the app
    var incoming: String?
    /// Coding agents of the terminal that wait for the user
    var codeAttention = 0
    var isDemo = false
    @ObservationIgnored private var pending: (code: String, way: ConnectionWay, client: MobileClient)?
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var pausing: Task<Void, Never>?

    private init() {
        #if DEBUG
        if let demo = Demo.requested {
            machines = Demo.machines
            isDemo = true
            hubs = machines.map { MachineHub(machine: $0, client: MobileClient(credential: $0.credential, transport: DemoWire())) }
            demo.prepare(self)
            return
        }
        #endif
        Vault.startFreshIfNewInstallation()
        machines = Vault.read()
        rebuild()
    }

    func hub(_ id: String) -> MachineHub? { hubs.first { $0.id == id } }

    var requests: [(hub: MachineHub, request: BotRequest)] {
        hubs.flatMap { hub in (hub.board?.requests ?? []).map { (hub, $0) } }
    }

    private func rebuild() {
        let active = machines.filter(\.enabled)
        for hub in hubs where !active.contains(where: { $0.credential == hub.client.credential }) { hub.stop() }
        hubs = active.map { machine in
            let hub = hubs.first { $0.client.credential == machine.credential } ?? MachineHub(machine: machine)
            hub.name = machine.name
            return hub
        }
        hubs.forEach { $0.start() }
    }

    private func save(_ next: [Machine]) throws {
        if !isDemo { try Vault.save(next) }
        machines = next
        rebuild()
    }

    // MARK: Pairing

    func pair(_ invite: PairingCode, way: ConnectionWay) async throws {
        guard invite.computer.offers(way) else {
            throw way == .privateNetwork ? ConnectionError.noPrivateNetwork : ConnectionError.unreachable
        }
        let initial: MobileClient
        if let pending, pending.code == invite.code, pending.way == way {
            // the same try again: the computer may have accepted this key already
            initial = pending.client
        } else {
            initial = MobileClient(Credential(computer: invite.computer, token: invite.code, identity: SecretKey.generate().toBytes(), way: way))
            pending = (invite.code, way, initial)
        }
        let reply: PairReply = try await initial.request("pair", body: PairRequest(name: UIDevice.current.name))
        guard PairingCode.isToken(reply.token) else { throw ConnectionError.invalidReply }
        await initial.reconnect()
        let machine = Machine(credential: initial.paired(with: reply.token).credential, name: invite.name)
        try save(machines.filter { $0.id != machine.id } + [machine])
        pending = nil
    }

    func update(_ id: String, _ change: (inout Machine) -> Void) throws {
        var next = machines
        guard let index = next.firstIndex(where: { $0.id == id }) else { return }
        change(&next[index])
        try save(next)
    }

    func remove(_ id: String) async throws {
        if let machine = machines.first(where: { $0.id == id }) {
            let client = hub(id)?.client ?? MobileClient(machine.credential)
            // an unreachable computer keeps the device until it is removed there; its key is gone from here anyway
            let _: Acknowledgement? = try? await client.request("unpair", body: EmptyRequest(), within: .seconds(8))
        }
        path.removeAll()
        try save(machines.filter { $0.id != id })
        UserDefaults.standard.removeObject(forKey: "seen.\(id)")
    }

    func open(_ place: Place) {
        tab = .agents
        path = [place]
    }

    // MARK: Foreground and background

    func activate() {
        pausing?.cancel()
        pausing = nil
        endBackground()
        hubs.forEach { $0.start() }
    }

    /// iOS lets the app go on for a moment: enough for an answer that was about to arrive.
    func enterBackground() {
        Notices.scheduleRefresh()
        guard !isDemo, pausing == nil else { return }
        background = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.pause() }
        }
        pausing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(24))
            if !Task.isCancelled { self?.pause() }
        }
    }

    private func pause() {
        pausing?.cancel()
        pausing = nil
        hubs.forEach { $0.stop() }
        endBackground()
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    /// The visit iOS allows now and then while the app is closed: what is new becomes notices.
    func refreshInBackground() async {
        Notices.scheduleRefresh()
        for hub in hubs {
            guard let mark = Seen.read(hub.id) else { continue }
            let ask = PulseRequest(session: mark.session, since: mark.version, wait: false)
            if let board: Board = try? await hub.client.request("bots", within: .seconds(10)),
               let pulse: Pulse = try? await hub.client.request("pulse", body: ask, within: .seconds(6)) {
                Seen.save(Seen(session: pulse.session, version: pulse.version), hub.id)
                Notices.shared.announce(pulse.news, from: hub, names: board.bots)
                board.requests.forEach { Notices.shared.ask($0, from: hub, names: board.bots) }
            }
            await hub.client.reconnect()
        }
    }
}

// MARK: - Pictures

struct AgentPicture: View {
    let hub: MachineHub?
    let agent: String
    var size: CGFloat = 48

    /// From red to blue, never violet
    private var hue: Double { Double(agent.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % 360) / 360 * 0.58 }

    var body: some View {
        Group {
            if let image = hub?.picture(of: agent) {
                Image(uiImage: image).resizable().scaledToFit().padding(size * 0.06)
            } else {
                Text((hub?.bot(agent)?.name ?? "?").prefix(1).uppercased())
                    .font(.system(size: size * 0.42, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .background(LinearGradient(colors: [Color(hue: hue, saturation: 0.45, brightness: 0.55), Color(hue: hue, saturation: 0.6, brightness: 0.28)],
                                   startPoint: .top, endPoint: .bottom), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
        .accessibilityHidden(true)
    }
}
