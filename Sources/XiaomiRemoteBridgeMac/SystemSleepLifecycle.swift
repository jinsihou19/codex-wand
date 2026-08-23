/// Coalesces duplicate workspace sleep/wake notifications so runtime resources
/// are stopped and restarted once per real system-sleep cycle.
struct SystemSleepLifecycle {
    private(set) var isSuspended = false

    mutating func suspend() -> Bool {
        guard !isSuspended else { return false }
        isSuspended = true
        return true
    }

    mutating func resume() -> Bool {
        guard isSuspended else { return false }
        isSuspended = false
        return true
    }

    mutating func reset() {
        isSuspended = false
    }
}
