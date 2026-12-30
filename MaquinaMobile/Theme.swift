import SwiftUI
import UIKit

enum AppAppearance: String, CaseIterable {
    case dark, light, system

    static let storageKey = "appearance"

    var scheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }

    var title: String {
        switch self {
        case .dark: "Oscuro"
        case .light: "Claro"
        case .system: "Sistema"
        }
    }

    var symbol: String {
        switch self {
        case .dark: "moon.fill"
        case .light: "sun.max.fill"
        case .system: "circle.lefthalf.filled"
        }
    }
}

enum Theme {
    static let background = adaptive(dark: 0x000000, light: 0xFFFFFF)
    static let ink = Color(uiColor: .label)
    static let glass = ink.opacity(0.075)
    static let glassStrong = ink.opacity(0.14)
    static let line = ink.opacity(0.10)
    static let action = Color(red: 0.03, green: 0.42, blue: 0.85)
    static let accent = adaptive(dark: 0x54ADFF, light: 0x005BC2)
    static let good = adaptive(dark: 0x52DB99, light: 0x006A45)
    static let warn = adaptive(dark: 0xFFB259, light: 0x884500)
    static let bad = adaptive(dark: 0xFF7378, light: 0xB51E30)
    static let tool = adaptive(dark: 0x47C5B4, light: 0x006861)

    private static func adaptive(dark: Int, light: Int) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

struct Backdrop: View {
    var body: some View {
        Theme.background.ignoresSafeArea()
    }
}

extension View {
    /// A glass surface: a soft tint with a hairline that catches the light.
    func glass(_ radius: CGFloat = 22, tint: Color = Theme.glass) -> some View {
        background(tint, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(
                LinearGradient(colors: [Theme.ink.opacity(0.16), Theme.ink.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
    }

    /// Lists and forms use the same background as the rest of the app.
    func nightList() -> some View {
        scrollContentBackground(.hidden).background(Backdrop())
    }

    func nightRow() -> some View {
        listRowBackground(Theme.glass).listRowSeparatorTint(Theme.line)
    }
}

struct WideButtonStyle: ButtonStyle {
    var tint: Color?
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(tint == nil ? Color.white : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .glass(26, tint: tint ?? Theme.action)
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct PillButtonStyle: ButtonStyle {
    var tint: Color?
    var color: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color ?? (tint == nil ? Theme.ink : .white))
            .padding(.horizontal, 16)
            .frame(minHeight: 38)
            .glass(19, tint: tint ?? Theme.glassStrong)
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// Buttons side by side, each on one line: those that do not fit go below, whatever the text size.
struct ButtonFlow: Layout {
    var spacing: CGFloat = 8
    var centered = false

    private func lines(_ subviews: Subviews, width: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var lines: [[(index: Int, size: CGSize)]] = []
        var used: CGFloat = 0
        for (index, view) in subviews.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if lines.isEmpty || used + spacing + size.width > width {
                lines.append([(index, size)])
                used = size.width
            } else {
                lines[lines.count - 1].append((index, size))
                used += spacing + size.width
            }
        }
        return lines
    }

    private func width(_ line: [(index: Int, size: CGSize)]) -> CGFloat {
        line.reduce(0) { $0 + $1.size.width } + spacing * CGFloat(line.count - 1)
    }

    private func height(_ line: [(index: Int, size: CGSize)]) -> CGFloat { line.map(\.size.height).max() ?? 0 }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(subviews, width: proposal.width ?? .infinity)
        guard !lines.isEmpty else { return .zero }
        return CGSize(width: lines.map { width($0) }.max() ?? 0, height: lines.reduce(0) { $0 + height($1) } + spacing * CGFloat(lines.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        // half a point of room: the size asked for comes back rounded
        for line in lines(subviews, width: bounds.width + 0.5) {
            var x = bounds.minX + (centered ? max(0, (bounds.width - width(line)) / 2) : 0)
            for item in line {
                subviews[item.index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += height(line) + spacing
        }
    }
}

/// The label of a round glass button.
struct RoundIcon: View {
    let symbol: String
    var size: CGFloat = 42
    var tint: Color?

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.41, weight: .semibold))
            .foregroundStyle(tint == nil ? Theme.ink : Color.white)
            .frame(width: size, height: size)
            .background(tint ?? Theme.glassStrong, in: Circle())
            .overlay(Circle().strokeBorder(Theme.ink.opacity(0.12), lineWidth: 0.8))
            .contentShape(Circle())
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
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Borrar búsqueda")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 46)
        .glass(23)
    }
}

/// A titled block of rows in a scrolling screen.
struct GlassSection<Content: View>: View {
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
            if let title { Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).padding(.leading, 6) }
            VStack(spacing: 0) { content }.glass()
            if let footer { Text(footer).font(.footnote).foregroundStyle(.tertiary).padding(.horizontal, 6) }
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
    var tint: Color = Theme.accent
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(tint).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                if let detail, !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            trailing.foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}

extension InfoRow where Trailing == Image {
    /// A row that leads somewhere.
    init(symbol: String, title: String, detail: String? = nil, tint: Color = Theme.accent) {
        self.init(symbol: symbol, title: title, detail: detail, tint: tint) { Image(systemName: "chevron.right") }
    }
}

struct ProblemLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.warn)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .glass(16, tint: Theme.warn.opacity(0.12))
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
