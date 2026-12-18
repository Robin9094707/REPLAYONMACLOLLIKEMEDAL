import Foundation

/// Clock values are monotonic seconds. A burst of Space-change notifications
/// must not age a missing window faster than real time.
struct ReplayContinuity {
    private var missingSince: TimeInterval?
    private var lastRepair: TimeInterval?
    private var lastRepairFrame: TimeInterval?

    mutating func keepDuringSwitch(sameProcess: Bool, excluded: Bool, hasWindow: Bool,
                                   now: TimeInterval) -> Bool {
        guard sameProcess, !excluded else {
            missingSince = nil
            return false
        }
        if hasWindow {
            missingSince = nil
            return true
        }
        if missingSince == nil { missingSince = now }
        return now - (missingSince ?? now) < 12
    }

    // Only one repair per stalled frame. A paused or static screen can
    // legitimately produce no updates for minutes.
    mutating func needsRepair(foreground: Bool, lastFrame: TimeInterval, started: TimeInterval,
                              now: TimeInterval) -> Bool {
        guard foreground, now - max(started, lastFrame) >= 5,
              lastRepairFrame != lastFrame, now - (lastRepair ?? -TimeInterval.infinity) >= 15 else { return false }
        lastRepairFrame = lastFrame
        lastRepair = now
        return true
    }
}
