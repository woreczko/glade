import AppKit

/// One application found on disk.
nonisolated struct AppItem: Identifiable, Hashable {
    let id: String          // standardized path, also the persistence key
    let url: URL
    let name: String
    let bundleID: String?
    let category: String?   // LSApplicationCategoryType, used to name new folders
    let dateAdded: Date?
    let lastOpened: Date?
    let useCount: Int

    var isSystem: Bool { id.hasPrefix("/System/") }
    var isUtility: Bool { id.contains("/Utilities/") }
}

/// Finds every .app in the usual places, like the old Launchpad did.
nonisolated enum AppCatalog {
    static var roots: [String] {
        ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
    }

    static func scan(extraRoots: [String] = []) -> [AppItem] {
        var found: [AppItem] = []
        var seen = Set<String>()
        for root in roots + extraRoots {
            walk(URL(fileURLWithPath: root), depth: 0, found: &found, seen: &seen)
        }
        return found
    }

    private static func walk(_ dir: URL, depth: Int, found: inout [AppItem], seen: inout Set<String>) {
        guard depth <= 3,
              let entries = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [])
        else { return }

        // Not .skipsHiddenFiles: the Safari link in /Applications carries the hidden flag.
        for entry in entries where !entry.lastPathComponent.hasPrefix(".") {
            if entry.pathExtension == "app" {
                // Safari in /Applications is a symlink into the system cryptex.
                let real = entry.resolvingSymlinksInPath().standardizedFileURL
                guard !seen.contains(real.path) else { continue }
                seen.insert(real.path)
                var name = FileManager.default.displayName(atPath: real.path)
                if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
                let info = Bundle(url: real)?.infoDictionary
                let values = try? entry.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
                let md = MDItemCreateWithURL(kCFAllocatorDefault, real as CFURL)
                let lastUsed = md.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
                let uses = md.flatMap { MDItemCopyAttribute($0, "kMDItemUseCount" as CFString) as? Int } ?? 0
                found.append(AppItem(id: entry.standardizedFileURL.path,
                                     url: real,
                                     name: name,
                                     bundleID: info?["CFBundleIdentifier"] as? String,
                                     category: info?["LSApplicationCategoryType"] as? String,
                                     dateAdded: values?.addedToDirectoryDate ?? values?.creationDate,
                                     lastOpened: lastUsed, useCount: uses))
            } else if (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                walk(entry, depth: depth + 1, found: &found, seen: &seen)
            }
        }
    }
}

/// App icons are expensive-ish to fetch, so keep them around.
final class IconCache {
    static let shared = IconCache()
    private var cache: [String: NSImage] = [:]

    func icon(for item: AppItem) -> NSImage {
        if let cached = cache[item.id] { return cached }
        let image = NSWorkspace.shared.icon(forFile: item.url.path)
        image.size = NSSize(width: 256, height: 256)
        cache[item.id] = image
        return image
    }

    func clear() { cache.removeAll() }
}

/// Search like Launchpad: prefix first, then word prefix, then anywhere.
enum AppSearch {
    static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(of: "ł", with: "l")
    }

    static func filter(_ items: [AppItem], query raw: String) -> [AppItem] {
        let q = normalize(raw.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return [] }
        var scored: [(Int, AppItem)] = []
        for item in items {
            let n = normalize(item.name)
            let score: Int?
            if n.hasPrefix(q) {
                score = 0
            } else if n.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "." })
                        .contains(where: { $0.hasPrefix(q) }) {
                score = 1
            } else if n.contains(q) {
                score = 2
            } else {
                score = nil
            }
            if let score { scored.append((score, item)) }
        }
        return scored.sorted {
            $0.0 != $1.0 ? $0.0 < $1.0
                : $0.1.name.localizedStandardCompare($1.1.name) == .orderedAscending
        }.map(\.1)
    }
}
