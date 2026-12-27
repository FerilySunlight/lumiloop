import SwiftUI

/// Настройки автосмены над сеткой, где обои отмечаются кликом.
struct RotationBar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let rotator = model.rotator, s = rotator.settings
        VStack(alignment: .leading, spacing: 14) {
            SwitchRow(title: "Менять обои автоматически", note: status, on: s.enabled) { rotator.setEnabled($0) }
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Caption("Менять каждые")
                    FlowLayout {
                        ForEach(RotationSettings.intervals, id: \.seconds) { option in
                            Chip(title: option.title, on: s.interval == option.seconds) { rotator.update { $0.interval = option.seconds } }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Caption("Порядок")
                    HStack(spacing: 6) {
                        Chip(title: "По порядку", on: !s.shuffle) { rotator.update { $0.shuffle = false } }
                        Chip(title: "Случайно", on: s.shuffle) { rotator.update { $0.shuffle = true } }
                    }
                }
                .fixedSize()
            }
            HStack(spacing: 8) {
                let shown = Set(model.visible.map(\.id))
                let all = !shown.isEmpty && shown.isSubset(of: s.ids)
                Button(all ? "Снять отметки" : "Отметить все") {
                    rotator.update { if all { $0.ids.subtract(shown) } else { $0.ids.formUnion(shown) } }
                }
                .buttonStyle(FilledButton()).frame(width: 150).disabled(shown.isEmpty)
                Button("Сменить сейчас") { rotator.advance() }
                    .buttonStyle(FilledButton()).frame(width: 150).disabled(!rotator.canRotate)
                Spacer()
            }
        }
        .padding(14)
        .background(Ink.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 12)
    }

    private var status: String {
        let rotator = model.rotator
        let count = "отмечено: \(rotator.pool.count)"
        guard rotator.canRotate else { return "Отметь хотя бы двое обоев, \(count)" }
        guard let next = rotator.nextChange else { return "Выключено, \(count)" }
        let day = Calendar.current.isDateInToday(next)
        let time = day ? next.formatted(date: .omitted, time: .shortened) : next.formatted(date: .abbreviated, time: .shortened)
        return next < Date() ? "Сменится, когда откроешь рабочий стол, \(count)" : "Следующая смена: \(time), \(count)"
    }
}

struct PickCard: View {
    let item: Wallpaper
    let file: URL?
    let on: Bool
    let action: () -> Void
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button(action: action) {
            Cover(item: item, file: file)
                .aspectRatio(16 / 9, contentMode: .fit)
                .opacity(on ? 1 : hover ? 0.7 : 0.42)
                .overlay(alignment: .bottomLeading) {
                    Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 12).padding(.bottom, 10).padding(.top, 34)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: on ? "checkmark" : "plus").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(on ? Color.black.opacity(0.85) : .white)
                        .frame(width: 26, height: 26)
                        .background(on ? accent : .black.opacity(0.55), in: Circle())
                        .padding(8)
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(on ? accent : .white.opacity(hover ? 0.22 : 0.06), lineWidth: on ? 2 : 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.14), value: hover)
        .animation(.easeOut(duration: 0.14), value: on)
        .accessibilityLabel(item.title)
        .accessibilityValue(on ? "В автосмене" : "Не участвует")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
