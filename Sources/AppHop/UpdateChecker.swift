import AppKit

private struct GitHubRelease: Decodable {
    let tagName: String
    let htmlURL: URL

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }
}

/// Asks GitHub for the latest release. Updates are downloaded by hand from the release page.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        let version: String
        let url: URL
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case failed
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheck: Date?

    static let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/LucaPon/apphop/releases/latest")!
    private static let interval: TimeInterval = 24 * 60 * 60

    private let session = URLSession(configuration: .ephemeral)
    private var timer: Timer?

    var availableRelease: Release? {
        if case .available(let release) = state { release } else { nil }
    }

    func start() {
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
    }

    func checkIfDue() {
        guard Preferences.checkForUpdates, state != .checking else { return }
        if let lastCheck, Date().timeIntervalSince(lastCheck) < Self.interval { return }
        Task { await check() }
    }

    @discardableResult
    func check() async -> State {
        guard state != .checking else { return state }
        state = .checking
        state = await fetchState()
        lastCheck = Date()
        return state
    }

    func download() {
        NSWorkspace.shared.open(availableRelease?.url ?? URL(string: "https://github.com/LucaPon/apphop/releases/latest")!)
    }

    private func fetchState() async -> State {
        var request = URLRequest(url: Self.latestReleaseURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .failed }
        if status == 404 { return .upToDate }
        guard status == 200, let release = try? JSONDecoder().decode(GitHubRelease.self, from: data) else { return .failed }
        let version = release.tagName.hasPrefix("v") ? String(release.tagName.dropFirst()) : release.tagName
        guard Self.isNewer(version, than: Self.currentVersion) else { return .upToDate }
        return .available(Release(version: version, url: release.htmlURL))
    }

    static func isNewer(_ version: String, than current: String) -> Bool {
        let lhs = version.split(separator: ".").map { Int($0) ?? 0 }
        let rhs = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(lhs.count, rhs.count) {
            let a = index < lhs.count ? lhs[index] : 0
            let b = index < rhs.count ? rhs[index] : 0
            if a != b { return a > b }
        }
        return false
    }
}
