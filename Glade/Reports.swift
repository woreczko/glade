import AppKit
@preconcurrency import MetricKit

/// Error reports, the same way Stackie does them.
/// Crashes come from the system (MetricKit): after Glade goes down, at the next launch we get a technical
/// description and ask whether to send it (or send it at once with "Always send"). By hand: menu bar
/// "Report a bug…" and "Send a suggestion…". Reports go to our report server, which opens an issue in a
/// private GitHub repository. We send only the version, system, Mac model, the place in the code and the
/// user's own words: never the list of apps or anything else from the Mac.
final class Reports: NSObject, MXMetricManagerSubscriber {
    static let shared = Reports()
    static let server = URL(string: "https://stackie.fieldtheory.workers.dev/report")!

    /// "Always send, don't ask".
    static var sendsAutomatically: Bool {
        get { UserDefaults.standard.bool(forKey: "autoSendReports") }
        set { UserDefaults.standard.set(newValue, forKey: "autoSendReports") }
    }

    struct Report: Encodable {
        var kind: String
        var title: String
        var signature = ""
        var details = ""
        var note = ""
        /// Where to answer, if the user gave an address.
        var contact = ""
        var version = "Glade " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")
        var system = "macOS " + ProcessInfo.processInfo.operatingSystemVersionString
        var model = Reports.model
    }

    /// At launch: listen to MetricKit; reports from earlier runs arrive at once or a bit later.
    func start() {
        MXMetricManager.shared.add(self)
        handle(MXMetricManager.shared.pastDiagnosticPayloads)
    }

    // MetricKit calls this on another thread; everything runs on the main one so one crash isn't sent twice.
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        nonisolated(unsafe) let payloads = payloads
        DispatchQueue.main.async { Reports.shared.handle(payloads) }
    }

    /// Crashes not handled yet (MetricKit can deliver the same payload twice).
    private func handle(_ payloads: [MXDiagnosticPayload]) {
        let d = UserDefaults.standard
        let seen = d.double(forKey: "lastReportPayload")
        let fresh = payloads.filter { $0.timeStampEnd.timeIntervalSince1970 > seen }
        guard let newest = fresh.map(\.timeStampEnd).max() else { return }
        d.set(newest.timeIntervalSince1970, forKey: "lastReportPayload")
        let reports = fresh.flatMap { $0.crashDiagnostics ?? [] }
            .compactMap { Reports.crashReport(json: $0.jsonRepresentation()) }
            .prefix(5)
        guard !reports.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if Reports.sendsAutomatically { reports.forEach { Reports.send($0) } } else { Reports.ask(Array(reports)) }
        }
    }

    // MARK: A crash, from MetricKit's JSON

    static func crashReport(json data: Data) -> Report? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let meta = root["diagnosticMetaData"] as? [String: Any] ?? [:]
        let exc = (meta["exceptionType"] as? Int).map(exceptionName) ?? "?"
        let sig = (meta["signal"] as? Int).map(signalName) ?? ""
        let frames = Self.frames(root["callStackTree"] as? [String: Any] ?? [:])
        // Places in Glade's own code (not system libraries) tell one crash from another.
        let own = frames.filter { $0.hasPrefix("Glade") }
        let place = own.first ?? frames.first ?? ""
        let what = [exc, sig].filter { !$0.isEmpty }.joined(separator: " ")
        var r = Report(kind: "awaria", title: "Glade: " + what + (place.isEmpty ? "" : " w " + place))
        r.signature = (["glade", exc, sig] + own.prefix(4)).joined(separator: "|")
        if let v = meta["appVersion"] as? String { r.version = "Glade " + v }
        if let os = meta["osVersion"] as? String { r.system = os }
        if let dev = meta["deviceType"] as? String { r.model = dev }
        let reason = meta["terminationReason"] as? String ?? ""
        let pretty = (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        r.details = (["\(exc) \(sig)", reason, "", "Wątek awarii (od góry):"] + frames.prefix(25).map { "  " + $0 } + ["", pretty])
            .joined(separator: "\n")
        return r
    }

    /// Frames of the crashed thread, deepest first: "Glade +0x1a2b".
    private static func frames(_ tree: [String: Any]) -> [String] {
        let stacks = tree["callStacks"] as? [[String: Any]] ?? []
        let stack = stacks.first { $0["threadAttributed"] as? Bool == true } ?? stacks.first ?? [:]
        var out: [String] = []
        var level = stack["callStackRootFrames"] as? [[String: Any]] ?? []
        while let f = level.first, out.count < 60 {
            let name = f["binaryName"] as? String ?? "?"
            let off = f["offsetIntoBinaryTextSegment"] as? Int ?? 0
            out.append("\(name) +0x\(String(off, radix: 16))")
            level = f["subFrames"] as? [[String: Any]] ?? []
        }
        return out
    }

    private static func exceptionName(_ t: Int) -> String {
        [1: "EXC_BAD_ACCESS", 2: "EXC_BAD_INSTRUCTION", 3: "EXC_ARITHMETIC", 5: "EXC_SOFTWARE", 6: "EXC_BREAKPOINT",
         10: "EXC_CRASH", 11: "EXC_RESOURCE", 12: "EXC_GUARD"][t] ?? "EXC_\(t)"
    }

    private static func signalName(_ s: Int) -> String {
        [4: "SIGILL", 5: "SIGTRAP", 6: "SIGABRT", 9: "SIGKILL", 10: "SIGBUS", 11: "SIGSEGV"][s] ?? (s == 0 ? "" : "SIG\(s)")
    }

    private static var model: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        return String(cString: buf)
    }

    // MARK: Sending

    static func send(_ r: Report, done: ((Bool) -> Void)? = nil) {
        var req = URLRequest(url: server)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try? JSONEncoder().encode(r)
        req.timeoutInterval = 20
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            let ok = (resp as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async { done?(ok) }
        }.resume()
    }

    // MARK: Dialogs

    /// After a crash: ask whether to send (with room for the user's words and "Always send").
    private static func ask(_ reports: [Report]) {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = L("Glade ostatnio się wyłączył")
        a.informativeText = L("Wysłać nam opis techniczny? To tylko miejsce awarii w kodzie, wersja i system, nic z Twojego Maca.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = L("Co wtedy robiłeś? (nieobowiązkowe)")
        a.accessoryView = field
        a.showsSuppressionButton = true
        a.suppressionButton?.title = L("Wysyłaj zawsze, bez pytania")
        a.addButton(withTitle: L("Wyślij"))
        a.addButton(withTitle: L("Nie wysyłaj"))
        a.window.initialFirstResponder = field
        let send = a.runModal() == .alertFirstButtonReturn
        if a.suppressionButton?.state == .on { sendsAutomatically = true }
        guard send else { return }
        for var r in reports { r.note = field.stringValue; Reports.send(r) }
    }

    /// "Report a bug": in the user's own words.
    static func askManual() {
        askText(kind: "błąd", title: L("Zgłoś błąd"),
                info: L("Opisz, co nie działa. Wyślemy też wersję Glade i systemu, nic więcej."))
    }

    /// "Send a suggestion": what to add, what to fix, what gets in the way.
    static func askFeedback() {
        askText(kind: "sugestia", title: L("Wyślij sugestię"),
                info: L("Co dodać, co poprawić, co przeszkadza? Czytamy każdą wiadomość."))
    }

    /// A dialog with room for text and an optional reply address.
    private static func askText(kind: String, title: String, info: String) {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 30, width: 320, height: 110)
        scroll.borderType = .bezelBorder
        let text = scroll.documentView as! NSTextView
        text.font = .systemFont(ofSize: 13)
        text.isRichText = false
        let mail = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 22))
        mail.placeholderString = L("E-mail, jeśli chcesz odpowiedzi (nieobowiązkowo)")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 140))
        box.addSubview(scroll)
        box.addSubview(mail)
        a.accessoryView = box
        a.addButton(withTitle: L("Wyślij"))
        a.addButton(withTitle: L("Anuluj"))
        a.window.initialFirstResponder = text
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let note = text.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return }
        let first = String(note.split(whereSeparator: \.isNewline).first ?? "").prefix(80)
        var r = Report(kind: kind, title: "Glade: " + first, note: note)
        r.contact = mail.stringValue.trimmingCharacters(in: .whitespaces)
        send(r) { ok in
            let b = NSAlert()
            b.messageText = ok ? (kind == "sugestia" ? L("Dziękujemy za sugestię!") : L("Dziękujemy, zgłoszenie wysłane."))
                               : L("Nie udało się wysłać. Sprawdź internet i spróbuj znowu.")
            b.runModal()
        }
    }
}
