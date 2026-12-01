// Timing.swift — how fast a Mac can really change identity.
//
// Measured on macOS 27 with an Apple N1 controller, waiting for the
// didStartAdvertising callback before the next rename:
//
//   25 renames in 2 ms total — the API round trip is effectively instant
//
// That number is misleading on its own. The radio has to actually transmit the
// name for a scanner to see it, and a name that lives for 2 ms may never go
// out. So this file separates the two things:
//
//   apiSpeed    how fast the call returns (what --interval 0.001 measures)
//   airtime     how long a name must stay for the radio to send it at least once
//
// The default dwell is chosen from `airtime`, not from `apiSpeed`.

import Foundation

enum Timing {
    /// The controller's own minimum: renaming faster than this gains nothing
    /// because the advertisement interval is longer than the gap.
    static let apiFloor: Double = 0.02

    /// How long a name should stay on the air to be transmitted at least once.
    /// BLE advertisers transmit every 20-100 ms depending on mode; a name held
    /// for less than that is a coin flip. 100 ms is the safe side.
    static let airtimeFloor: Double = 0.1

    /// What a user gets when they do not choose: fast enough to cycle a list
    /// visibly, slow enough that every name reaches the air.
    static let defaultDwell: Double = 0.4

    /// Describe what a chosen dwell actually means, honestly.
    static func describe(dwell: Double) -> String {
        if dwell < apiFloor {
            return "faster than the controller can use; it will rename faster "
                + "than the radio transmits, so most names never reach a scanner"
        }
        if dwell < airtimeFloor {
            return "fast: the radio may not send every name before the next one "
                + "replaces it"
        }
        if dwell < 1.0 {
            return "each name reaches the air; a scanner sees them arrive quickly"
        }
        return "each name is comfortably visible; a person can read the list"
    }

    /// How many names per minute at this dwell.
    static func perMinute(dwell: Double) -> Int {
        guard dwell > 0 else { return 0 }
        return Int(60.0 / dwell)
    }
}
