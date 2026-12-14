import Foundation
import Combine
import SwiftUI

nonisolated struct FolderItem: Identifiable, Hashable {
    let id: String
    let name: String
    let apps: [AppItem]
}

/// One spot on the grid: an app or a folder.
nonisolated enum GridEntry: Identifiable, Hashable {
    case app(AppItem)
    case folder(FolderItem)

    var id: String {
        switch self {
        case .app(let a): a.id
        case .folder(let f): f.id
        }
    }

}

/// Keeps the order of icons, the folders and the hidden list, saved between launches.
final class LayoutStore: ObservableObject {
    @Published private(set) var entries: [GridEntry] = []
    @Published private(set) var hiddenItems: [AppItem] = []
    /// Every visible app, including those inside folders (for search).
    @Published private(set) var allVisibleApps: [AppItem] = []
    /// Apps installed since Glade first looked, not opened yet: a blue dot before the name, as in Launchpad.
    @Published private(set) var newApps: Set<String> = []

    private var all: [String: AppItem] = [:]
    private var order: [String] = []                   // top level: app ids and folder ids
    private var folders: [String: SavedFolder] = [:]
    private var hidden: Set<String> = []
    private let fileURL: URL
    /// Set by the app: how the grid is sorted and where else to look for apps.
    var sortMode: SortMode = .custom { didSet { if sortMode != oldValue { rebuild() } } }
    var extraSources: [String] = []

    private struct SavedFolder: Codable {
        var name: String
        var apps: [String]
    }

    private struct Saved: Codable {
        var order: [String]
        var hidden: [String]
        var folders: [String: SavedFolder]?
        var fresh: [String]?
    }

    /// Apple apps in the order the old Launchpad showed them on page one.
    private static let appleOrder = [
        "com.apple.AppStore", "com.apple.Safari", "com.apple.mail", "com.apple.AddressBook",
        "com.apple.iCal", "com.apple.reminders", "com.apple.Notes", "com.apple.FaceTime",
        "com.apple.Maps", "com.apple.PhotoBooth", "com.apple.Photos", "com.apple.Music",
        "com.apple.podcasts", "com.apple.TV", "com.apple.VoiceMemos", "com.apple.weather",
        "com.apple.stocks", "com.apple.iBooksX", "com.apple.clock", "com.apple.calculator",
        "com.apple.freeform", "com.apple.Home", "com.apple.Siri", "com.apple.ScreenContinuity",
        "com.apple.Passwords", "com.apple.systempreferences",
    ]

    static func isFolderID(_ id: String) -> Bool { id.hasPrefix("folder:") }

    /// `fileURL` is only given by tests, so they never touch the real layout.
    init(fileURL custom: URL? = nil) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Glade", isDirectory: true)
        if custom == nil { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        fileURL = custom ?? dir.appendingPathComponent("layout.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            order = saved.order
            hidden = Set(saved.hidden)
            folders = saved.folders ?? [:]
            newApps = Set(saved.fresh ?? [])
        }
    }

    // MARK: - Scanning

    func refresh() {
        apply(AppCatalog.scan(extraRoots: extraSources))
    }

    /// Same as refresh, but the disk scan runs off the main thread so opening stays instant.
    private var scanning = false
    private var lastScan = Date.distantPast

    func refreshInBackground(force: Bool = false, then done: (() -> Void)? = nil) {
        // Opening the launcher several times in a row needn't walk the disk each time.
        guard !scanning, force || Date().timeIntervalSince(lastScan) > 20 else { return }
        scanning = true
        let extra = extraSources
        Task.detached(priority: .userInitiated) {
            let scanned = AppCatalog.scan(extraRoots: extra)
            await MainActor.run {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { self.apply(scanned) }
                self.scanning = false
                self.lastScan = Date()
                done?()
            }
        }
    }

    /// Takes a fresh list of installed apps (internal so tests can feed their own).
    func apply(_ scanned: [AppItem], markNew: Bool = true) {
        all = Dictionary(scanned.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let before = snapshot()

        for (id, folder) in folders {
            folders[id]?.apps = folder.apps.filter { all[$0] != nil }
        }
        order = order.filter { Self.isFolderID($0) ? folders[$0] != nil : all[$0] != nil }
        let known = Set(order).union(folders.values.flatMap(\.apps))
        let fresh = scanned.filter { !known.contains($0.id) }

        if order.isEmpty && folders.isEmpty {
            buildDefaultLayout(fresh)
        } else {
            order += fresh.sorted(by: Self.byName).map(\.id)
            if markNew { newApps.formUnion(fresh.map(\.id)) }
        }
        newApps = newApps.filter { all[$0] != nil }
        normalizeFolders()
        rebuild()
        if snapshot() != before { save() }
    }

    // MARK: - Editing

    /// Move an entry to a slot among the visible entries (used while dragging).
    func move(_ id: String, to index: Int) {
        var visible = entries.map(\.id)
        guard let from = visible.firstIndex(of: id) else { return }
        let to = max(0, min(index, visible.count - 1))
        guard from != to else { return }
        visible.remove(at: from)
        visible.insert(id, at: to)
        let visibleSet = Set(visible)
        order = visible + order.filter { !visibleSet.contains($0) }
        rebuild()
    }

    func commit() { save() }

    /// Move several entries together so they land side by side at a slot (⌘-selected group drag).
    func moveGroup(_ ids: [String], to index: Int) {
        var visible = entries.map(\.id)
        let group = visible.filter { ids.contains($0) }
        guard !group.isEmpty else { return }
        // Where the slot is once the group is lifted out.
        let before = visible.prefix(max(0, min(index, visible.count))).filter { !ids.contains($0) }.count
        visible.removeAll { ids.contains($0) }
        visible.insert(contentsOf: group, at: min(before, visible.count))
        let visibleSet = Set(visible)
        let next = visible + order.filter { !visibleSet.contains($0) }
        guard next != order else { return }
        order = next
        rebuild()
    }

    /// Drop several apps onto an entry: the first one makes (or joins) the folder, the rest follow.
    /// Folders in the group stay where they are. Returns the folder.
    @discardableResult
    func mergeGroup(_ ids: [String], onto targetID: String) -> String? {
        let apps = ids.filter { !Self.isFolderID($0) && $0 != targetID }
        guard let first = apps.first, let folderID = merge(first, onto: targetID) else { return nil }
        for id in apps.dropFirst() { merge(id, onto: folderID) }
        return folderID
    }

    /// Drop an app onto another entry. Returns the folder that now holds it.
    @discardableResult
    func merge(_ appID: String, onto targetID: String) -> String? {
        guard !Self.isFolderID(appID), appID != targetID else { return nil }
        if Self.isFolderID(targetID) {
            guard folders[targetID] != nil else { return nil }
            removeEverywhere(appID)
            folders[targetID]?.apps.append(appID)
            rebuild()
            save()
            return targetID
        }
        guard let target = all[targetID], let dragged = all[appID],
              let targetIndex = order.firstIndex(of: targetID) else { return nil }
        let id = "folder:" + UUID().uuidString
        folders[id] = SavedFolder(name: Self.folderName(for: target, dragged), apps: [targetID, appID])
        order[targetIndex] = id
        order.removeAll { $0 == appID }
        rebuild()
        save()
        return id
    }

    func addToFolder(_ appID: String, folderID: String) {
        merge(appID, onto: folderID)
    }

    /// Take an app out of its folder and put it right after the folder.
    func removeFromFolder(_ appID: String, folderID: String) {
        guard var folder = folders[folderID] else { return }
        folder.apps.removeAll { $0 == appID }
        folders[folderID] = folder
        let index = (order.firstIndex(of: folderID) ?? order.count - 1) + 1
        order.insert(appID, at: min(index, order.count))
        normalizeFolders()
        rebuild()
        save()
    }

    func moveInFolder(_ appID: String, folderID: String, to index: Int) {
        guard var folder = folders[folderID], let from = folder.apps.firstIndex(of: appID) else { return }
        // Index counts only the visible apps; map it back onto the stored list.
        let visible = folder.apps.filter { !hidden.contains($0) }
        let to = max(0, min(index, visible.count - 1))
        guard visible.firstIndex(of: appID) != to else { return }
        folder.apps.remove(at: from)
        let anchor = visible.filter { $0 != appID }
        let insertAt = to < anchor.count ? (folder.apps.firstIndex(of: anchor[to]) ?? folder.apps.count) : folder.apps.count
        folder.apps.insert(appID, at: insertAt)
        folders[folderID] = folder
        rebuild()
    }

    func renameFolder(_ folderID: String, to name: String) {
        guard folders[folderID] != nil else { return }
        folders[folderID]?.name = name
        rebuild()
        save()
    }

    func dissolveFolder(_ folderID: String) {
        guard let folder = folders[folderID], let index = order.firstIndex(of: folderID) else { return }
        order.replaceSubrange(index...index, with: folder.apps)
        folders[folderID] = nil
        rebuild()
        save()
    }

    func hide(_ id: String) {
        hidden.insert(id)
        normalizeFolders()
        rebuild()
        save()
    }

    func unhide(_ id: String) {
        hidden.remove(id)
        rebuild()
        save()
    }

    func resetLayout() {
        order = []
        folders = [:]
        hidden = []
        buildDefaultLayout(Array(all.values))
        rebuild()
        save()
    }

    /// Hidden apps too, for "show hidden apps in search".

    /// Make what is on screen now (for example sorted by name) the saved custom order.
    func adoptDisplayedOrder() {
        let shown = entries.map(\.id)
        let shownSet = Set(shown)
        order = shown + order.filter { !shownSet.contains($0) }
        save()
    }

    /// One-off tidy up: everything alphabetical, folders included.
    func reorganizeByName() {
        let previous = sortMode
        sortMode = .name
        adoptDisplayedOrder()
        for id in folders.keys {
            folders[id]?.apps.sort { a, b in
                (all[a]?.name ?? a).localizedStandardCompare(all[b]?.name ?? b) == .orderedAscending
            }
        }
        sortMode = previous
        rebuild()
        save()
    }

    func exportLayout() -> Data? {
        let saved = Saved(order: order, hidden: Array(hidden).sorted(), folders: folders)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(saved)
    }

    func importLayout(_ data: Data) -> Bool {
        guard let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return false }
        order = saved.order
        hidden = Set(saved.hidden)
        folders = saved.folders ?? [:]
        // Apps missing from the imported layout are not "new": they were just not on the other Mac.
        apply(Array(all.values), markNew: false)
        save()
        return true
    }

    // MARK: - Private

    private func snapshot() -> String {
        let f = folders.keys.sorted().map { "\($0)=\(folders[$0]!.name):\(folders[$0]!.apps.joined(separator: ","))" }
        return order.joined(separator: "|") + "#" + f.joined(separator: "|")
    }

    private func removeEverywhere(_ appID: String) {
        order.removeAll { $0 == appID }
        for id in folders.keys { folders[id]?.apps.removeAll { $0 == appID } }
    }

    /// Empty folders disappear; a folder with one app left turns back into that app.
    private func normalizeFolders() {
        for (id, folder) in folders {
            let visible = folder.apps.filter { !hidden.contains($0) }
            if folder.apps.isEmpty {
                folders[id] = nil
                order.removeAll { $0 == id }
            } else if folder.apps.count == 1 && visible.count == 1, let index = order.firstIndex(of: id) {
                order[index] = folder.apps[0]
                folders[id] = nil
            }
        }
    }

    private func rebuild() {
        var newEntries: [GridEntry] = []
        for id in order {
            if Self.isFolderID(id) {
                guard let f = folders[id] else { continue }
                let apps = f.apps.filter { !hidden.contains($0) }.compactMap { all[$0] }
                if !apps.isEmpty { newEntries.append(.folder(FolderItem(id: id, name: f.name, apps: apps))) }
            } else if !hidden.contains(id), let app = all[id] {
                newEntries.append(.app(app))
            }
        }
        if sortMode != .custom { newEntries.sort(by: sortKey) }
        if newEntries != entries { entries = newEntries }

        let visibleApps = newEntries.flatMap { entry -> [AppItem] in
            switch entry {
            case .app(let a): [a]
            case .folder(let f): f.apps
            }
        }
        if visibleApps != allVisibleApps { allVisibleApps = visibleApps }

        let hiddenList = hidden.compactMap { all[$0] }.sorted(by: Self.byName)
        if hiddenList != hiddenItems { hiddenItems = hiddenList }
    }

    /// The app was opened: it is not new any more.
    func markSeen(_ id: String) {
        guard newApps.remove(id) != nil else { return }
        save()
    }

    private func save() {
        let saved = Saved(order: order, hidden: Array(hidden).sorted(), folders: folders, fresh: Array(newApps).sorted())
        if let data = try? JSONEncoder().encode(saved) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    /// Apple apps first in Launchpad order, then everything else A–Z, Utilities in an "Inne" folder.
    private func buildDefaultLayout(_ apps: [AppItem]) {
        let rank = Dictionary(Self.appleOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let utilities = apps.filter { $0.isUtility }.sorted(by: Self.byName)
        let rest = apps.filter { !$0.isUtility }.sorted { a, b in
            let ra = a.bundleID.flatMap { rank[$0] }, rb = b.bundleID.flatMap { rank[$0] }
            switch (ra, rb) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return Self.byName(a, b)
            }
        }
        order = rest.map(\.id)
        if utilities.count > 1 {
            let id = "folder:" + UUID().uuidString
            folders[id] = SavedFolder(name: L("Inne"), apps: utilities.map(\.id))
            order.append(id)
        } else {
            order += utilities.map(\.id)
        }
    }

    private func sortKey(_ a: GridEntry, _ b: GridEntry) -> Bool {
        func name(_ e: GridEntry) -> String {
            switch e { case .app(let x): x.name; case .folder(let f): f.name }
        }
        func date(_ e: GridEntry, _ pick: (AppItem) -> Date?) -> Date {
            switch e {
            case .app(let x): pick(x) ?? .distantPast
            case .folder(let f): f.apps.compactMap(pick).max() ?? .distantPast
            }
        }
        switch sortMode {
        case .custom, .name:
            return name(a).localizedStandardCompare(name(b)) == .orderedAscending
        case .dateAdded:
            return date(a, \.dateAdded) > date(b, \.dateAdded)
        case .lastOpened:
            return date(a, \.lastOpened) > date(b, \.lastOpened)
        case .mostUsed:
            func uses(_ e: GridEntry) -> Int {
                switch e { case .app(let x): x.useCount; case .folder(let f): f.apps.map(\.useCount).reduce(0, +) }
            }
            return uses(a) > uses(b)
        }
    }

    private static func byName(_ a: AppItem, _ b: AppItem) -> Bool {
        a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    private static let categoryNames: [String: String] = [
        "utilities": "Narzędzia", "productivity": "Produktywność", "graphics-design": "Grafika",
        "photography": "Zdjęcia", "video": "Wideo", "music": "Muzyka", "developer-tools": "Programowanie",
        "social-networking": "Społeczności", "business": "Biznes", "education": "Edukacja",
        "entertainment": "Rozrywka", "finance": "Finanse", "lifestyle": "Styl życia", "news": "Wiadomości",
        "reference": "Informacje", "travel": "Podróże", "weather": "Pogoda",
        "healthcare-fitness": "Zdrowie", "medical": "Zdrowie", "sports": "Sport",
    ]

    /// Like Launchpad: name the new folder after the apps' App Store category.
    private static func folderName(for a: AppItem, _ b: AppItem) -> String {
        func name(_ app: AppItem) -> String? {
            guard let raw = app.category?.replacingOccurrences(of: "public.app-category.", with: "") else { return nil }
            if raw.contains("games") { return L("Gry") }
            return categoryNames[raw].map(L)
        }
        return name(a) ?? name(b) ?? L("Folder")
    }
}
