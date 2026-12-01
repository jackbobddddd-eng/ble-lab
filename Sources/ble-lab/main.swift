// main.swift — ble-lab: advertise Bluetooth LE identities from this Mac.
//
// The honest scope, first, because it decides what this tool is:
//
//   A Mac running CoreBluetooth advertises ONE LE peripheral at a time. There
//   is no API for two, and no amount of code changes that. So "put as many
//   devices on the air as I want, simultaneously" is not something this can do,
//   and this tool does not pretend it does.
//
// What it does do, and does exactly:
//
//   one identity       advertise a name you chose, for as long as you want
//   many over time     cycle a list of names at an interval, so a scanner sees
//                      identity after identity arrive (50-260 ms per change)
//   a verifiable tag   every packet carries one 128-bit UUID, so a scanner on
//                      another machine can prove the packets came from here
//
// Everything is a lab exercise on your own hardware: nothing connects to,
// pairs with or interferes with another device.

import CoreBluetooth
import Foundation

// MARK: - arguments

struct ParseError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

struct Options {
    var names: [String] = []
    var seconds: Double = 0            // 0 = run until Ctrl-C
    var interval: Double = 2.0         // seconds per identity in rotation mode
    var loop = false
    var list = false
    var json = false
    var quiet = false
    var name: String? = nil
    var count: Int = 1                 // how many generated names
    var prefix = "LabNode"
}

func usage() -> String {
    """
    ble-lab — advertise Bluetooth LE identities from this Mac.

    USAGE
      ble-lab --name <name> [--seconds N]     one identity
      ble-lab --name a --name b --interval 3  rotate through names
      ble-lab --count 10 [--prefix LabNode]   generate 10 names and rotate
      ble-lab --list                          show what was seen, then exit

    OPTIONS
      --name <name>        an identity to advertise; repeat for several
      --count N            generate N names (default 1, prefix LabNode)
      --prefix <text>      prefix for generated names (default LabNode)
      --interval <seconds> how long each identity stays on air (default 2)
      --seconds <seconds>  stop after this long; default is until Ctrl-C
      --loop               after the last name, start again at the first
      --json               machine-readable output, one object per event
      --quiet              only errors
      -h, --help           this text

    WHAT A MAC CAN ACTUALLY DO
      One identity is on the air at a time. CoreBluetooth advertises a single
      peripheral per process; starting a second replaces the first. So this
      tool advertises one, and for many it cycles them, which is what "many
      devices appearing over time" looks like to a scanner.

    THE TAG
      Every advertisement carries the 128-bit service UUID
        8EC90001-F315-4F60-9FB8-838830DAEA50
      so you can prove from another machine that a device is this tool.

    PERMISSION
      macOS asks once whether your terminal may use Bluetooth. If it was
      denied: System Settings > Privacy & Security > Bluetooth.
    """
}

func parse(_ argv: [String]) -> Result<Options, ParseError> {
    var o = Options()
    var it = argv.makeIterator()
    while let arg = it.next() {
        switch arg {
        case "--name":
            guard let v = it.next(), !v.isEmpty else { return .failure(ParseError(message: "--name needs a value")) }
            o.name = v
            o.names.append(v)
        case "--count":
            guard let v = it.next(), let n = Int(v), n > 0 else {
                return .failure(ParseError(message: "--count needs a positive number"))
            }
            o.count = n
        case "--prefix":
            guard let v = it.next(), !v.isEmpty else { return .failure(ParseError(message: "--prefix needs a value")) }
            o.prefix = v
        case "--interval":
            guard let v = it.next(), let n = Double(v), n >= 0.2 else {
                return .failure(ParseError(message: "--interval needs a number of at least 0.2"))
            }
            o.interval = n
        case "--seconds":
            guard let v = it.next(), let n = Double(v), n > 0 else {
                return .failure(ParseError(message: "--seconds needs a positive number"))
            }
            o.seconds = n
        case "--loop": o.loop = true
        case "--list": o.list = true
        case "--json": o.json = true
        case "--quiet": o.quiet = true
        case "-h", "--help": print(usage()); exit(0)
        default:
            return .failure(ParseError(message: "unknown option \(arg); see --help"))
        }
    }
    if o.list { return .success(o) }
    if o.names.isEmpty {
        if o.count > 1 || o.prefix != "LabNode" {
            o.names = (1...o.count).map { "\(o.prefix)-\($0)" }
        } else {
            return .failure(ParseError(message: "give at least one --name, or --count N to generate some"))
        }
    }
    return .success(o)
}

// MARK: - output

func emit(_ json: Bool, _ quiet: Bool, _ event: String,
          _ fields: [(String, Any)] = [], human: String) {
    if json {
        var obj: [String: Any] = ["event": event,
                                  "at": ISO8601DateFormatter().string(from: Date())]
        for (k, v) in fields { obj[k] = v }
        if let data = try? JSONSerialization.data(withJSONObject: obj,
                                                  options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8) {
            print(s)
            fflush(stdout)
        }
        return
    }
    guard !quiet else { return }
    print(human)
    fflush(stdout)
}

// MARK: - list mode

/// Scan for nearby LE advertisers and print them. Useful on a second Mac, or
/// on the same one, to check the tool's packets are on the air.
final class Scanner: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager!
    private var seen: [UUID: (name: String, rssi: Int, tagged: Bool)] = [:]
    private let tagUUID = Identity.labUUID
    private let json: Bool

    init(json: Bool) {
        self.json = json
        super.init()
        manager = CBCentralManager(delegate: self, queue: nil)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            if central.state == .unauthorized {
                FileHandle.standardError.write(
                    "Bluetooth permission denied.\n".data(using: .utf8)!)
                exit(1)
            }
            return
        }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        emit(json, false, "scanning", [], human: "scanning for 10 s…")
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name ?? "(no name)"
        let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let tagged = uuids.contains(tagUUID)
        if seen[peripheral.identifier] != nil { return }
        seen[peripheral.identifier] = (name, RSSI.intValue, tagged)
        let marker = tagged ? "  [ble-lab]" : ""
        emit(json, false, "discovered",
             [("name", name), ("rssi", RSSI.intValue), ("ble_lab", tagged)],
             human: "  \(name)  \(RSSI.intValue) dBm\(marker)")
    }

    func reportAndExit() {
        manager?.stopScan()
        let tagged = seen.values.filter { $0.tagged }.count
        emit(json, false, "summary",
             [("total", seen.count), ("ble_lab", tagged)],
             human: "\n\(seen.count) device(s), \(tagged) carrying the ble-lab tag")
        exit(0)
    }
}

// MARK: - rotation

/// Runs the identity list. One advertiser, renamed or replaced, and a timer
/// that decides when.
final class Runner {
    private var options: Options
    private var index = 0
    private var advertiser: Advertiser?
    private var deadline: Date?
    private var timer: Timer?

    init(options: Options) {
        self.options = options
    }

    func start() {
        if options.seconds > 0 {
            deadline = Date().addingTimeInterval(options.seconds)
        }
        announceNext()
        // a single repeating tick checks the stop time and moves on
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            if let d = self.deadline, Date() >= d {
                self.finish()
            }
        }
        signal(SIGINT) { _ in
            // Ctrl-C: stop cleanly so the controller releases the advertisement
            print("")
            exit(0)
        }
    }

    private func announceNext() {
        if index >= options.names.count {
            if options.loop {
                index = 0
            } else {
                finish()
                return
            }
        }
        let requested = options.names[index]
        let plan = Packet.plan(name: requested, serviceUUID: Identity.labUUID)
        let identity = Identity(name: plan.name, serviceUUID: Identity.labUUID,
                                includeTag: plan.includeTag)

        let adv = Advertiser(identity: identity)
        advertiser = adv
        adv.start(ready: { [weak self] in
            guard let self else { return }
            var fields: [(String, Any)] = [
                ("name", plan.name),
                ("requested_name", requested),
                ("packet_bytes", plan.required),
                ("packet_limit", plan.limit),
                ("name_fits", plan.fitsWhole),
                ("tag", plan.includeTag),
            ]
            if plan.name != requested { fields.append(("truncated", true)) }
            emit(self.options.json, self.options.quiet, "advertising", fields,
                 human: "advertising: \(plan.name)"
                     + (plan.includeTag ? "  [tagged]" : "  [name only, no tag]"))
            if let note = plan.note, !self.options.quiet {
                print("  note: \(note)")
            }
        }, failure: { [weak self] error in
            FileHandle.standardError.write("\(error)\n".data(using: .utf8)!)
            self?.finish(code: 1)
        })

        index += 1
        if index < options.names.count || options.loop {
            DispatchQueue.main.asyncAfter(deadline: .now() + options.interval) {
                self.announceNext()
            }
        } else if options.seconds == 0 {
            // single or last identity with no stop time: stay on air
            emit(options.json, options.quiet, "holding",
                 [("name", plan.name)],
                 human: "holding \(plan.name) on air; Ctrl-C to stop")
        }
    }

    private func finish(code: Int32 = 0) {
        timer?.invalidate()
        timer = nil
        advertiser?.stop {
            emit(self.options.json, self.options.quiet, "stopped", [], human: "stopped")
            exit(code)
        }
        // stop() may not call back if the manager is already gone
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.advertiser?.stop()
            emit(self.options.json, self.options.quiet, "stopped", [], human: "stopped")
            exit(code)
        }
    }
}

// MARK: - entry

let argv = Array(CommandLine.arguments.dropFirst())
let parsed = parse(argv)
let options: Options
switch parsed {
case .success(let o): options = o
case .failure(let error):
    FileHandle.standardError.write("ble-lab: \(error.message)\n".data(using: .utf8)!)
    exit(2)
}

if options.list {
    let scanner = Scanner(json: options.json)
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { scanner.reportAndExit() }
    RunLoop.main.run()
} else {
    let runner = Runner(options: options)
    runner.start()
    RunLoop.main.run()
}
