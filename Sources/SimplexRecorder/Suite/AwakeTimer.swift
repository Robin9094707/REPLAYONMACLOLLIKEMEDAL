import Combine
import Foundation
import IOKit.pwr_mgt

@MainActor
final class AwakeTimer: ObservableObject {
    static let shared = AwakeTimer()

    @Published private(set) var deadline: Date?
    @Published private(set) var error: String?
    private var assertion: IOPMAssertionID = 0
    private var timer: Task<Void, Never>?

    func start(minutes: Int, keepDisplayOn: Bool) {
        stop()
        let type = keepDisplayOn ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                "Simplex Suite · Wach bleiben" as CFString, &assertion)
        guard result == kIOReturnSuccess else {
            assertion = 0
            error = "macOS konnte den Ruhezustand nicht vorübergehend aussetzen."
            return
        }
        error = nil
        deadline = Date().addingTimeInterval(Double(minutes) * 60)
        timer = Task {
            do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
            stop()
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        if assertion != 0 { IOPMAssertionRelease(assertion) }
        assertion = 0
        deadline = nil
        error = nil
    }
}
