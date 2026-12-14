import Foundation
import Testing
@testable import Glade

/// The layout is the one thing a bug could quietly ruin for someone, so it is checked here
/// with made-up apps and a throwaway file, never the real layout.
@MainActor
struct LayoutStoreTests {
    static func app(_ name: String, aliases: [String] = []) -> AppItem {
        AppItem(id: "/Applications/\(name).app", url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name,
                bundleID: nil, category: nil, dateAdded: nil, lastOpened: nil, useCount: 0, aliases: aliases)
    }

    static let apps = ["Arc", "Blender", "Calendar", "Discord", "Figma", "Ghostty", "Keynote", "Notes"].map { app($0) }

    let file = FileManager.default.temporaryDirectory.appendingPathComponent("glade-test-\(UUID().uuidString).json")

    func makeStore(_ apps: [AppItem] = Self.apps) -> LayoutStore {
        let store = LayoutStore(fileURL: file)
        store.apply(apps)
        return store
    }

    func ids(_ store: LayoutStore) -> [String] { store.entries.map(\.id) }
    func id(_ name: String) -> String { "/Applications/\(name).app" }

    @Test func firstRunShowsEveryAppAndNothingIsNew() {
        let store = makeStore()
        #expect(store.entries.count == Self.apps.count)
        #expect(Set(ids(store)) == Set(Self.apps.map(\.id)))
        #expect(store.newApps.isEmpty)
    }

    @Test func newlyInstalledAppGoesToTheEndWithADotUntilOpened() {
        let store = makeStore()
        let zoom = Self.app("Zoom")
        store.apply(Self.apps + [zoom])
        #expect(ids(store).last == zoom.id)
        #expect(store.newApps == [zoom.id])
        store.markSeen(zoom.id)
        #expect(store.newApps.isEmpty)
    }

    @Test func uninstalledAppDisappears() {
        let store = makeStore()
        store.apply(Array(Self.apps.dropFirst()))
        #expect(!ids(store).contains(Self.apps[0].id))
        #expect(store.entries.count == Self.apps.count - 1)
    }

    @Test func moveReorders() {
        let store = makeStore()
        let first = ids(store)[0]
        store.move(first, to: 3)
        #expect(ids(store)[3] == first)
        #expect(store.entries.count == Self.apps.count)
    }

    @Test func droppingAnAppOnAnotherMakesAFolderAndOnAFolderFillsIt() throws {
        let store = makeStore()
        let folderID = try #require(store.merge(id("Arc"), onto: id("Blender")))
        #expect(LayoutStore.isFolderID(folderID))
        #expect(!ids(store).contains(id("Arc")) && !ids(store).contains(id("Blender")))
        #expect(store.merge(id("Calendar"), onto: folderID) == folderID)
        let folder = try #require(store.entries.compactMap { if case .folder(let f) = $0 { f } else { nil } }.first)
        #expect(folder.apps.map(\.id) == [id("Blender"), id("Arc"), id("Calendar")])
    }

    @Test func folderWithOneAppLeftTurnsBackIntoTheApp() throws {
        let store = makeStore()
        let folderID = try #require(store.merge(id("Arc"), onto: id("Blender")))
        store.removeFromFolder(id("Arc"), folderID: folderID)
        #expect(ids(store).contains(id("Arc")) && ids(store).contains(id("Blender")))
        #expect(!ids(store).contains(folderID))
    }

    @Test func groupMovesTogether() {
        let store = makeStore()
        let group = [ids(store)[0], ids(store)[5]]
        store.moveGroup(group, to: 3)
        let after = ids(store)
        let at = after.firstIndex(of: group[0])!
        #expect(after[at + 1] == group[1])
        #expect(after.count == Self.apps.count)
    }

    @Test func groupDroppedOnAnAppBecomesOneFolder() throws {
        let store = makeStore()
        let folderID = try #require(store.mergeGroup([id("Arc"), id("Discord"), id("Figma")], onto: id("Notes")))
        let folder = try #require(store.entries.compactMap { if case .folder(let f) = $0, f.id == folderID { f } else { nil } }.first)
        #expect(Set(folder.apps.map(\.id)) == [id("Notes"), id("Arc"), id("Discord"), id("Figma")])
        #expect(store.entries.count == Self.apps.count - 3)
    }

    @Test func layoutSurvivesARestart() throws {
        let store = makeStore()
        _ = try #require(store.merge(id("Arc"), onto: id("Blender")))
        store.move(id("Notes"), to: 0)
        store.commit()
        let reopened = LayoutStore(fileURL: file)
        reopened.apply(Self.apps)
        #expect(ids(reopened) == ids(store))
    }

    @Test func exportThenImportGivesTheSameLayout() throws {
        let store = makeStore()
        _ = try #require(store.merge(id("Arc"), onto: id("Blender")))
        let data = try #require(store.exportLayout())
        let other = LayoutStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("glade-test-\(UUID().uuidString).json"))
        other.apply(Self.apps)
        #expect(other.importLayout(data))
        #expect(ids(other) == ids(store))
        #expect(other.newApps.isEmpty)
        #expect(!other.importLayout(Data("not a layout".utf8)))
    }
}

/// Search: forgiving, but not so loose that unrelated apps show up.
struct AppSearchTests {
    let apps = [LayoutStoreTests.app("Safari"), LayoutStoreTests.app("Visual Studio Code"),
                LayoutStoreTests.app("Ustawienia systemowe", aliases: ["System Settings"]),
                LayoutStoreTests.app("Kalkulator", aliases: ["Calculator"]), LayoutStoreTests.app("Mapy", aliases: ["Maps"]),
                LayoutStoreTests.app("Notatki", aliases: ["Notes"]), LayoutStoreTests.app("Łączność")]

    func names(_ q: String) -> [String] { AppSearch.filter(apps, query: q).map(\.name) }

    @Test func prefixComesFirst() { #expect(names("saf").first == "Safari") }
    @Test func wordInside() { #expect(names("studio").first == "Visual Studio Code") }
    @Test func initials() { #expect(names("vsc").first == "Visual Studio Code") }
    @Test func englishName() {
        #expect(names("system").first == "Ustawienia systemowe")
        #expect(names("calcu").first == "Kalkulator")
    }
    @Test func accentsDontMatter() { #expect(names("lacznosc").first == "Łączność") }
    @Test func oneTypoIsFine() {
        #expect(names("safri").first == "Safari")
        #expect(names("kalkualtor").first == "Kalkulator")
    }
    @Test func nonsenseFindsNothing() { #expect(names("qwxz").isEmpty) }
    @Test func emptyFindsNothing() { #expect(names("  ").isEmpty) }
}
