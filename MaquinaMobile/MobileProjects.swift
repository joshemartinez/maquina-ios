import PhotosUI
import SwiftUI
import UIKit

struct RemoteTerminalActions: View {
    let layout: DeskLayout
    let space: String
    let launch: @MainActor (TerminalCommand) async -> Void

    var body: some View {
        if !layout.ssh.isEmpty {
            Menu("SSH", systemImage: "network") {
                ForEach(layout.ssh) { profile in
                    Button(profile.label) {
                        Task { await launch(TerminalCommand(op: "ssh", space: space, profile: profile.id)) }
                    }
                }
            }
        }
        if !layout.wsl.isEmpty {
            Menu("WSL", systemImage: "desktopcomputer") {
                ForEach(layout.wsl, id: \.self) { distro in
                    Button(distro) {
                        Task { await launch(TerminalCommand(op: "wsl", space: space, distro: distro)) }
                    }
                }
            }
        }
    }
}

struct NotebookHeader: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let noteCount: Int
}

struct NotebookRoute: Hashable {
    let space: String
    let pane: String
    let title: String
}

private struct Notebook: Decodable, Sendable {
    struct Note: Decodable, Identifiable, Sendable {
        let id: String
        let title: String
        let content: String
        let updatedAt: Double?
        let folder: String?
        let pinned: Bool?
    }

    let notes: [Note]
}

/// Load the notebook on demand. The normal project refresh only carries the number of notes.
struct NotebookScreen: View {
    let client: MobileClient
    let route: NotebookRoute
    @State private var notes: [Notebook.Note]?
    @State private var selection: String?
    @State private var problem: String?
    @State private var source = false

    private var current: Notebook.Note? {
        notes?.first { $0.id == selection } ?? notes?.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let problem { ProblemLabel(problem) }
                if let note = current {
                    if let notes, notes.count > 1 {
                        Menu {
                            ForEach(notes) { item in
                                Button(item.title, systemImage: item.id == note.id ? "checkmark" : "doc.text") {
                                    selection = item.id
                                }
                            }
                        } label: {
                            InfoRow(symbol: "books.vertical", title: note.title, detail: "\(notes.count) notas") {
                                Image(systemName: "chevron.up.chevron.down")
                            }
                            .glass()
                        }
                    }
                    HStack(spacing: 8) {
                        if note.pinned == true { Image(systemName: "pin.fill") }
                        if let folder = note.folder, !folder.isEmpty { Text(folder) }
                        if let updated = note.updatedAt, updated > 0 { Text(When.long(updated)) }
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                    if note.content.isEmpty {
                        ContentUnavailableView("Nota vacía", systemImage: "note.text")
                    } else if source {
                        Text(verbatim: note.content).font(.body.monospaced()).textSelection(.enabled)
                    } else {
                        MarkdownView(blocks: Markdown.parse(note.content)).textSelection(.enabled)
                    }
                } else if problem == nil {
                    ProgressView("Abriendo notas…")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
        }
        .background(Backdrop())
        .navigationTitle(current?.title ?? route.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(source ? "Ver formato" : "Ver Markdown", systemImage: "text.alignleft") { source.toggle() }
                    Button("Actualizar", systemImage: "arrow.clockwise") { Task { await load() } }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            let result: Notebook = try await client.request("terminal_command", body: TerminalCommand(
                op: "readNotes", space: route.space, pane: route.pane
            ))
            guard !Task.isCancelled else { return }
            notes = result.notes
            problem = result.notes.isEmpty ? "Este bloc no tiene notas." : nil
        } catch {
            if !Task.isCancelled { problem = readableError(error) }
        }
    }
}

private enum ProjectIcons {
    static let options = ["folder", "terminal", "code", "globe", "database", "server", "rocket", "smartphone", "book", "git"]

    static func symbol(_ id: String?) -> String {
        switch id {
        case "terminal": "terminal.fill"
        case "code", "file-code": "chevron.left.forwardslash.chevron.right"
        case "globe": "globe"
        case "database": "cylinder.fill"
        case "server": "server.rack"
        case "rocket": "paperplane.fill"
        case "smartphone": "iphone"
        case "book": "book.fill"
        case "git": "arrow.triangle.branch"
        case "cpu": "cpu"
        case "layers": "square.3.layers.3d"
        case "shield": "shield.fill"
        case "flame": "flame.fill"
        case "zap": "bolt.fill"
        case "sparkles": "sparkles"
        case "gamepad": "gamecontroller.fill"
        default: "folder.fill"
        }
    }
}

struct ProjectPicture: View {
    let space: DeskSpace
    @State private var picture: UIImage?

    var body: some View {
        let color = space.iconColor.map { Color(hex: $0) } ?? Theme.accent
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
            } else {
                Image(systemName: ProjectIcons.symbol(space.icon)).font(.title2).foregroundStyle(color)
            }
        }
        .frame(width: 48, height: 48)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .accessibilityHidden(true)
        .task(id: space.image) {
            picture = space.image.flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
        }
    }
}

enum ProjectEditor: Identifiable {
    case project
    case note(DeskSpace)

    var id: String {
        switch self {
        case .project: "project"
        case .note(let space): "note-" + space.id
        }
    }
}

struct ProjectEditorView: View {
    let hub: MachineHub
    let editor: ProjectEditor
    let save: @MainActor (TerminalCommand) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var root = ""
    @State private var browsing = false
    @State private var icon = "folder"
    @State private var photo: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var content = ""
    @State private var saving = false
    @State private var loadingPhoto = false
    @State private var problem: String?

    private var isProject: Bool {
        if case .project = editor { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre") {
                    TextField(isProject ? "Nombre del proyecto" : "Título de la nota", text: $name)
                }.nightRow()
                if isProject {
                    Section("Carpeta de trabajo") {
                        Button { browsing = true } label: {
                            Label(root.isEmpty ? "Elegir carpeta" : root, systemImage: "folder")
                                .lineLimit(2).truncationMode(.middle)
                        }
                    }.nightRow()
                    Section("Imagen") {
                        PhotosPicker(selection: $photo, matching: .images) {
                            HStack {
                                if let image {
                                    Image(uiImage: image).resizable().scaledToFit().frame(width: 48, height: 48)
                                }
                                Text(image == nil ? "Elegir foto" : "Cambiar foto")
                                Spacer()
                                if loadingPhoto { ProgressView() }
                            }
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
                            ForEach(ProjectIcons.options, id: \.self) { item in
                                Button {
                                    photo = nil
                                    image = nil
                                    icon = item
                                    problem = nil
                                } label: {
                                    Image(systemName: ProjectIcons.symbol(item)).frame(width: 44, height: 44)
                                        .background(image == nil && icon == item ? Theme.accent.opacity(0.2) : .clear,
                                                    in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(image == nil && icon == item ? .isSelected : [])
                            }
                        }
                    }.nightRow()
                } else if case .note(let space) = editor {
                    Section(space.name) {
                        TextEditor(text: $content).frame(minHeight: 180).scrollContentBackground(.hidden)
                    }.nightRow()
                }
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            }
            .nightList()
            .navigationTitle(isProject ? "Nuevo proyecto" : "Nueva nota")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isProject ? "Crear" : "Guardar", action: submit)
                        .disabled(saving || loadingPhoto || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || (isProject && root.isEmpty))
                }
            }
            .sheet(isPresented: $browsing) {
                FolderBrowser(hub: hub) { path in
                    root = path
                    if name.isEmpty { name = FolderName.of(path) }
                }
            }
            .task(id: photo) { await loadPhoto() }
            .interactiveDismissDisabled(saving)
        }
    }

    private func loadPhoto() async {
        guard let photo else { loadingPhoto = false; return }
        loadingPhoto = true
        problem = nil
        do {
            guard let data = try await photo.loadTransferable(type: Data.self),
                  let original = UIImage(data: data), original.size.width > 0, original.size.height > 0 else {
                throw ConnectionError.invalidReply
            }
            guard !Task.isCancelled else { return }
            let scale = 128 / max(original.size.width, original.size.height)
            let size = CGSize(width: max(1, original.size.width * scale), height: max(1, original.size.height * scale))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.preferredRange = .standard
            image = UIGraphicsImageRenderer(size: size, format: format).image {
                _ in original.draw(in: CGRect(origin: .zero, size: size))
            }
        } catch {
            guard !Task.isCancelled else { return }
            problem = "No se pudo leer la imagen. Elige otra foto o un icono."
            image = nil
        }
        loadingPhoto = false
    }

    private func submit() {
        let command: TerminalCommand
        switch editor {
        case .project:
            command = TerminalCommand(op: "newProject", name: name, root: root, icon: icon,
                                      image: image?.pngData()?.base64EncodedString())
        case .note(let space):
            command = TerminalCommand(op: "newNote", space: space.id, name: name, content: content)
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await save(command)
                dismiss()
            } catch { problem = readableError(error) }
        }
    }
}

