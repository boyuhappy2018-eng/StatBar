import AppKit
import CHIDBridge
import Combine
import SwiftUI

private extension Notification.Name {
    static let statBarShowDashboard = Notification.Name("com.statbar.app.show-dashboard")
}

@MainActor
private final class StatusMetricsView: NSView {
    struct Segment {
        enum Kind {
            case single(String, NSColor)
            case stacked(String, String, NSColor)
            case icon(String)
        }
        let kind: Kind
    }

    var segments: [Segment] = [] { didSet { needsDisplay = true } }
    var style: MenuBarStyle = .stacked { didSet { needsDisplay = true } }
    var accentColor: NSColor = .controlAccentColor { didSet { needsDisplay = true } }

    var requiredWidth: CGFloat {
        let padding: CGFloat = style == .capsule ? 14 : 6
        guard !segments.isEmpty else { return 28 }
        var total = padding
        for (idx, seg) in segments.enumerated() {
            if idx > 0 { total += 7 }
            total += width(for: seg)
        }
        return min(280, max(30, ceil(total)))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func width(for segment: Segment) -> CGFloat {
        switch segment.kind {
        case .icon:
            return 16
        case .single(let text, _):
            let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            return ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
        case .stacked(let top, let bottom, _):
            let font = stackedFont(top: top, bottom: bottom)
            let w = max(
                (top as NSString).size(withAttributes: [.font: font]).width,
                (bottom as NSString).size(withAttributes: [.font: font]).width
            )
            return ceil(w) + 2
        }
    }

    private func stackedFont(top: String, bottom: String) -> NSFont {
        let len = max(top.count, bottom.count)
        let size: CGFloat = len <= 5 ? 9.0 : (len <= 7 ? 8.3 : 7.6)
        return NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let height = bounds.height

        if style == .capsule {
            let pillRect = bounds.insetBy(dx: 2, dy: 2.5)
            let path = NSBezierPath(roundedRect: pillRect, xRadius: pillRect.height / 2, yRadius: pillRect.height / 2)
            NSColor.labelColor.withAlphaComponent(0.09).setFill()
            path.fill()
            accentColor.withAlphaComponent(0.40).setStroke()
            path.lineWidth = 0.8
            path.stroke()
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        var x: CGFloat = style == .capsule ? 7 : 3
        for (idx, seg) in segments.enumerated() {
            if idx > 0 {
                NSColor.separatorColor.withAlphaComponent(0.55).setFill()
                NSRect(x: x + 2, y: 4, width: 1, height: max(0, height - 8)).fill()
                x += 7
            }
            let segWidth = width(for: seg)
            switch seg.kind {
            case .icon(let symbolName):
                if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "StatBar") {
                    let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
                    let configured = img.withSymbolConfiguration(config) ?? img
                    configured.isTemplate = true
                    let rect = NSRect(x: x, y: (height - 15) / 2, width: 15, height: 15)
                    configured.draw(in: rect)
                }
            case .single(let text, let color):
                let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: color, .paragraphStyle: paragraph
                ]
                text.draw(in: NSRect(x: x, y: (height - 15) / 2, width: segWidth, height: 15), withAttributes: attrs)
            case .stacked(let top, let bottom, let color):
                let font = stackedFont(top: top, bottom: bottom)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font, .foregroundColor: color, .paragraphStyle: paragraph
                ]
                top.draw(in: NSRect(x: x, y: height / 2 - 0.5, width: segWidth, height: 10), withAttributes: attrs)
                bottom.draw(in: NSRect(x: x, y: max(0, height / 2 - 9.5), width: segWidth, height: 10), withAttributes: attrs)
            }
            x += segWidth
        }
    }
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let isCaptureMode = CommandLine.arguments.contains("--capture")
    private lazy var settings = SettingsStore(ephemeral: isCaptureMode)
    private lazy var monitor = SystemMonitor(settings: settings)
    private lazy var fanController = FanController(settings: settings)
    private lazy var rules = RuleEngine(settings: settings)
    private lazy var updater = UpdateManager(settings: settings)
    private let calendar = CalendarStore()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var displayTimer: Timer?
    private var ruleTimer: Timer?
    private var dashboardWindow: NSWindow?
    private let statusMetricsView = StatusMetricsView()
    private var cancellables = Set<AnyCancellable>()

    static func main() {
        if CommandLine.arguments.contains("--diagnose-hid") {
            let temperatures = SBAppleSiliconSensors(0xff00, 0x0005, 15) ?? [:]
            var values = temperatures.mapValues(\.doubleValue)
            for (key, value) in SBHIDDiagnostics(0xff00, 0x0005, 15) { values["_\(key)"] = value.doubleValue }
            if let data = try? JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys]) {
                FileHandle.standardOutput.write(data)
                FileHandle.standardOutput.write(Data("\n".utf8))
            }
            return
        }

        if CommandLine.arguments.contains("--diagnose-snapshot") {
            if let data = SystemMonitor.diagnosticSnapshotJSON() {
                FileHandle.standardOutput.write(data)
                FileHandle.standardOutput.write(Data("\n".utf8))
            }
            return
        }

        let isCaptureMode = CommandLine.arguments.contains("--capture")
        // The build product and the installed app share a bundle identifier. Without
        // this guard, opening both creates two independent menu-bar monitors.
        if !isCaptureMode,
           let bundleIdentifier = Bundle.main.bundleIdentifier,
           let runningInstance = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            DistributedNotificationCenter.default().post(
                name: .statBarShowDashboard,
                object: bundleIdentifier,
                userInfo: nil
            )
            runningInstance.activate(options: [])
            return
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(CommandLine.arguments.contains("--show-window") ? .regular : .accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyCLIAppearanceOverridesIfPresent()

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(revealExistingInstance(_:)),
            name: .statBarShowDashboard,
            object: Bundle.main.bundleIdentifier
        )

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            statusItem.length = 84
            button.image = nil
            button.title = ""
            statusMetricsView.frame = button.bounds
            statusMetricsView.autoresizingMask = [.width, .height]
            button.addSubview(statusMetricsView)
            button.target = self
            button.action = #selector(togglePopover)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem.behavior = [.removalAllowed, .terminationOnRemoval]

        let initialSize = settings.value.layout.windowSize
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = initialSize
        popover.contentViewController = NSHostingController(rootView: makeDashboardView(initialTab: requestedTab))

        updater.onBeforeQuitForUpdate = { [weak self] in
            self?.fanController.restoreOnExit()
        }

        fanController.attach(monitor: monitor)
        monitor.start()
        if !CommandLine.arguments.contains("--capture") {
            updater.startAutomaticChecks()
        }

        // React immediately to setting changes (menu bar toggles, theme, layout).
        settings.$value
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newValue in
                guard let self else { return }
                self.updateStatusItem()
                self.applyLayoutSize(newValue.layout.windowSize)
            }
            .store(in: &cancellables)

        displayTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateStatusItem() }
        }
        ruleTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.rules.evaluate(self.monitor)
            }
        }
        updateStatusItem()

        if CommandLine.arguments.contains("--show-window") {
            showDashboardWindow()
        } else if !UserDefaults.standard.bool(forKey: "StatBar.didShowFirstLaunchDashboard") {
            UserDefaults.standard.set(true, forKey: "StatBar.didShowFirstLaunchDashboard")
            showDashboardWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboardWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        updater.stopAutomaticChecks()
        if !isCaptureMode {
            fanController.restoreOnExit()
        }
    }

    private func makeDashboardView(initialTab: String) -> DashboardView {
        DashboardView(
            monitor: monitor,
            settings: settings,
            fanController: fanController,
            rules: rules,
            calendar: calendar,
            updater: updater,
            initialTab: initialTab
        )
    }

    private func applyLayoutSize(_ size: CGSize) {
        if popover.contentSize != size {
            popover.contentSize = size
        }
        if let window = dashboardWindow {
            let current = window.contentLayoutRect.size
            if abs(current.width - size.width) > 1 || abs(current.height - size.height) > 1 {
                window.setContentSize(size)
            }
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Open StatBar Window", action: #selector(openWindowAction), keyEquivalent: "")
            if let release = updater.availableRelease {
                menu.addItem(withTitle: "Update Available (v\(release.version))…", action: #selector(openUpdatesAction), keyEquivalent: "")
            } else {
                menu.addItem(withTitle: "Check for Updates…", action: #selector(checkUpdatesAction), keyEquivalent: "")
            }
            menu.addItem(.separator())
            menu.addItem(withTitle: "Restore Automatic Fan Control", action: #selector(restoreFans), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit StatBar", action: #selector(quit), keyEquivalent: "q")
            statusItem.menu = menu
            button.performClick(nil)
            statusItem.menu = nil
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.contentSize = settings.value.layout.windowSize
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func openWindowAction() { showDashboardWindow() }
    @objc private func openUpdatesAction() { showDashboardWindow(tab: "settings") }
    @objc private func checkUpdatesAction() {
        updater.checkForUpdates(userInitiated: true)
        showDashboardWindow(tab: "settings")
    }
    @objc private func restoreFans() { fanController.restoreAutomatic() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }
    @objc private func revealExistingInstance(_ notification: Notification) { showDashboardWindow() }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let s = settings.value
        let spec = VisualThemeSpec.spec(for: s.theme)
        statusMetricsView.style = s.menuBarStyle
        statusMetricsView.accentColor = spec.nsAccent

        var segments = [StatusMetricsView.Segment]()

        if s.showTemperatureInMenu {
            let tempStr = monitor.hottestTemperature.map { String(format: "%.1f°", $0) } ?? "—°"
            let color: NSColor
            if let t = monitor.hottestTemperature {
                if t >= 85 { color = .systemRed }
                else if t >= 70 { color = .systemOrange }
                else { color = .labelColor }
            } else {
                color = .secondaryLabelColor
            }
            segments.append(.init(kind: .single(tempStr, color)))
        }

        if s.showCPUInMenu {
            let cpuStr = String(format: "CPU %.0f%%", monitor.cpuUsage)
            let color: NSColor = monitor.cpuUsage >= 85 ? .systemOrange : .labelColor
            if s.menuBarStyle == .clean {
                segments.append(.init(kind: .single(cpuStr, color)))
            } else {
                segments.append(.init(kind: .stacked("CPU", String(format: "%.0f%%", monitor.cpuUsage), color)))
            }
        }

        // Hide fan readouts automatically on fanless Macs (e.g. MacBook Air) instead of showing "—".
        if s.showFanInMenu, !monitor.fans.isEmpty {
            let fan1 = "\(Int(monitor.fans[0].currentRPM))"
            if monitor.fans.count == 1 {
                if s.menuBarStyle == .clean {
                    segments.append(.init(kind: .single("F \(fan1)", .labelColor)))
                } else {
                    segments.append(.init(kind: .stacked("FAN", fan1, .labelColor)))
                }
            } else {
                let fan2 = "\(Int(monitor.fans[1].currentRPM))"
                if s.menuBarStyle == .clean {
                    segments.append(.init(kind: .single("F \(fan1)/\(fan2)", .labelColor)))
                } else {
                    segments.append(.init(kind: .stacked("F1 \(fan1)", "F2 \(fan2)", .labelColor)))
                }
            }
        }

        if s.showNetworkInMenu {
            let down = "↓" + Formatters.compactRateString(monitor.network.downloadPerSecond)
            let up = "↑" + Formatters.compactRateString(monitor.network.uploadPerSecond)
            if s.menuBarStyle == .clean {
                segments.append(.init(kind: .single("\(down) \(up)", .labelColor)))
            } else {
                segments.append(.init(kind: .stacked(down, up, .labelColor)))
            }
        }

        // Never allow the menu bar item to become blank/unclickable.
        if segments.isEmpty {
            segments.append(.init(kind: .icon("gauge.with.dots.needle.50percent")))
        }

        statusMetricsView.segments = segments
        let fittedLength = statusMetricsView.requiredWidth
        if abs(statusItem.length - fittedLength) > 0.5 {
            statusItem.length = fittedLength
        }
        var tip = "StatBar v\(updater.currentVersion) — Click for details, right-click for controls"
        if let rel = updater.availableRelease {
            tip += " (Update v\(rel.version) available)"
        }
        button.toolTip = tip
    }

    private func showDashboardWindow(tab: String? = nil) {
        let size = settings.value.layout.windowSize
        if let dashboardWindow {
            if let tab {
                dashboardWindow.contentViewController = NSHostingController(rootView: makeDashboardView(initialTab: tab))
            }
            dashboardWindow.setContentSize(size)
            dashboardWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = CommandLine.arguments.contains("--capture") ? "StatBar Visual Review" : "StatBar"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: makeDashboardView(initialTab: tab ?? requestedTab))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        dashboardWindow = window
        captureTestWindowIfRequested(window)
    }

    private func applyCLIAppearanceOverridesIfPresent() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--theme"), args.indices.contains(idx + 1),
           let overrideTheme = AppTheme(rawValue: args[idx + 1]) {
            settings.value.theme = overrideTheme
        }
        if let idx = args.firstIndex(of: "--layout"), args.indices.contains(idx + 1),
           let overrideLayout = InterfaceLayout(rawValue: args[idx + 1]) {
            settings.value.layout = overrideLayout
        }
    }

    private func captureTestWindowIfRequested(_ window: NSWindow) {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--capture"), arguments.indices.contains(flag + 1) else { return }
        let outputURL = URL(fileURLWithPath: arguments[flag + 1])
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            guard let view = window.contentView else { return }
            view.layoutSubtreeIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            if let data = bitmap.representation(using: .png, properties: [:]) {
                try? data.write(to: outputURL, options: .atomic)
            }
            NSApplication.shared.terminate(nil)
        }
    }

    private var requestedTab: String {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--tab"), arguments.indices.contains(flag + 1) else { return "overview" }
        return arguments[flag + 1]
    }
}
