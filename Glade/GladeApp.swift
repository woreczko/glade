import AppKit
import SwiftUI
import Combine
import Sparkle
import ServiceManagement

/// Sparkle: checks GitHub for a newer Glade, shows what changed, installs it and restarts.
enum Updates {
    static let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    static var updater: SPUUpdater { controller.updater }

    static func check() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }
}

@main
enum GladeMain {
    static let delegate = AppDelegate()

    /// Running under the unit tests: start nothing, show nothing, save nothing.
    static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static func main() {
        let app = NSApplication.shared
        if isTesting {
            app.setActivationPolicy(.prohibited)
            app.run()
            return
        }
        migrateFromPolana()
        app.delegate = delegate
        // In the Dock like the old Launchpad, or only in the menu bar.
        app.setActivationPolicy(Prefs.shared.showInDock ? .regular : .accessory)
        app.run()
    }
}

/// Borderless settings panel that can still take the keyboard.
/// The app used to be called Polana: bring its settings and icon layout over, once.
private func migrateFromPolana() {
    let d = UserDefaults.standard
    guard !d.bool(forKey: "migratedFromPolana") else { return }
    d.set(true, forKey: "migratedFromPolana")
    if let old = UserDefaults.standard.persistentDomain(forName: "pl.polana.Polana") {
        for (key, value) in old where d.object(forKey: key) == nil { d.set(value, forKey: key) }
        // Polana started at login: keep that for Glade.
        try? SMAppService.mainApp.register()
    }
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let oldDir = support.appendingPathComponent("Polana"), newDir = support.appendingPathComponent("Glade")
    if FileManager.default.fileExists(atPath: oldDir.path), !FileManager.default.fileExists(atPath: newDir.path) {
        try? FileManager.default.copyItem(at: oldDir, to: newDir)
    }
}

final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let prefs = Prefs.shared
    let store = LayoutStore()
    lazy var launcher = LauncherController(store: store, prefs: prefs)

    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    let keyTap = LaunchKeyTap()
    private var settingsWindow: NSPanel?
    private var cornerMonitor: Any?
    private var cornerArmed = true
    private var recentItems: [NSMenuItem] = []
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
        _ = Updates.controller
        buildMainMenu()
        buildStatusItem()
        store.sortMode = prefs.sortMode
        store.extraSources = prefs.extraSources
        applyAppearance()
        store.refresh()
        launcher.onOpenSettings = { [weak self] in self?.openSettings() }
        launcher.prewarm()
        Reports.shared.start()
        if let mode = Welcome.pending() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showWelcome(mode) }
        }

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
        prefs.$shortcut
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyHotKey() }
            .store(in: &cancellables)
        prefs.$showMenuBarIcon
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in self?.statusItem?.isVisible = on }
            .store(in: &cancellables)
        AppIconSwitcher.apply(prefs.appIcon)
        prefs.$showInDock
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { on in NSApp.setActivationPolicy(on ? .regular : .accessory) }
            .store(in: &cancellables)
        prefs.$appIcon
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] choice in
                AppIconSwitcher.apply(choice)
                // Glade is in its own grid too: draw its cell again with the new picture.
                CellRenderer.shared.clear()
                self?.launcher.prewarm()
            }
            .store(in: &cancellables)
        prefs.$appearance
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyAppearance() }
            .store(in: &cancellables)
        prefs.$extraSources
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] paths in
                self?.store.extraSources = paths
                self?.store.refreshInBackground(force: true) {}
            }
            .store(in: &cancellables)
        // Window mode or background picked in settings: show it right away.
        Publishers.Merge3(prefs.$displayMode.map { _ in () }, prefs.$background.map { _ in () },
                          prefs.$hideDock.map { _ in () })
            .dropFirst(3)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.launcher.reopen() }
            .store(in: &cancellables)
        prefs.$hotCorner
            .receive(on: DispatchQueue.main)
            .sink { [weak self] corner in self?.setHotCorner(corner) }
            .store(in: &cancellables)

        // New apps installed while Glade is closed show up on the next open,
        // and the wallpaper is recomputed when the desktop picture changes.
        if !launchedAsLoginItem { launcher.show() }
    }

    /// Clicking Glade in the Dock or opening it again toggles the grid.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if settingsWindow?.isVisible == true && !launcher.isShowing {
            settingsWindow?.makeKeyAndOrderFront(nil)
            return false
        }
        launcher.toggle()
        return false
    }

    /// Right click on Glade in the Dock.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: L("Ustawienia…"), action: #selector(openSettings), keyEquivalent: "").target = self
        return menu
    }

    // MARK: - Actions

    @objc func showLauncher() { launcher.show() }

    @objc func openWelcome() { showWelcome(.full) }
    @objc func reportBug() { Reports.askManual() }
    @objc func sendFeedback() { Reports.askFeedback() }

    private var welcomeWindow: NSPanel?

    func showWelcome(_ mode: WelcomeView.Mode) {
        welcomeWindow?.close()
        let host = NSHostingView(rootView: WelcomeView(mode: mode, close: { [weak self] in
            Welcome.markSeen()
            self?.welcomeWindow?.close()
            self?.welcomeWindow = nil
        }))
        host.frame = NSRect(x: 0, y: 0, width: 560, height: 470)
        let panel = SettingsPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: launcher.launcherLevel.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let f = (NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: f.midX - 280, y: f.midY - 235))
        }
        welcomeWindow = panel
        // Glade runs in the background: bring the card forward even though the app is not active.
        NSApp.unhide(nil)
        NSApp.activate()
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    @objc func checkForUpdates() {
        launcher.hide(animated: false)
        Updates.check()
    }

    @objc func refreshApps() {
        IconCache.shared.clear()
        CellRenderer.shared.clear()
        store.refresh()
        launcher.prewarm()
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let host = NSHostingView(rootView: SettingsView(prefs: prefs, store: store, controller: launcher,
                                                            onClose: { [weak self] in self?.closeSettings() },
                                                            onResize: { [weak self] h in self?.resizeSettings(to: h) }))
            host.frame = NSRect(x: 0, y: 0, width: 400, height: SettingsTab.general.height)
            let panel = SettingsPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
            panel.contentView = host
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.becomesKeyOnlyIfNeeded = false
            panel.hidesOnDeactivate = false
            settingsWindow = panel
            launcher.companionWindow = panel
        }
        guard let panel = settingsWindow else { return }
        // Over the launcher when it is open, like LaunchOS; on its own otherwise.
        panel.level = NSWindow.Level(rawValue: launcher.launcherLevel.rawValue + 1)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame, !panel.isVisible {
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: f.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    /// The window fits the open tab (as much as the screen allows); keep the top edge where it is.
    private func resizeSettings(to wanted: CGFloat) {
        guard let panel = settingsWindow else { return }
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let height = min(wanted, visible.height - 40)
        guard abs(height - panel.frame.height) > 0.5 else { return }
        var f = panel.frame
        f.origin.y += f.height - height
        f.size.height = height
        if f.minY < visible.minY + 20 { f.origin.y = visible.minY + 20 }
        panel.setFrame(f, display: true, animate: true)
    }

    private func closeSettings() {
        settingsWindow?.orderOut(nil)
        // Throw the view away: its key monitor and timer must not outlive the window.
        settingsWindow?.contentView = nil
        settingsWindow = nil
        launcher.regainFocus()
    }

    private func applyAppearance() {
        switch prefs.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func applyHotKey() {
        hotKey?.unregister()
        hotKey = nil
        guard let s = prefs.shortcut else { return }
        hotKey = HotKey(keyCode: s.keyCode, modifiers: s.modifiers) { [weak self] in
            self?.launcher.toggle()
        }
    }

    // MARK: - Hot corner

    /// Watching the pointer needs no permission; fires once per visit to the corner.
    private func setHotCorner(_ corner: HotCorner) {
        if let cornerMonitor { NSEvent.removeMonitor(cornerMonitor) }
        cornerMonitor = nil
        guard corner != .off else { return }
        cornerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.checkCorner()
        }
    }

    private func checkCorner() {
        let p = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return }
        let f = screen.frame, edge: CGFloat = 3
        let left = p.x <= f.minX + edge, right = p.x >= f.maxX - edge - 1
        let bottom = p.y <= f.minY + edge, top = p.y >= f.maxY - edge - 1
        let inCorner: Bool
        switch prefs.hotCorner {
        case .off: inCorner = false
        case .topLeft: inCorner = top && left
        case .topRight: inCorner = top && right
        case .bottomLeft: inCorner = bottom && left
        case .bottomRight: inCorner = bottom && right
        }
        guard inCorner else { cornerArmed = true; return }
        guard cornerArmed else { return }
        let flags = NSEvent.modifierFlags
        let needed: NSEvent.ModifierFlags? = [nil, .command, .option, .control, .shift][min(4, max(0, prefs.hotCornerModifier))]
        if let needed, !flags.contains(needed) { return }
        cornerArmed = false
        launcher.toggle()
    }

    // MARK: - Recent apps in the menu bar menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        recentItems.forEach { menu.removeItem($0) }
        recentItems = []
        let recent = store.allVisibleApps
            .filter { $0.lastOpened != nil }
            .sorted { ($0.lastOpened ?? .distantPast) > ($1.lastOpened ?? .distantPast) }
            .prefix(6)
        guard !recent.isEmpty else { return }
        var index = 0
        let header = NSMenuItem.sectionHeader(title: L("Ostatnie"))
        menu.insertItem(header, at: index); index += 1
        recentItems.append(header)
        for app in recent {
            let item = NSMenuItem(title: app.name, action: #selector(openRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = app.url
            let icon = IconCache.shared.icon(for: app).copy() as! NSImage
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.insertItem(item, at: index); index += 1
            recentItems.append(item)
        }
        let sep = NSMenuItem.separator()
        menu.insertItem(sep, at: index)
        recentItems.append(sep)
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Menus

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "Glade")
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: L("Otwórz Glade"), action: #selector(showLauncher), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Odśwież listę aplikacji"), action: #selector(refreshApps), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Witaj w Glade…"), action: #selector(openWelcome), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Sprawdź aktualizacje…"), action: #selector(checkForUpdates), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Zgłoś błąd…"), action: #selector(reportBug), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Wyślij sugestię…"), action: #selector(sendFeedback), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Ustawienia…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Zakończ Glade"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        item.isVisible = prefs.showMenuBarIcon
        statusItem = item
    }

    /// Needed so copy and paste work in the search field and settings.
    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Glade")
        appMenu.addItem(withTitle: L("Ustawienia…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("Zakończ Glade"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: L("Edycja"))
        edit.addItem(withTitle: L("Cofnij"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("Powtórz"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("Wytnij"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Kopiuj"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Wklej"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Zaznacz wszystko"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        NSApp.mainMenu = main
    }
}
