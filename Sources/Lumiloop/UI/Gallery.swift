import SwiftUI

struct Gallery: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.section == .library { LinkBar() }
            if model.section == .rotation && !model.library.items.isEmpty { RotationBar() }
            grid
        }
    }

    private var grid: some View {
        let items = model.visible
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 225, maximum: 520), spacing: 12)], spacing: 12) {
                ForEach(items) { item in
                    if model.section == .rotation {
                        PickCard(item: item, file: model.library.fileURL(for: item),
                                 on: model.rotator.settings.ids.contains(item.id)) { model.rotator.toggle(item.id) }
                    } else {
                        Card(item: item, file: model.library.onDisk(item).flatMap(model.library.fileURL),
                             selected: model.selected?.id == item.id,
                             favorite: model.library.isFavorite(item.id),
                             onDisk: model.library.onDisk(item) != nil,
                             progress: model.downloads[item.id])
                    }
                }
            }
            .padding(.horizontal, 14).padding(.top, model.section == .library || model.section == .rotation ? 2 : 14).padding(.bottom, 24)
        }
        .scrollIndicators(.never)
        .id(model.section)
        .overlay { if items.isEmpty { empty } }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var empty: some View {
        if model.section == .server && model.serverURL == nil {
            Notice(icon: "cloud", title: "Подключи свой сервер", text: "Обои будут храниться там, а сюда скачиваться по одному, когда понадобятся.") {
                Button("Настроить") { model.showSettings = true }.buttonStyle(FilledButton(kind: .primary)).frame(width: 190)
            }
        } else if model.section == .server && model.isLoading {
            Spinner()
        } else if model.section == .server, let error = model.loadError {
            Notice(icon: "wifi.exclamationmark", title: "Сервер не открылся", text: error) {
                Button("Повторить") { model.reloadServer() }.buttonStyle(FilledButton(kind: .primary)).frame(width: 190)
            }
        } else if model.hasFilters {
            Notice(icon: "magnifyingglass", title: "Ничего не нашлось", text: "Под такие фильтры ничего не подходит.") {
                Button("Сбросить фильтры") { model.resetFilters() }.buttonStyle(FilledButton(kind: .primary)).frame(width: 190)
            }
        } else {
            switch model.section {
            case .favorites:
                Notice(icon: "heart", title: "Здесь будет избранное", text: "Нажми на сердце на любой карточке.") { EmptyView() }
            case .server:
                Notice(icon: "cloud", title: "На сервере пока пусто", text: "Подготовь папку в настройках и загрузи её на сервер.") { EmptyView() }
            case .library, .rotation:
                Notice(icon: "film.stack", title: "Перетащи сюда видео",
                       text: "Или положи файлы MP4, MOV и M4V в папку с обоями. Подпапки станут категориями.") {
                    VStack(spacing: 8) {
                        Button("Выбрать файлы") { model.chooseVideos() }.buttonStyle(FilledButton(kind: .primary))
                        Button("Открыть папку") { NSWorkspace.shared.open(model.paths.videos) }.buttonStyle(FilledButton())
                    }.frame(width: 210)
                }
            }
        }
    }
}

private struct Card: View {
    let item: Wallpaper
    let file: URL?
    let selected: Bool
    let favorite: Bool
    let onDisk: Bool
    let progress: Double?
    @EnvironmentObject var model: AppModel
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var hover = false
    @State private var playing = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button {
            model.selected = item
            if NSApp.currentEvent?.clickCount == 2 { model.apply(item) }
        } label: { face(shape) }
            .buttonStyle(.plain)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityAction(named: "Установить как обои") { model.apply(item) }
            .overlay(alignment: .topTrailing) { badges }
            .onHover { hover = $0 }
            .task(id: hover) {
                guard hover, !calm else { playing = false; return }
                // Задержка, чтобы не запускать видео, пока курсор просто проезжает мимо.
                try? await Task.sleep(for: .milliseconds(280))
                if !Task.isCancelled { playing = true }
            }
            .contextMenu {
                Button("Установить как обои") { model.apply(item) }
                Button(favorite ? "Убрать из избранного" : "В избранное") { model.library.toggleFavorite(item) }
                if let local = model.library.onDisk(item) {
                    Button(model.rotator.settings.ids.contains(local.id) ? "Убрать из автосмены" : "Добавить в автосмену") { model.rotator.toggle(local.id) }
                }
                if let file { Button("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
            }
            .animation(.easeOut(duration: 0.16), value: hover)
            .animation(.easeOut(duration: 0.16), value: selected)
    }

    private func face(_ shape: RoundedRectangle) -> some View {
        Cover(item: item, file: file)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { if playing, let url = file ?? item.remoteURL { LoopingVideo(url: url).transition(.opacity) } }
            .overlay(alignment: .bottom) {
                HStack(spacing: 8) {
                    Text(item.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if let badge = item.qualityBadge { Text(badge).font(.system(size: 11, weight: .bold)).opacity(0.85) }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.bottom, 10).padding(.top, 34)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                .opacity(hover || selected ? 1 : 0)
            }
            .overlay(alignment: .bottom) {
                if let progress {
                    GeometryReader { g in accent.frame(width: g.size.width * progress) }.frame(height: 3)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(selected ? accent : .white.opacity(hover ? 0.22 : 0.06), lineWidth: selected ? 2.5 : 1))
            .contentShape(shape)
    }

    private var badges: some View {
        HStack(spacing: 5) {
            if item.hasSound { badge("speaker.wave.2.fill", "Со звуком") }
            if onDisk && item.origin == .server { badge("checkmark", "Скачано") }
            if hover || favorite {
                Button { model.library.toggleFavorite(item) } label: {
                    badge(favorite ? "heart.fill" : "heart", favorite ? "Убрать из избранного" : "В избранное", tint: favorite ? accent : .white)
                }.buttonStyle(.plain)
            }
        }
        .padding(8)
    }

    private func badge(_ icon: String, _ label: String, tint: Color = .white) -> some View {
        Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
            .frame(width: 26, height: 26).background(.black.opacity(0.55), in: Circle())
            .help(label).accessibilityLabel(label)
    }
}

private struct Notice<Actions: View>: View {
    let icon: String, title: String, text: String
    @ViewBuilder var actions: Actions
    @Environment(\.accent) private var accent

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 30, weight: .light)).foregroundStyle(accent).padding(.bottom, 6)
            Text(title).font(.system(size: 19, weight: .semibold)).foregroundStyle(Ink.text)
            Text(text).font(.system(size: 13)).foregroundStyle(Ink.soft).multilineTextAlignment(.center).frame(maxWidth: 330)
            actions.padding(.top, 12)
        }
    }
}

struct Spinner: View {
    @Environment(\.accent) private var accent
    var body: some View {
        TimelineView(.animation) { t in
            Circle().trim(from: 0, to: 0.7).stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 24, height: 24)
                .rotationEffect(.degrees(t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360))
        }
        .accessibilityLabel("Загрузка")
    }
}
