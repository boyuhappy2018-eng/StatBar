import AppKit
import CHIDBridge
import Combine
import CoreWLAN
import Darwin
import Foundation
import IOKit
import IOKit.ps
import SMCCore
import SystemConfiguration

private struct SystemSnapshot {
    var cpuUsage: Double
    var cpuCores: [CPUCoreSample]
    var loadAverages: [Double]
    var uptime: TimeInterval
    var processes: [ProcessSample]
    var memory: MemorySample
    var disks: [DiskSample]
    var diskReadRate: Double
    var diskWriteRate: Double
    var network: NetworkSample
    var battery: BatterySample?
    var bluetooth: [BluetoothBattery]
    var gpu: GPUInfo
    var sensors: [SensorSample]
    var fans: [FanSample]
}

@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var cpuUsage = 0.0
    @Published private(set) var cpuCores = [CPUCoreSample]()
    @Published private(set) var loadAverages = [Double]()
    @Published private(set) var uptime: TimeInterval = 0
    @Published private(set) var topProcesses = [ProcessSample]()
    @Published private(set) var memory = MemorySample()
    @Published private(set) var disks = [DiskSample]()
    @Published private(set) var diskReadRate = 0.0
    @Published private(set) var diskWriteRate = 0.0
    @Published private(set) var network = NetworkSample()
    @Published private(set) var battery: BatterySample?
    @Published private(set) var bluetooth = [BluetoothBattery]()
    @Published private(set) var gpu = GPUInfo()
    @Published private(set) var sensors = [SensorSample]()
    @Published private(set) var fans = [FanSample]()
    @Published private(set) var cpuHistory = [HistoryPoint]()
    @Published private(set) var memoryHistory = [HistoryPoint]()
    @Published private(set) var temperatureHistory = [HistoryPoint]()
    @Published private(set) var networkDownHistory = [HistoryPoint]()
    @Published private(set) var networkUpHistory = [HistoryPoint]()
    @Published private(set) var weather = WeatherSample()
    @Published private(set) var publicAddress: String?
    @Published private(set) var lastUpdated: Date?

    private let settings: SettingsStore
    private let sampler = SystemSampler()
    private let queue = DispatchQueue(label: "com.statbar.sampler", qos: .utility)
    private var timer: Timer?
    private var sampling = false
    private var weatherTimer: Timer?
    private var publicIPTimer: Timer?

    var hottestTemperature: Double? {
        sensors.filter { $0.kind == .temperature }.map(\.value).max()
    }

    var historySpanLabel: String {
        let totalSeconds = Int(round(180.0 * max(1, settings.value.refreshInterval)))
        let minutes = max(1, totalSeconds / 60)
        return "Last \(minutes) Minute\(minutes == 1 ? "" : "s")"
    }

    init(settings: SettingsStore) {
        self.settings = settings
    }

    func start() {
        stop()
        sampleNow(forceFans: true)
        scheduleSamplingTimer()
        refreshWeather()
        refreshPublicIP()
        weatherTimer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshWeather() }
        }
        publicIPTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshPublicIP() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        weatherTimer?.invalidate()
        weatherTimer = nil
        publicIPTimer?.invalidate()
        publicIPTimer = nil
    }

    /// Rebuilds only the telemetry sampling timer when refresh interval changes,
    /// without re-triggering weather or public IP network requests.
    func updateRefreshInterval() {
        scheduleSamplingTimer()
    }

    private func scheduleSamplingTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: max(1, settings.value.refreshInterval), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sampleNow() }
        }
    }

    func sampleNow(forceFans: Bool = false) {
        if forceFans {
            sampler.requestImmediateFanRefresh()
        }
        guard !sampling else { return }
        sampling = true
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.sampler.sample()
            DispatchQueue.main.async {
                self.apply(snapshot)
                self.sampling = false
            }
        }
    }

    /// Synchronous single-shot diagnostic dump for CLI verification (`--diagnose-snapshot`).
    nonisolated static func diagnosticSnapshotJSON() -> Data? {
        let s = SystemSampler()
        _ = s.sample()
        Thread.sleep(forTimeInterval: 0.35)
        let snap = s.sample()
        let hottest = snap.sensors.filter { $0.kind == .temperature }.map(\.value).max()
        let payload: [String: Any] = [
            "cpuUsage": snap.cpuUsage,
            "cpuCores": snap.cpuCores.map { ["id": $0.id, "kind": $0.kind.rawValue, "usage": round($0.usage * 10) / 10] },
            "memory": [
                "totalBytes": snap.memory.total,
                "appBytes": snap.memory.app,
                "wiredBytes": snap.memory.wired,
                "compressedBytes": snap.memory.compressed,
                "usedBytes": snap.memory.used,
                "cachedBytes": snap.memory.cached,
                "swapBytes": snap.memory.swapUsed,
                "usagePercent": round(snap.memory.usagePercent * 10) / 10,
                "pressureLevel": snap.memory.pressureLevel
            ],
            "gpu": [
                "name": snap.gpu.name,
                "utilization": snap.gpu.utilization as Any,
                "rendererUtilization": snap.gpu.rendererUtilization as Any,
                "tilerUtilization": snap.gpu.tilerUtilization as Any,
                "memoryBytes": snap.gpu.memoryBytes as Any
            ],
            "battery": snap.battery.map { [
                "percent": $0.percent,
                "healthPercent": $0.healthPercent as Any,
                "cycleCount": $0.cycleCount as Any,
                "isCharging": $0.isCharging,
                "isOnACPower": $0.isOnACPower,
                "amperage": $0.amperage as Any,
                "voltage": $0.voltage as Any,
                "powerWatts": $0.powerWatts as Any
            ] } as Any,
            "network": [
                "interface": snap.network.interface,
                "online": snap.network.online,
                "privateAddress": snap.network.privateAddress,
                "totalReceived": snap.network.totalReceived,
                "totalSent": snap.network.totalSent,
                "interfaces": snap.network.availableInterfaces.map { "\($0.id):\($0.ipv4 ?? $0.ipv6 ?? "-")" }
            ],
            "disks": snap.disks.map { [
                "path": $0.path,
                "name": $0.name,
                "total": $0.total,
                "free": $0.free,
                "smart": $0.smartStatus as Any
            ] },
            "sensors": [
                "totalCount": snap.sensors.count,
                "temperatureCount": snap.sensors.filter { $0.kind == .temperature }.count,
                "hottestTemperature": hottest as Any
            ],
            "fans": snap.fans.map { [
                "id": $0.id, "name": $0.name, "currentRPM": $0.currentRPM,
                "minimumRPM": $0.minimumRPM, "maximumRPM": $0.maximumRPM, "isForced": $0.isForced
            ] }
        ]
        return try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
    }

    private func apply(_ snapshot: SystemSnapshot) {
        cpuUsage = snapshot.cpuUsage
        cpuCores = snapshot.cpuCores
        loadAverages = snapshot.loadAverages
        uptime = snapshot.uptime
        topProcesses = snapshot.processes
        memory = snapshot.memory
        disks = snapshot.disks
        diskReadRate = snapshot.diskReadRate
        diskWriteRate = snapshot.diskWriteRate
        network = snapshot.network
        battery = snapshot.battery
        bluetooth = snapshot.bluetooth
        gpu = snapshot.gpu
        sensors = snapshot.sensors
        fans = snapshot.fans
        let now = Date()
        lastUpdated = now

        append(&cpuHistory, value: cpuUsage, at: now)
        append(&memoryHistory, value: memory.usagePercent, at: now)
        if let hottest = hottestTemperature {
            append(&temperatureHistory, value: hottest, at: now)
        }
        append(&networkDownHistory, value: network.downloadPerSecond, at: now)
        append(&networkUpHistory, value: network.uploadPerSecond, at: now)
    }

    private func append(_ history: inout [HistoryPoint], value: Double, at now: Date) {
        let interval = max(1.0, settings.value.refreshInterval)
        let windowSeconds = max(120.0, 180.0 * interval)
        let sleepGapThreshold = max(60.0, interval * 15.0)

        // If the Mac slept/woke (or clock jumped backwards), drop stale pre-sleep points
        // so the chart doesn't stretch across hours of flat empty space.
        if let lastDate = history.last?.date {
            let gap = now.timeIntervalSince(lastDate)
            if gap > sleepGapThreshold || gap < 0 {
                history.removeAll(keepingCapacity: true)
            }
        }

        history.append(HistoryPoint(date: now, value: value))
        let cutoff = now.addingTimeInterval(-windowSeconds)
        if let firstValid = history.firstIndex(where: { $0.date >= cutoff }), firstValid > 0 {
            history.removeFirst(firstValid)
        }
        if history.count > 180 { history.removeFirst(history.count - 180) }
    }

    func refreshWeather() {
        let latitude = settings.value.weatherLatitude
        let longitude = settings.value.weatherLongitude
        let query = "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,weather_code,wind_speed_10m&hourly=temperature_2m,precipitation_probability,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max,uv_index_max&forecast_days=7&timezone=auto"
        guard let url = URL(string: query) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
            var sample = WeatherSample()
            if let error {
                sample.error = error.localizedDescription
            } else if let data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let current = root["current"] as? [String: Any] {
                sample.temperature = (current["temperature_2m"] as? NSNumber)?.doubleValue
                sample.apparentTemperature = (current["apparent_temperature"] as? NSNumber)?.doubleValue
                sample.humidity = (current["relative_humidity_2m"] as? NSNumber)?.doubleValue
                sample.precipitation = (current["precipitation"] as? NSNumber)?.doubleValue
                sample.weatherCode = (current["weather_code"] as? NSNumber)?.intValue
                sample.windSpeed = (current["wind_speed_10m"] as? NSNumber)?.doubleValue
                sample.updatedAt = Date()

                let tz: TimeZone
                if let tzName = root["timezone"] as? String, let resolved = TimeZone(identifier: tzName) {
                    tz = resolved
                    sample.timeZoneIdentifier = tzName
                } else if let offset = (root["utc_offset_seconds"] as? NSNumber)?.intValue,
                          let resolved = TimeZone(secondsFromGMT: offset) {
                    tz = resolved
                    sample.timeZoneIdentifier = resolved.identifier
                } else {
                    tz = .current
                }

                sample.hourly = Self.parseHourly(root["hourly"] as? [String: Any], timeZone: tz)
                sample.daily = Self.parseDaily(root["daily"] as? [String: Any], timeZone: tz)
            } else {
                sample.error = "Unable to parse weather response"
            }
            DispatchQueue.main.async { self?.weather = sample }
        }.resume()
    }

    func searchCities(_ query: String, completion: @escaping ([GeocodingCity]) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=6&language=en&format=json") else {
            completion([])
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = root["results"] as? [[String: Any]] else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let cities: [GeocodingCity] = results.compactMap { item in
                guard let name = item["name"] as? String,
                      let lat = (item["latitude"] as? NSNumber)?.doubleValue,
                      let lon = (item["longitude"] as? NSNumber)?.doubleValue else { return nil }
                let idValue = (item["id"] as? NSNumber)?.stringValue ?? "\(lat),\(lon)"
                let region = item["admin1"] as? String ?? ""
                let country = item["country"] as? String ?? ""
                return GeocodingCity(id: idValue, name: name, region: region, country: country, latitude: lat, longitude: lon)
            }
            DispatchQueue.main.async { completion(cities) }
        }.resume()
    }

    func refreshPublicIP() {
        guard settings.value.fetchPublicIP else { publicAddress = nil; return }
        guard let url = URL(string: "https://api64.ipify.org?format=json") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let root = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return }
            DispatchQueue.main.async { self?.publicAddress = root["ip"] }
        }.resume()
    }

    nonisolated private static func parseHourly(_ raw: [String: Any]?, timeZone: TimeZone) -> [HourlyWeather] {
        guard let raw,
              let times = raw["time"] as? [Any],
              let temperatures = raw["temperature_2m"] as? [Any] else { return [] }
        let precipitation = raw["precipitation_probability"] as? [Any] ?? []
        let codes = raw["weather_code"] as? [Any] ?? []

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let cutoff = Date().addingTimeInterval(-3600)

        var items = [HourlyWeather]()
        for index in times.indices {
            guard let timeString = times[index] as? String,
                  let date = formatter.date(from: timeString), date >= cutoff,
                  temperatures.indices.contains(index),
                  let temp = (temperatures[index] as? NSNumber)?.doubleValue else { continue }
            let precip = precipitation.indices.contains(index) ? ((precipitation[index] as? NSNumber)?.doubleValue ?? 0) : 0
            let code = codes.indices.contains(index) ? ((codes[index] as? NSNumber)?.intValue ?? 0) : 0
            items.append(HourlyWeather(date: date, temperature: temp, precipitationChance: precip, weatherCode: code))
            if items.count >= 24 { break }
        }
        return items
    }

    nonisolated private static func parseDaily(_ raw: [String: Any]?, timeZone: TimeZone) -> [DailyWeather] {
        guard let raw,
              let times = raw["time"] as? [Any],
              let lows = raw["temperature_2m_min"] as? [Any],
              let highs = raw["temperature_2m_max"] as? [Any] else { return [] }
        let precipitation = raw["precipitation_probability_max"] as? [Any] ?? []
        let uv = raw["uv_index_max"] as? [Any] ?? []
        let codes = raw["weather_code"] as? [Any] ?? []
        let sunrises = raw["sunrise"] as? [Any] ?? []
        let sunsets = raw["sunset"] as? [Any] ?? []

        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = timeZone
        day.dateFormat = "yyyy-MM-dd"

        let timestamp = DateFormatter()
        timestamp.locale = Locale(identifier: "en_US_POSIX")
        timestamp.timeZone = timeZone
        timestamp.dateFormat = "yyyy-MM-dd'T'HH:mm"

        return times.indices.compactMap { index in
            guard let dayStr = times[index] as? String,
                  let date = day.date(from: dayStr),
                  lows.indices.contains(index), highs.indices.contains(index),
                  let low = (lows[index] as? NSNumber)?.doubleValue,
                  let high = (highs[index] as? NSNumber)?.doubleValue else { return nil }
            let precip = precipitation.indices.contains(index) ? ((precipitation[index] as? NSNumber)?.doubleValue ?? 0) : 0
            let uvVal = uv.indices.contains(index) ? ((uv[index] as? NSNumber)?.doubleValue ?? 0) : 0
            let code = codes.indices.contains(index) ? ((codes[index] as? NSNumber)?.intValue ?? 0) : 0
            let sunrise = sunrises.indices.contains(index) ? (sunrises[index] as? String).flatMap { timestamp.date(from: $0) } : nil
            let sunset = sunsets.indices.contains(index) ? (sunsets[index] as? String).flatMap { timestamp.date(from: $0) } : nil
            return DailyWeather(date: date, low: low, high: high, precipitationChance: precip,
                                uvIndex: uvVal, weatherCode: code, sunrise: sunrise, sunset: sunset)
        }
    }
}

private final class SystemSampler: @unchecked Sendable {
    private static let trustedAppleSiliconSMCKeys: Set<String> = [
        "TC0P", "TC0D", "TC0F", "TG0P", "TG0D", "Ts0P", "Tm0P", "TB0T",
        "Te04", "Te05", "Te06", "Tg04", "Tg05",
        "PCPC", "PCPG", "PSTR", "VC0C"
    ]

    private struct CPUTicks {
        var user: UInt32
        var system: UInt32
        var idle: UInt32
        var nice: UInt32
    }

    private var previousCPU = [CPUTicks]()
    private var previousNetwork: (interface: String, received: UInt64, sent: UInt64, uptime: TimeInterval)?
    private var previousDiskByDrive = [UInt64: (read: UInt64, write: UInt64)]()
    private var previousDiskUptime: TimeInterval?
    private var sensorKeys: [(String, SensorKind)]?
    private var smartStatus: String?
    private var lastSMARTRefresh: TimeInterval = -.infinity
    private var lastBluetooth = [BluetoothBattery]()
    private var lastBluetoothRefresh: TimeInterval = -.infinity
    private var lastFans = [FanSample]()
    private var lastFanRefresh: TimeInterval = -.infinity
    private var lastProcesses = [ProcessSample]()
    private var lastProcessRefresh: TimeInterval = -.infinity
    private let coreKinds: [CPUCoreSample.CoreKind]
    private let efficiencyCoreCount: Int
    private let fanRefreshLock = NSLock()
    private var forceFanRefresh = false

    init() {
        efficiencyCoreCount = Self.sysctlInt("hw.perflevel1.logicalcpu") ?? 0
        coreKinds = Self.discoverCoreKinds()
    }

    func requestImmediateFanRefresh() {
        fanRefreshLock.lock()
        forceFanRefresh = true
        fanRefreshLock.unlock()
    }

    private func consumeForceFanRefresh() -> Bool {
        fanRefreshLock.lock()
        let value = forceFanRefresh
        forceFanRefresh = false
        fanRefreshLock.unlock()
        return value
    }

    func sample() -> SystemSnapshot {
        let monotonicNow = ProcessInfo.processInfo.systemUptime
        let cpu = sampleCPU()
        let (diskReadRate, diskWriteRate) = sampleDiskRates(now: monotonicNow)

        if monotonicNow - lastSMARTRefresh > 60 {
            smartStatus = readSMARTStatus()
            lastSMARTRefresh = monotonicNow
        }
        if monotonicNow - lastBluetoothRefresh > 30 {
            lastBluetooth = sampleBluetooth()
            lastBluetoothRefresh = monotonicNow
        }
        if consumeForceFanRefresh() || monotonicNow - lastFanRefresh > 4 {
            lastFans = sampleFans()
            lastFanRefresh = monotonicNow
        }
        if monotonicNow - lastProcessRefresh > 3 {
            lastProcesses = sampleProcesses()
            lastProcessRefresh = monotonicNow
        }

        return SystemSnapshot(
            cpuUsage: cpu.total,
            cpuCores: cpu.cores,
            loadAverages: loadAverage(),
            uptime: monotonicNow,
            processes: lastProcesses,
            memory: sampleMemory(),
            disks: sampleDisks(smartStatus: smartStatus),
            diskReadRate: diskReadRate,
            diskWriteRate: diskWriteRate,
            network: sampleNetwork(now: monotonicNow),
            battery: sampleBattery(),
            bluetooth: lastBluetooth,
            gpu: sampleGPU(),
            sensors: sampleSensors(),
            fans: lastFans
        )
    }

    private func sampleCPU() -> (total: Double, cores: [CPUCoreSample]) {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return (0, []) }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        var current = [CPUTicks]()
        current.reserveCapacity(Int(cpuCount))
        for index in 0..<Int(cpuCount) {
            let offset = index * Int(CPU_STATE_MAX)
            // processor_info_array_t holds natural_t values bit-cast into integer_t (Int32).
            current.append(CPUTicks(
                user: UInt32(bitPattern: info[offset + Int(CPU_STATE_USER)]),
                system: UInt32(bitPattern: info[offset + Int(CPU_STATE_SYSTEM)]),
                idle: UInt32(bitPattern: info[offset + Int(CPU_STATE_IDLE)]),
                nice: UInt32(bitPattern: info[offset + Int(CPU_STATE_NICE)])
            ))
        }

        let hasPrevious = previousCPU.count == current.count
        var usages = [Double]()
        usages.reserveCapacity(current.count)
        for index in current.indices {
            guard hasPrevious else { usages.append(0); continue }
            let dUser = UInt64(current[index].user &- previousCPU[index].user)
            let dSys = UInt64(current[index].system &- previousCPU[index].system)
            let dIdle = UInt64(current[index].idle &- previousCPU[index].idle)
            let dNice = UInt64(current[index].nice &- previousCPU[index].nice)
            let busyDelta = dUser + dSys + dNice
            let totalDelta = busyDelta + dIdle
            usages.append(totalDelta > 0 ? Double(busyDelta) / Double(totalDelta) * 100 : 0)
        }
        previousCPU = current

        let cores = usages.enumerated().map { index, usage in
            let kind: CPUCoreSample.CoreKind
            if coreKinds.count == usages.count {
                kind = coreKinds[index]
            } else if efficiencyCoreCount > 0 {
                // On Apple Silicon, efficiency cores come first in host_processor_info.
                kind = index < efficiencyCoreCount ? .efficiency : .performance
            } else {
                kind = .unknown
            }
            return CPUCoreSample(id: index, usage: usage.clampedPercent, kind: kind)
        }
        let total = usages.isEmpty ? 0 : usages.reduce(0, +) / Double(usages.count)
        return (total.clampedPercent, cores)
    }

    private static func discoverCoreKinds() -> [CPUCoreSample.CoreKind] {
        let cpusNode = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpusNode != 0 else { return [] }
        defer { IOObjectRelease(cpusNode) }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpusNode, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var discovered = [(cpuNum: Int, kind: CPUCoreSample.CoreKind)]()
        while true {
            let child = IOIteratorNext(iterator)
            guard child != 0 else { break }
            defer { IOObjectRelease(child) }

            var nameBuf = [CChar](repeating: 0, count: 128)
            guard IORegistryEntryGetName(child, &nameBuf) == KERN_SUCCESS else { continue }
            let name = String(cString: nameBuf)
            guard name.hasPrefix("cpu"), let cpuNum = Int(name.dropFirst(3)) else { continue }

            guard let raw = IORegistryEntryCreateCFProperty(child, "cluster-type" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else { continue }
            let label: String?
            if let data = raw as? Data {
                label = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters.union(.whitespaces))
            } else if let str = raw as? String {
                label = str.trimmingCharacters(in: .controlCharacters.union(.whitespaces))
            } else {
                label = nil
            }
            if label == "E" {
                discovered.append((cpuNum, .efficiency))
            } else if label == "P" {
                discovered.append((cpuNum, .performance))
            }
        }
        return discovered.sorted { $0.cpuNum < $1.cpuNum }.map(\.kind)
    }

    private func loadAverage() -> [Double] {
        var values = Array(repeating: 0.0, count: 3)
        _ = getloadavg(&values, 3)
        return values
    }

    private func sampleMemory() -> MemorySample {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return MemorySample() }
        let page = UInt64(pageSize)
        let total = ProcessInfo.processInfo.physicalMemory

        // Matches macOS Activity Monitor accounting:
        // App Memory = internal - purgeable
        // Memory Used = App Memory + Wired + Compressed
        // Cached Files = external + purgeable
        let internalPages = UInt64(stats.internal_page_count)
        let purgeablePages = UInt64(stats.purgeable_count)
        let externalPages = UInt64(stats.external_page_count)
        let appPages = internalPages >= purgeablePages ? (internalPages - purgeablePages) : 0

        let app = appPages * page
        let wired = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        let cached = min(total, (externalPages + purgeablePages) * page)
        let used = min(total, app + wired + compressed)
        let pressureLevel = Self.sysctlInt("kern.memorystatus_vm_pressure_level") ?? 1

        var swapUsed: UInt64 = 0
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { swapUsed = swap.xsu_used }
        return MemorySample(total: total, app: app, used: used, wired: wired, compressed: compressed,
                            cached: cached, swapUsed: swapUsed,
                            usagePercent: total > 0 ? Double(used) / Double(total) * 100 : 0,
                            pressureLevel: pressureLevel)
    }

    private func sampleDisks(smartStatus: String?) -> [DiskSample] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
            .volumeIsRemovableKey, .volumeIsBrowsableKey
        ]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys),
                                                         options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsBrowsable != false,
                  let totalNumber = values.volumeTotalCapacity, totalNumber > 0 else { return nil }
            // Fall back to volumeAvailableCapacity on external/non-APFS drives where
            // volumeAvailableCapacityForImportantUsage can be nil.
            let importantFree = values.volumeAvailableCapacityForImportantUsage
            let fallbackFree = values.volumeAvailableCapacity.map(Int64.init)
            let free = max(Int64(0), importantFree ?? fallbackFree ?? 0)
            return DiskSample(id: url.path, name: values.volumeName ?? url.lastPathComponent,
                              path: url.path, total: UInt64(totalNumber), free: UInt64(free),
                              removable: values.volumeIsRemovable ?? false,
                              smartStatus: url.path == "/" ? smartStatus : nil)
        }.sorted { $0.path == "/" || ($1.path != "/" && $0.name < $1.name) }
    }

    /// Tracks read/write counters per physical drive ID so hot-plugging an external drive
    /// never creates fake I/O spikes or dips.
    private func sampleDiskRates(now: TimeInterval) -> (read: Double, write: Double) {
        let current = blockStorageCountersByDrive()
        defer {
            previousDiskByDrive = current
            previousDiskUptime = now
        }
        guard let previousUptime = previousDiskUptime else { return (0, 0) }
        let elapsed = max(0.1, now - previousUptime)
        var readDelta: UInt64 = 0
        var writeDelta: UInt64 = 0
        for (driveID, counters) in current {
            guard let prev = previousDiskByDrive[driveID] else { continue }
            if counters.read >= prev.read { readDelta += counters.read - prev.read }
            if counters.write >= prev.write { writeDelta += counters.write - prev.write }
        }
        return (Double(readDelta) / elapsed, Double(writeDelta) / elapsed)
    }

    private func blockStorageCountersByDrive() -> [UInt64: (read: UInt64, write: UInt64)] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var map = [UInt64: (read: UInt64, write: UInt64)]()
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            var entryID: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS,
                  let property = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let stats = property as? [String: Any] else { continue }
            let r = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            let w = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            map[entryID] = (r, w)
        }
        return map
    }

    /// Reads 64-bit interface byte counters via NET_RT_IFLIST2 (avoids 32-bit 4 GiB wraparound).
    private func networkCounters64() -> [String: (received: UInt64, sent: UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return [:] }

        var result = [String: (received: UInt64, sent: UInt64)]()
        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let hdr = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr.self).pointee
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0, offset + msgLen <= length else { break }
                if hdr.ifm_type == UInt8(RTM_IFINFO2), offset + MemoryLayout<if_msghdr2>.size <= length {
                    let msg2 = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr2.self).pointee
                    var nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
                    if if_indextoname(UInt32(msg2.ifm_index), &nameBuf) != nil {
                        let name = String(cString: nameBuf)
                        result[name] = (msg2.ifm_data.ifi_ibytes, msg2.ifm_data.ifi_obytes)
                    }
                }
                offset += msgLen
            }
        }
        return result
    }

    private func primarySystemInterface() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "StatBar" as CFString, nil, nil) else { return nil }
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            if let dict = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
               let iface = dict["PrimaryInterface"] as? String, !iface.isEmpty {
                return iface
            }
        }
        return nil
    }

    private func sampleNetwork(now: TimeInterval) -> NetworkSample {
        let counters64 = networkCounters64()
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return NetworkSample() }
        defer { freeifaddrs(pointer) }

        var ipv4ByInterface: [String: String] = [:]
        var ipv6ByInterface: [String: String] = [:]
        var runningInterfaces = Set<String>()
        var fallbackCounters: [String: (received: UInt64, sent: UInt64)] = [:]

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let item = cursor?.pointee {
            let name = String(cString: item.ifa_name)
            let flags = Int32(item.ifa_flags)
            let active = (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0
            if active, let address = item.ifa_addr {
                if (flags & IFF_RUNNING) != 0 { runningInterfaces.insert(name) }
                let family = Int32(address.pointee.sa_family)
                if family == AF_LINK, let data = item.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                    fallbackCounters[name] = (UInt64(data.ifi_ibytes), UInt64(data.ifi_obytes))
                } else if family == AF_INET {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: host)
                        if !ip.hasPrefix("169.254.") { ipv4ByInterface[name] = ip }
                    }
                } else if family == AF_INET6 {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: host)
                        if !ip.lowercased().hasPrefix("fe80:") { ipv6ByInterface[name] = ip }
                    }
                }
            }
            cursor = item.ifa_next
        }

        let counters = counters64.isEmpty ? fallbackCounters : counters64
        let isVirtualNoise: (String) -> Bool = {
            $0.hasPrefix("awdl") || $0.hasPrefix("llw") || $0.hasPrefix("anpi") || $0.hasPrefix("ap") || $0.hasPrefix("lo")
        }
        let hasRoutableIP: (String) -> Bool = { ipv4ByInterface[$0] != nil || ipv6ByInterface[$0] != nil }

        let systemPrimary = primarySystemInterface()
        let connectedPhysical = counters.keys
            .filter { !isVirtualNoise($0) && !$0.hasPrefix("utun") && runningInterfaces.contains($0) && hasRoutableIP($0) }
            .sorted()

        let preferred: String?
        if let systemPrimary, counters[systemPrimary] != nil {
            preferred = systemPrimary
        } else if let enConnected = ["en0", "en1"].first(where: { connectedPhysical.contains($0) }) {
            preferred = enConnected
        } else if let firstConnected = connectedPhysical.first {
            preferred = firstConnected
        } else if let anyConnected = counters.keys.filter({ !isVirtualNoise($0) && hasRoutableIP($0) }).sorted().first {
            preferred = anyConnected
        } else {
            preferred = ["en0", "en1"].first(where: { counters[$0] != nil })
                ?? counters.keys.filter { !isVirtualNoise($0) && !$0.hasPrefix("utun") }.sorted().first
                ?? counters.keys.sorted().first
        }

        guard let interface = preferred, let totals = counters[interface] else { return NetworkSample() }

        var down = 0.0
        var up = 0.0
        if let previousNetwork, previousNetwork.interface == interface {
            let elapsed = max(0.1, now - previousNetwork.uptime)
            down = Double(totals.received >= previousNetwork.received ? totals.received - previousNetwork.received : 0) / elapsed
            up = Double(totals.sent >= previousNetwork.sent ? totals.sent - previousNetwork.sent : 0) / elapsed
        }
        previousNetwork = (interface, totals.received, totals.sent, now)

        let wifi = CWWiFiClient.shared().interface(withName: interface)?.ssid()
            ?? CWWiFiClient.shared().interface()?.ssid()
        let address = ipv4ByInterface[interface] ?? ipv6ByInterface[interface] ?? "—"
        let isOnline = hasRoutableIP(interface) || !connectedPhysical.isEmpty

        let listedNames = Set(counters.keys.filter { !isVirtualNoise($0) && (hasRoutableIP($0) || $0 == interface) })
        let interfaceInfos = listedNames.sorted().map { name in
            NetworkInterfaceInfo(
                id: name,
                ipv4: ipv4ByInterface[name],
                ipv6: ipv6ByInterface[name],
                isPrimary: name == interface,
                isRunning: runningInterfaces.contains(name)
            )
        }

        return NetworkSample(
            interface: interface,
            wifiName: wifi,
            privateAddress: address,
            downloadPerSecond: down,
            uploadPerSecond: up,
            totalReceived: totals.received,
            totalSent: totals.sent,
            online: isOnline,
            availableInterfaces: interfaceInfos
        )
    }

    private func sampleBattery() -> BatterySample? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let raw = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (raw[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = (raw[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue ?? 0
            let maximum = (raw[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue ?? 100
            let state = raw[kIOPSPowerSourceStateKey] as? String ?? "Unknown"
            let charging = (raw[kIOPSIsChargingKey] as? Bool) ?? false
            let charged = (raw[kIOPSIsChargedKey] as? Bool) ?? false
            let timeKey = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = (raw[timeKey] as? NSNumber)?.intValue
            var battery = BatterySample(
                percent: maximum > 0 ? current / maximum * 100 : current,
                isCharging: charging,
                isCharged: charged,
                isOnACPower: state == kIOPSACPowerValue,
                timeRemainingMinutes: (minutes ?? 0) > 0 ? minutes : nil,
                powerSource: state
            )
            enrichBattery(&battery)
            return battery
        }
        return nil
    }

    private func enrichBattery(_ battery: inout BatterySample) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = properties?.takeRetainedValue() as? [String: Any] else { return }
        let batteryData = dict["BatteryData"] as? [String: Any]

        battery.cycleCount = (dict["CycleCount"] as? NSNumber)?.intValue
            ?? (batteryData?["CycleCount"] as? NSNumber)?.intValue

        if let ext = (dict["ExternalConnected"] as? Bool) ?? (dict["AppleRawExternalConnected"] as? Bool) {
            battery.isOnACPower = ext
        }

        // On modern Apple Silicon macOS, DesignCapacity & NominalChargeCapacity live under BatteryData.
        let design = (dict["DesignCapacity"] as? NSNumber)?.doubleValue
            ?? (batteryData?["DesignCapacity"] as? NSNumber)?.doubleValue
        let measuredMax = (dict["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
            ?? (dict["NominalChargeCapacity"] as? NSNumber)?.doubleValue
            ?? (batteryData?["NominalChargeCapacity"] as? NSNumber)?.doubleValue
            ?? (batteryData?["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
            ?? (batteryData?["FullChargeCapacity"] as? NSNumber)?.doubleValue
        if let design, let measuredMax, design > 0, measuredMax > 0 {
            battery.healthPercent = min(100, measuredMax / design * 100)
        }

        let rawAmpsNum = (dict["InstantAmperage"] as? NSNumber) ?? (dict["Amperage"] as? NSNumber)
        let rawAmps = rawAmpsNum.map { Double(Int64(bitPattern: $0.uint64Value)) }
        battery.amperage = rawAmps.map { $0 / 1000.0 }
        let rawVolts = (dict["Voltage"] as? NSNumber)?.doubleValue
        battery.voltage = rawVolts.map { $0 / 1000.0 }
        if let amps = battery.amperage, let volts = battery.voltage {
            battery.powerWatts = abs(amps * volts)
        }
    }

    private func sampleGPU() -> GPUInfo {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return GPUInfo() }
        defer { IOObjectRelease(iterator) }
        var result = GPUInfo()
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let root = properties?.takeRetainedValue() as? [String: Any] else { continue }
            let stats = (root["PerformanceStatistics"] as? [String: Any]) ?? root
            for (key, raw) in stats {
                guard let number = raw as? NSNumber else { continue }
                let lower = key.lowercased()
                if lower == "device utilization %" || lower == "gpu activity(%)" || lower.contains("device utilization") {
                    result.utilization = max(result.utilization ?? 0, number.doubleValue.clampedPercent)
                } else if lower == "gpu busy" {
                    let v = number.doubleValue
                    // "GPU Busy" can be 0..1 on some drivers; percent keys above are already 0..100.
                    let pct = (v > 0 && v < 1) ? v * 100 : v
                    result.utilization = max(result.utilization ?? 0, pct.clampedPercent)
                } else if lower == "renderer utilization %" {
                    result.rendererUtilization = max(result.rendererUtilization ?? 0, number.doubleValue.clampedPercent)
                } else if lower == "tiler utilization %" {
                    result.tilerUtilization = max(result.tilerUtilization ?? 0, number.doubleValue.clampedPercent)
                } else if lower == "in use system memory" || lower.contains("vram used") {
                    result.memoryBytes = max(result.memoryBytes ?? 0, number.uint64Value)
                }
            }
            // On Apple Silicon, root["model"] is String; on Intel it is Data.
            if let modelString = root["model"] as? String {
                let clean = modelString.trimmingCharacters(in: .controlCharacters.union(.whitespaces))
                if !clean.isEmpty { result.name = clean }
            } else if let modelData = root["model"] as? Data, let name = String(data: modelData, encoding: .utf8) {
                let clean = name.trimmingCharacters(in: .controlCharacters.union(.whitespaces))
                if !clean.isEmpty { result.name = clean }
            }
        }
        return result
    }

    private func sampleSensors() -> [SensorSample] {
        if sensorKeys == nil {
            sensorKeys = SMC.shared.allKeys().compactMap { key in
                #if arch(arm64)
                guard Self.trustedAppleSiliconSMCKeys.contains(key) else { return nil }
                #endif
                guard let first = key.first else { return nil }
                let kind: SensorKind
                switch first {
                case "T", "t": kind = .temperature
                case "P", "p": kind = .power
                case "V", "v": kind = .voltage
                case "I", "i":
                    #if arch(arm64)
                    return nil
                    #else
                    kind = .current
                    #endif
                default: return nil
                }
                return (key, kind)
            }
        }
        var readings: [SensorSample] = (sensorKeys ?? []).compactMap { pair -> SensorSample? in
            let (key, kind) = pair
            guard let value = SMC.shared.value(for: key), value.isFinite else { return nil }
            switch kind {
            case .temperature where !(value > 10 && value < 130): return nil
            case .power where !(value >= 0 && value < 2_000): return nil
            case .voltage where !(value >= 0 && value < 500): return nil
            case .current where !(abs(value) < 1_000): return nil
            default: break
            }
            let unit: String
            switch kind { case .temperature: unit = "°C"; case .power: unit = "W"; case .voltage: unit = "V"; case .current: unit = "A"; default: unit = "" }
            return SensorSample(id: key, key: key, name: Self.sensorName(key), value: value, kind: kind, unit: unit)
        }
        #if arch(arm64)
        let hidTypes: [(Int32, Int32, Int32, SensorKind, String)] = [
            (0xff00, 0x0005, 15, .temperature, "°C"),
            (0xff08, 0x0003, 25, .voltage, "V"),
            (0xff08, 0x0002, 25, .current, "A")
        ]
        for (page, usage, eventType, kind, unit) in hidTypes {
            guard let values = SBAppleSiliconSensors(page, usage, eventType) else { continue }
            for (name, number) in values {
                let value = number.doubleValue
                let normalizedName = name.lowercased()
                if kind == .temperature && (normalizedName.contains("tcal") || normalizedName.contains("calibration")) {
                    continue
                }
                let sane: Bool
                switch kind {
                case .temperature: sane = value > 5 && value < 125
                case .voltage: sane = value > 0.001 && value < 300
                case .current: sane = abs(value) > 0.001 && abs(value) < 300
                default: sane = value.isFinite
                }
                guard sane else { continue }
                readings.append(SensorSample(id: "HID:\(name):\(kind.rawValue)", key: "HID", name: Self.hidSensorName(name), value: value, kind: kind, unit: unit))
            }
        }
        #endif
        return readings.sorted { lhs, rhs in
            if lhs.kind.rawValue == rhs.kind.rawValue { return lhs.name < rhs.name }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
    }

    private func sampleFans() -> [FanSample] {
        let direct = SMC.shared.fans()
        var values = direct
        if values.isEmpty {
            let helper = "/Library/PrivilegedHelperTools/com.statbar.SMCHelper"
            if FileManager.default.isExecutableFile(atPath: helper),
               let data = Self.runData(helper, ["list"]),
               let decoded = try? JSONDecoder().decode([SMCFanInfo].self, from: data) {
                values = decoded
            }
        }
        return values.map {
            FanSample(id: $0.id, name: $0.name, currentRPM: $0.currentRPM,
                      minimumRPM: $0.minimumRPM, maximumRPM: $0.maximumRPM,
                      targetRPM: $0.targetRPM, isForced: $0.isForced)
        }
    }

    private func sampleProcesses() -> [ProcessSample] {
        guard let output = Self.run("/bin/ps", ["-axo", "pid=,pcpu=,rss=,comm="]) else { return [] }
        let all: [ProcessSample] = output.split(separator: "\n").compactMap { line in
            let fields = line.split(maxSplits: 3, whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count == 4, let pid = Int(fields[0]), let cpu = Double(fields[1]), let rss = UInt64(fields[2]) else { return nil }
            return ProcessSample(id: pid, name: URL(fileURLWithPath: String(fields[3])).lastPathComponent,
                                 cpu: cpu, memoryBytes: rss * 1024)
        }
        let topCPU = all.sorted { $0.cpu > $1.cpu }.prefix(12)
        let topMem = all.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(12)
        var seen = Set<Int>()
        var combined = [ProcessSample]()
        for item in topCPU where seen.insert(item.id).inserted { combined.append(item) }
        for item in topMem where seen.insert(item.id).inserted { combined.append(item) }
        return combined
    }

    private func sampleBluetooth() -> [BluetoothBattery] {
        guard let data = Self.runData("/usr/sbin/ioreg", ["-a", "-r", "-l", "-c", "AppleDeviceManagementHIDEventService"]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else { return [] }
        return plist.compactMap { dict in
            let percent = (dict["BatteryPercent"] as? NSNumber)?.intValue
                ?? (dict["BatteryPercentSingle"] as? NSNumber)?.intValue
            guard let percent, percent >= 0, percent <= 100 else { return nil }
            let name = dict["Product"] as? String ?? dict["ProductName"] as? String ?? "Bluetooth Device"
            let address = dict["DeviceAddress"] as? String ?? name
            return BluetoothBattery(id: address, name: name, percent: percent)
        }
    }

    private func readSMARTStatus() -> String? {
        guard let data = Self.runData("/usr/sbin/diskutil", ["info", "-plist", "/"]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return plist["SMARTStatus"] as? String
    }

    private static func sensorName(_ key: String) -> String {
        let names = [
            "TC0P": "CPU Proximity", "TC0D": "CPU Core", "TC0F": "CPU Control",
            "TG0P": "GPU Proximity", "TG0D": "GPU Core", "Ts0P": "Palm Rest",
            "Tm0P": "Memory", "TB0T": "Battery",
            "Te04": "SoC Thermal E4", "Te05": "SoC Thermal E5", "Te06": "SoC Thermal E6",
            "Tg04": "GPU Thermal G4", "Tg05": "GPU Thermal G5",
            "PCPC": "CPU Power", "PCPG": "GPU Power", "PSTR": "System Power", "VC0C": "CPU Voltage"
        ]
        return names[key] ?? key
    }

    private static func hidSensorName(_ name: String) -> String {
        if name.hasPrefix("pACC MTR Temp") { return "CPU Performance Cluster " + name.replacingOccurrences(of: "pACC MTR Temp", with: "") }
        if name.hasPrefix("eACC MTR Temp") { return "CPU Efficiency Cluster " + name.replacingOccurrences(of: "eACC MTR Temp", with: "") }
        if name.hasPrefix("GPU MTR Temp") { return "GPU " + name.replacingOccurrences(of: "GPU MTR Temp", with: "") }
        if name.hasPrefix("SOC MTR Temp") { return "SoC " + name.replacingOccurrences(of: "SOC MTR Temp", with: "") }
        if name.hasPrefix("PMU tdie") { return "SoC Die Sensor " + name.replacingOccurrences(of: "PMU tdie", with: "") }
        return name
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int = 0
        var size = MemoryLayout<Int>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
    }

    private static func run(_ executable: String, _ arguments: [String]) -> String? {
        guard let data = runData(executable, arguments) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func runData(_ executable: String, _ arguments: [String]) -> Data? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }
}
