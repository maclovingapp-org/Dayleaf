import AppKit

/// Locks the journal when the Mac sleeps or the screen locks, and after a quiet period in Dayleaf.
/// Event driven: one sleeping task wakes at the deadline; activity only moves the deadline.
@MainActor
final class LockMonitor {
    static let shared = LockMonitor()

    private weak var model: AppModel?
    private var lastActivity = Date()
    private var timer: Task<Void, Never>?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []

    func start(model: AppModel) {
        self.model = model
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LockMonitor.shared.lockForSystemEvent() }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LockMonitor.shared.lockForSystemEvent() }
        })
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { event in
            MainActor.assumeIsolated { LockMonitor.shared.lastActivity = Date() }
            return event
        }
        rescheduleIdleLock()
    }

    func noteActivity() {
        lastActivity = Date()
        rescheduleIdleLock()
    }

    func rescheduleIdleLock() {
        timer?.cancel()
        guard let model, model.settings.lockAfterMinutes > 0 else { return }
        let interval = TimeInterval(model.settings.lockAfterMinutes * 60)
        timer = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let deadline = self.lastActivity.addingTimeInterval(interval)
                let wait = deadline.timeIntervalSinceNow
                if wait <= 0 {
                    if self.model?.isOpen == true { await self.model?.lock() }
                    self.lastActivity = Date()
                    try? await Task.sleep(for: .seconds(interval))
                } else {
                    try? await Task.sleep(for: .seconds(wait + 0.5))
                }
            }
        }
    }

    private func lockForSystemEvent() {
        guard let model, model.settings.lockOnSleep, model.isOpen else { return }
        Task { await model.lock() }
    }
}
