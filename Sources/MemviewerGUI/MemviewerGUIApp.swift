import AppKit
import Combine
import Darwin
import MemviewerCore
import SwiftUI
import UniformTypeIdentifiers

enum L {
    static func text(_ key: String) -> String {
        let mainValue = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
        if mainValue != key {
            return mainValue
        }
        return Bundle.module.localizedString(forKey: key, value: nil, table: nil)
    }

    static func text(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), arguments: arguments)
    }
}

@main
enum MemLensMain {
    private static let appDelegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = appDelegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let appState = AppState.shared
    private weak var fileMenu: NSMenu?
    private weak var updateFrequencyMenu: NSMenu?
    private weak var columnsMenu: NSMenu?
    private weak var servicesMenu: NSMenu?
    private weak var windowMenu: NSMenu?
    private weak var installCommandLineToolMenuItem: NSMenuItem?
    private weak var removeCommandLineToolMenuItem: NSMenuItem?
    private let debugMenuEnabled = ProcessInfo.processInfo.environment["MEMLENS_DEBUG_MENU"] == "1"
    private var mainWindow: NSWindow?
    private let commandLineToolURL = URL(fileURLWithPath: "/usr/local/bin/memlens")

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = buildMainMenu()
        NSApp.mainMenu = mainMenu
        NSApp.helpMenu = nil
        if let servicesMenu {
            NSApp.servicesMenu = servicesMenu
        }
        if let windowMenu {
            NSApp.windowsMenu = windowMenu
        }
        createMainWindow()
        if debugMenuEnabled {
            dumpMainMenu()
        }
    }

    private func buildMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem(title: L.text("app.title"), action: nil, keyEquivalent: "")
        appMenuItem.submenu = buildAppMenu()
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem(title: L.text("menu.file"), action: nil, keyEquivalent: "")
        fileMenuItem.submenu = buildFileMenu()
        mainMenu.addItem(fileMenuItem)

        let editMenuItem = NSMenuItem(title: L.text("menu.edit"), action: nil, keyEquivalent: "")
        editMenuItem.submenu = buildEditMenu()
        mainMenu.addItem(editMenuItem)

        let viewMenuItem = NSMenuItem(title: L.text("menu.view"), action: nil, keyEquivalent: "")
        viewMenuItem.submenu = buildViewMenu()
        mainMenu.addItem(viewMenuItem)

        let windowMenuItem = NSMenuItem(title: L.text("menu.window"), action: nil, keyEquivalent: "")
        windowMenuItem.submenu = buildWindowMenu()
        mainMenu.addItem(windowMenuItem)

        let helpMenuItem = NSMenuItem(title: L.text("menu.help"), action: nil, keyEquivalent: "")
        helpMenuItem.submenu = buildHelpMenu()
        mainMenu.addItem(helpMenuItem)

        return mainMenu
    }

    private func buildAppMenu() -> NSMenu {
        let menu = NSMenu()
        let appName = L.text("app.title")
        menu.addItem(actionItem(title: L.text("menu.about"), action: #selector(showAbout(_:))))
        menu.addItem(.separator())

        let servicesItem = NSMenuItem(title: L.text("menu.services"), action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: L.text("menu.services"))
        servicesItem.submenu = servicesMenu
        self.servicesMenu = servicesMenu
        menu.addItem(servicesItem)

        menu.addItem(.separator())
        menu.addItem(actionItem(title: L.text("menu.hideApp", appName), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthers = actionItem(title: L.text("menu.hideOthers"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h", modifiers: [.command, .option])
        menu.addItem(hideOthers)
        menu.addItem(actionItem(title: L.text("menu.showAll"), action: #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(actionItem(title: L.text("menu.quitApp", appName), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func buildFileMenu() -> NSMenu {
        let menu = NSMenu(title: L.text("menu.file"))
        menu.delegate = self
        menu.addItem(actionItem(title: L.text("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        menu.addItem(.separator())
        let installItem = targetedItem(title: L.text("menu.installCommandLineTool"), action: #selector(installCommandLineTool(_:)))
        let removeItem = targetedItem(title: L.text("menu.removeCommandLineTool"), action: #selector(removeCommandLineTool(_:)))
        menu.addItem(installItem)
        menu.addItem(removeItem)
        menu.addItem(.separator())
        menu.addItem(targetedItem(title: L.text("menu.resetTable"), action: #selector(resetTableSettings(_:))))
        fileMenu = menu
        installCommandLineToolMenuItem = installItem
        removeCommandLineToolMenuItem = removeItem
        return menu
    }

    private func buildEditMenu() -> NSMenu {
        let menu = NSMenu(title: L.text("menu.edit"))
        menu.addItem(actionItem(title: L.text("menu.undo"), action: Selector(("undo:")), keyEquivalent: "z"))
        menu.addItem(actionItem(title: L.text("menu.redo"), action: Selector(("redo:")), keyEquivalent: "Z", modifiers: [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(actionItem(title: L.text("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        menu.addItem(actionItem(title: L.text("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        menu.addItem(actionItem(title: L.text("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        menu.addItem(actionItem(title: L.text("menu.delete"), action: #selector(NSText.delete(_:))))
        menu.addItem(actionItem(title: L.text("menu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        menu.addItem(.separator())

        let findItem = NSMenuItem(title: L.text("menu.find"), action: nil, keyEquivalent: "")
        let findMenu = NSMenu(title: L.text("menu.find"))
        findMenu.addItem(actionItem(title: L.text("menu.find"), action: #selector(showFind(_:)), keyEquivalent: "f"))
        findItem.submenu = findMenu
        menu.addItem(findItem)
        return menu
    }

    private func buildViewMenu() -> NSMenu {
        let menu = NSMenu(title: L.text("menu.view"))
        menu.autoenablesItems = false

        let updateFrequencyItem = NSMenuItem(title: L.text("menu.updateFrequency"), action: nil, keyEquivalent: "")
        updateFrequencyItem.representedObject = "memlens-update-frequency"
        let updateFrequencyMenu = NSMenu(title: L.text("menu.updateFrequency"))
        updateFrequencyMenu.autoenablesItems = false
        updateFrequencyMenu.delegate = self
        for interval in RefreshInterval.allCases {
            let item = NSMenuItem(title: interval.label, action: #selector(selectRefreshInterval(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = interval
            updateFrequencyMenu.addItem(item)
        }
        updateFrequencyItem.submenu = updateFrequencyMenu
        self.updateFrequencyMenu = updateFrequencyMenu
        menu.addItem(updateFrequencyItem)

        let columnsItem = NSMenuItem(title: L.text("menu.columns"), action: nil, keyEquivalent: "")
        columnsItem.representedObject = "memlens-columns"
        let columnsMenu = NSMenu(title: L.text("menu.columns"))
        columnsMenu.autoenablesItems = false
        columnsMenu.delegate = self
        columnsMenu.addItem(columnMenuItem(title: "FOOTPRINT", key: "footprint"))
        columnsMenu.addItem(columnMenuItem(title: "RSS", key: "rss"))
        columnsMenu.addItem(columnMenuItem(title: L.text("column.cpuTime"), key: "cpuTime"))
        columnsMenu.addItem(columnMenuItem(title: L.text("column.kind"), key: "kind"))
        columnsMenu.addItem(columnMenuItem(title: L.text("column.count"), key: "count"))
        columnsItem.submenu = columnsMenu
        self.columnsMenu = columnsMenu
        menu.addItem(columnsItem)

        return menu
    }

    private func buildWindowMenu() -> NSMenu {
        let menu = NSMenu(title: L.text("menu.window"))
        menu.addItem(actionItem(title: L.text("menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        menu.addItem(actionItem(title: L.text("menu.zoom"), action: #selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(actionItem(title: L.text("menu.bringAllToFront"), action: #selector(NSApplication.arrangeInFront(_:))))
        self.windowMenu = menu
        return menu
    }

    private func buildHelpMenu() -> NSMenu {
        let menu = NSMenu(title: L.text("menu.help"))
        let item = NSMenuItem(title: L.text("menu.metricsGuide"), action: #selector(showHelp(_:)), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    private func createMainWindow() {
        let contentView = ContentView()
            .environmentObject(appState)
            .frame(minWidth: 760, minHeight: 520)
        let hostingView = NSHostingView(rootView: contentView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L.text("app.title")
        window.minSize = NSSize(width: 760, height: 520)
        window.contentView = hostingView
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        mainWindow = window
        appState.registerSearchWindow(window)
    }

    private func columnMenuItem(title: String, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(toggleColumnVisibility(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = key
        return item
    }

    private func actionItem(title: String, action: Selector, keyEquivalent: String = "", modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = nil
        item.keyEquivalentModifierMask = keyEquivalent.isEmpty ? [] : modifiers
        return item
    }

    private func targetedItem(title: String, action: Selector, keyEquivalent: String = "", modifiers: NSEvent.ModifierFlags = []) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        item.keyEquivalentModifierMask = keyEquivalent.isEmpty ? [] : modifiers
        return item
    }

    @objc private func installCommandLineTool(_ sender: Any?) {
        guard let bundledCLIURL = bundledCommandLineToolURL() else {
            presentAlert(
                style: .warning,
                title: L.text("alert.installCLI.missingBinary.title"),
                message: L.text("alert.installCLI.missingBinary.message")
            )
            return
        }

        do {
            if pathEntryExists(atPath: commandLineToolURL.path) {
                var shouldReplace = false
                if let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: commandLineToolURL.path),
                   destination == bundledCLIURL.path {
                    presentAlert(
                        style: .informational,
                        title: L.text("alert.installCLI.success.title"),
                        message: L.text("alert.installCLI.success.message", commandLineToolURL.path)
                    )
                    return
                } else {
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = L.text("alert.installCLI.replace.title")
                    alert.informativeText = L.text("alert.installCLI.replace.message", commandLineToolURL.path)
                    alert.addButton(withTitle: L.text("button.replace"))
                    alert.addButton(withTitle: L.text("button.cancel"))
                    shouldReplace = alert.runModal() == .alertFirstButtonReturn
                }

                guard shouldReplace else {
                    return
                }
            }

            try runPrivilegedShellCommand(
                "/bin/mkdir -p \(shellQuoted(commandLineToolURL.deletingLastPathComponent().path)) && " +
                "/bin/rm -f \(shellQuoted(commandLineToolURL.path)) && " +
                "/bin/ln -s \(shellQuoted(bundledCLIURL.path)) \(shellQuoted(commandLineToolURL.path))"
            )
            presentAlert(
                style: .informational,
                title: L.text("alert.installCLI.success.title"),
                message: L.text("alert.installCLI.success.message", commandLineToolURL.path)
            )
        } catch PrivilegedCommandError.cancelled {
            return
        } catch {
            presentAlert(
                style: .warning,
                title: L.text("alert.installCLI.error.title"),
                message: L.text("alert.installCLI.error.message", error.localizedDescription)
            )
        }
    }

    @objc private func removeCommandLineTool(_ sender: Any?) {
        guard pathEntryExists(atPath: commandLineToolURL.path) else {
            presentAlert(
                style: .informational,
                title: L.text("alert.removeCLI.notInstalled.title"),
                message: L.text("alert.removeCLI.notInstalled.message", commandLineToolURL.path)
            )
            return
        }

        guard isManagedCommandLineToolInstalled() else {
            presentAlert(
                style: .warning,
                title: L.text("alert.removeCLI.error.title"),
                message: L.text("alert.removeCLI.notManaged.message", commandLineToolURL.path)
            )
            return
        }

        do {
            try runPrivilegedShellCommand("/bin/rm -f \(shellQuoted(commandLineToolURL.path))")
            presentAlert(
                style: .informational,
                title: L.text("alert.removeCLI.success.title"),
                message: L.text("alert.removeCLI.success.message", commandLineToolURL.path)
            )
        } catch PrivilegedCommandError.cancelled {
            return
        } catch {
            presentAlert(
                style: .warning,
                title: L.text("alert.removeCLI.error.title"),
                message: L.text("alert.removeCLI.error.message", error.localizedDescription)
            )
        }
    }

    @objc private func resetTableSettings(_ sender: Any?) {
        appState.resetMainTablePreferences()
        DetailWindowController.resetStoredPreferences()
    }

    private func bundledCommandLineToolURL() -> URL? {
        Bundle.main.resourceURL?.appendingPathComponent("bin/memlens")
    }

    private func runPrivilegedShellCommand(_ command: String) throws {
        let source = "do shell script \(appleScriptQuoted(command)) with administrator privileges"
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else {
            throw PrivilegedCommandError.unavailable
        }
        script.executeAndReturnError(&error)
        guard let error else {
            return
        }
        let errorNumber = error[NSAppleScript.errorNumber] as? Int ?? 0
        if errorNumber == -128 {
            throw PrivilegedCommandError.cancelled
        }
        let message = (error[NSAppleScript.errorMessage] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        throw PrivilegedCommandError.failed(message?.isEmpty == false ? message! : "AppleScript error \(errorNumber)")
    }

    private func shellQuoted(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\"'\"'"))'"
    }

    private func appleScriptQuoted(_ value: String) -> String {
        "\"\(value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\""
    }

    private func presentAlert(style: NSAlert.Style, title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L.text("button.ok"))
        alert.runModal()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === fileMenu {
            refreshCommandLineToolMenuItems()
            return
        }

        if menu === updateFrequencyMenu {
            for item in menu.items {
                guard let interval = item.representedObject as? RefreshInterval else {
                    continue
                }
                item.state = appState.refreshInterval == interval ? .on : .off
            }
            return
        }

        guard menu === columnsMenu else {
            return
        }

        for item in menu.items {
            guard let key = item.representedObject as? String else {
                continue
            }
            switch key {
            case "footprint":
                item.state = appState.showFootprintColumn ? .on : .off
            case "rss":
                item.state = appState.showRSSColumn ? .on : .off
            case "cpuTime":
                item.state = appState.showCPUTimeColumn ? .on : .off
            case "kind":
                item.state = appState.showKindColumn ? .on : .off
            case "count":
                item.state = appState.showCountColumn ? .on : .off
            default:
                break
            }
        }
    }

    private func refreshCommandLineToolMenuItems() {
        let visibility = commandLineToolMenuVisibility(
            toolExists: commandLineToolExists(),
            managedByCurrentApp: isManagedCommandLineToolInstalled()
        )
        installCommandLineToolMenuItem?.isHidden = !visibility.showInstall
        removeCommandLineToolMenuItem?.isHidden = !visibility.showRemove
    }

    private func commandLineToolExists() -> Bool {
        pathEntryExists(atPath: commandLineToolURL.path)
    }

    private func isManagedCommandLineToolInstalled() -> Bool {
        guard
            let bundledCLIURL = bundledCommandLineToolURL(),
            let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: commandLineToolURL.path)
        else {
            return false
        }
        return destination == bundledCLIURL.path
    }

    @objc private func selectRefreshInterval(_ sender: NSMenuItem) {
        guard let interval = sender.representedObject as? RefreshInterval else {
            return
        }
        appState.refreshInterval = interval
    }

    @objc private func toggleColumnVisibility(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else {
            return
        }
        switch key {
        case "footprint":
            appState.showFootprintColumn.toggle()
        case "rss":
            appState.showRSSColumn.toggle()
        case "cpuTime":
            appState.showCPUTimeColumn.toggle()
        case "kind":
            appState.showKindColumn.toggle()
        case "count":
            appState.showCountColumn.toggle()
        default:
            break
        }
    }

    @objc private func showAbout(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(sender)
    }

    @objc private func showHelp(_ sender: Any?) {
        HelpWindowController.shared.showWindow(sender)
    }

    @objc private func showFind(_ sender: Any?) {
        guard appState.isSearchWindowFocused else {
            return
        }
        appState.showSearch = true
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(showFind(_:)):
            return appState.isSearchWindowFocused
        default:
            return true
        }
    }

    private func dumpMainMenu() {
        guard let mainMenu = NSApp.mainMenu else {
            print("[MemLensMenu] no main menu")
            return
        }
        for (index, item) in mainMenu.items.enumerated() {
            print("[MemLensMenu] top[\(index)] \(item.title) submenuCount=\(item.submenu?.items.count ?? 0)")
            if item.title == L.text("menu.view") {
                for (subIndex, subitem) in (item.submenu?.items ?? []).enumerated() {
                    print("[MemLensMenu] view[\(subIndex)] \(subitem.title) childCount=\(subitem.submenu?.items.count ?? 0)")
                }
            }
        }
    }
}

struct CommandLineToolMenuVisibility {
    let showInstall: Bool
    let showRemove: Bool
}

func commandLineToolMenuVisibility(toolExists: Bool, managedByCurrentApp: Bool) -> CommandLineToolMenuVisibility {
    CommandLineToolMenuVisibility(
        showInstall: !toolExists,
        showRemove: toolExists && managedByCurrentApp
    )
}

private enum PrivilegedCommandError: LocalizedError {
    case unavailable
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Administrator privileges are unavailable."
        case .cancelled:
            return "The operation was cancelled."
        case .failed(let message):
            return message
        }
    }
}

final class HelpWindowController: NSWindowController {
    static let shared = HelpWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L.text("help.title")
        window.isReleasedWhenClosed = false

        let container = NSView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let intro = NSTextField(wrappingLabelWithString: L.text("help.intro"))
        intro.font = .systemFont(ofSize: 13)
        intro.textColor = .secondaryLabelColor

        stack.addArrangedSubview(intro)
        stack.addArrangedSubview(Self.metricRow(title: "FOOTPRINT", body: L.text("help.footprint")))
        stack.addArrangedSubview(Self.metricRow(title: "RSS", body: L.text("help.rss")))
        stack.addArrangedSubview(Self.metricRow(title: L.text("column.cpuTime"), body: L.text("help.cpuTime")))

        container.addSubview(stack)
        window.contentView = container
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -22)
        ])
        window.center()

        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func showWindow(_ sender: Any?) {
        window?.center()
        super.showWindow(sender)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private static func metricRow(title: String, body: String) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4

        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 13)

        let text = NSTextField(wrappingLabelWithString: body)
        text.font = .systemFont(ofSize: 12)
        text.textColor = .secondaryLabelColor

        stack.addArrangedSubview(heading)
        stack.addArrangedSubview(text)
        return stack
    }
}

final class EscapeClosableWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

enum RefreshInterval: TimeInterval, CaseIterable, Identifiable {
    case one = 1
    case two = 2
    case five = 5

    var id: TimeInterval { rawValue }

    var label: String {
        "\(Int(rawValue))s"
    }
}

final class AppState: ObservableObject {
    static let shared = AppState()

    static let columnsChanged = Notification.Name("MemLensColumnsChanged")
    static let mainTableSortChanged = Notification.Name("MemLensMainTableSortChanged")
    static let searchChanged = Notification.Name("MemLensSearchChanged")
    private static let defaults = UserDefaults.standard
    private static let showFootprintColumnKey = "MemLens.MainTable.ShowFootprint"
    private static let showRSSColumnKey = "MemLens.MainTable.ShowRSS"
    private static let showCPUTimeColumnKey = "MemLens.MainTable.ShowCPUTime"
    private static let showKindColumnKey = "MemLens.MainTable.ShowKind"
    private static let showCountColumnKey = "MemLens.MainTable.ShowCount"
    private static let columnOrderKey = "MemLens.MainTable.ColumnOrder"
    private static let sortKeyKey = "MemLens.MainTable.SortKey"
    private static let sortAscendingKey = "MemLens.MainTable.SortAscending"
    private static let defaultMainColumnOrder = ["app", "footprint", "rss", "cpuTime", "kind", "count"]
    private static let defaultMainSortKey = "footprint"
    private static let defaultMainSortAscending = false

    @Published var isSearchWindowFocused = false

    @Published var refreshInterval: RefreshInterval = .two
    @Published var showSearch = false {
        didSet {
            NotificationCenter.default.post(name: Self.searchChanged, object: nil)
        }
    }
    @Published var searchText = "" {
        didSet {
            NotificationCenter.default.post(name: Self.searchChanged, object: nil)
        }
    }
    @Published var showFootprintColumn = true {
        didSet {
            if !showFootprintColumn && !showRSSColumn && !showCPUTimeColumn && !showKindColumn && !showCountColumn {
                showFootprintColumn = true
            }
            Self.defaults.set(showFootprintColumn, forKey: Self.showFootprintColumnKey)
            NotificationCenter.default.post(name: Self.columnsChanged, object: nil)
        }
    }
    @Published var showRSSColumn = false {
        didSet {
            if !showFootprintColumn && !showRSSColumn && !showCPUTimeColumn && !showKindColumn && !showCountColumn {
                showRSSColumn = true
            }
            Self.defaults.set(showRSSColumn, forKey: Self.showRSSColumnKey)
            NotificationCenter.default.post(name: Self.columnsChanged, object: nil)
        }
    }
    @Published var showCPUTimeColumn = true {
        didSet {
            if !showFootprintColumn && !showRSSColumn && !showCPUTimeColumn && !showKindColumn && !showCountColumn {
                showCPUTimeColumn = true
            }
            Self.defaults.set(showCPUTimeColumn, forKey: Self.showCPUTimeColumnKey)
            NotificationCenter.default.post(name: Self.columnsChanged, object: nil)
        }
    }
    @Published var showKindColumn = false {
        didSet {
            if !showFootprintColumn && !showRSSColumn && !showCPUTimeColumn && !showKindColumn && !showCountColumn {
                showKindColumn = true
            }
            Self.defaults.set(showKindColumn, forKey: Self.showKindColumnKey)
            NotificationCenter.default.post(name: Self.columnsChanged, object: nil)
        }
    }
    @Published var showCountColumn = true {
        didSet {
            if !showFootprintColumn && !showRSSColumn && !showCPUTimeColumn && !showKindColumn && !showCountColumn {
                showCountColumn = true
            }
            Self.defaults.set(showCountColumn, forKey: Self.showCountColumnKey)
            NotificationCenter.default.post(name: Self.columnsChanged, object: nil)
        }
    }

    @Published private(set) var mainTableSortKey = "footprint"
    @Published private(set) var mainTableSortAscending = false
    @Published private(set) var mainTableColumnOrder = ["app", "footprint", "rss", "cpuTime", "kind", "count"]

    private weak var searchWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []

    private init() {
        if Self.defaults.object(forKey: Self.showFootprintColumnKey) != nil {
            showFootprintColumn = Self.defaults.bool(forKey: Self.showFootprintColumnKey)
        }
        if Self.defaults.object(forKey: Self.showRSSColumnKey) != nil {
            showRSSColumn = Self.defaults.bool(forKey: Self.showRSSColumnKey)
        }
        if Self.defaults.object(forKey: Self.showCPUTimeColumnKey) != nil {
            showCPUTimeColumn = Self.defaults.bool(forKey: Self.showCPUTimeColumnKey)
        }
        if Self.defaults.object(forKey: Self.showKindColumnKey) != nil {
            showKindColumn = Self.defaults.bool(forKey: Self.showKindColumnKey)
        }
        if Self.defaults.object(forKey: Self.showCountColumnKey) != nil {
            showCountColumn = Self.defaults.bool(forKey: Self.showCountColumnKey)
        }
        if let savedSortKey = Self.defaults.string(forKey: Self.sortKeyKey) {
            mainTableSortKey = savedSortKey
        }
        if Self.defaults.object(forKey: Self.sortAscendingKey) != nil {
            mainTableSortAscending = Self.defaults.bool(forKey: Self.sortAscendingKey)
        }
        if let savedOrder = Self.defaults.array(forKey: Self.columnOrderKey) as? [String] {
            mainTableColumnOrder = Self.normalizedMainTableColumnOrder(savedOrder)
        }

        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateSearchWindowFocus()
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateSearchWindowFocus()
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] notification in
            guard let self, let window = notification.object as? NSWindow, window === self.searchWindow else {
                return
            }
            self.searchWindow = nil
            self.isSearchWindowFocused = false
        })
    }

    func registerSearchWindow(_ window: NSWindow) {
        guard searchWindow !== window else {
            updateSearchWindowFocus()
            return
        }
        searchWindow = window
        updateSearchWindowFocus()
    }

    private func updateSearchWindowFocus() {
        isSearchWindowFocused = searchWindow != nil && NSApp.keyWindow === searchWindow
    }

    func updateMainTableSort(key: String, ascending: Bool) {
        guard key != mainTableSortKey || ascending != mainTableSortAscending else {
            return
        }
        mainTableSortKey = key
        mainTableSortAscending = ascending
        Self.defaults.set(key, forKey: Self.sortKeyKey)
        Self.defaults.set(ascending, forKey: Self.sortAscendingKey)
        NotificationCenter.default.post(name: Self.mainTableSortChanged, object: nil)
    }

    func updateMainTableColumnOrder(_ ids: [String]) {
        let normalized = Self.normalizedMainTableColumnOrder(ids)
        guard normalized != mainTableColumnOrder else {
            return
        }
        mainTableColumnOrder = normalized
        Self.defaults.set(normalized, forKey: Self.columnOrderKey)
        NotificationCenter.default.post(name: Self.columnsChanged, object: nil)
    }

    func resetMainTablePreferences() {
        showFootprintColumn = true
        showRSSColumn = false
        showCPUTimeColumn = true
        showKindColumn = false
        showCountColumn = true
        Self.defaults.removeObject(forKey: Self.showFootprintColumnKey)
        Self.defaults.removeObject(forKey: Self.showRSSColumnKey)
        Self.defaults.removeObject(forKey: Self.showCPUTimeColumnKey)
        Self.defaults.removeObject(forKey: Self.showKindColumnKey)
        Self.defaults.removeObject(forKey: Self.showCountColumnKey)

        mainTableSortKey = Self.defaultMainSortKey
        mainTableSortAscending = Self.defaultMainSortAscending
        mainTableColumnOrder = Self.defaultMainColumnOrder
        Self.defaults.removeObject(forKey: Self.columnOrderKey)
        Self.defaults.removeObject(forKey: Self.sortKeyKey)
        Self.defaults.removeObject(forKey: Self.sortAscendingKey)
        NotificationCenter.default.post(name: Self.mainTableSortChanged, object: nil)
    }

    private static func normalizedMainTableColumnOrder(_ input: [String]) -> [String] {
        normalizedColumnOrder(input, defaultOrder: defaultMainColumnOrder)
    }
}

final class MemoryViewModel: ObservableObject {
    @Published private(set) var rows: [MemoryRow] = []

    private let appState: AppState
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()

    init(appState: AppState) {
        self.appState = appState
        reload()
        scheduleTimer()

        appState.$refreshInterval
            .sink { [weak self] _ in self?.scheduleTimer() }
            .store(in: &cancellables)
    }

    deinit {
        timer?.invalidate()
    }

    func reload() {
        let snapshots = collectAppMemorySnapshots()
        rows = snapshots.map(MemoryRow.app)
    }

    private func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: appState.refreshInterval.rawValue, repeats: true) { [weak self] _ in
            self?.reload()
        }
    }
}

final class MemoryRow: NSObject {
    let id: String
    let name: String
    let kind: String
    let footprintBytes: UInt64
    let rssBytes: UInt64
    let cpuTimeNanoseconds: UInt64
    let processCount: Int
    let children: [MemoryRow]
    let processes: [MemoryProcessDetail]
    let isApp: Bool

    private init(
        id: String,
        name: String,
        kind: String,
        footprintBytes: UInt64,
        rssBytes: UInt64,
        cpuTimeNanoseconds: UInt64,
        processCount: Int,
        children: [MemoryRow],
        processes: [MemoryProcessDetail],
        isApp: Bool
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.footprintBytes = footprintBytes
        self.rssBytes = rssBytes
        self.cpuTimeNanoseconds = cpuTimeNanoseconds
        self.processCount = processCount
        self.children = children
        self.processes = processes
        self.isApp = isApp
    }

    static func app(_ snapshot: MemoryAppSnapshot) -> MemoryRow {
        MemoryRow(
            id: snapshot.id,
            name: snapshot.name,
            kind: snapshot.kind,
            footprintBytes: snapshot.footprintBytes,
            rssBytes: snapshot.rssBytes,
            cpuTimeNanoseconds: snapshot.cpuTimeNanoseconds,
            processCount: snapshot.processCount,
            children: snapshot.children.map(MemoryRow.child),
            processes: snapshot.processes,
            isApp: true
        )
    }

    private static func child(_ snapshot: MemoryExecutableSnapshot) -> MemoryRow {
        MemoryRow(
            id: snapshot.id,
            name: snapshot.name,
            kind: "",
            footprintBytes: snapshot.footprintBytes,
            rssBytes: snapshot.rssBytes,
            cpuTimeNanoseconds: snapshot.cpuTimeNanoseconds,
            processCount: snapshot.processCount,
            children: [],
            processes: snapshot.processes,
            isApp: false
        )
    }

    func copyWith(children: [MemoryRow]) -> MemoryRow {
        MemoryRow(
            id: id,
            name: name,
            kind: kind,
            footprintBytes: footprintBytes,
            rssBytes: rssBytes,
            cpuTimeNanoseconds: cpuTimeNanoseconds,
            processCount: processCount,
            children: children,
            processes: processes,
            isApp: isApp
        )
    }
}

private func outermostAppBundlePath(for executablePath: String?) -> String? {
    guard let executablePath else {
        return nil
    }

    let url = URL(fileURLWithPath: executablePath)
    let components = url.pathComponents
    for index in components.indices where components[index].hasSuffix(".app") {
        return NSString.path(withComponents: Array(components[...index]))
    }
    return nil
}

private func sizedIcon(_ image: NSImage?, size: CGFloat) -> NSImage? {
    guard let image = image?.copy() as? NSImage else {
        return nil
    }
    image.size = NSSize(width: size, height: size)
    return image
}

private func iconForProcess(_ process: MemoryProcessDetail, size: CGFloat) -> NSImage? {
    if let appPath = outermostAppBundlePath(for: process.executablePath) {
        return sizedIcon(NSWorkspace.shared.icon(forFile: appPath), size: size)
    }
    if let executablePath = process.executablePath {
        return sizedIcon(NSWorkspace.shared.icon(forFile: executablePath), size: size)
    }
    return sizedIcon(NSWorkspace.shared.icon(for: UTType.unixExecutable), size: size)
}

private func iconForRow(_ row: MemoryRow, size: CGFloat) -> NSImage? {
    if row.isApp,
       let appPath = row.processes.compactMap({ outermostAppBundlePath(for: $0.executablePath) }).first {
        return sizedIcon(NSWorkspace.shared.icon(forFile: appPath), size: size)
    }
    if let process = row.processes.first {
        return iconForProcess(process, size: size)
    }
    if row.isApp {
        return sizedIcon(NSWorkspace.shared.icon(for: .application), size: size)
    }
    return sizedIcon(NSWorkspace.shared.icon(for: UTType.unixExecutable), size: size)
}

func normalizedColumnOrder(_ input: [String], defaultOrder: [String]) -> [String] {
    var seen = Set<String>()
    let filtered = input.filter { identifier in
        guard defaultOrder.contains(identifier), !seen.contains(identifier) else {
            return false
        }
        seen.insert(identifier)
        return true
    }
    let missing = defaultOrder.filter { !filtered.contains($0) }
    return filtered + missing
}

private func pathEntryExists(atPath path: String) -> Bool {
    var fileInfo = stat()
    return path.withCString { lstat($0, &fileInfo) } == 0
}

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = MemoryViewModel(appState: .shared)
    @State private var searchFocusRequestID = 0

    var body: some View {
        VStack(spacing: 0) {
            if appState.showSearch {
                SearchBar(searchText: $appState.searchText, focusRequestID: searchFocusRequestID) {
                    appState.searchText = ""
                    appState.showSearch = false
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .onAppear {
                    searchFocusRequestID += 1
                }

                Divider()
            }

            MemoryOutlineView(rows: viewModel.rows, appState: appState)
        }
    }
}

struct SearchBar: View {
    @Binding var searchText: String
    let focusRequestID: Int
    let done: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                SearchTextField(
                    placeholder: L.text("search.placeholder"),
                    text: $searchText,
                    focusRequestID: focusRequestID,
                    onEscape: done
                )
                .frame(minHeight: 20)

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor)))

            Button(L.text("search.done")) {
                done()
            }
        }
        .background(SearchEscapeHandler(onEscape: done))
    }
}

struct SearchTextField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let focusRequestID: Int
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> EscapeAwareTextField {
        let field = EscapeAwareTextField()
        field.placeholderString = placeholder
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.delegate = context.coordinator
        field.onEscape = onEscape
        return field
    }

    func updateNSView(_ nsView: EscapeAwareTextField, context: Context) {
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        nsView.placeholderString = placeholder
        nsView.onEscape = onEscape
        if context.coordinator.lastFocusRequestID != focusRequestID {
            context.coordinator.lastFocusRequestID = focusRequestID
            nsView.requestFocus()
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        @Binding private var text: String
        var lastFocusRequestID = 0

        init(text: Binding<String>) {
            _text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else {
                return
            }
            text = field.stringValue
        }
    }
}

final class EscapeAwareTextField: NSTextField {
    var onEscape: (() -> Void)?
    private var pendingFocusAttempts = 0

    func requestFocus() {
        pendingFocusAttempts = 6
        focusIfPossible()
    }

    private func focusIfPossible() {
        guard pendingFocusAttempts > 0 else {
            return
        }
        pendingFocusAttempts -= 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            guard let self else {
                return
            }
            if self.window?.firstResponder === self.currentEditor() || self.window?.makeFirstResponder(self) == true {
                self.pendingFocusAttempts = 0
                return
            }
            self.focusIfPossible()
        }
    }

    override func keyDown(with event: NSEvent) {
        let hasMarkedText = (currentEditor() as? NSTextView)?.hasMarkedText() == true
        if event.keyCode == 48, !hasMarkedText {
            window?.selectNextKeyView(nil)
            return
        }
        if event.keyCode == 53, !hasMarkedText {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }
}

final class ShortcutOutlineView: NSOutlineView {
    var onShowDetails: (() -> Bool)?
    var onForceKill: (() -> Bool)?
    var onToggleExpansion: (() -> Bool)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == [.command] {
            if event.charactersIgnoringModifiers?.lowercased() == "d", onShowDetails?() == true {
                return
            }
            if event.charactersIgnoringModifiers?.lowercased() == "e", onToggleExpansion?() == true {
                return
            }
            if event.keyCode == 51, onForceKill?() == true {
                return
            }
        }
        super.keyDown(with: event)
    }
}

final class ShortcutTableView: NSTableView {
    var onForceKill: (() -> Bool)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == [.command], event.keyCode == 51, onForceKill?() == true {
            return
        }
        super.keyDown(with: event)
    }
}

struct SearchEscapeHandler: NSViewRepresentable {
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onEscape: onEscape)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onEscape = onEscape
        context.coordinator.attach(to: nsView)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator {
        var onEscape: () -> Void
        private weak var view: NSView?
        private var monitor: Any?

        init(onEscape: @escaping () -> Void) {
            self.onEscape = onEscape
        }

        deinit {
            detach()
        }

        func attach(to view: NSView) {
            self.view = view
            guard monitor == nil else {
                return
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      event.keyCode == 53,
                      let window = self.view?.window,
                      NSApp.keyWindow === window else {
                    return event
                }
                let hasMarkedText = (window.firstResponder as? NSTextView)?.hasMarkedText() == true
                guard !hasMarkedText else {
                    return event
                }
                self.onEscape()
                return nil
            }
        }

        func detach() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}

final class ColumnTrackingHeaderView: NSTableHeaderView {
    var onMenuColumnResolved: ((Int) -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        onMenuColumnResolved?(column(at: point))
        return super.menu(for: event)
    }
}

struct MemoryOutlineView: NSViewRepresentable {
    let rows: [MemoryRow]
    @ObservedObject var appState: AppState

    func makeCoordinator() -> Coordinator {
        Coordinator(appState: appState)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outlineView = ShortcutOutlineView()
        outlineView.delegate = context.coordinator
        outlineView.dataSource = context.coordinator
        outlineView.usesAlternatingRowBackgroundColors = true
        outlineView.rowHeight = 24
        outlineView.intercellSpacing = NSSize(width: 3, height: 0)
        outlineView.columnAutoresizingStyle = .noColumnAutoresizing
        outlineView.autosaveExpandedItems = true
        outlineView.allowsColumnReordering = true
        outlineView.allowsColumnResizing = true
        outlineView.allowsColumnSelection = false
        outlineView.allowsMultipleSelection = false
        outlineView.indentationPerLevel = 14
        outlineView.sortDescriptors = [NSSortDescriptor(key: appState.mainTableSortKey, ascending: appState.mainTableSortAscending)]

        let appColumn = makeColumn(id: "app", title: L.text("column.app"), width: 370, minWidth: 150)
        let footprintColumn = makeColumn(id: "footprint", title: "FOOTPRINT", width: 92, minWidth: 76)
        let rssColumn = makeColumn(id: "rss", title: "RSS", width: 78, minWidth: 68)
        let cpuTimeColumn = makeColumn(id: "cpuTime", title: L.text("column.cpuTime"), width: 88, minWidth: 72)
        let kindColumn = makeColumn(id: "kind", title: L.text("column.kind"), width: 74, minWidth: 64)
        let countColumn = makeColumn(id: "count", title: L.text("column.count"), width: 76, minWidth: 66)

        outlineView.addTableColumn(appColumn)
        outlineView.addTableColumn(footprintColumn)
        outlineView.addTableColumn(rssColumn)
        outlineView.addTableColumn(cpuTimeColumn)
        outlineView.addTableColumn(kindColumn)
        outlineView.addTableColumn(countColumn)
        outlineView.outlineTableColumn = appColumn

        let headerView = ColumnTrackingHeaderView(frame: outlineView.headerView?.frame ?? .zero)
        headerView.onMenuColumnResolved = { [weak coordinator = context.coordinator] column in
            coordinator?.headerMenuColumn = column
        }
        outlineView.headerView = headerView

        let headerMenu = context.coordinator.makeColumnMenu()
        outlineView.headerView?.menu = headerMenu
        outlineView.menu = context.coordinator.makeRowMenu()
        outlineView.onShowDetails = { [weak coordinator = context.coordinator] in
            coordinator?.showDetailsForSelectedRow() ?? false
        }
        outlineView.onToggleExpansion = { [weak coordinator = context.coordinator] in
            coordinator?.toggleExpansionForSelectedRow() ?? false
        }
        outlineView.onForceKill = { [weak coordinator = context.coordinator] in
            coordinator?.forceKillSelectedRow() ?? false
        }

        let scrollView = NSScrollView()
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true

        context.coordinator.outlineView = outlineView
        context.coordinator.observeAppState()
        context.coordinator.applyColumnLayout()
        context.coordinator.applyStoredSort()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let outlineView = scrollView.documentView as? NSOutlineView else {
            return
        }

        let expandedIDs = context.coordinator.expandedIDs(in: outlineView)
        let selectedID = context.coordinator.selectedID(in: outlineView)
        let filteredRows = context.coordinator.filteredRows(rows, query: appState.searchText)
        context.coordinator.rows = context.coordinator.sortedRows(filteredRows, using: context.coordinator.currentSortDescriptors())
        outlineView.reloadData()
        context.coordinator.restoreExpandedIDs(expandedIDs, in: outlineView)
        context.coordinator.expandSearchMatchesIfNeeded(in: outlineView)
        context.coordinator.restoreSelectedID(selectedID, in: outlineView)
        context.coordinator.applyColumnLayout()
    }

    private func makeColumn(id: String, title: String, width: CGFloat, minWidth: CGFloat) -> NSTableColumn {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        column.title = title
        column.width = width
        column.minWidth = minWidth
        column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: id == "app")
        return column
    }

    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
        var rows: [MemoryRow] = []
        weak var outlineView: NSOutlineView?
        var headerMenuColumn = -1

        private let appState: AppState
        private var observers: [NSObjectProtocol] = []
        private var detailWindows: [NSWindowController] = []

        init(appState: AppState) {
            self.appState = appState
        }

        deinit {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
        }

        func observeAppState() {
            guard observers.isEmpty else {
                return
            }
            observers.append(NotificationCenter.default.addObserver(forName: AppState.columnsChanged, object: nil, queue: .main) { [weak self] _ in
                self?.applyColumnLayout()
            })
            observers.append(NotificationCenter.default.addObserver(forName: AppState.mainTableSortChanged, object: nil, queue: .main) { [weak self] _ in
                self?.applyStoredSort()
            })
            observers.append(NotificationCenter.default.addObserver(forName: AppState.searchChanged, object: nil, queue: .main) { [weak self] _ in
                self?.outlineView?.needsDisplay = true
            })
        }

        func applyColumnLayout() {
            guard let outlineView else {
                return
            }
            applyColumnOrder()
            outlineView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("app"))?.isHidden = false
            outlineView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("footprint"))?.isHidden = !appState.showFootprintColumn
            outlineView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("rss"))?.isHidden = !appState.showRSSColumn
            outlineView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("cpuTime"))?.isHidden = !appState.showCPUTimeColumn
            outlineView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("kind"))?.isHidden = !appState.showKindColumn
            outlineView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("count"))?.isHidden = !appState.showCountColumn
        }

        private func applyColumnOrder() {
            guard let outlineView else {
                return
            }
            for (targetIndex, identifier) in appState.mainTableColumnOrder.enumerated() {
                guard let currentIndex = outlineView.tableColumns.firstIndex(where: { $0.identifier.rawValue == identifier }),
                      currentIndex != targetIndex else {
                    continue
                }
                outlineView.moveColumn(currentIndex, toColumn: targetIndex)
            }
        }

        func currentSortDescriptors() -> [NSSortDescriptor] {
            [NSSortDescriptor(key: appState.mainTableSortKey, ascending: appState.mainTableSortAscending)]
        }

        func applyStoredSort() {
            guard let outlineView else {
                return
            }
            let descriptor = NSSortDescriptor(key: appState.mainTableSortKey, ascending: appState.mainTableSortAscending)
            if outlineView.sortDescriptors.first?.key == descriptor.key,
               outlineView.sortDescriptors.first?.ascending == descriptor.ascending,
               outlineView.sortDescriptors.count == 1 {
                rows = sortedRows(rows, using: [descriptor])
                outlineView.reloadData()
                return
            }
            outlineView.sortDescriptors = [descriptor]
            rows = sortedRows(rows, using: outlineView.sortDescriptors)
            outlineView.reloadData()
        }

        func makeColumnMenu() -> NSMenu {
            let menu = NSMenu()
            menu.delegate = self
            return menu
        }

        func makeRowMenu() -> NSMenu {
            let menu = NSMenu()
            menu.delegate = self
            return menu
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let outlineView else {
                return
            }

            if menu === outlineView.headerView?.menu {
                addColumnMenuItems(to: menu)
                return
            }

            let rowIndex = outlineView.clickedRow
            guard rowIndex >= 0, let row = outlineView.item(atRow: rowIndex) as? MemoryRow else {
                addColumnMenuItems(to: menu)
                return
            }

            menu.addItem(menuItem(title: L.text("menu.details"), action: #selector(showDetailsFromMenu(_:)), keyEquivalent: "d", modifierMask: [.command]))
            menu.addItem(menuItem(title: L.text("menu.reveal"), action: #selector(revealFromMenu(_:))))

            if row.isApp {
                menu.addItem(.separator())
                menu.addItem(menuItem(title: L.text("menu.forceKill"), action: #selector(forceKillFromMenu(_:)), keyEquivalent: Self.deleteKeyEquivalent, modifierMask: [.command]))
            }
        }

        private func addColumnMenuItems(to menu: NSMenu) {
            if isAppHeaderMenuTarget {
                menu.addItem(menuItem(title: L.text("menu.expandAll"), action: #selector(expandAllFromMenu(_:))))
                menu.addItem(menuItem(title: L.text("menu.collapseAll"), action: #selector(collapseAllFromMenu(_:))))
                menu.addItem(.separator())
            }

            if let totalItem = totalMenuItem() {
                totalItem.isEnabled = false
                menu.addItem(totalItem)
                menu.addItem(.separator())
            }

            let footprint = menuItem(title: "FOOTPRINT", action: #selector(toggleFootprintColumn(_:)))
            footprint.state = appState.showFootprintColumn ? .on : .off
            menu.addItem(footprint)

            let rss = menuItem(title: "RSS", action: #selector(toggleRSSColumn(_:)))
            rss.state = appState.showRSSColumn ? .on : .off
            menu.addItem(rss)

            let cpuTime = menuItem(title: L.text("column.cpuTime"), action: #selector(toggleCPUTimeColumn(_:)))
            cpuTime.state = appState.showCPUTimeColumn ? .on : .off
            menu.addItem(cpuTime)

            let kind = menuItem(title: L.text("column.kind"), action: #selector(toggleKindColumn(_:)))
            kind.state = appState.showKindColumn ? .on : .off
            menu.addItem(kind)

            let count = menuItem(title: L.text("column.count"), action: #selector(toggleCountColumn(_:)))
            count.state = appState.showCountColumn ? .on : .off
            menu.addItem(count)
        }

        private func totalMenuItem() -> NSMenuItem? {
            guard let outlineView else {
                return nil
            }

            let columnIndex = outlineView.clickedColumn >= 0 ? outlineView.clickedColumn : headerMenuColumn
            guard columnIndex >= 0, columnIndex < outlineView.tableColumns.count else {
                return nil
            }

            let column = outlineView.tableColumns[columnIndex]
            let value: String
            switch column.identifier.rawValue {
            case "footprint":
                value = formatBytes(rows.reduce(UInt64(0)) { $0 + $1.footprintBytes })
            case "rss":
                value = formatBytes(rows.reduce(UInt64(0)) { $0 + $1.rssBytes })
            case "cpuTime":
                value = formatCPUDuration(rows.reduce(UInt64(0)) { $0 + $1.cpuTimeNanoseconds })
            case "count":
                value = "\(rows.reduce(0) { $0 + $1.processCount })"
            default:
                return nil
            }

            return NSMenuItem(title: L.text("menu.totalValue", column.title, value), action: nil, keyEquivalent: "")
        }

        private static let deleteKeyEquivalent = "\u{8}"

        private func menuItem(title: String, action: Selector, keyEquivalent: String = "", modifierMask: NSEvent.ModifierFlags = []) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
            item.target = self
            item.keyEquivalentModifierMask = modifierMask
            return item
        }

        private var isAppHeaderMenuTarget: Bool {
            guard let outlineView else {
                return false
            }
            let columnIndex = outlineView.clickedColumn >= 0 ? outlineView.clickedColumn : headerMenuColumn
            guard columnIndex >= 0, columnIndex < outlineView.tableColumns.count else {
                return false
            }
            return outlineView.tableColumns[columnIndex].identifier.rawValue == "app"
        }

        @objc private func toggleFootprintColumn(_ sender: NSMenuItem) {
            appState.showFootprintColumn.toggle()
        }

        @objc private func toggleRSSColumn(_ sender: NSMenuItem) {
            appState.showRSSColumn.toggle()
        }

        @objc private func toggleCPUTimeColumn(_ sender: NSMenuItem) {
            appState.showCPUTimeColumn.toggle()
        }

        @objc private func toggleKindColumn(_ sender: NSMenuItem) {
            appState.showKindColumn.toggle()
        }

        @objc private func toggleCountColumn(_ sender: NSMenuItem) {
            appState.showCountColumn.toggle()
        }

        @objc private func expandAllFromMenu(_ sender: NSMenuItem) {
            guard let outlineView else {
                return
            }
            for row in rows where !row.children.isEmpty {
                outlineView.expandItem(row, expandChildren: false)
            }
        }

        @objc private func collapseAllFromMenu(_ sender: NSMenuItem) {
            guard let outlineView else {
                return
            }
            for row in rows where !row.children.isEmpty {
                outlineView.collapseItem(row, collapseChildren: true)
            }
        }

        @objc private func showDetailsFromMenu(_ sender: NSMenuItem) {
            guard let row = clickedMemoryRow() else {
                return
            }
            showDetails(for: row)
        }

        @objc private func revealFromMenu(_ sender: NSMenuItem) {
            guard let row = clickedMemoryRow(),
                  let path = revealPath(for: row) else {
                return
            }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }

        @objc private func forceKillFromMenu(_ sender: NSMenuItem) {
            guard let row = clickedMemoryRow(), row.isApp else {
                return
            }
            confirmAndForceKill(row: row)
        }

        func showDetailsForSelectedRow() -> Bool {
            guard let row = selectedMemoryRow() else {
                return false
            }
            showDetails(for: row)
            return true
        }

        func forceKillSelectedRow() -> Bool {
            guard let row = selectedMemoryRow(), row.isApp else {
                return false
            }
            confirmAndForceKill(row: row)
            return true
        }

        func toggleExpansionForSelectedRow() -> Bool {
            guard let outlineView,
                  let row = selectedMemoryRow(),
                  !row.children.isEmpty else {
                return false
            }

            if outlineView.isItemExpanded(row) {
                outlineView.collapseItem(row, collapseChildren: false)
            } else {
                outlineView.expandItem(row, expandChildren: false)
            }
            return true
        }

        private func clickedMemoryRow() -> MemoryRow? {
            guard let outlineView, outlineView.clickedRow >= 0 else {
                return nil
            }
            return outlineView.item(atRow: outlineView.clickedRow) as? MemoryRow
        }

        private func selectedMemoryRow() -> MemoryRow? {
            guard let outlineView, outlineView.selectedRow >= 0 else {
                return nil
            }
            return outlineView.item(atRow: outlineView.selectedRow) as? MemoryRow
        }

        private func showDetails(for row: MemoryRow) {
            let controller = DetailWindowController(title: row.name, processes: row.processes, snapshotDate: Date())
            detailWindows.append(controller)
            controller.showWindow(nil)
        }

        private func confirmAndForceKill(row: MemoryRow) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.icon = iconForRow(row, size: 32)
            alert.messageText = L.text("alert.forceKillApp.title", row.name)
            alert.informativeText = L.text("alert.forceKillApp.message", row.processes.count)
            alert.addButton(withTitle: L.text("button.forceKill"))
            alert.addButton(withTitle: L.text("button.cancel"))

            guard alert.runModal() == .alertFirstButtonReturn else {
                return
            }

            for process in row.processes {
                _ = Darwin.kill(process.pid, SIGKILL)
            }
        }

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            if let row = item as? MemoryRow {
                return row.children.count
            }
            return rows.count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            if let row = item as? MemoryRow {
                return sortedRows(row.children, using: currentSortDescriptors())[index]
            }
            return rows[index]
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            guard let row = item as? MemoryRow else {
                return false
            }
            return !row.children.isEmpty
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            viewFor tableColumn: NSTableColumn?,
            item: Any
        ) -> NSView? {
            guard let row = item as? MemoryRow, let tableColumn else {
                return nil
            }

            let cell = NSTableCellView()
            let isAppColumn = tableColumn.identifier.rawValue == "app"
            let text = NSTextField(labelWithAttributedString: attributedValue(for: row, columnID: tableColumn.identifier.rawValue))
            text.lineBreakMode = .byTruncatingMiddle
            text.alignment = isAppColumn ? .left : .right
            text.font = isAppColumn ? .systemFont(ofSize: 13) : .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            text.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(text)
            cell.textField = text

            if isAppColumn {
                let iconView = NSImageView()
                iconView.translatesAutoresizingMaskIntoConstraints = false
                iconView.imageScaling = .scaleProportionallyUpOrDown
                iconView.image = icon(for: row)
                iconView.alphaValue = 1
                cell.addSubview(iconView)
                cell.imageView = iconView
                NSLayoutConstraint.activate([
                    iconView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    iconView.widthAnchor.constraint(equalToConstant: 16),
                    iconView.heightAnchor.constraint(equalToConstant: 16),
                    text.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
                    text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                    text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            } else {
                NSLayoutConstraint.activate([
                    text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                    text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }
            return cell
        }

        func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            if let descriptor = outlineView.sortDescriptors.first, let key = descriptor.key {
                appState.updateMainTableSort(key: key, ascending: descriptor.ascending)
            }
            let selectedID = selectedID(in: outlineView)
            rows = sortedRows(rows, using: outlineView.sortDescriptors)
            outlineView.reloadData()
            restoreSelectedID(selectedID, in: outlineView)
        }

        func outlineViewColumnDidMove(_ notification: Notification) {
            guard notification.object as? NSOutlineView === outlineView, let outlineView else {
                return
            }
            appState.updateMainTableColumnOrder(outlineView.tableColumns.map { $0.identifier.rawValue })
        }

        func outlineView(_ outlineView: NSOutlineView, persistentObjectForItem item: Any?) -> Any? {
            (item as? MemoryRow)?.id
        }

        func outlineView(_ outlineView: NSOutlineView, itemForPersistentObject object: Any) -> Any? {
            guard let id = object as? String else {
                return nil
            }
            return findRow(id: id, in: rows)
        }

        func filteredRows(_ input: [MemoryRow], query: String) -> [MemoryRow] {
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !needle.isEmpty else {
                return input
            }

            return input.compactMap { app in
                if app.name.lowercased().contains(needle) {
                    return app
                }
                let matchingChildren = app.children.filter { $0.name.lowercased().contains(needle) }
                guard !matchingChildren.isEmpty else {
                    return nil
                }
                return app.copyWith(children: matchingChildren)
            }
        }

        func expandedIDs(in outlineView: NSOutlineView) -> Set<String> {
            var ids = Set<String>()
            for row in rows where outlineView.isItemExpanded(row) {
                ids.insert(row.id)
            }
            return ids
        }

        func restoreExpandedIDs(_ ids: Set<String>, in outlineView: NSOutlineView) {
            for row in rows where ids.contains(row.id) {
                outlineView.expandItem(row)
            }
        }

        func expandSearchMatchesIfNeeded(in outlineView: NSOutlineView) {
            guard !appState.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return
            }
            for row in rows where !row.children.isEmpty {
                outlineView.expandItem(row)
            }
        }

        func selectedID(in outlineView: NSOutlineView) -> String? {
            guard outlineView.selectedRow >= 0 else {
                return nil
            }
            return (outlineView.item(atRow: outlineView.selectedRow) as? MemoryRow)?.id
        }

        func restoreSelectedID(_ id: String?, in outlineView: NSOutlineView) {
            guard let id, let row = findRow(id: id, in: rows) else {
                return
            }
            let index = outlineView.row(forItem: row)
            guard index >= 0 else {
                return
            }
            outlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }

        func sortedRows(_ input: [MemoryRow], using descriptors: [NSSortDescriptor]) -> [MemoryRow] {
            guard let descriptor = descriptors.first else {
                return sort(input, by: "footprint", ascending: false)
            }
            return sort(input, by: descriptor.key ?? "footprint", ascending: descriptor.ascending)
        }

        private func sort(_ input: [MemoryRow], by key: String, ascending: Bool) -> [MemoryRow] {
            input.sorted { lhs, rhs in
                let result: ComparisonResult
                switch key {
                case "app", "name":
                    result = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                case "kind":
                    result = lhs.kind.localizedCaseInsensitiveCompare(rhs.kind)
                case "rss":
                    result = compare(lhs.rssBytes, rhs.rssBytes)
                case "cpuTime":
                    result = compare(lhs.cpuTimeNanoseconds, rhs.cpuTimeNanoseconds)
                case "count":
                    result = compare(UInt64(lhs.processCount), UInt64(rhs.processCount))
                default:
                    result = compare(lhs.footprintBytes, rhs.footprintBytes)
                }

                if result == .orderedSame {
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
                return ascending ? result == .orderedAscending : result == .orderedDescending
            }
        }

        private func compare(_ lhs: UInt64, _ rhs: UInt64) -> ComparisonResult {
            if lhs == rhs {
                return .orderedSame
            }
            return lhs < rhs ? .orderedAscending : .orderedDescending
        }

        private func attributedValue(for row: MemoryRow, columnID: String) -> NSAttributedString {
            let value: String
            switch columnID {
            case "app":
                value = row.name
            case "rss":
                value = formatBytes(row.rssBytes)
            case "cpuTime":
                value = formatCPUDuration(row.cpuTimeNanoseconds)
            case "kind":
                value = row.kind
            case "count":
                value = "\(row.processCount)"
            default:
                value = formatBytes(row.footprintBytes)
            }

            guard columnID == "app" else {
                return NSAttributedString(string: value)
            }

            let attributed = NSMutableAttributedString(string: value)
            let query = appState.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty,
                  let range = value.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else {
                return attributed
            }

            attributed.addAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.45), range: NSRange(range, in: value))
            return attributed
        }

        private func findRow(id: String, in rows: [MemoryRow]) -> MemoryRow? {
            for row in rows {
                if row.id == id {
                    return row
                }
                if let child = findRow(id: id, in: row.children) {
                    return child
                }
            }
            return nil
        }

        private func icon(for row: MemoryRow) -> NSImage? {
            iconForRow(row, size: 16)
        }

        private func appExecutablePath(for row: MemoryRow) -> String? {
            for process in row.processes {
                guard let appPath = outermostAppBundlePath(for: process.executablePath) else {
                    continue
                }
                if let executablePath = Bundle(path: appPath)?.executablePath {
                    return executablePath
                }
            }
            return nil
        }

        private func revealPath(for row: MemoryRow) -> String? {
            if row.isApp {
                return appExecutablePath(for: row) ?? row.processes.compactMap(\.executablePath).first
            }
            return row.processes.compactMap(\.executablePath).first
        }
    }
}

final class DetailWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    private static let defaults = UserDefaults.standard
    private static let preferencesChanged = Notification.Name("MemLensDetailTablePreferencesChanged")
    private static let columnOrderKey = "MemLens.DetailTable.ColumnOrder"
    private static let sortKeyKey = "MemLens.DetailTable.SortKey"
    private static let sortAscendingKey = "MemLens.DetailTable.SortAscending"
    private static let defaultColumnOrder = ["name", "pid", "ppid", "footprint", "rss", "cpuTime", "processPath", "arguments"]
    private static let defaultSortKey = "name"
    private static let defaultSortAscending = true

    private let processes: [MemoryProcessDetail]
    private var displayedProcesses: [MemoryProcessDetail]
    private var currentSortKey = "name"
    private var currentSortAscending = true
    private let tableView = ShortcutTableView()
    private var headerMenuColumn = -1
    private var preferenceObserver: NSObjectProtocol?

    init(title: String, processes: [MemoryProcessDetail], snapshotDate: Date) {
        self.processes = processes
        self.displayedProcesses = processes

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.documentView = tableView

        let window = EscapeClosableWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 360), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L.text("details.windowTitle", title)
        window.subtitle = L.text("details.snapshotTime", Self.snapshotFormatter.string(from: snapshotDate))
        window.contentView = scrollView

        super.init(window: window)

        tableView.delegate = self
        tableView.dataSource = self
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnResizing = true
        tableView.allowsColumnReordering = true
        tableView.rowHeight = 24
        tableView.sortDescriptors = [NSSortDescriptor(key: Self.defaultSortKey, ascending: Self.defaultSortAscending)]
        addColumn(id: "name", title: L.text("details.name"), width: 230)
        addColumn(id: "pid", title: "PID", width: 80)
        addColumn(id: "ppid", title: L.text("details.parentID"), width: 90, hidden: true)
        addColumn(id: "footprint", title: "FOOTPRINT", width: 130)
        addColumn(id: "rss", title: "RSS", width: 120)
        addColumn(id: "cpuTime", title: L.text("column.cpuTime"), width: 95)
        addColumn(id: "processPath", title: L.text("details.processPath"), width: 280, hidden: true)
        addColumn(id: "arguments", title: L.text("details.arguments"), width: 320, hidden: true)
        fitWindowToVisibleColumns()

        let rowMenu = NSMenu()
        rowMenu.delegate = self
        tableView.menu = rowMenu
        tableView.onForceKill = { [weak self] in
            self?.forceKillSelectedProcesses() ?? false
        }

        let headerView = ColumnTrackingHeaderView(frame: tableView.headerView?.frame ?? .zero)
        headerView.onMenuColumnResolved = { [weak self] column in
            self?.headerMenuColumn = column
        }
        tableView.headerView = headerView

        let headerMenu = NSMenu()
        headerMenu.delegate = self
        tableView.headerView?.menu = headerMenu
        applyStoredPreferences()
        preferenceObserver = NotificationCenter.default.addObserver(forName: Self.preferencesChanged, object: nil, queue: .main) { [weak self] _ in
            self?.applyStoredPreferences()
        }
        window.center()
        applyStoredPreferences()
    }

    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        if let preferenceObserver {
            NotificationCenter.default.removeObserver(preferenceObserver)
        }
    }

    private static let snapshotFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter
    }()

    private func addColumn(id: String, title: String, width: CGFloat, hidden: Bool = false) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        column.title = title
        column.width = width
        column.minWidth = 60
        column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: id == "name")
        column.isHidden = hidden
        tableView.addTableColumn(column)
    }

    private func applyStoredPreferences() {
        applyStoredColumnOrder()
        for column in tableView.tableColumns {
            let hiddenKey = Self.columnHiddenKey(column.identifier.rawValue)
            if Self.defaults.object(forKey: hiddenKey) != nil {
                column.isHidden = Self.defaults.bool(forKey: hiddenKey)
            } else {
                column.isHidden = column.identifier.rawValue == "ppid" || column.identifier.rawValue == "processPath" || column.identifier.rawValue == "arguments"
            }
        }

        if tableView.tableColumns.allSatisfy(\.isHidden),
           let firstColumn = tableView.tableColumns.first {
            firstColumn.isHidden = false
        }

        let sortKey = Self.defaults.string(forKey: Self.sortKeyKey) ?? Self.defaultSortKey
        let sortAscending = Self.defaults.object(forKey: Self.sortAscendingKey) != nil
            ? Self.defaults.bool(forKey: Self.sortAscendingKey)
            : Self.defaultSortAscending
        applySort(key: sortKey, ascending: sortAscending, persist: false)
        fitWindowToVisibleColumns()
    }

    private func applyStoredColumnOrder() {
        let savedOrder = (Self.defaults.array(forKey: Self.columnOrderKey) as? [String]) ?? Self.defaultColumnOrder
        let normalized = normalizedColumnOrder(savedOrder, defaultOrder: Self.defaultColumnOrder)
        for (targetIndex, identifier) in normalized.enumerated() {
            guard let currentIndex = tableView.tableColumns.firstIndex(where: { $0.identifier.rawValue == identifier }),
                  currentIndex != targetIndex else {
                continue
            }
            tableView.moveColumn(currentIndex, toColumn: targetIndex)
        }
    }

    private func saveColumnOrder() {
        Self.defaults.set(tableView.tableColumns.map { $0.identifier.rawValue }, forKey: Self.columnOrderKey)
    }

    private static func columnHiddenKey(_ identifier: String) -> String {
        "MemLens.DetailTable.Column.\(identifier).Hidden"
    }

    static func resetStoredPreferences() {
        let keys = ["name", "pid", "ppid", "footprint", "rss", "cpuTime", "processPath", "arguments"]
        for key in keys {
            defaults.removeObject(forKey: columnHiddenKey(key))
        }
        defaults.removeObject(forKey: columnOrderKey)
        defaults.removeObject(forKey: sortKeyKey)
        defaults.removeObject(forKey: sortAscendingKey)
        NotificationCenter.default.post(name: preferencesChanged, object: nil)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        displayedProcesses.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < displayedProcesses.count, let tableColumn else {
            return nil
        }
        let process = displayedProcesses[row]
        let value: String
        switch tableColumn.identifier.rawValue {
        case "pid":
            value = "\(process.pid)"
        case "ppid":
            value = "\(process.parentPid)"
        case "footprint":
            value = formatBytes(process.footprintBytes)
        case "rss":
            value = formatBytes(process.rssBytes)
        case "cpuTime":
            value = formatCPUDuration(process.cpuTimeNanoseconds)
        case "processPath":
            value = process.executablePath ?? ""
        case "arguments":
            value = process.arguments ?? ""
        default:
            value = process.name
        }

        let cell = NSTableCellView()
        let text = NSTextField(labelWithString: value)
        text.lineBreakMode = .byTruncatingMiddle
        let isTextColumn =
            tableColumn.identifier.rawValue == "name" ||
            tableColumn.identifier.rawValue == "processPath" ||
            tableColumn.identifier.rawValue == "arguments"
        text.alignment = isTextColumn ? .left : .right
        text.font = isTextColumn ? .systemFont(ofSize: 13) : .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        text.toolTip =
            (tableColumn.identifier.rawValue == "arguments" || tableColumn.identifier.rawValue == "processPath") && !value.isEmpty
            ? value
            : nil
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = tableView.sortDescriptors.first, let key = descriptor.key else {
            return
        }
        guard key != currentSortKey || descriptor.ascending != currentSortAscending else {
            return
        }
        applySort(key: key, ascending: descriptor.ascending, persist: true)
    }

    func tableViewColumnDidMove(_ notification: Notification) {
        guard notification.object as? NSTableView === tableView else {
            return
        }
        saveColumnOrder()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if menu === tableView.headerView?.menu {
            addColumnMenuItems(to: menu)
            return
        }

        let processes = targetedProcesses()
        guard !processes.isEmpty else {
            return
        }

        menu.addItem(menuItem(title: L.text("menu.copyPID"), action: #selector(copyPIDFromMenu(_:))))
        if processes.count == 1 {
            if processes.first?.executablePath != nil {
                menu.addItem(menuItem(title: L.text("menu.copyPath"), action: #selector(copyPathFromMenu(_:))))
                menu.addItem(menuItem(title: L.text("menu.copyPathWithArguments"), action: #selector(copyPathWithArgumentsFromMenu(_:))))
            }
            menu.addItem(menuItem(title: L.text("menu.reveal"), action: #selector(revealFromMenu(_:))))
        }
        menu.addItem(menuItem(title: L.text("menu.forceKill"), action: #selector(forceKillFromMenu(_:)), keyEquivalent: Self.deleteKeyEquivalent, modifierMask: [.command]))
    }

    private func addColumnMenuItems(to menu: NSMenu) {
        if let totalItem = totalMenuItem() {
            totalItem.isEnabled = false
            menu.addItem(totalItem)
            menu.addItem(.separator())
        }

        for column in tableView.tableColumns {
            let item = menuItem(title: column.title, action: #selector(toggleColumnVisibility(_:)))
            item.state = column.isHidden ? .off : .on
            item.representedObject = column.identifier.rawValue
            menu.addItem(item)
        }
    }

    private func totalMenuItem() -> NSMenuItem? {
        let columnIndex = tableView.clickedColumn >= 0 ? tableView.clickedColumn : headerMenuColumn
        guard columnIndex >= 0, columnIndex < tableView.tableColumns.count else {
            return nil
        }

        let column = tableView.tableColumns[columnIndex]
        let value: String
        switch column.identifier.rawValue {
        case "footprint":
            value = formatBytes(displayedProcesses.reduce(UInt64(0)) { $0 + $1.footprintBytes })
        case "rss":
            value = formatBytes(displayedProcesses.reduce(UInt64(0)) { $0 + $1.rssBytes })
        case "cpuTime":
            value = formatCPUDuration(displayedProcesses.reduce(UInt64(0)) { $0 + $1.cpuTimeNanoseconds })
        case "count":
            value = "\(displayedProcesses.count)"
        default:
            return nil
        }

        return NSMenuItem(title: L.text("menu.totalValue", column.title, value), action: nil, keyEquivalent: "")
    }

    @objc private func toggleColumnVisibility(_ sender: NSMenuItem) {
        guard let rawIdentifier = sender.representedObject as? String,
              let column = tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(rawIdentifier)) else {
            return
        }
        let visibleColumns = tableView.tableColumns.filter { !$0.isHidden }
        if !column.isHidden, visibleColumns.count == 1 {
            return
        }
        column.isHidden.toggle()
        Self.defaults.set(column.isHidden, forKey: Self.columnHiddenKey(rawIdentifier))
        fitWindowToVisibleColumns()
    }

    @objc private func copyPIDFromMenu(_ sender: NSMenuItem) {
        let pids = targetedProcesses().map { String($0.pid) }.joined(separator: " ")
        guard !pids.isEmpty else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pids, forType: .string)
    }

    @objc private func copyPathFromMenu(_ sender: NSMenuItem) {
        guard let path = targetedProcesses().first?.executablePath else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    @objc private func copyPathWithArgumentsFromMenu(_ sender: NSMenuItem) {
        guard let process = targetedProcesses().first,
              let path = process.executablePath else {
            return
        }

        let value: String
        if let arguments = process.arguments, !arguments.isEmpty {
            value = "\(path) \(arguments)"
        } else {
            value = path
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    @objc private func revealFromMenu(_ sender: NSMenuItem) {
        guard let process = targetedProcesses().first,
              let path = process.executablePath else {
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private static let deleteKeyEquivalent = "\u{8}"

    private func menuItem(title: String, action: Selector, keyEquivalent: String = "", modifierMask: NSEvent.ModifierFlags = []) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        item.keyEquivalentModifierMask = modifierMask
        return item
    }

    @objc private func forceKillFromMenu(_ sender: NSMenuItem) {
        let processes = targetedProcesses()
        guard !processes.isEmpty else {
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        if let first = processes.first {
            alert.icon = iconForProcess(first, size: 32)
        }
        if processes.count == 1, let process = processes.first {
            alert.messageText = L.text("alert.forceKillProcess.title", process.pid)
            alert.informativeText = L.text("alert.forceKillProcess.message", process.name)
        } else {
            let pids = processes.map { String($0.pid) }.joined(separator: " ")
            alert.messageText = L.text("alert.forceKillProcesses.title", processes.count)
            alert.informativeText = L.text("alert.forceKillProcesses.message", pids)
        }
        alert.addButton(withTitle: L.text("button.forceKill"))
        alert.addButton(withTitle: L.text("button.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else {
            return
        }
        for process in processes {
            _ = Darwin.kill(process.pid, SIGKILL)
        }
    }

    private func forceKillSelectedProcesses() -> Bool {
        let selected: [MemoryProcessDetail] = tableView.selectedRowIndexes.compactMap { row in
            guard row >= 0, row < displayedProcesses.count else {
                return nil
            }
            return displayedProcesses[row]
        }
        guard !selected.isEmpty else {
            return false
        }
        forceKill(processes: selected)
        return true
    }

    private func forceKill(processes: [MemoryProcessDetail]) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        if let first = processes.first {
            alert.icon = iconForProcess(first, size: 32)
        }
        if processes.count == 1, let process = processes.first {
            alert.messageText = L.text("alert.forceKillProcess.title", process.pid)
            alert.informativeText = L.text("alert.forceKillProcess.message", process.name)
        } else {
            let pids = processes.map { String($0.pid) }.joined(separator: " ")
            alert.messageText = L.text("alert.forceKillProcesses.title", processes.count)
            alert.informativeText = L.text("alert.forceKillProcesses.message", pids)
        }
        alert.addButton(withTitle: L.text("button.forceKill"))
        alert.addButton(withTitle: L.text("button.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else {
            return
        }
        for process in processes {
            _ = Darwin.kill(process.pid, SIGKILL)
        }
    }

    private func targetedProcesses() -> [MemoryProcessDetail] {
        let clickedRow = tableView.clickedRow
        guard clickedRow >= 0, clickedRow < displayedProcesses.count else {
            return []
        }

        if tableView.selectedRowIndexes.contains(clickedRow) {
            return tableView.selectedRowIndexes.compactMap { row in
                guard row >= 0, row < displayedProcesses.count else {
                    return nil
                }
                return displayedProcesses[row]
            }
        }

        return [displayedProcesses[clickedRow]]
    }

    private func sortDisplayedProcesses() {
        let key = currentSortKey
        displayedProcesses = processes.sorted { lhs, rhs in
            let result: ComparisonResult
            switch key {
            case "pid":
                result = compare(UInt64(lhs.pid), UInt64(rhs.pid))
            case "ppid":
                result = compare(UInt64(lhs.parentPid), UInt64(rhs.parentPid))
            case "rss":
                result = compare(lhs.rssBytes, rhs.rssBytes)
            case "cpuTime":
                result = compare(lhs.cpuTimeNanoseconds, rhs.cpuTimeNanoseconds)
            case "name":
                result = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            case "processPath":
                result = (lhs.executablePath ?? "").localizedCaseInsensitiveCompare(rhs.executablePath ?? "")
            case "arguments":
                result = (lhs.arguments ?? "").localizedCaseInsensitiveCompare(rhs.arguments ?? "")
            default:
                result = compare(lhs.footprintBytes, rhs.footprintBytes)
            }

            if result == .orderedSame {
                return lhs.pid < rhs.pid
            }
            return currentSortAscending ? result == .orderedAscending : result == .orderedDescending
        }
    }

    private func applySort(key: String, ascending: Bool, persist: Bool) {
        currentSortKey = key
        currentSortAscending = ascending
        let descriptor = NSSortDescriptor(key: key, ascending: ascending)
        if tableView.sortDescriptors.first?.key != descriptor.key ||
            tableView.sortDescriptors.first?.ascending != descriptor.ascending ||
            tableView.sortDescriptors.count != 1 {
            tableView.sortDescriptors = [descriptor]
        }
        if persist {
            Self.defaults.set(key, forKey: Self.sortKeyKey)
            Self.defaults.set(ascending, forKey: Self.sortAscendingKey)
        }
        sortDisplayedProcesses()
        tableView.reloadData()
    }

    private func compare(_ lhs: UInt64, _ rhs: UInt64) -> ComparisonResult {
        if lhs == rhs {
            return .orderedSame
        }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }

    private func fitWindowToVisibleColumns() {
        guard let window else {
            return
        }
        let columnsWidth = tableView.tableColumns
            .filter { !$0.isHidden }
            .reduce(CGFloat(0)) { $0 + $1.width }
        let targetWidth = min(max(columnsWidth + 42, 760), 1100)
        var frame = window.frame
        frame.size.width = targetWidth
        window.setFrame(frame, display: false)
    }

    var debugCurrentSortState: (String, Bool) {
        (currentSortKey, currentSortAscending)
    }

    var debugDisplayedProcessNames: [String] {
        displayedProcesses.map(\.name)
    }
}
