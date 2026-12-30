import Foundation

/// Which release the user was last told about, so each one is announced once. Version and build both count: a newer
/// build of the same version is announced again, and so is a newer version whose build number happens to be lower.
public struct ReleaseNotice: Equatable, Sendable {
    public let version: String
    public let build: String?

    static let key = "HouseKeeper.Free.lastNotifiedRelease.v2"
    /// Written by older builds: the build number alone.
    static let legacyKey = "HouseKeeper.Free.lastNotifiedBuild.v1"
    /// Every release those builds could announce had this version.
    static let legacyVersion = "0.1.0"

    public init(version: String, build: String?) {
        self.version = version
        self.build = build
    }

    public init(_ release: ReleaseInfo) {
        self.init(version: release.version, build: release.build)
    }

    public static func isDue(for release: ReleaseInfo, after last: ReleaseNotice?) -> Bool {
        guard let last else { return true }
        return ReleaseVerdict.isNewer(release, than: InstalledVersion(version: last.version, build: last.build))
    }

    /// Nil when nothing was announced yet, or when the stored value isn't readable.
    public static func last(in defaults: UserDefaults) -> ReleaseNotice? {
        if let tag = defaults.string(forKey: key).flatMap(FreeGitHubReleaseFeed.Tag.init) {
            return ReleaseNotice(version: tag.version, build: tag.build)
        }
        let build = defaults.integer(forKey: legacyKey)
        return build > 0 ? ReleaseNotice(version: legacyVersion, build: String(build)) : nil
    }

    public func save(in defaults: UserDefaults) {
        defaults.set("free-\(version)-build-\(build ?? "")", forKey: Self.key)
    }
}
