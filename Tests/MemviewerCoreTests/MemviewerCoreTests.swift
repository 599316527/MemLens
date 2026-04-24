@testable import MemviewerCore
import XCTest

final class MemviewerCoreTests: XCTestCase {
    func testFormatsBytesWithBinaryUnits() {
        XCTAssertEqual(formatBytes(512), "512 B")
        XCTAssertEqual(formatBytes(1_048_576), "1.0 MB")
    }

    func testFormatsCPUTime() {
        XCTAssertEqual(formatCPUDuration(65_000_000_000), "1:05")
        XCTAssertEqual(formatCPUDuration(3_665_000_000_000), "1:01:05")
    }

    func testInfersAppOwnerFromHelperName() {
        let process = ProcessSnapshot(
            pid: 10,
            parentPid: 1,
            name: "Code Helper (Plugin)",
            executablePath: nil,
            residentBytes: 1024
        )

        let identity = inferredAppIdentityFromHelperName(for: process)
        XCTAssertEqual(identity?.displayName, "Code")
    }

    func testUsesOutermostAppBundleForNestedHelperPath() {
        let identity = appIdentityFromExecutablePath(
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/146.0/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        )

        XCTAssertEqual(identity?.displayName, "Google Chrome")
    }

    func testChildProcessInheritsParentAppIdentity() {
        let helper = ProcessSnapshot(
            pid: 10,
            parentPid: 1,
            name: "Code Helper (Plugin)",
            executablePath: nil,
            residentBytes: 1024
        )
        let child = ProcessSnapshot(
            pid: 11,
            parentPid: 10,
            name: "ai-agent",
            executablePath: "/usr/local/bin/ai-agent",
            residentBytes: 2048
        )

        let groups = aggregate(processes: [helper.pid: helper, child.pid: child])

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.identity.displayName, "Code")
        XCTAssertEqual(groups.first?.memoryBytes, 3072)
        XCTAssertEqual(groups.first?.executableGroups.count, 2)
    }

    func testAppGroupsSortByMemoryDescending() {
        let smallApp = ProcessSnapshot(
            pid: 10,
            parentPid: 1,
            name: "Small Helper",
            executablePath: nil,
            residentBytes: 1024
        )
        let largeApp = ProcessSnapshot(
            pid: 20,
            parentPid: 1,
            name: "Large Helper",
            executablePath: nil,
            residentBytes: 4096
        )

        let groups = aggregate(processes: [smallApp.pid: smallApp, largeApp.pid: largeApp])

        XCTAssertEqual(groups.map(\.identity.displayName), ["Large", "Small"])
    }

    func testExecutableGroupsSortByMemoryDescending() throws {
        let helper = ProcessSnapshot(
            pid: 10,
            parentPid: 1,
            name: "Code Helper (Plugin)",
            executablePath: nil,
            residentBytes: 1024
        )
        let agent = ProcessSnapshot(
            pid: 11,
            parentPid: 10,
            name: "ai-agent",
            executablePath: "/usr/local/bin/ai-agent",
            residentBytes: 4096
        )

        let group = try XCTUnwrap(aggregate(processes: [helper.pid: helper, agent.pid: agent]).first)
        let executableNames = sortedExecutableGroups(for: group).map(\.name)

        XCTAssertEqual(executableNames, ["ai-agent", "Code Helper (Plugin)"])
    }

    func testAggregatesManyProcessesWithHighPids() {
        let processes = Dictionary(uniqueKeysWithValues: (0..<64).map { offset -> (pid_t, ProcessSnapshot) in
            let pid = pid_t(90_000 + offset)
            return (
                pid,
                ProcessSnapshot(
                    pid: pid,
                    parentPid: 1,
                    name: "Google Chrome Helper (Renderer)",
                    executablePath: nil,
                    residentBytes: 1024
                )
            )
        })

        let chrome = aggregate(processes: processes).first

        XCTAssertEqual(chrome?.identity.displayName, "Google Chrome")
        XCTAssertEqual(chrome?.processCount, 64)
        XCTAssertEqual(chrome?.memoryBytes, 64 * 1024)
    }

    func testAggregateCanUseFootprintMetric() {
        let process = ProcessSnapshot(
            pid: 10,
            parentPid: 1,
            name: "Large Helper",
            executablePath: nil,
            residentBytes: 1024,
            footprintBytes: 4096,
            cpuTimeNanoseconds: 5_000_000_000
        )

        let group = aggregate(processes: [process.pid: process], metric: .footprint).first

        XCTAssertEqual(group?.memoryBytes, 4096)
    }

    func testSnapshotAggregationKeepsFootprintAndRSS() throws {
        let process = ProcessSnapshot(
            pid: 10,
            parentPid: 1,
            name: "Large Helper",
            executablePath: nil,
            arguments: "--flag value",
            residentBytes: 1024,
            footprintBytes: 4096,
            cpuTimeNanoseconds: 5_000_000_000
        )

        let snapshot = try XCTUnwrap(aggregateSnapshots(processes: [process.pid: process]).first)

        XCTAssertEqual(snapshot.footprintBytes, 4096)
        XCTAssertEqual(snapshot.rssBytes, 1024)
        XCTAssertEqual(snapshot.cpuTimeNanoseconds, 5_000_000_000)
        XCTAssertEqual(snapshot.children.first?.footprintBytes, 4096)
        XCTAssertEqual(snapshot.children.first?.rssBytes, 1024)
        XCTAssertEqual(snapshot.children.first?.cpuTimeNanoseconds, 5_000_000_000)
        XCTAssertEqual(snapshot.processes.first?.pid, 10)
        XCTAssertEqual(snapshot.processes.first?.cpuTimeNanoseconds, 5_000_000_000)
        XCTAssertEqual(snapshot.processes.first?.arguments, "--flag value")
        XCTAssertEqual(snapshot.children.first?.processes.first?.parentPid, 1)
    }

    func testFallbackSnapshotSplitsKindFromAppName() throws {
        let process = ProcessSnapshot(
            pid: 10,
            parentPid: 1,
            name: "standalone-tool",
            executablePath: "/usr/local/bin/standalone-tool",
            residentBytes: 1024
        )

        let snapshot = try XCTUnwrap(aggregateSnapshots(processes: [process.pid: process]).first)

        XCTAssertEqual(snapshot.name, "standalone-tool")
        XCTAssertEqual(snapshot.kind, "Executable")
    }
}
