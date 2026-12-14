import SwiftUI
import AppKit

/// Where each icon goes on screen.
nonisolated struct GridMetrics: Equatable {
    let size: CGSize
    let cols: Int
    let rows: Int
    let iconScale: Double
    let showNames: Bool
    let scale: CGFloat

    var perPage: Int { cols * rows }
    var top: CGFloat { 110 }
    var bottom: CGFloat { 70 }
    var side: CGFloat { max(40, size.width * 0.085) }
    var cellW: CGFloat { (size.width - side * 2) / CGFloat(cols) }
    var cellH: CGFloat { max(40, (size.height - top - bottom) / CGFloat(rows)) }
    var icon: CGFloat {
        let fit = min(cellW * 0.6, (cellH - (showNames ? 26 : 0)) * 0.84, 160)
        let value = min(fit * iconScale, cellW * 0.9, cellH - (showNames ? 26 : 4))
        return (value * 2).rounded() / 2
    }

    var cellStyle: CellStyle {
        // Small, Launchpad-like names: about 13 pt on a laptop screen.
        let font = max(11.5, min(13.5, icon * 0.105))
        return CellStyle(iconPt: icon,
                         labelWidthPt: min(cellW * 0.98, icon * 1.9).rounded(),
                         fontPt: (font * 2).rounded() / 2,
                         showName: showNames,
                         scale: scale)
    }

    /// Center of a slot, measured from the left edge of page 0.
    func center(_ index: Int) -> CGPoint {
        let page = index / perPage, i = index % perPage
        let r = i / cols, c = i % cols
        return CGPoint(x: CGFloat(page) * size.width + side + (CGFloat(c) + 0.5) * cellW,
                       y: top + (CGFloat(r) + 0.5) * cellH)
    }

    func slot(at p: CGPoint, page: Int) -> Int {
        let c = min(cols - 1, max(0, Int((p.x - side) / cellW)))
        let r = min(rows - 1, max(0, Int((p.y - top) / cellH)))
        return page * perPage + r * cols + c
    }
}

/// Layout of an open folder, in the folder panel's own coordinates.
nonisolated struct FolderMetrics: Equatable {
    let count: Int
    let cols: Int
    let cellW: CGFloat
    let cellH: CGFloat
    let pad: CGFloat = 34
    let titleH: CGFloat = 76

    init(count: Int, grid: GridMetrics) {
        self.count = count
        let style = grid.cellStyle.size
        cols = max(3, min(grid.cols - 1, 6, max(count, 1)))
        cellW = max(style.width + 14, grid.cellW * 0.82)
        cellH = max(style.height + 10, grid.cellH * 0.86)
    }

    var rows: Int { max(1, Int(ceil(Double(count) / Double(cols)))) }
    var size: CGSize { CGSize(width: CGFloat(cols) * cellW + pad * 2, height: titleH + CGFloat(rows) * cellH + pad * 0.8) }

    func center(_ i: Int) -> CGPoint {
        CGPoint(x: pad + (CGFloat(i % cols) + 0.5) * cellW, y: titleH + (CGFloat(i / cols) + 0.5) * cellH)
    }

    func slot(at p: CGPoint) -> Int {
        let c = min(cols - 1, max(0, Int((p.x - pad) / cellW)))
        let r = min(rows - 1, max(0, Int((p.y - titleH) / cellH)))
        return r * cols + c
    }

    func isInside(_ p: CGPoint) -> Bool {
        CGRect(origin: .zero, size: size).insetBy(dx: -16, dy: -16).contains(p)
    }
}

struct LauncherView: View {
    let controller: LauncherController
    @ObservedObject var store: LayoutStore
    @ObservedObject var prefs: Prefs
    @ObservedObject var state: LauncherState
    @FocusState private var searchFocused: Bool
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geo in
            // The panel's own size (not the safe area), so it matches the bitmaps drawn ahead of time.
            let m = GridMetrics(size: state.screenSize == .zero ? geo.size : state.screenSize, cols: prefs.columns, rows: prefs.rows,
                                iconScale: prefs.iconScale, showNames: prefs.showNames,
                                scale: displayScale)
            let folderOpen = openFolder != nil
            ZStack(alignment: .top) {
                background(m)
                    .opacity(state.shown ? 1 : 0)

                Group {
                    if state.query.isEmpty {
                        // The strip is Equatable, so moving it never re-renders the 140+ icons.
                        PagerStrip(entries: store.entries, metrics: m, draggingID: state.draggingID,
                                   mergeTargetID: state.mergeTargetID, optionHeld: state.optionHeld,
                                   renderTick: state.renderTick,
                                   pageCount: controller.pageCount, page: state.page, newApps: store.newApps,
                                   selectedIndex: state.gridSelection, picked: state.picked,
                                   dragGroup: controller.dragGroup, controller: controller)
                            .equatable()
                            .offset(x: -CGFloat(state.page) * m.size.width + state.scrollOffset)
                            .frame(width: m.size.width, height: m.size.height, alignment: .topLeading)
                    } else {
                        ResultsGrid(items: Array(controller.results().prefix(m.perPage)), metrics: m,
                                    selected: state.selected, controller: controller, renderTick: state.renderTick)
                            .equatable()
                    }
                }
                .scaleEffect(state.shown ? (folderOpen ? 0.97 : 1) : 1.07)
                .blur(radius: folderOpen ? 14 : 0)
                .opacity(state.shown ? (folderOpen ? 0.55 : 1) : 0)

                searchField
                    .padding(.top, 44)
                    .opacity(state.shown && !folderOpen ? 1 : 0)

                if state.query.isEmpty && controller.pageCount > 1 {
                    pageDots
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 28)
                        .opacity(state.shown && !folderOpen ? 1 : 0)
                }

                if let folder = openFolder {
                    FolderOverlay(folder: folder, grid: m, controller: controller, state: state)
                        .id(folder.id)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }

                if let id = state.draggingID, let entry = store.entries.first(where: { $0.id == id }) {
                    Image(cell: CellRenderer.shared.dragImage(for: entry, style: m.cellStyle))
                        .overlay(alignment: .topTrailing) {
                            // How many icons are travelling together.
                            let count = controller.dragGroup.count
                            if count > 1 {
                                Text("\(count)")
                                    .font(.system(size: 13, weight: .bold)).monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7).frame(minWidth: 24, minHeight: 24)
                                    .background(Capsule().fill(Color.red))
                                    .offset(x: 4, y: -4)
                            }
                        }
                        .scaleEffect(1.12)
                        .position(state.dragPoint)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .coordinateSpace(name: "root")
            .clipShape(RoundedRectangle(cornerRadius: state.windowMode ? 30 : 0, style: .continuous))
        }
        .ignoresSafeArea()
        .onChange(of: state.focusTick) { searchFocused = true }
    }

    private var openFolder: FolderItem? {
        guard let id = state.openFolderID else { return nil }
        for case .folder(let f) in store.entries where f.id == id { return f }
        return nil
    }

    // MARK: - Background

    private func background(_ m: GridMetrics) -> some View {
        ZStack {
            if prefs.background == .wallpaper, let image = state.background {
                Image(cell: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: m.size.width, height: m.size.height)
                    .clipped()
                    .transition(.opacity)
            } else {
                // Live blur only when there is no wallpaper image on top of it.
                GlassBackground()
            }
            Color.black.opacity(0.06)
        }
        .frame(width: m.size.width, height: m.size.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 10)
                .onChanged { v in
                    guard state.query.isEmpty, state.openFolderID == nil else { return }
                    state.scrollOffset = controller.rubberBand(v.translation.width)
                }
                .onEnded { v in
                    guard state.query.isEmpty, state.openFolderID == nil else { return }
                    controller.finishSwipe(controller.rubberBand(v.translation.width), velocity: v.velocity.width)
                }
        )
        .onTapGesture { controller.backgroundTapped() }
    }

    // MARK: - Search and dots

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(0.8))
            TextField("", text: $state.query, prompt: Text("Szukaj").foregroundStyle(.white.opacity(0.65)))
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .tint(.white)
                .focused($searchFocused)
                .onChange(of: state.query) {
                    state.selected = 0
                    state.gridSelection = nil
                    if !state.query.isEmpty { controller.closeFolder() }
                }
            optionsMenu
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(width: 300)
        .glassEffect(.regular, in: .capsule)
    }

    /// The "⋯" menu in the search field, like LaunchOS.
    private var optionsMenu: some View {
        Menu {
            Button("Ustawienia…") { controller.onOpenSettings?() }
                .keyboardShortcut(",", modifiers: .command)
            Divider()
            Section("Sortuj według") {
                ForEach(SortMode.allCases) { mode in
                    Toggle(mode.title, isOn: Binding(
                        get: { prefs.sortMode == mode },
                        set: { if $0 { controller.setSort(mode) } }))
                }
            }
            Divider()
            Menu("Tryb wyświetlania") {
                ForEach(DisplayMode.allCases) { mode in
                    Toggle(mode.title, isOn: Binding(
                        get: { prefs.displayMode == mode },
                        set: { if $0 { prefs.displayMode = mode; controller.reopen() } }))
                }
            }
            Menu("Tło") {
                ForEach(BackgroundStyle.allCases) { style in
                    Toggle(style.title, isOn: Binding(
                        get: { prefs.background == style },
                        set: { if $0 { prefs.background = style; controller.reopen() } }))
                }
            }
            Divider()
            Button("Uporządkuj alfabetycznie") { controller.reorganize() }
            Divider()
            Button("Uruchom ponownie") { controller.restart() }
            Button("Zakończ") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.85))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var pageDots: some View {
        HStack(spacing: 4) {
            ForEach(0..<controller.pageCount, id: \.self) { i in
                Circle()
                    .fill(.white.opacity(i == state.page ? 0.95 : 0.4))
                    .frame(width: 8, height: 8)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
                    .onTapGesture { controller.go(to: i) }
            }
        }
    }
}

/// All pages side by side. Only redrawn when the icons or their order change.
struct PagerStrip: View, Equatable {
    let entries: [GridEntry]
    let metrics: GridMetrics
    let draggingID: String?
    let mergeTargetID: String?
    let optionHeld: Bool
    let renderTick: Int
    let pageCount: Int
    /// Only this page and its neighbours get views; the rest would only hold memory.
    let page: Int
    /// Apps with the blue "new" dot; part of equality so the dot goes away after the first launch.
    let newApps: Set<String>
    /// The entry lit by the arrow keys.
    let selectedIndex: Int?
    /// ⌘-clicked icons, and the ones riding along with the current drag.
    let picked: Set<String>
    let dragGroup: [String]
    let controller: LauncherController

    static func == (a: PagerStrip, b: PagerStrip) -> Bool {
        a.entries == b.entries && a.metrics == b.metrics && a.draggingID == b.draggingID
            && a.mergeTargetID == b.mergeTargetID && a.optionHeld == b.optionHeld && a.renderTick == b.renderTick && a.pageCount == b.pageCount && a.page == b.page && a.newApps == b.newApps && a.selectedIndex == b.selectedIndex && a.picked == b.picked && a.dragGroup == b.dragGroup
    }

    var body: some View {
        let width = metrics.size.width * CGFloat(pageCount)
        let style = metrics.cellStyle
        let folders: [FolderItem] = entries.compactMap { if case .folder(let f) = $0 { f } else { nil } }
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: width, height: metrics.size.height)
                .allowsHitTesting(false)
            let near = entries.enumerated().filter { abs($0.offset / metrics.perPage - page) <= 1 }
            ForEach(near, id: \.element.id) { index, entry in
                EntryCell(entry: entry, style: style, metrics: metrics, controller: controller,
                          folders: folders, hiddenForDrag: dragGroup.contains(entry.id),
                          isMergeTarget: mergeTargetID == entry.id, showDelete: optionHeld,
                          isSelected: index == selectedIndex || picked.contains(entry.id), renderTick: renderTick)
                    .position(metrics.center(index))
            }
        }
        .frame(width: width, height: metrics.size.height, alignment: .topLeading)
    }
}

struct ResultsGrid: View, Equatable {
    let items: [AppItem]
    let metrics: GridMetrics
    let selected: Int
    let controller: LauncherController
    let renderTick: Int

    static func == (a: ResultsGrid, b: ResultsGrid) -> Bool {
        a.items == b.items && a.metrics == b.metrics && a.selected == b.selected && a.renderTick == b.renderTick
    }

    var body: some View {
        let style = metrics.cellStyle
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: metrics.size.width, height: metrics.size.height)
                .allowsHitTesting(false)
            if items.isEmpty {
                Text("Brak wyników")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .position(x: metrics.size.width / 2, y: metrics.size.height / 2)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Image(cell: CellRenderer.shared.image(for: item, style: style, isNew: controller.store.newApps.contains(item.id)))
                    .resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: style.size.width, height: style.size.height)
                    .background {
                        if index == selected { SelectionFrame(style: style) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { controller.launch(item) }
                    .position(metrics.center(index))
            }
        }
        .frame(width: metrics.size.width, height: metrics.size.height, alignment: .topLeading)
    }
}

/// One spot on the main grid: an app or a folder, as a single pre-rendered bitmap.
/// A darker rounded frame just around the icon, like the old Launchpad: even width around the app art
/// (about 80% of the icon square), its corners following the icon's own (nested-corner rule).
struct SelectionFrame: View {
    let style: CellStyle
    var body: some View {
        let art = style.iconPt * 0.806
        let margin = (art * 0.105).rounded()
        RoundedRectangle(cornerRadius: art * 0.225 + margin, style: .continuous)
            .fill(Color(red: 0.02, green: 0.09, blue: 0.27).opacity(0.62))
            .frame(width: art + margin * 2, height: art + margin * 2)
            .offset(y: style.iconRect.midY.distance(to: style.size.height / 2))
    }
}

struct EntryCell: View {
    let entry: GridEntry
    let style: CellStyle
    let metrics: GridMetrics
    let controller: LauncherController
    let folders: [FolderItem]
    let hiddenForDrag: Bool
    let isMergeTarget: Bool
    let showDelete: Bool
    let isSelected: Bool
    /// Changes when sharper bitmaps are ready, so the cell asks for its image again.
    let renderTick: Int

    private var deletable: AppItem? {
        if case .app(let a) = entry, !a.isSystem { return a }
        return nil
    }

    var body: some View {
        image
            .overlay(alignment: .topLeading) {
                // Hold Option: an × on every app that can go to the Trash, like the old Launchpad.
                if showDelete, let app = deletable {
                    Button { controller.trash(app) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black.opacity(0.75))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(.white.opacity(0.92)))
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .offset(x: style.iconRect.minX - 6, y: style.pad - 6)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .rotationEffect(.degrees(showDelete && deletable != nil ? 1.2 : 0))
            .background {
                // Grows under the icon you are about to drop onto, like Launchpad forming a folder.
                if isMergeTarget {
                    RoundedRectangle(cornerRadius: style.iconPt * 0.24, style: .continuous)
                        .fill(.white.opacity(0.28))
                        .frame(width: style.iconPt * 1.2, height: style.iconPt * 1.2)
                        .offset(y: style.iconRect.midY.distance(to: style.size.height / 2))
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .background { if isSelected { SelectionFrame(style: style) } }
            .scaleEffect(isMergeTarget ? 0.92 : 1)
            .contentShape(Rectangle())
            .opacity(hiddenForDrag ? 0.001 : 1)
            .onTapGesture {
                if NSEvent.modifierFlags.contains(.command) { controller.togglePicked(entry) } else { controller.activate(entry) }
            }
            .gesture(drag)
            .contextMenu { menu }
    }

    private var image: some View {
        let ns: NSImage = switch entry {
        case .app(let a): CellRenderer.shared.image(for: a, style: style, isNew: controller.store.newApps.contains(a.id))
        case .folder(let f): CellRenderer.shared.image(for: f, style: style)
        }
        // A bitmap from the previous size is shown scaled until the sharp one arrives.
        return Image(cell: ns).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            .frame(width: style.size.width, height: style.size.height)
    }

    @ViewBuilder private var menu: some View {
        switch entry {
        case .app(let item):
            Button("Otwórz") { controller.launch(item) }
            Button("Pokaż w Finderze") { controller.reveal(item) }
            if !folders.isEmpty {
                Menu("Przenieś do folderu") {
                    ForEach(folders) { f in
                        Button(f.name) { controller.addToFolder(item, folderID: f.id) }
                    }
                }
            }
            Divider()
            Button("Ukryj w Glade") { controller.hideApp(item) }
            if !item.isSystem {
                Button("Przenieś do Kosza…") { controller.trash(item) }
            }
        case .folder(let f):
            Button("Otwórz") { controller.openFolder(f.id) }
            Button("Zmień nazwę") { controller.openFolder(f.id, rename: true) }
            Divider()
            Button("Rozwiąż folder") { controller.dissolveFolder(f.id) }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("root"))
            .onChanged { v in controller.dragChanged(entry, at: v.location, metrics: metrics) }
            .onEnded { _ in controller.dragEnded() }
    }
}

/// An open folder: frosted panel, editable name, its apps; drag an app out to take it out.
struct FolderOverlay: View {
    let folder: FolderItem
    let grid: GridMetrics
    let controller: LauncherController
    @ObservedObject var state: LauncherState
    @State private var name = ""
    @FocusState private var titleFocused: Bool

    var body: some View {
        let fm = FolderMetrics(count: folder.apps.count, grid: grid)
        let style = grid.cellStyle
        ZStack {
            Color.black.opacity(0.18)
                .contentShape(Rectangle())
                .onTapGesture { controller.closeFolder() }

            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: fm.size.width, height: fm.size.height)
                    .allowsHitTesting(false)

                TextField("", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .tint(.white)
                    .focused($titleFocused)
                    .frame(width: fm.size.width - 80)
                    .position(x: fm.size.width / 2, y: fm.titleH / 2 + 6)
                    .onSubmit { titleFocused = false }

                ForEach(Array(folder.apps.enumerated()), id: \.element.id) { i, app in
                    Image(cell: CellRenderer.shared.image(for: app, style: style, isNew: controller.store.newApps.contains(app.id)))
                        .resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .frame(width: style.size.width, height: style.size.height)
                        .contentShape(Rectangle())
                        .opacity(state.folderDragID == app.id ? 0.001 : 1)
                        .onTapGesture { controller.launch(app) }
                        .gesture(
                            DragGesture(minimumDistance: 5, coordinateSpace: .named("folder"))
                                .onChanged { v in controller.folderDragChanged(app, folder: folder, at: v.location, metrics: fm) }
                                .onEnded { _ in controller.folderDragEnded(folder: folder) }
                        )
                        .contextMenu {
                            Button("Otwórz") { controller.launch(app) }
                            Button("Pokaż w Finderze") { controller.reveal(app) }
                            Button("Wyjmij z folderu") { controller.removeFromFolder(app, folderID: folder.id) }
                            Divider()
                            Button("Ukryj w Glade") { controller.hideApp(app) }
                        }
                        .position(fm.center(i))
                }

                if let id = state.folderDragID, let app = folder.apps.first(where: { $0.id == id }) {
                    Image(cell: CellRenderer.shared.dragImage(for: .app(app), style: style))
                        .scaleEffect(1.12)
                        .opacity(state.folderDragOutside ? 0.85 : 1)
                        .position(state.folderDragPoint)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: fm.size.width, height: fm.size.height)
            .background {
                RoundedRectangle(cornerRadius: 42, style: .continuous)
                    .fill(.white.opacity(0.08))
                    .glassEffect(.regular, in: .rect(cornerRadius: 42))
            }
            .coordinateSpace(name: "folder")
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: folder.apps)
        }
        .onAppear {
            name = folder.name
            if state.renameFolder {
                DispatchQueue.main.async { titleFocused = true }
            }
        }
        .onChange(of: name) {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty && trimmed != folder.name { controller.store.renameFolder(folder.id, to: trimmed) }
        }
    }
}

/// Blur of whatever is behind the window (desktop and other windows).
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .fullScreenUI
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
