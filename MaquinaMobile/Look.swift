import SwiftUI
import UIKit

/// The colours of one theme in one mode, as 0xRRGGBBAA.
struct Tones: Sendable {
    let background, card, raised, text, muted, line, tint, tintInk, danger: UInt32
    let screen, screenText, cursor: UInt32
    let ansi: [UInt32]

    init(_ background: UInt32, _ card: UInt32, _ raised: UInt32, _ text: UInt32, _ muted: UInt32, _ line: UInt32, _ tint: UInt32, _ tintInk: UInt32, _ danger: UInt32,
         _ screen: UInt32, _ screenText: UInt32, _ cursor: UInt32, _ ansi: [UInt32]) {
        self.background = background
        self.card = card
        self.raised = raised
        self.text = text
        self.muted = muted
        self.line = line
        self.tint = tint
        self.tintInk = tintInk
        self.danger = danger
        self.screen = screen
        self.screenText = screenText
        self.cursor = cursor
        self.ansi = ansi
    }
}

/// One of Maquina's colour themes.
struct Palette: Identifiable, Sendable {
    let id: String
    let name: String
    let dark: Tones
    let light: Tones
}

extension UIColor {
    convenience init(rgba: UInt32) {
        self.init(red: CGFloat(rgba >> 24 & 0xFF) / 255, green: CGFloat(rgba >> 16 & 0xFF) / 255, blue: CGFloat(rgba >> 8 & 0xFF) / 255, alpha: CGFloat(rgba & 0xFF) / 255)
    }

    static func either(dark: UInt32, light: UInt32) -> UIColor {
        UIColor { traits in UIColor(rgba: traits.userInterfaceStyle == .light ? light : dark) }
    }
}

/// What the app looks like: the same themes, modes and interface styles as Maquina on the computer.
/// Only the main thread changes it.
@Observable
final class Look: @unchecked Sendable {
    enum Mode: String, CaseIterable { case dark, light, system }
    enum Style: String, CaseIterable { case modern, tui }

    static let shared = Look()

    var palette: Palette { didSet { UserDefaults.standard.set(palette.id, forKey: "look.palette") } }
    var mode: Mode { didSet { UserDefaults.standard.set(mode.rawValue, forKey: "look.mode") } }
    var style: Style { didSet { UserDefaults.standard.set(style.rawValue, forKey: "look.style") } }

    private init() {
        let saved = UserDefaults.standard
        var wanted = (palette: saved.string(forKey: "look.palette"), mode: saved.string(forKey: "look.mode"), style: saved.string(forKey: "look.style"))
        #if DEBUG
        // --look <palette> <mode> <style>
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--look"), arguments.count > index + 3 { wanted = (arguments[index + 1], arguments[index + 2], arguments[index + 3]) }
        #endif
        palette = Palette.all.first { $0.id == wanted.palette } ?? Palette.all[0]
        mode = wanted.mode.flatMap(Mode.init) ?? .dark
        style = wanted.style.flatMap(Style.init) ?? .modern
    }

    var isTUI: Bool { style == .tui }

    var scheme: ColorScheme? {
        switch mode {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }

    func uiColor(_ tone: KeyPath<Tones, UInt32>) -> UIColor {
        .either(dark: palette.dark[keyPath: tone], light: palette.light[keyPath: tone])
    }

    @MainActor
    var tones: Tones {
        switch mode {
        case .dark: palette.dark
        case .light: palette.light
        case .system: UITraitCollection.current.userInterfaceStyle == .light ? palette.light : palette.dark
        }
    }

    /// The titles that iOS draws by itself.
    @MainActor
    func dressBars() {
        let bar = UINavigationBar.appearance(), text = uiColor(\.text)
        bar.titleTextAttributes = [.font: UIFont.ui(16, .strong), .foregroundColor: text]
        bar.largeTitleTextAttributes = [.font: UIFont.ui(28, .heavy), .foregroundColor: text]
    }
}

// MARK: - Type

/// Maquina's type: Geist at the desktop's weights, or the pixel face of the TUI style.
enum TypeWeight {
    case text, medium, strong, heavy

    fileprivate var geist: String {
        switch self {
        case .text: "MaquinaGeist-Text"
        case .medium: "MaquinaGeist-Medium"
        case .strong: "MaquinaGeist-Strong"
        case .heavy: "MaquinaGeist-Heavy"
        }
    }

    fileprivate var mono: String {
        switch self {
        case .text, .medium: "MaquinaGeistMono-Text"
        case .strong, .heavy: "MaquinaGeistMono-Strong"
        }
    }

    func face(mono wantsMono: Bool = false) -> String { Look.shared.isTUI ? "DepartureMono-Regular" : wantsMono ? mono : geist }
}

extension Font {
    static func ui(_ style: TextStyle, _ weight: TypeWeight? = nil, mono: Bool = false) -> Font {
        let size: CGFloat = switch style {
        case .largeTitle: 28
        case .title: 25
        case .title2: 21
        case .title3: 18
        case .callout: 15
        case .subheadline: 14
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 16
        }
        let face = (weight ?? (style == .headline ? .strong : .text)).face(mono: mono)
        return .custom(face, size: size, relativeTo: style)
    }

    static func ui(size: CGFloat, _ weight: TypeWeight = .text, mono: Bool = false) -> Font {
        .custom(weight.face(mono: mono), size: size)
    }
}

extension UIFont {
    static func ui(_ size: CGFloat, _ weight: TypeWeight) -> UIFont {
        UIFont(name: weight.face(), size: size) ?? .systemFont(ofSize: size, weight: .semibold)
    }
}

// MARK: - Icons

/// One of Maquina's line icons, as big as a symbol of the current font would be.
struct Icon: View {
    let symbol: String
    init(_ symbol: String) { self.symbol = symbol }

    var body: some View {
        if let name = Self.names[symbol] {
            Image(systemName: "square").opacity(0)
                .overlay { Image(name).resizable().scaledToFit().scaleEffect(1.08) }
                .accessibilityHidden(true)
        } else {
            Image(systemName: symbol)
        }
    }
}

struct IconLabel: View {
    let text: String
    let symbol: String
    init(_ text: String, systemImage: String) {
        self.text = text
        symbol = systemImage
    }

    var body: some View {
        HStack(spacing: 7) {
            Icon(symbol)
            Text(verbatim: text)
        }
    }
}

/// The header of a block of a list.
struct ListHeader: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(verbatim: text).font(.ui(.footnote)).foregroundStyle(Theme.muted).textCase(Look.shared.isTUI ? .uppercase : nil)
    }
}

extension Section where Parent == ListHeader, Content: View, Footer == EmptyView {
    init(titled title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { ListHeader(title) })
    }
}

/// Nothing to show here, and why.
struct Blank: View {
    let title: String
    let symbol: String
    var detail: Text?

    init(_ title: String, systemImage: String, description: Text? = nil) {
        self.title = title
        symbol = systemImage
        detail = description
    }

    var body: some View {
        VStack(spacing: 10) {
            Icon(symbol).font(.system(size: 28)).foregroundStyle(Theme.muted).padding(.bottom, 4)
            Text(verbatim: title).font(.ui(.headline))
            if let detail { detail.font(.ui(.subheadline)).foregroundStyle(Theme.muted) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 300).frame(maxWidth: .infinity)
        .padding(.vertical, 44).padding(.horizontal, 20)
    }
}

// MARK: - Choosing the look

struct LookView: View {
    @Bindable private var look = Look.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                block("Estilo de la interfaz") {
                    Segments(options: [(Look.Style.modern, "Moderna"), (.tui, "TUI")], choice: $look.style)
                }
                block("Modo") {
                    Segments(options: [(Look.Mode.dark, "Oscuro"), (.light, "Claro"), (.system, "Sistema")], choice: $look.mode)
                }
                block("Tema") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                        ForEach(Palette.all) { palette in sample(palette) }
                    }
                }
            }
            .padding(18)
        }
        .background(Backdrop())
        .navigationTitle("Apariencia")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func block<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ListHeader(title)
            content()
        }
    }

    /// A theme drawn with its own colours: a tiny chat.
    private func sample(_ palette: Palette) -> some View {
        let chosen = look.palette.id == palette.id
        func tone(_ key: KeyPath<Tones, UInt32>) -> Color { Color(uiColor: .either(dark: palette.dark[keyPath: key], light: palette.light[keyPath: key])) }
        return Button {
            Haptics.tap()
            look.palette = palette
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Circle().fill(tone(\.tint)).frame(width: 9, height: 9)
                        Capsule().fill(tone(\.text)).frame(width: 34, height: 4)
                    }
                    RoundedRectangle(cornerRadius: Theme.radius(5)).fill(tone(\.raised)).frame(width: 78, height: 15)
                    RoundedRectangle(cornerRadius: Theme.radius(5)).fill(tone(\.tint)).frame(width: 46, height: 13).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(10)
                .background(tone(\.card), in: RoundedRectangle(cornerRadius: Theme.radius(8)))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius(8)).strokeBorder(tone(\.line)))
                Text(verbatim: palette.name).font(.ui(.footnote)).foregroundStyle(tone(\.text)).lineLimit(1)
            }
            .padding(9)
            .background(tone(\.background), in: RoundedRectangle(cornerRadius: Theme.radius(12)))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius(12)).strokeBorder(chosen ? Theme.accent : Theme.line, lineWidth: chosen ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(palette.name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
