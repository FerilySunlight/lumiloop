import SwiftUI

/// Строка «вставь ссылку» и ход загрузок.
struct LinkBar: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accent) private var accent
    @State private var text = ""
    @State private var wrong = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            InputBox(prompt: "Вставь ссылку на видео", text: $text, submit: { start(text) }) {
                Image(systemName: "link").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.faint)
            } trailing: {
                Button(text.isEmpty ? "Вставить" : "Скачать") {
                    start(text.isEmpty ? NSPasteboard.general.string(forType: .string) ?? "" : text)
                }
                .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                .help(text.isEmpty ? "Скачать по ссылке из буфера обмена" : "Скачать в папку с обоями")
            }
            if wrong {
                Text("Это не ссылка. Она должна начинаться с https://").font(.system(size: 12)).foregroundStyle(Ink.soft).padding(.leading, 4)
            }
            ForEach(model.linkJobs) { JobRow(job: $0) }
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
        .onChange(of: text) { _, _ in wrong = false }
    }

    private func start(_ link: String) {
        if model.downloadLink(link) { text = ""; wrong = false } else { wrong = true }
    }
}

private struct JobRow: View {
    let job: AppModel.LinkJob
    @EnvironmentObject var model: AppModel
    @Environment(\.accent) private var accent

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(job.link.host ?? job.link.absoluteString).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1)
                Text(status).font(.system(size: 12)).monospacedDigit().lineLimit(2)
                    .foregroundStyle(job.error == nil ? Ink.soft : Color(red: 1, green: 0.55, blue: 0.52))
            }
            Spacer(minLength: 4)
            if job.error != nil {
                IconButton(icon: "arrow.clockwise", label: "Повторить", size: 26) { model.downloadLink(job.link.absoluteString) }
            }
            IconButton(icon: "xmark", label: job.error == nil ? "Отменить" : "Убрать", size: 26) { model.dismissLink(job.id) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(alignment: .leading) {
            GeometryReader { g in accent.opacity(0.2).frame(width: g.size.width * progress) }
        }
        .background(Ink.fill)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .animation(.easeOut(duration: 0.2), value: progress)
    }

    private var progress: Double {
        guard job.error == nil else { return 0 }
        switch job.stage {
        case .starting: return 0
        case .downloading(let value): return min(1, value)
        case .converting: return 1
        }
    }

    private var status: String {
        if let error = job.error { return error }
        switch job.stage {
        case .starting: return "Ищу видео…"
        case .downloading(let value): return "Скачиваю, \(Int(value * 100)) %"
        case .converting: return "Преобразую для macOS…"
        }
    }
}
