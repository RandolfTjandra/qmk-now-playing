// The long-running part: follows Apple Music and keeps the keyboard up to date.
import AppKit
import Foundation

final class Daemon {
    private let kb = Keyboard()
    private var text: String?        // what should be on the keyboard; nil = nothing playing
    private var sentText: String?    // what the keyboard has (nil = cleared / unknown)
    private var dirty = true         // keyboard needs an update
    private var heartbeat: Timer?

    func run() -> Never {
        log("qmk-now-playing started")
        kb.onConnect = { [weak self] up in
            guard let self else { return }
            self.log(up ? "keyboard connected" : "keyboard disconnected")
            self.sentText = nil
            self.dirty = true
            if up { DispatchQueue.main.async { self.sync() } }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] n in self?.musicChanged(n.userInfo ?? [:]) }

        askMusic()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.run()
        exit(0)
    }

    // Music posts this on play, pause, stop and every track change (sometimes twice).
    private func musicChanged(_ info: [AnyHashable: Any]) {
        let state = info["Player State"] as? String ?? ""
        if state == "Playing" {
            set(Daemon.label(name: info["Name"] as? String, artist: info["Artist"] as? String))
        } else {
            set(nil) // Paused or Stopped
        }
    }

    /// At start-up, asks Music what's playing (Music only announces changes). Skipped if Music
    /// isn't open, so this never launches it. macOS asks once for permission to control Music.
    private func askMusic() {
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.apple.Music" }) else {
            log("Music isn't open; waiting for it")
            return
        }
        let src = """
            tell application "Music"
                if player state is playing then return (name of current track) & "\\n" & (artist of current track)
                return ""
            end tell
            """
        var err: NSDictionary?
        guard let out = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue else {
            log("couldn't ask Music what's playing (\(err?["NSAppleScriptErrorMessage"] ?? "no permission?")); waiting for the next track")
            return
        }
        let parts = out.components(separatedBy: "\n")
        set(out.isEmpty ? nil : Daemon.label(name: parts.first, artist: parts.count > 1 ? parts[1] : nil))
    }

    static func label(name: String?, artist: String?) -> String {
        let n = (name ?? "").trimmingCharacters(in: .whitespaces), a = (artist ?? "").trimmingCharacters(in: .whitespaces)
        return a.isEmpty ? n : n.isEmpty ? a : "\(n) — \(a)"
    }

    private func set(_ t: String?) {
        if t == text && !dirty { return }
        if t != text { log(t.map { "playing: \($0)" } ?? "paused / stopped") }
        text = t
        dirty = true
        sync()
    }

    private var sending = false

    /// Sends the keyboard whatever it's missing. A track change that arrives mid-send (skipping
    /// quickly) waits for the send to finish, then goes out right after.
    private func sync() {
        guard !sending else { return }
        sending = true
        defer {
            sending = false
            if dirty && kb.device != nil && failures == 0 { DispatchQueue.main.async { self.sync() } }
        }
        guard dirty, kb.device != nil else { return }
        let target = text // what this send delivers; `text` may change while it's going out
        let ok: Bool
        if let t = target {
            if t == sentText { dirty = false; return }
            let msgs = Proto.track(t)
            let t0 = Date()
            ok = kb.deliver(msgs)
            if ok { log(String(format: "sent to keyboard (%d messages, %.0f ms)", msgs.count, Date().timeIntervalSince(t0) * 1000)) }
        } else {
            if sentText == nil && !dirty { return }
            ok = kb.deliver([[Proto.clear]])
        }
        if ok {
            sentText = target
            dirty = text != target // a newer track arrived mid-send: send that next
            failures = 0
        } else {
            failed("keyboard didn't accept the update; retrying in 3 s")
        }
    }

    private var failures = 0

    /// After a few failures in a row, forget the keyboard and look for it again: it may have
    /// restarted (flashing) and come back as a new device that macOS didn't announce.
    private func failed(_ why: String) {
        failures += 1
        log(why)
        if failures >= 3 {
            failures = 0
            kb.drop()
        }
    }

    private func tick() {
        if kb.device == nil { kb.rescan() }
        if dirty { sync() }
        if !sending && kb.device != nil && text != nil && !dirty { // heartbeat
            if kb.deliver([[Proto.ping]]) { failures = 0 } else { failed("keyboard didn't answer the heartbeat") }
        }
    }

    private func log(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        print("\(f.string(from: Date()))  \(s)")
    }
}
