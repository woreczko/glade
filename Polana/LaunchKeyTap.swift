import AppKit
import ApplicationServices
import os

/// Catches the physical F4 key (Spotlight icon on new Mac keyboards, Launchpad icon on older ones)
/// when it is pressed without fn, and opens Polana instead.
///
/// Needs Accessibility permission, because it has to stop the key from reaching the system.
final class LaunchKeyTap {
    /// 131 = Launchpad key (older keyboards), 177 = Spotlight key (F4 on Apple silicon MacBooks).
    static let keyCodes: Set<Int64> = [131, 177]
    static let log = Logger(subsystem: "pl.polana.Polana", category: "keys")

    var onPress: (() -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var waitTimer: Timer?

    static var isTrusted: Bool { AXIsProcessTrusted() }

    var isRunning: Bool { tap != nil }

    /// Starts now if permission is granted; otherwise shows the system prompt and starts once granted.
    func enable() {
        guard tap == nil else { return }
        if Self.isTrusted {
            start()
            return
        }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        waitTimer?.invalidate()
        waitTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard LaunchKeyTap.isTrusted else { return }
                timer.invalidate()
                self?.start()
            }
        }
    }

    func disable() {
        waitTimer?.invalidate()
        waitTimer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func start() {
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<LaunchKeyTap>.fromOpaque(userInfo).takeUnretainedValue()
                return MainActor.assumeIsolated { me.handle(type: type, event: event) }
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else {
            Self.log.error("Could not create the key event tap")
            return
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        Self.log.notice("Key tap running")
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if code >= 120 { Self.log.notice("key \(code, privacy: .public) type \(type.rawValue, privacy: .public)") }

        let modifiers = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
        guard Self.keyCodes.contains(code), modifiers.isEmpty else { return Unmanaged.passUnretained(event) }

        if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            DispatchQueue.main.async { self.onPress?() }
        }
        return nil // swallow it so Spotlight / Apps doesn't open as well
    }
}
