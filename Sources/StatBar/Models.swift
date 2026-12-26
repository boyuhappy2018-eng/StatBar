import Foundation

struct CPUCoreSample: Identifiable, Hashable {
    let id: Int
    let usage: Double
    let kind: CoreKind

    enum CoreKind: String {
        case efficiency = "E"
        case performance = "P"
        case unknown = ""
    }
}

struct ProcessSample: Identifiable, Hashable {
    let id: Int
    let name: String
    let cpu: Double
    let memoryBytes: UInt64
}

struct MemorySample: Hashable {
    var total: UInt64 = 0
    var app: UInt64 = 0
    var used: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0
    var swapUsed: UInt64 = 0
    var usagePercent: Double = 0
    var pressureLevel: Int = 1
}

struct DiskSample: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    let total: UInt64
    let free: UInt64
    let removable: Bool
    let smartStatus: String?
}

struct NetworkInterfaceInfo: Identifiable, Hashable {
    let id: String
    let ipv4: String?
    let ipv6: String?
    let isPrimary: Bool
    let isRunning: Bool
}

struct NetworkSample: Hashable {
    var interface = "—"
    var wifiName: String?
    var privateAddress = "—"
    var downloadPerSecond: Double = 0
    var uploadPerSecond: Double = 0
    var totalReceived: UInt64 = 0
    var totalSent: UInt64 = 0
    var online = false
    var availableInterfaces = [NetworkInterfaceInfo]()
}

struct BatterySample: Hashable {
    var percent: Double = 0
    var isCharging = false
    var isCharged = false
    var isOnACPower = false
    var timeRemainingMinutes: Int?
    var cycleCount: Int?
    var healthPercent: Double?
    var powerSource = "Unknown"
    var amperage: Double?
    var voltage: Double?
    var powerWatts: Double?
}

struct BluetoothBattery: Identifiable, Hashable {
    let id: String
    let name: String
    let percent: Int
}

enum SensorKind: String, CaseIterable {
    case temperature = "Temperature"
    case power = "Power"
    case voltage = "Voltage"
    case current = "Current"
    case frequency = "Frequency"
    case other = "Other"
}

struct SensorSample: Identifiable, Hashable {
    let id: String
    let key: String
    let name: String
    let value: Double
    let kind: SensorKind
    let unit: String
}

struct FanSample: Identifiable, Hashable, Codable {
    let id: Int
    let name: String
    let currentRPM: Double
    let minimumRPM: Double
    let maximumRPM: Double
    let targetRPM: Double
    let isForced: Bool
}

struct GPUInfo: Hashable {
    var utilization: Double?
    var rendererUtilization: Double?
    var tilerUtilization: Double?
    var memoryBytes: UInt64?
    var name: String = "Apple GPU"
}

struct WeatherSample: Hashable {
    var temperature: Double?
    var apparentTemperature: Double?
    var humidity: Double?
    var windSpeed: Double?
    var precipitation: Double?
    var weatherCode: Int?
    var timeZoneIdentifier: String?
    var updatedAt: Date?
    var error: String?
    var hourly = [HourlyWeather]()
    var daily = [DailyWeather]()
}

struct GeocodingCity: Identifiable, Hashable {
    let id: String
    let name: String
    let region: String
    let country: String
    let latitude: Double
    let longitude: Double

    var displayLabel: String {
        [name, region, country].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct HourlyWeather: Identifiable, Hashable {
    let id = UUID()
    let date: Date
    let temperature: Double
    let precipitationChance: Double
    let weatherCode: Int
}

struct DailyWeather: Identifiable, Hashable {
    let id = UUID()
    let date: Date
    let low: Double
    let high: Double
    let precipitationChance: Double
    let uvIndex: Double
    let weatherCode: Int
    let sunrise: Date?
    let sunset: Date?
}

struct HistoryPoint: Identifiable, Hashable {
    let id = UUID()
    let date: Date
    let value: Double
}

struct WorldClock: Identifiable, Hashable, Codable {
    let id: UUID
    var name: String
    var timeZoneID: String

    init(id: UUID = UUID(), name: String, timeZoneID: String) {
        self.id = id
        self.name = name
        self.timeZoneID = timeZoneID
    }
}

struct FanCurvePoint: Identifiable, Hashable, Codable {
    var id = UUID()
    var temperature: Double
    var percent: Double
}

enum AppTheme: String, CaseIterable, Codable, Identifiable {
    case frostGlass
    case midnightObsidian
    case auroraMesh
    case warmPaper
    case solarAmber
    case terminalMono

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .frostGlass: return "Frost Glass"
        case .midnightObsidian: return "Midnight Obsidian"
        case .auroraMesh: return "Aurora Mesh"
        case .warmPaper: return "Warm Paper"
        case .solarAmber: return "Solar Amber"
        case .terminalMono: return "Terminal Mono"
        }
    }

    var subtitle: String {
        switch self {
        case .frostGlass: return "Native macOS glass"
        case .midnightObsidian: return "Dark OLED · cyan"
        case .auroraMesh: return "Ambient gradient glass"
        case .warmPaper: return "Ivory light editorial"
        case .solarAmber: return "Warm dark amber"
        case .terminalMono: return "Emerald console mono"
        }
    }
}

enum InterfaceLayout: String, CaseIterable, Codable, Identifiable {
    case standard
    case compactHUD
    case telemetryGrid

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "Standard Sidebar"
        case .compactHUD: return "Compact HUD"
        case .telemetryGrid: return "Telemetry Cockpit"
        }
    }

    var subtitle: String {
        switch self {
        case .standard: return "Classic sidebar + balanced cards"
        case .compactHUD: return "Slim top-tabbed popover view"
        case .telemetryGrid: return "Wide cockpit with live dial rings"
        }
    }

    var windowSize: CGSize {
        switch self {
        case .standard: return CGSize(width: 668, height: 700)
        case .compactHUD: return CGSize(width: 506, height: 620)
        case .telemetryGrid: return CGSize(width: 790, height: 720)
        }
    }
}

enum MenuBarStyle: String, CaseIterable, Codable, Identifiable {
    case stacked
    case capsule
    case clean

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .stacked: return "Compact Stacked"
        case .capsule: return "Capsule Pill"
        case .clean: return "Clean Inline"
        }
    }
}

struct AppSettings: Codable, Hashable {
    var refreshInterval = 2.0
    var showTemperatureInMenu = true
    var showFanInMenu = true
    var showCPUInMenu = false
    var showNetworkInMenu = false
    var menuBarStyle: MenuBarStyle = .stacked
    var theme: AppTheme = .frostGlass
    var layout: InterfaceLayout = .standard
    var launchAtLogin = false
    var autoCheckUpdates = true
    var skippedUpdateVersion: String?
    var weatherName = "Shanghai"
    var weatherLatitude = 31.2304
    var weatherLongitude = 121.4737
    var fetchPublicIP = false
    var cpuAlertPercent = 90.0
    var temperatureAlertCelsius = 90.0
    var batteryAlertPercent = 15.0
    var diskFreeAlertPercent = 10.0
    var rulesEnabled = true
    var curveEnabled = false
    var fanCurve = [
        FanCurvePoint(temperature: 45, percent: 0),
        FanCurvePoint(temperature: 65, percent: 55),
        FanCurvePoint(temperature: 80, percent: 100)
    ]
    var worldClocks = [
        WorldClock(name: "Shanghai", timeZoneID: "Asia/Shanghai"),
        WorldClock(name: "UTC", timeZoneID: "UTC"),
        WorldClock(name: "San Francisco", timeZoneID: "America/Los_Angeles")
    ]

    init() {}

    // Backward-compatible decoder so v1.0.0 settings migrate seamlessly to v1.1+.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        refreshInterval = try c.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? d.refreshInterval
        showTemperatureInMenu = try c.decodeIfPresent(Bool.self, forKey: .showTemperatureInMenu) ?? d.showTemperatureInMenu
        showFanInMenu = try c.decodeIfPresent(Bool.self, forKey: .showFanInMenu) ?? d.showFanInMenu
        showCPUInMenu = try c.decodeIfPresent(Bool.self, forKey: .showCPUInMenu) ?? d.showCPUInMenu
        showNetworkInMenu = try c.decodeIfPresent(Bool.self, forKey: .showNetworkInMenu) ?? d.showNetworkInMenu
        menuBarStyle = try c.decodeIfPresent(MenuBarStyle.self, forKey: .menuBarStyle) ?? d.menuBarStyle
        theme = try c.decodeIfPresent(AppTheme.self, forKey: .theme) ?? d.theme
        layout = try c.decodeIfPresent(InterfaceLayout.self, forKey: .layout) ?? d.layout
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? d.autoCheckUpdates
        skippedUpdateVersion = try c.decodeIfPresent(String.self, forKey: .skippedUpdateVersion)
        weatherName = try c.decodeIfPresent(String.self, forKey: .weatherName) ?? d.weatherName
        weatherLatitude = try c.decodeIfPresent(Double.self, forKey: .weatherLatitude) ?? d.weatherLatitude
        weatherLongitude = try c.decodeIfPresent(Double.self, forKey: .weatherLongitude) ?? d.weatherLongitude
        fetchPublicIP = try c.decodeIfPresent(Bool.self, forKey: .fetchPublicIP) ?? d.fetchPublicIP
        cpuAlertPercent = try c.decodeIfPresent(Double.self, forKey: .cpuAlertPercent) ?? d.cpuAlertPercent
        temperatureAlertCelsius = try c.decodeIfPresent(Double.self, forKey: .temperatureAlertCelsius) ?? d.temperatureAlertCelsius
        batteryAlertPercent = try c.decodeIfPresent(Double.self, forKey: .batteryAlertPercent) ?? d.batteryAlertPercent
        diskFreeAlertPercent = try c.decodeIfPresent(Double.self, forKey: .diskFreeAlertPercent) ?? d.diskFreeAlertPercent
        rulesEnabled = try c.decodeIfPresent(Bool.self, forKey: .rulesEnabled) ?? d.rulesEnabled
        curveEnabled = try c.decodeIfPresent(Bool.self, forKey: .curveEnabled) ?? d.curveEnabled
        fanCurve = try c.decodeIfPresent([FanCurvePoint].self, forKey: .fanCurve) ?? d.fanCurve
        worldClocks = try c.decodeIfPresent([WorldClock].self, forKey: .worldClocks) ?? d.worldClocks
    }
}

extension Double {
    var clampedPercent: Double { min(100, max(0, self)) }
}

enum Formatters {
    static let bytes: ByteCountFormatter = {
        let value = ByteCountFormatter()
        value.countStyle = .memory
        value.allowedUnits = [.useGB, .useMB, .useKB]
        value.includesUnit = true
        return value
    }()

    static let diskBytes: ByteCountFormatter = {
        let value = ByteCountFormatter()
        value.countStyle = .file
        value.allowedUnits = [.useTB, .useGB, .useMB, .useKB]
        value.includesUnit = true
        return value
    }()

    static let rate: ByteCountFormatter = {
        let value = ByteCountFormatter()
        value.countStyle = .decimal
        value.allowedUnits = [.useGB, .useMB, .useKB, .useBytes]
        value.includesUnit = true
        return value
    }()

    static func byteString(_ value: UInt64) -> String {
        bytes.string(fromByteCount: Int64(clamping: value))
    }

    static func diskByteString(_ value: UInt64) -> String {
        diskBytes.string(fromByteCount: Int64(clamping: value))
    }

    static func rateString(_ value: Double) -> String {
        let safe = value.isFinite ? max(0, value) : 0
        return "\(rate.string(fromByteCount: Int64(clamping: UInt64(safe))))/s"
    }

    static func compactRateString(_ bytesPerSec: Double) -> String {
        let safe = bytesPerSec.isFinite ? max(0, bytesPerSec) : 0
        if safe >= 1_000_000_000 { return String(format: "%.1fG", safe / 1_000_000_000) }
        if safe >= 1_000_000 { return String(format: "%.1fM", safe / 1_000_000) }
        if safe >= 1_000 { return String(format: "%.0fK", safe / 1_000) }
        return String(format: "%.0fB", safe)
    }
}
