import Foundation

// Standard MCCS input selection never shares a write path with LG extensions.
public struct StandardInput: Equatable {
    public let id: Data
    public let ports: [Int]
    public let current: Int
    public let modelName: String

    init(id: Data, ports: [Int], current: Int, modelName: String = "External Display") {
        self.id = id
        self.ports = ports
        self.current = current
        self.modelName = modelName
    }

    public static func label(_ code: Int) -> String {
        let names = [
            1: "VGA 1", 2: "VGA 2", 3: "DVI 1", 4: "DVI 2", 15: "DisplayPort 1", 16: "DisplayPort 2",
            17: "HDMI 1",
            18: "HDMI 2",
        ]
        return names[code] ?? String(format: "Input 0x%02X", code)
    }

    static func selectors(_ capabilities: String) throws -> [Int] {
        let invalid = MonitorError("No reliable VCP 60 input list. Check DDC/CI or use the monitor menu.")
        // Match direct children only. A nested value of 60 is not the input feature.
        func field(_ name: String, in text: Substring, features: Bool = false) throws -> Substring {
            var input = text
            var result: Substring?
            func spaces() { input = input.drop(while: { $0.isWhitespace }) }
            spaces()
            while !input.isEmpty {
                let token = input.prefix { !$0.isWhitespace && $0 != "(" && $0 != ")" }
                guard !token.isEmpty else { throw invalid }
                if features && (token.count != 2 || !token.allSatisfy({ $0.isHexDigit })) { throw invalid }
                input = input.dropFirst(token.count)
                spaces()
                var body: Substring = ""
                if input.first == "(" {
                    input.removeFirst()
                    var depth = 1
                    let start = input.startIndex
                    while let c = input.first {
                        if c == "(" { depth += 1 }
                        if c == ")" { depth -= 1 }
                        if depth == 0 { break }
                        input.removeFirst()
                    }
                    guard depth == 0 else { throw invalid }
                    body = text[start..<input.startIndex]
                    input.removeFirst()
                    spaces()
                } else if !features {
                    throw invalid
                }
                if token == name {
                    guard result == nil else { throw invalid }
                    result = body
                }
            }
            guard let result else { throw invalid }
            return result
        }
        let raw = capabilities.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.first == "(", raw.last == ")" else { throw invalid }
        let vcp = try field("vcp", in: raw.dropFirst().dropLast())
        let list = try field("60", in: vcp, features: true)
        let ports = try list.split(whereSeparator: { $0.isWhitespace }).map { value -> Int in
            guard value.count == 2, value.allSatisfy({ $0.isHexDigit }), let n = Int(value, radix: 16),
                (1...254).contains(n)
            else { throw invalid }
            return n
        }
        guard ports.count >= 2, Set(ports).count == ports.count else { throw invalid }
        return ports
    }

    private static func inspect(_ link: MonitorDiscovery, expected: Data? = nil) throws -> Self {
        guard let id = link.standardID, expected == nil || expected == id else {
            throw MonitorError("The connected monitor changed. Set it up again.")
        }
        let ddc = DDCController(standardLink: link)
        let ports = try selectors(ddc.capabilities())
        let current = try ddc.get(0x60).value
        guard ports.contains(current) else { throw MonitorError("Current input missing from VCP 60 list.") }
        return Self(id: id, ports: ports, current: current, modelName: link.modelName)
    }
    public static func status() throws -> Self {
        let screens = try all()
        guard screens.count == 1 else { throw MonitorError("Choose a display in Conflux.") }
        return screens[0]
    }

    static func readAll() throws -> [Self] {
        try MonitorDiscovery.standardLinks().map { try inspect($0) }.sorted {
            $0.modelName == $1.modelName
                ? $0.id.lexicographicallyPrecedes($1.id) : $0.modelName < $1.modelName
        }
    }

    public static func all() throws -> [Self] {
        try Monitor.exclusive { try readAll() }
    }
    public func profile(other: Int, arrivalOnly: Bool) throws -> StandardProfile {
        guard ports.contains(other), other != current else {
            throw MonitorError("Choose another available input.")
        }
        return StandardProfile(id: id, home: current, other: other, arrivalOnly: arrivalOnly)
    }
    fileprivate static func change(
        id: Data, from: Int?, to: Int, allowed: [Int], arrival: Bool = false, canContinue: () -> Bool
    ) throws -> Self {
        let link = try MonitorDiscovery.standardLink(id: id)
        let before = try inspect(link, expected: id)
        guard from == nil || before.current == from, allowed.allSatisfy(before.ports.contains),
            arrival || allowed.contains(before.current), allowed.contains(to)
        else { throw MonitorError("Input or capability list changed. Request canceled.") }
        if before.current == to { return before }
        let packet = Frame.encode([3, 0x60, 0, UInt8(to)])
        usleep(220_000)
        guard canContinue() else { throw MonitorError("Switch interrupted.") }
        try link.send(packet, source: 0x51)
        Thread.sleep(forTimeInterval: 5)
        let after = try MonitorDiscovery.standardLink(id: id)
        guard after.standardID == id, try DDCController(standardLink: after).get(0x60).value == to else {
            throw MonitorError("Input readback disagreed. Use the monitor to return.")
        }
        return Self(id: id, ports: before.ports, current: to, modelName: before.modelName)
    }
}

public struct StandardReturnFailure: LocalizedError {
    public var errorDescription: String? {
        "Return unconfirmed. Select this Mac in the monitor’s Input menu, then refresh."
    }
}

public struct StandardProfile: Codable, Equatable {
    public let id: Data
    public let home, other: Int
    public let arrivalOnly: Bool
    public func test(canContinue: () -> Bool = { true }) throws -> StandardInput {
        try Monitor.exclusive {
            _ = try StandardInput.change(
                id: id, from: home, to: other, allowed: [home, other], canContinue: canContinue)
            Thread.sleep(forTimeInterval: 4)
            do {
                return try StandardInput.change(
                    id: id, from: other, to: home, allowed: [home, other], canContinue: canContinue)
            } catch {
                throw StandardReturnFailure()
            }
        }
    }
    public func select(local: Bool, canContinue: () -> Bool = { true }) throws -> StandardInput {
        guard local || !arrivalOnly else { throw MonitorError("Only the local input is enabled.") }
        return try Monitor.exclusive { try switchInput(local: local, canContinue: canContinue) }
    }

    func switchInput(local: Bool, canContinue: () -> Bool) throws -> StandardInput {
        guard home != other, local || !arrivalOnly else { throw MonitorError("Invalid destination.") }
        return try StandardInput.change(
            id: id, from: nil, to: local ? home : other, allowed: [home, other], arrival: arrivalOnly,
            canContinue: canContinue)
    }

    public func matches(_ screen: StandardInput) -> Bool {
        screen.id == id && home != other && screen.ports.contains(home) && screen.ports.contains(other)
    }
}
