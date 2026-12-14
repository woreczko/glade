import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var prefs: Prefs
    @ObservedObject var store: LayoutStore
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var confirmReset = false
    @State private var axTrusted = LaunchKeyTap.isTrusted
    private let axTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("Siatka") {
                Stepper("Kolumny: \(prefs.columns)", value: $prefs.columns, in: 4...12)
                Stepper("Wiersze: \(prefs.rows)", value: $prefs.rows, in: 3...8)
                LabeledContent("Rozmiar ikon") {
                    Slider(value: $prefs.iconScale, in: 0.6...1.3)
                        .frame(width: 200)
                }
                Toggle("Pokazuj nazwy aplikacji", isOn: $prefs.showNames)
            }

            Section("Wygląd") {
                Picker("Tło", selection: $prefs.background) {
                    ForEach(BackgroundStyle.allCases) { Text($0.title).tag($0) }
                }
            }

            Section("Otwieranie") {
                Picker("Skrót klawiszowy", selection: $prefs.hotKeyPreset) {
                    ForEach(HotKeyPreset.all.indices, id: \.self) { i in
                        Text(HotKeyPreset.all[i].title).tag(i)
                    }
                }
                Toggle("Klawisz F4 bez fn (ikona Spotlight lub Launchpad)", isOn: $prefs.systemKey)
                if prefs.systemKey && !axTrusted {
                    Text("Zezwól Polanie w Ustawieniach systemowych → Prywatność i ochrona → Dostępność. Klawisz zacznie działać od razu po włączeniu.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Toggle("Uruchamiaj przy logowaniu", isOn: $loginEnabled)
                    .onChange(of: loginEnabled) { _, on in setLogin(on) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Text("Skrót F4 z listy działa z klawiszem fn. Polanę możesz też przypiąć do Docka: kliknięcie otwiera i zamyka siatkę.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Ukryte aplikacje") {
                if store.hiddenItems.isEmpty {
                    Text("Brak. Kliknij ikonę prawym przyciskiem → Ukryj w Polanie.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.hiddenItems) { item in
                    HStack {
                        Image(nsImage: IconCache.shared.icon(for: item))
                            .resizable()
                            .frame(width: 22, height: 22)
                        Text(item.name)
                        Spacer()
                        Button("Pokaż") { store.unhide(item.id) }
                    }
                }
            }

            Section {
                Button("Przywróć domyślny układ ikon…", role: .destructive) { confirmReset = true }
            }
        }
        .formStyle(.grouped)
        .onReceive(axTimer) { _ in axTrusted = LaunchKeyTap.isTrusted }
        .frame(width: 480, height: 620)
        .confirmationDialog("Przywrócić domyślny układ ikon?", isPresented: $confirmReset) {
            Button("Przywróć", role: .destructive) { store.resetLayout() }
        } message: {
            Text("Twoja kolejność ikon, foldery i lista ukrytych aplikacji zostaną wyczyszczone. Narzędzia trafią do folderu „Inne”.")
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Nie udało się: \(error.localizedDescription)"
        }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }
}
