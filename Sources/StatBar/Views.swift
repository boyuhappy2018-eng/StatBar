import Charts
import SwiftUI

private enum DashboardTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case cpu = "CPU & GPU"
    case storage = "Memory & Disks"
    case network = "Network"
    case sensors = "Sensors & Fans"
    case power = "Power"
    case time = "Time & Weather"
    case settings = "Settings"

    var id: String { rawValue }
    var shortName: String {
        switch self {
        case .overview: return "Home"
        case .cpu: return "CPU"
        case .storage: return "Mem"
        case .network: return "Net"
        case .sensors: return "Fans"
        case .power: return "Power"
        case .time: return "Time"
        case .settings: return "Prefs"
        }
    }
    var icon: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.50percent"
        case .cpu: return "cpu"
        case .storage: return "memorychip"
        case .network: return "network"
        case .sensors: return "fan"
        case .power: return "battery.75percent"
        case .time: return "clock"
        case .settings: return "gearshape"
        }
    }
}

struct DashboardView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var settings: SettingsStore
    @ObservedObject var fanController: FanController
    @ObservedObject var rules: RuleEngine
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var updater: UpdateManager
    @State private var tab: DashboardTab

    init(monitor: SystemMonitor, settings: SettingsStore, fanController: FanController,
         rules: RuleEngine, calendar: CalendarStore, updater: UpdateManager,
         initialTab: String = "overview") {
        self.monitor = monitor
        self.settings = settings
        self.fanController = fanController
        self.rules = rules
        self.calendar = calendar
        self.updater = updater
        let selected: DashboardTab
        switch initialTab {
        case "cpu": selected = .cpu
        case "storage": selected = .storage
        case "network": selected = .network
        case "sensors": selected = .sensors
        case "power": selected = .power
        case "time": selected = .time
        case "settings": selected = .settings
        default: selected = .overview
        }
        _tab = State(initialValue: selected)
    }

    private var spec: VisualThemeSpec { VisualThemeSpec.spec(for: settings.value.theme) }
    private var layout: InterfaceLayout { settings.value.layout }

    var body: some View {
        let size = layout.windowSize
        ZStack {
            ThemeBackdropView(spec: spec)
            VStack(spacing: 0) {
                header
                if updater.shouldShowBanner, let release = updater.availableRelease {
                    UpdateBannerView(release: release, updater: updater, onOpenSettings: { tab = .settings })
                }
                if layout == .compactHUD {
                    compactTabBar
                    Divider()
                    contentScroll
                } else {
                    HStack(spacing: 0) {
                        sidebar
                        Divider()
                        contentScroll
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .tint(spec.accent)
        .environment(\.themeSpec, spec)
        .environment(\.locale, Locale(identifier: "en_US"))
        .preferredColorScheme(spec.preferredColorScheme)
        .fontDesign(spec.useMonospace ? .monospaced : .default)
    }

    private var contentScroll: some View {
        ScrollView {
            Group {
                switch tab {
                case .overview: OverviewView(monitor: monitor, settings: settings, layout: layout)
                case .cpu: CPUView(monitor: monitor, layout: layout)
                case .storage: StorageView(monitor: monitor)
                case .network: NetworkView(monitor: monitor)
                case .sensors: SensorsFansView(monitor: monitor, settings: settings, controller: fanController)
                case .power: PowerView(monitor: monitor)
                case .time: TimeWeatherView(monitor: monitor, settings: settings, calendar: calendar)
                case .settings: SettingsView(monitor: monitor, settings: settings, controller: fanController, rules: rules, calendar: calendar, updater: updater)
                }
            }
            .padding(layout == .compactHUD ? 12 : 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("StatBar").font(.headline)
                    Text("v\(updater.currentVersion)")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(spec.accent.opacity(0.16), in: Capsule())
                        .foregroundStyle(spec.accent)
                }
                Text("\(settings.value.theme.displayName) · \(layout.displayName)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()

            // Quick visual theme menu right in the header.
            Menu {
                Section("Visual Theme") {
                    ForEach(AppTheme.allCases) { item in
                        Button {
                            settings.value.theme = item
                        } label: {
                            HStack {
                                Text(item.displayName)
                                if settings.value.theme == item { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
                Section("Interface Layout") {
                    ForEach(InterfaceLayout.allCases) { item in
                        Button {
                            settings.value.layout = item
                        } label: {
                            HStack {
                                Text(item.displayName)
                                if settings.value.layout == item { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "paintbrush.pointed")
                    .foregroundStyle(spec.accent)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Switch Theme & Layout")

            if let updated = monitor.lastUpdated {
                Text(updated, style: .time).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Button { monitor.sampleNow(forceFans: true) } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Refresh Now")
        }
        .padding(.horizontal, 14)
        .frame(height: 54)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var compactTabBar: some View {
        HStack(spacing: 3) {
            ForEach(DashboardTab.allCases) { item in
                Button { tab = item } label: {
                    VStack(spacing: 2) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: item.icon).font(.system(size: 12))
                            if item == .settings && updater.availableRelease != nil {
                                Circle().fill(.orange).frame(width: 5, height: 5).offset(x: 4, y: -2)
                            }
                        }
                        Text(item.shortName)
                            .font(.system(size: 9.5, weight: tab == item ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(tab == item ? spec.accent : .secondary)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(tab == item ? spec.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(spec.sidebarBackground)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(DashboardTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.icon)
                            .foregroundStyle(tab == item ? spec.accent : .secondary)
                            .frame(width: 17)
                        Text(item.rawValue).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 4)
                        if item == .settings && updater.availableRelease != nil {
                            Circle().fill(.orange).frame(width: 7, height: 7)
                        } else if item == .sensors && fanController.helperNeedsUpdate {
                            Circle().fill(.yellow).frame(width: 7, height: 7)
                        }
                    }
                    .font(.system(size: 12, weight: tab == item ? .semibold : .regular))
                    .foregroundStyle(tab == item ? .primary : .secondary)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 33, alignment: .leading)
                    .background(tab == item ? spec.accent.opacity(0.15) : .clear,
                                in: RoundedRectangle(cornerRadius: max(5, spec.cornerRadius - 3)))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(monitor.network.online ? spec.accent : Color.secondary).frame(width: 6, height: 6)
                Text(monitor.network.online ? "Online · \(monitor.network.interface)" : "Offline")
                    .lineLimit(1)
            }
            .font(.caption2).foregroundStyle(.secondary).padding(8)
        }
        .padding(8)
        .frame(width: 186)
        .background(spec.sidebarBackground)
    }
}

private struct UpdateBannerView: View {
    let release: ReleaseInfo
    @ObservedObject var updater: UpdateManager
    let onOpenSettings: () -> Void
    @Environment(\.themeSpec) private var spec

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(spec.accent)
                .font(.system(size: 16))
            VStack(alignment: .leading, spacing: 1) {
                Text("StatBar \(release.version) is available")
                    .font(.caption.weight(.semibold))
                Text(statusSubtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if case .downloading(let progress, _) = updater.phase {
                ProgressView(value: progress).frame(width: 72)
                Button("Cancel") { updater.cancelActiveOperation() }.font(.caption2)
            } else if updater.phase.isBusy {
                ProgressView().controlSize(.small)
            } else {
                Button("Details") { onOpenSettings() }.font(.caption)
                Button("Update") { updater.downloadAndInstall(release) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button { updater.bannerDismissed = true } label: {
                    Image(systemName: "xmark").font(.caption2)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(spec.accent.opacity(0.14))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var statusSubtitle: String {
        switch updater.phase {
        case .downloading(let p, _): return String(format: "Downloading update… %.0f%%", p * 100)
        case .verifying: return "Verifying SHA-256 checksum…"
        case .installing: return "Preparing update & relaunching…"
        case .error(let msg): return msg
        default: return release.title
        }
    }
}

private struct OverviewView: View {
    private enum OverviewChartKind: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case temperature = "Temp"
        case memory = "Memory"
        case network = "Network"
        var id: String { rawValue }
    }

    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var settings: SettingsStore
    let layout: InterfaceLayout
    @State private var chartKind: OverviewChartKind = .cpu
    @Environment(\.themeSpec) private var spec

    private var gridColumns: [GridItem] {
        let count = layout == .telemetryGrid ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Live Overview", subtitle: ProcessInfo.processInfo.hostName)

            if layout == .telemetryGrid {
                HStack(spacing: 10) {
                    CircularGaugeView(
                        title: "CPU",
                        valueText: String(format: "%.0f%%", monitor.cpuUsage),
                        subtitle: monitor.loadAverages.first.map { String(format: "Load %.2f", $0) } ?? "Active",
                        progress: monitor.cpuUsage / 100,
                        tint: spec.accent,
                        icon: "cpu"
                    )
                    CircularGaugeView(
                        title: "Memory",
                        valueText: String(format: "%.0f%%", monitor.memory.usagePercent),
                        subtitle: Formatters.byteString(monitor.memory.used),
                        progress: monitor.memory.usagePercent / 100,
                        tint: memoryPressureColor(monitor.memory.pressureLevel, defaultTint: spec.secondaryAccent),
                        icon: "memorychip"
                    )
                    CircularGaugeView(
                        title: "Peak Temp",
                        valueText: monitor.hottestTemperature.map { String(format: "%.0f°", $0) } ?? "—",
                        subtitle: "\(monitor.sensors.filter { $0.kind == .temperature }.count) sensors",
                        progress: min(1, (monitor.hottestTemperature ?? 0) / 105),
                        tint: temperatureColor(monitor.hottestTemperature, defaultTint: spec.accent),
                        icon: "thermometer.medium"
                    )
                    CircularGaugeView(
                        title: "GPU",
                        valueText: monitor.gpu.utilization.map { String(format: "%.0f%%", $0) } ?? "—",
                        subtitle: monitor.gpu.name,
                        progress: (monitor.gpu.utilization ?? 0) / 100,
                        tint: spec.secondaryAccent,
                        icon: "square.3.layers.3d"
                    )
                }
            }

            LazyVGrid(columns: gridColumns, spacing: 10) {
                if layout != .telemetryGrid {
                    MetricCard(title: "CPU", value: String(format: "%.0f%%", monitor.cpuUsage), icon: "cpu", tint: spec.accent,
                               detail: monitor.loadAverages.first.map { String(format: "Load %.2f", $0) } ?? "")
                    MetricCard(title: "Memory Use", value: String(format: "%.0f%%", monitor.memory.usagePercent), icon: "memorychip",
                               tint: memoryPressureColor(monitor.memory.pressureLevel, defaultTint: spec.accent),
                               detail: "\(memoryPressureName(monitor.memory.pressureLevel)) · \(Formatters.byteString(monitor.memory.used))")
                    MetricCard(title: "Peak Temperature", value: monitor.hottestTemperature.map { String(format: "%.1f°C", $0) } ?? "—",
                               icon: "thermometer.medium", tint: temperatureColor(monitor.hottestTemperature, defaultTint: spec.accent),
                               detail: "\(monitor.sensors.filter { $0.kind == .temperature }.count) temperature sensors")
                }
                MetricCard(title: "Fans",
                           value: monitor.fans.isEmpty ? "No Fans" : monitor.fans.map { "\(Int($0.currentRPM))" }.joined(separator: " / ") + " RPM",
                           icon: "fan", tint: spec.accent,
                           detail: monitor.fans.contains(where: { $0.isForced }) ? "Manual Control" : "System Automatic")
                MetricCard(title: "Download", value: Formatters.rateString(monitor.network.downloadPerSecond), icon: "arrow.down", tint: spec.accent,
                           detail: monitor.network.wifiName ?? monitor.network.interface)
                MetricCard(title: "Upload", value: Formatters.rateString(monitor.network.uploadPerSecond), icon: "arrow.up", tint: spec.secondaryAccent,
                           detail: monitor.network.privateAddress)
                if let battery = monitor.battery {
                    MetricCard(title: "Battery", value: String(format: "%.0f%%", battery.percent),
                               icon: battery.isCharging ? "battery.100percent.bolt" : "battery.75percent",
                               tint: battery.percent < 20 ? .red : spec.accent,
                               detail: batterySummaryDetail(battery))
                }
                if layout == .telemetryGrid, let rootDisk = monitor.disks.first(where: { $0.path == "/" }) {
                    MetricCard(title: rootDisk.name,
                               value: Formatters.diskByteString(rootDisk.free),
                               icon: "internaldrive", tint: spec.accent,
                               detail: "Free of \(Formatters.diskByteString(rootDisk.total))")
                }
                MetricCard(title: settings.value.weatherName,
                           value: monitor.weather.temperature.map { String(format: "%.1f°C", $0) } ?? "—",
                           icon: weatherIcon(monitor.weather.weatherCode), tint: spec.secondaryAccent,
                           detail: monitor.weather.apparentTemperature.map { String(format: "Feels Like %.1f°C", $0) } ?? monitor.weather.error ?? "Weather")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(monitor.historySpanLabel).font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker("", selection: $chartKind) {
                        ForEach(OverviewChartKind.allCases) { item in Text(item.rawValue).tag(item) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: layout == .compactHUD ? 190 : 230)
                }
                switch chartKind {
                case .cpu:
                    HistoryChart(points: monitor.cpuHistory, color: spec.accent, domain: 0...100, label: "CPU %")
                        .frame(height: 95)
                case .temperature:
                    HistoryChart(points: monitor.temperatureHistory, color: .orange, domain: 20...105, label: "Temp °C")
                        .frame(height: 95)
                case .memory:
                    HistoryChart(points: monitor.memoryHistory, color: spec.secondaryAccent, domain: 0...100, label: "Memory %")
                        .frame(height: 95)
                case .network:
                    NetworkHistoryChart(
                        downPoints: monitor.networkDownHistory,
                        upPoints: monitor.networkUpHistory,
                        downColor: spec.accent,
                        upColor: spec.secondaryAccent,
                        showYAxis: false
                    )
                    .frame(height: 95)
                }
            }
            .themedCard()
        }
    }

    private func batterySummaryDetail(_ b: BatterySample) -> String {
        if b.isCharging {
            return b.powerWatts.map { String(format: "Charging · %.1f W", $0) } ?? "Charging"
        }
        if b.isOnACPower {
            return b.isCharged ? "Fully Charged (AC)" : "On AC Power"
        }
        return b.powerWatts.map { String(format: "Discharging · %.1f W", $0) } ?? b.powerSource
    }
}

private struct CPUView: View {
    private enum ProcessSort: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case memory = "Memory"
        var id: String { rawValue }
    }

    @ObservedObject var monitor: SystemMonitor
    let layout: InterfaceLayout
    @State private var processSort: ProcessSort = .cpu
    @Environment(\.themeSpec) private var spec

    private var coreColumns: [GridItem] {
        let count = layout == .compactHUD ? 3 : (layout == .telemetryGrid ? 5 : 4)
        return Array(repeating: GridItem(.flexible(), spacing: 6), count: count)
    }

    private var sortedProcesses: [ProcessSample] {
        switch processSort {
        case .cpu: return monitor.topProcesses.sorted { $0.cpu > $1.cpu }
        case .memory: return monitor.topProcesses.sorted { $0.memoryBytes > $1.memoryBytes }
        }
    }

    var body: some View {
        let eCores = monitor.cpuCores.filter { $0.kind == .efficiency }
        let pCores = monitor.cpuCores.filter { $0.kind == .performance }
        let eAvg = eCores.isEmpty ? nil : eCores.map(\.usage).reduce(0, +) / Double(eCores.count)
        let pAvg = pCores.isEmpty ? nil : pCores.map(\.usage).reduce(0, +) / Double(pCores.count)

        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("CPU & GPU", subtitle: "Per-core activity, E/P cluster averages, and active processes")
            HStack(spacing: 10) {
                MetricCard(title: "Total CPU", value: String(format: "%.1f%%", monitor.cpuUsage), icon: "cpu", tint: spec.accent,
                           detail: "Uptime \(duration(monitor.uptime))")
                MetricCard(title: monitor.gpu.name,
                           value: monitor.gpu.utilization.map { String(format: "%.0f%%", $0) } ?? "Unavailable",
                           icon: "square.3.layers.3d", tint: spec.secondaryAccent,
                           detail: gpuDetail)
            }
            HistoryChart(points: monitor.cpuHistory, color: spec.accent, domain: 0...100, label: "CPU %")
                .frame(height: 115).themedCard()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Logical Cores (\(monitor.cpuCores.count))").font(.subheadline.weight(.semibold))
                    Spacer()
                    if let pAvg, let eAvg {
                        Text(String(format: "P(%d) %.0f%% · E(%d) %.0f%%", pCores.count, pAvg, eCores.count, eAvg))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: coreColumns, spacing: 8) {
                    ForEach(monitor.cpuCores) { core in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(core.kind.rawValue)\(core.id)")
                                    .foregroundStyle(core.kind == .performance ? spec.accent : spec.secondaryAccent)
                                Spacer()
                                Text("\(Int(core.usage))%")
                            }
                            .font(.caption2.monospacedDigit())
                            ProgressView(value: core.usage, total: 100)
                                .tint(core.kind == .performance ? spec.accent : spec.secondaryAccent)
                        }
                    }
                }
            }.themedCard()

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Active Processes").font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker("Sort", selection: $processSort) {
                        ForEach(ProcessSort.allCases) { item in Text(item.rawValue).tag(item) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 128)
                }
                ForEach(sortedProcesses.prefix(10)) { process in
                    HStack {
                        Text(process.name).lineLimit(1)
                        Spacer()
                        Text(String(format: "%.1f%%", process.cpu)).monospacedDigit().frame(width: 56, alignment: .trailing)
                        Text(Formatters.byteString(process.memoryBytes)).monospacedDigit().foregroundStyle(.secondary).frame(width: 76, alignment: .trailing)
                    }.font(.caption)
                }
            }.themedCard()
        }
    }

    private var gpuDetail: String {
        var parts = [String]()
        if let mem = monitor.gpu.memoryBytes { parts.append(Formatters.byteString(mem)) }
        if let r = monitor.gpu.rendererUtilization, let t = monitor.gpu.tilerUtilization {
            parts.append(String(format: "R %.0f%% · T %.0f%%", r, t))
        }
        return parts.isEmpty ? monitor.gpu.name : parts.joined(separator: " · ")
    }
}

private struct StorageView: View {
    @ObservedObject var monitor: SystemMonitor
    @Environment(\.themeSpec) private var spec

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Memory & Storage", subtitle: "Activity Monitor–aligned memory accounting, capacity, and live I/O")
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Memory Used").font(.headline)
                    Text(memoryPressureName(monitor.memory.pressureLevel))
                        .font(.caption)
                        .foregroundStyle(memoryPressureColor(monitor.memory.pressureLevel, defaultTint: spec.accent))
                    Spacer()
                    Text(String(format: "%.1f%%", monitor.memory.usagePercent)).monospacedDigit()
                }
                memoryBreakdownBar
                statGrid([
                    ("App Memory", Formatters.byteString(monitor.memory.app)),
                    ("Wired", Formatters.byteString(monitor.memory.wired)),
                    ("Compressed", Formatters.byteString(monitor.memory.compressed)),
                    ("Cached Files", Formatters.byteString(monitor.memory.cached)),
                    ("Total Used", "\(Formatters.byteString(monitor.memory.used)) / \(Formatters.byteString(monitor.memory.total))"),
                    ("Swap Used", Formatters.byteString(monitor.memory.swapUsed))
                ])
            }.themedCard()

            HStack(spacing: 10) {
                MetricCard(title: "Disk Read", value: Formatters.rateString(monitor.diskReadRate), icon: "arrow.down.to.line", tint: spec.accent, detail: "Physical Storage")
                MetricCard(title: "Disk Write", value: Formatters.rateString(monitor.diskWriteRate), icon: "arrow.up.to.line", tint: spec.secondaryAccent, detail: "Physical Storage")
            }

            ForEach(monitor.disks) { disk in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: disk.removable ? "externaldrive" : "internaldrive").foregroundStyle(spec.accent)
                        Text(disk.name).font(.headline)
                        Spacer()
                        if let smart = disk.smartStatus { Text("S.M.A.R.T. \(smart)").font(.caption2).foregroundStyle(.secondary) }
                    }
                    let used = disk.total - min(disk.total, disk.free)
                    ProgressView(value: Double(used), total: Double(max(1, disk.total)))
                        .tint(Double(disk.free) / Double(max(1, disk.total)) < 0.1 ? .red : spec.accent)
                    HStack {
                        Text("Used \(Formatters.diskByteString(used))")
                        Spacer()
                        Text("Available \(Formatters.diskByteString(disk.free)) / \(Formatters.diskByteString(disk.total))")
                    }.font(.caption).foregroundStyle(.secondary)
                }.themedCard()
            }
        }
    }

    private var memoryBreakdownBar: some View {
        let total = max(1.0, Double(monitor.memory.total))
        let appFrac = Double(monitor.memory.app) / total
        let wiredFrac = Double(monitor.memory.wired) / total
        let compFrac = Double(monitor.memory.compressed) / total
        let cachedFrac = Double(monitor.memory.cached) / total

        return VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geo in
                HStack(spacing: 1) {
                    Rectangle().fill(spec.accent).frame(width: max(0, geo.size.width * appFrac))
                    Rectangle().fill(Color.orange).frame(width: max(0, geo.size.width * wiredFrac))
                    Rectangle().fill(spec.secondaryAccent).frame(width: max(0, geo.size.width * compFrac))
                    Rectangle().fill(Color.secondary.opacity(0.35)).frame(width: max(0, geo.size.width * cachedFrac))
                    Spacer(minLength: 0)
                }
                .background(Color.primary.opacity(0.08))
                .clipShape(Capsule())
            }
            .frame(height: 8)
            HStack(spacing: 10) {
                legendDot("App", color: spec.accent)
                legendDot("Wired", color: .orange)
                legendDot("Compressed", color: spec.secondaryAccent)
                legendDot("Cached", color: .secondary.opacity(0.6))
            }.font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func legendDot(_ label: String, color: Color) -> some View {
        HStack(spacing: 4) { Circle().fill(color).frame(width: 6, height: 6); Text(label) }
    }
}

private struct NetworkView: View {
    @ObservedObject var monitor: SystemMonitor
    @Environment(\.themeSpec) private var spec

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Network", subtitle: "64-bit counters, primary interface routing, and live throughput")
            HStack(spacing: 10) {
                MetricCard(title: "Download", value: Formatters.rateString(monitor.network.downloadPerSecond), icon: "arrow.down.circle.fill", tint: spec.accent,
                           detail: "Session \(Formatters.diskByteString(monitor.network.totalReceived))")
                MetricCard(title: "Upload", value: Formatters.rateString(monitor.network.uploadPerSecond), icon: "arrow.up.circle.fill", tint: spec.secondaryAccent,
                           detail: "Session \(Formatters.diskByteString(monitor.network.totalSent))")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Throughput History").font(.subheadline.weight(.semibold))
                NetworkHistoryChart(
                    downPoints: monitor.networkDownHistory,
                    upPoints: monitor.networkUpHistory,
                    downColor: spec.accent,
                    upColor: spec.secondaryAccent,
                    showYAxis: true
                )
                .frame(height: 145)
                HStack(spacing: 14) {
                    Label("Download", systemImage: "arrow.down").foregroundStyle(spec.accent)
                    Label("Upload", systemImage: "arrow.up").foregroundStyle(spec.secondaryAccent)
                }.font(.caption)
            }.themedCard()

            VStack(alignment: .leading, spacing: 8) {
                infoRow("Active Interface", monitor.network.interface)
                infoRow("Wi‑Fi", monitor.network.wifiName ?? "SSID unavailable (location permission may be required)")
                infoRow("Private IP", monitor.network.privateAddress)
                infoRow("Public IP", monitor.publicAddress ?? "Disabled in privacy mode")
                infoRow("Connectivity", monitor.network.online ? "Online" : "Offline")
            }.themedCard()

            if monitor.network.availableInterfaces.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Detected Active Interfaces").font(.subheadline.weight(.semibold))
                    ForEach(monitor.network.availableInterfaces) { iface in
                        HStack {
                            Text(iface.id).font(.caption.weight(.semibold))
                            if iface.isPrimary {
                                Text("Primary").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(spec.accent.opacity(0.18), in: Capsule())
                                    .foregroundStyle(spec.accent)
                            }
                            Spacer()
                            Text(iface.ipv4 ?? iface.ipv6 ?? "No IP").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }.themedCard()
            }
        }
    }
}

private struct SensorsFansView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var settings: SettingsStore
    @ObservedObject var controller: FanController
    @State private var sensorKind: SensorKind = .temperature
    @State private var sensorSearch = ""
    @State private var showFanWarning = false
    @Environment(\.themeSpec) private var spec

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Sensors & Fans", subtitle: "Apple Silicon HID + SMC telemetry with continuous thermal protection")
            if monitor.fans.isEmpty {
                Text("This Mac does not expose readable fans. This is expected on fanless models.")
                    .font(.caption).foregroundStyle(.secondary).themedCard()
            } else {
                if !controller.helperInstalled {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.shield").foregroundStyle(spec.accent)
                        Text("Manual control requires the local safety helper.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Enable Manual Control") { showFanWarning = true }
                            .buttonStyle(.borderedProminent)
                    }.themedCard()
                } else if controller.helperNeedsUpdate {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Fan helper update recommended").font(.caption.weight(.semibold))
                            Text("Upgrading adds continuous 95°C thermal failsafe during manual holds and full Apple Silicon auto-restore.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Update Helper") { controller.installHelper() }
                            .buttonStyle(.borderedProminent)
                            .disabled(controller.busy)
                    }.themedCard()
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Fan Control").font(.headline)
                        Spacer()
                        Button("All Automatic") { controller.restoreAutomatic() }.disabled(!controller.helperInstalled || controller.busy)
                    }
                    ForEach(monitor.fans) { fan in FanControlRow(fan: fan, controller: controller) }
                    Divider()
                    Toggle("Enable temperature fan curve (0% returns to automatic stop)", isOn: Binding(get: { settings.value.curveEnabled }, set: { value in
                        settings.value.curveEnabled = value
                        if value { controller.triggerCurveEvaluationNow() }
                        else { controller.restoreAutomatic() }
                    })).disabled(!controller.helperInstalled)

                    if settings.value.curveEnabled {
                        curvePreviewChart
                        ForEach(Array(settings.value.fanCurve.enumerated()), id: \.element.id) { index, _ in
                            HStack(spacing: 8) {
                                Stepper("\(Int(settings.value.fanCurve[index].temperature))°C", value: Binding(
                                    get: { settings.value.fanCurve[index].temperature },
                                    set: { newVal in
                                        let minT = index > 0 ? settings.value.fanCurve[index - 1].temperature + 5 : 30
                                        let maxT = index + 1 < settings.value.fanCurve.count ? settings.value.fanCurve[index + 1].temperature - 5 : 90
                                        settings.value.fanCurve[index].temperature = min(maxT, max(minT, newVal))
                                        controller.triggerCurveEvaluationNow()
                                    }
                                ), in: 30...90, step: 5)
                                .frame(width: 112)
                                Slider(value: Binding(
                                    get: { settings.value.fanCurve[index].percent },
                                    set: { settings.value.fanCurve[index].percent = $0 }
                                ), in: 0...100, step: 5) { editing in
                                    if !editing { controller.triggerCurveEvaluationNow() }
                                }
                                Text("\(Int(settings.value.fanCurve[index].percent))%").monospacedDigit().frame(width: 36, alignment: .trailing)
                            }.font(.caption)
                        }
                    }
                    if !controller.statusMessage.isEmpty { Text(controller.statusMessage).font(.caption).foregroundStyle(.secondary) }
                }.themedCard()
            }

            HStack(spacing: 8) {
                Picker("Type", selection: $sensorKind) {
                    ForEach(SensorKind.allCases.filter { $0 != .frequency && $0 != .other }, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.caption)
                TextField("Filter sensors…", text: $sensorSearch)
                    .textFieldStyle(.plain)
                    .font(.caption)
                if !sensorSearch.isEmpty {
                    Button { sensorSearch = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.caption)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(spec.cardBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(spec.cardBorder, lineWidth: 1))

            let filtered = monitor.sensors.filter { s in
                s.kind == sensorKind && (sensorSearch.isEmpty ||
                    s.name.localizedCaseInsensitiveContains(sensorSearch) ||
                    s.key.localizedCaseInsensitiveContains(sensorSearch))
            }
            VStack(alignment: .leading, spacing: 0) {
                if filtered.isEmpty { Text("No matching sensors found").font(.caption).foregroundStyle(.secondary).padding() }
                ForEach(filtered) { sensor in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) { Text(sensor.name); Text(sensor.key).font(.caption2).foregroundStyle(.tertiary) }
                        Spacer()
                        Text(String(format: sensor.kind == .temperature ? "%.1f %@" : "%.2f %@", sensor.value, sensor.unit)).monospacedDigit()
                    }.font(.caption).padding(.vertical, 6)
                    if sensor.id != filtered.last?.id { Divider() }
                }
            }.themedCard()
        }
        .alert("Enable Manual Fan Control", isPresented: $showFanWarning) {
            Button("Cancel", role: .cancel) {}
            Button("Install with Safeguards") { controller.installHelper() }
        } message: {
            Text("macOS will request administrator authorization. RPM stays within hardware limits; continuous 95°C thermal failsafe protects manual holds; control returns to the system after 45 seconds without a heartbeat.")
        }
    }

    private var curvePreviewChart: some View {
        let sorted = settings.value.fanCurve.sorted { $0.temperature < $1.temperature }
        return Chart {
            ForEach(sorted) { pt in
                LineMark(x: .value("Temp °C", pt.temperature), y: .value("Speed %", pt.percent))
                    .foregroundStyle(spec.accent)
                PointMark(x: .value("Temp °C", pt.temperature), y: .value("Speed %", pt.percent))
                    .foregroundStyle(spec.accent)
            }
            if let liveTemp = monitor.hottestTemperature {
                RuleMark(x: .value("Live", min(100, max(30, liveTemp))))
                    .foregroundStyle(.orange.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartXScale(domain: 30...100)
        .chartYScale(domain: 0...100)
        .frame(height: 85)
    }
}

private struct FanControlRow: View {
    let fan: FanSample
    @ObservedObject var controller: FanController
    @Environment(\.themeSpec) private var spec

    private var selectedRPM: Double {
        let reported = fan.targetRPM > 0 ? fan.targetRPM : max(fan.currentRPM, fan.minimumRPM)
        return min(fan.maximumRPM, max(fan.minimumRPM, controller.pendingRPM[fan.id] ?? reported))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label(fan.name, systemImage: "fan").font(.subheadline.weight(.semibold))
                Text(fan.isForced ? "Manual" : "Automatic").font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                    .background((fan.isForced ? spec.accent : Color.secondary).opacity(0.16), in: Capsule())
                Spacer()
                Text(verbatim: "\(Int(fan.currentRPM)) RPM").font(.caption.monospacedDigit())
                Button("Apply") { controller.setFan(fan, rpm: Int(selectedRPM)) }
                    .controlSize(.small)
                    .disabled(!controller.helperInstalled || controller.busy)
                Button("Auto") { controller.restoreAutomatic(fanID: fan.id) }
                    .controlSize(.small)
                    .disabled(!controller.helperInstalled || controller.busy)
            }
            HStack(spacing: 8) {
                Text(verbatim: "\(Int(fan.minimumRPM))").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { selectedRPM },
                    set: { controller.pendingRPM[fan.id] = ($0 / 50.0).rounded() * 50.0 }
                ), in: fan.minimumRPM...max(fan.minimumRPM + 1, fan.maximumRPM), onEditingChanged: { editing in
                    if !editing { controller.setFan(fan, rpm: Int(selectedRPM)) }
                }).disabled(!controller.helperInstalled || controller.busy)
                Text(verbatim: "\(Int(fan.maximumRPM))").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Text(verbatim: "\(Int(selectedRPM))").font(.caption.monospacedDigit()).frame(width: 44, alignment: .trailing)
            }
        }
    }
}

private struct PowerView: View {
    @ObservedObject var monitor: SystemMonitor
    @Environment(\.themeSpec) private var spec

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Battery & Power", subtitle: "Charge state, hardware health, cycles, and connected devices")
            if let battery = monitor.battery {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: battery.isCharging ? "battery.100percent.bolt" : "battery.75percent")
                            .font(.system(size: 34))
                            .foregroundStyle(battery.percent < 20 ? .red : spec.accent)
                        VStack(alignment: .leading) {
                            Text(String(format: "%.0f%%", battery.percent)).font(.title2.bold())
                            Text(batteryStatusLabel(battery)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let minutes = battery.timeRemainingMinutes {
                            Text("About \(minutes / 60) hr \(minutes % 60) min").font(.caption)
                        }
                    }
                    ProgressView(value: battery.percent, total: 100).tint(battery.percent < 20 ? .red : spec.accent)
                    statGrid([
                        ("Battery Health", battery.healthPercent.map { String(format: "%.1f%%", $0) } ?? "—"),
                        ("Cycle Count", battery.cycleCount.map(String.init) ?? "—"),
                        ("Voltage", battery.voltage.map { String(format: "%.2f V", $0) } ?? "—"),
                        ("Current", battery.amperage.map { String(format: "%+.2f A", $0) } ?? "—"),
                        ("Battery Power", batteryPowerLabel(battery)),
                        ("Source", battery.isOnACPower ? "AC Adapter" : battery.powerSource)
                    ])
                }.themedCard()
            } else {
                Text("No internal battery detected.").foregroundStyle(.secondary).themedCard()
            }
            if !monitor.bluetooth.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Bluetooth Devices").font(.headline)
                    ForEach(monitor.bluetooth) { device in
                        HStack {
                            Image(systemName: "headphones").foregroundStyle(spec.accent)
                            Text(device.name)
                            Spacer()
                            ProgressView(value: Double(device.percent), total: 100).frame(width: 100)
                            Text("\(device.percent)%").monospacedDigit().frame(width: 38)
                        }
                        .font(.caption)
                    }
                }.themedCard()
            }
        }
    }

    private func batteryStatusLabel(_ b: BatterySample) -> String {
        if b.isCharging { return "Charging" }
        if b.isCharged { return "Fully Charged" }
        if b.isOnACPower { return "On AC Power (Not Charging)" }
        return "Discharging"
    }

    private func batteryPowerLabel(_ b: BatterySample) -> String {
        guard let watts = b.powerWatts else { return "—" }
        if watts < 0.05 && b.isOnACPower { return "0.0 W (Idle)" }
        let direction = (b.amperage ?? 0) >= 0 ? "In" : "Out"
        return String(format: "%.1f W (%@)", watts, direction)
    }
}

private struct TimeWeatherView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var settings: SettingsStore
    @ObservedObject var calendar: CalendarStore
    @State private var addingClock = false
    @State private var newClockName = ""
    @State private var newClockTZ = "Europe/London"
    @Environment(\.themeSpec) private var spec

    private static let commonTimeZones = [
        ("Shanghai", "Asia/Shanghai"), ("Tokyo", "Asia/Tokyo"), ("Singapore", "Asia/Singapore"),
        ("Sydney", "Australia/Sydney"), ("London", "Europe/London"), ("Paris", "Europe/Paris"),
        ("New York", "America/New_York"), ("San Francisco", "America/Los_Angeles"), ("UTC", "UTC")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Time & Weather", subtitle: "Live world clocks, upcoming events, and timezone-aware weather")

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("World Clocks").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button { addingClock.toggle() } label: {
                        Label(addingClock ? "Done" : "Add Clock", systemImage: addingClock ? "checkmark" : "plus")
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }

                if addingClock {
                    HStack(spacing: 6) {
                        TextField("Label", text: $newClockName).textFieldStyle(.roundedBorder)
                        Picker("", selection: $newClockTZ) {
                            ForEach(Self.commonTimeZones, id: \.1) { item in
                                Text("\(item.0) (\(item.1))").tag(item.1)
                            }
                        }.frame(width: 170)
                        Button("Add") {
                            let fallback = Self.commonTimeZones.first(where: { $0.1 == newClockTZ })?.0 ?? newClockTZ
                            let name = newClockName.trimmingCharacters(in: .whitespaces).isEmpty ? fallback : newClockName
                            settings.value.worldClocks.append(WorldClock(name: name, timeZoneID: newClockTZ))
                            newClockName = ""
                            addingClock = false
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
                        ForEach(settings.value.worldClocks) { clock in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(clock.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    Spacer()
                                    if settings.value.worldClocks.count > 1 {
                                        Button {
                                            settings.value.worldClocks.removeAll { $0.id == clock.id }
                                        } label: {
                                            Image(systemName: "xmark").font(.system(size: 8))
                                        }
                                        .buttonStyle(.borderless)
                                        .foregroundStyle(.tertiary)
                                    }
                                }
                                Text(Self.formatClockTime(context.date, tzID: clock.timeZoneID))
                                    .font(.title3.monospacedDigit().weight(.semibold))
                                Text(Self.formatClockDate(context.date, tzID: clock.timeZoneID))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .themedCard()
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: weatherIcon(monitor.weather.weatherCode)).font(.system(size: 34)).foregroundStyle(spec.accent)
                    VStack(alignment: .leading) {
                        Text(settings.value.weatherName).font(.headline)
                        Text(monitor.weather.temperature.map { String(format: "%.1f°C", $0) } ?? "Weather Unavailable").font(.title2.bold())
                    }
                    Spacer()
                    Button { monitor.refreshWeather() } label: { Image(systemName: "arrow.clockwise") }
                }
                statGrid([
                    ("Feels Like", monitor.weather.apparentTemperature.map { String(format: "%.1f°C", $0) } ?? "—"),
                    ("Humidity", monitor.weather.humidity.map { String(format: "%.0f%%", $0) } ?? "—"),
                    ("Wind", monitor.weather.windSpeed.map { String(format: "%.1f km/h", $0) } ?? "—"),
                    ("Precipitation", monitor.weather.precipitation.map { String(format: "%.1f mm", $0) } ?? "—")
                ])
                Text("Weather data: Open‑Meteo · No tracking · No API key").font(.caption2).foregroundStyle(.secondary)
            }.themedCard()

            if !monitor.weather.hourly.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Next 24 Hours").font(.headline)
                    Chart(monitor.weather.hourly) { hour in
                        LineMark(x: .value("Time", hour.date), y: .value("Temperature", hour.temperature))
                            .foregroundStyle(spec.accent).interpolationMethod(.monotone)
                        AreaMark(x: .value("Time", hour.date), y: .value("Temperature", hour.temperature))
                            .foregroundStyle(spec.accent.opacity(0.14)).interpolationMethod(.monotone)
                    }.chartXAxis { AxisMarks(values: .stride(by: .hour, count: 6)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }.frame(height: 115)
                }.themedCard()
            }

            if !monitor.weather.daily.isEmpty {
                let targetTZ = monitor.weather.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text("7-Day Forecast").font(.headline); Spacer(); Text("Moon: \(moonPhase())").font(.caption).foregroundStyle(.secondary) }
                    ForEach(monitor.weather.daily) { day in
                        HStack {
                            Text(Self.formatWeekday(day.date, tz: targetTZ)).frame(width: 36, alignment: .leading)
                            Image(systemName: weatherIcon(day.weatherCode)).foregroundStyle(spec.accent).frame(width: 24)
                            Text("\(Int(day.precipitationChance))%").foregroundStyle(.secondary).frame(width: 38)
                            Spacer()
                            Text("\(Int(day.low))°").foregroundStyle(.secondary)
                            Text("\(Int(day.high))°").frame(width: 34, alignment: .trailing)
                            Text("UV \(Int(day.uvIndex))").foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                        }.font(.caption)
                    }
                    if let today = monitor.weather.daily.first, let sunrise = today.sunrise, let sunset = today.sunset {
                        HStack {
                            Label(Self.formatShortTime(sunrise, tz: targetTZ), systemImage: "sunrise")
                            Spacer()
                            Label(Self.formatShortTime(sunset, tz: targetTZ), systemImage: "sunset")
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                }.themedCard()
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack { Text("Next 7 Days").font(.headline); Spacer(); if calendar.authorization != "Allowed" { Button("Allow Calendar") { calendar.requestAccess() } } }
                if calendar.events.isEmpty { Text(calendar.authorization == "Allowed" ? "No upcoming events" : "Allow calendar access to show local events").font(.caption).foregroundStyle(.secondary) }
                ForEach(calendar.events.prefix(8)) { event in
                    HStack { Circle().fill(spec.accent).frame(width: 6, height: 6); Text(event.title).lineLimit(1); Spacer(); Text(event.allDay ? "All Day" : event.start.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary) }.font(.caption)
                }
            }.themedCard()
        }.onAppear { calendar.refresh() }
    }

    private static var timeFormatters: [String: DateFormatter] = [:]
    private static var dateFormatters: [String: DateFormatter] = [:]

    private static func formatClockTime(_ date: Date, tzID: String) -> String {
        if let cached = timeFormatters[tzID] { return cached.string(from: date) }
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: tzID); f.dateFormat = "HH:mm:ss"
        timeFormatters[tzID] = f
        return f.string(from: date)
    }

    private static func formatClockDate(_ date: Date, tzID: String) -> String {
        if let cached = dateFormatters[tzID] { return cached.string(from: date) }
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: tzID); f.dateStyle = .medium
        dateFormatters[tzID] = f
        return f.string(from: date)
    }

    private static func formatWeekday(_ date: Date, tz: TimeZone) -> String {
        let f = DateFormatter(); f.timeZone = tz; f.dateFormat = "EEE"; return f.string(from: date)
    }

    private static func formatShortTime(_ date: Date, tz: TimeZone) -> String {
        let f = DateFormatter(); f.timeZone = tz; f.timeStyle = .short; f.dateStyle = .none; return f.string(from: date)
    }

    private func moonPhase() -> String {
        let reference = Date(timeIntervalSince1970: 947_182_440)
        let cycle = 29.53058867
        var age = (Date().timeIntervalSince(reference) / 86_400).truncatingRemainder(dividingBy: cycle)
        if age < 0 { age += cycle }
        switch age { case 0..<1.85: return "New Moon"; case 1.85..<5.54: return "Waxing Crescent"; case 5.54..<9.23: return "First Quarter"; case 9.23..<12.92: return "Waxing Gibbous"; case 12.92..<16.61: return "Full Moon"; case 16.61..<20.30: return "Waning Gibbous"; case 20.30..<23.99: return "Last Quarter"; case 23.99..<27.68: return "Waning Crescent"; default: return "New Moon" }
    }
}

private struct SettingsView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var settings: SettingsStore
    @ObservedObject var controller: FanController
    @ObservedObject var rules: RuleEngine
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var updater: UpdateManager
    @State private var showFanWarning = false
    @State private var cityQuery = ""
    @State private var cityResults = [GeocodingCity]()
    @State private var searchingCity = false
    @Environment(\.themeSpec) private var spec

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Settings", subtitle: "Appearance, layouts, updates, menu bar, alerts, and safety")

            // 1. Visual Theme & Interface Layout Picker
            VStack(alignment: .leading, spacing: 10) {
                Text("Visual Theme").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], spacing: 8) {
                    ForEach(AppTheme.allCases) { item in
                        let preview = VisualThemeSpec.spec(for: item)
                        let selected = settings.value.theme == item
                        Button { settings.value.theme = item } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 4) {
                                    ForEach(Array(preview.previewColors.enumerated()), id: \.offset) { _, color in
                                        Circle().fill(color).frame(width: 14, height: 14)
                                            .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
                                    }
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(spec.accent).font(.caption)
                                    }
                                }
                                Text(item.displayName).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                Text(item.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected ? spec.accent.opacity(0.14) : Color.primary.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? spec.accent : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().padding(.vertical, 2)
                Text("Interface Layout").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 125), spacing: 8)], spacing: 8) {
                    ForEach(InterfaceLayout.allCases) { item in
                        let selected = settings.value.layout == item
                        Button { settings.value.layout = item } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(item.displayName).font(.caption.weight(.semibold)).foregroundStyle(.primary)
                                    Spacer()
                                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(spec.accent).font(.caption) }
                                }
                                Text(item.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected ? spec.accent.opacity(0.14) : Color.primary.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? spec.accent : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }.themedCard()

            // 2. Software Updates (Built-in checker + in-app installer)
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("Software Updates", systemImage: "arrow.triangle.2.circlepath.circle").font(.headline)
                    Spacer()
                    Text("Current: v\(updater.currentVersion)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Toggle("Check for GitHub updates automatically", isOn: Binding(
                    get: { settings.value.autoCheckUpdates },
                    set: { enabled in
                        settings.value.autoCheckUpdates = enabled
                        if enabled { updater.startAutomaticChecks() } else { updater.stopAutomaticChecks() }
                    }
                ))
                updateStatusBody
                HStack(spacing: 8) {
                    Button("Check for Updates") { updater.checkForUpdates(userInitiated: true) }
                        .disabled(updater.phase.isBusy)
                    if let release = updater.availableRelease {
                        Button("Download & Install v\(release.version)") { updater.downloadAndInstall(release) }
                            .buttonStyle(.borderedProminent)
                            .disabled(updater.phase.isBusy)
                        Button("Skip") { updater.skipCurrentAvailableUpdate() }
                            .disabled(updater.phase.isBusy)
                        Link("GitHub", destination: release.htmlURL).font(.caption)
                    }
                    if updater.phase.isBusy {
                        Button("Cancel") { updater.cancelActiveOperation() }
                    }
                }
            }.themedCard()

            // 3. Menu Bar & Sampling
            VStack(alignment: .leading, spacing: 8) {
                Text("Menu Bar & Sampling").font(.headline)
                Picker("Style", selection: binding(\.menuBarStyle)) {
                    ForEach(MenuBarStyle.allCases) { item in Text(item.displayName).tag(item) }
                }.pickerStyle(.segmented)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                    Toggle("Temperature", isOn: binding(\.showTemperatureInMenu))
                    Toggle("Fans", isOn: binding(\.showFanInMenu))
                    Toggle("CPU %", isOn: binding(\.showCPUInMenu))
                    Toggle("Network Rate", isOn: binding(\.showNetworkInMenu))
                }
                Divider()
                Toggle("Launch at Login", isOn: binding(\.launchAtLogin))
                Toggle("Fetch Public IP (contacts ipify.org)", isOn: Binding(get: { settings.value.fetchPublicIP }, set: { enabled in
                    settings.value.fetchPublicIP = enabled
                    monitor.refreshPublicIP()
                }))
                HStack {
                    Text("Refresh Interval")
                    Slider(value: binding(\.refreshInterval), in: 1...10, step: 1) { editing in
                        if !editing { monitor.updateRefreshInterval() }
                    }
                    Text("\(Int(settings.value.refreshInterval)) sec").monospacedDigit()
                }
            }.themedCard()

            // 4. Weather Location with built-in city search
            VStack(alignment: .leading, spacing: 8) {
                Text("Weather Location").font(.headline)
                HStack(spacing: 6) {
                    TextField("Search city (e.g. Tokyo, London, Beijing)…", text: $cityQuery)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { performCitySearch() }
                    Button(searchingCity ? "Searching…" : "Search") { performCitySearch() }
                        .disabled(searchingCity || cityQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !cityResults.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(cityResults) { city in
                            Button {
                                settings.value.weatherName = city.name
                                settings.value.weatherLatitude = city.latitude
                                settings.value.weatherLongitude = city.longitude
                                cityResults = []
                                cityQuery = ""
                                monitor.refreshWeather()
                            } label: {
                                HStack {
                                    Text(city.displayLabel).font(.caption)
                                    Spacer()
                                    Text(String(format: "%.2f, %.2f", city.latitude, city.longitude))
                                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }
                HStack {
                    TextField("Name", text: binding(\.weatherName)).textFieldStyle(.roundedBorder)
                    TextField("Lat", value: binding(\.weatherLatitude), format: .number).textFieldStyle(.roundedBorder).frame(width: 78)
                    TextField("Lon", value: binding(\.weatherLongitude), format: .number).textFieldStyle(.roundedBorder).frame(width: 78)
                    Button("Refresh") { monitor.refreshWeather() }
                }
            }.themedCard()

            // 5. Alert Rules
            VStack(alignment: .leading, spacing: 8) {
                Text("Alert Rules").font(.headline)
                Toggle("Enable Alerts", isOn: binding(\.rulesEnabled))
                thresholdRow("CPU", value: binding(\.cpuAlertPercent), range: 10...100, suffix: "%")
                thresholdRow("Peak Temp", value: binding(\.temperatureAlertCelsius), range: 50...105, suffix: "°C")
                thresholdRow("Low Battery", value: binding(\.batteryAlertPercent), range: 5...50, suffix: "%")
                thresholdRow("Disk Free", value: binding(\.diskFreeAlertPercent), range: 2...30, suffix: "%")
                HStack { Text("Notification Access: \(rules.notificationStatus)").font(.caption); Spacer(); Button("Request") { rules.requestAuthorization() } }
            }.themedCard()

            // 6. Privileged Fan Helper
            VStack(alignment: .leading, spacing: 8) {
                Text("Privileged Fan Helper").font(.headline)
                Text(controller.helperInstalled
                     ? "Installed (\(controller.helperVersion ?? "unknown")): hardware RPM limits, continuous 95°C failsafe, and 45-second watchdog."
                     : "Not installed: monitoring is read-only; fan writes are disabled.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    if controller.helperInstalled {
                        if controller.helperNeedsUpdate {
                            Button("Upgrade Helper to v1.1") { controller.installHelper() }.buttonStyle(.borderedProminent)
                        }
                        Button("Remove Helper") { controller.uninstallHelper() }
                        Button("Restore All Automatic") { controller.restoreAutomatic() }
                    } else {
                        Button("Install & Enable Fan Control") { showFanWarning = true }.buttonStyle(.borderedProminent)
                    }
                    if controller.busy { ProgressView().controlSize(.small) }
                }
                if !controller.statusMessage.isEmpty { Text(controller.statusMessage).font(.caption) }
            }.frame(maxWidth: .infinity, alignment: .leading).themedCard()

            HStack {
                Link("StatBar on GitHub", destination: URL(string: "https://github.com/boyuhappy2018-eng/StatBar")!)
                Spacer()
                Button("Quit StatBar") { NSApplication.shared.terminate(nil) }
            }.font(.caption)
        }
        .alert("Fan Control Requires Elevated Access", isPresented: $showFanWarning) {
            Button("Cancel", role: .cancel) {}
            Button("Install with Safeguards") { controller.installHelper() }
        } message: {
            Text("StatBar limits RPM to the machine-reported range, enforces continuous 95°C thermal protection, and restores system control after 45 seconds without a heartbeat. Your administrator password is handled only by macOS.")
        }
    }

    @ViewBuilder
    private var updateStatusBody: some View {
        switch updater.phase {
        case .idle:
            if let checked = updater.lastChecked {
                Text("Last checked \(checked.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
        case .checking:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking GitHub Releases…").font(.caption) }
        case .upToDate:
            Label("You are running the latest version.", systemImage: "checkmark.seal.fill")
                .font(.caption).foregroundStyle(.green)
        case .available(let release):
            VStack(alignment: .leading, spacing: 4) {
                Text("New release: \(release.title) (v\(release.version))").font(.caption.weight(.semibold)).foregroundStyle(spec.accent)
                if !release.notes.isEmpty {
                    Text(release.notes).font(.caption2).foregroundStyle(.secondary).lineLimit(5)
                }
            }
        case .downloading(let progress, let release):
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "Downloading StatBar v%@… %.0f%%", release.version, progress * 100)).font(.caption)
                ProgressView(value: progress)
            }
        case .verifying:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Verifying SHA-256 checksum…").font(.caption) }
        case .installing:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Installing update & relaunching…").font(.caption) }
        case .error(let msg):
            Text(msg).font(.caption).foregroundStyle(.red)
        }
    }

    private func performCitySearch() {
        searchingCity = true
        monitor.searchCities(cityQuery) { results in
            searchingCity = false
            cityResults = results
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { settings.value[keyPath: keyPath] }, set: { settings.value[keyPath: keyPath] = $0 })
    }

    private func thresholdRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        HStack { Text(title).frame(width: 74, alignment: .leading); Slider(value: value, in: range, step: 1); Text("\(Int(value.wrappedValue))\(suffix)").monospacedDigit().frame(width: 48, alignment: .trailing) }.font(.caption)
    }
}

private struct SectionTitle: View {
    let title: String
    let subtitle: String
    init(_ title: String, subtitle: String) { self.title = title; self.subtitle = subtitle }
    var body: some View { VStack(alignment: .leading, spacing: 2) { Text(title).font(.title3.bold()); Text(subtitle).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading) }
}

private struct MetricCard: View {
    let title: String, value: String, icon: String
    let tint: Color
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Image(systemName: icon).foregroundStyle(tint); Text(title).font(.caption).foregroundStyle(.secondary); Spacer() }
            Text(value).font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).themedCard()
    }
}

private struct HistoryChart: View {
    let points: [HistoryPoint]
    let color: Color
    let domain: ClosedRange<Double>?
    let label: String

    var body: some View {
        Chart(points) { point in
            AreaMark(x: .value("Time", point.date), y: .value(label, point.value))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.32), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Time", point.date), y: .value(label, point.value))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .ifLet(domain) { view, range in view.chartYScale(domain: range) }
        .chartPlotStyle { plot in plot.clipped() }
    }
}

private struct NetworkHistoryChart: View {
    let downPoints: [HistoryPoint]
    let upPoints: [HistoryPoint]
    let downColor: Color
    let upColor: Color
    let showYAxis: Bool

    private var yMax: Double {
        let peak = max(downPoints.map(\.value).max() ?? 0, upPoints.map(\.value).max() ?? 0)
        return max(1_024, peak * 1.15)
    }

    var body: some View {
        Chart {
            ForEach(downPoints) { point in
                AreaMark(
                    x: .value("Time", point.date),
                    y: .value("Rate", point.value),
                    series: .value("Series", "Download")
                )
                .foregroundStyle(LinearGradient(colors: [downColor.opacity(0.24), downColor.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)

                LineMark(
                    x: .value("Time", point.date),
                    y: .value("Rate", point.value),
                    series: .value("Series", "Download")
                )
                .foregroundStyle(downColor)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
            }
            ForEach(upPoints) { point in
                LineMark(
                    x: .value("Time", point.date),
                    y: .value("Rate", point.value),
                    series: .value("Series", "Upload")
                )
                .foregroundStyle(upColor)
                .lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
            }
        }
        .chartXAxis(.hidden)
        .chartYScale(domain: 0...yMax)
        .chartYAxis {
            if showYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                    if let rate = value.as(Double.self) {
                        AxisValueLabel {
                            Text("\(Formatters.compactRateString(rate))/s")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .chartPlotStyle { plot in plot.clipped() }
        .padding(.vertical, showYAxis ? 4 : 0)
    }
}

private extension View {
    @ViewBuilder func ifLet<T, Content: View>(_ value: T?, transform: (Self, T) -> Content) -> some View { if let value { transform(self, value) } else { self } }
}

private func temperatureColor(_ value: Double?, defaultTint: Color) -> Color {
    guard let value else { return .gray }
    if value >= 90 { return .red }
    if value >= 75 { return .orange }
    return defaultTint
}

private func memoryPressureName(_ level: Int) -> String {
    if level >= 4 { return "Critical Pressure" }
    if level >= 2 { return "Warning Pressure" }
    return "Normal Pressure"
}

private func memoryPressureColor(_ level: Int, defaultTint: Color) -> Color {
    if level >= 4 { return .red }
    if level >= 2 { return .orange }
    return defaultTint
}

private func weatherIcon(_ code: Int?) -> String {
    guard let code else { return "cloud" }
    switch code { case 0: return "sun.max.fill"; case 1...3: return "cloud.sun.fill"; case 45...48: return "cloud.fog.fill"; case 51...67, 80...82: return "cloud.rain.fill"; case 71...77, 85...86: return "cloud.snow.fill"; case 95...99: return "cloud.bolt.rain.fill"; default: return "cloud.fill" }
}

private func duration(_ seconds: TimeInterval) -> String {
    let days = Int(seconds) / 86_400
    let hours = (Int(seconds) % 86_400) / 3_600
    return days > 0 ? "\(days)d \(hours)h" : "\(hours)h"
}

@ViewBuilder private func infoRow(_ title: String, _ value: String) -> some View {
    HStack { Text(title).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }.font(.caption)
}

@ViewBuilder private func statGrid(_ values: [(String, String)]) -> some View {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
        ForEach(Array(values.enumerated()), id: \.offset) { _, item in
            VStack(alignment: .leading, spacing: 2) { Text(item.0).font(.caption2).foregroundStyle(.secondary); Text(item.1).font(.caption.monospacedDigit()) }
        }
    }
}
