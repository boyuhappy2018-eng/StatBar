import CHIDBridge
import Darwin
import Foundation
import SMCCore

private let heartbeatPath = "/var/run/com.statbar.fan-heartbeat"
private let helperVersionString = "StatBarSMCHelper 1.1"
private let thermalFailsafeCelsius = 95.0
private let minimumHighTempFraction = 0.80

private func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

private func callerMayControlFans() -> Bool {
    if getuid() == 0 { return true }
    guard let admin = getgrnam("admin") else { return false }
    let adminID = admin.pointee.gr_gid
    let count = getgroups(0, nil)
    guard count > 0 else { return false }
    var groups = Array(repeating: gid_t(0), count: Int(count))
    let actual = groups.withUnsafeMutableBufferPointer { getgroups(count, $0.baseAddress) }
    return actual > 0 && groups.prefix(Int(actual)).contains(adminID)
}

private func requireRootAndAdmin() {
    guard geteuid() == 0 else { fail("Fan writes require the StatBar privileged helper.", code: 77) }
    guard callerMayControlFans() else { fail("Only a local administrator can control fans.", code: 77) }
}

private func touchHeartbeat() {
    let payload = "\(Date().timeIntervalSince1970)\n"
    guard FileManager.default.createFile(atPath: heartbeatPath, contents: Data(payload.utf8),
                                         attributes: [.posixPermissions: 0o600]) else {
        fail("Unable to write the fan safety heartbeat.")
    }
}

private func clearHeartbeat() {
    try? FileManager.default.removeItem(atPath: heartbeatPath)
}

/// Reads the hottest valid temperature across both Apple Silicon HID die sensors
/// and trusted live SMC thermal keys, matching the main StatBar monitor.
private func hottestKnownTemperature(_ smc: SMC) -> Double {
    var readings = [Double]()

    #if arch(arm64)
    if let hidTemps = SBAppleSiliconSensors(0xff00, 0x0005, 15) {
        for (name, number) in hidTemps {
            let lower = name.lowercased()
            if lower.contains("tcal") || lower.contains("calibration") { continue }
            let value = number.doubleValue
            if value > 10 && value < 130 { readings.append(value) }
        }
    }
    let smcKeys = [
        "TC0P", "TC0D", "TC0F", "TG0P", "TG0D", "Ts0P", "Tm0P", "TB0T",
        "Te04", "Te05", "Te06", "Tg04", "Tg05"
    ]
    #else
    var smcKeys = ["TC0P", "TC0D", "TC0F", "TG0P", "TG0D", "Ts0P", "Tm0P", "TB0T"]
    for prefix in ["TC", "TG"] {
        for suffix in 0...15 { smcKeys.append(String(format: "%@%02X", prefix, suffix)) }
    }
    #endif

    for key in smcKeys {
        if let value = smc.value(for: key), value.isFinite, value > 10, value < 130 {
            readings.append(value)
        }
    }
    return readings.max() ?? 0
}

private func enforceThermalFailsafeIfNeeded(
    smc: SMC,
    fans: [SMCFanInfo],
    pendingTargets: [Int: Int] = [:]
) -> (triggered: Bool, hottest: Double) {
    let hottest = hottestKnownTemperature(smc)
    guard hottest >= thermalFailsafeCelsius else { return (false, hottest) }

    let unsafeFanExists = fans.contains { fan in
        let effectiveRPM: Double?
        if let requested = pendingTargets[fan.id] {
            effectiveRPM = Double(requested)
        } else if fan.isForced {
            effectiveRPM = fan.targetRPM > 0 ? fan.targetRPM : fan.currentRPM
        } else {
            effectiveRPM = nil
        }
        guard let rpm = effectiveRPM else { return false }
        return rpm < fan.maximumRPM * minimumHighTempFraction
    }

    if unsafeFanExists {
        _ = smc.resetAllFans()
        clearHeartbeat()
        return (true, hottest)
    }
    return (false, hottest)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    fail("Usage: StatBarSMCHelper list | set FAN RPM | set-all FAN RPM [FAN RPM ...] | auto FAN|all | heartbeat | watchdog | version", code: 64)
}

if command == "version" {
    print(helperVersionString)
    exit(0)
}

let smc = SMC.shared
guard smc.isAvailable else { fail("Unable to connect to AppleSMC.", code: 69) }

switch command {
case "list":
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(smc.fans()) else { fail("Unable to encode fan data.") }
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))

case "set":
    requireRootAndAdmin()
    guard arguments.count == 3,
          let fanID = Int(arguments[1]), let requested = Int(arguments[2]) else {
        fail("Usage: set FAN RPM", code: 64)
    }
    let fans = smc.fans()
    guard let fan = fans.first(where: { $0.id == fanID }) else { fail("Fan not found.", code: 65) }
    guard requested >= Int(fan.minimumRPM), requested <= Int(fan.maximumRPM) else {
        fail("RPM must be within the hardware range \(Int(fan.minimumRPM))…\(Int(fan.maximumRPM)).", code: 65)
    }
    let check = enforceThermalFailsafeIfNeeded(smc: smc, fans: fans, pendingTargets: [fanID: requested])
    if check.triggered {
        fail("Temperature reached \(Int(check.hottest))°C; low RPM was rejected and automatic control restored.", code: 70)
    }
    // Create/refresh heartbeat BEFORE forcing SMC so watchdog cannot race the write.
    touchHeartbeat()
    guard smc.setFan(id: fanID, rpm: requested) else {
        if smc.fans().allSatisfy({ !$0.isForced }) { clearHeartbeat() }
        fail("SMC rejected the fan write.", code: 74)
    }
    touchHeartbeat()
    print("OK fan=\(fanID) rpm=\(requested)")

case "set-all":
    requireRootAndAdmin()
    guard arguments.count >= 3, arguments.count % 2 == 1 else {
        fail("Usage: set-all FAN RPM [FAN RPM ...]", code: 64)
    }
    let fans = smc.fans()
    var targets = [(fan: SMCFanInfo, rpm: Int)]()
    var targetMap = [Int: Int]()
    for index in stride(from: 1, to: arguments.count, by: 2) {
        guard let fanID = Int(arguments[index]), let requested = Int(arguments[index + 1]),
              let fan = fans.first(where: { $0.id == fanID }) else {
            fail("Invalid fan ID or RPM.", code: 65)
        }
        guard requested >= Int(fan.minimumRPM), requested <= Int(fan.maximumRPM) else {
            fail("Fan \(fanID) RPM must be within \(Int(fan.minimumRPM))…\(Int(fan.maximumRPM)).", code: 65)
        }
        targets.append((fan, requested))
        targetMap[fanID] = requested
    }
    let check = enforceThermalFailsafeIfNeeded(smc: smc, fans: fans, pendingTargets: targetMap)
    if check.triggered {
        fail("Temperature reached \(Int(check.hottest))°C; low RPM was rejected and automatic control restored.", code: 70)
    }
    touchHeartbeat()
    for target in targets {
        guard smc.setFan(id: target.fan.id, rpm: target.rpm) else {
            _ = smc.resetAllFans()
            clearHeartbeat()
            fail("Fan \(target.fan.id) write failed; all fans were restored to automatic mode.", code: 74)
        }
    }
    touchHeartbeat()
    print("OK fans=\(targets.count)")

case "auto":
    requireRootAndAdmin()
    guard arguments.count == 2 else { fail("Usage: auto FAN|all", code: 64) }
    let success: Bool
    if arguments[1] == "all" {
        success = smc.resetAllFans()
        clearHeartbeat()
    } else if let fanID = Int(arguments[1]) {
        success = smc.setAutomatic(id: fanID)
        if smc.fans().allSatisfy({ !$0.isForced }) { clearHeartbeat() }
    } else {
        fail("Invalid fan ID.", code: 65)
    }
    guard success else { fail("SMC rejected automatic mode.", code: 74) }
    print("OK automatic")

case "heartbeat":
    requireRootAndAdmin()
    let fans = smc.fans()
    if fans.contains(where: { $0.isForced }) {
        // Continuous thermal protection during manual fan holds.
        let check = enforceThermalFailsafeIfNeeded(smc: smc, fans: fans)
        if check.triggered {
            fail("THERMAL_FAILSAFE: Temperature reached \(Int(check.hottest))°C; automatic fan control restored.", code: 70)
        }
        touchHeartbeat()
    } else {
        clearHeartbeat()
    }
    print("OK heartbeat")

case "watchdog":
    requireRootAndAdmin()
    let fans = smc.fans()
    let anyForced = fans.contains(where: { $0.isForced })

    // Always enforce thermal failsafe even while heartbeats are fresh.
    if anyForced {
        let check = enforceThermalFailsafeIfNeeded(smc: smc, fans: fans)
        if check.triggered {
            print("WATCHDOG thermal failsafe restored automatic fan control at \(Int(check.hottest))°C")
            exit(0)
        }
    }

    guard let attributes = try? FileManager.default.attributesOfItem(atPath: heartbeatPath),
          let modified = attributes[.modificationDate] as? Date else {
        exit(0)
    }
    if Date().timeIntervalSince(modified) > 45 {
        if smc.resetAllFans() {
            clearHeartbeat()
            print("WATCHDOG restored automatic fan control")
        } else {
            fail("WATCHDOG could not restore automatic fan control", code: 74)
        }
    }

default:
    fail("Unknown command.", code: 64)
}
