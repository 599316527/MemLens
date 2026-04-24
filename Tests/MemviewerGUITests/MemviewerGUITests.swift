@testable import MemviewerGUI
@testable import MemviewerCore
import AppKit
import XCTest

final class MemviewerGUITests: XCTestCase {
    func testNormalizedColumnOrderKeepsKnownColumnsAndAppendsMissingOnes() {
        let order = normalizedColumnOrder(["rss", "app", "rss"], defaultOrder: ["app", "footprint", "rss", "count"])

        XCTAssertEqual(order, ["rss", "app", "footprint", "count"])
    }

    func testCommandLineToolMenuVisibilityWhenToolDoesNotExist() {
        let visibility = commandLineToolMenuVisibility(toolExists: false, managedByCurrentApp: false)

        XCTAssertTrue(visibility.showInstall)
        XCTAssertFalse(visibility.showRemove)
    }

    func testCommandLineToolMenuVisibilityWhenManagedToolExists() {
        let visibility = commandLineToolMenuVisibility(toolExists: true, managedByCurrentApp: true)

        XCTAssertFalse(visibility.showInstall)
        XCTAssertTrue(visibility.showRemove)
    }

    func testCommandLineToolMenuVisibilityWhenForeignToolExists() {
        let visibility = commandLineToolMenuVisibility(toolExists: true, managedByCurrentApp: false)

        XCTAssertFalse(visibility.showInstall)
        XCTAssertFalse(visibility.showRemove)
    }

    @MainActor
    func testDetailWindowRestoresStoredSortAndColumnPreferences() throws {
        let defaults = UserDefaults.standard
        let keys = [
            "MemLens.DetailTable.ColumnOrder",
            "MemLens.DetailTable.SortKey",
            "MemLens.DetailTable.SortAscending",
            "MemLens.DetailTable.Column.processPath.Hidden",
            "MemLens.DetailTable.Column.arguments.Hidden"
        ]
        defer {
            keys.forEach { defaults.removeObject(forKey: $0) }
        }

        defaults.set(["cpuTime", "name", "pid", "ppid", "footprint", "rss", "processPath", "arguments"], forKey: "MemLens.DetailTable.ColumnOrder")
        defaults.set("rss", forKey: "MemLens.DetailTable.SortKey")
        defaults.set(false, forKey: "MemLens.DetailTable.SortAscending")
        defaults.set(false, forKey: "MemLens.DetailTable.Column.processPath.Hidden")
        defaults.set(true, forKey: "MemLens.DetailTable.Column.arguments.Hidden")
        XCTAssertEqual(defaults.string(forKey: "MemLens.DetailTable.SortKey"), "rss")
        XCTAssertEqual(defaults.bool(forKey: "MemLens.DetailTable.SortAscending"), false)

        let processes = [
            MemoryProcessDetail(
                id: 1,
                pid: 1,
                parentPid: 0,
                name: "alpha",
                executablePath: "/bin/alpha",
                arguments: nil,
                footprintBytes: 100,
                rssBytes: 10,
                cpuTimeNanoseconds: 1
            ),
            MemoryProcessDetail(
                id: 2,
                pid: 2,
                parentPid: 0,
                name: "beta",
                executablePath: "/bin/beta",
                arguments: "--flag",
                footprintBytes: 200,
                rssBytes: 99,
                cpuTimeNanoseconds: 2
            )
        ]

        let controller = DetailWindowController(title: "Sample", processes: processes, snapshotDate: Date())
        guard
            let scrollView = controller.window?.contentView as? NSScrollView,
            let tableView = scrollView.documentView as? NSTableView
        else {
            XCTFail("Expected detail window table view")
            return
        }

        XCTAssertEqual(tableView.tableColumns.prefix(4).map { $0.identifier.rawValue }, ["cpuTime", "name", "pid", "ppid"])
        XCTAssertFalse(try XCTUnwrap(tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("processPath"))).isHidden)
        XCTAssertTrue(try XCTUnwrap(tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("arguments"))).isHidden)
        XCTAssertEqual(controller.debugCurrentSortState.0, "rss")
        XCTAssertEqual(controller.debugCurrentSortState.1, false)
        XCTAssertEqual(controller.debugDisplayedProcessNames, ["beta", "alpha"])
        let nameColumn = try XCTUnwrap(tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("name")))
        let firstCell = try XCTUnwrap(controller.tableView(tableView, viewFor: nameColumn, row: 0) as? NSTableCellView)
        XCTAssertEqual(firstCell.textField?.stringValue, "beta")
    }

    @MainActor
    func testDetailWindowSortDescriptorChangeUpdatesSortState() throws {
        let defaults = UserDefaults.standard
        let keys = [
            "MemLens.DetailTable.SortKey",
            "MemLens.DetailTable.SortAscending"
        ]
        defer {
            keys.forEach { defaults.removeObject(forKey: $0) }
        }

        defaults.set("name", forKey: "MemLens.DetailTable.SortKey")
        defaults.set(true, forKey: "MemLens.DetailTable.SortAscending")

        let processes = [
            MemoryProcessDetail(
                id: 1,
                pid: 1,
                parentPid: 0,
                name: "alpha",
                executablePath: "/bin/alpha",
                arguments: nil,
                footprintBytes: 100,
                rssBytes: 10,
                cpuTimeNanoseconds: 1
            ),
            MemoryProcessDetail(
                id: 2,
                pid: 2,
                parentPid: 0,
                name: "beta",
                executablePath: "/bin/beta",
                arguments: nil,
                footprintBytes: 200,
                rssBytes: 99,
                cpuTimeNanoseconds: 2
            )
        ]

        let controller = DetailWindowController(title: "Sample", processes: processes, snapshotDate: Date())
        guard
            let scrollView = controller.window?.contentView as? NSScrollView,
            let tableView = scrollView.documentView as? NSTableView
        else {
            XCTFail("Expected detail window table view")
            return
        }

        tableView.sortDescriptors = [NSSortDescriptor(key: "rss", ascending: false)]
        controller.tableView(tableView, sortDescriptorsDidChange: [NSSortDescriptor(key: "name", ascending: true)])
        XCTAssertEqual(controller.debugCurrentSortState.0, "rss")
        XCTAssertFalse(controller.debugCurrentSortState.1)
        XCTAssertEqual(controller.debugDisplayedProcessNames, ["beta", "alpha"])
        XCTAssertEqual(defaults.string(forKey: "MemLens.DetailTable.SortKey"), "rss")
        XCTAssertEqual(defaults.bool(forKey: "MemLens.DetailTable.SortAscending"), false)

        tableView.sortDescriptors = [NSSortDescriptor(key: "rss", ascending: true)]
        controller.tableView(tableView, sortDescriptorsDidChange: [NSSortDescriptor(key: "rss", ascending: false)])
        XCTAssertEqual(controller.debugCurrentSortState.0, "rss")
        XCTAssertTrue(controller.debugCurrentSortState.1)
        XCTAssertEqual(controller.debugDisplayedProcessNames, ["alpha", "beta"])
        XCTAssertEqual(defaults.string(forKey: "MemLens.DetailTable.SortKey"), "rss")
        XCTAssertEqual(defaults.bool(forKey: "MemLens.DetailTable.SortAscending"), true)
    }
}
