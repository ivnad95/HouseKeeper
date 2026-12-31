import Foundation
import Testing
@testable import HousekeepingCore

/// Answers for GitHub's fixed page addresses. Every check asks for the same URLs, so each test marks its session with
/// its own header and only sees its own answers.
final class StubGitHubProtocol: URLProtocol, @unchecked Sendable {
    enum Reply: Sendable {
        case answer(Int, headers: [String: String] = [:], Data = Data())
        case failure(URLError.Code)
    }

    static let header = "X-Stub-ID"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [String: [URL: Reply]] = [:]
    nonisolated(unsafe) private static var asked: [String: [URL]] = [:]

    static func serve(_ id: String, _ page: Int, _ reply: Reply) {
        lock.withLock { replies[id, default: [:]][FreeGitHubReleaseFeed.pageURL(page)] = reply }
    }
    static func requests(_ id: String) -> [URL] { lock.withLock { asked[id] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let id = request.value(forHTTPHeaderField: Self.header) else { return }
        let reply = Self.lock.withLock { () -> Reply? in
            Self.asked[id, default: []].append(url)
            return Self.replies[id]?[url]
        }
        switch reply ?? .answer(404) {
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .answer(let status, let headers, let body):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

@Suite("Checking GitHub for a HouseKeeper Free release")
struct FreeReleaseCheckTests {
    let id = UUID().uuidString
    static let next = ["Link": "<https://evil.example/releases?page=2>; rel=\"next\", <https://evil.example/x>; rel=\"last\""]
    static let update = "free-0.2.0-build-200"

    private func check(build: String? = "149") async -> ReleaseCheckResult {
        let id = id
        let fetcher = ReleaseFeedFetcher(roots: .system) {
            $0.protocolClasses = [StubGitHubProtocol.self]
            $0.httpAdditionalHeaders?[StubGitHubProtocol.header] = id
        }
        return await ReleaseChecker(fetcher: fetcher).check(.remote(FreeGitHubReleaseFeed.endpoint),
                                                            installed: .init(version: "0.1.0", build: build), system: SystemVersion(14, 6))
    }

    private func serve(_ page: Int, _ tags: [String], headers: [String: String] = [:]) throws {
        StubGitHubProtocol.serve(id, page, .answer(200, headers: headers, try GitHubEntry.data(tags.map { GitHubEntry.make($0) })))
    }

    private var pagesAsked: [URL] { StubGitHubProtocol.requests(id) }

    private func offered(_ result: ReleaseCheckResult) -> String? {
        guard case .verdict(.available(let release)) = result else { return nil }
        return release.downloadURL.lastPathComponent
    }

    @Test func pageAddressesAreFixed() {
        #expect(FreeGitHubReleaseFeed.endpoint.absoluteString
            == "https://api.github.com/repos/ivnad95/HouseKeeper/releases?per_page=30&page=1")
        #expect(FreeGitHubReleaseFeed.isPage(FreeGitHubReleaseFeed.pageURL(FreeGitHubReleaseFeed.maxPages)))
        #expect(!FreeGitHubReleaseFeed.isPage(FreeGitHubReleaseFeed.pageURL(FreeGitHubReleaseFeed.maxPages + 1)))
    }

    @Test func aShortOnlyPageNeedsOneRequest() async throws {
        try serve(1, ["v0.2.308", Self.update, "free-0.1.0-build-172"])
        #expect(offered(await check()) == Self.update)
        #expect(pagesAsked == [FreeGitHubReleaseFeed.pageURL(1)])
    }

    /// The Link header says that there is a next page; its address is ignored.
    @Test func findsAReleaseOnALaterPageAtItsOwnAddress() async throws {
        try serve(1, ["free-0.1.0-build-172"], headers: Self.next)
        try serve(2, [Self.update])
        #expect(offered(await check()) == Self.update)
        #expect(pagesAsked == [1, 2].map(FreeGitHubReleaseFeed.pageURL))
    }

    @Test func aFullPageIsFollowedWithoutALinkHeader() async throws {
        try serve(1, Array(repeating: "free-preview-8666af4", count: FreeGitHubReleaseFeed.perPage))
        try serve(2, [Self.update])
        #expect(offered(await check()) == Self.update)
    }

    @Test func stopsAtTheFixedNumberOfPages() async throws {
        for page in 1...FreeGitHubReleaseFeed.maxPages + 2 { try serve(page, ["free-0.1.0-build-\(page)"], headers: Self.next) }
        #expect(await check() == .failed(ReleaseFeedError.listTooLong.description))
        #expect(pagesAsked == (1...FreeGitHubReleaseFeed.maxPages).map(FreeGitHubReleaseFeed.pageURL))
        try serve(1, [Self.update], headers: Self.next)
        #expect(offered(await check()) == Self.update)
    }

    @Test func aFailedLaterPageKeepsAFoundUpdateButNeverClaimsUpToDate() async throws {
        try serve(1, [Self.update], headers: Self.next)
        StubGitHubProtocol.serve(id, 2, .failure(.timedOut))
        #expect(offered(await check()) == Self.update)
        try serve(1, ["free-0.1.0-build-149"], headers: Self.next)
        #expect(await check() == .failed(ReleaseFetchError.timedOut.description))
    }

    @Test(arguments: [
        (.failure(.notConnectedToInternet), "This Mac appears to be offline."),
        (.failure(.timedOut), "The update server didn't answer in time."),
        (.failure(.cannotConnectToHost), "The update server couldn't be reached."),
        (.answer(404), "The list of releases wasn't found on the update server (HTTP 404)."),
        (.answer(503), "The update server has a problem at the moment (HTTP 503). Try again later."),
        (.answer(403), "The update server answered with HTTP status 403."),
        (.answer(429), "The update server is limiting requests from this network. Try again later."),
        (.answer(403, headers: ["x-ratelimit-remaining": "0"]), "The update server is limiting requests from this network. Try again later."),
        (.answer(200, Data("[{".utf8)), "The list of releases on GitHub couldn't be read. Try again later."),
        (.answer(200, Data("[]".utf8)), "No HouseKeeper Free release was found on GitHub."),
        (.answer(200, Data(repeating: 0x20, count: FreeGitHubReleaseFeed.responseLimit + 1)), "The update feed is unexpectedly large."),
    ] as [(StubGitHubProtocol.Reply, String)])
    func failuresAreExplainedAndNotRetried(_ reply: StubGitHubProtocol.Reply, _ message: String) async {
        StubGitHubProtocol.serve(id, 1, reply)
        #expect(await check() == .failed(message))
        #expect(pagesAsked.count == 1)
    }

    @Test func aCopyWithoutABuildNumberIsNotComparedAndAsksNothing() async {
        #expect(await check(build: nil) == .failed("This copy has no valid version and build number, so releases can't be compared."))
        #expect(pagesAsked.isEmpty)
    }

    @Test func rateLimitTimes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func limit(_ status: Int, _ headers: [String: String]) -> ReleaseFetchError? {
            ReleaseFeedFetcher.rateLimit(HTTPURLResponse(url: FreeGitHubReleaseFeed.endpoint, statusCode: status, httpVersion: nil,
                                                         headerFields: headers)!, now: now)
        }
        #expect(limit(429, ["Retry-After": "60"]) == .rateLimited(until: now.addingTimeInterval(60)))
        #expect(limit(403, ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "1800000600"]) == .rateLimited(until: now.addingTimeInterval(600)))
        for odd in ["-5", "nan", "inf", "99999999", "soon"] { #expect(limit(429, ["Retry-After": odd]) == .rateLimited(until: nil)) }
        #expect(limit(403, ["x-ratelimit-remaining": "12"]) == nil)
        #expect(limit(200, ["x-ratelimit-remaining": "0"]) == nil)
        #expect(ReleaseFetchError.rateLimited(until: now).description.contains("Try again after "))
    }

    /// GitHub's pages are pinned: even an HTTPS redirect, as a renamed repository gives, is refused.
    @Test(arguments: ["https://api.github.com/repositories/1479913560/releases", "http://api.github.com/", "https://example.org/"])
    func refusesEveryRedirect(_ target: String) async {
        let page = FreeGitHubReleaseFeed.endpoint
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: URL(string: target)!)
        let response = HTTPURLResponse(url: page, statusCode: 301, httpVersion: "HTTP/1.1", headerFields: ["Location": target])!
        let redirects = HTTPSOnlyRedirects(pinnedURL: page)
        #expect(await redirects.urlSession(session, task: session.dataTask(with: request),
                                           willPerformHTTPRedirection: response, newRequest: request) == nil)
        #expect(redirects.didRefuse)
    }
}
