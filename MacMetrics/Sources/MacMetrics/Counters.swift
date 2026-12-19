import BlinkengraphsCore
import Foundation

/// Cumulative counters read at one instant. Rates come from two of them (`Rates`).
public struct Counters: Sendable, Equatable {
    public struct CPU: Sendable, Equatable {
        // natural_t ticks: 32-bit, so they wrap; deltas use wrapping subtraction.
        public var user: UInt32, system: UInt32, idle: UInt32, nice: UInt32
        public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
            self.user = user
            self.system = system
            self.idle = idle
            self.nice = nice
        }
    }

    public struct Disk: Sendable, Equatable {
        public var operations: UInt64
        /// Nanoseconds spent on completed requests, reads plus writes.
        public var totalTimeNs: UInt64
        public init(operations: UInt64, totalTimeNs: UInt64) {
            self.operations = operations
            self.totalTimeNs = totalTimeNs
        }
    }

    public struct Interface: Sendable, Equatable {
        // if_data's byte counters are 32-bit: they wrap every 4 GB.
        public var bytesIn: UInt32, bytesOut: UInt32
        public init(bytesIn: UInt32, bytesOut: UInt32) {
            self.bytesIn = bytesIn
            self.bytesOut = bytesOut
        }
    }

    /// Monotonic seconds.
    public var at: Double
    public var cpu: CPU?
    /// Pages read from disk into memory, file-backed plus swap.
    public var pageIns: UInt64?
    public var pageSize: UInt64
    /// Pages in use: app (internal), wired and compressed.
    public var usedPages: UInt64?
    public var physicalBytes: UInt64
    public var pressure: ProbeDetails.Pressure?
    /// Keyed by IORegistry entry ID, so a disk unplugged between reads drops out.
    public var disks: [UInt64: Disk]
    public var interfaces: [String: Interface]

    public init(
        at: Double, cpu: CPU? = nil, pageIns: UInt64? = nil, pageSize: UInt64 = 16384,
        usedPages: UInt64? = nil, physicalBytes: UInt64 = 0, pressure: ProbeDetails.Pressure? = nil,
        disks: [UInt64: Disk] = [:], interfaces: [String: Interface] = [:]
    ) {
        self.at = at
        self.cpu = cpu
        self.pageIns = pageIns
        self.pageSize = pageSize
        self.usedPages = usedPages
        self.physicalBytes = physicalBytes
        self.pressure = pressure
        self.disks = disks
        self.interfaces = interfaces
    }
}

/// One instant's readings for the Meters and the Verdict: each local Diagnostics member's last
/// result (spec rules/probe.md, "Schemes").
public struct Reading: Sendable, Equatable {
    /// `cpu://`: busy.
    public var cpu = ProbeDetails()
    /// `memory://`: pressure and page-ins.
    public var memory = ProbeDetails()
    /// `disk://all`: one entry per physical disk.
    public var disk = ProbeDetails()
    /// `net://auto`: the Followed Adapter's down and up.
    public var net = ProbeDetails()
    /// Share of physical memory in use, 0–1. Shown by the Memory Meter; the Verdict reads pressure.
    public var memoryUsed: Double?

    public init(memoryUsed: Double? = nil) { self.memoryUsed = memoryUsed }

    public func details(_ role: Role) -> ProbeDetails? {
        switch role {
        case .cpu: cpu
        case .memory: memory
        case .disk: disk
        case .net: net
        default: nil
        }
    }

    /// The Verdict's local members: each switched-on local role in `diagnostics`, with this reading.
    public func members(_ diagnostics: Diagnostics) -> [VerdictInput.Member] {
        diagnostics.members.compactMap { m in
            guard m.entry.isOn, let last = details(m.role) else { return nil }
            return VerdictInput.Member(role: m.role, url: m.entry.url, last: last)
        }
    }
}
