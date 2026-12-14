import AppKit
import SwiftUI
import Combine

@main
enum PolanaMain {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let prefs = Prefs.shared
    let store = LayoutStore()
    lazy var launcher = LauncherController(store: store, prefs: prefs)

    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    let keyTap = LaunchKeyTap()
    private var settingsWindow: NSWindow?
    private var launchedAsLoginItem = false
    private var cancellables = Set<AnyCancellable>()

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventID == AEEventID(kAEOpenApplication),
           event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) {
            launchedAsLoginItem = true
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        buildStatusItem()
        store.refresh()
        launcher.onOpenSettings = { [weak self] in self?.openSettings() }
        launcher.prewarm()

        // Grid size, icon size or names changed: redraw the icon bitmaps in the background.
        Publishers.MergeMany(
            prefs.$columns.map { _ in () }.eraseToAnyPublisher(),
            prefs.$rows.map { _ in () }.eraseToAnyPublisher(),
            prefs.$iconScale.map { _ in () }.eraseToAnyPublisher(),
            prefs.$showNames.map { _ in () }.eraseToAnyPublisher()
        )
        .dropFirst(4)
        .debounce(for: .milliseconds(250), scheduler: DispatchQueue.main)
        .sink { [weak self] in self?.launcher.prewarm() }
        .store(in: &cancellables)

        applyHotKey()
        keyTap.onPress = { [weak self] in self?.launcher.toggle() }
        if prefs.systemKey { keyTap.enable() }
        prefs.$systemKey
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in on ? self?.keyTap.enable() : self?.keyTap.disable() }
            .store(in: &cancellables)
        prefs.$hotKeyPreset
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyHotKey() }
            .store(in: &cancellables)

        // New apps installed while Polana is closed show up on the next open,
        // and the wallpaper is recomputed when the desktop picture changes.
        if !launchedAsLoginItem { launcher.show() }
    }

    /// Clicking Polana in the Dock or opening it again toggles the grid.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if settingsWindow?.isVisible == true && !launcher.isShowing {
            settingsWindow?.makeKeyAndOrderFront(nil)
            return false
        }
        launcher.toggle()
        return false
    }

    // MARK: - Actions

    @objc func showLauncher() { launcher.show() }

    @objc func refreshApps() {
        IconCache.shared.clear()
        CellRenderer.shared.clear()
        store.refresh()
        launcher.prewarm()
    }

    @objc func openSettings() {
        launcher.hide(animated: false)
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(prefs: prefs, store: store))
            let window = NSWindow(contentViewController: controller)
            window.title = "Ustawienia Polany"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func applyHotKey() {
        hotKey?.unregister()
        hotKey = nil
        let preset = HotKeyPreset.all[prefs.hotKeyPreset]
        guard let code = preset.keyCode else { return }
        hotKey = HotKey(keyCode: code, modifiers: preset.modifiers) { [weak self] in
            self?.launcher.toggle()
        }
    }

    // MARK: - Menus

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "Polana")
        let menu = NSMenu()
        menu.addItem(withTitle: "Otwórz Polanę", action: #selector(showLauncher), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Odśwież listę aplikacji", action: #selector(refreshApps), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Ustawienia…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Zakończ Polanę", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    /// Needed so copy and paste work in the search field and settings.
    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Polana")
        appMenu.addItem(withTitle: "Ustawienia…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Zakończ Polanę", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edycja")
        edit.addItem(withTitle: "Cofnij", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Powtórz", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Wytnij", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopiuj", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Wklej", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Zaznacz wszystko", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        NSApp.mainMenu = main
    }
}
