import Testing

@testable import MacMetrics

private func p(_ pid: Int32, _ name: String = "app", cpuNs: UInt64, memory: UInt64 = 0, disk: UInt64 = 0) -> ProcessCounters {
    ProcessCounters(pid: pid, name: name, cpuNs: cpuNs, footprintBytes: memory, diskBytes: disk)
}

@Test func cpuIsAShareOfTheWholeMachine() {
    // One full core of four for 2 s.
    let rows = ProcessRates.rows(from: [p(1, cpuNs: 0)], to: [p(1, cpuNs: 2_000_000_000)], dt: 2, cores: 4)
    #expect(rows.map(\.cpu) == [25])
}

@Test func diskIsBytesPerSecondAndMemoryIsTheLatestFootprint() {
    let rows = ProcessRates.rows(
        from: [p(1, cpuNs: 0, memory: 10, disk: 1_000)], to: [p(1, cpuNs: 0, memory: 20, disk: 5_000)], dt: 2, cores: 1)
    #expect(rows == [ProcessRow(pid: 1, name: "app", cpu: 0, memoryBytes: 20, diskBps: 2_000)])
}

@Test func aProcessInOnlyOneSnapshotOrAReusedPidDropsOut() {
    let rows = ProcessRates.rows(
        from: [p(1, cpuNs: 0), p(2, "old", cpuNs: 0)], to: [p(2, "new", cpuNs: 5), p(3, cpuNs: 5)], dt: 1, cores: 1)
    #expect(rows.isEmpty)
}

@Test func impactIsTheMeanOfEachShareOfTheLargest() {
    let rows = [
        ProcessRow(pid: 1, name: "cpu", cpu: 50, memoryBytes: 100, diskBps: 0),
        ProcessRow(pid: 2, name: "sync", cpu: 0, memoryBytes: 100, diskBps: 3_000_000),
    ]
    let impact = ProcessRow.impact(in: rows)
    #expect(abs(impact(rows[0]) - 2.0 / 3) < 1e-9)
    #expect(abs(impact(rows[1]) - 2.0 / 3) < 1e-9)
}
