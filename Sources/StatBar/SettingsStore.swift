import Foundation
import ServiceManagement

@MainActor
final class SettingsStore: ObservableObject {
    @Published var value: AppSettings {
        didSet {
            guard !ephemeral else { return }
            save(loginItemChanged: value.launchAtLogin != oldValue.launchAtLogin)
        }
    }

    private let defaultsKey = "StatBar.Settings.v1"
    private let ephemeral: Bool

    init(ephemeral: Bool = false) {
        self.ephemeral = ephemeral
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            value = decoded
            if value.weatherName == "上海" { value.weatherName = "Shanghai" }
            value.worldClocks = value.worldClocks.map { clock in
                if clock.name == "上海" { return WorldClock(id: clock.id, name: "Shanghai", timeZoneID: clock.timeZoneID) }
                if clock.name == "旧金山" { return WorldClock(id: clock.id, name: "San Francisco", timeZoneID: clock.timeZoneID) }
                return clock
            }
        } else {
            value = AppSettings()
        }
    }

    private func save(loginItemChanged: Bool) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
        if loginItemChanged {
            syncLoginItem()
        }
    }

    private func syncLoginItem() {
        let service = SMAppService.mainApp
        do {
            if value.launchAtLogin, service.status != .enabled { try service.register() }
            if !value.launchAtLogin, service.status == .enabled { try service.unregister() }
        } catch {
            // Can fail while running an unbundled debug executable.
        }
    }
}
