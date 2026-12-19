import Darwin
import Foundation

/// Reads every process this user may inspect. Others' processes refuse `proc_pid_rusage` without
/// root, as Activity Monitor's own helper works around; they are left out.
public struct ProcessSnapshot: Sendable {
    private let timebase: (numer: UInt64, denom: UInt64)

    public init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        timebase = (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }

    public func read() -> [ProcessCounters] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let n = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride)))
        guard n > 0 else { return [] }
        return pids.prefix(min(n, capacity)).compactMap(counters)
    }

    private func counters(_ pid: pid_t) -> ProcessCounters? {
        guard pid > 0 else { return nil }
        var usage = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard ok == 0 else { return nil }
        // rusage times are Mach absolute time units, not nanoseconds, on Apple silicon.
        let ticks = usage.ri_user_time + usage.ri_system_time
        return ProcessCounters(
            pid: pid, name: Self.name(pid), cpuNs: ticks * timebase.numer / timebase.denom,
            footprintBytes: usage.ri_phys_footprint,
            diskBytes: usage.ri_diskio_bytesread + usage.ri_diskio_byteswritten)
    }

    private static func name(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXCOMLEN) + 1)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(cString: buffer) : "pid \(pid)"
    }
}
