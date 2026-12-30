import SwiftUI

@main
struct MaquinaMobileApp: App {
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.dark
    @Environment(\.scenePhase) private var phase
    private let app = AppModel.shared
    private let lock = AppLock.shared

    init() {
        SoundSettings.register()
        Notices.shared.prepare()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .overlay {
                    if lock.locked, !app.machines.isEmpty { LockCover() } else if lock.covered { Backdrop() }
                }
                .tint(Theme.accent)
                .preferredColorScheme(appearance.scheme)
                .background(SoundHooks().frame(width: 0, height: 0))
                .onOpenURL { url in if PairingCode.recognizes(url.absoluteString) { app.incoming = url.absoluteString } }
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active:
                lock.covered = false
                app.activate()
            case .background:
                lock.lock()
                app.enterBackground()
            default:
                lock.covered = UserDefaults.standard.bool(forKey: AppLock.key)
            }
        }
        .backgroundTask(.appRefresh(Notices.refreshTask)) { await AppModel.shared.refreshInBackground() }
    }
}

struct RootView: View {
    @Bindable private var app = AppModel.shared
    @State private var welcoming = AppModel.shared.machines.isEmpty

    var body: some View {
        Group {
            #if DEBUG
            if let demo = Demo.requested, let screen = demo.screen { screen } else { main }
            #else
            main
            #endif
        }
        .onChange(of: app.machines.isEmpty) { _, empty in if empty { welcoming = true } }
        #if DEBUG
        .modifier(DemoWidth())
        #endif
    }

    @ViewBuilder
    private var main: some View {
        if welcoming {
            OnboardingView(adding: false, link: app.incoming) { app.incoming = nil; welcoming = app.machines.isEmpty }.id(app.incoming)
        } else {
            TabView(selection: $app.tab) {
                CodeTab().tabItem { Label("Código", systemImage: "terminal") }.badge(app.codeAttention).tag(AppTab.code)
                AgentsHome().tabItem { Label("Agentes", systemImage: "sparkles") }.badge(app.requests.count).tag(AppTab.agents)
                RoutinesTab().tabItem { Label("Rutinas", systemImage: "clock.arrow.circlepath") }.tag(AppTab.routines)
                SettingsView().tabItem { Label("Ajustes", systemImage: "gearshape") }.tag(AppTab.settings)
            }
            .fullScreenCover(isPresented: Binding(get: { app.incoming != nil }, set: { if !$0 { app.incoming = nil } })) {
                OnboardingView(adding: true, link: app.incoming) { app.incoming = nil }
            }
        }
    }
}

/// The terminals and coding agents of one computer; with several, a menu chooses which.
private struct CodeTab: View {
    @AppStorage("code.machine") private var chosen = ""

    var body: some View {
        let hubs = AppModel.shared.hubs
        if let hub = hubs.first(where: { $0.id == chosen }) ?? hubs.first {
            TerminalsView(hub: hub, machines: hubs.map { ($0.id, $0.name) }, machine: hub.id, choose: { chosen = $0 }) { AppModel.shared.codeAttention = $0 }
                .id(hub.client.credential.token + hub.client.credential.way.rawValue)
        } else {
            ContentUnavailableView("Ninguna computadora activa", systemImage: "terminal").background(Backdrop())
        }
    }
}
