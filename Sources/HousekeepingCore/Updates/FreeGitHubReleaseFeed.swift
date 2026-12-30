import Foundation

/// The only public, manual-update channel for HouseKeeper Free: published releases of the public repository
/// tagged `free-X.Y.Z-build-N`. GitHub authenticates the response over HTTPS. The asset digest describes the
/// published bytes; it is not a Sparkle signature or Apple notarisation. The app never downloads or installs the DMG.
public enum FreeGitHubReleaseFeed {
    /// GitHub lists releases by commit date, not by version, so the newest one can be on any page.
    static let perPage = 30
    /// A fixed bound: at most this many requests per check, whatever the server says.
    static let maxPages = 5
    /// Applies to each page separately.
    static let responseLimit = 512 * 1024
    /// The oldest macOS any Free release runs on (`Package.swift`, `LSMinimumSystemVersion`).
    static let defaultMinimumSystem = "14.0"

    private static let apiBase = "https://api.github.com/repos/ivnad95/HouseKeeper/releases"
    private static let webBase = "https://github.com/ivnad95/HouseKeeper/releases"
    private static let filename = "Housekeeper.dmg"

    /// The first page. Identifies this channel as a `ReleaseFeedLocation`.
    public static let endpoint = pageURL(1)

    /// Page addresses are only ever built here. The `Link` header never supplies an address.
    static func pageURL(_ page: Int) -> URL {
        URL(string: "\(apiBase)?per_page=\(perPage)&page=\(page)")!
    }

    static func isPage(_ url: URL) -> Bool { (1...maxPages).contains { pageURL($0) == url } }

    // MARK: Tags

    /// What a tag says. The tag is the source of truth for version and build: it is unique, it names the download
    /// address, and it can't be reworded later like a title.
    struct Tag: Equatable {
        let version: String
        let build: String

        init?(_ text: String) {
            // No leading zeros, so each version and build has exactly one spelling.
            guard let match = text.wholeMatch(
                of: /free-((?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8}))-build-([1-9][0-9]{0,17})/)
            else { return nil }
            version = String(match.output.1)
            build = String(match.output.2)
        }
    }

    // MARK: Parsing

    struct Page: Equatable {
        /// The usable Free releases on the page, in no particular order.
        let releases: [ReleaseInfo]
        /// Every entry on the page, usable or not. A full page suggests that another one follows.
        let entryCount: Int
    }

    /// The release title isn't decoded at all. It is free text for people ("HouseKeeper" became "Housekeeper" in
    /// build 172), so a cosmetic change must neither hide a release nor alter its version. `target_commitish` isn't
    /// checked either: GitHub reports whatever the release was created from, which is a branch name for build 130.
    private struct Entry: Decodable {
        let tag_name: String
        let prerelease: Bool
        let draft: Bool
        let published_at: String?
        let body: String?
        let assets: [Lenient<Asset>]
    }

    private struct Asset: Decodable {
        let name: String
        let state: String
        let digest: String?
        let browser_download_url: String
        let size: Int
    }

    /// Decodes to nil instead of failing the whole list, so one malformed release can't hide the valid ones.
    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) { value = try? Value(from: decoder) }
    }

    static func parse(_ data: Data) throws(ReleaseFeedError) -> Page {
        guard data.count <= responseLimit else { throw .tooLarge }
        guard let entries = try? JSONDecoder().decode([Lenient<Entry>].self, from: data) else { throw .unreadableList }
        return Page(releases: entries.compactMap { $0.value.flatMap(release) }, entryCount: entries.count)
    }

    private static func release(_ entry: Entry) -> ReleaseInfo? {
        guard !entry.draft, !entry.prerelease, let tag = Tag(entry.tag_name),
              let published = entry.published_at.flatMap(ReleaseFeed.date),
              let minimumSystem = minimumSystem(statedIn: entry.body ?? ""),
              let details = URL(string: "\(webBase)/tag/\(entry.tag_name)") else { return nil }

        let assets = entry.assets.compactMap(\.value).filter { $0.name == filename }
        guard assets.count == 1, let asset = assets.first, asset.state == "uploaded", asset.size > 0,
              let digest = asset.digest, digest.wholeMatch(of: /sha256:[a-f0-9]{64}/) != nil,
              asset.browser_download_url == "\(webBase)/download/\(entry.tag_name)/\(filename)" else { return nil }
        // The release body is never shown: only fixed text and validated fields reach the interface.
        return ReleaseInfo(version: tag.version, build: tag.build, minimumSystem: minimumSystem, published: published,
                           notes: "The release page on GitHub has the release notes and the SHA-256 checksum.",
                           downloadURL: details)
    }

    /// GitHub has no field for a required macOS, so a release states one on its own line of the release notes:
    /// `Minimum macOS: 15.0`. Without that line it is 14.0. Other sentences that mention macOS are ignored, because
    /// "fixes a problem on macOS 15 or later" isn't a requirement. Several lines: the highest counts. Returns nil when
    /// such a line has no readable version, as the requirement is then unknown and the release must not be offered.
    static func minimumSystem(statedIn body: String) -> String? {
        var highest = defaultMinimumSystem
        for line in body.split(whereSeparator: \.isNewline) {
            let plain = line.filter { !"*_`".contains($0) }.drop { $0.isWhitespace || $0 == "-" }.lowercased()
            guard let match = plain.wholeMatch(of: /minimum macos(?: version)?\s*:(.*)/) else { continue }
            var stated = match.output.1.trimmingCharacters(in: .whitespaces)
            if stated.hasPrefix("macos ") { stated = String(stated.dropFirst(6)) }
            if stated.hasSuffix(" or later") { stated = String(stated.dropLast(9)) }
            guard ReleaseFeed.isSystemVersion(stated) else { return nil }
            if VersionComparator.isNewer(stated, than: highest) { highest = stated }
        }
        return highest
    }

    // MARK: Choosing

    /// A cached or displayed Free release may only open its canonical tag page in the public repository.
    public static func permitsDetailsURL(_ url: URL) -> Bool { tag(inDetailsURL: url) != nil }

    private static func tag(inDetailsURL url: URL) -> Tag? {
        let prefix = webBase + "/tag/"
        let address = url.absoluteString
        return address.hasPrefix(prefix) ? Tag(String(address.dropFirst(prefix.count))) : nil
    }

    /// A `CFBundleVersion` as this channel writes it.
    public static func buildNumber(_ raw: String?) -> Int? {
        guard let raw, raw.wholeMatch(of: /[1-9][0-9]{0,17}/) != nil else { return nil }
        return Int(raw)
    }

    /// Judges one release, for example a cached one. Nil when the installed copy can't be compared, or when the
    /// record isn't a release of this channel (older builds cached `free-preview-` pages of the renamed repository).
    public static func judge(_ latest: ReleaseInfo, installed: InstalledVersion, system: SystemVersion) -> ReleaseVerdict? {
        guard let tag = tag(inDetailsURL: latest.downloadURL), tag.version == latest.version, tag.build == latest.build,
              canCompare(installed) else { return nil }
        return ReleaseVerdict.judge(latest, installed: installed, system: system)
    }

    /// Both the version (compared first) and the build are needed to tell which copy is newer.
    static func canCompare(_ installed: InstalledVersion) -> Bool {
        installed.version.first.map { $0.isASCII && $0.isNumber } == true && buildNumber(installed.build) != nil
    }

    /// The newest release this Mac can run, if it is newer than the installed copy. If only releases for a later macOS
    /// are newer, the verdict says so without offering one. Nil when there is no release at all.
    static func choose(from releases: [ReleaseInfo], installed: InstalledVersion, system: SystemVersion) -> ReleaseVerdict? {
        func newest(_ list: [ReleaseInfo]) -> ReleaseInfo? {
            list.max { ReleaseVerdict.isNewer($1, than: InstalledVersion(version: $0.version, build: $0.build)) }
        }
        let compatible = releases.filter { $0.minimumSystem.map(system.satisfies) ?? true }
        if let best = newest(compatible), ReleaseVerdict.isNewer(best, than: installed) { return .available(best) }
        return newest(releases).map { ReleaseVerdict.judge($0, installed: installed, system: system) }
    }
}
