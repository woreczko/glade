import Foundation
import Combine
import Carbon.HIToolbox

enum BackgroundStyle: String, CaseIterable, Identifiable {
    case wallpaper, glass
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wallpaper: "Rozmyta tapeta"
        case .glass: "Szkło (rozmyte okna pod spodem)"
        }
    }
}

struct HotKeyPreset {
    let title: String
    let keyCode: UInt32?
    let modifiers: UInt32

    static let all: [HotKeyPreset] = [
        HotKeyPreset(title: "Brak", keyCode: nil, modifiers: 0),
        HotKeyPreset(title: "F4", keyCode: UInt32(kVK_F4), modifiers: 0),
        HotKeyPreset(title: "F5", keyCode: UInt32(kVK_F5), modifiers: 0),
        HotKeyPreset(title: "⌥ Spacja", keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)),
        HotKeyPreset(title: "⌃⌥ Spacja", keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey | controlKey)),
        HotKeyPreset(title: "⌥⌘ L", keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(optionKey | cmdKey)),
    ]
}

/// User settings, stored in UserDefaults.
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults.standard

    @Published var columns: Int { didSet { d.set(columns, forKey: "columns") } }
    @Published var rows: Int { didSet { d.set(rows, forKey: "rows") } }
    @Published var iconScale: Double { didSet { d.set(iconScale, forKey: "iconScale") } }
    @Published var showNames: Bool { didSet { d.set(showNames, forKey: "showNames") } }
    @Published var background: BackgroundStyle { didSet { d.set(background.rawValue, forKey: "background") } }
    @Published var hotKeyPreset: Int { didSet { d.set(hotKeyPreset, forKey: "hotKeyPreset") } }
    @Published var systemKey: Bool { didSet { d.set(systemKey, forKey: "systemKey") } }

    private init() {
        d.register(defaults: [
            "columns": 7, "rows": 5, "iconScale": 1.0, "showNames": true,
            "background": BackgroundStyle.wallpaper.rawValue, "hotKeyPreset": 1, "systemKey": false,
        ])
        columns = d.integer(forKey: "columns")
        rows = d.integer(forKey: "rows")
        iconScale = d.double(forKey: "iconScale")
        showNames = d.bool(forKey: "showNames")
        background = BackgroundStyle(rawValue: d.string(forKey: "background") ?? "") ?? .wallpaper
        systemKey = d.bool(forKey: "systemKey")
        hotKeyPreset = min(max(0, d.integer(forKey: "hotKeyPreset")), HotKeyPreset.all.count - 1)
    }
}
