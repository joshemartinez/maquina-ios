import BackgroundTasks
import LocalAuthentication
import Observation
import SwiftUI
import UserNotifications

enum NoticeSettings {
    static let replies = "notices.replies"
    static let requests = "notices.requests"
    static let groups = "notices.groups"
    static let errors = "notices.errors"
    static let previews = "notices.previews"

    static func register() {
        UserDefaults.standard.register(defaults: [replies: true, requests: true, groups: true, errors: true, previews: true])
    }

    static func isOn(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
}

/// Notices of this iPhone about the agents: an answer arrived, or one of them waits for the user.
@MainActor
final class Notices: NSObject {
    static let shared = Notices()
    static let refreshTask = "dev.maquina.mobile.refresh"
    private var center: UNUserNotificationCenter { .current() }
    private var asked: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "notices.asked") ?? [])

    func prepare() {
        NoticeSettings.register()
        center.delegate = self
        let reply = UNTextInputNotificationAction(identifier: "reply", title: "Responder", options: [], textInputButtonTitle: "Enviar", textInputPlaceholder: "Mensaje")
        let allow = UNNotificationAction(identifier: "allow", title: "Permitir", options: [.authenticationRequired])
        let deny = UNNotificationAction(identifier: "deny", title: "Rechazar", options: [.destructive])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "message", actions: [reply], intentIdentifiers: []),
            UNNotificationCategory(identifier: "approve", actions: [allow, deny], intentIdentifiers: []),
            UNNotificationCategory(identifier: "question", actions: [reply], intentIdentifiers: []),
        ])
    }

    @discardableResult
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func announce(_ news: [News], from hub: MachineHub, names: [Bot]? = nil) {
        for item in news {
            let setting = switch item.kind {
            case "group": NoticeSettings.groups
            case "error": NoticeSettings.errors
            default: NoticeSettings.replies
            }
            guard NoticeSettings.isOn(setting) else { continue }
            let place: Place = item.kind == "group" ? .group(machine: hub.id, id: item.thread) : .chat(machine: hub.id, agent: item.agent, thread: item.thread)
            guard !isVisible(place) else { continue }
            let name = (names ?? hub.bots).first { $0.id == item.agent }?.name ?? "Maquina"
            post(title: item.kind == "error" ? "\(name) no pudo terminar" : name, body: item.text, category: item.kind == "group" ? "" : "message",
                 info: ["machine": hub.id, "agent": item.agent, "thread": item.thread, "kind": item.kind])
        }
    }

    func ask(_ request: BotRequest, from hub: MachineHub, names: [Bot]? = nil) {
        guard NoticeSettings.isOn(NoticeSettings.requests), !asked.contains(request.id) else { return }
        guard !isVisible(.chat(machine: hub.id, agent: request.agent, thread: request.thread)) else { return }
        asked.insert(request.id)
        UserDefaults.standard.set(Array(asked), forKey: "notices.asked")
        let name = (names ?? hub.bots).first { $0.id == request.agent }?.name ?? "Un agente"
        post(id: "ask.\(request.id)", title: "\(name) te necesita", body: request.question,
             category: request.desktopOnly ? "" : request.kind == "approve" ? "approve" : "question",
             info: ["machine": hub.id, "agent": request.agent, "thread": request.thread, "request": request.id])
    }

    /// Notices of questions already answered, here or on the computer, go away.
    func clearAnswered(open: [BotRequest], machine: String) {
        let gone = asked.subtracting(open.map(\.id))
        guard !gone.isEmpty, AppModel.shared.hubs.count == 1 else { return }
        center.removeDeliveredNotifications(withIdentifiers: gone.map { "ask.\($0)" })
        asked.subtract(gone)
        UserDefaults.standard.set(Array(asked), forKey: "notices.asked")
    }

    func sendTest() {
        post(title: "Maquina", body: "Así te avisarán tus agentes.", category: "", info: [:], delay: 2)
    }

    private func isVisible(_ place: Place) -> Bool {
        UIApplication.shared.applicationState == .active && AppModel.shared.viewing == place
    }

    private func post(id: String = UUID().uuidString, title: String, body: String, category: String, info: [String: String], delay: TimeInterval? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = NoticeSettings.isOn(NoticeSettings.previews) ? body : "Abre la app para verlo"
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = info
        content.threadIdentifier = info["agent"] ?? ""
        let trigger = delay.map { UNTimeIntervalNotificationTrigger(timeInterval: $0, repeats: false) }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private func respond(action: String, text: String?, info: [String: String]) async {
        guard let machine = info["machine"], let hub = AppModel.shared.hub(machine), let agent = info["agent"] else { return }
        let thread = info["thread"] ?? ""
        do {
            switch action {
            case "allow", "deny":
                guard let id = info["request"] else { return }
                try await hub.answer(AnswerRequest(id: id, allow: action == "allow"))
            case "reply":
                guard let text, !text.isEmpty else { return }
                if let id = info["request"] {
                    try await hub.answer(AnswerRequest(id: id, text: text))
                } else {
                    let _: SendReply = try await hub.client.request("send", body: SendRequest(agent: agent, thread: thread, requestId: UUID(), text: text))
                }
            default:
                AppModel.shared.open(info["kind"] == "group" ? .group(machine: machine, id: thread) : .chat(machine: machine, agent: agent, thread: thread))
            }
        } catch {
            post(title: "No se pudo enviar tu respuesta", body: readableError(error), category: "", info: info)
        }
    }
}

extension Notices: @preconcurrency UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo as? [String: String] ?? [:]
        let text = (response as? UNTextInputNotificationResponse)?.userText
        let action = response.actionIdentifier
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            if action != UNNotificationDismissActionIdentifier { await respond(action: action, text: text, info: info) }
            UIApplication.shared.endBackgroundTask(task)
        }
        completionHandler()
    }
}

// MARK: - Face ID

@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()
    static let key = "lock.enabled"
    private(set) var locked = UserDefaults.standard.bool(forKey: AppLock.key)
    /// Hides the conversations in the app switcher
    var covered = false
    private var asking = false

    func lock() { if UserDefaults.standard.bool(forKey: Self.key) { locked = true } }

    func unlock() async {
        guard locked, !asking else { return }
        asking = true
        defer { asking = false }
        if await Self.confirm("Abre tus agentes") { locked = false }
    }

    static func confirm(_ reason: String) async -> Bool {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

struct LockCover: View {
    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 22) {
                Image(systemName: "lock.fill").font(.system(size: 34)).foregroundStyle(Theme.accent)
                Text("Maquina está bloqueada").font(.title3.weight(.semibold))
                Button("Desbloquear") { Task { await AppLock.shared.unlock() } }.buttonStyle(PillButtonStyle())
            }
        }
        .task { await AppLock.shared.unlock() }
    }
}
