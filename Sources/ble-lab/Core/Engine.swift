// Engine.swift — the fast loop that keeps a name on the air.
//
// One advertiser, one timer, one identity at a time. The engine owns three
// things a person cares about:
//
//   what is on the air right now
//   how long it has been there, against how long it should be
//   how many identities have been through the cycle, and how fast
//
// It is deliberately not clever: no threads beyond the main queue, because
// CoreBluetooth calls back on the queue the manager was created with and mixing
// queues is how a rename gets lost.

import CoreBluetooth
import Foundation

struct EngineStats {
    var advertised = 0
    var startedAt = Date()
    var skipped = 0

    var elapsed: Double { Date().timeIntervalSince(startedAt) }
    var perSecond: Double { elapsed > 0 ? Double(advertised) / elapsed : 0 }
    var perMinute: Int { Int(perSecond * 60) }
}

enum EngineEvent {
    case advertising(name: String, plan: Packet.Plan)
    case holding(name: String)
    case finished
    case failed(AdvertiserError)
}

final class Engine {
    private var options: Options
    private let tag: CBUUID
    private var advertiser: Advertiser?
    private var current: String?
    private var currentPlan: Packet.Plan?
    private var since = Date()
    private var timer: Timer?
    private var index = 0
    private var stopping = false
    private var pendingNext: DispatchWorkItem?

    private(set) var stats = EngineStats()
    var onEvent: ((EngineEvent) -> Void)?
    var onTick: ((String, Double, EngineStats) -> Void)?

    init(options: Options, tag: CBUUID = Identity.labUUID) {
        self.options = options
        self.tag = tag
    }

    func start() {
        stats.startedAt = Date()
        advance()
        // a single ticker drives the clock and the next rename; 20 Hz is
        // enough for a readable status line and costs nothing
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func stop() {
        stopping = true
        pendingNext?.cancel()
        timer?.invalidate()
        timer = nil
        advertiser?.stop { [weak self] in
            self?.onEvent?(.finished)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.onEvent?(.finished)
        }
    }

    /// Put a specific name on air now, outside the cycle. Used by the
    /// interactive "hold this one" action.
    func hold(_ name: String) {
        pendingNext?.cancel()
        apply(name)
    }

    private func tick() {
        guard !stopping, let current, let plan = currentPlan else { return }
        let held = Date().timeIntervalSince(since)
        onTick?(current, held, stats)

        // rotation: when this identity has had its time, move on
        if options.rotate, held >= options.dwell {
            advance()
            _ = plan
        }
    }

    private func advance() {
        guard !stopping else { return }
        if index >= options.names.count {
            if options.loop {
                index = 0
            } else {
                // hold the last identity open rather than going dark
                if current != nil {
                    onEvent?(.holding(name: current ?? ""))
                }
                return
            }
        }
        let name = options.names[index]
        index += 1
        apply(name)
    }

    private func apply(_ name: String) {
        let plan = Packet.plan(name: name, serviceUUID: tag)
        current = plan.name
        currentPlan = plan
        since = Date()
        stats.advertised += 1

        if let advertiser {
            advertiser.rename(to: plan.name, includeTag: plan.includeTag)
            onEvent?(.advertising(name: plan.name, plan: plan))
            return
        }
        let adv = Advertiser(identity: Identity(name: plan.name,
                                                serviceUUID: tag,
                                                includeTag: plan.includeTag))
        advertiser = adv
        adv.start(ready: { [weak self] in
            self?.onEvent?(.advertising(name: plan.name, plan: plan))
        }, failure: { [weak self] error in
            self?.onEvent?(.failed(error))
        })
    }
}
