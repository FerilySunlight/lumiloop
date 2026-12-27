import SwiftUI

struct Inspector: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DisplayMap()
            ScrollView(showsIndicators: false) {
                if let item = model.selected.map(model.resolved) {
                    Details(item: item).id(item.id)
                } else {
                    Text("Выбери обои, чтобы увидеть подробности. Двойной клик сразу ставит их на стол.")
                        .font(.system(size: 13)).foregroundStyle(Ink.faint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Playback()
        }
        .padding(14)
    }
}

private struct DisplayMap: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accent) private var accent

    var body: some View {
        let displays = model.engine.displays
        let current = model.display
        VStack(spacing: 10) {
            GeometryReader { geo in
                let all = displays.map(\.frame).reduce(CGRect.null) { $0.union($1) }
                let scale = all.isNull ? 1 : min(geo.size.width / all.width, geo.size.height / all.height)
                let dx = (geo.size.width - all.width * scale) / 2, dy = (geo.size.height - all.height * scale) / 2
                ForEach(displays) { d in
                    let on = d.id == current?.id
                    // У AppKit ось Y направлена вверх, у SwiftUI вниз.
                    let x = dx + (d.frame.minX - all.minX) * scale, y = dy + (all.maxY - d.frame.maxY) * scale
                    Button { model.displayPicked(d.id) } label: {
                        Group {
                            if let item = model.engine.wallpaper(on: d.id) {
                                Cover(item: item, file: model.library.fileURL(for: item)).id(item.id)
                            } else {
                                Color.white.opacity(0.06).overlay {
                                    Text("Нет обоев").font(.system(size: 12)).foregroundStyle(Ink.faint)
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(on && displays.count > 1 ? accent : .white.opacity(0.14), lineWidth: on && displays.count > 1 ? 2.5 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(d.name)
                    .frame(width: max(20, d.frame.width * scale - 4), height: max(14, d.frame.height * scale - 4))
                    .offset(x: x + 2, y: y + 2)
                }
            }
            .frame(height: 164)

            if let current {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1)
                        Text(status(current)).font(.system(size: 12)).foregroundStyle(Ink.faint).lineLimit(1)
                    }
                    Spacer()
                    if model.engine.wallpaper(on: current.id) != nil {
                        IconButton(icon: "xmark", label: "Убрать обои с этого дисплея", size: 28) { model.engine.clear(current.id) }
                    }
                }
            }
        }
    }

    private func status(_ d: Display) -> String {
        guard let item = model.engine.wallpaper(on: d.id) else { return "Обычный фон macOS" }
        return model.engine.reasons[d.id]?.text ?? item.title
    }
}

private struct Details: View {
    let item: Wallpaper
    @EnvironmentObject var model: AppModel
    @Environment(\.accent) private var accent
    @State private var name = ""
    @State private var category = ""

    var body: some View {
        let local = item.fileName != nil
        let progress = model.downloads[item.id]
        let isSet = model.display.map { model.engine.wallpaper(on: $0.id)?.id == item.id } ?? false
        VStack(alignment: .leading, spacing: 12) {
            Rectangle().fill(Ink.line).frame(height: 1)
            HStack(alignment: .top) {
                if local {
                    TextField("", text: $name, axis: .vertical)
                        .textFieldStyle(.plain).lineLimit(1...3)
                        .onSubmit { model.library.rename(item.id, to: name); NSApp.keyWindow?.makeFirstResponder(nil) }
                        .help("Нажми, чтобы переименовать").accessibilityLabel("Название")
                } else {
                    Text(item.title).lineLimit(3)
                }
                Spacer(minLength: 4)
                IconButton(icon: model.library.isFavorite(item.id) ? "heart.fill" : "heart",
                           label: "Избранное", active: model.library.isFavorite(item.id), size: 28) { model.library.toggleFavorite(item) }
            }
            .font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.text)

            VStack(spacing: 7) {
                row("Разрешение", item.resolutionText)
                row("Размер", item.sizeText)
                row("Длина", item.durationText)
                if local { row("Звук", item.hasSound ? "Есть" : "Нет") }
                if local {
                    HStack {
                        Text("Категория").foregroundStyle(Ink.faint)
                        Spacer()
                        TextField("", text: $category, prompt: Text("Добавить").foregroundStyle(accent))
                            .textFieldStyle(.plain).multilineTextAlignment(.trailing).foregroundStyle(Ink.text)
                            .onSubmit { model.setCategory(item, to: category); NSApp.keyWindow?.makeFirstResponder(nil) }
                            .help("Впиши категорию и нажми Return").accessibilityLabel("Категория")
                    }
                } else if let category = item.category { row("Категория", category) }
            }
            .font(.system(size: 12))

            VStack(spacing: 8) {
                if let progress {
                    ZStack {
                        GeometryReader { g in accent.opacity(0.35).frame(width: g.size.width * progress) }
                        Text("Скачиваю \(Int(progress * 100)) %").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.text)
                    }
                    .frame(height: 38).background(Ink.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    Button("Отменить") { model.cancelDownload(item.id) }.buttonStyle(FilledButton())
                } else {
                    Button(isSet ? "Стоит на этом дисплее" : local ? "Установить" : "Скачать и установить") { model.apply(item) }
                        .buttonStyle(FilledButton(kind: isSet ? .quiet : .primary)).disabled(isSet)
                    if model.engine.displays.count > 1 {
                        Button("На все дисплеи") { model.apply(item, everywhere: true) }.buttonStyle(FilledButton())
                    }
                    if local {
                        HStack(spacing: 8) {
                            Button("В Finder") {
                                if let url = model.library.fileURL(for: item) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            }.buttonStyle(FilledButton())
                            Button("В Корзину") { model.delete(item) }.buttonStyle(FilledButton(kind: .danger))
                        }
                    } else {
                        Button("Только скачать") { model.download(item) }.buttonStyle(FilledButton())
                    }
                }
            }
            .padding(.top, 4)
        }
        .onAppear { name = item.title; category = item.category ?? "" }
        .onChange(of: item.category) { _, new in category = new ?? "" }
        .onChange(of: item.title) { _, new in name = new }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundStyle(Ink.faint)
            Spacer()
            Text(value).foregroundStyle(Ink.text).multilineTextAlignment(.trailing).monospacedDigit()
        }
    }
}

private struct Playback: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let s = model.engine.settings
        HStack(spacing: 10) {
            IconButton(icon: model.engine.userPaused ? "play.fill" : "pause.fill",
                       label: model.engine.userPaused ? "Продолжить" : "Пауза", size: 32) { model.engine.togglePause() }
            IconButton(icon: s.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                       label: s.muted ? "Включить звук" : "Выключить звук", size: 32) { model.engine.update { $0.muted.toggle() } }
            Slider01(label: "Громкость", value: s.muted ? 0 : Double(s.volume)) { v in
                model.engine.update { $0.volume = Float(v); $0.muted = v < 0.01 }
            }
        }
    }
}
