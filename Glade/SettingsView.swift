import SwiftUI
import Combine
import ServiceManagement
import UniformTypeIdentifiers
import Carbon.HIToolbox

// Settings laid out like LaunchOS: a 400 pt panel over the launcher, a row of icon tabs,
// grouped rows with the value or control on the right, and a height that follows the tab.

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, interface, apps, advanced, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: L("Ogólne")
        case .interface: L("Wygląd")
        case .apps: L("Aplikacje")
        case .advanced: L("Więcej")
        case .about: L("O Glade")
        }
    }
    /// Window height for this tab, as in the reference.
    var height: CGFloat {
        switch self {
        case .general, .interface, .advanced: 630
        case .apps: 482
        case .about: 600
        }
    }
}

struct SettingsView: View {
    @ObservedObject var prefs: Prefs
    @ObservedObject var store: LayoutStore
    let controller: LauncherController
    var onClose: () -> Void = {}
    var onResize: (CGFloat) -> Void = { _ in }
    @State private var tab: SettingsTab = .general
    @State private var closeHover = false
    /// Measured heights; the window is resized to show the whole tab without scrolling.
    @State private var headerHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    private var fittingHeight: CGFloat { (headerHeight + contentHeight + footerHeight).rounded(.up) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
            HStack {
                Button(action: onClose) {
                    Circle()
                        .fill(Color(red: 1, green: 0.37, blue: 0.34))
                        .frame(width: 12, height: 12)
                        .overlay(Image(systemName: "xmark").font(.system(size: 6.5, weight: .heavy))
                            .foregroundStyle(.black.opacity(closeHover ? 0.55 : 0)))
                }
                .buttonStyle(.plain)
                .onHover { closeHover = $0 }
                .keyboardShortcut("w", modifiers: .command)
                Spacer()
            }
            .padding(.leading, 13)
            .padding(.top, 12)

            HStack(spacing: 0) {
                ForEach(SettingsTab.allCases) { t in
                    TabButton(tab: t, selected: tab == t) { tab = t }
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 7)

            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch tab {
                    case .general: GeneralTab(prefs: prefs)
                    case .interface: InterfaceTab(prefs: prefs, controller: controller)
                    case .apps: AppsTab(prefs: prefs, store: store)
                    case .advanced: AdvancedTab(prefs: prefs, store: store, controller: controller)
                    case .about: AboutTab()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollIndicators(.never)

            Group {
                switch tab {
                case .general: GeneralFooter(store: store, controller: controller)
                case .about: AboutFooter(store: store, controller: controller)
                default: EmptyView()
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .onChange(of: fittingHeight) { _, h in if h > 100 { onResize(h) } }
        .frame(width: 400)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }
}

// MARK: - Tab icons

/// One tab: no box around it; the whole 72×54 area reacts, and the icon lights up
/// when the pointer is over it or the tab is open.
private struct TabButton: View {
    let tab: SettingsTab
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                TabIcon(tab: tab).frame(width: 24, height: 24)
                    .foregroundStyle(selected || hovering ? Color.accentColor : Color.secondary)
                    .scaleEffect(hovering && !selected ? 1.08 : 1)
                Text(tab.title).font(.system(size: 11.5))
                    .foregroundStyle(selected ? Color.accentColor : hovering ? Color.primary : Color.secondary)
            }
            .frame(width: 72, height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// Our own tab icons: simple, solid one-color glyphs drawn on a 20-point canvas.
private struct TabIcon: View {
    let tab: SettingsTab

    var body: some View {
        Group {
            switch tab {
            case .general:   // a hex nut
                NutShape().fill(style: FillStyle(eoFill: true))
            case .interface: // a sun with dotted rays
                ZStack {
                    Circle().frame(width: 8.5, height: 8.5)
                    ForEach(0..<8) { i in
                        Circle().frame(width: 2.4, height: 2.4)
                            .offset(y: -8).rotationEffect(.degrees(Double(i) * 45))
                    }
                }
            case .apps:      // a card with a grid of dots
                ZStack {
                    CardShape().fill(style: FillStyle(eoFill: true))
                    Grid(horizontalSpacing: 2.6, verticalSpacing: 2.6) {
                        GridRow { dot; dot }
                        GridRow { dot; dot }
                    }
                    .offset(y: 1.6)
                }
            case .advanced:  // a card with a sparkle
                ZStack {
                    CardShape().fill(style: FillStyle(eoFill: true))
                    SparkleShape().frame(width: 8, height: 8).offset(y: 1.6)
                }
            case .about:     // a card with an "i"
                ZStack {
                    CardShape().fill(style: FillStyle(eoFill: true))
                    Text("i").font(.system(size: 10, weight: .heavy, design: .rounded)).offset(y: 1.4)
                }
            }
        }
        .frame(width: 20, height: 20)
    }

    private var dot: some View { Circle().frame(width: 3, height: 3) }
}

/// A rounded square outline with a heavier top edge, like a little window or calendar page.
private struct CardShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: 5.5, style: .continuous)
        let inner = CGRect(x: rect.minX + 3, y: rect.minY + 6, width: rect.width - 6, height: rect.height - 9)
        p.addPath(Path(roundedRect: inner, cornerRadius: 3, style: .continuous))
        return p
    }
}

private struct NutShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = rect.width * 0.48
        var p = Path()
        for i in 0..<6 {
            let a = Double(i) * .pi / 3
            let pt = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        let hole = rect.width * 0.19
        p.addEllipse(in: CGRect(x: c.x - hole, y: c.y - hole, width: hole * 2, height: hole * 2))
        return p
    }
}

/// A four-pointed star.
private struct SparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = rect.width / 2, k = r * 0.22
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - k, y: c.y - k))
        return p
    }
}

// MARK: - Building blocks

private struct Section_<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L(title)).font(.system(size: 13, weight: .semibold)).padding(.leading, 12).padding(.top, 2)
            content
        }
        .padding(.bottom, 22)
    }
}

/// One rounded box of rows.
private struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
            .padding(.bottom, 10)
    }
}

private struct Row<Trailing: View>: View {
    let title: String
    var note: String? = nil
    var divider = true
    @ViewBuilder let trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: note == nil ? .center : .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L(title)).font(.system(size: 13))
                    if let note {
                        Text(L(note)).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                trailing
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 40)
            .padding(.vertical, note == nil ? 0 : 8)
            if divider { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.horizontal, 11) }
        }
    }
}

/// "Value ⌃⌄" on the right of a row, opening a menu of choices.
private struct ValueMenu<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]
    var body: some View {
        Menu {
            ForEach(options, id: \.0) { value, title in
                Button { selection = value } label: {
                    if value == selection { Label(L(title), systemImage: "checkmark") } else { Text(L(title)) }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Text(L(options.first { $0.0 == selection }?.1 ?? "")).font(.system(size: 13)).foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// Our own small switch: drawn in SwiftUI, so it keeps its place when a tab opens.
private struct Switch: View {
    @Binding var isOn: Bool
    var body: some View {
        Capsule()
            .fill(isOn ? Color.accentColor : Color.primary.opacity(0.13))
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(.white).padding(1.5)
                    .shadow(color: .black.opacity(0.22), radius: 0.8, y: 0.5)
            }
            .frame(width: 32, height: 18)
            .contentShape(Capsule())
            .onTapGesture { withAnimation(.spring(duration: 0.22)) { isOn.toggle() } }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isOn ? "1" : "0")
    }
}

/// The one button style of the settings window: a thin capsule outline, optionally with a symbol.
private struct SmallButton: View {
    let title: String
    var icon: String? = nil
    var role: ButtonRole? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let tint = role == .destructive ? Color.red : Color.primary
        Button(role: role, action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 13)) }
                Text(L(title)).font(.system(size: 13))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, icon == nil ? 11 : 9).frame(height: 24)
            .background(Capsule().fill(tint.opacity(hovering ? 0.07 : 0)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.3)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject var prefs: Prefs
    @State private var launchLanguage = Prefs.shared.language
    @State private var autoUpdates = Updates.updater.automaticallyChecksForUpdates
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var axTrusted = LaunchKeyTap.isTrusted
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Section_(title: "Uruchamianie") {
            Card {
                Row(title: "Uruchamiaj przy logowaniu", note: loginError) {
                    Switch(isOn: $loginEnabled).onChange(of: loginEnabled) { _, on in setLogin(on) }
                }
                Row(title: "Sprawdzaj aktualizacje automatycznie", divider: false) {
                    Switch(isOn: $autoUpdates).onChange(of: autoUpdates) { _, on in
                        Updates.updater.automaticallyChecksForUpdates = on
                    }
                }
            }
            Card {
                Row(title: "Skrót") { ShortcutRecorder(shortcut: $prefs.shortcut) }
                Row(title: "Systemowy klawisz F4",
                    note: prefs.systemKey && !axTrusted ? "Zezwól w Ustawieniach systemowych → Dostępność." : nil) {
                    Switch(isOn: $prefs.systemKey)
                }
                Row(title: "Gorący róg") {
                    ValueMenu(selection: $prefs.hotCorner, options: HotCorner.allCases.map { ($0, $0.title) })
                }
                Row(title: "Klawisz gorącego rogu", divider: false) {
                    ValueMenu(selection: $prefs.hotCornerModifier,
                              options: [(0, "Brak"), (1, "⌘ Command"), (2, "⌥ Option"), (3, "⌃ Control"), (4, "⇧ Shift")])
                        .disabled(prefs.hotCorner == .off)
                        .opacity(prefs.hotCorner == .off ? 0.5 : 1)
                }
            }
        }
        Section_(title: "Wygląd") {
            Card {
                Row(title: "Język", note: prefs.language != launchLanguage ? "Zmiana po ponownym uruchomieniu." : nil) {
                    HStack(spacing: 8) {
                        if prefs.language != launchLanguage {
                            SmallButton(title: "Uruchom ponownie") { LauncherController.relaunch() }
                        }
                        ValueMenu(selection: $prefs.language, options: AppLanguage.allCases.map { ($0, $0.title) })
                    }
                }
                Row(title: "Pokaż ikonę w pasku menu", divider: false) { Switch(isOn: $prefs.showMenuBarIcon) }
            }
            Card {
                HStack(alignment: .top) {
                    Text("Motyw").font(.system(size: 13)).padding(.top, 12)
                    Spacer()
                    HStack(spacing: 10) {
                        ForEach(AppearanceMode.allCases) { mode in
                            ThemeThumb(mode: mode, selected: prefs.appearance == mode)
                                .onTapGesture { prefs.appearance = mode }
                        }
                    }
                    .fixedSize()
                    .padding(.vertical, 12)
                }
                .padding(.horizontal, 11)
            }
        }
        .onReceive(timer) { _ in axTrusted = LaunchKeyTap.isTrusted }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = L("Nie udało się: %@", error.localizedDescription)
        }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }
}

/// Theme choice drawn like the display mode previews: a tiny Glade window in light or dark,
/// split diagonally for "System", with a blue frame around the chosen one.
private struct ThemeThumb: View {
    let mode: AppearanceMode
    let selected: Bool

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                LinearGradient(colors: [Color(red: 0.2, green: 0.25, blue: 0.7), Color(red: 0.12, green: 0.45, blue: 0.85)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                switch mode {
                case .light: MiniWindow(dark: false)
                case .dark: MiniWindow(dark: true)
                case .system:
                    ZStack {
                        MiniWindow(dark: false)
                        MiniWindow(dark: true).mask(Diagonal())
                    }
                }
            }
            .frame(width: 76, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5 + 3, style: .continuous)   // nested: inner 5 + gap 3
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2).padding(-3))
            Text(mode.title).font(.system(size: 12)).foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1).fixedSize()
        }
        .frame(width: 76)
        .contentShape(Rectangle())
    }
}

/// A small settings window: red dot, a tab bar, two rows with switches.
private struct MiniWindow: View {
    let dark: Bool
    var body: some View {
        let bg = dark ? Color(white: 0.14) : Color(white: 0.97)
        let card = dark ? Color(white: 0.22) : Color(white: 0.88)
        let line = dark ? Color(white: 0.55) : Color(white: 0.6)
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 3) {
                Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 4, height: 4)
                Spacer()
            }
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1).fill(i == 0 ? Color.accentColor : line).frame(width: 5, height: 4)
                }
            }
            .frame(maxWidth: .infinity)
            ForEach(0..<2, id: \.self) { i in
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 1).fill(line).frame(width: 18, height: 2.5)
                    Spacer()
                    Capsule().fill(i == 0 ? Color.accentColor : line.opacity(0.6)).frame(width: 9, height: 5)
                }
                .padding(.horizontal, 4)
                .frame(height: 9)
                .background(RoundedRectangle(cornerRadius: 2).fill(card))
            }
        }
        .padding(4)
        .frame(width: 58, height: 42, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(bg))
    }
}

/// The lower right half of a rectangle.
private struct Diagonal: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

private struct GeneralFooter: View {
    @ObservedObject var store: LayoutStore
    let controller: LauncherController
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
            HStack {
                Circle().fill(Color.green).frame(width: 7, height: 7)
                Text(L("%d aplikacji", store.allVisibleApps.count)).font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer()
                SmallButton(title: "Odśwież") { store.refreshInBackground(force: true) {} }
            }
            .padding(.horizontal, 22).frame(height: 46)
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
            HStack(spacing: 8) {
                SmallButton(title: "Uruchom ponownie", icon: "arrow.clockwise.circle") { controller.restart() }
                Spacer()
                SmallButton(title: "Zakończ") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 22).frame(height: 50)
        }
    }
}

/// Click, then press the keys you want. Esc cancels.
private struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            if shortcut != nil && !recording {
                Button { shortcut = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Usuń skrót")
            }
            SmallButton(title: recording ? "Naciśnij klawisze…" : (shortcut?.display ?? "Nagraj skrót")) {
                recording ? stop() : start()
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) { stop(); return nil }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let isFunctionKey = Self.fKeys.contains(Int(event.keyCode))
            // A plain letter would fire while typing; require a modifier unless it is F1–F12.
            if flags.intersection([.command, .option, .control]).isEmpty && !isFunctionKey { NSSound.beep(); return nil }
            var carbon: UInt32 = 0
            var text = ""
            if flags.contains(.control) { carbon |= UInt32(controlKey); text += "⌃" }
            if flags.contains(.option) { carbon |= UInt32(optionKey); text += "⌥" }
            if flags.contains(.shift) { carbon |= UInt32(shiftKey); text += "⇧" }
            if flags.contains(.command) { carbon |= UInt32(cmdKey); text += "⌘" }
            text += Self.keyName(event)
            shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: carbon, display: text)
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static let fKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
                                          kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
    private static let names: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_Space: L("Spacja"), kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    ]

    private static func keyName(_ event: NSEvent) -> String {
        if let name = names[Int(event.keyCode)] { return name }
        return (event.charactersIgnoringModifiers ?? "?").uppercased()
    }
}

// MARK: - Interface

/// One icon to pick: the picture, its name on hover, and a dot under the chosen one.
private struct AppIconThumb: View {
    let choice: AppIconChoice
    let selected: Bool
    @State private var hover = false
    var body: some View {
        VStack(spacing: 5) {
            Group {
                if let image = choice.image { Image(nsImage: image).resizable() } else { Color.secondary.opacity(0.2) }
            }
            .frame(width: 46, height: 46)
            .scaleEffect(hover ? 1.06 : 1)
            .animation(.easeOut(duration: 0.12), value: hover)
            Circle().fill(selected ? Color.accentColor : .clear).frame(width: 5, height: 5)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(choice.title)
    }
}

private struct InterfaceTab: View {
    @ObservedObject var prefs: Prefs
    let controller: LauncherController
    var body: some View {
        Card {
            Row(title: "Tryb wyświetlania") {
                HStack(spacing: 12) {
                    ForEach(DisplayMode.allCases) { mode in
                        ModeThumb(mode: mode, selected: prefs.displayMode == mode)
                            .onTapGesture { prefs.displayMode = mode }
                    }
                }
                .padding(.vertical, 10)
            }
            Row(title: "Ikona aplikacji") {
                HStack(spacing: 12) {
                    ForEach(AppIconChoice.allCases) { choice in
                        AppIconThumb(choice: choice, selected: prefs.appIcon == choice)
                            .onTapGesture { prefs.appIcon = choice }
                    }
                }
                .padding(.vertical, 8)
            }
            Row(title: "Pokazuj w Docku", note: "Kliknięcie ikony w Docku otwiera siatkę, jak w starym Launchpadzie.") {
                Switch(isOn: $prefs.showInDock)
            }
            Row(title: "Zakryj Dock", divider: false) { Switch(isOn: $prefs.hideDock) }
        }
        .padding(.bottom, 12)
        Section_(title: "Układ") {
            Card {
                Row(title: "Sortuj według", divider: false) {
                    ValueMenu(selection: Binding(get: { prefs.sortMode }, set: { controller.setSort($0) }),
                              options: SortMode.allCases.map { ($0, $0.title) })
                }
            }
            Card {
                Row(title: "Rozmiar ikon") {
                    Slider(value: $prefs.iconScale, in: 0.6...1.3).frame(width: 140).controlSize(.small)
                }
                Row(title: "Siatka ikon") {
                    HStack(spacing: 8) {
                        NumberStepper(value: $prefs.columns, range: 4...12)
                        Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(.secondary)
                        NumberStepper(value: $prefs.rows, range: 3...8)
                    }
                }
                Row(title: "Wypełnij puste miejsca",
                    note: "Ustawia aplikacje alfabetycznie, także w folderach, bez dziur między nimi.",
                    divider: false) {
                    SmallButton(title: "Uporządkuj") { controller.reorganize() }
                }
            }
            Card {
                Row(title: "Ukryj nazwy", divider: false) {
                    Switch(isOn: Binding(get: { !prefs.showNames }, set: { prefs.showNames = !$0 }))
                }
            }
        }
        Section_(title: "Tło") {
            Card {
                Row(title: "Rodzaj", divider: false) {
                    HStack(spacing: 14) {
                        Radio(title: "Tapeta systemowa", on: prefs.background == .wallpaper) { prefs.background = .wallpaper }
                        Radio(title: "Efekt szkła", on: prefs.background == .glass) { prefs.background = .glass }
                    }
                }
            }
        }
    }
}

private struct Radio: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    Circle().fill(on ? Color.accentColor : Color.primary.opacity(0.12)).frame(width: 14, height: 14)
                    if on { Circle().fill(.white).frame(width: 5, height: 5) }
                }
                Text(L(title)).font(.system(size: 13))
            }
        }
        .buttonStyle(.plain)
    }
}

private struct ModeThumb: View {
    let mode: DisplayMode
    let selected: Bool
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                LinearGradient(colors: [Color(red: 0.2, green: 0.25, blue: 0.7), Color(red: 0.12, green: 0.45, blue: 0.85)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if mode == .window {
                    RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.15).opacity(0.85)).padding(.horizontal, 9).padding(.vertical, 7)
                }
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in
                        GridRow { ForEach(0..<6, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 1).fill(.white.opacity(mode == .window ? 0.55 : 0.85))
                                .frame(width: 4, height: 4)
                        } }
                    }
                }
            }
            .frame(width: 80, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5 + 3, style: .continuous)   // nested: inner 5 + gap 3
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2).padding(-3))
            Text(mode.title).font(.system(size: 13)).foregroundStyle(selected ? .primary : .secondary)
        }
        .contentShape(Rectangle())
    }
}

/// "7 ⌃⌄" box like the reference's grid fields.
private struct NumberStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var body: some View {
        HStack(spacing: 0) {
            Text("\(value)").font(.system(size: 13).monospacedDigit()).frame(width: 26)
            VStack(spacing: 0) {
                Button { value = min(range.upperBound, value + 1) } label: {
                    Image(systemName: "chevron.up").font(.system(size: 7, weight: .bold)).frame(width: 14, height: 9)
                }
                Button { value = max(range.lowerBound, value - 1) } label: {
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).frame(width: 14, height: 9)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.leading, 6).padding(.trailing, 3)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.1)))
    }
}

// MARK: - Apps

private struct AppsTab: View {
    @ObservedObject var prefs: Prefs
    @ObservedObject var store: LayoutStore
    @State private var selected: String?

    var body: some View {
        Section_(title: "Źródła aplikacji") {
            Card {
                sourceRow("Aplikacje", "Domyślna ścieżka", path: nil)
                ForEach(prefs.extraSources, id: \.self) { path in
                    sourceRow((path as NSString).lastPathComponent, path, path: path)
                }
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                HStack(spacing: 0) {
                    Button { addSource() } label: { Image(systemName: "plus").frame(width: 24, height: 22) }
                    Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1, height: 13)
                    Button {
                        if let selected { prefs.extraSources.removeAll { $0 == selected } }
                        selected = nil
                    } label: { Image(systemName: "minus").frame(width: 24, height: 22) }
                        .disabled(selected == nil)
                    Spacer()
                }
                .font(.system(size: 12))
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
        Section_(title: "Ukryte aplikacje") {
            Card {
                Row(title: "Pokazuj ukryte w wyszukiwaniu", divider: false) { Switch(isOn: $prefs.showHiddenInSearch) }
            }
            Card {
                if store.hiddenItems.isEmpty {
                    VStack(spacing: 5) {
                        Text("Brak aplikacji").font(.system(size: 13, weight: .medium))
                        Text("Kliknij aplikację prawym przyciskiem, żeby ją ukryć")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    ForEach(Array(store.hiddenItems.enumerated()), id: \.element.id) { i, item in
                        Row(title: item.name, divider: i < store.hiddenItems.count - 1) {
                            SmallButton(title: "Pokaż") { store.unhide(item.id) }
                        }
                    }
                }
            }
        }
    }

    private func sourceRow(_ title: String, _ subtitle: String, path: String?) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "folder.fill").foregroundStyle(Color(red: 0.4, green: 0.72, blue: 1)).font(.system(size: 16))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(selected == path && path != nil ? Color.accentColor.opacity(0.25) : .clear)
        .contentShape(Rectangle())
        .onTapGesture { if path != nil { selected = path } }
    }

    private func addSource() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("Dodaj")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !prefs.extraSources.contains(url.path) {
            prefs.extraSources.append(url.path)
        }
    }
}

// MARK: - Advanced

private struct AdvancedTab: View {
    @ObservedObject var prefs: Prefs
    @ObservedObject var store: LayoutStore
    let controller: LauncherController
    @State private var confirmReset = false
    @State private var message: String?

    var body: some View {
        Section_(title: "Zachowanie") {
            Card {
                Row(title: "Pokazuj Glade na") {
                    ValueMenu(selection: $prefs.screen, options: ScreenChoice.allCases.map { ($0, $0.title) })
                }
                Row(title: "Powrót na pierwszą stronę",
                    note: "Otwieraj od pierwszej strony albo tam, gdzie skończyłeś przy ponownym otwarciu Glade") {
                    ValueMenu(selection: $prefs.returnAfter,
                              options: [(0, "Zawsze"), (1, "Po 1 minucie"), (5, "Po 5 minutach"),
                                        (15, "Po 15 minutach"), (-1, "Nigdy")])
                }
                Row(title: "Klik w puste miejsce zamyka") { Switch(isOn: $prefs.clickEmptyToClose) }
                Row(title: "Przytrzymaj Option, by usuwać", divider: false) { Switch(isOn: $prefs.optionToUninstall) }
            }
        }
        Section_(title: "Układ") {
            Card {
                Row(title: "Kopia układu",
                    note: message ?? "Importuj albo eksportuj układ Glade, żeby zrobić kopię, przywrócić ją albo przenieść na inny Mac") {
                    EmptyView()
                }
                HStack(spacing: 8) {
                    Spacer()
                    SmallButton(title: "Importuj") { importLayout() }
                    SmallButton(title: "Eksportuj") { exportLayout() }
                }
                .padding(.horizontal, 11).frame(height: 44)
            }
            Card {
                Row(title: "Uporządkuj układ", note: "Uporządkuj alfabetycznie albo wróć do układu domyślnego") {
                    EmptyView()
                }
                HStack(spacing: 8) {
                    Spacer()
                    SmallButton(title: "Przywróć domyślny", role: .destructive) { confirmReset = true }
                    SmallButton(title: "Uporządkuj") { controller.reorganize() }
                }
                .padding(.horizontal, 11).frame(height: 44)
            }
        }
        .confirmationDialog("Przywrócić domyślny układ ikon?", isPresented: $confirmReset) {
            Button("Przywróć", role: .destructive) {
                prefs.sortMode = .custom
                store.sortMode = .custom
                store.resetLayout()
            }
        } message: {
            Text("Twoja kolejność ikon, foldery i lista ukrytych aplikacji zostaną wyczyszczone. Narzędzia trafią do folderu „Inne”.")
        }
    }

    /// The settings window floats above the launcher, so file dialogs must go higher still.
    private static var aboveSettings: NSWindow.Level {
        NSWindow.Level(rawValue: (NSApp.windows.first { $0 is SettingsPanel && $0.isVisible }?.level.rawValue ?? 0) + 1)
    }

    private func exportLayout() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Glade-uklad.json"
        panel.allowedContentTypes = [.json]
        panel.level = Self.aboveSettings
        guard panel.runModal() == .OK, let url = panel.url, let data = store.exportLayout() else { return }
        do {
            try data.write(to: url)
            message = L("Zapisano: %@", url.lastPathComponent)
        } catch {
            message = L("Nie udało się zapisać: %@", error.localizedDescription)
        }
    }

    private func importLayout() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.level = Self.aboveSettings
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        message = store.importLayout(data) ? L("Wczytano układ z %@", url.lastPathComponent) : L("To nie jest plik układu Glade.")
    }
}

// MARK: - About

private struct AboutTab: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112)
            Text("Glade").font(.system(size: 20, weight: .semibold)).padding(.top, 4)
            Text(version)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
            Text("Klasyczny Launchpad na nowym macOS.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .padding(.top, 10)
            Text("© 2026 Theory Field")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?")(\(info?["CFBundleVersion"] as? String ?? "?"))"
    }
}

private struct AboutFooter: View {
    @ObservedObject var store: LayoutStore
    let controller: LauncherController
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1)
            HStack(spacing: 0) {
                Spacer()
                HStack(spacing: 8) {
                    SmallButton(title: "Sprawdź aktualizacje", icon: "arrow.down.circle") { Updates.check() }
                    SmallButton(title: "Uruchom ponownie", icon: "arrow.clockwise.circle") { controller.restart() }
                }
            }
            .padding(.horizontal, 22).frame(height: 54)
        }
    }
}
