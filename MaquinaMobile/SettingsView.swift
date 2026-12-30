import SwiftUI
import UserNotifications

struct ComputerInfo: Decodable, Sendable {
    let version: String
    let features: [String]
}

struct SettingsView: View {
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.dark
    @AppStorage(AppLock.key) private var locks = false
    @AppStorage("terminal.fontSize") private var fontSize = 12.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    GlassSection {
                        Menu {
                            Picker("Tema", selection: $appearance) {
                                ForEach(AppAppearance.allCases, id: \.self) { option in
                                    Label(option.title, systemImage: option.symbol).tag(option)
                                }
                            }
                        } label: {
                            InfoRow(symbol: appearance.symbol, title: "Tema") {
                                HStack(spacing: 6) {
                                    Text(appearance.title)
                                    Image(systemName: "chevron.up.chevron.down").font(.footnote)
                                }
                            }
                        }
                        .accessibilityLabel("Tema")
                        .accessibilityValue(appearance.title)
                    }
                    MachineRows()
                    GlassSection("Avisos y privacidad") {
                        NavigationLink { NoticesView() } label: { InfoRow(symbol: "bell.badge", title: "Avisos", detail: "Respuestas, permisos y grupos") }
                        RowLine(inset: 56)
                        InfoRow(symbol: "faceid", title: "Pedir Face ID", detail: "Al abrir la app") {
                            Toggle("Pedir Face ID", isOn: Binding(get: { locks }, set: { value in
                                Task { if await AppLock.confirm(value ? "Protege tus agentes" : "Quita la protección") { locks = value } }
                            }))
                            .labelsHidden()
                        }
                    }
                    GlassSection("Código", footer: "Mirar una terminal desde el iPhone nunca cambia su tamaño en la computadora.") {
                        InfoRow(symbol: "textformat.size", title: "Texto de la terminal", detail: "\(Int(fontSize)) pt") { Stepper("Tamaño", value: $fontSize, in: 7...24).labelsHidden() }
                        RowLine(inset: 56)
                        NavigationLink { Form { SoundSettingsSection().nightRow() }.nightList().navigationTitle("Sonidos") } label: { InfoRow(symbol: "speaker.wave.2", title: "Sonidos", detail: "Teclado, toques y tarea terminada") }
                    }
                    Text("Maquina \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · cifrado de extremo a extremo").font(.footnote).foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .padding(18)
            }
            .background(Backdrop())
            .navigationTitle("Ajustes")
        }
    }
}

struct MachinesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView { MachineRows().buttonStyle(.plain).padding(18) }
            .background(Backdrop())
            .navigationTitle("Computadoras")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
    }
}

private struct MachineRows: View {
    @State private var adding = false
    @State private var problem: String?

    var body: some View {
        let app = AppModel.shared
        VStack(spacing: 12) {
            GlassSection("Tus computadoras", footer: "Los agentes de las que estén activas aparecen juntos.") {
                ForEach(app.machines) { machine in
                    let hub = app.hub(machine.id)
                    NavigationLink { MachineView(id: machine.id) } label: {
                        InfoRow(symbol: "desktopcomputer", title: machine.name, detail: hub?.linkLabel ?? "Apagada aquí", tint: hub?.linkColor ?? .secondary) {
                            Toggle(machine.name, isOn: Binding(get: { machine.enabled }, set: { value in
                                do { try app.update(machine.id) { $0.enabled = value } } catch { problem = readableError(error) }
                            }))
                            .labelsHidden()
                        }
                    }
                    RowLine(inset: 56)
                }
                Button { adding = true } label: { InfoRow(symbol: "qrcode.viewfinder", title: "Añadir computadora") }
            }
            if let problem { ProblemLabel(problem) }
        }
        .fullScreenCover(isPresented: $adding) { OnboardingView(adding: true) { adding = false } }
    }
}

private struct MachineView: View {
    let id: String
    @State private var name = ""
    @State private var info: ComputerInfo?
    @State private var problem: String?
    @State private var removing = false
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    private var machine: Machine? { AppModel.shared.machines.first { $0.id == id } }

    var body: some View {
        let hub = AppModel.shared.hub(id)
        Form {
            if let machine {
                Section("Nombre") { TextField("Nombre", text: $name).onSubmit(rename) }.nightRow()
                Section {
                    LabeledContent("Estado") { HStack { StatusDot(color: hub?.linkColor ?? .secondary); Text(hub?.linkLabel ?? "Apagada aquí") } }
                    if let path = hub?.path {
                        LabeledContent("Ruta", value: path.isDirect ? "Directa entre los dos equipos" : "Por un enlace cifrado")
                        if path.milliseconds > 0 { LabeledContent("Respuesta", value: "\(path.milliseconds) ms") }
                    }
                    if let info { LabeledContent("Maquina", value: info.version) }
                    LabeledContent("Huella de seguridad") { Text(stride(from: 0, to: 16, by: 4).map { String(id.dropFirst($0).prefix(4)) }.joined(separator: " ")).fontDesign(.monospaced) }
                } header: { Text("Conexión") } footer: {
                    if case let .offline(reason)? = hub?.link { Text(reason) }
                }
                .nightRow()
                Section {
                    ForEach(ConnectionWay.allCases, id: \.self) { way in
                        Button { change(way) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(way == .direct ? "Desde cualquier lugar" : "Solo por mi red privada").foregroundStyle(.primary)
                                    Text(way == .direct ? "Wi‑Fi o datos, sin nada más" : "Con Tailscale en los dos equipos").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if machine.credential.way == way { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!machine.credential.computer.offers(way))
                    }
                } header: { Text("Cómo conectarse") } footer: {
                    if !machine.credential.computer.offers(.privateNetwork) { Text("Para usar la red privada, abre Tailscale en la computadora, genera otro QR y añádela de nuevo.") }
                }
                .nightRow()
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
                Section { Button("Desvincular este iPhone", systemImage: "link.badge.minus", role: .destructive) { removing = true }.disabled(busy) }.nightRow()
            }
        }
        .nightList()
        .navigationTitle(machine?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = machine?.name ?? "" }
        .onDisappear(perform: rename)
        .task { info = try? await hub?.client.request("info") }
        .confirmationDialog("¿Desvincular \(machine?.name ?? "")?", isPresented: $removing, titleVisibility: .visible) {
            Button("Desvincular", role: .destructive) {
                busy = true
                Task {
                    do { try await AppModel.shared.remove(id); dismiss() } catch { problem = readableError(error) }
                    busy = false
                }
            }
        } message: { Text("Se borran las claves de este iPhone. Para volver necesitarás otro QR.") }
    }

    private func rename() {
        let next = name.trimmingCharacters(in: .whitespaces)
        guard let machine, !next.isEmpty, next != machine.name else { return }
        do { try AppModel.shared.update(id) { $0.name = next } } catch { problem = readableError(error) }
    }

    private func change(_ way: ConnectionWay) {
        guard machine?.credential.way != way else { return }
        Haptics.tap()
        do { try AppModel.shared.update(id) { $0.credential.way = way } } catch { problem = readableError(error) }
    }
}

private struct NoticesView: View {
    @AppStorage(NoticeSettings.replies) private var replies = true
    @AppStorage(NoticeSettings.requests) private var requests = true
    @AppStorage(NoticeSettings.groups) private var groups = true
    @AppStorage(NoticeSettings.errors) private var errors = true
    @AppStorage(NoticeSettings.previews) private var previews = true
    @State private var status = UNAuthorizationStatus.notDetermined

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                GlassSection(footer: "Llegan al momento mientras la app está abierta y poco después de salir. Con la app cerrada, iOS decide cuándo revisa si hay novedades.") {
                    InfoRow(symbol: status == .authorized ? "bell.fill" : "bell.slash", title: status == .authorized ? "Avisos activados" : "Avisos desactivados",
                            tint: status == .authorized ? Theme.good : Theme.warn) {
                        if status != .authorized { Button("Activar", action: enable).buttonStyle(PillButtonStyle(tint: Theme.action)) }
                    }
                }
                GlassSection("Avisarme de") {
                    toggle("bubble.left.fill", "Respuestas", "Cuando un agente termina", $replies)
                    RowLine(inset: 56)
                    toggle("hand.raised.fill", "Permisos y preguntas", "Puedes responder desde el aviso", $requests)
                    RowLine(inset: 56)
                    toggle("person.3.fill", "Grupos", "Mensajes de los agentes en un grupo", $groups)
                    RowLine(inset: 56)
                    toggle("exclamationmark.triangle.fill", "Errores", "Cuando algo no se pudo terminar", $errors)
                }
                GlassSection { toggle("text.bubble", "Mostrar el contenido", "También en la pantalla bloqueada", $previews) }
                Button("Enviar un aviso de prueba") { Notices.shared.sendTest() }.buttonStyle(WideButtonStyle(tint: Theme.glassStrong)).disabled(status != .authorized)
            }
            .padding(18)
        }
        .background(Backdrop())
        .navigationTitle("Avisos")
        .task { await check() }
    }

    private func toggle(_ symbol: String, _ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        InfoRow(symbol: symbol, title: title, detail: detail) { Toggle(title, isOn: value).labelsHidden() }
    }

    private func check() async { status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }

    private func enable() {
        Task {
            if status == .denied, let url = URL(string: UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(url) } else { await Notices.shared.requestPermission() }
            await check()
        }
    }
}
