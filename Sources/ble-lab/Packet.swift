// Packet.swift — work out what a scanner will actually see.
//
// This is the part that keeps the tool honest. The controller accepts a
// 60-byte local name without complaint, but a legacy BLE advertisement is 31
// bytes and the name is not the only thing in it. Rather than printing "we are
// advertising LabNode-with-a-very-long-name" and letting you believe it, this
// computes the size and says whether the name fits.

import CoreBluetooth
import Foundation

/// BLE advertising packet sizing.
///
/// A legacy advertisement is 31 bytes of payload. Flags take 3 bytes and are
/// always present. A local name takes 2 bytes of header plus its UTF-8 length.
/// A 128-bit service UUID takes 18 bytes (2 header + 16), a 16-bit one 4 bytes.
enum Packet {
    static let legacyLimit = 31
    static let flagsBytes = 3

    /// Bytes the advertisement needs if the tag UUID is the only extra field.
    ///
    /// When the name does not fit beside the UUID, the tool drops the UUID and
    /// keeps the name: a name a scanner can see beats a tag it cannot. So this
    /// is the *best case* size, and `plan` decides which field is dropped.
    static func requiredBytes(name: String, serviceUUID: CBUUID) -> Int {
        var total = flagsBytes
        let nameBytes = name.utf8.count
        if nameBytes > 0 {
            total += 2 + nameBytes
        }
        total += uuidBytes(serviceUUID)
        return total
    }

    /// How many bytes a service UUID costs in the packet.
    static func uuidBytes(_ uuid: CBUUID) -> Int {
        // CBUUID.data.length is 2 for a 16-bit UUID, 4 for 32-bit, 16 for 128-bit
        switch uuid.data.count {
        case 2: return 4        // 2 header + 2
        case 4: return 6        // 2 header + 4
        default: return 18      // 2 header + 16
        }
    }

    /// The longest name that fits alongside flags and this UUID.
    static func maxNameLength(serviceUUID: CBUUID) -> Int {
        legacyLimit - flagsBytes - uuidBytes(serviceUUID) - 2
    }

    /// What will actually go into the advertisement, and why.
    ///
    /// Three outcomes, in order of preference:
    ///
    ///   withTag   flags + name + the 128-bit tag UUID, all inside 31 bytes
    ///   nameOnly  the name fits on its own, so the tag is dropped
    ///   truncated the name is too long even alone; it is cut to fit and the
    ///             report says so, because a silently shortened name is a lie
    ///
    /// A name longer than 29 bytes cannot be advertised whole in a legacy
    /// packet, whatever is dropped. Nothing here can change that: it is the
    /// packet format, not this tool.
    struct Plan {
        let name: String          // the name as it will be sent, possibly cut
        let includeTag: Bool
        let required: Int
        let limit: Int
        let fitsWhole: Bool
        let maxName: Int          // longest name that fits beside the tag
        let maxNameAlone: Int     // longest name that fits with no tag
        let note: String?
    }

    static func plan(name: String, serviceUUID: CBUUID) -> Plan {
        let maxAlone = legacyLimit - flagsBytes - 2          // 26 bytes
        let maxWithTag = maxNameLength(serviceUUID: serviceUUID)
        let nameBytes = name.utf8.count

        if nameBytes <= maxWithTag {
            return Plan(name: name, includeTag: true,
                        required: requiredBytes(name: name, serviceUUID: serviceUUID),
                        limit: legacyLimit, fitsWhole: true,
                        maxName: maxWithTag, maxNameAlone: maxAlone, note: nil)
        }
        if nameBytes <= maxAlone {
            return Plan(name: name, includeTag: false,
                        required: flagsBytes + 2 + nameBytes,
                        limit: legacyLimit, fitsWhole: true,
                        maxName: maxWithTag, maxNameAlone: maxAlone,
                        note: "the name does not fit beside the tag UUID, so the "
                            + "tag is dropped and the name is sent whole; a scanner "
                            + "will see the name but not the ble-lab tag")
        }
        let cut = String(name.prefix(maxAlone))
        return Plan(name: cut, includeTag: false,
                    required: flagsBytes + 2 + cut.utf8.count,
                    limit: legacyLimit, fitsWhole: false,
                    maxName: maxWithTag, maxNameAlone: maxAlone,
                    note: "the name is \(nameBytes) bytes and a legacy packet holds "
                        + "at most \(maxAlone) for a name; it will be sent cut to "
                        + "\"\(cut)\". Shorten it to see the whole name.")
    }
}
