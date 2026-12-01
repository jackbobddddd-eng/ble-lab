// Catalog.swift — what a device appears as to the people looking at it.
//
// The point of the tool is a name that shows up in someone's Bluetooth list,
// so the names are organised the way a person thinks about them: by what the
// thing pretends to be, not by vendor. Each entry is a name that fits a legacy
// advertisement alongside the tag UUID where it can.

import Foundation

/// One thing that can appear in a Bluetooth list.
struct DevicePreset {
    let name: String
    let category: String
    /// How convincing it is when it appears: an iPhone name is expected in a
    /// room, a "Flipper Zero" is not.
    let believability: Int      // 1 (odd) .. 3 (everyday)
    let note: String
}

enum Catalog {
    static let categories: [String] = [
        "audio", "phone", "computer", "wearable", "peripheral",
        "home", "tv", "car", "beacon", "fun",
    ]

    /// Names kept to 26 bytes so they always appear whole; ones short enough to
    /// keep the tag too are marked in `note`.
    static let presets: [DevicePreset] = [
        // audio
        .init(name: "AirPods Pro", category: "audio", believability: 3,
              note: "Apple's earbuds; shows in the audio list"),
        .init(name: "AirPods Max", category: "audio", believability: 3,
              note: "Apple's over-ear; tagged"),
        .init(name: "Bose QC45", category: "audio", believability: 3,
              note: "Bose headphones; tagged"),
        .init(name: "JBL Flip 6", category: "audio", believability: 3,
              note: "portable speaker"),
        .init(name: "Sony WH-1000XM5", category: "audio", believability: 3,
              note: "Sony headphones"),
        .init(name: "Living Room TV", category: "audio", believability: 2,
              note: "a TV that takes audio connections"),
        .init(name: "Bose SoundLink", category: "audio", believability: 3,
              note: "Bose speaker"),

        // phone
        .init(name: "iPhone", category: "phone", believability: 3,
              note: "tagged; the most ordinary name in any room"),
        .init(name: "Galaxy S24", category: "phone", believability: 3,
              note: "Samsung phone"),
        .init(name: "Pixel 8", category: "phone", believability: 3,
              note: "Google phone"),
        .init(name: "iPhone 15", category: "phone", believability: 3,
              note: "Apple phone"),
        .init(name: "Nothing Phone", category: "phone", believability: 2,
              note: "Nothing's phone"),

        // computer
        .init(name: "MacBook Pro", category: "computer", believability: 3,
              note: "Apple laptop"),
        .init(name: "ThinkPad X1", category: "computer", believability: 3,
              note: "Lenovo laptop"),
        .init(name: "Surface Pro", category: "computer", believability: 3,
              note: "Microsoft tablet"),
        .init(name: "Dell XPS 13", category: "computer", believability: 3,
              note: "Dell laptop"),

        // wearable
        .init(name: "Apple Watch", category: "wearable", believability: 3,
              note: "Apple watch"),
        .init(name: "Garmin Fenix", category: "wearable", believability: 3,
              note: "Garmin watch"),
        .init(name: "Fitbit Charge", category: "wearable", believability: 3,
              note: "Fitbit band"),
        .init(name: "Whoop 4.0", category: "wearable", believability: 2,
              note: "Whoop strap"),

        // peripheral
        .init(name: "MX Master 3", category: "peripheral", believability: 3,
              note: "Logitech mouse"),
        .init(name: "Magic Keyboard", category: "peripheral", believability: 3,
              note: "Apple keyboard"),
        .init(name: "Keychron K2", category: "peripheral", believability: 3,
              note: "mechanical keyboard"),
        .init(name: "MX Keys", category: "peripheral", believability: 3,
              note: "Logitech keyboard; tagged"),

        // home
        .init(name: "Philips Hue", category: "home", believability: 3,
              note: "Hue bulb or bridge"),
        .init(name: "Nest Thermostat", category: "home", believability: 3,
              note: "Google thermostat"),
        .init(name: "August Lock", category: "home", believability: 2,
              note: "smart lock"),
        .init(name: "Roomba", category: "home", believability: 3,
              note: "robot vacuum; tagged"),

        // tv
        .init(name: "Chromecast", category: "tv", believability: 3,
              note: "Google streaming stick"),
        .init(name: "Apple TV", category: "tv", believability: 3,
              note: "Apple streaming box; tagged"),
        .init(name: "Roku Streambar", category: "tv", believability: 3,
              note: "Roku player"),
        .init(name: "Fire TV Stick", category: "tv", believability: 3,
              note: "Amazon streaming stick"),

        // car
        .init(name: "Tesla Model 3", category: "car", believability: 2,
              note: "a car's phone key"),
        .init(name: "BMW i4", category: "car", believability: 2,
              note: "a car's phone key"),
        .init(name: "CarPlay", category: "car", believability: 3,
              note: "Apple's car interface; tagged"),

        // beacon
        .init(name: "Tile Mate", category: "beacon", believability: 3,
              note: "Tile tracker"),
        .init(name: "AirTag", category: "beacon", believability: 3,
              note: "Apple tracker; tagged"),
        .init(name: "Chipolo ONE", category: "beacon", believability: 2,
              note: "Chipolo tracker"),

        // fun
        .init(name: "Flipper Zero", category: "fun", believability: 1,
              note: "a pentest tool's name; people notice this one"),
        .init(name: "Skynet", category: "fun", believability: 1,
              note: "tagged; a joke name"),
        .init(name: "Not A Real Device", category: "fun", believability: 1,
              note: "says what it is"),
    ]

    static func inCategory(_ c: String) -> [DevicePreset] {
        presets.filter { $0.category == c }
    }

    static func find(_ name: String) -> DevicePreset? {
        presets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Whether this name can carry the tag UUID in a legacy packet.
    static func isTagged(_ name: String) -> Bool {
        name.utf8.count <= Packet.legacyLimit - Packet.flagsBytes - 18 - 2
    }

    /// Everything that fits beside the tag UUID (8 bytes).
    static var tagged: [DevicePreset] {
        presets.filter { $0.name.utf8.count <= 8 }
    }
}
