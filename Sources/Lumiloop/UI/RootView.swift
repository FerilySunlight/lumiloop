import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State private var dropping = false

    var body: some View {
        let accent = model.mood.accent
        HStack(spacing: 0) {
            Sidebar().frame(width: 248).disabled(model.showSettings)
            Gallery()
                .background(Color.black.opacity(0.28))
                .disabled(model.showSettings)
            Inspector().frame(width: 288).disabled(model.showSettings)
        }
        .background { Backdrop(image: model.mood.backdrop) }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(accent, style: StrokeStyle(lineWidth: 2.5, dash: [9, 7]))
                    .background(Color.black.opacity(0.6))
                    .overlay { Text("Отпусти, чтобы добавить").font(.system(size: 19, weight: .semibold)).foregroundStyle(Ink.text) }
                    .padding(10).allowsHitTesting(false)
            }
        }
        .overlay { if model.showSettings { SettingsPanel().transition(.opacity) } }
        .overlay(alignment: .bottom) {
            if let text = model.importStatus ?? model.toast {
                Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.text)
                    .padding(.horizontal, 16).frame(height: 36)
                    .background(Color(red: 0.16, green: 0.155, blue: 0.175), in: Capsule())
                    .overlay(Capsule().strokeBorder(Ink.line))
                    .padding(.bottom, 22).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.showSettings)
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .animation(.easeOut(duration: 0.12), value: dropping)
        .environment(\.accent, accent)
        .environment(\.colorScheme, .dark)
        .tint(accent)
        .ignoresSafeArea()
        .dropDestination(for: URL.self) { urls, _ in
            model.importVideos(urls.filter(\.isFileURL))
            urls.filter { !$0.isFileURL }.forEach { model.downloadLink($0.absoluteString) }
            return true
        } isTargeted: { dropping = $0 }
    }
}

/// Окно подхватывает цвета обоев: крошечная картинка, растянутая и размытая.
private struct Backdrop: View {
    let image: CGImage?
    var body: some View {
        Ink.base.overlay {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    .blur(radius: 70, opaque: true).saturation(1.25).opacity(0.34)
            }
        }
        .overlay(Color.black.opacity(0.18))
        .clipped()
        .drawingGroup()
    }
}
