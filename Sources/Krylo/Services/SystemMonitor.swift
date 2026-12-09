import Darwin
import Foundation
import IOKit.ps

/// Processor, memory, network, battery, and what is loading the Mac the most.
///
/// Samples only while its pane is on screen — `start` and `stop` come from the
/// pane's appearance — so a folded panel costs nothing here, as everywhere
/// else in Cyclop.
@MainActor
final class SystemMonitor: ObservableObject {
    struct Battery: Equatable {
        var percent: Int
        var isCharging: Bool
        var onPower: Bool
        /// nil while macOS is still estimating, which it says with -1.
        var minutesToEmpty: Int?
        var minutesToFull: Int?
    }

    struct ProcessLoad: Identifiable, Equatable {
        let id: Int
        let name: String
        /// Percent of one core, as `ps` reports it — above 100 for a process
        /// busy on several.
        let cpu: Double
    }

    /// 0…1 across all cores.
    @Published private(set) var cpu: Double = 0
    /// The last minute, oldest first.
    @Published private(set) var cpuHistory: [Double] = []
    /// Bytes, counted the way Activity Monitor's "Memory Used" counts them:
    /// app memory, wired and compressed.
    @Published private(set) var memoryUsed: UInt64 = 0
    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    /// Bytes per second.
    @Published private(set) var download: Double = 0
    @Published private(set) var upload: Double = 0
    /// nil on a Mac without a battery.
    @Published private(set) var battery: Battery?
    @Published private(set) var topProcesses: [ProcessLoad] = []

    private let host = mach_host_self()
    private var loop: Task<Void, Never>?
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var lastNet: (rx: UInt64, tx: UInt64, at: Date)?
    private var tick = 0
    private var readingProcesses = false

    private static let historyLength = 60

    func start() {
        guard loop == nil else { return }
        tick = 0
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let monitor = self else { return }
                monitor.sample()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        // A rate measured across the time the pane was closed would be an
        // average over minutes, shown as if it were this second.
        lastNet = nil
        lastTicks = nil
    }

    private func sample() {
        sampleCPU()
        sampleMemory()
        sampleNetwork()
        if tick % 10 == 0 { sampleBattery() }
        if tick % 2 == 0 { refreshTopProcesses() }
        tick += 1
    }

    // MARK: - Processor

    private func sampleCPU() {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }

        // user, system, idle, nice
        let user = UInt64(info.cpu_ticks.0)
        let system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let nice = UInt64(info.cpu_ticks.3)
        let busy = user + system + nice
        let total = busy + idle

        // The counters are 32-bit and do wrap after weeks of uptime; a sample
        // across the wrap is skipped rather than read as a negative load.
        if let last = lastTicks, busy >= last.busy, total > last.total {
            cpu = Double(busy - last.busy) / Double(total - last.total)
            cpuHistory.append(cpu)
            if cpuHistory.count > Self.historyLength {
                cpuHistory.removeFirst(cpuHistory.count - Self.historyLength)
            }
        }
        lastTicks = (busy, total)
    }

    // MARK: - Memory

    private func sampleMemory() {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }

        let page = UInt64(getpagesize())
        let anonymous = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let app = anonymous > purgeable ? anonymous - purgeable : 0
        memoryUsed = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
    }

    // MARK: - Network

    private func sampleNetwork() {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return }
        defer { freeifaddrs(head) }

        var rx: UInt64 = 0
        var tx: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            cursor = entry.pointee.ifa_next
            guard let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_LINK),
                  let data = entry.pointee.ifa_data
            else { continue }
            // Wi-Fi and Ethernet are `en*`, a phone's hotspot over USB is too.
            // Loopback, VPN tunnels and AirDrop's link would count the same
            // bytes twice or bytes that never left the Mac.
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            let counters = data.assumingMemoryBound(to: if_data.self).pointee
            rx += UInt64(counters.ifi_ibytes)
            tx += UInt64(counters.ifi_obytes)
        }

        let now = Date()
        if let last = lastNet, rx >= last.rx, tx >= last.tx {
            let seconds = max(now.timeIntervalSince(last.at), 0.001)
            download = Double(rx - last.rx) / seconds
            upload = Double(tx - last.tx) / seconds
        }
        lastNet = (rx, tx, now)
    }

    // MARK: - Battery

    private func sampleBattery() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            battery = nil
            return
        }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                    .takeUnretainedValue() as? [String: Any],
                  description["Type"] as? String == "InternalBattery"
            else { continue }

            let current = description["Current Capacity"] as? Int ?? 0
            let maximum = description["Max Capacity"] as? Int ?? 100
            let toEmpty = description["Time to Empty"] as? Int ?? -1
            let toFull = description["Time to Full Charge"] as? Int ?? -1
            battery = Battery(
                percent: maximum > 0 ? current * 100 / maximum : current,
                isCharging: description["Is Charging"] as? Bool ?? false,
                onPower: description["Power Source State"] as? String == "AC Power",
                minutesToEmpty: toEmpty > 0 ? toEmpty : nil,
                minutesToFull: toFull > 0 ? toFull : nil
            )
            return
        }
        battery = nil
    }

    // MARK: - Processes

    /// `ps` rather than walking every process by hand: it already knows how to
    /// turn CPU time into a percentage, and running it every two seconds while
    /// the pane is open costs about what the pane does.
    private func refreshTopProcesses() {
        guard !readingProcesses else { return }
        readingProcesses = true
        Task.detached(priority: .utility) { [weak self] in
            let rows = Self.readTopProcesses()
            await self?.applyTopProcesses(rows)
        }
    }

    private func applyTopProcesses(_ rows: [ProcessLoad]) {
        readingProcesses = false
        // An empty answer is a failed read, not an idle Mac: keep the last list.
        if !rows.isEmpty { topProcesses = rows }
    }

    nonisolated private static func readTopProcesses() -> [ProcessLoad] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-Aeo", "pid=,pcpu=,comm=", "-r"]
        let output = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
        } catch {
            return []
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }

        var rows: [ProcessLoad] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3,
                  let pid = Int(parts[0]),
                  let cpu = Double(parts[1].replacingOccurrences(of: ",", with: "."))
            else { continue }
            let name = URL(fileURLWithPath: String(parts[2])).lastPathComponent
            if name == "ps" { continue }
            rows.append(ProcessLoad(id: pid, name: name, cpu: cpu))
            if rows.count == 4 { break }
        }
        return rows
    }
}
