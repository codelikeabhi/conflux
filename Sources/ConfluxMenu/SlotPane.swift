import ConfluxKit
import SwiftUI

/// No background switching or persistent hardware IDs. The adapter re-probes
/// both devices immediately before acting on the destination chosen here.
final class SlotController: ObservableObject {
    struct Result: Decodable {
        var keyboard: String?
        var mouse: String?
        var slots: [Int]?
        var key: String?
        var error: String?
        var message: String?
        var valid: Bool {
            guard let slots, let key, keyboard != nil, mouse != nil else { return false }
            return key.count == 64 && key.allSatisfy(\.isHexDigit) && (1...2).contains(slots.count)
                && slots == Set(slots).sorted() && slots.allSatisfy { (1...3).contains($0) }
        }
    }

    @Published private(set) var pair: Result?
    @Published private(set) var status = ""
    @Published private(set) var working = false
    private var process: Process?

    func stop() {
        if let process, process.isRunning { process.terminate() }
        process = nil
        if working { status = "Stopped. Check the hardware slots." }
        working = false
        pair = nil
    }

    func run(slot: Int? = nil) {
        guard !working else { return }
        guard let helper = Bundle.main.url(forResource: "slots", withExtension: "py"),
            FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/python3")
        else {
            status = "Install Python 3 and HIDAPI with Homebrew first."
            return
        }
        var args = ["check"]
        if let slot {
            guard let pair, pair.valid, pair.slots?.contains(slot) == true, let key = pair.key else {
                return
            }
            args = ["move", String(slot), key]
        }
        pair = nil
        status = slot == nil ? "Checking Bluetooth slots…" : "Moving keyboard, then mouse…"
        working = true
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/python3")
        task.arguments = ["-I", "-S", "-B", helper.path] + args
        let output = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        process = task
        task.terminationHandler = { [weak self] task in
            let data = output.fileHandleForReading.readDataToEndOfFile()
            DispatchQueue.main.async {
                guard let self, self.process === task else { return }
                self.process = nil
                self.working = false
                guard task.terminationStatus == 0,
                    let result = try? JSONDecoder().decode(Result.self, from: data)
                else {
                    self.status = "Check both hardware slots before continuing."
                    return
                }
                if slot == nil && result.valid {
                    self.pair = result
                    self.status = ""
                } else {
                    self.status = result.message ?? result.error ?? "Couldn’t confirm the device change."
                }
            }
        }
        do {
            try task.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 35) { [weak self, weak task] in
                if let task, self?.process === task { self?.stop() }
            }
        } catch {
            stop()
            status = "Couldn’t open the Bluetooth helper."
        }
    }
}

struct SlotPane: View {
    @ObservedObject var controller: SlotController
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let pair = controller.pair, let keys = pair.keyboard, let mouse = pair.mouse {
                Label(keys, systemImage: "keyboard").lineLimit(1)
                Label(mouse, systemImage: "computermouse").lineLimit(1)
                Text(
                    "Check the slot goes to the same computer on both devices. Use the hardware buttons to return."
                )
                .fixedSize(horizontal: false, vertical: true)
                ForEach(pair.slots ?? [], id: \.self) { n in
                    PanelLink(name: "Move Both to Slot \(n)", icon: "arrow.right.circle") {
                        controller.run(slot: n)
                    }
                }
            } else {
                Label("Logitech Bluetooth", systemImage: "keyboard").font(.headline)
                Text(
                    controller.status.isEmpty
                        ? "Check for a keyboard and mouse with the same paired slot. Bluetooth Follow can switch the screen."
                        : controller.status
                ).fixedSize(horizontal: false, vertical: true)
                if controller.working {
                    ProgressView().controlSize(.small)
                } else {
                    PanelLink(name: "Check Devices", icon: "magnifyingglass") { controller.run() }
                    Text("Optional · brew install python hidapi").foregroundStyle(.secondary).textSelection(
                        .enabled)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).font(.system(size: 13))
    }
}
