// Interactive.swift — type a name, it goes out, fast and repeated.
//
// The front door for the common case: run `ble-lab`, type a name, press Enter.
// That name is on the air immediately and stays on air, re-sent continuously,
// until you type another one or quit.
//
// Commands, because a prompt that only takes names cannot be steered:
//
//   <anything>     advertise that name now, replacing whatever is on air
//   /fast [n]      re-send every n seconds (default 0.05: as fast as the radio allows)
//   /hold          stop re-sending; leave the name up
//   /names         what is on air now, and how many times it has gone out
//   /loop a,b,c    cycle through a list instead of one name
//   /list          scan nearby for 5 s
//   /catalog       the built-in names
//   /help          this list
//   /quit          stop (Ctrl-D and Ctrl-C also work)
//
// Why /fast exists and what it means: a rename costs ~2 ms, but the radio only
// transmits a name every advertising interval (20-100 ms). So "as fast as
// possible" is a stream of re-sends, not a stream of new packets, and the tool
// says which it is doing.

import CoreBluetooth
import Foundation

final class InteractiveSession {
    private let engine: Engine
    private var options: Options
    private var names: [String] = []
    private var loopIndex = 0
    private var loopNames: [String] = []
    private var fastInterval: Double = 0.05
    private var fastTimer: Timer?
    private var currentName: String?
    private var resends = 0

    init(options: Options) {
        self.options = options
        // the engine holds one identity and never rotates on its own here:
        // the session decides when to re-send or change
        var o = options
        o.rotate = false
        o.loop = false
        self.engine = Engine(options: o)
        self.engine.onEvent = { [weak self] event in self?.handle(event) }
        self.engine.onTick = { _, _, _ in }
    }

    func start() {
        print("")
        print(Style.bold("ble-lab") + " — type a name, press Enter, it goes on air.")
        print(Style.dim("  /help for commands, /quit to stop"))
        print("")
        engine.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.prompt()
        }
    }

    private func prompt() {
        print(Style.cyan("name>"), terminator: " ")
        fflush(stdout)
        guard let raw = readLine(strippingNewline: true) else {
            quit()
            return
        }
        let line = raw.trimmingCharacters(in: .whitespaces)
        DispatchQueue.main.async { [weak self] in
            self?.command(line)
        }
    }

    private func command(_ line: String) {
        if line.isEmpty {
            prompt()
            return
        }
        if line.hasPrefix("/") {
            slash(line)
            return
        }
        // anything else is a name to put on air, right now
        put(line)
        prompt()
    }

    private func slash(_ line: String) {
        let parts = line.dropFirst().split(separator: " ", maxSplits: 1)
        let cmd = parts.first.map(String.init)?.lowercased() ?? ""
        let arg = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""

        switch cmd {
        case "quit", "q", "exit":
            quit()
        case "help", "h", "?":
            print("")
            print("  \(Style.bold("<name>"))        put that name on air now")
            print("  \(Style.bold("/fast [n]"))     re-send every n seconds (default \(String(format: "%.2f", fastInterval)))")
            print("  \(Style.bold("/hold"))          stop re-sending, leave the name up")
            print("  \(Style.bold("/loop a,b,c"))    cycle a list of names")
            print("  \(Style.bold("/names"))         what is on air, and how many sends")
            print("  \(Style.bold("/list"))          scan nearby for 5 s")
            print("  \(Style.bold("/catalog"))       the built-in names")
            print("  \(Style.bold("/quit"))          stop")
            print("")
            prompt()
        case "fast":
            if let n = Double(arg), n >= 0.01 {
                fastInterval = n
            }
            startFast()
            prompt()
        case "hold":
            stopFast()
            print(Style.dim("  holding \(currentName ?? "-"); no more re-sends"))
            prompt()
        case "names":
            if let name = currentName {
                print("  on air: \(Style.bold(name))   \(resends) send(s)")
            } else {
                print("  nothing on air yet — type a name")
            }
            prompt()
        case "loop":
            let list = arg.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !list.isEmpty else {
                print(Style.red("  /loop needs names: /loop iPhone,Galaxy S24"))
                prompt()
                return
            }
            loopNames = list
            loopIndex = 0
            print("  looping \(list.count) name(s)")
            nextLoopName()
            prompt()
        case "list":
            print(Style.dim("  scanning 5 s…"))
            scanAndPrint(seconds: 5)
        case "catalog":
            for category in Catalog.categories {
                let names = Catalog.inCategory(category).map { $0.name }
                print("  \(Style.cyan(category)): \(names.joined(separator: ", "))")
            }
            prompt()
        default:
            print(Style.red("  unknown command /\(cmd) — /help"))
            prompt()
        }
    }

    /// Put a name on air and keep re-sending it.
    private func put(_ name: String) {
        loopNames = []
        currentName = name
        engine.hold(name)
        startFast()
    }

    private func nextLoopName() {
        guard !loopNames.isEmpty else { return }
        let name = loopNames[loopIndex % loopNames.count]
        loopIndex += 1
        currentName = name
        engine.hold(name)
        if fastTimer == nil { startFast() }
    }

    private func startFast() {
        fastTimer?.invalidate()
        // A timer rather than a loop: each tick is one re-send, and the main
        // queue stays free for CoreBluetooth's callbacks.
        let t = Timer(timeInterval: fastInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            if !self.loopNames.isEmpty {
                self.nextLoopName()
                return
            }
            guard let name = self.currentName else { return }
            self.engine.hold(name)
            self.resends += 1
            if self.resends == 1 || self.resends % 20 == 0 {
                let rate = 1.0 / self.fastInterval
                print(Style.dim("  \(name) — \(String(format: "%.0f", rate)) sends/s, "
                                + "\(self.resends) so far"))
            }
        }
        RunLoop.main.add(t, forMode: .common)
        fastTimer = t
        let rate = 1.0 / fastInterval
        let meaning = fastInterval < Timing.airtimeFloor
            ? "faster than the radio can transmit; extra sends are wasted, not harmful"
            : "every send reaches the air"
        print(Style.dim("  re-sending every \(String(format: "%.2f", fastInterval))s "
                        + "(\(String(format: "%.0f", rate))/s) — \(meaning)"))
    }

    private func stopFast() {
        fastTimer?.invalidate()
        fastTimer = nil
    }

    private func handle(_ event: EngineEvent) {
        switch event {
        case .advertising(let name, let plan):
            let tag = plan.includeTag ? Style.dim(" [tagged]") : ""
            print(Style.green("  on air: ") + Style.bold(name) + tag)
            if let note = plan.note {
                print(Style.yellow("  note: \(note)"))
            }
        case .holding(let name):
            print(Style.dim("  holding \(name)"))
        case .failed(let error):
            FileHandle.standardError.write("ble-lab: \(error)\n".data(using: .utf8)!)
            exit(1)
        case .finished:
            break
        }
    }

    private func scanAndPrint(seconds: Double) {
        let scanner = InteractiveScanner(tag: Identity.labUUID)
        scanner.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            scanner.stopAndReport()
            self.prompt()
        }
    }

    private func quit() {
        stopFast()
        print("")
        print(Style.dim("  stopping…"))
        engine.stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { exit(0) }
    }
}

/// A small scanner for /list inside the session.
final class InteractiveScanner: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager!
    private var seen = Set<UUID>()
    private var count = 0
    private let tag: CBUUID

    init(tag: CBUUID) {
        self.tag = tag
        super.init()
        manager = CBCentralManager(delegate: self, queue: nil)
    }

    func start() {}

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard !seen.contains(peripheral.identifier) else { return }
        seen.insert(peripheral.identifier)
        count += 1
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name ?? "(no name)"
        let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let mark = uuids.contains(tag) ? Style.green("  [ble-lab]") : ""
        print("  \(name.padding(toLength: 24, withPad: " ", startingAt: 0)) \(RSSI.intValue) dBm\(mark)")
    }

    func stopAndReport() {
        manager?.stopScan()
        print(Style.dim("  \(count) device(s) seen"))
    }
}
