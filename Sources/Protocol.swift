// The messages the keyboard firmware understands (now_playing.h in the qmk_firmware keymap).
import Foundation

enum Proto {
    static let ping: UInt8 = 0x01, begin: UInt8 = 0x02, data: UInt8 = 0x03, show: UInt8 = 0x04, clear: UInt8 = 0x05
    static let card: UInt8 = 0, ticker: UInt8 = 1
    static let cardHeight = 23, tickerHeight = 16
    static let maxBytes = 3072 // per strip, firmware's NP_MAX_BYTES

    /// Column-by-column bytes for a strip (bit y of a column = pixel row y), cut to what fits.
    static func pack(_ s: Strip) -> (width: Int, bytes: [UInt8]) {
        let cb = (s.height + 7) / 8
        let w = min(s.width, maxBytes / cb)
        var out = [UInt8](repeating: 0, count: w * cb)
        for x in 0..<w {
            for y in 0..<s.height where s[x, y] {
                out[x * cb + y / 8] |= UInt8(1 << (y % 8))
            }
        }
        return (w, out)
    }

    /// Messages that load one strip into the keyboard.
    static func messages(kind: UInt8, strip: Strip) -> [[UInt8]] {
        let (w, bytes) = pack(strip)
        var msgs: [[UInt8]] = [[begin, kind, UInt8(w & 0xFF), UInt8(w >> 8), UInt8(strip.height)]]
        var off = 0
        while off < bytes.count {
            let n = min(27, bytes.count - off)
            msgs.append([data, kind, UInt8(off & 0xFF), UInt8(off >> 8), UInt8(n)] + bytes[off..<off + n])
            off += n
        }
        return msgs
    }

    /// Everything the keyboard needs to show `text`: the big card strip, the ticker strip, then show.
    static func track(_ text: String) -> [[UInt8]] {
        messages(kind: card, strip: Render.strip(text, height: cardHeight))
            + messages(kind: ticker, strip: Render.strip(text, height: tickerHeight))
            + [[show]]
    }
}

extension Keyboard {
    /// Sends messages one at a time, waiting for each answer. Returns false on the first problem.
    func deliver(_ msgs: [[UInt8]]) -> Bool {
        for m in msgs {
            guard send(m), let r = waitForReply(timeout: 1), r.count >= 2, r[0] == m[0] else { return false }
            if m[0] != Proto.ping && r[1] != 0 { return false }
        }
        return true
    }
}
