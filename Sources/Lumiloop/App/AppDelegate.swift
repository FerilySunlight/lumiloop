import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var model: AppModel!
    private var window: NSWindow?
    private var status: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = AppModel()
        buildMainMenu()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "play.rectangle.on.rectangle", accessibilityDescription: "Lumiloop")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        // При автозапуске обои появляются молча, без окна.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        // Событие система присылает не всегда, поэтому запуск сразу после включения Mac тоже считаем автозапуском.
        let justBooted = model.launchAtLogin && ProcessInfo.processInfo.systemUptime < 120
        if !atLogin && !justBooted { openWindow() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openWindow()
        return false
    }

    // MARK: Окно

    /// Приложения нет в Dock, поэтому и сворачивать туда нечего: жёлтая кнопка прячет окно в строку меню.
    private final class MainWindow: NSWindow {
        override func miniaturize(_ sender: Any?) { close() }
    }

    @objc private func openWindow() {
        if window == nil {
            let w = MainWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 760),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Lumiloop"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(Ink.base)
            w.minSize = NSSize(width: 1040, height: 640)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("Main")
            window = w
        }
        // Интерфейс живёт, только пока окно открыто, чтобы в фоне не тратить память.
        if window?.contentView is NSHostingView<AnyView> == false {
            let host = NSHostingView(rootView: AnyView(RootView().environmentObject(model)))
            host.sizingOptions = []
            window?.contentView = host
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeFirstResponder(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentView = NSView()
        Task { await Thumbnails.shared.forget() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await model?.library.rescan() }
    }

    // MARK: Меню

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
        }
        add("Открыть Lumiloop", #selector(openWindow))
        menu.addItem(.separator())
        add(model.engine.userPaused ? "Продолжить" : "Пауза", #selector(togglePause))
        if model.rotator.canRotate { add("Следующие обои", #selector(nextWallpaper)) }
        add(model.engine.settings.muted ? "Включить звук" : "Выключить звук", #selector(toggleMute))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func togglePause() { model.engine.togglePause() }
    @objc private func nextWallpaper() { model.rotator.advance() }
    @objc private func toggleMute() { model.engine.update { $0.muted.toggle() } }
    @objc private func openSettings() { openWindow(); model.showSettings = true }
    @objc private func addVideos() { openWindow(); model.chooseVideos() }

    /// Без этого меню не работают ⌘C, ⌘V и ⌘Q.
    private func buildMainMenu() {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String, AnyObject?)]) {
            let menu = NSMenu(title: title)
            for (name, action, key, target) in items {
                let item = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
                item.target = target
            }
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        submenu("Lumiloop", [
            ("Настройки…", #selector(openSettings), ",", self),
            ("Скрыть Lumiloop", #selector(NSApplication.hide(_:)), "h", nil),
            ("Выйти", #selector(NSApplication.terminate(_:)), "q", nil)
        ])
        submenu("Файл", [
            ("Добавить видео…", #selector(addVideos), "o", self),
            ("Закрыть окно", #selector(NSWindow.performClose(_:)), "w", nil)
        ])
        submenu("Правка", [
            ("Отменить", Selector(("undo:")), "z", nil),
            ("Вырезать", #selector(NSText.cut(_:)), "x", nil),
            ("Скопировать", #selector(NSText.copy(_:)), "c", nil),
            ("Вставить", #selector(NSText.paste(_:)), "v", nil),
            ("Выбрать всё", #selector(NSText.selectAll(_:)), "a", nil)
        ])
        NSApp.mainMenu = main
    }
}
