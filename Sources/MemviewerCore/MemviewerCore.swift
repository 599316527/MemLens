import Darwin
import Foundation

struct ProcessSnapshot {
    let pid: pid_t
    let parentPid: pid_t
    let name: String
    let executablePath: String?
    let arguments: String?
    let residentBytes: UInt64
    let footprintBytes: UInt64
    let cpuTimeNanoseconds: UInt64

    init(
        pid: pid_t,
        parentPid: pid_t,
        name: String,
        executablePath: String?,
        arguments: String? = nil,
        residentBytes: UInt64,
        footprintBytes: UInt64? = nil,
        cpuTimeNanoseconds: UInt64 = 0
    ) {
        self.pid = pid
        self.parentPid = parentPid
        self.name = name
        self.executablePath = executablePath
        self.arguments = arguments
        self.residentBytes = residentBytes
        self.footprintBytes = footprintBytes ?? residentBytes
        self.cpuTimeNanoseconds = cpuTimeNanoseconds
    }
}

enum MemoryMetric: String {
    case footprint
    case rss

    var header: String {
        switch self {
        case .footprint:
            return "FOOTPRINT"
        case .rss:
            return "RSS"
        }
    }

    var helpDescription: String {
        switch self {
        case .footprint:
            return "Activity Monitor-style physical footprint"
        case .rss:
            return "resident set size"
        }
    }
}

public struct MemoryExecutableSnapshot: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let footprintBytes: UInt64
    public let rssBytes: UInt64
    public let cpuTimeNanoseconds: UInt64
    public let processCount: Int
    public let processes: [MemoryProcessDetail]
}

public struct MemoryAppSnapshot: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let kind: String
    public let footprintBytes: UInt64
    public let rssBytes: UInt64
    public let cpuTimeNanoseconds: UInt64
    public let processCount: Int
    public let children: [MemoryExecutableSnapshot]
    public let processes: [MemoryProcessDetail]
}

public struct MemoryProcessDetail: Identifiable, Hashable {
    public let id: pid_t
    public let pid: pid_t
    public let parentPid: pid_t
    public let name: String
    public let executablePath: String?
    public let arguments: String?
    public let footprintBytes: UInt64
    public let rssBytes: UInt64
    public let cpuTimeNanoseconds: UInt64
}

extension ProcessSnapshot {
    func memoryBytes(for metric: MemoryMetric) -> UInt64 {
        switch metric {
        case .footprint:
            return footprintBytes
        case .rss:
            return residentBytes
        }
    }
}

struct AppIdentity: Hashable {
    let key: String
    let displayName: String
    let isBundle: Bool
}

struct ExecutableGroup {
    let name: String
    let path: String?
    var memoryBytes: UInt64
    var cpuTimeNanoseconds: UInt64
    var processCount: Int
}

struct AppGroup {
    let identity: AppIdentity
    var memoryBytes: UInt64
    var cpuTimeNanoseconds: UInt64
    var processCount: Int
    var executableGroups: [String: ExecutableGroup]
}

struct Options {
    var drilldown = false
    var limit = 20
    var appFilter: String?
    var includeZeroMemory = false
    var metric = MemoryMetric.footprint
}

enum CLIError: Error, CustomStringConvertible {
    case invalidLimit(String)
    case invalidMetric(String)
    case missingValue(String)
    case unknownArgument(String)

    var description: String {
        switch self {
        case .invalidLimit(let value):
            return "Invalid --limit value: \(value)"
        case .invalidMetric(let value):
            return "Invalid --metric value: \(value). Expected footprint or rss"
        case .missingValue(let option):
            return "Missing value for \(option)"
        case .unknownArgument(let argument):
            return "Unknown argument: \(argument)"
        }
    }
}

let helpText = """
memlens - aggregate macOS memory by app

Usage:
  memlens [--drilldown] [--limit N] [--app NAME] [--metric footprint|rss] [--include-zero]

Options:
  --drilldown       Show flattened executable groups under each app.
  --limit N         Show the largest N app groups. Default: 20.
  --app NAME        Only show app groups whose name contains NAME.
  --metric VALUE    Memory metric: footprint (default) or rss.
  --include-zero    Include processes that report zero memory for the selected metric.
  --help            Show this help.

Notes:
  The default footprint metric is macOS physical footprint from proc_pid_rusage,
  which is closer to Activity Monitor's Memory column than RSS. System-wide swap
  is not reliably attributable to individual processes by public per-process APIs.
"""

func parseOptions(_ arguments: [String]) throws -> Options? {
    var options = Options()
    var index = 0

    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--help", "-h":
            print(helpText)
            return nil
        case "--drilldown", "-d":
            options.drilldown = true
        case "--include-zero":
            options.includeZeroMemory = true
        case "--limit", "-n":
            index += 1
            guard index < arguments.count else {
                throw CLIError.missingValue(argument)
            }
            guard let limit = Int(arguments[index]), limit > 0 else {
                throw CLIError.invalidLimit(arguments[index])
            }
            options.limit = limit
        case "--app":
            index += 1
            guard index < arguments.count else {
                throw CLIError.missingValue(argument)
            }
            options.appFilter = arguments[index]
        case "--metric":
            index += 1
            guard index < arguments.count else {
                throw CLIError.missingValue(argument)
            }
            guard let metric = MemoryMetric(rawValue: arguments[index].lowercased()) else {
                throw CLIError.invalidMetric(arguments[index])
            }
            options.metric = metric
        default:
            throw CLIError.unknownArgument(argument)
        }
        index += 1
    }

    return options
}

func collectProcesses(includeZeroMemory: Bool, metric: MemoryMetric) -> [pid_t: ProcessSnapshot] {
    let pidCapacity = max(Int(proc_listallpids(nil, 0)), 0)
    guard pidCapacity > 0 else {
        return [:]
    }

    var pids = [pid_t](repeating: 0, count: pidCapacity)
    let pidBytes = pids.count * MemoryLayout<pid_t>.stride
    let returnedPids = pids.withUnsafeMutableBytes { buffer in
        proc_listallpids(buffer.baseAddress, Int32(pidBytes))
    }
    let returnedCount = max(Int(returnedPids), 0)

    var snapshots: [pid_t: ProcessSnapshot] = [:]
    for pid in pids.prefix(returnedCount) where pid > 0 {
        guard let snapshot = collectProcess(pid: pid) else {
            continue
        }
        if snapshot.memoryBytes(for: metric) == 0 && !includeZeroMemory {
            continue
        }
        snapshots[pid] = snapshot
    }

    return snapshots
}

func collectProcess(pid: pid_t) -> ProcessSnapshot? {
    var bsdInfo = proc_bsdinfo()
    let bsdInfoSize = MemoryLayout<proc_bsdinfo>.size
    let bsdResult = withUnsafeMutablePointer(to: &bsdInfo) { pointer in
        pointer.withMemoryRebound(to: UInt8.self, capacity: bsdInfoSize) { rebound in
            proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, rebound, Int32(bsdInfoSize))
        }
    }
    guard bsdResult == Int32(bsdInfoSize) else {
        return nil
    }

    var taskInfo = proc_taskinfo()
    let taskInfoSize = MemoryLayout<proc_taskinfo>.size
    let taskResult = withUnsafeMutablePointer(to: &taskInfo) { pointer in
        pointer.withMemoryRebound(to: UInt8.self, capacity: taskInfoSize) { rebound in
            proc_pidinfo(pid, PROC_PIDTASKINFO, 0, rebound, Int32(taskInfoSize))
        }
    }
    let residentBytes = taskResult == Int32(taskInfoSize) ? taskInfo.pti_resident_size : 0
    let cpuTimeNanoseconds = taskResult == Int32(taskInfoSize)
        ? taskInfo.pti_total_user + taskInfo.pti_total_system
        : 0
    let footprintBytes = physicalFootprintBytes(pid: pid) ?? residentBytes

    let name = withUnsafePointer(to: &bsdInfo.pbi_name) { pointer -> String in
        pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN)) { namePointer in
            String(cString: namePointer)
        }
    }

    return ProcessSnapshot(
        pid: pid,
        parentPid: pid_t(bsdInfo.pbi_ppid),
        name: name.isEmpty ? "pid-\(pid)" : name,
        executablePath: executablePath(pid: pid),
        arguments: processArguments(pid: pid),
        residentBytes: residentBytes,
        footprintBytes: footprintBytes,
        cpuTimeNanoseconds: cpuTimeNanoseconds
    )
}

func physicalFootprintBytes(pid: pid_t) -> UInt64? {
    var rusage = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &rusage) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
            proc_pid_rusage(pid, RUSAGE_INFO_V4, rebound)
        }
    }

    guard result == 0 else {
        return nil
    }

    return rusage.ri_phys_footprint
}

func executablePath(pid: pid_t) -> String? {
    let bufferSize = 16_384
    var buffer = [CChar](repeating: 0, count: bufferSize)
    let length = buffer.withUnsafeMutableBufferPointer { pointer in
        proc_pidpath(pid, pointer.baseAddress, UInt32(bufferSize))
    }
    if length > 0 {
        return String(cString: buffer)
    }

    return executablePathFromProcessArguments(pid: pid)
}

func executablePathFromProcessArguments(pid: pid_t) -> String? {
    processArgumentsPayload(pid: pid)?.executablePath
}

func processArguments(pid: pid_t) -> String? {
    guard let payload = processArgumentsPayload(pid: pid) else {
        return nil
    }

    let arguments = payload.arguments.dropFirst()
    guard !arguments.isEmpty else {
        return nil
    }

    let joined = arguments.joined(separator: " ")
    return joined.isEmpty ? nil : joined
}

func processArgumentsPayload(pid: pid_t) -> (executablePath: String?, arguments: [String])? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else {
        return nil
    }

    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, u_int(mib.count), &buffer, &size, nil, 0) == 0 else {
        return nil
    }

    let argc = buffer.withUnsafeBytes { rawBuffer -> Int32 in
        rawBuffer.load(as: Int32.self)
    }
    var index = MemoryLayout<Int32>.size
    let start = index
    while index < size, buffer[index] != 0 {
        index += 1
    }
    let executablePath = index > start ? String(bytes: buffer[start..<index], encoding: .utf8) : nil

    while index < size, buffer[index] == 0 {
        index += 1
    }

    var arguments: [String] = []
    while index < size, arguments.count < Int(argc) {
        let argumentStart = index
        while index < size, buffer[index] != 0 {
            index += 1
        }
        if index > argumentStart,
           let argument = String(bytes: buffer[argumentStart..<index], encoding: .utf8) {
            arguments.append(argument)
        }
        while index < size, buffer[index] == 0 {
            index += 1
        }
    }

    return (executablePath, arguments)
}

func appIdentityFromExecutablePath(_ path: String) -> AppIdentity? {
    let components = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard let appIndex = components.firstIndex(where: { $0.hasSuffix(".app") }) else {
        return nil
    }

    let bundleComponents = components.prefix(appIndex + 1)
    let bundlePath = bundleComponents.joined(separator: "/")
    let bundleName = components[appIndex]
    let displayName = String(bundleName.dropLast(4))
    return AppIdentity(key: bundlePath, displayName: displayName, isBundle: true)
}

func executableDisplayName(for process: ProcessSnapshot) -> String {
    if let path = process.executablePath {
        let executable = URL(fileURLWithPath: path).lastPathComponent
        if !executable.isEmpty {
            return executable
        }
    }
    return process.name
}

func inferredAppIdentityFromHelperName(for process: ProcessSnapshot) -> AppIdentity? {
    let name = executableDisplayName(for: process)
    guard let range = name.range(of: " Helper") else {
        return nil
    }

    let appName = String(name[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !appName.isEmpty else {
        return nil
    }

    return AppIdentity(key: "inferred-helper:\(appName.lowercased())", displayName: appName, isBundle: false)
}

func inferredAppIdentityFromKnownHelperOwner(
    for process: ProcessSnapshot,
    helperOwners: [String: String]
) -> AppIdentity? {
    let name = executableDisplayName(for: process)
    guard let appName = helperOwners[name.lowercased()] else {
        return nil
    }

    return AppIdentity(key: "inferred-helper:\(appName.lowercased())", displayName: appName, isBundle: false)
}

func executableKey(for process: ProcessSnapshot) -> String {
    if let path = process.executablePath, !path.isEmpty {
        return path
    }
    return "pid-name:\(process.name)"
}

func fallbackIdentity(for process: ProcessSnapshot) -> AppIdentity {
    let displayName = executableDisplayName(for: process)
    return AppIdentity(
        key: "non-app:\(displayName)",
        displayName: displayName,
        isBundle: false
    )
}

func resolveAppIdentity(
    pid: pid_t,
    processes: [pid_t: ProcessSnapshot],
    helperOwners: [String: String],
    cache: inout [pid_t: AppIdentity],
    visiting: inout Set<pid_t>
) -> AppIdentity? {
    if let cached = cache[pid] {
        return cached
    }
    guard let process = processes[pid], !visiting.contains(pid) else {
        return nil
    }

    visiting.insert(pid)
    defer { visiting.remove(pid) }

    if let path = process.executablePath, let identity = appIdentityFromExecutablePath(path) {
        cache[pid] = identity
        return identity
    }

    if let identity = inferredAppIdentityFromHelperName(for: process) {
        cache[pid] = identity
        return identity
    }

    if let identity = inferredAppIdentityFromKnownHelperOwner(for: process, helperOwners: helperOwners) {
        cache[pid] = identity
        return identity
    }

    if process.parentPid > 0,
       let inherited = resolveAppIdentity(
        pid: process.parentPid,
        processes: processes,
        helperOwners: helperOwners,
        cache: &cache,
        visiting: &visiting
       ) {
        cache[pid] = inherited
        return inherited
    }

    return nil
}

func aggregate(processes: [pid_t: ProcessSnapshot], metric: MemoryMetric = .footprint) -> [AppGroup] {
    var cache: [pid_t: AppIdentity] = [:]
    var groups: [AppIdentity: AppGroup] = [:]
    var helperOwners: [String: String] = [:]
    for process in processes.values {
        guard let identity = inferredAppIdentityFromHelperName(for: process) else {
            continue
        }
        helperOwners[identity.displayName.lowercased()] = identity.displayName
    }

    for process in processes.values {
        var visiting = Set<pid_t>()
        let identity = resolveAppIdentity(
            pid: process.pid,
            processes: processes,
            helperOwners: helperOwners,
            cache: &cache,
            visiting: &visiting
        ) ?? fallbackIdentity(for: process)

        var group = groups[identity] ?? AppGroup(
            identity: identity,
            memoryBytes: 0,
            cpuTimeNanoseconds: 0,
            processCount: 0,
            executableGroups: [:]
        )

        let memoryBytes = process.memoryBytes(for: metric)
        group.memoryBytes += memoryBytes
        group.cpuTimeNanoseconds += process.cpuTimeNanoseconds
        group.processCount += 1

        let key = executableKey(for: process)
        var executableGroup = group.executableGroups[key] ?? ExecutableGroup(
            name: executableDisplayName(for: process),
            path: process.executablePath,
            memoryBytes: 0,
            cpuTimeNanoseconds: 0,
            processCount: 0
        )
        executableGroup.memoryBytes += memoryBytes
        executableGroup.cpuTimeNanoseconds += process.cpuTimeNanoseconds
        executableGroup.processCount += 1
        group.executableGroups[key] = executableGroup
        groups[identity] = group
    }

    return Array(groups.values).sorted {
        if $0.memoryBytes == $1.memoryBytes {
            return $0.identity.displayName.localizedCaseInsensitiveCompare($1.identity.displayName) == .orderedAscending
        }
        return $0.memoryBytes > $1.memoryBytes
    }
}

public func collectAppMemorySnapshots(includeZeroMemory: Bool = false) -> [MemoryAppSnapshot] {
    let processes = collectProcesses(includeZeroMemory: includeZeroMemory, metric: .footprint)
    return aggregateSnapshots(processes: processes)
}

func aggregateSnapshots(processes: [pid_t: ProcessSnapshot]) -> [MemoryAppSnapshot] {
    struct MutableExecutable {
        var name: String
        var footprintBytes: UInt64
        var rssBytes: UInt64
        var cpuTimeNanoseconds: UInt64
        var processCount: Int
        var processes: [MemoryProcessDetail]
    }

    struct MutableApp {
        var identity: AppIdentity
        var footprintBytes: UInt64
        var rssBytes: UInt64
        var cpuTimeNanoseconds: UInt64
        var processCount: Int
        var executables: [String: MutableExecutable]
        var processes: [MemoryProcessDetail]
    }

    var cache: [pid_t: AppIdentity] = [:]
    var apps: [AppIdentity: MutableApp] = [:]
    var helperOwners: [String: String] = [:]
    for process in processes.values {
        guard let identity = inferredAppIdentityFromHelperName(for: process) else {
            continue
        }
        helperOwners[identity.displayName.lowercased()] = identity.displayName
    }

    for process in processes.values {
        var visiting = Set<pid_t>()
        let identity = resolveAppIdentity(
            pid: process.pid,
            processes: processes,
            helperOwners: helperOwners,
            cache: &cache,
            visiting: &visiting
        ) ?? fallbackIdentity(for: process)

        var app = apps[identity] ?? MutableApp(
            identity: identity,
            footprintBytes: 0,
            rssBytes: 0,
            cpuTimeNanoseconds: 0,
            processCount: 0,
            executables: [:],
            processes: []
        )
        app.footprintBytes += process.footprintBytes
        app.rssBytes += process.residentBytes
        app.cpuTimeNanoseconds += process.cpuTimeNanoseconds
        app.processCount += 1
        let detail = MemoryProcessDetail(
            id: process.pid,
            pid: process.pid,
            parentPid: process.parentPid,
            name: executableDisplayName(for: process),
            executablePath: process.executablePath,
            arguments: process.arguments,
            footprintBytes: process.footprintBytes,
            rssBytes: process.residentBytes,
            cpuTimeNanoseconds: process.cpuTimeNanoseconds
        )
        app.processes.append(detail)

        let key = executableKey(for: process)
        var executable = app.executables[key] ?? MutableExecutable(
            name: executableDisplayName(for: process),
            footprintBytes: 0,
            rssBytes: 0,
            cpuTimeNanoseconds: 0,
            processCount: 0,
            processes: []
        )
        executable.footprintBytes += process.footprintBytes
        executable.rssBytes += process.residentBytes
        executable.cpuTimeNanoseconds += process.cpuTimeNanoseconds
        executable.processCount += 1
        executable.processes.append(detail)
        app.executables[key] = executable
        apps[identity] = app
    }

    return apps.values.map { app in
        let children = app.executables.map { key, executable in
            MemoryExecutableSnapshot(
                id: "\(app.identity.key)|\(key)",
                name: executable.name,
                footprintBytes: executable.footprintBytes,
                rssBytes: executable.rssBytes,
                cpuTimeNanoseconds: executable.cpuTimeNanoseconds,
                processCount: executable.processCount,
                processes: executable.processes.sorted { $0.footprintBytes > $1.footprintBytes }
            )
        }.sorted {
            if $0.footprintBytes == $1.footprintBytes {
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return $0.footprintBytes > $1.footprintBytes
        }

        return MemoryAppSnapshot(
            id: app.identity.key,
            name: app.identity.displayName,
            kind: app.identity.isBundle ? "App" : "Executable",
            footprintBytes: app.footprintBytes,
            rssBytes: app.rssBytes,
            cpuTimeNanoseconds: app.cpuTimeNanoseconds,
            processCount: app.processCount,
            children: children,
            processes: app.processes.sorted { $0.footprintBytes > $1.footprintBytes }
        )
    }.sorted {
        if $0.footprintBytes == $1.footprintBytes {
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return $0.footprintBytes > $1.footprintBytes
    }
}

func sortedExecutableGroups(for group: AppGroup) -> [ExecutableGroup] {
    group.executableGroups.values.sorted {
        if $0.memoryBytes == $1.memoryBytes {
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return $0.memoryBytes > $1.memoryBytes
    }
}

public func formatBytes(_ bytes: UInt64) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var value = Double(bytes)
    var unitIndex = 0

    while value >= 1024, unitIndex < units.count - 1 {
        value /= 1024
        unitIndex += 1
    }

    if unitIndex == 0 {
        return "\(bytes) B"
    }
    return String(format: "%.1f %@", value, units[unitIndex])
}

public func formatCPUDuration(_ nanoseconds: UInt64) -> String {
    let totalSeconds = nanoseconds / 1_000_000_000
    let hours = totalSeconds / 3600
    let minutes = (totalSeconds % 3600) / 60
    let seconds = totalSeconds % 60

    if hours > 0 {
        return String(format: "%llu:%02llu:%02llu", hours, minutes, seconds)
    }
    return String(format: "%llu:%02llu", minutes, seconds)
}

func padded(_ value: String, width: Int, alignRight: Bool = false) -> String {
    if value.count >= width {
        return value
    }

    let padding = String(repeating: " ", count: width - value.count)
    return alignRight ? padding + value : value + padding
}

func render(groups: [AppGroup], options: Options) {
    let filteredGroups: [AppGroup]
    if let filter = options.appFilter?.lowercased(), !filter.isEmpty {
        let exactMatches = groups.filter { $0.identity.displayName.lowercased() == filter }
        filteredGroups = exactMatches.isEmpty
            ? groups.filter { $0.identity.displayName.lowercased().contains(filter) }
            : exactMatches
    } else {
        filteredGroups = groups
    }

    let visibleGroups = filteredGroups.prefix(options.limit)
    print("\(padded("APP", width: 38)) \(padded(options.metric.header, width: 12, alignRight: true)) \(padded("CPU TIME", width: 10, alignRight: true)) \(padded("PROCESSES", width: 9, alignRight: true))")
    print(String(repeating: "-", count: 74))

    for group in visibleGroups {
        print("\(padded(group.identity.displayName, width: 38)) \(padded(formatBytes(group.memoryBytes), width: 12, alignRight: true)) \(padded(formatCPUDuration(group.cpuTimeNanoseconds), width: 10, alignRight: true)) \(padded(String(group.processCount), width: 9, alignRight: true))")

        guard options.drilldown else {
            continue
        }

        for executable in sortedExecutableGroups(for: group) {
            print("  \(padded(executable.name, width: 36)) \(padded(formatBytes(executable.memoryBytes), width: 12, alignRight: true)) \(padded(formatCPUDuration(executable.cpuTimeNanoseconds), width: 10, alignRight: true)) \(padded(String(executable.processCount), width: 9, alignRight: true))")
        }
    }

    let totalMemoryBytes = filteredGroups.reduce(UInt64(0)) { $0 + $1.memoryBytes }
    let totalCPUTimeNanoseconds = filteredGroups.reduce(UInt64(0)) { $0 + $1.cpuTimeNanoseconds }
    let totalProcessCount = filteredGroups.reduce(0) { $0 + $1.processCount }
    print(String(repeating: "-", count: 74))
    print("\(padded("TOTAL", width: 38)) \(padded(formatBytes(totalMemoryBytes), width: 12, alignRight: true)) \(padded(formatCPUDuration(totalCPUTimeNanoseconds), width: 10, alignRight: true)) \(padded(String(totalProcessCount), width: 9, alignRight: true))")
}

public func run(arguments: [String]) -> Int32 {
    do {
        guard let options = try parseOptions(arguments) else {
            return EXIT_SUCCESS
        }

        let processes = collectProcesses(includeZeroMemory: options.includeZeroMemory, metric: options.metric)
        let groups = aggregate(processes: processes, metric: options.metric)
        render(groups: groups, options: options)
        return EXIT_SUCCESS
    } catch {
        fputs("error: \(error)\n\n\(helpText)\n", stderr)
        return EXIT_FAILURE
    }
}
