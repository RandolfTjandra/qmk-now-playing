// qmk-now-playing: shows Apple Music's current track on a QMK keyboard's OLED.
import Foundation

let args = CommandLine.arguments
setvbuf(stdout, nil, _IOLBF, 0) // one line at a time, also when logging to a file

if args.count == 1 || args[1] == "run" {
    Daemon().run() // follow Apple Music and keep the keyboard up to date (Ctrl-C to stop)
}

func value(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

if args.count > 1 && args[1] == "render" {
    // qmk-now-playing render "text" [--height 16] [--size 13] [--font HiraginoSans-W6] [--out strip.png]
    let text = args.count > 2 ? args[2] : "now playing"
    let height = Int(value("--height") ?? "") ?? 16
    let size = Double(value("--size") ?? "").map { CGFloat($0) }
    let t0 = Date()
    let s = Render.strip(text, height: height, fontName: value("--font") ?? "HiraginoSans-W6", size: size)
    let ms = Date().timeIntervalSince(t0) * 1000
    let out = value("--out") ?? "strip.png"
    Render.savePNG(s, to: out)
    print(String(format: "%dx%d px in %.1f ms -> %@", s.width, s.height, ms, out))
    exit(0)
}

if args.count > 1 && args[1] == "ping" {
    // qmk-now-playing ping: checks the keyboard is there and answers.
    let kb = Keyboard()
    guard kb.waitForDevice(timeout: 2) else {
        print("keyboard not found (vendor 0x4273, product 0x7563, Raw HID). Is a build with RAW_ENABLE flashed?")
        exit(1)
    }
    for i in 1...3 {
        let t0 = Date()
        guard kb.send([0x01]) else { print("send failed"); exit(1) }
        guard let r = kb.waitForReply(timeout: 1) else { print("no reply"); exit(1) }
        let ms = Date().timeIntervalSince(t0) * 1000
        guard r.count >= 8, r[0] == 0x01, r[1] == UInt8(ascii: "N"), r[2] == UInt8(ascii: "P") else {
            print("unexpected reply: \(r.prefix(8).map { String(format: "%02x", $0) }.joined(separator: " "))")
            exit(1)
        }
        let up = UInt32(r[4]) | UInt32(r[5]) << 8 | UInt32(r[6]) << 16 | UInt32(r[7]) << 24
        print(String(format: "ping %d: reply in %.1f ms, protocol %d, keyboard up %.1f s", i, ms, r[3], Double(up) / 1000))
    }
    exit(0)
}

if args.count > 1 && (args[1] == "send" || args[1] == "clear") {
    // qmk-now-playing send "text": shows text on the keyboard (card, then ticker).
    // qmk-now-playing clear: takes the title off the keyboard.
    let kb = Keyboard()
    guard kb.waitForDevice(timeout: 2) else { print("keyboard not found"); exit(1) }
    let msgs = args[1] == "clear" ? [[Proto.clear]] : Proto.track(args.count > 2 ? args[2] : "now playing")
    let t0 = Date()
    guard kb.deliver(msgs) else { print("the keyboard didn't accept it (is the now-playing firmware flashed?)"); exit(1) }
    print(String(format: "sent %d messages in %.0f ms", msgs.count, Date().timeIntervalSince(t0) * 1000))
    if args[1] == "send" {
        // Keep the heartbeat going for a while, or the keyboard drops it after 10 s.
        let secs = Int(value("--hold") ?? "") ?? 60
        print("holding for \(secs) s (Ctrl-C to stop)")
        for _ in 0..<(secs / 3) {
            RunLoop.main.run(until: Date().addingTimeInterval(3))
            _ = kb.deliver([[Proto.ping]])
        }
    }
    exit(0)
}

print("usage: qmk-now-playing ping | send \"text\" [--hold 60] | clear | render \"text\" [--height 16] [--size 13] [--font NAME] [--out strip.png]")
