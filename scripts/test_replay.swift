import Foundation

@main
struct ReplayTests {
    static func main() {
        var policy = ReplayContinuity()
        func keep(_ t: Double, alive: Bool = true, excluded: Bool = false, window: Bool = false) -> Bool {
            policy.keepDuringSwitch(sameProcess: alive, excluded: excluded, hasWindow: window, now: t)
        }
        precondition(keep(0, window: true))
        for _ in 0..<20 { precondition(keep(1)) }
        precondition(keep(12.9))
        precondition(!keep(13))
        precondition(keep(14, window: true))
        precondition(keep(100, window: true))
        precondition(!keep(101, excluded: true, window: true))
        precondition(!keep(102, alive: false))
        precondition(!policy.needsRepair(foreground: false, lastFrame: 10, started: 0, now: 20))
        precondition(!policy.needsRepair(foreground: true, lastFrame: 10, started: 18, now: 20))
        precondition(policy.needsRepair(foreground: true, lastFrame: 10, started: 18, now: 23))
        precondition(!policy.needsRepair(foreground: true, lastFrame: 11, started: 24, now: 30))
        precondition(!policy.needsRepair(foreground: true, lastFrame: 10, started: 24, now: 50))
        precondition(policy.needsRepair(foreground: true, lastFrame: 40, started: 24, now: 51))
        print("Replay continuity tests passed")
    }
}
