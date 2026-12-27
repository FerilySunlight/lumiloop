import SwiftUI

struct SettingsPanel: View {
    @EnvironmentObject var model: AppModel
    @State private var address = ""
    @State private var error: String?
    @State private var checking = false

    var body: some View {
        let s = model.engine.settings
        ZStack {
            Color.black.opacity(0.55).onTapGesture { model.showSettings = false }
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Настройки").font(.system(size: 19, weight: .semibold)).foregroundStyle(Ink.text)
                    Spacer()
                    IconButton(icon: "xmark", label: "Закрыть", size: 28) { model.showSettings = false }
                        .keyboardShortcut(.cancelAction)
                }
                VStack(alignment: .leading, spacing: 13) {
                    Caption("Воспроизведение")
                    SwitchRow(title: "Пауза, когда стол закрыт окнами", note: "Экономит заряд: обои всё равно не видно", on: s.pauseWhenCovered) { v in
                        model.engine.update { $0.pauseWhenCovered = v }
                    }
                    SwitchRow(title: "Пауза при заряде 20 % и ниже", on: s.pauseOnLowBattery) { v in model.engine.update { $0.pauseOnLowBattery = v } }
                    SwitchRow(title: "Пауза при работе от батареи", on: s.pauseOnBattery) { v in model.engine.update { $0.pauseOnBattery = v } }
                    SwitchRow(title: "Запускать при входе в систему", on: model.launchAtLogin) { model.setLaunchAtLogin($0) }
                }
                Rectangle().fill(Ink.line).frame(height: 1)
                VStack(alignment: .leading, spacing: 10) {
                    Caption("Мой сервер")
                    Text("1. Подготовь папку: приложение добавит в неё список и обложки.\n2. Загрузи всю папку на сервер.\n3. Впиши ссылку, по которой она открывается.")
                        .font(.system(size: 12)).lineSpacing(3).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
                    InputBox(prompt: "https://example.com/wallpapers", text: $address) { EmptyView() } trailing: { EmptyView() }
                    if let error { Text(error).font(.system(size: 12)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.52)) }
                    if let url = model.serverURL, address == url.absoluteString {
                        Button("Отключить сервер") { model.disconnectServer(); address = "" }.buttonStyle(FilledButton())
                    } else {
                        Button(checking ? "Проверяю…" : "Подключить") { connect() }
                            .buttonStyle(FilledButton(kind: .primary))
                            .disabled(checking || address.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Rectangle().fill(Ink.line).frame(height: 1)
                HStack(spacing: 8) {
                    Button("Подготовить папку") { model.prepareForServer() }.buttonStyle(FilledButton())
                    Button("Открыть папку") { NSWorkspace.shared.open(model.paths.videos) }.buttonStyle(FilledButton())
                }
            }
            .padding(22).frame(width: 430)
            .background(Color(red: 0.12, green: 0.115, blue: 0.135), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.line))
            .shadow(color: .black.opacity(0.5), radius: 40, y: 16)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear { address = model.serverURL?.absoluteString ?? "" }
        .onChange(of: address) { _, _ in error = nil }
    }

    private func connect() {
        checking = true
        Task {
            error = await model.connectServer(address)
            checking = false
            if error == nil {
                model.section = .server
                model.showSettings = false
            }
        }
    }
}
