import os
import AppKit
import SwiftUI
import Combine
import CoreImage

/// Borderless full-screen panel that can still take keyboard focus.
final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Everything the SwiftUI view needs to draw the current moment.
final class LauncherState: ObservableObject {
    @Published var query = ""
    @Published var page = 0
    @Published var scrollOffset: CGFloat = 0
    @Published var shown = false
    @Published var selected = 0
    /// Arrow keys on the grid (no search): the highlighted entry, as an index into all entries.
    @Published var gridSelection: Int?
    /// ⌘-click picks several icons; dragging one of them takes them all.
    @Published var picked: Set<String> = []
    @Published var draggingID: String?
    @Published var dragPoint: CGPoint = .zero
    @Published var background: NSImage?
    @Published var focusTick = 0
    /// Bumped when sharper cell bitmaps are ready, so the grid swaps them in.
    @Published var renderTick = 0
    @Published var mergeTargetID: String?
    @Published var openFolderID: String?
    @Published var renameFolder = false
    @Published var folderDragID: String?
    @Published var folderDragPoint: CGPoint = .zero
    @Published var folderDragOutside = false
    @Published var optionHeld = false
    @Published var windowMode = false
    var screenSize = CGSize(width: 1440, height: 900)
}

final class LauncherController: NSObject, NSWindowDelegate {
    let store: LayoutStore
    let prefs: Prefs
    let state = LauncherState()
    var onOpenSettings: (() -> Void)?
    /// A window that may take focus without closing the launcher (the settings panel).
    weak var companionWindow: NSWindow?
    var launcherLevel: NSWindow.Level { panel.level }

    private var panel: LauncherPanel!
    private var keyMonitor: Any?
    private var scrollMonitor: Any?
    private var scrollAccum: CGFloat = 0
    private var scrollVelocity: CGFloat = 0
    private var lastScrollTime: TimeInterval = 0
    private var wheelLockedUntil = Date.distantPast
    private var lastHidden = Date.distantPast
    /// Hidden a while: the grid's views are let go (most of Glade's memory); the icon bitmaps stay,
    /// so the next open is still instant.
    private var sleepTimer: Timer?
    static var sleepAfter: TimeInterval {
        let custom = UserDefaults.standard.double(forKey: "sleepAfterSeconds")
        return custom > 0 ? custom : 180
    }
    private var backgroundTaken: [CGDirectDisplayID: Date] = [:]
    private var edgeTimer: Timer?
    private var edgeDirection = 0
    private var suppressAutoHide = false
    private var flagsMonitor: Any?
    private var backgrounds: [CGDirectDisplayID: NSImage] = [:]
    private var mergeTimer: Timer?
    private var mergeCandidate: String?

    init(store: LayoutStore, prefs: Prefs) {
        self.store = store
        self.prefs = prefs
        super.init()
        makePanel()
        NotificationCenter.default.addObserver(forName: CellRenderer.didRender, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.renderTick += 1 }
        }
    }

    var isShowing: Bool { panel.isVisible && state.shown }

    var pageCount: Int {
        let perPage = max(1, prefs.columns * prefs.rows)
        return max(1, Int(ceil(Double(store.entries.count) / Double(perPage))))
    }

    func results() -> [AppItem] {
        let pool = prefs.showHiddenInSearch ? store.allVisibleApps + store.hiddenItems : store.allVisibleApps
        return AppSearch.filter(pool, query: state.query)
    }

    // MARK: - Show / hide

    func toggle() {
        isShowing ? hide() : show()
    }

    /// Who asked for the current event: a real key or click comes from the hardware (pid 0 or
    /// WindowServer); one posted by a program (automation, remote control) carries its pid.
    static func describeCurrentEvent() -> String {
        guard let e = NSApp.currentEvent else { return "no event (menu or code)" }
        let pid = e.cgEvent.map { Int($0.getIntegerValueField(.eventSourceUnixProcessID)) } ?? -1
        let who = pid <= 0 ? "hardware" : (NSRunningApplication(processIdentifier: pid_t(pid))?.localizedName
            ?? ProcessInfo.processName(pid) ?? "pid \(pid)")
        let what = e.type == .keyDown || e.type == .keyUp ? "key \(e.keyCode)" : "\(e.type.rawValue == 2 ? "click" : "event \(e.type.rawValue)") x\(e.type == .leftMouseUp || e.type == .leftMouseDown ? e.clickCount : 0)"
        return "\(what) from \(who) (pid \(pid))"
    }

    private var shownAt = Date.distantPast

    func show() {
        shownAt = Date()
        let mouse = NSEvent.mouseLocation
        let mouseScreen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
        let chosen = prefs.screen == .main ? NSScreen.screens.first : mouseScreen
        guard let screen = chosen ?? NSScreen.main else { return }

        // Show what we already know at once; pick up newly installed apps a moment later.
        store.refreshInBackground { [weak self] in
            guard let self else { return }
            if self.state.page > self.pageCount - 1 { self.state.page = self.pageCount - 1 }
            // Asleep again by the time the scan ended: leave the bitmaps trimmed.
            if self.panel.contentView != nil { self.prewarm(for: screen) }
        }
        let away = Date().timeIntervalSince(lastHidden)
        if prefs.returnAfter == 0 || (prefs.returnAfter > 0 && away > Double(prefs.returnAfter) * 60) {
            state.page = 0
        }
        state.page = min(state.page, pageCount - 1)
        state.query = ""
        state.selected = 0
        state.gridSelection = nil
        state.picked = []
        state.scrollOffset = 0
        state.draggingID = nil
        state.openFolderID = nil
        state.folderDragID = nil
        cancelMerge()
        state.optionHeld = false
        let frame = launcherFrame(on: screen)
        state.windowMode = prefs.displayMode == .window
        state.screenSize = frame.size

        sleepTimer?.invalidate()
        sleepTimer = nil
        if panel.contentView == nil {
            attachContent()
            prewarm(for: screen)
        }
        applyLevel()
        panel.setFrame(frame, display: false)
        updateBackground(for: screen)
        state.shown = false
        panel.makeKeyAndOrderFront(nil)
        installMonitors()

        DispatchQueue.main.async {
            withAnimation(.smooth(duration: 0.3)) { self.state.shown = true }
            self.state.focusTick += 1
        }
    }

    func hide(animated: Bool = true) {
        guard panel.isVisible else { return }
        removeMonitors()
        disarmEdge()
        lastHidden = Date()
        withAnimation(.easeIn(duration: animated ? 0.15 : 0)) { state.shown = false }
        let finish = { [weak self] in
            guard let self, !self.state.shown else { return }
            self.panel.orderOut(nil)
            let otherWindows = NSApp.windows.contains {
                $0 !== self.panel && $0.isVisible && ($0.styleMask.contains(.titled) || $0 is SettingsPanel)
            }
            if !otherWindows && NSApp.isActive { NSApp.hide(nil) }
            self.scheduleSleep()
        }
        if animated {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: finish)
        } else {
            finish()
        }
    }

    /// Full screen, or a large centered window like LaunchOS's window mode.
    private func launcherFrame(on screen: NSScreen) -> NSRect {
        guard prefs.displayMode == .window else { return screen.frame }
        let v = screen.visibleFrame
        let w = (v.width * 0.78).rounded(), h = (v.height * 0.84).rounded()
        return NSRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h)
    }

    /// Apply a look change right away: close and open again.
    /// Above the Dock (covers it) or just under it, so the Dock stays usable.
    func applyLevel() {
        let key: CGWindowLevelKey = prefs.hideDock ? .mainMenuWindow : .dockWindow
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(key)) + (prefs.hideDock ? 1 : -1))
        companionWindow?.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
    }

    func reopen() {
        applyLevel()
        guard isShowing, let screen = panel.screen ?? NSScreen.main else { return }
        let frame = launcherFrame(on: screen)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
            state.windowMode = prefs.displayMode == .window
            state.screenSize = frame.size
        }
        panel.setFrame(frame, display: true, animate: false)
        backgroundTaken = [:]
        updateBackground(for: screen)
    }

    func restart() { Self.relaunch() }

    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.6; /usr/bin/open \"\(path)\""]
        try? task.run()
        NSApp.terminate(nil)
    }

    func setSort(_ mode: SortMode) {
        prefs.sortMode = mode
        withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) { store.sortMode = mode }
        go(to: 0)
    }

    func reorganize() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.88)) {
            prefs.sortMode = .custom
            store.sortMode = .custom
            store.reorganizeByName()
        }
        go(to: 0)
    }

    func windowDidResignKey(_ notification: Notification) {
        guard isShowing, !suppressAutoHide, state.draggingID == nil else { return }
        if companionWindow?.isVisible == true { return }
        hide()
    }

    /// Settings closed while the launcher is still up: give it the keyboard back.
    func regainFocus() {
        if isShowing { panel.makeKey() }
    }

    func backgroundTapped() {
        if prefs.clickEmptyToClose { hide() }
    }

    // MARK: - App actions

    func launch(_ item: AppItem) {
        let since = Date().timeIntervalSince(shownAt)
        let cause = Self.describeCurrentEvent()
        let log = Logger(subsystem: "pl.glade.Glade", category: "launch")
        // A click that lands in the first moments after opening was meant for whatever was under
        // the pointer before Glade appeared, not for this icon.
        if let e = NSApp.currentEvent, e.type == .leftMouseUp || e.type == .leftMouseDown, since < 0.35 {
            log.notice("Ignored launch of \(item.name, privacy: .public) \(since, format: .fixed(precision: 2))s after opening, \(cause, privacy: .public)")
            return
        }
        store.markSeen(item.id)
        log.notice("Launch \(item.name, privacy: .public) \(since, format: .fixed(precision: 1))s after opening, \(cause, privacy: .public)")
        NSWorkspace.shared.openApplication(at: item.url, configuration: NSWorkspace.OpenConfiguration())
        hide()
    }

    /// ⌘-click: add the icon to the picked group, or take it out.
    func togglePicked(_ entry: GridEntry) {
        if state.picked.contains(entry.id) { state.picked.remove(entry.id) } else { state.picked.insert(entry.id) }
    }

    /// The entries that move with the one being dragged, in grid order.
    var dragGroup: [String] {
        guard let id = state.draggingID else { return [] }
        guard state.picked.count > 1, state.picked.contains(id) else { return [id] }
        return store.entries.map(\.id).filter { state.picked.contains($0) }
    }

    /// Click on a grid entry: launch the app or open the folder.
    func activate(_ entry: GridEntry) {
        state.picked = []
        switch entry {
        case .app(let a): launch(a)
        case .folder(let f): openFolder(f.id)
        }
    }

    // MARK: - Folders

    func openFolder(_ id: String, rename: Bool = false) {
        state.renameFolder = rename
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { state.openFolderID = id }
    }

    func closeFolder() {
        guard state.openFolderID != nil else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
            state.openFolderID = nil
            state.folderDragID = nil
        }
        state.renameFolder = false
        state.focusTick += 1
    }

    func dissolveFolder(_ id: String) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { store.dissolveFolder(id) }
    }

    func addToFolder(_ item: AppItem, folderID: String) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { store.addToFolder(item.id, folderID: folderID) }
        go(to: state.page)
    }

    func removeFromFolder(_ item: AppItem, folderID: String) {
        closeFolder()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { store.removeFromFolder(item.id, folderID: folderID) }
    }

    func folderDragChanged(_ app: AppItem, folder: FolderItem, at point: CGPoint, metrics fm: FolderMetrics) {
        if state.folderDragID == nil { state.folderDragID = app.id }
        state.folderDragPoint = point
        let outside = !fm.isInside(point)
        if outside != state.folderDragOutside {
            withAnimation(.easeOut(duration: 0.15)) { state.folderDragOutside = outside }
        }
        guard !outside else { return }
        let target = min(fm.slot(at: point), folder.apps.count - 1)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
            store.moveInFolder(app.id, folderID: folder.id, to: target)
        }
    }

    /// Dropped outside the panel: the app leaves the folder and lands right after it.
    func folderDragEnded(folder: FolderItem) {
        guard let id = state.folderDragID else { return }
        let outside = state.folderDragOutside
        state.folderDragOutside = false
        if outside {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
                state.folderDragID = nil
                state.openFolderID = nil
            }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                store.removeFromFolder(id, folderID: folder.id)
            }
            state.focusTick += 1
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { state.folderDragID = nil }
            store.commit()
        }
    }

    func reveal(_ item: AppItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
        hide()
    }

    func hideApp(_ item: AppItem) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { store.hide(item.id) }
        if let id = state.openFolderID, !store.entries.contains(where: { $0.id == id }) { closeFolder() }
        go(to: state.page)
    }

    func trash(_ item: AppItem) {
        suppressAutoHide = true
        defer { suppressAutoHide = false }
        let alert = NSAlert()
        alert.messageText = L("Przenieść „%@” do Kosza?", item.name)
        alert.informativeText = L("Aplikację da się jeszcze odzyskać z Kosza.")
        alert.icon = IconCache.shared.icon(for: item)
        alert.addButton(withTitle: L("Przenieś do Kosza"))
        alert.addButton(withTitle: L("Anuluj"))
        alert.window.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        let answer = alert.runModal()
        panel.makeKey()
        guard answer == .alertFirstButtonReturn else { return }

        NSWorkspace.shared.recycle([item.url]) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.suppressAutoHide = true
                    let fail = NSAlert()
                    fail.messageText = L("Nie udało się przenieść „%@” do Kosza.", item.name)
                    fail.informativeText = error.localizedDescription + "\n\n" + L("Usuń ją w Finderze (może poprosić o hasło).")
                    fail.window.level = NSWindow.Level(rawValue: self.panel.level.rawValue + 1)
                    fail.runModal()
                    self.suppressAutoHide = false
                    self.panel.makeKey()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { self.store.refresh() }
                    self.go(to: self.state.page)
                }
            }
        }
    }

    // MARK: - Paging

    /// Critically damped spring: settles fast, never wobbles.
    private static func pageSpring(velocity: CGFloat = 0) -> Animation {
        .interpolatingSpring(mass: 1, stiffness: 240, damping: 31, initialVelocity: velocity)
    }

    func go(to page: Int, velocity: CGFloat = 0) {
        let target = max(0, min(page, pageCount - 1))
        // The spring's initial velocity is measured in "distances per second".
        let width = state.screenSize.width
        let current = -CGFloat(state.page) * width + state.scrollOffset
        let distance = -CGFloat(target) * width - current
        let relative = abs(distance) > 1 ? max(0, min(12, velocity / distance)) : 0
        withAnimation(Self.pageSpring(velocity: relative)) {
            state.page = target
            state.scrollOffset = 0
        }
    }

    /// Resistance when pulling past the first or last page.
    func rubberBand(_ x: CGFloat) -> CGFloat {
        let atStart = state.page == 0 && x > 0
        let atEnd = state.page == pageCount - 1 && x < 0
        return (atStart || atEnd) ? x * 0.3 : x
    }

    /// A quick flick turns the page even if it moved only a little; a slow drag needs half a screen.
    func finishSwipe(_ x: CGFloat, velocity: CGFloat) {
        let width = state.screenSize.width
        var target = state.page
        if x < -width * 0.5 || (velocity < -300 && x < -8) { target += 1 }
        else if x > width * 0.5 || (velocity > 300 && x > 8) { target -= 1 }
        go(to: target, velocity: velocity)
    }

    // MARK: - Dragging icons

    func dragChanged(_ entry: GridEntry, at point: CGPoint, metrics m: GridMetrics) {
        if state.draggingID == nil {
            // Moving icons by hand means a custom order from now on.
            if prefs.sortMode != .custom {
                store.adoptDisplayedOrder()
                prefs.sortMode = .custom
                store.sortMode = .custom
            }
            state.draggingID = entry.id
        }
        state.dragPoint = point
        let edge = m.side * 0.75
        if point.x < edge {
            cancelMerge()
            armEdge(-1)
            return
        }
        if point.x > m.size.width - edge {
            cancelMerge()
            armEdge(1)
            return
        }
        disarmEdge()

        let targetIndex = min(m.slot(at: point, page: state.page), store.entries.count - 1)
        guard targetIndex >= 0 else { return }
        let target = store.entries[targetIndex]
        let center = m.center(targetIndex)
        let cx = center.x - CGFloat(state.page) * m.size.width
        let iconCenterY = center.y + (m.cellStyle.size.height / 2 - m.cellStyle.iconRect.midY)
        let nearCenter = hypot(point.x - cx, point.y - iconCenterY) < m.icon * 0.36

        // Hovering right over another icon: get ready to make (or fill) a folder instead of reordering.
        let group = dragGroup
        if case .app = entry, !group.contains(target.id), nearCenter {
            if mergeCandidate != target.id {
                cancelMerge()
                mergeCandidate = target.id
                mergeTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.mergeCandidate == target.id else { return }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                            self.state.mergeTargetID = target.id
                        }
                    }
                }
            }
            return
        }
        cancelMerge()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
            if group.count > 1 { store.moveGroup(group, to: targetIndex) } else { store.move(entry.id, to: targetIndex) }
        }
    }

    func dragEnded() {
        disarmEdge()
        let dragged = state.draggingID
        let group = dragGroup
        let target = state.mergeTargetID
        cancelMerge()
        if group.count > 1 { state.picked = [] }
        if let dragged, let target {
            let wasFolder = LayoutStore.isFolderID(target)
            var folderID: String?
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                state.draggingID = nil
                folderID = group.count > 1 ? store.mergeGroup(group, onto: target) : store.merge(dragged, onto: target)
            }
            // A brand new folder opens right away with its name ready to change, like Launchpad.
            if !wasFolder, let folderID { openFolder(folderID, rename: true) }
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { state.draggingID = nil }
        store.commit()
    }

    private func cancelMerge() {
        mergeTimer?.invalidate()
        mergeTimer = nil
        mergeCandidate = nil
        if state.mergeTargetID != nil {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { state.mergeTargetID = nil }
        }
    }

    private func armEdge(_ direction: Int) {
        guard edgeDirection != direction else { return }
        disarmEdge()
        edgeDirection = direction
        edgeTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let next = self.state.page + self.edgeDirection
                if next >= 0 && next < self.pageCount { self.go(to: next) }
            }
        }
    }

    private func disarmEdge() {
        edgeTimer?.invalidate()
        edgeTimer = nil
        edgeDirection = 0
    }

    // MARK: - Keyboard and scroll

    private func installMonitors() {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            return self.handleKey(event) ? nil : event
        }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self else { return event }
            let held = self.prefs.optionToUninstall && event.modifierFlags.contains(.option)
            if held != self.state.optionHeld {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { self.state.optionHeld = held }
            }
            return event
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            self.handleScroll(event)
            return nil
        }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        flagsMonitor = nil
        keyMonitor = nil
        scrollMonitor = nil
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            switch event.charactersIgnoringModifiers {
            case "q", "w": hide(); return true
            case ",": onOpenSettings?(); return true
            default: break
            }
            switch event.keyCode {
            case 126: go(to: 0); return true                  // ⌘↑ first page
            case 125: go(to: pageCount - 1); return true      // ⌘↓ last page
            default: return false
            }
        }
        let searching = !state.query.isEmpty
        if state.openFolderID != nil {
            // Inside a folder: Esc and Return close it; everything else goes to the name field.
            if event.keyCode == 53 || event.keyCode == 36 || event.keyCode == 76 {
                closeFolder()
                return true
            }
            return false
        }
        switch event.keyCode {
        case 53: // esc
            if searching { state.query = "" } else if !state.picked.isEmpty { state.picked = [] } else { hide() }
            return true
        case 36, 76: // return
            let list = results()
            if searching, list.indices.contains(state.selected) { launch(list[state.selected]) }
            if !searching, let i = state.gridSelection, store.entries.indices.contains(i) { activate(store.entries[i]) }
            return true
        case 123: // left
            if searching { moveSelection(-1) } else { moveGrid(-1) }
            return true
        case 124: // right
            if searching { moveSelection(1) } else { moveGrid(1) }
            return true
        case 125: // down
            if searching { moveSelection(prefs.columns) } else { moveGrid(prefs.columns, withinPage: true) }
            return true
        case 126: // up
            if searching { moveSelection(-prefs.columns) } else { moveGrid(-prefs.columns, withinPage: true) }
            return true
        default:
            return false
        }
    }

    /// Arrows on the grid: the first press lights the first icon of the page; left and right
    /// run on to the next page, up and down stay on this one, like Launchpad.
    private func moveGrid(_ delta: Int, withinPage: Bool = false) {
        let count = store.entries.count
        guard count > 0 else { return }
        let perPage = prefs.columns * prefs.rows
        guard let current = state.gridSelection, current / perPage == state.page else {
            state.gridSelection = min(state.page * perPage, count - 1)
            return
        }
        let next = current + delta
        guard next >= 0, next < count, !withinPage || next / perPage == current / perPage else { return }
        if next / perPage != state.page { go(to: next / perPage) }
        state.gridSelection = next
    }

    private func moveSelection(_ delta: Int) {
        let count = min(results().count, prefs.columns * prefs.rows)
        guard count > 0 else { return }
        state.selected = max(0, min(count - 1, state.selected + delta))
    }

    private func handleScroll(_ event: NSEvent) {
        guard state.query.isEmpty, state.draggingID == nil, state.openFolderID == nil else { return }
        if event.hasPreciseScrollingDeltas {
            // Trackpad / Magic Mouse: the page follows the fingers.
            guard event.momentumPhase.isEmpty else { return }
            if event.phase.contains(.began) {
                scrollAccum = 0
                scrollVelocity = 0
                lastScrollTime = event.timestamp
            }
            if event.phase.contains(.changed) || event.phase.contains(.began) {
                let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
                let d = abs(dx) >= abs(dy) ? dx : dy
                scrollAccum += d
                let dt = event.timestamp - lastScrollTime
                if dt > 0.001 && dt < 0.1 {
                    scrollVelocity = scrollVelocity * 0.5 + (d / dt) * 0.5
                }
                lastScrollTime = event.timestamp
                // No animation here: the strip follows the fingers frame by frame.
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { state.scrollOffset = rubberBand(scrollAccum) }
            }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                // A finger that stopped before lifting carries no speed.
                let velocity = event.timestamp - lastScrollTime > 0.05 ? 0 : scrollVelocity
                finishSwipe(rubberBand(scrollAccum), velocity: velocity)
                scrollAccum = 0
            }
        } else {
            // Ordinary mouse wheel: one notch, one page.
            guard Date() > wheelLockedUntil else { return }
            let d = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
            if d < 0 { go(to: state.page + 1) } else if d > 0 { go(to: state.page - 1) }
            wheelLockedUntil = Date().addingTimeInterval(0.35)
        }
    }

    // MARK: - Setup

    /// Draw every icon bitmap in the background, so the first open has nothing to render.
    private var shownDisplayID: CGDirectDisplayID?

    func prewarm(for screen: NSScreen? = nil) {
        guard let screen = screen ?? NSScreen.main else { return }
        let m = GridMetrics(size: launcherFrame(on: screen).size, cols: prefs.columns, rows: prefs.rows,
                            iconScale: prefs.iconScale, showNames: prefs.showNames,
                            scale: screen.backingScaleFactor)
        let style = m.cellStyle
        let entries = store.entries
        CellRenderer.shared.prewarmInBackground(entries, style: style)
    }

    /// The entries the next open puts on screen: its page and the ones either side.
    private var firstOpenEntries: [GridEntry] {
        let perPage = max(1, prefs.columns * prefs.rows)
        let page = prefs.returnAfter == -1 ? state.page : 0
        let lo = max(0, (page - 1) * perPage), hi = min(store.entries.count, (page + 2) * perPage)
        return lo < hi ? Array(store.entries[lo..<hi]) : []
    }

    private func scheduleSleep() {
        sleepTimer?.invalidate()
        sleepTimer = Timer.scheduledTimer(withTimeInterval: Self.sleepAfter, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.panel.isVisible else { return }
                Logger(subsystem: "pl.glade.Glade", category: "memory").notice("Sleeping: grid views released")
                self.panel.contentView = nil
                CellRenderer.shared.trim(keeping: self.firstOpenEntries)
                // Hand the freed pages back to the system once SwiftUI has let go of them.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { malloc_zone_pressure_relief(nil, 0) }
            }
        }
        sleepTimer?.tolerance = 30
    }

    private func attachContent() {
        let root = LauncherView(controller: self, store: store, prefs: prefs, state: state)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        panel.contentView = hosting
    }

    private func makePanel() {
        let p = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Like Spotlight: takes the keyboard without activating Glade, so macOS never refuses to show it.
        p.becomesKeyOnlyIfNeeded = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.delegate = self
        panel = p
        attachContent()
        // Not opened yet after launch counts as hidden too.
        scheduleSleep()
    }

    /// Show the last picture for this screen at once, then refresh it from the real wallpaper.
    private func updateBackground(for screen: NSScreen) {
        guard prefs.background == .wallpaper,
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else {
            state.background = nil
            return
        }
        shownDisplayID = displayID
        state.background = backgrounds[displayID]
        // The wallpaper rarely changes; don't take a new picture on every open.
        if let taken = backgroundTaken[displayID], Date().timeIntervalSince(taken) < 120, state.background != nil { return }
        backgroundTaken[displayID] = Date()
        let size = screen.frame.size
        let fileURL = NSWorkspace.shared.desktopImageURL(for: screen)
        Task {
            let cg = await WallpaperSource.blurred(displayID: displayID, fileURL: fileURL, size: size)
            guard let cg else { return }
            let image = NSImage(cgImage: cg, size: size)
            self.backgrounds[displayID] = image
            // The launcher may have moved to another screen while this one was blurring.
            guard self.shownDisplayID == displayID else { return }
            withAnimation(.easeOut(duration: 0.25)) { self.state.background = image }
        }
    }
}


extension ProcessInfo {
    /// The executable name of another process, for the launch log.
    static func processName(_ pid: Int) -> String? {
        var buffer = [CChar](repeating: 0, count: 1024)
        guard proc_name(Int32(pid), &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }
}
