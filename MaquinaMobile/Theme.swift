import SwiftUI
import UIKit

/// The colours and shapes of the chosen look.
enum Theme {
    private static func tone(_ key: KeyPath<Tones, UInt32>) -> Color { Color(uiColor: Look.shared.uiColor(key)) }

    static var background: Color { tone(\.background) }
    static var card: Color { tone(\.card) }
    static var raised: Color { tone(\.raised) }
    static var text: Color { tone(\.text) }
    static var muted: Color { tone(\.muted) }
    static var faint: Color { muted.opacity(0.75) }
    static var line: Color { tone(\.line) }
    static var accent: Color { tone(\.tint) }
    static var accentInk: Color { tone(\.tintInk) }
    static var soft: Color { accent.opacity(0.17) }
    static var bad: Color { tone(\.danger) }
    static let good = Color(uiColor: .either(dark: 0x34D399FF, light: 0x059669FF))
    static let warn = Color(uiColor: .either(dark: 0xFBBF24FF, light: 0xB45309FF))

    /// Square corners in the TUI style.
    static func radius(_ value: CGFloat) -> CGFloat { Look.shared.isTUI ? 0 : value }
    static func shape(_ value: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius(value), style: .continuous) }
}

/// The page behind every screen.
struct Backdrop: View {
    var body: some View { Theme.background.ignoresSafeArea() }
}

extension View {
    /// A flat surface with a hairline around it.
    func panel(_ radius: CGFloat = 12, fill: Color = Theme.card, line: Color = Theme.line) -> some View {
        background(fill, in: Theme.shape(radius)).overlay(Theme.shape(radius).strokeBorder(line, lineWidth: 1))
    }

    /// Lists and forms on the app's page instead of the system's grey.
    func pageList() -> some View {
        scrollContentBackground(.hidden).background(Backdrop())
    }

    func pageRow() -> some View {
        listRowBackground(Theme.card).listRowSeparatorTint(Theme.line)
    }

    /// The colours, type and mode of the look, for the app and for everything it presents.
    func themed() -> some View { modifier(Themed()) }
}

private struct Themed: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.ui(.ui(.body)))
            .foregroundStyle(Theme.text)
            .tint(Theme.accent)
            .preferredColorScheme(Look.shared.scheme)
    }
}

enum ButtonKind {
    case primary, plain, danger

    var fill: Color {
        switch self {
        case .primary: Theme.accent
        case .plain: Theme.raised
        case .danger: Theme.bad.opacity(0.16)
        }
    }

    var ink: Color {
        switch self {
        case .primary: Theme.accentInk
        case .plain: Theme.text
        case .danger: Theme.bad
        }
    }

    var line: Color { self == .plain ? Theme.line : .clear }
}

struct WideButtonStyle: ButtonStyle {
    var kind = ButtonKind.primary
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(.ui(.body), .strong))
            .textCase(Look.shared.isTUI ? .uppercase : nil)
            .foregroundStyle(kind.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .panel(12, fill: kind.fill, line: kind.line)
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct PillButtonStyle: ButtonStyle {
    var kind = ButtonKind.plain

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(.ui(.subheadline), .strong))
            .textCase(Look.shared.isTUI ? .uppercase : nil)
            .foregroundStyle(kind.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .panel(9, fill: kind.fill, line: kind.line)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// The label of an icon button.
struct IconTile: View {
    let symbol: String
    var size: CGFloat = 40
    var kind = ButtonKind.plain

    var body: some View {
        Icon(symbol)
            .font(.system(size: size * 0.42))
            .foregroundStyle(kind.ink)
            .frame(width: size, height: size)
            .panel(size > 50 ? 16 : 10, fill: kind.fill, line: kind.line)
            .contentShape(Rectangle())
    }
}

/// One choice of a few, with the chosen one raised.
struct Segments<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var choice: Value
    @Namespace private var space

    var body: some View {
        let tui = Look.shared.isTUI
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let on = choice == value
                Button {
                    Haptics.tap()
                    withAnimation(tui ? nil : .snappy(duration: 0.22)) { choice = value }
                } label: {
                    Text(verbatim: title).font(.ui(.ui(.footnote), on ? .strong : .text)).textCase(tui ? .uppercase : nil)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? (tui ? Theme.accentInk : Theme.text) : Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if on {
                                Theme.shape(8).fill(tui ? Theme.accent : Theme.raised)
                                    .overlay(Theme.shape(8).strokeBorder(Theme.line, lineWidth: 1))
                                    .matchedGeometryEffect(id: "thumb", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .panel(11)
    }
}

/// The app's sections, at the bottom of their first screens.
struct MainBar: View {
    @Bindable private var app = AppModel.shared
    @State private var typing = false

    private let items: [(AppTab, String, String)] = [
        (.agents, "Agentes", "sparkles"), (.code, "Código", "terminal"), (.routines, "Rutinas", "clock.arrow.circlepath"), (.settings, "Ajustes", "gearshape"),
    ]

    var body: some View {
        Group {
            if !typing {
                HStack(spacing: 4) { ForEach(items, id: \.0) { item in button(item.0, item.1, item.2) } }
                    .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 2)
                    .frame(maxWidth: .infinity)
                    .background(Theme.card.ignoresSafeArea(edges: .bottom))
                    .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }

    private func badge(_ tab: AppTab) -> Int {
        switch tab {
        case .agents: app.requests.count
        case .code: app.codeAttention
        default: 0
        }
    }

    private func button(_ tab: AppTab, _ title: String, _ symbol: String) -> some View {
        let on = app.tab == tab, tui = Look.shared.isTUI, count = badge(tab)
        return Button {
            if !on { Haptics.tap() }
            app.tab = tab
        } label: {
            VStack(spacing: 4) {
                Icon(symbol).font(.system(size: 19))
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text("\(count)").font(.ui(size: 10, .heavy)).foregroundStyle(.black).padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                .background(Color(uiColor: UIColor(rgba: 0xFBBF24FF)), in: Theme.shape(8)).offset(x: 11, y: -6)
                        }
                    }
                Text(verbatim: title).font(.ui(size: 11, on ? .strong : .text)).textCase(tui ? .uppercase : nil).lineLimit(1)
            }
            .foregroundStyle(on ? (tui ? Theme.accentInk : Theme.accent) : Theme.muted)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(on ? (tui ? Theme.accent : Theme.soft) : .clear, in: Theme.shape(10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count > 0 ? "\(title), \(count) pendientes" : title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension View {
    /// The first screen of a section: Maquina's own bar instead of the system's.
    func mainBar() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { MainBar() }.toolbar(.hidden, for: .tabBar)
    }
}

extension ToolbarContent {
    /// Without the bubble of glass that iOS puts behind the buttons of its bars.
    @ToolbarContentBuilder
    func flat() -> some ToolbarContent {
        if #available(iOS 26.0, *) { sharedBackgroundVisibility(.hidden) } else { self }
    }
}

struct StatusDot: View {
    let color: Color
    var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var on = false

    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
            .overlay {
                if pulsing && !still {
                    Circle().stroke(color, lineWidth: 1.5)
                        .scaleEffect(on ? 2.2 : 1).opacity(on ? 0 : 0.8)
                        .onAppear { withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) { on = true } }
                }
            }
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Icon("magnifyingglass").foregroundStyle(Theme.muted)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button { text = "" } label: { Icon("xmark.circle.fill").foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain).accessibilityLabel("Borrar búsqueda")
            }
        }
        .padding(.horizontal, 13)
        .frame(minHeight: 42)
        .panel(10, fill: Theme.raised, line: .clear)
    }
}

/// A titled block of rows in a scrolling screen.
struct PanelSection<Content: View>: View {
    let title: String?
    var footer: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title { ListHeader(title).padding(.leading, 4) }
            VStack(spacing: 0) { content }.panel()
            if let footer { Text(footer).font(.ui(.footnote)).foregroundStyle(Theme.faint).padding(.horizontal, 6) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RowLine: View {
    var inset: CGFloat = 16
    var body: some View { Rectangle().fill(Theme.line).frame(height: 0.7).padding(.leading, inset) }
}

/// An icon, a title with a detail, and something on the right.
struct InfoRow<Trailing: View>: View {
    let symbol: String
    let title: String
    var detail: String?
    var tint: Color = Theme.text
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            Icon(symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(tint).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.text)
                if let detail, !detail.isEmpty { Text(detail).font(.ui(.footnote)).foregroundStyle(Theme.muted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            trailing.foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}

extension InfoRow where Trailing == Icon {
    /// A row that leads somewhere.
    init(symbol: String, title: String, detail: String? = nil, tint: Color = Theme.text) {
        self.init(symbol: symbol, title: title, detail: detail, tint: tint) { Icon("chevron.right") }
    }
}

struct ProblemLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        IconLabel(text, systemImage: "exclamationmark.triangle.fill")
            .font(.ui(.footnote, .medium))
            .foregroundStyle(Theme.warn)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .panel(12, fill: Theme.warn.opacity(0.09), line: Theme.warn.opacity(0.35))
    }
}

enum When {
    /// "ahora", "18:58", "ayer" or "3 dic"
    static func short(_ ms: Double, now: Date = Date()) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: ms / 1000)
        let calendar = Calendar.current
        if abs(now.timeIntervalSince(date)) < 60 { return "ahora" }
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "ayer" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    static func long(_ ms: Double, now: Date = Date()) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: ms / 1000)
        let time = date.formatted(date: .omitted, time: .shortened)
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Hoy, \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Ayer, \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) { return "Mañana, \(time)" }
        return "\(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))), \(time)"
    }

    static func duration(_ ms: Double) -> String {
        let seconds = max(1, Int(ms / 1000))
        if seconds < 60 { return "\(seconds) s" }
        if seconds < 3600 { return seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(seconds % 60) s" }
        return "\(seconds / 3600) h \((seconds % 3600) / 60) min"
    }
}

@MainActor
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}
