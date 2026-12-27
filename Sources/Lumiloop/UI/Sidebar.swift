import SwiftUI

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InputBox(prompt: "Искать обои", text: $model.search) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.faint)
            } trailing: {
                if !model.search.isEmpty {
                    Button { model.search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.faint)
                    }.buttonStyle(.plain).accessibilityLabel("Очистить поиск")
                }
            }
            .padding(.bottom, 14)

            ForEach(Section.allCases) { section in
                NavRow(section: section, count: count(section))
            }

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    let categories = model.categories
                    if !categories.isEmpty {
                        Caption("Категория")
                        FlowLayout {
                            Chip(title: "Все", on: model.category == nil) { model.category = nil }
                            ForEach(categories, id: \.self) { c in
                                Chip(title: c, on: model.category == c) { model.category = model.category == c ? nil : c }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    Caption("Соотношение сторон")
                    FlowLayout {
                        ForEach(AspectFilter.allCases) { a in
                            Chip(title: a.title, on: model.aspect == a) { model.aspect = a }
                        }
                    }
                    .padding(.bottom, 8)
                    Caption("Отбор")
                    FlowLayout {
                        Chip(title: "Только 4K", on: model.only4K) { model.only4K.toggle() }
                        Chip(title: "Со звуком", on: model.onlySound) { model.onlySound.toggle() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 20)

            HStack(spacing: 8) {
                Button { model.chooseVideos() } label: { Label("Добавить", systemImage: "plus") }
                    .buttonStyle(FilledButton())
                IconButton(icon: "folder", label: "Открыть папку с обоями", size: 32) { NSWorkspace.shared.open(model.paths.videos) }
                IconButton(icon: "gearshape", label: "Настройки", size: 32) { model.showSettings = true }
            }
            .padding(.top, 10)
        }
        .padding(.horizontal, 14).padding(.top, 48).padding(.bottom, 14)
    }

    private func count(_ s: Section) -> Int? {
        switch s {
        case .library: return model.library.items.count
        case .favorites: return model.library.favorites.count
        case .rotation: return model.rotator.settings.enabled ? model.rotator.pool.count : nil
        case .server: return model.serverItems.count
        }
    }
}

private struct NavRow: View {
    let section: Section
    let count: Int?
    @EnvironmentObject var model: AppModel
    @Environment(\.accent) private var accent
    @State private var hover = false

    var body: some View {
        let on = model.section == section
        Button { model.section = section } label: {
            HStack(spacing: 11) {
                Image(systemName: section.icon).symbolVariant(on ? .fill : .none)
                    .font(.system(size: 14, weight: .medium)).frame(width: 20)
                    .foregroundStyle(on ? accent : Ink.soft)
                Text(section.title).font(.system(size: 14, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Ink.text : Ink.soft)
                Spacer()
                if let count, count > 0 {
                    Text("\(count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.faint)
                }
            }
            .padding(.horizontal, 10).frame(height: 36)
            .background(on ? Ink.fillHover : hover ? Ink.fill : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}
