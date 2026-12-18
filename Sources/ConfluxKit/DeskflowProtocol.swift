import Foundation

// Wire compatibility with the Synergy 1.6 subset negotiated by Deskflow.
// A frame length counts the payload only. All integers are big endian.
enum Wire {
    static func word(_ n: Int) -> [UInt8] {
        [UInt8(truncatingIfNeeded: n >> 8), UInt8(truncatingIfNeeded: n)]
    }
    static func long(_ n: Int) -> [UInt8] { word(n >> 16) + word(n) }
    static func number(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { ($0 << 8) | Int($1) }
    }
    static func packet(_ name: String, _ fields: [UInt8] = []) -> Data {
        let body = Array(name.utf8) + fields
        return Data(long(body.count) + body)
    }
}

struct DeskflowProtocol {
    static let hello = Wire.packet("Synergy", [0, 1, 0, 6])
    private(set) var pointerReceiver = false
    private(set) var remoteKeyboard: Bool?
    private var greeted = false
    private(set) var ready = false
    private var left = 0, top = 0, width = 0, height = 0
    private var x = 0, y = 0
    private var sequence = 0
    private var keys = [Int: Int]()
    private var buttons = Set<Int>()
    private let invalid = MonitorError("Unexpected receiver response.")

    mutating func receive(_ body: [UInt8]) throws -> [Data] {
        guard (4...1024).contains(body.count) else { throw invalid }
        if !greeted {
            guard body.count > 15, body.starts(with: Self.hello.dropFirst(4)),
                Wire.number(body[11..<15]) == body.count - 15
            else { throw invalid }
            pointerReceiver = body.dropFirst(15).elementsEqual("ConfluxPointer/1".utf8)
            greeted = true
            return [Wire.packet("QINF")]
        }
        switch String(decoding: body.prefix(4), as: UTF8.self) {
        case "KBRD":
            guard ready, pointerReceiver, body.count == 5, body[4] <= 1 else { throw invalid }
            remoteKeyboard = body[4] == 1
        case "DINF":
            guard body.count == 18 else { throw invalid }
            func signed(_ i: Int) -> Int {
                Int(Int16(truncatingIfNeeded: Wire.number(body[i..<i + 2])))
            }
            left = signed(4)
            top = signed(6)
            width = signed(8)
            height = signed(10)
            guard width > 0, height > 0, left + width <= 32768, top + height <= 32768 else { throw invalid }
            x = left + width / 2
            y = top + height / 2
            var result = [Wire.packet("CIAK")]
            if !ready {
                ready = true
                // One option pair. Disable clipboard exchange in both directions.
                result += [
                    Wire.packet("CROP"),
                    Wire.packet("DSOP", Wire.long(2) + Array("CLPS".utf8) + Wire.long(0)),
                ]
            }
            return result
        case "CNOP", "CALV": guard body.count == 4 else { throw invalid }
        case "CCLP": guard ready, body.count == 9 else { throw invalid }  // Never request clipboard data.
        default: throw invalid
        }
        return []
    }

    mutating func enter() -> Data {
        sequence += 1
        return Wire.packet("CINN", Wire.word(x) + Wire.word(y) + Wire.long(sequence) + Wire.word(0))
    }

    mutating func leave() -> [Data] {
        let releases = keys.map {
            Wire.packet("DKUP", Wire.word($0.value) + Wire.word(0) + Wire.word($0.key))
        }
        let ups = buttons.map { Wire.packet("DMUP", [UInt8($0)]) }
        keys.removeAll()
        buttons.removeAll()
        return releases + ups + [Wire.packet("COUT")]
    }

    mutating func key(code: Int, symbol: Int, mask: Int, down: Bool) -> Data? {
        guard !pointerReceiver else { return nil }
        let button = code + 1
        if !down {
            guard let symbol = keys.removeValue(forKey: button) else { return nil }
            return Wire.packet("DKUP", Wire.word(symbol) + Wire.word(mask) + Wire.word(button))
        }
        guard (1...65535).contains(symbol) else { return nil }
        if let held = keys[button] {
            return Wire.packet("DKRP", Wire.word(held) + Wire.word(mask) + Wire.word(1) + Wire.word(button))
        }
        keys[button] = symbol
        return Wire.packet("DKDN", Wire.word(symbol) + Wire.word(mask) + Wire.word(button))
    }

    mutating func button(_ id: Int, down: Bool) -> Data? {
        guard (1...5).contains(id) else { return nil }
        if down { buttons.insert(id) } else if buttons.remove(id) == nil { return nil }
        return Wire.packet(down ? "DMDN" : "DMUP", [UInt8(id)])
    }

    mutating func move(dx: Int, dy: Int) -> Data {
        if pointerReceiver {
            return Wire.packet("DMRM", Wire.word(Int(Int16(clamping: dx))) + Wire.word(Int(Int16(clamping: dy))))
        }
        x = min(max(left, x + dx), left + width - 1)
        y = min(max(top, y + dy), top + height - 1)
        return Wire.packet("DMMV", Wire.word(x) + Wire.word(y))
    }
}
