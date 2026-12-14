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
    /// Other names the app answers to in search: its English file name and bundle names
    /// ("System Settings" for "Ustawienia systemowe").
    var aliases: [String] = []

    var isSystem: Bool { id.hasPrefix("/System/") }
    var isUtility: Bool { id.contains("/Utilities/") }
}

/// Finds every .app in the usual places, like the old Launchpad did.
nonisolated enum AppCatalog {
    static func aliases(name: String, url: URL, info: [String: Any]?) -> [String] {
        let candidates = [url.deletingPathExtension().lastPathComponent,
                          info?["CFBundleDisplayName"] as? String, info?["CFBundleName"] as? String]
        var out: [String] = []
        for case let c? in candidates where c != name && !out.contains(c) { out.append(c) }
        return out
    }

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
                                     lastOpened: lastUsed, useCount: uses,
                                     aliases: Self.aliases(name: name, url: real, info: info)))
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
/// Search like Launchpad's, but forgiving: diacritics and case don't matter, English names count,
/// initials work ("vsc" → Visual Studio Code) and one typo is fine ("safri" → Safari).
nonisolated enum AppSearch {
    static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(of: "ł", with: "l")
    }

    static func words(_ n: String) -> [Substring] {
        n.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "." || $0 == "_" })
    }

    /// Lower is better; nil means no match.
    static func score(_ q: String, name: String) -> Int? {
        let n = normalize(name)
        if n.hasPrefix(q) { return 0 }
        let ws = words(n)
        if ws.contains(where: { $0.hasPrefix(q) }) { return 1 }
        if n.contains(q) { return 2 }
        if q.count >= 2, ws.count >= 2, String(ws.compactMap(\.first)).hasPrefix(q) { return 3 }
        // One slip (two in long words): a missing, extra, wrong or swapped letter.
        if q.count >= 4 {
            let allowed = q.count >= 8 ? 2 : 1
            let close = ([Substring(n)] + ws).contains { w in
                [q.count - 1, q.count, q.count + 1].contains { len in
                    len > 0 && len <= w.count && distance(q, String(w.prefix(len))) <= allowed
                }
            }
            if close { return 4 }
        }
        return nil
    }

    static func filter(_ items: [AppItem], query raw: String) -> [AppItem] {
        let q = normalize(raw.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return [] }
        var scored: [(Int, AppItem)] = []
        for item in items {
            let best = ([item.name] + item.aliases).compactMap { score(q, name: $0) }.min()
            if let best { scored.append((best, item)) }
        }
        return scored.sorted {
            $0.0 != $1.0 ? $0.0 < $1.0
                : $0.1.name.localizedStandardCompare($1.1.name) == .orderedAscending
        }.map(\.1)
    }

    /// Edit distance counting a swap of two neighbouring letters as one edit.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
                }
            }
        }
        return d[a.count][b.count]
    }
}
