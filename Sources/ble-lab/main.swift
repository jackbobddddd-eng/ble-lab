// main.swift — ble-lab: put a name of your choosing on Bluetooth, fast.
//
// The tool has one idea and does it well: you say what you want to appear in a
// Bluetooth list, and it appears. Everything else is about making that fast,
// clear and hard to get wrong.
//
//   ble-lab                          asks what you want, then runs it
//   ble-lab --pick audio             same, pre-filtered to a category
//   ble-lab --name "iPhone"          straight to it, no questions
//   ble-lab --count 20 --dwell 0.4   a whole list, cycled
//   ble-lab --list                   what is nearby right now
//
// What a Mac can do, measured, so the promises are real: one identity is on the
// air at a time, and renaming is effectively instant (25 renames in 2 ms), but
// the radio needs ~100 ms per name to transmit it. The default dwell sits above
// that line so every name actually reaches a scanner.

import CoreBluetooth
import Foundation

// MARK: - options

struct ParseError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

struct Options {
    var names: [String] = []
    var rotate = false
    var dwell: Double = Timing.defaultDwell
    var seconds: Double = 0            // 0 = until Ctrl-C
    var loop = true
    var loopExplicit = false
    var list = false
    var pickCategory: String? = nil
    var interactive = false
    var json = false
    var quiet = false
    var plain = false                  // no live status line, one line per name
    var noColor = false
    var count = 0
    var prefix = "LabNode"
    var scanSeconds: Double = 10
}

func usage() -> String {
    """
    \(Style.bold("ble-lab")) — put a name of your choosing on Bluetooth.

    \(Style.bold("USAGE"))
      ble-lab                            type a name, it goes out fast and repeats
      ble-lab --name "iPhone"            one name, straight away
      ble-lab --name a --name b --dwell 1  a list you wrote, cycled
      ble-lab --count 20                 twenty generated names, cycled
      ble-lab --pick audio               choose from a category, then run it
      ble-lab --list                     what is nearby right now

    \(Style.bold("THE SESSION"))
      Run it with no arguments and it waits for a name. Type one, press Enter,
      and it is on the air and re-sent continuously. Commands:
        /fast [n]     re-send every n seconds (default 0.05)
        /hold         stop re-sending, leave the name up
        /loop a,b,c   cycle a list
        /names        what is on air, and how many sends
        /list         scan nearby for 5 s
        /catalog      the built-in names
        /quit         stop

    \(Style.bold("WHAT APPEARS"))
      --name <name>       a name to advertise; repeat for several
      --count N           generate N names (LabNode-1 … LabNode-N), then hold the last
      --prefix <text>     prefix for generated names (default LabNode)
      --pick <category>   choose from the built-in names in a category:
                          \(Catalog.categories.joined(separator: ", "))
      --catalog           print every built-in name, with a note on each

    \(Style.bold("HOW FAST"))
      --dwell <seconds>   how long each name stays on air (default \(Timing.defaultDwell))
                          below \(Timing.airtimeFloor) the radio may not transmit every name
      --seconds <seconds> stop after this long; default is until Ctrl-C
      --loop              cycle after the last name; timed runs cycle by default
      --no-loop           hold the last name instead of starting again

    \(Style.bold("OUTPUT"))
      --plain             no live status line; print one line per name
      --json              one JSON object per event, for scripting
      --quiet             only errors
      --no-color          no ANSI colour
      -h, --help          this text

    \(Style.bold("THE TAG"))
      Names short enough carry the service UUID 8EC90001-F315-4F60-9FB8-838830DAEA50,
      so a scanner can prove the device is this tool. Longer names drop the tag
      to stay readable. The packet is 31 bytes: 8 of name beside the tag, 26 alone.

    \(Style.bold("PERMISSION"))
      macOS asks once whether your terminal may use Bluetooth.
      If denied: System Settings > Privacy & Security > Bluetooth.
    """
}

func parse(_ argv: [String]) -> Result<Options, ParseError> {
    var o = Options()
    var it = argv.makeIterator()

    func value(_ flag: String) -> Result<String, ParseError> {
        guard let v = it.next(), !v.isEmpty else {
            return .failure(ParseError(message: "\(flag) needs a value"))
        }
        return .success(v)
    }

    while let arg = it.next() {
        switch arg {
        case "--name":
            switch value(arg) {
            case .success(let v): o.names.append(v)
            case .failure(let e): return .failure(e)
            }
        case "--count":
            switch value(arg) {
            case .success(let v):
                guard let n = Int(v), n > 0 else {
                    return .failure(ParseError(message: "--count needs a positive number"))
                }
                o.count = n
            case .failure(let e): return .failure(e)
            }
        case "--prefix":
            switch value(arg) {
            case .success(let v): o.prefix = v
            case .failure(let e): return .failure(e)
            }
        case "--pick":
            switch value(arg) {
            case .success(let v):
                guard Catalog.categories.contains(v.lowercased()) else {
                    return .failure(ParseError(
                        message: "--pick needs one of: \(Catalog.categories.joined(separator: ", "))"))
                }
                o.pickCategory = v.lowercased()
            case .failure(let e): return .failure(e)
            }
        case "--dwell":
            switch value(arg) {
            case .success(let v):
                guard let n = Double(v), n >= 0.01 else {
                    return .failure(ParseError(message: "--dwell needs at least 0.01"))
                }
                o.dwell = n
            case .failure(let e): return .failure(e)
            }
        case "--seconds":
            switch value(arg) {
            case .success(let v):
                guard let n = Double(v), n > 0 else {
                    return .failure(ParseError(message: "--seconds needs a positive number"))
                }
                o.seconds = n
            case .failure(let e): return .failure(e)
            }
        case "--scan-seconds":
            switch value(arg) {
            case .success(let v): o.scanSeconds = Double(v) ?? 10
            case .failure(let e): return .failure(e)
            }
        case "--no-loop": o.loop = false; o.loopExplicit = true
        case "--loop": o.loop = true; o.loopExplicit = true
        case "--list": o.list = true
        case "--catalog":
            printCatalog()
            exit(0)
        case "--json": o.json = true
        case "--quiet": o.quiet = true
        case "--plain": o.plain = true
        case "--no-color": o.noColor = true
        case "-h", "--help":
            print(usage())
            exit(0)
        default:
            return .failure(ParseError(message: "unknown option \(arg); see --help"))
        }
    }

    if o.list { return .success(o) }

    // a bare `ble-lab` means: type a name and watch it go out
    if o.names.isEmpty && o.count == 0 {
        o.interactive = true
        return .success(o)
    }
    if o.names.isEmpty && o.count > 0 {
        o.names = (1...o.count).map { "\(o.prefix)-\($0)" }
    }
    o.rotate = o.names.count > 1
    if o.seconds == 0 && !o.loopExplicit {
        o.loop = false
    }
    return .success(o)
}

func printCatalog() {
    print(Style.bold("Built-in names") + Style.dim("  — pass any with --name, or pick a category in the prompt"))
    for category in Catalog.categories {
        print("")
        print(Style.cyan(category))
        for preset in Catalog.inCategory(category) {
            let mark = Catalog.isTagged(preset.name) ? Style.green("tag") : Style.dim("   ")
            print("  \(mark)  \(preset.name.padding(toLength: 22, withPad: " ", startingAt: 0))"
                  + Style.dim(preset.note))
        }
    }
    print("")
    print(Style.dim("tag = short enough to carry the ble-lab service UUID alongside the name"))
}

// MARK: - output

final class Output {
    let options: Options
    var status: StatusLine
    var lastNote: String?

    init(options: Options) {
        self.options = options
        let live = !options.plain && !options.json && !options.quiet
            && isatty(STDOUT_FILENO) == 1
        self.status = StatusLine(enabled: live)
    }

    func emit(_ event: String, _ fields: [(String, Any)] = [], human: String) {
        if options.json {
            var obj: [String: Any] = [
                "event": event,
                "at": ISO8601DateFormatter().string(from: Date()),
            ]
            for (k, v) in fields { obj[k] = v }
            if let data = try? JSONSerialization.data(withJSONObject: obj,
                                                      options: [.sortedKeys]),
               let s = String(data: data, encoding: .utf8) {
                print(s)
                fflush(stdout)
            }
            return
        }
        guard !options.quiet else { return }
        if status.enabled && !human.isEmpty {
            status.finish()
        }
        print(human)
        fflush(stdout)
    }

    func tick(name: String, held: Double, stats: EngineStats) {
        guard !options.plain, !options.json, !options.quiet else { return }
        let barWidth = 18
        let progress = min(1.0, held / max(options.dwell, 0.01))
        let filled = Int(progress * Double(barWidth))
        let bar = String(repeating: "=", count: filled)
            + String(repeating: "-", count: barWidth - filled)
        let nameField = name.padding(toLength: 22, withPad: " ", startingAt: 0)
        let speed = String(format: "%4.0f/min", Double(stats.perMinute))
        status.draw("\(Style.cyan(nameField)) [\(bar)] "
                    + String(format: "%.1fs", held)
                    + "   \(stats.advertised) sent  \(speed)")
    }
}

// MARK: - interactive setup

func askForOptions(base: Options) -> Options {
    var o = base

    print("")
    print(Style.bold("ble-lab") + " — what should show up in a Bluetooth list?")
    print("")

    if o.pickCategory == nil {
        print(Style.dim("  categories: ") + Catalog.categories.joined(separator: ", "))
        let category = Prompt.choice("  category (Enter for audio):",
                                     options: Catalog.categories, default: "audio")
        o.pickCategory = category
    }
    let category = o.pickCategory ?? "audio"
    let presets = Catalog.inCategory(category)

    print("")
    print("  \(Style.cyan(category)) names:")
    for (i, preset) in presets.enumerated() {
        print("    \(i + 1). \(preset.name)")
    }
    print("")

    var chosen: [String] = []
    if Prompt.yesNo("  use all of them?", default: true) {
        chosen = presets.map { $0.name }
    } else {
        while true {
            guard let answer = Prompt.line("  which ones? (numbers, comma separated, or a name)") else {
                break
            }
            if answer.isEmpty { break }
            let parts = answer.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            for part in parts {
                if let n = Int(part), n >= 1, n <= presets.count {
                    chosen.append(presets[n - 1].name)
                } else if !part.isEmpty {
                    chosen.append(part)     // their own name
                }
            }
            if !chosen.isEmpty { break }
            print(Style.red("  give at least one number or name"))
        }
    }
    if chosen.isEmpty { chosen = presets.map { $0.name } }

    print("")
    print("  how fast should they cycle?")
    print("    1. fast    \(String(format: "%.1f", Timing.airtimeFloor))s each — a scanner sees them arrive quickly")
    print("    2. normal  \(String(format: "%.1f", Timing.defaultDwell))s each — readable")
    print("    3. slow    1.5s each — a person can read the whole list")
    print("    4. hold    stay on one name until Ctrl-C")
    let pace = Prompt.choice("  choice (Enter for normal):",
                             options: ["1", "2", "3", "4"], default: "2")
    switch pace {
    case "1": o.dwell = Timing.airtimeFloor; o.loop = true; o.rotate = true
    case "3": o.dwell = 1.5; o.loop = true; o.rotate = true
    case "4":
        o.dwell = 0
        o.loop = false
        o.rotate = false
    default: o.dwell = Timing.defaultDwell; o.loop = true; o.rotate = true
    }

    o.names = chosen
    if !o.rotate { o.names = [chosen.first ?? "LabNode-1"] }

    print("")
    print("  \(Style.bold("ready:")) \(o.names.count) name(s), "
          + (o.rotate ? "\(String(format: "%.2f", o.dwell))s each" : "held until Ctrl-C"))
    print("  \(Style.dim("Ctrl-C stops."))")
    print("")
    return o
}

// MARK: - list mode

final class Scanner: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager!
    private var seen: [UUID: (name: String, rssi: Int, tagged: Bool)] = [:]
    private let tag: CBUUID
    private let json: Bool
    private let quiet: Bool

    init(tag: CBUUID, json: Bool, quiet: Bool) {
        self.tag = tag
        self.json = json
        self.quiet = quiet
        super.init()
        manager = CBCentralManager(delegate: self, queue: nil)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            central.scanForPeripherals(withServices: nil,
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        case .unauthorized:
            FileHandle.standardError.write(
                "Bluetooth permission denied. Allow your terminal in System Settings > "
                    .data(using: .utf8)!)
            exit(1)
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name ?? "(no name)"
        let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let tagged = uuids.contains(tag)
        if seen[peripheral.identifier] != nil { return }
        seen[peripheral.identifier] = (name, RSSI.intValue, tagged)
        if json {
            let obj: [String: Any] = ["event": "discovered", "name": name,
                                      "rssi": RSSI.intValue, "ble_lab": tagged]
            if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
               let s = String(data: d, encoding: .utf8) { print(s) }
        } else if !quiet {
            let mark = tagged ? Style.green("  [ble-lab]") : ""
            print("  \(name.padding(toLength: 24, withPad: " ", startingAt: 0)) \(RSSI.intValue) dBm\(mark)")
        }
        fflush(stdout)
    }

    func reportAndExit() {
        manager?.stopScan()
        let tagged = seen.values.filter { $0.tagged }.count
        if json {
            let obj: [String: Any] = ["event": "summary", "total": seen.count, "ble_lab": tagged]
            if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
               let s = String(data: d, encoding: .utf8) { print(s) }
        } else if !quiet {
            print("")
            print("\(seen.count) device(s), \(tagged) carrying the ble-lab tag")
        }
        exit(0)
    }
}

// MARK: - run

let argv = Array(CommandLine.arguments.dropFirst())
let parsed = parse(argv)
var options: Options
switch parsed {
case .success(let o): options = o
case .failure(let error):
    FileHandle.standardError.write("ble-lab: \(error.message)\n".data(using: .utf8)!)
    exit(2)
}

if options.list {
    let scanner = Scanner(tag: Identity.labUUID, json: options.json, quiet: options.quiet)
    if !options.json && !options.quiet {
        print("scanning for \(Int(options.scanSeconds)) s…")
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + options.scanSeconds) {
        scanner.reportAndExit()
    }
    RunLoop.main.run()
}

if options.interactive {
    let session = InteractiveSession(options: options)
    session.start()
    RunLoop.main.run()
    exit(0)
}

let output = Output(options: options)
let engine = Engine(options: options)

engine.onEvent = { event in
    switch event {
    case .advertising(let name, let plan):
        output.emit("advertising",
                    [("name", name),
                     ("packet_bytes", plan.required),
                     ("packet_limit", plan.limit),
                     ("tag", plan.includeTag),
                     ("fits", plan.fitsWhole)],
                    human: "\(Style.green("on air"))  \(name)"
                        + (plan.includeTag ? Style.dim("  [tagged]") : ""))
        if let note = plan.note, options.plain, !options.quiet {
            print(Style.yellow("  note: \(note)"))
        }
    case .holding(let name):
        output.emit("holding", [("name", name)],
                    human: "\(Style.dim("holding")) \(name) \(Style.dim("on air; Ctrl-C to stop"))")
    case .finished:
        output.emit("stopped", [], human: Style.dim("stopped"))
        exit(0)
    case .failed(let error):
        FileHandle.standardError.write("ble-lab: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

engine.onTick = { name, held, stats in
    output.tick(name: name, held: held, stats: stats)
}

if !options.json && !options.quiet {
    print("")
    print(Style.bold("ble-lab") + Style.dim("  — \(options.names.count) name(s), "
        + (options.rotate ? String(format: "%.2f", options.dwell) + "s each" : "held")
        + "; Ctrl-C stops"))
    print(Style.dim("  " + Timing.describe(dwell: options.dwell)))
    print("")
}

engine.start()

if options.seconds > 0 {
    DispatchQueue.main.asyncAfter(deadline: .now() + options.seconds) {
        engine.stop()
    }
}

signal(SIGINT) { _ in
    print("")
    exit(0)
}

RunLoop.main.run()
