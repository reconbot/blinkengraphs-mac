import Foundation

/// One process's cumulative counters at one instant.
public struct ProcessCounters: Sendable, Equatable {
    public var pid: Int32
    public var name: String
    /// User plus system CPU time, in nanoseconds.
    public var cpuNs: UInt64
    /// Memory as Activity Monitor's Memory column counts it: the physical footprint.
    public var footprintBytes: UInt64
    /// Bytes read from and written to disk since the process started.
    public var diskBytes: UInt64

    public init(pid: Int32, name: String, cpuNs: UInt64, footprintBytes: UInt64, diskBytes: UInt64) {
        self.pid = pid
        self.name = name
        self.cpuNs = cpuNs
        self.footprintBytes = footprintBytes
        self.diskBytes = diskBytes
    }
}

/// A row of the Process Snapshot (win ADR 0003 and 0042).
public struct ProcessRow: Sendable, Equatable, Identifiable {
    public var pid: Int32
    public var name: String
    /// Share of the whole machine, 0–100, as the CPU Meter counts it.
    public var cpu: Double
    public var memoryBytes: UInt64
    /// Disk bytes per second, read plus written.
    public var diskBps: Double
    public var id: Int32 { pid }

    public init(pid: Int32, name: String, cpu: Double, memoryBytes: UInt64, diskBps: Double) {
        self.pid = pid
        self.name = name
        self.cpu = cpu
        self.memoryBytes = memoryBytes
        self.diskBps = diskBps
    }

    /// The mean of its CPU, memory and disk shares, each of the largest among `rows` (win ADR 0042).
    public static func impact(in rows: [ProcessRow]) -> (ProcessRow) -> Double {
        let cpu = max(rows.map(\.cpu).max() ?? 1, 1)
        let memory = Double(max(rows.map(\.memoryBytes).max() ?? 1, 1))
        let disk = max(rows.map(\.diskBps).max() ?? 1, 1)
        return { ($0.cpu / cpu + Double($0.memoryBytes) / memory + $0.diskBps / disk) / 3 }
    }
}

public enum ProcessRates {
    /// Rows for the processes in both snapshots, `dt` seconds apart, on `cores` logical CPUs.
    /// A pid reused by a new process between reads drops out for one read.
    public static func rows(from a: [ProcessCounters], to b: [ProcessCounters], dt: Double, cores: Int) -> [ProcessRow] {
        guard dt > 0 else { return [] }
        let before = Dictionary(a.map { ($0.pid, $0) }, uniquingKeysWith: { x, _ in x })
        return b.compactMap { y in
            guard let x = before[y.pid], x.name == y.name, y.cpuNs >= x.cpuNs else { return nil }
            let cpu = Double(y.cpuNs - x.cpuNs) / (dt * 1e9) / Double(max(cores, 1)) * 100
            let disk = y.diskBytes >= x.diskBytes ? Double(y.diskBytes - x.diskBytes) / dt : 0
            return ProcessRow(pid: y.pid, name: y.name, cpu: min(cpu, 100), memoryBytes: y.footprintBytes, diskBps: disk)
        }
    }
}
