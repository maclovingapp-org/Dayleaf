#if DEBUG
import Darwin
import Foundation

/// Debug only: records how long after the process started the first text cursor appeared (the passphrase field
/// on a locked launch, the editor on an open one), for the launch-to-cursor target.
@MainActor
enum LaunchProbe {
    private static var marked = false

    static func mark(_ what: String) {
        guard !marked, ProcessInfo.processInfo.arguments.contains("-DayleafLaunchProbe") else { return }
        marked = true
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&mib, 4, &info, &size, nil, 0)
        let start = info.kp_proc.p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        let elapsed = Date().timeIntervalSince1970 - started
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("launch-probe.txt")
        try? "\(what) \(String(format: "%.3f", elapsed))\n".write(to: url, atomically: true, encoding: .utf8)
    }
}
#endif
