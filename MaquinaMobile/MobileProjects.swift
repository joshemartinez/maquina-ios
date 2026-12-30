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
    /// PCs from before 2.5 only let notes be read.
    let edits: Bool
    @State private var notes: [Notebook.Note]?
    @State private var selection: String?
    @State private var problem: String?
    @State private var source = false
    @State private var editing: Notebook.Note?
    @State private var title = ""
    @State private var text = ""
    @State private var saving = false
    @FocusState private var writing: Bool

    private var current: Notebook.Note? {
        notes?.first { $0.id == selection } ?? notes?.first
    }

    var body: some View {
        Group {
            if editing == nil { reader } else { writer }
        }
        .background(Backdrop())
        .navigationTitle(editing == nil ? current?.title ?? route.title : "Editar nota")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(editing != nil)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if editing == nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if edits, let note = current {
                        Button("Editar", systemImage: "square.and.pencil") {
                            title = note.title
                            text = note.content
                            problem = nil
                            editing = note
                            writing = true
                        }
                    }
                    Menu {
                        Button(source ? "Ver formato" : "Ver Markdown", systemImage: "text.alignleft") { source.toggle() }
                        Button("Actualizar", systemImage: "arrow.clockwise") { Task { await load() } }
                    } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("Más opciones") }
                }
            } else {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { editing = nil; problem = nil }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled(saving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .task { await load() }
    }

    private var writer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let problem { ProblemLabel(problem) }
            TextField("Título", text: $title).font(.title3.bold())
            Divider()
            TextEditor(text: $text).font(.body).scrollContentBackground(.hidden).focused($writing)
        }
        .padding(18)
    }

    private func save() {
        guard let note = editing else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let _: Acknowledgement = try await client.request("terminal_command", body: TerminalCommand(
                    op: "saveNote", space: route.space, pane: route.pane, name: title, content: text, note: note.id, seen: Int(note.updatedAt ?? 0)
                ))
                editing = nil
                await load()
            } catch { problem = readableError(error) }
        }
    }

    private var reader: some View {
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
                Image(systemName: ProjectIcons.symbol(space.icon)).font(.system(size: 19, weight: .semibold)).foregroundStyle(color)
            }
        }
        .frame(width: 40, height: 40)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .accessibilityHidden(true)
        .task(id: space.image) {
            picture = space.image.flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
        }
    }
}

enum ProjectEditor: Identifiable {
    case project
    case edit(DeskSpace)
    case note(DeskSpace)

    var id: String {
        switch self {
        case .project: "project"
        case .edit(let space): "edit-" + space.id
        case .note(let space): "note-" + space.id
        }
    }
}

struct ProjectEditorView: View {
    let hub: MachineHub
    let editor: ProjectEditor
    let save: @MainActor (TerminalCommand) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var root = ""
    @State private var browsing = false
    /// Nothing chosen keeps the icon a project already has.
    @State private var icon: String?
    @State private var color: String?
    @State private var photo: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var content = ""
    @State private var saving = false
    @State private var loadingPhoto = false
    @State private var problem: String?

    private static let colors = ["#0a84ff", "#30b0c7", "#34c759", "#ffcc00", "#ff9500", "#ff3b30", "#ff2d55", "#a2845e", "#8e8e93"]

    init(hub: MachineHub, editor: ProjectEditor, save: @escaping @MainActor (TerminalCommand) async throws -> Void) {
        self.hub = hub
        self.editor = editor
        self.save = save
        if case .edit(let space) = editor {
            _name = State(initialValue: space.name)
            _color = State(initialValue: space.iconColor?.lowercased())
            _icon = State(initialValue: space.image == nil && ProjectIcons.options.contains(space.icon ?? "") ? space.icon : nil)
        } else {
            _name = State(initialValue: "")
            _icon = State(initialValue: "folder")
        }
    }

    private var isProject: Bool {
        if case .note = editor { return false }
        return true
    }

    private var edited: DeskSpace? {
        if case .edit(let space) = editor { return space }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre") {
                    TextField(isProject ? "Nombre del proyecto" : "Título de la nota", text: $name)
                }.nightRow()
                if isProject {
                    if edited == nil {
                        Section("Carpeta de trabajo") {
                            Button { browsing = true } label: {
                                Label(root.isEmpty ? "Elegir carpeta" : root, systemImage: "folder")
                                    .lineLimit(2).truncationMode(.middle)
                            }
                        }.nightRow()
                    }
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
                    if edited != nil {
                        Section("Color") {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))]) {
                                ForEach(Self.colors, id: \.self) { item in
                                    Button { color = item } label: {
                                        Circle().fill(Color(hex: item)).frame(width: 30, height: 30)
                                            .overlay(Circle().stroke(Theme.ink, lineWidth: color == item ? 2.5 : 0).padding(-4))
                                            .frame(width: 44, height: 44)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Color \(item)")
                                    .accessibilityAddTraits(color == item ? .isSelected : [])
                                }
                            }
                        }.nightRow()
                    }
                } else if case .note(let space) = editor {
                    Section(space.name) {
                        TextEditor(text: $content).frame(minHeight: 180).scrollContentBackground(.hidden)
                    }.nightRow()
                }
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            }
            .nightList()
            .navigationTitle(edited != nil ? "Editar proyecto" : isProject ? "Nuevo proyecto" : "Nueva nota")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isProject && edited == nil ? "Crear" : "Guardar", action: submit)
                        .disabled(saving || loadingPhoto || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || (isProject && edited == nil && root.isEmpty))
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
            command = TerminalCommand(op: "newProject", name: name, root: root, icon: icon ?? "folder",
                                      image: image?.pngData()?.base64EncodedString())
        case .edit(let space):
            command = TerminalCommand(op: "editSpace", space: space.id, name: name, icon: icon == space.icon ? nil : icon,
                                      image: image?.pngData()?.base64EncodedString(), color: color == space.iconColor?.lowercased() ? nil : color)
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

