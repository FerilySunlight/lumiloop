import SwiftUI

enum Ink {
    static let base = Color(red: 0.075, green: 0.07, blue: 0.085)
    static let text = Color.white.opacity(0.94)
    static let soft = Color.white.opacity(0.64)
    static let faint = Color.white.opacity(0.42)
    static let fill = Color.white.opacity(0.075)
    static let fillHover = Color.white.opacity(0.13)
    static let line = Color.white.opacity(0.09)
}

private struct AccentKey: EnvironmentKey { static let defaultValue = Color(hue: 0.93, saturation: 0.5, brightness: 0.98) }
extension EnvironmentValues {
    var accent: Color { get { self[AccentKey.self] } set { self[AccentKey.self] = newValue } }
}

extension Mood {
    /// Всегда светлый, чтобы тёмный текст на нём читался при любом оттенке.
    var accent: Color {
        let blueish = hue > 0.55 && hue < 0.85
        return Color(hue: hue, saturation: blueish ? min(saturation, 0.42) : saturation, brightness: 1)
    }
}

// MARK: - Кнопки

struct FilledButton: ButtonStyle {
    enum Kind { case primary, quiet, danger }
    var kind: Kind = .quiet
    func makeBody(configuration: Configuration) -> some View { Face(kind: kind, configuration: configuration) }

    private struct Face: View {
        let kind: Kind
        let configuration: Configuration
        @State private var hover = false
        @Environment(\.accent) private var accent
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: kind == .primary ? .semibold : .medium))
                .lineLimit(1)
                .foregroundStyle(kind == .primary ? Color.black.opacity(0.85) : kind == .danger ? Color(red: 1, green: 0.55, blue: 0.52) : Ink.text)
                .frame(maxWidth: .infinity)
                .frame(height: kind == .primary ? 38 : 32)
                .background(background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .scaleEffect(configuration.isPressed ? 0.975 : 1)
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.12), value: hover)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }

        private var background: Color {
            if kind == .primary { return hover ? accent : accent.opacity(0.9) }
            return hover ? Ink.fillHover : Ink.fill
        }
    }
}

struct IconButton: View {
    let icon: String
    let label: String
    var active = false
    var size: CGFloat = 30
    let action: () -> Void
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(active ? accent : hover ? Ink.text : Ink.soft)
                .frame(width: size, height: size)
                .background(hover ? Ink.fillHover : Ink.fill, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

struct Chip: View {
    let title: String
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    @Environment(\.accent) private var accent

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(on ? Color.black.opacity(0.85) : hover ? Ink.text : Ink.soft)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 10).frame(height: 26)
                .background(on ? accent : hover ? Ink.fillHover : Ink.fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.easeOut(duration: 0.12), value: hover)
        .animation(.easeOut(duration: 0.15), value: on)
    }
}

/// Перенос строк: длинные русские подписи не обрезаются и не наезжают друг на друга.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, place(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let s = view.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing
            row = max(row, s.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + row))
    }
}

struct SwitchRow: View {
    let title: String
    var note: String?
    let on: Bool
    let set: (Bool) -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        Button { set(!on) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13)).foregroundStyle(Ink.text)
                    if let note { Text(note).font(.system(size: 11)).foregroundStyle(Ink.faint) }
                }
                Spacer(minLength: 8)
                Capsule().fill(on ? accent : Color.white.opacity(0.16))
                    .frame(width: 36, height: 21)
                    .overlay(alignment: on ? .trailing : .leading) {
                        Circle().fill(on ? Color.black.opacity(0.8) : Color.white.opacity(0.85)).padding(3)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.16), value: on)
        .accessibilityRepresentation { Toggle(title, isOn: Binding(get: { on }, set: set)) }
    }
}

struct Slider01: View {
    let label: String
    let value: Double
    let set: (Double) -> Void
    @Environment(\.accent) private var accent

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14)).frame(height: 4)
                Capsule().fill(accent).frame(width: max(4, w * value), height: 4)
                Circle().fill(.white).frame(width: 12, height: 12).offset(x: (w - 12) * value)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(min(1, max(0, $0.location.x / max(1, w)))) })
        }
        .frame(height: 20)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value * 100)) %")
        .accessibilityAdjustableAction { d in set(min(1, max(0, value + (d == .increment ? 0.1 : -0.1)))) }
    }
}

struct InputBox<Leading: View, Trailing: View>: View {
    let prompt: String
    @Binding var text: String
    var submit: () -> Void = {}
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @FocusState private var focused: Bool
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 8) {
            leading
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Ink.faint))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Ink.text)
                .focused($focused)
                .onSubmit(submit)
                .accessibilityLabel(prompt)
            trailing
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(Ink.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(focused ? accent.opacity(0.8) : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }
}

struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.faint) }
}
