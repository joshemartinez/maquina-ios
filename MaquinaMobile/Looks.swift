import SwiftUI
import UIKit

/// How an agent looks, as Maquina stores it: a bot, its colours and its finish.
struct BotLook: Codable, Hashable, Sendable {
    var kind = "oba"
    var id: String
    var color: String
    var eyeColor: String
    var material: String?

    /// Sent to take the look away
    static let absent = BotLook(id: "", color: "", eyeColor: "")
}

struct LookCatalog: Decodable, Sendable {
    struct Choice: Decodable, Identifiable, Sendable {
        let name: String
        let look: BotLook
        let data: String
        var id: String { look.id }
    }

    struct Group: Decodable, Identifiable, Sendable {
        let title: String
        let looks: [Choice]
        var id: String { title }
    }

    let groups: [Group]
    let bodies: [String]
    let eyes: [String]
}

private struct DrawnLook: Decodable, Sendable { let data: String? }

private enum Finish {
    static let all = ["flat", "fluffy", "glass"]

    static func label(_ id: String) -> String {
        switch id {
        case "fluffy": "Peluche"
        case "glass": "Cristal"
        default: "Liso"
        }
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB, red: Double(value >> 16 & 0xff) / 255, green: Double(value >> 8 & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }

    var hex: String {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let byte = { (part: CGFloat) in Int((min(max(part, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(red), byte(green), byte(blue))
    }
}

/// Gives an agent its look. The computer draws it, so the phone shows exactly what Maquina will.
struct LookEditor: View {
    let hub: MachineHub
    @State var look: BotLook?
    let save: @MainActor (BotLook?, UIImage?) async throws -> Void
    @State private var catalog: LookCatalog?
    @State private var images: [String: UIImage] = [:]
    @State private var preview: UIImage?
    @State private var problem: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    picture
                    if let problem { ProblemLabel(problem) }
                    if let catalog {
                        if look != nil { colours(catalog) }
                        ForEach(catalog.groups) { group in
                            GlassSection(group.title) {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 8)], spacing: 8) {
                                    ForEach(group.looks) { choice($0) }
                                }
                                .padding(12)
                            }
                        }
                    } else if problem == nil {
                        ProgressView("Trayendo los aspectos de tu computadora…").padding(.top, 20)
                    } else {
                        Button("Reintentar") { Task { await load() } }.buttonStyle(PillButtonStyle())
                    }
                }
                .padding(18)
            }
            .background(Backdrop())
            .navigationTitle("Aspecto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar", action: store).disabled(saving || catalog == nil) }
            }
            .task { await load() }
            .task(id: look) { await draw() }
        }
        .preferredColorScheme(.dark)
    }

    private var picture: some View {
        ZStack {
            Circle().fill(Theme.glass)
            if look == nil {
                Image(systemName: "face.dashed").font(.system(size: 50, weight: .light)).foregroundStyle(.secondary)
            } else if let preview {
                Image(uiImage: preview).resizable().scaledToFit().padding(16)
            } else {
                ProgressView()
            }
        }
        .frame(width: 148, height: 148)
        .accessibilityLabel(look == nil ? "Sin aspecto" : "Vista previa")
    }

    @ViewBuilder
    private func colours(_ catalog: LookCatalog) -> some View {
        GlassSection("Colores") {
            swatches("Cuerpo", catalog.bodies, \.color)
            RowLine()
            swatches("Ojos", catalog.eyes, \.eyeColor)
        }
        GlassSection("Acabado", footer: "Peluche y Cristal se ven en la computadora. En el iPhone el bot aparece liso.") {
            Picker("Acabado", selection: Binding(get: { look?.material ?? "flat" }, set: { look?.material = $0 == "flat" ? nil : $0 })) {
                ForEach(Finish.all, id: \.self) { Text(Finish.label($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(12)
        }
        HStack(spacing: 10) {
            if let own = catalog.groups.lazy.flatMap(\.looks).first(where: { $0.look.id == look?.id })?.look {
                Button("Colores originales") { look?.color = own.color; look?.eyeColor = own.eyeColor }
            }
            Button("Quitar aspecto") { look = nil }
        }
        .buttonStyle(PillButtonStyle())
    }

    private func swatches(_ title: String, _ palette: [String], _ part: WritableKeyPath<BotLook, String> & Sendable) -> some View {
        let current = look?[keyPath: part] ?? "#000000"
        return VStack(alignment: .leading, spacing: 10) {
            ColorPicker(title, selection: Binding(get: { Color(hex: current) }, set: { look?[keyPath: part] = $0.hex }), supportsOpacity: false)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(palette, id: \.self) { hex in
                        let chosen = hex.lowercased() == current.lowercased()
                        Button { Haptics.tap(); look?[keyPath: part] = hex } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 32, height: 32)
                                .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.8))
                                .padding(4)
                                .overlay(Circle().strokeBorder(chosen ? Theme.accent : .clear, lineWidth: 2.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(title) \(hex)")
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func choice(_ choice: LookCatalog.Choice) -> some View {
        let chosen = choice.look.id == look?.id
        return Button {
            Haptics.tap()
            var next = choice.look
            next.material = look?.material
            look = next
        } label: {
            Group {
                if let image = images[choice.id] { Image(uiImage: image).resizable().scaledToFit() } else { Color.clear }
            }
            .frame(width: 48, height: 48)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(chosen ? Theme.accent.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(chosen ? Theme.accent : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func load() async {
        problem = nil
        do {
            let page: LookCatalog = try await hub.client.request("bot_looks", within: .seconds(40))
            for choice in page.groups.flatMap(\.looks) {
                images[choice.id] = Data(base64Encoded: choice.data).flatMap(UIImage.init(data:))
            }
            catalog = page
        } catch { if !Task.isCancelled { problem = readableError(error) } }
    }

    private func draw() async {
        guard let look else { preview = nil; return }
        // a finger on the colour wheel changes it many times a second
        try? await Task.sleep(for: .milliseconds(140))
        guard !Task.isCancelled else { return }
        let drawn: DrawnLook? = try? await hub.client.request("bot_look", body: look, within: .seconds(30))
        guard !Task.isCancelled, look == self.look else { return }
        preview = drawn?.data.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:)) ?? images[look.id]
    }

    private func store() {
        saving = true
        problem = nil
        Task {
            defer { saving = false }
            do {
                try await save(look, look == nil ? nil : preview)
                dismiss()
            } catch { problem = readableError(error) }
        }
    }
}
