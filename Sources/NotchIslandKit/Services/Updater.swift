import AppKit
import Observation
import os
import Security

/// A published version, as GitHub describes it.
nonisolated struct AppRelease: Equatable, Sendable {
    let version: String
    let diskImage: URL

    private struct Payload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }

        let tag_name: String
        let assets: [Asset]
    }

    init?(json: Data) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: json),
              let asset = payload.assets.first(where: { $0.name.hasSuffix(".dmg") })
        else { return nil }
        version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        diskImage = asset.browser_download_url
    }

    func isNewer(than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }
}

/// Looks for new versions on GitHub and installs one when the person asks for it.
@Observable
final class Updater {
    enum Status: Equatable {
        case upToDate
        case available(AppRelease)
        case installing(AppRelease)
        /// The new version could not be put in place, so it has to be downloaded by hand.
        case failed(AppRelease)
    }

    private(set) var status = Status.upToDate

    static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    private static let downloadPage = URL(string: "https://eightyit.ro/notchisland/#install")!
    /// `NOTCH_UPDATE_FEED` points at another feed, to try an update without publishing it.
    private static let feed = ProcessInfo.processInfo.environment["NOTCH_UPDATE_FEED"].flatMap(URL.init(string:))
        ?? URL(string: "https://api.github.com/repos/Sorin2003/NotchIsland/releases/latest")!

    private let logger = Logger(subsystem: "com.sorin.NotchIsland", category: "Updater")
    private let installedVersion: String?
    private let fetchNewest: () async throws -> Data
    private var checkTask: Task<Void, Never>?
    private var isChecking = false

    init(
        installedVersion: String? = Updater.currentVersion,
        fetchNewest: @escaping () async throws -> Data = Updater.askGitHub
    ) {
        self.installedVersion = installedVersion
        self.fetchNewest = fetchNewest
    }

    /// Checks now and then once a day, or sooner while GitHub cannot be reached.
    func start() {
        checkTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let reached = await self?.check() else { return }
                try? await Task.sleep(for: reached ? .seconds(24 * 3600) : .seconds(1800))
            }
        }
    }

    func stop() {
        checkTask?.cancel()
        checkTask = nil
    }

    /// For when the settings open, so a version published a moment ago is offered too.
    func checkNow() {
        guard !isChecking else { return }
        Task { await check() }
    }

    func install() {
        guard case .available(let release) = status else { return }
        status = .installing(release)
        Task {
            do {
                try await UpdateInstaller.install(release, over: Bundle.main.bundleURL)
                logger.notice("Installed \(release.version, privacy: .public); relaunching")
                AppRelauncher.relaunch()
            } catch {
                logger.error("Update to \(release.version, privacy: .public): \(String(describing: error), privacy: .public)")
                status = .failed(release)
            }
        }
    }

    func openDownloadPage() {
        NSWorkspace.shared.open(Self.downloadPage)
    }

    @discardableResult
    private func check() async -> Bool {
        guard let installedVersion else { return true }
        isChecking = true
        defer { isChecking = false }
        let previous = status
        guard let data = try? await fetchNewest(), let release = AppRelease(json: data) else { return false }
        // The person may have pressed Update while GitHub was answering.
        if case .installing = status { return true }
        guard status == previous else { return true }
        status = release.isNewer(than: installedVersion) ? .available(release) : .upToDate
        return true
    }

    private static func askGitHub() async throws -> Data {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return try await URLSession.shared.data(for: request).0
    }
}

/// Swaps the running app for a downloaded version.
nonisolated enum UpdateInstaller {
    enum Failure: Error {
        case notReplaceable
        case toolFailed(String, Int32)
        case security(OSStatus)
        case wrongVersion
    }

    static func install(_ release: AppRelease, over installed: URL) async throws {
        let files = FileManager.default
        guard installed.pathExtension == "app", files.isWritableFile(atPath: installed.path) else {
            throw Failure.notReplaceable
        }
        // On the same volume as the app, so the swap at the end is a single move.
        let work = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: installed, create: true
        )
        defer { try? files.removeItem(at: work) }

        let (download, _) = try await URLSession.shared.download(from: release.diskImage)
        let image = work.appendingPathComponent("update.dmg")
        try files.moveItem(at: download, to: image)

        let volume = work.appendingPathComponent("volume")
        let staged = work.appendingPathComponent("NotchIsland.app")
        try await run("/usr/bin/hdiutil", "attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", volume.path)
        do {
            try await run("/usr/bin/ditto", volume.appendingPathComponent("NotchIsland.app").path, staged.path)
        } catch {
            try? await run("/usr/bin/hdiutil", "detach", volume.path, "-force")
            throw error
        }
        try await run("/usr/bin/hdiutil", "detach", volume.path, "-force")

        try requireSameSigner(staged)
        let info = NSDictionary(contentsOf: staged.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == release.version else { throw Failure.wrongVersion }

        _ = try files.replaceItemAt(installed, withItemAt: staged, options: .usingNewMetadataOnly)
    }

    /// Lets a download replace the app only if it is intact and signed with the certificate this copy
    /// is signed with. macOS uses the same rule to decide whether permissions carry over.
    static func requireSameSigner(_ candidate: URL) throws {
        var running: SecCode?
        try check(SecCodeCopySelf([], &running))
        var runningFile: SecStaticCode?
        try check(SecCodeCopyStaticCode(running!, [], &runningFile))
        var requirement: SecRequirement?
        try check(SecCodeCopyDesignatedRequirement(runningFile!, [], &requirement))
        var code: SecStaticCode?
        try check(SecStaticCodeCreateWithPath(candidate as CFURL, [], &code))
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        try check(SecStaticCodeCheckValidity(code!, flags, requirement))
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw Failure.security(status) }
    }

    private static func run(_ tool: String, _ arguments: String...) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    done.resume()
                } else {
                    done.resume(throwing: Failure.toolFailed(tool, finished.terminationStatus))
                }
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                done.resume(throwing: error)
            }
        }
    }
}
