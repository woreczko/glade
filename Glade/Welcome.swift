import SwiftUI

// The welcome card: a few pages with small looping demos, then "What's new".
// First launch shows everything; after an update only "What's new".

struct Release { let version: String; let date: String; let items: [String] }

/// Newest first. Add an entry here with every release.
var RELEASES: [Release] {[
    Release(version: "1.0.4", date: "14.12.2026", items: [
        L("Płynniejsze animacje w karcie powitalnej"),
    ]),
    Release(version: "1.0.3", date: "14.12.2026", items: [
        L("Opcja „Pokazuj w Docku”: klik w ikonę otwiera siatkę"),
        L("Niebieska kropka przy nowo zainstalowanych aplikacjach"),
        L("Strzałki chodzą po siatce, Enter otwiera"),
        L("Wyszukiwanie wybacza literówki i zna angielskie nazwy"),
        L("⌘-klik zaznacza kilka ikon, przeciągasz je razem"),
        L("Mniej pamięci, gdy Glade długo czeka w tle"),
    ]),
    Release(version: "1.0.2", date: "14.12.2026", items: [
        L("Karta powitalna i ta lista nowości"),
        L("Nowa ikona z dwiema szybkami, do wyboru jasna, ciemna albo systemowa"),
        L("Zgłaszanie błędów i sugestii z menu na pasku"),
        L("Dużo mniej pamięci w tle"),
        L("Zaokrąglenia ikon i folderów jak w macOS"),
        L("Zaznaczenie w wyszukiwaniu: równa, ciemna ramka wokół ikony"),
        L("Nazwy aplikacji bliżej ikon"),
        L("Ustawienia: proste ikonki zakładek, przyciski z obrysem, okno bez przewijania"),
        L("Przełączniki nie skaczą przy zmianie zakładki"),
        L("Ikony nie rozciągają się przy zmianie siatki"),
    ]),
    Release(version: "1.0.1", date: "14.12.2026", items: [
        L("Wersja notaryzowana przez Apple: instaluje się dwuklikiem"),
    ]),
    Release(version: "1.0", date: "14.12.2026", items: [
        L("Klasyczny Launchpad: strony, foldery, przeciąganie i szukanie"),
        L("Tło z tapety pulpitu, także z tapet ruchomych"),
        L("F4, własny skrót albo gorący róg"),
        L("Pełny ekran albo okno; jasny, ciemny albo systemowy motyw"),
        L("Sortowanie, ukryte aplikacje, kopia układu"),
        L("Polski i angielski; aktualizacje same się instalują"),
    ]),
]}

enum Welcome {
    static var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }

    /// What to show at launch: nil, everything (first run) or only what's new (after an update).
    static func pending() -> WelcomeView.Mode? {
        let d = UserDefaults.standard
        guard let seen = d.string(forKey: "welcomeSeenVersion") else {
            // Someone who used Glade before the card existed is not a new user.
            // Registered defaults always answer object(forKey:), so look only at what was really saved.
            let saved = d.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["columns"] != nil
            return saved ? .whatsNew : .full
        }
        return seen.compare(currentVersion, options: .numeric) == .orderedAscending ? .whatsNew : nil
    }

    static func markSeen() { UserDefaults.standard.set(currentVersion, forKey: "welcomeSeenVersion") }
}

private let demoBackground = LinearGradient(colors: [Color(red: 0.36, green: 0.78, blue: 0.95), Color(red: 0.12, green: 0.28, blue: 0.92)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing)
private let tileColors: [Color] = [
    Color(red: 0.2, green: 0.5, blue: 1), Color(red: 0.25, green: 0.78, blue: 0.45), Color(red: 1, green: 0.6, blue: 0.2),
    Color(red: 0.95, green: 0.3, blue: 0.4), Color(red: 0.6, green: 0.4, blue: 0.95), Color(red: 0.15, green: 0.75, blue: 0.8),
    Color(red: 1, green: 0.8, blue: 0.25), Color(red: 0.45, green: 0.5, blue: 0.6),
]

struct WelcomeView: View {
    enum Mode { case full, whatsNew }

    let mode: Mode
    var close: () -> Void
    @State private var page = 0

    private struct Page { let title: String; let text: String; let demo: AnyView }

    private var pages: [Page] {
        guard mode == .full else { return [] }
        return [
            Page(title: L("Witaj w Glade"),
                 text: L("Klasyczny Launchpad wrócił. Otwierasz go klawiszem F4, ikoną w pasku menu albo własnym skrótem."),
                 demo: AnyView(DemoGrid())),
            Page(title: L("Strony i foldery"),
                 text: L("Przesuń dwoma palcami, żeby zmienić stronę. Upuść ikonę na inną, a powstanie folder."),
                 demo: AnyView(DemoFolder())),
            Page(title: L("Po prostu pisz"),
                 text: L("Szukanie zaczyna się samo. Strzałki wybierają aplikację, Enter ją otwiera."),
                 demo: AnyView(DemoSearch())),
            Page(title: L("Po swojemu"),
                 text: L("Rozmiar ikon, siatka, motyw i tło z Twojej tapety. Wszystko w ustawieniach pod ⌘,."),
                 demo: AnyView(DemoSizes())),
        ]
    }

    var body: some View {
        let count = pages.count + 1
        let onChangelog = page >= pages.count
        VStack(spacing: 0) {
            ZStack {
                if !onChangelog {
                    pages[page].demo.id(page).transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    Changelog().transition(.opacity)
                }
            }
            .frame(height: onChangelog ? 380 : 260)
            .frame(maxWidth: .infinity)
            .background { if !onChangelog { demoBackground } }
            .clipped()

            if !onChangelog {
                VStack(alignment: .leading, spacing: 8) {
                    Text(pages[page].title).font(.system(size: 24, weight: .semibold)).tracking(-0.5)
                    Text(pages[page].text).font(.system(size: 13.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 20, leading: 26, bottom: 0, trailing: 26))
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if count > 1 {
                    ForEach(0..<count, id: \.self) { i in
                        Capsule().fill(Color.primary.opacity(i == page ? 0.8 : 0.15))
                            .frame(width: i == page ? 18 : 6, height: 6)
                            .onTapGesture { withAnimation(.spring(response: 0.35)) { page = i } }
                    }
                }
                Spacer()
                if page > 0 {
                    Button(L("Wstecz")) { withAnimation(.spring(response: 0.35)) { page -= 1 } }
                        .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.trailing, 10)
                }
                Button {
                    if page < count - 1 { withAnimation(.spring(response: 0.35)) { page += 1 } } else { close() }
                } label: {
                    Text(page < count - 1 ? L("Dalej") : L("Zaczynamy"))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 18).frame(height: 32)
                        .background(Capsule().fill(Color.accentColor))
                }
                .buttonStyle(.plain).keyboardShortcut(.defaultAction)
            }
            .padding(EdgeInsets(top: 12, leading: 26, bottom: 20, trailing: 22))
        }
        .frame(width: 560, height: 470)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(onChangelog ? Color.secondary : .white.opacity(0.85))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(onChangelog ? Color.primary.opacity(0.07) : .white.opacity(0.18)))
            }
            .buttonStyle(.plain).keyboardShortcut(.cancelAction).padding(12)
        }
    }
}

// MARK: - What's new

private struct Changelog: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Co nowego")).font(.system(size: 24, weight: .semibold)).tracking(-0.5)
            Text(L("Wersja %@", Welcome.currentVersion)).font(.system(size: 12)).foregroundStyle(.secondary).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(RELEASES, id: \.version) { r in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(r.version).font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(r.version == Welcome.currentVersion ? Color.white : Color.primary)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(Capsule().fill(r.version == Welcome.currentVersion
                                                               ? Color.accentColor : Color.primary.opacity(0.07)))
                                Text(r.date).font(.system(size: 11)).foregroundStyle(.tertiary)
                            }
                            ForEach(r.items, id: \.self) { item in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle().fill(Color.primary.opacity(0.35)).frame(width: 4, height: 4).padding(.top, 6)
                                    Text(item).font(.system(size: 12.5)).foregroundStyle(.primary.opacity(0.8))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
        .padding(EdgeInsets(top: 26, leading: 26, bottom: 0, trailing: 26))
    }
}

// MARK: - Demos (looping, driven by time)

private struct Loop<C: View>: View {
    var period: Double
    @ViewBuilder var content: (Double) -> C
    var body: some View {
        TimelineView(.animation) { tl in
            content(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period)
        }
    }
}

/// Smooth 0→1 between a and b.
private func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
    let x = min(1, max(0, (t - a) / (b - a)))
    return x * x * (3 - 2 * x)
}

private struct Tile: View {
    let color: Color
    var size: CGFloat = 44
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(LinearGradient(colors: [color.opacity(0.85), color], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
    }
}

/// Icons pop in one after another, like the grid opening.
private struct DemoGrid: View {
    var body: some View {
        Loop(period: 4) { t in
            Grid(horizontalSpacing: 22, verticalSpacing: 20) {
                ForEach(0..<3) { r in
                    GridRow {
                        ForEach(0..<5) { c in
                            let i = r * 5 + c
                            let p = ease(t, 0.05 + Double(i) * 0.025, 0.2 + Double(i) * 0.025) * (1 - ease(t, 0.88, 0.98))
                            Tile(color: tileColors[i % tileColors.count])
                                .scaleEffect(0.6 + 0.4 * p).opacity(p)
                        }
                    }
                }
            }
        }
    }
}

/// One icon is dragged onto another and they become a folder.
private struct DemoFolder: View {
    var body: some View {
        Loop(period: 4) { t in
            // Each loop starts afresh: the two icons fade in apart, the folder fades out at the end,
            // so nothing jumps back across the card when the loop restarts.
            let appear = ease(t, 0, 0.1)
            let move = ease(t, 0.15, 0.45)
            let merged = ease(t, 0.5, 0.62)
            let folder = merged * (1 - ease(t, 0.86, 0.96))
            ZStack {
                // The folder that appears.
                RoundedRectangle(cornerRadius: 22 * 0.24 + (66 - 22 * 2 - 5) / 2, style: .continuous)
                    .fill(.white.opacity(0.35))
                    .frame(width: 66, height: 66)
                    .overlay {
                        HStack(spacing: 5) {
                            Tile(color: tileColors[0], size: 22)
                            Tile(color: tileColors[1], size: 22)
                        }
                    }
                    .scaleEffect(0.7 + 0.3 * merged).opacity(folder)
                Tile(color: tileColors[0], size: 52).opacity(appear * (1 - merged))
                Tile(color: tileColors[1], size: 52)
                    .scaleEffect(1.1 - 0.1 * move)
                    .offset(x: 130 * (1 - move), y: 30 * (1 - move))
                    .opacity(appear * (1 - merged))
                Image(systemName: "cursorarrow").font(.system(size: 22)).foregroundStyle(.white)
                    .shadow(radius: 2)
                    .offset(x: 130 * (1 - move) + 18, y: 30 * (1 - move) + 18)
                    .opacity(appear * (1 - merged))
            }
        }
    }
}

/// Letters appear in the search field and the matching app gets its frame.
private struct DemoSearch: View {
    private let word = "Notes"
    var body: some View {
        Loop(period: 4.5) { t in
            let typed = Int(ease(t, 0.1, 0.5) * Double(word.count) + 0.0001)
            let found = typed >= 2
            let fade = 1 - ease(t, 0.86, 0.96)
            VStack(spacing: 26) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11))
                    // The typed word fades before the loop clears it; the caret keeps blinking.
                    let typedText = Text(String(word.prefix(typed))).foregroundStyle(.white.opacity(fade))
                    Text("\(typedText)\(Int(t * 9) % 2 == 0 ? "|" : " ")").font(.system(size: 13))
                    Spacer()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).frame(width: 230, height: 30)
                .background(Capsule().fill(.white.opacity(0.22)))
                HStack(spacing: 26) {
                    ForEach(0..<3) { i in
                        let match = i == 0
                        Tile(color: tileColors[[6, 2, 4][i]], size: 52)
                            .padding(6)
                            .background {
                                if match && found {
                                    RoundedRectangle(cornerRadius: 52 * 0.24 + 6, style: .continuous)
                                        .fill(Color(red: 0.02, green: 0.09, blue: 0.27).opacity(0.62 * fade))
                                }
                            }
                            .opacity(found && !match ? 1 - fade : 1)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: found)
            }
        }
    }
}

/// The grid grows and shrinks, like the icon size slider.
private struct DemoSizes: View {
    var body: some View {
        Loop(period: 4) { t in
            let s = 0.75 + 0.35 * (0.5 - 0.5 * cos(t * 2 * .pi))
            Grid(horizontalSpacing: 18 * s, verticalSpacing: 16 * s) {
                ForEach(0..<2) { r in
                    GridRow {
                        ForEach(0..<4) { c in Tile(color: tileColors[(r * 4 + c + 3) % tileColors.count], size: 44 * s) }
                    }
                }
            }
        }
    }
}
