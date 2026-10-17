/// Owns a temporary app idle-timer override, preserving the value it replaced.
/// The platform adapter decides whether the visible scene is eligible.
@MainActor
public final class DashboardIdleTimerLease {
    private let read: () -> Bool
    private let write: (Bool) -> Void
    private var previous: Bool?

    public init(read: @escaping () -> Bool, write: @escaping (Bool) -> Void) {
        self.read = read
        self.write = write
    }

    public func update(active: Bool) {
        if active {
            guard previous == nil else { return }
            previous = read()
            write(true)
        } else {
            guard let previous else { return }
            write(previous)
            self.previous = nil
        }
    }
}
