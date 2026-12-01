// Advertiser.swift — the one job this tool does: put a Bluetooth LE
// peripheral on the air with a name you chose, and tell the truth about what
// the controller actually accepted.
//
// What a Mac can and cannot do here, measured on macOS 27 with an Apple N1
// controller (see README, "What was measured"):
//
//   one identity at a time   CoreBluetooth advertises ONE peripheral per
//                            process. Starting a second advertisement
//                            replaces the first; there is no "advertise N".
//   a rename is fast         stop + start with a new name takes ~50-260 ms,
//                            so many identities over time is real
//   a long name is accepted  a 60-byte name is accepted without error, but
//                            it cannot all fit in one 31-byte legacy packet,
//                            so what a scanner sees is not what you asked for
//
// So this tool never claims "N devices are on the air". It says: this one
// identity is on the air now, and here is what the controller said about it.

import CoreBluetooth
import Foundation

/// A single advertised identity.
struct Identity {
    let name: String
    /// 128-bit service UUID placed in the advertisement. A scanner can filter
    /// on it, which makes the tool testable from another machine: if you see
    /// this UUID, you know the packet came from this tool and not from a
    /// random device nearby.
    let serviceUUID: CBUUID
    /// Whether the tag UUID goes into the packet. Dropped when the name would
    /// not fit beside it, because a visible name beats an invisible tag.
    var includeTag: Bool = true

    static let labUUID = CBUUID(string: "8EC90001-F315-4F60-9FB8-838830DAEA50")
}

enum AdvertiserError: Error, CustomStringConvertible {
    case unauthorised
    case poweredOff
    case unsupported
    case failed(String)

    var description: String {
        switch self {
        case .unauthorised:
            return "Bluetooth permission denied. Allow your terminal app under "
                + "System Settings > Privacy & Security > Bluetooth, then run again."
        case .poweredOff:
            return "Bluetooth is off. Turn it on in Control Centre or System Settings."
        case .unsupported:
            return "This Mac's Bluetooth controller does not support LE peripheral mode."
        case .failed(let m):
            return m
        }
    }
}

/// Advertise one identity. Calls `ready` once the controller is advertising,
/// `failure` if it will never advertise, and `stopped` after `stop()`.
final class Advertiser: NSObject, CBPeripheralManagerDelegate {
    private var manager: CBPeripheralManager!
    private var identity: Identity
    private var ready: (() -> Void)?
    private var failure: ((AdvertiserError) -> Void)?
    private var stopped: (() -> Void)?
    private var started = false

    init(identity: Identity) {
        self.identity = identity
        super.init()
    }

    func start(ready: @escaping () -> Void,
               failure: @escaping (AdvertiserError) -> Void) {
        self.ready = ready
        self.failure = failure
        // The delegate is called on the main queue, which the caller runs.
        manager = CBPeripheralManager(delegate: self, queue: nil)
    }

    func stop(then: (() -> Void)? = nil) {
        stopped = then
        manager?.stopAdvertising()
        if manager?.isAdvertising == false {
            // already off; report at once rather than waiting for a callback
            // that may never come
            let s = stopped
            stopped = nil
            s?()
        }
    }

    /// Change the name without tearing the object down. Measured at
    /// 50-260 ms per change; the controller may or may not emit a
    /// didStartAdvertising callback for each, so this does not wait for one.
    func rename(to newName: String, includeTag: Bool? = nil) {
        identity = Identity(name: newName, serviceUUID: identity.serviceUUID,
                            includeTag: includeTag ?? identity.includeTag)
        guard let manager, manager.state == .poweredOn else { return }
        manager.stopAdvertising()
        manager.startAdvertising(payload())
    }

    private func payload() -> [String: Any] {
        var p: [String: Any] = [CBAdvertisementDataLocalNameKey: identity.name]
        if identity.includeTag {
            p[CBAdvertisementDataServiceUUIDsKey] = [identity.serviceUUID]
        }
        return p
    }

    // MARK: - CBPeripheralManagerDelegate

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            peripheral.startAdvertising(payload())
        case .unauthorized:
            failure?(.unauthorised)
        case .poweredOff:
            failure?(.poweredOff)
        case .unsupported:
            failure?(.unsupported)
        case .resetting:
            break        // the controller is restarting; a state update follows
        default:
            break
        }
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager,
                                              error: Error?) {
        if let error {
            failure?(.failed("the controller refused the advertisement: \(error.localizedDescription)"))
            return
        }
        if !started {
            started = true
            ready?()
        }
    }
}
