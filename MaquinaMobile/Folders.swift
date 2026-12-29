import SwiftUI

private struct FolderRequest: Encodable, Sendable { let path: String }

struct FolderPage: Decodable, Sendable {
    struct Folder: Decodable, Identifiable, Hashable, Sendable {
        let name: String
        let path: String
        let kind: String
        var id: String { kind + path }

        var symbol: String {
            switch kind {
            case "project": "shippingbox"
            case "home": "house"
            case "drive": "internaldrive"
            default: "folder"
            }
        }
    }

    let path: String
    let folders: [Folder]
    let truncated: Bool
}

enum FolderName {
    /// The last part of a path of any system, or the path itself for a drive
    static func of(_ path: String) -> String {
        path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? path
    }

    static func summary(_ folders: [String]) -> String {
        guard let first = folders.first else { return "Ninguna asignada" }
        return folders.count == 1 ? of(first) : "\(of(first)) y \(folders.count - 1) más"
    }
}

/// The folders an agent works in; the first one is where it works unless told otherwise.
struct FoldersEditor: View {
    let hub: MachineHub
    @State var folders: [String]
    let save: @MainActor ([String]) async throws -> Void
    @State private var adding = false
    @State private var saving = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(folders, id: \.self) { folder in
                        HStack(spacing: 14) {
                            Image(systemName: folder == folders.first ? "folder.fill" : "folder").foregroundStyle(Theme.accent).frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 8) {
                                    Text(FolderName.of(folder))
                                    if folder == folders.first { Text("Principal").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent) }
                                }
                                Text(folder).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer(minLength: 8)
                            Menu {
                                if folder != folders.first {
                                    Button("Usar como principal", systemImage: "arrow.up.to.line") { withAnimation { folders = [folder] + folders.filter { $0 != folder } } }
                                }
                                Button("Quitar", systemImage: "minus.circle", role: .destructive) { withAnimation { folders.removeAll { $0 == folder } } }
                            } label: { Image(systemName: "ellipsis").frame(width: 36, height: 36).contentShape(Rectangle()) }
                                .accessibilityLabel("Opciones de \(FolderName.of(folder))")
                        }
                    }
                    .onDelete { folders.remove(atOffsets: $0) }
                    Button { adding = true } label: { Label("Añadir carpeta", systemImage: "plus") }.foregroundStyle(Theme.accent)
                } footer: {
                    Text("El agente trabaja en la principal si no le dices otra cosa, y también puede usar las demás. Se aplica desde el próximo mensaje.")
                }
                .nightRow()
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            }
            .nightList()
            .navigationTitle("Carpetas de trabajo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar", action: store).disabled(saving) }
            }
            .sheet(isPresented: $adding) {
                FolderBrowser(hub: hub) { path in
                    if !folders.contains(where: { $0.caseInsensitiveCompare(path) == .orderedSame }) { folders.append(path) }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func store() {
        saving = true
        problem = nil
        Task {
            defer { saving = false }
            do {
                try await save(folders)
                dismiss()
            } catch { problem = readableError(error) }
        }
    }
}

/// Walks the folders of the computer to choose one.
struct FolderBrowser: View {
    let hub: MachineHub
    let choose: (String) -> Void
    @State private var trail: [FolderPage.Folder] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $trail) {
            FolderList(hub: hub, folder: nil)
                .navigationTitle("Elige una carpeta")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
                .navigationDestination(for: FolderPage.Folder.self) { folder in
                    FolderList(hub: hub, folder: folder)
                        .navigationTitle(folder.name)
                        .navigationBarTitleDisplayMode(.inline)
                        .safeAreaInset(edge: .bottom) {
                            Button("Usar esta carpeta") { choose(folder.path); dismiss() }
                                .buttonStyle(WideButtonStyle()).padding(.horizontal, 18).padding(.bottom, 8)
                        }
                }
        }
        .preferredColorScheme(.dark)
    }
}

private struct FolderList: View {
    let hub: MachineHub
    let folder: FolderPage.Folder?
    @State private var page: FolderPage?
    @State private var problem: String?
    @State private var search = ""

    private var shown: [FolderPage.Folder] {
        (page?.folders ?? []).filter { search.isEmpty || $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        List {
            if let folder { Text(folder.path).font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear) }
            if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            if let page {
                Section {
                    ForEach(shown) { item in
                        NavigationLink(value: item) {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                    if item.kind == "project" { Text(item.path).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                                }
                            } icon: { Image(systemName: item.symbol).foregroundStyle(Theme.accent) }
                        }
                    }
                    if page.folders.isEmpty { Text("No hay más carpetas dentro.").foregroundStyle(.secondary) }
                } footer: { if page.truncated { Text("Hay más carpetas de las que caben aquí.") } }
                .nightRow()
            } else if problem == nil { ProgressView().nightRow() }
        }
        .nightList()
        .searchable(text: $search, prompt: "Buscar aquí")
        .task {
            guard page == nil else { return }
            do { page = try await hub.client.request("folders", body: FolderRequest(path: folder?.path ?? ""), within: .seconds(20)) }
            catch { if !Task.isCancelled { problem = readableError(error) } }
        }
    }
}
