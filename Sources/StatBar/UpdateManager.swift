import AppKit
import CryptoKit
import Foundation
import UserNotifications

struct ReleaseInfo: Identifiable, Hashable {
    var id: String { tagName }
    let tagName: String
    let version: String
    let title: String
    let notes: String
    let htmlURL: URL
    let dmgURL: URL?
    let dmgSize: Int64?
    let sha256URL: URL?
    let publishedAt: Date?
}

enum UpdatePhase: Equatable {
    case idle
    case checking
    case upToDate
    case available(ReleaseInfo)
    case downloading(progress: Double, release: ReleaseInfo)
    case verifying(ReleaseInfo)
    case installing(ReleaseInfo)
    case error(String)

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing: return true
        default: return false
        }
    }
}

/// Native URLSession download delegate for high-speed streaming with accurate progress.
private final class DMGDownloadDriver: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let expectedHint: Int64
    private let onProgress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private let lock = NSLock()
    private var completed = false

    init(destination: URL, expectedHint: Int64, onProgress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.expectedHint = expectedHint
        self.onProgress = onProgress
    }

    func download(from url: URL, userAgent: String) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                lock.lock()
                self.continuation = cont
                let cfg = URLSessionConfiguration.ephemeral
                cfg.timeoutIntervalForRequest = 30
                cfg.timeoutIntervalForResource = 600
                let s = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
                var req = URLRequest(url: url)
                req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                let t = s.downloadTask(with: req)
                self.session = s
                self.task = t
                lock.unlock()
                t.resume()
            }
        } onCancel: {
            lock.lock()
            let t = task
            lock.unlock()
            t?.cancel()
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        guard !completed else { lock.unlock(); return }
        completed = true
        let cont = continuation
        let s = session
        continuation = nil
        session = nil
        task = nil
        lock.unlock()
        s?.finishTasksAndInvalidate()
        cont?.resume(with: result)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedHint
        if total > 0 {
            onProgress(min(0.99, Double(totalBytesWritten) / Double(total)))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            finish(.failure(UpdateError.network("Download failed with HTTP \(http.statusCode).")))
            return
        }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            onProgress(1.0)
            finish(.success(()))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled {
            finish(.failure(CancellationError()))
        } else {
            finish(.failure(error))
        }
    }
}

@MainActor
final class UpdateManager: ObservableObject {
    nonisolated static let repoSlug = "boyuhappy2018-eng/StatBar"
    nonisolated static let latestReleaseEndpoint = URL(string: "https://api.github.com/repos/boyuhappy2018-eng/StatBar/releases/latest")!

    @Published private(set) var phase: UpdatePhase = .idle
    @Published private(set) var availableRelease: ReleaseInfo?
    @Published private(set) var lastChecked: Date?
    @Published var bannerDismissed = false

    let currentVersion: String
    private let settings: SettingsStore
    private var periodicTimer: Timer?
    private var activeTask: Task<Void, Never>?
    private var notifiedVersion: String?
    var onBeforeQuitForUpdate: (() -> Void)?

    var shouldShowBanner: Bool {
        guard let release = availableRelease, !bannerDismissed else { return false }
        return settings.value.skippedUpdateVersion != release.version
    }

    init(settings: SettingsStore) {
        self.settings = settings
        self.currentVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.1.0"
    }

    func startAutomaticChecks() {
        periodicTimer?.invalidate()
        guard settings.value.autoCheckUpdates else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.settings.value.autoCheckUpdates else { return }
            self.checkForUpdates(userInitiated: false)
        }
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.settings.value.autoCheckUpdates else { return }
                self.checkForUpdates(userInitiated: false)
            }
        }
    }

    func stopAutomaticChecks() {
        periodicTimer?.invalidate()
        periodicTimer = nil
    }

    func skipCurrentAvailableUpdate() {
        guard let release = availableRelease else { return }
        settings.value.skippedUpdateVersion = release.version
        bannerDismissed = true
    }

    func cancelActiveOperation() {
        activeTask?.cancel()
        activeTask = nil
        if let availableRelease {
            phase = .available(availableRelease)
        } else {
            phase = .idle
        }
    }

    func checkForUpdates(userInitiated: Bool) {
        guard !phase.isBusy else { return }
        if userInitiated {
            phase = .checking
            bannerDismissed = false
        }

        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let release = try await Self.fetchLatestRelease()
                try Task.checkCancellation()
                self.lastChecked = Date()

                if Self.isVersion(release.version, newerThan: self.currentVersion) {
                    self.availableRelease = release
                    self.phase = .available(release)
                    if userInitiated || self.settings.value.skippedUpdateVersion != release.version {
                        self.bannerDismissed = false
                        if !userInitiated {
                            self.notifyNewReleaseIfNeeded(release)
                        }
                    }
                } else {
                    self.availableRelease = nil
                    self.phase = userInitiated ? .upToDate : .idle
                }
            } catch is CancellationError {
                self.phase = self.availableRelease.map(UpdatePhase.available) ?? .idle
            } catch {
                if userInitiated {
                    self.phase = .error("Update check failed: \(error.localizedDescription)")
                } else if self.availableRelease == nil {
                    self.phase = .idle
                }
            }
        }
    }

    func downloadAndInstall(_ release: ReleaseInfo) {
        guard !phase.isBusy else { return }
        guard let dmgURL = release.dmgURL else {
            NSWorkspace.shared.open(release.htmlURL)
            phase = .error("No downloadable Apple Silicon DMG found in release. Opened GitHub release page.")
            return
        }

        phase = .downloading(progress: 0, release: release)
        activeTask = Task { [weak self] in
            guard let self else { return }
            let workDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("StatBar-Update-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
                let dmgPath = workDir.appendingPathComponent("StatBar-\(release.version).dmg")

                // 1. Download DMG at native speed with live progress callbacks.
                let driver = DMGDownloadDriver(destination: dmgPath, expectedHint: release.dmgSize ?? -1) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if case .downloading = self.phase {
                            self.phase = .downloading(progress: progress, release: release)
                        }
                    }
                }
                try await driver.download(from: dmgURL, userAgent: "StatBar/\(self.currentVersion)")
                try Task.checkCancellation()

                // 2. Verify SHA-256 checksum if the release includes a .sha256 asset.
                self.phase = .verifying(release)
                if let shaURL = release.sha256URL {
                    let expectedHash = try await Self.fetchExpectedSHA256(from: shaURL, version: self.currentVersion)
                    let actualHash = try await Task.detached(priority: .userInitiated) {
                        try Self.computeSHA256(of: dmgPath)
                    }.value
                    guard actualHash.caseInsensitiveCompare(expectedHash) == .orderedSame else {
                        throw UpdateError.checksumMismatch
                    }
                }

                // 3. Mount DMG, validate app bundle, stage clean copy, detach DMG.
                self.phase = .installing(release)
                let stagedApp = workDir.appendingPathComponent("StatBar.app")
                try await Task.detached(priority: .userInitiated) {
                    try Self.extractAppFromDMG(dmgPath: dmgPath, destination: stagedApp)
                }.value

                // 4. Determine target installation path and swap atomically after current PID exits.
                let targetApp = Self.resolveTargetAppURL()
                let parentDir = targetApp.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
                let currentPID = ProcessInfo.processInfo.processIdentifier

                self.onBeforeQuitForUpdate?()

                if FileManager.default.isWritableFile(atPath: parentDir.path) &&
                   (!FileManager.default.fileExists(atPath: targetApp.path) || FileManager.default.isWritableFile(atPath: targetApp.path)) {
                    try Self.launchDetachedSwapAndRelaunch(
                        stagedApp: stagedApp,
                        targetApp: targetApp,
                        workDir: workDir,
                        currentPID: currentPID
                    )
                    NSApplication.shared.terminate(nil)
                } else {
                    // Root-owned destination (e.g. /Applications): swap with admin prompt, then relaunch AFTER exit.
                    let ok = await Task.detached(priority: .userInitiated) {
                        Self.installWithAdminPrivileges(stagedApp: stagedApp, targetApp: targetApp, workDir: workDir)
                    }.value
                    if ok {
                        try Self.launchDetachedRelaunchOnly(targetApp: targetApp, currentPID: currentPID)
                        NSApplication.shared.terminate(nil)
                    } else {
                        throw UpdateError.authorizationCancelled
                    }
                }
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: workDir)
                self.phase = .available(release)
            } catch {
                try? FileManager.default.removeItem(at: workDir)
                self.phase = .error(error.localizedDescription)
            }
        }
    }

    private func notifyNewReleaseIfNeeded(_ release: ReleaseInfo) {
        guard notifiedVersion != release.version else { return }
        notifiedVersion = release.version
        let content = UNMutableNotificationContent()
        content.title = "StatBar \(release.version) Available"
        content.body = "A new version of StatBar is ready. Open StatBar to install the update."
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "StatBar.update.\(release.version)", content: content, trigger: nil)
        )
    }

    nonisolated static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let parse: (String) -> [Int] = { raw in
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let core = cleaned.split(separator: "-", maxSplits: 1).first.map(String.init) ?? cleaned
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parse(lhs)
        let b = parse(rhs)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    nonisolated private static func fetchLatestRelease() async throws -> ReleaseInfo {
        var req = URLRequest(url: latestReleaseEndpoint)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("StatBar-Updater", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15

        if let (data, response) = try? await URLSession.shared.data(for: req),
           let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
           let parsed = try? parseReleaseJSON(data) {
            return parsed
        }

        // Fallback when api.github.com is rate-limited (HTTP 403/429 on shared/proxy IPs):
        // resolve the latest tag via the public GitHub Releases web redirect.
        return try await fetchLatestReleaseViaRedirect()
    }

    nonisolated private static func parseReleaseJSON(_ data: Data) throws -> ReleaseInfo {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = root["tag_name"] as? String,
              let htmlStr = root["html_url"] as? String,
              let htmlURL = URL(string: htmlStr) else {
            throw UpdateError.invalidRelease
        }
        let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let title = (root["name"] as? String)?.isEmpty == false ? (root["name"] as! String) : "StatBar \(version)"
        let notes = (root["body"] as? String) ?? ""
        let published = (root["published_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }

        var dmgURL: URL?
        var dmgSize: Int64?
        var shaURL: URL?
        if let assets = root["assets"] as? [[String: Any]] {
            for asset in assets {
                guard let name = asset["name"] as? String,
                      let dlStr = asset["browser_download_url"] as? String,
                      let dlURL = URL(string: dlStr) else { continue }
                let lower = name.lowercased()
                if lower.hasSuffix(".dmg") && !lower.hasSuffix(".sha256") {
                    dmgURL = dlURL
                    dmgSize = (asset["size"] as? NSNumber)?.int64Value
                } else if lower.hasSuffix(".dmg.sha256") {
                    shaURL = dlURL
                }
            }
        }

        return ReleaseInfo(
            tagName: tag, version: version, title: title, notes: notes,
            htmlURL: htmlURL, dmgURL: dmgURL, dmgSize: dmgSize,
            sha256URL: shaURL, publishedAt: published
        )
    }

    nonisolated private static func fetchLatestReleaseViaRedirect() async throws -> ReleaseInfo {
        let webLatest = URL(string: "https://github.com/\(repoSlug)/releases/latest")!
        var req = URLRequest(url: webLatest)
        req.httpMethod = "HEAD"
        req.setValue("StatBar-Updater", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15

        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse,
              (200...399).contains(http.statusCode),
              let finalURL = http.url else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw UpdateError.network("Unable to reach GitHub Releases (HTTP \(code)).")
        }

        let marker = "/releases/tag/"
        guard let range = finalURL.path.range(of: marker) else {
            throw UpdateError.invalidRelease
        }
        let tag = String(finalURL.path[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !tag.isEmpty else { throw UpdateError.invalidRelease }

        let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let dmgName = "StatBar-\(version)-AppleSilicon.dmg"
        let dmgURL = URL(string: "https://github.com/\(repoSlug)/releases/download/\(tag)/\(dmgName)")
        let shaURL = URL(string: "https://github.com/\(repoSlug)/releases/download/\(tag)/\(dmgName).sha256")

        return ReleaseInfo(
            tagName: tag,
            version: version,
            title: "StatBar \(version) for Apple Silicon",
            notes: "Resolved via GitHub Releases (API rate limit fallback). Click GitHub to view full release notes.",
            htmlURL: finalURL,
            dmgURL: dmgURL,
            dmgSize: nil,
            sha256URL: shaURL,
            publishedAt: nil
        )
    }

    nonisolated private static func fetchExpectedSHA256(from url: URL, version: String) async throws -> String {
        var req = URLRequest(url: url)
        req.setValue("StatBar/\(version)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let text = String(data: data, encoding: .utf8),
              let token = text.split(whereSeparator: { $0.isWhitespace }).first,
              token.count == 64 else {
            throw UpdateError.checksumInvalidFormat
        }
        return String(token)
    }

    nonisolated private static func computeSHA256(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 256 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func extractAppFromDMG(dmgPath: URL, destination: URL) throws {
        let attach = runCommand("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-plist", dmgPath.path])
        guard attach.status == 0,
              let plist = try? PropertyListSerialization.propertyList(from: attach.stdout, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mountPoint = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw UpdateError.mountFailed
        }
        defer {
            _ = runCommand("/usr/bin/hdiutil", ["detach", mountPoint, "-quiet", "-force"])
        }

        let sourceApp = URL(fileURLWithPath: mountPoint).appendingPathComponent("StatBar.app")
        guard FileManager.default.fileExists(atPath: sourceApp.path) else {
            throw UpdateError.bundleInvalid
        }

        let plistURL = sourceApp.appendingPathComponent("Contents/Info.plist")
        guard let infoData = try? Data(contentsOf: plistURL),
              let info = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
              (info["CFBundleIdentifier"] as? String) == "com.statbar.app" else {
            throw UpdateError.bundleInvalid
        }

        let copyRes = runCommand("/usr/bin/ditto", ["--noextattr", sourceApp.path, destination.path])
        guard copyRes.status == 0 else { throw UpdateError.copyFailed }
        _ = runCommand("/usr/bin/xattr", ["-cr", destination.path])
    }

    nonisolated private static func resolveTargetAppURL() -> URL {
        let bundleURL = Bundle.main.bundleURL
        let path = bundleURL.path
        if path.hasSuffix(".app") && !path.hasPrefix("/Volumes/") && !path.contains("/AppTranslocation/") {
            return bundleURL
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/StatBar.app")
    }

    nonisolated private static func launchDetachedSwapAndRelaunch(
        stagedApp: URL,
        targetApp: URL,
        workDir: URL,
        currentPID: Int32
    ) throws {
        let scriptPath = workDir.appendingPathComponent("apply-update.sh")
        let backupPath = targetApp.path + ".update-backup"
        let script = """
        #!/bin/zsh
        set -e
        PID=\(currentPID)
        TARGET=\(shellQuote(targetApp.path))
        STAGED=\(shellQuote(stagedApp.path))
        BACKUP=\(shellQuote(backupPath))
        WORKDIR=\(shellQuote(workDir.path))

        for i in {1..60}; do
          kill -0 "$PID" 2>/dev/null || break
          sleep 0.2
        done

        rm -rf "$BACKUP"
        if [[ -e "$TARGET" ]]; then
          mv "$TARGET" "$BACKUP"
        fi
        if mv "$STAGED" "$TARGET"; then
          rm -rf "$BACKUP"
        else
          [[ -e "$BACKUP" ]] && mv "$BACKUP" "$TARGET"
          exit 1
        fi
        /usr/bin/xattr -cr "$TARGET" 2>/dev/null || true
        if [[ -d "$TARGET/Contents/PlugIns/StatBarControls.appex" ]]; then
          /usr/bin/pluginkit -a "$TARGET/Contents/PlugIns/StatBarControls.appex" 2>/dev/null || true
        fi
        /usr/bin/open "$TARGET"
        rm -rf "$WORKDIR"
        """
        try script.write(to: scriptPath, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptPath.path)

        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        launcher.arguments = ["/bin/zsh", scriptPath.path]
        launcher.standardInput = FileHandle.nullDevice
        launcher.standardOutput = FileHandle.nullDevice
        launcher.standardError = FileHandle.nullDevice
        try launcher.run()
    }

    nonisolated private static func launchDetachedRelaunchOnly(targetApp: URL, currentPID: Int32) throws {
        let cmd = """
        for i in {1..60}; do kill -0 \(currentPID) 2>/dev/null || break; sleep 0.2; done
        /usr/bin/open \(shellQuote(targetApp.path))
        """
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        launcher.arguments = ["/bin/zsh", "-c", cmd]
        launcher.standardInput = FileHandle.nullDevice
        launcher.standardOutput = FileHandle.nullDevice
        launcher.standardError = FileHandle.nullDevice
        try launcher.run()
    }

    nonisolated private static func installWithAdminPrivileges(stagedApp: URL, targetApp: URL, workDir: URL) -> Bool {
        let cmd = [
            "/bin/rm -rf \(shellQuote(targetApp.path + ".update-backup"))",
            "([ ! -e \(shellQuote(targetApp.path)) ] || /bin/mv \(shellQuote(targetApp.path)) \(shellQuote(targetApp.path + ".update-backup")))",
            "/bin/mv \(shellQuote(stagedApp.path)) \(shellQuote(targetApp.path))",
            "/bin/rm -rf \(shellQuote(targetApp.path + ".update-backup")) \(shellQuote(workDir.path))",
            "/usr/bin/xattr -cr \(shellQuote(targetApp.path)) || true"
        ].joined(separator: " && ")
        let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")
        var error: NSDictionary?
        _ = script?.executeAndReturnError(&error)
        return error == nil
    }

    nonisolated private static func runCommand(_ executable: String, _ arguments: [String]) -> (status: Int32, stdout: Data) {
        let process = Process()
        let out = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return (-1, Data()) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }

    nonisolated private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

private enum UpdateError: LocalizedError {
    case network(String)
    case invalidRelease
    case checksumInvalidFormat
    case checksumMismatch
    case mountFailed
    case bundleInvalid
    case copyFailed
    case authorizationCancelled

    var errorDescription: String? {
        switch self {
        case .network(let msg): return msg
        case .invalidRelease: return "Could not parse the GitHub release response."
        case .checksumInvalidFormat: return "Release SHA-256 checksum file had an unexpected format."
        case .checksumMismatch: return "SHA-256 verification failed! Update aborted for your safety."
        case .mountFailed: return "Could not mount the downloaded disk image."
        case .bundleInvalid: return "The downloaded package did not contain a valid StatBar app."
        case .copyFailed: return "Failed to stage the updated application."
        case .authorizationCancelled: return "Administrator authorization was cancelled."
        }
    }
}
