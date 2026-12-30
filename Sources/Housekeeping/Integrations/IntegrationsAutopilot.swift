#if HOUSEKEEPER_DEV // Development builds only: the whole file is left out of release builds.
import AppKit
import HousekeepingCore

/// Screenshot steps (`HK_AUTOPILOT=integrations:<step>`), development only. Each one sends a real
/// Services request (a private pasteboard through the provider's Objective-C entry point) for a
/// fixture folder or app, so the shot shows exactly what Finder would open. None of them acts, and
/// they refuse to run without a development root.
///   integrations:space-lens   Show in Storage Atlas        ~/Library
///   integrations:duplicates   Find Duplicates in …      ~/Developer/site
///   integrations:uninstall    Uninstall with …          /Applications/Inkwell.app
///   integrations:refused      Uninstall with …          ~/Documents (not an app: alert)
///   integrations:refused-check  Check refusal alerts through screenshot and Objective-C entry points, then exit
@MainActor
enum IntegrationsAutopilot {
    static func schedule(router: IntegrationRouter) {
        guard let step = ProcessInfo.processInfo.environment["HK_AUTOPILOT"], step.hasPrefix("integrations:") else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.2)) // the main window and the shell autopilot go first
            run(String(step.dropFirst("integrations:".count)), router: router)
        }
    }

    static func run(_ step: String, router: IntegrationRouter) {
        let roots = router.roots
        guard roots.isOverridden else {
            IntegrationRouter.log.error("autopilot '\(step, privacy: .public)' refused: HK_ROOT is not set")
            return
        }
        if step == "refused-check" {
            Task { await checkRefusals(router: router) }
            return
        }
        let request: (FinderService, URL)? = switch step {
        case "space-lens": (.spaceLens, roots.home("Library"))
        case "duplicates": (.duplicates, roots.home("Developer/site"))
        case "uninstall": (.uninstall, roots.path("/Applications/Inkwell.app"))
        case "refused": (.uninstall, roots.home("Documents"))
        default: nil
        }
        guard let (service, url) = request, let provider = router.services else {
            IntegrationRouter.log.error("autopilot: unknown integrations step \(step, privacy: .public)")
            return
        }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        let problem = send(to: provider, pasteboard: pasteboard, service: service.rawValue)
        IntegrationRouter.log.notice("autopilot \(step, privacy: .public): \(problem ?? "taken", privacy: .public)")
    }

    /// Services return an autoreleased error string. Store it without taking ownership, as Finder
    /// does, and copy its text before draining the autorelease pool.
    @discardableResult
    private static func send(to provider: FinderServiceProvider, pasteboard: NSPasteboard, service: String) -> String? {
        autoreleasepool {
            var output: Unmanaged<NSString>?
            return withUnsafeMutablePointer(to: &output) { pointer in
                let error = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: NSString?.self)
                provider.handleFinderService(pasteboard, userData: service, error: AutoreleasingUnsafeMutablePointer(error))
                return pointer.pointee.map { $0.takeUnretainedValue() as String }
            }
        }
    }

    private static func checkRefusals(router: IntegrationRouter) async {
        guard router.roots.isOverridden, let provider = router.services else { finish("Fixture root or service provider missing", status: 1) }
        let roots = router.roots
        let documents = roots.home("Documents")
        let missing = roots.home("Missing folder")

        // Exercise the same screenshot step that originally crashed.
        autoreleasepool { run("refused", router: router) }
        await expectAlert(title: "HouseKeeper can't open this for “\(FinderService.uninstall.menuTitle)”",
                          message: IntegrationTargetError.notAnApp(documents.path).description)

        let cases: [(FinderService, URL)] = [
            (.uninstall, documents),
            (.spaceLens, missing),
            (.duplicates, missing),
        ]
        for _ in 0..<3 {
            for (service, url) in cases {
                let expected: String
                switch FinderServiceDecision.decide(userData: service.rawValue, urls: [url], enabled: true, roots: roots) {
                case .refused(_, let errors):
                    expected = errors.map(\.description).joined(separator: "\n")
                default:
                    finish("Fixture request was not refused: \(service.rawValue)", status: 1)
                }
                for useObjectiveC in [false, true] {
                    let pasteboard = NSPasteboard.withUniqueName()
                    pasteboard.clearContents()
                    pasteboard.writeObjects([url as NSURL])
                    let returned = useObjectiveC
                        ? sendThroughObjectiveC(to: provider, pasteboard: pasteboard, service: service.rawValue)
                        : send(to: provider, pasteboard: pasteboard, service: service.rawValue)
                    pasteboard.releaseGlobally()
                    guard returned == expected else {
                        finish("Unexpected service error: \(returned ?? "none"); expected \(expected)", status: 1)
                    }
                    await expectAlert(title: "HouseKeeper can't open this for “\(service.menuTitle)”", message: expected)
                }
            }
        }

        // An unknown service returns an error without presenting an alert.
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        for result in [
            send(to: provider, pasteboard: pasteboard, service: "unknown"),
            sendThroughObjectiveC(to: provider, pasteboard: pasteboard, service: "unknown"),
        ] {
            guard result == "HouseKeeper doesn't offer a service called unknown." else {
                finish("Unexpected unknown-service error: \(result ?? "none")", status: 1)
            }
        }
        finish("Finder refusal check passed: 19 alerts displayed and dismissed; screenshot and Objective-C requests returned the expected errors.", status: 0)
    }

    /// Dispatch through the Objective-C selector that Finder Services uses.
    private static func sendThroughObjectiveC(to provider: FinderServiceProvider, pasteboard: NSPasteboard, service: String) -> String? {
        typealias Implementation = @convention(c) (
            UnsafeRawPointer, Selector, UnsafeRawPointer, UnsafeRawPointer?,
            UnsafeMutablePointer<Unmanaged<NSString>?>
        ) -> Void
        let selector = NSSelectorFromString("handleFinderService:userData:error:")
        guard provider.responds(to: selector) else { finish("Finder service selector missing", status: 1) }
        let implementation = unsafeBitCast(provider.method(for: selector), to: Implementation.self)
        let data = service as NSString
        return autoreleasepool {
            var output: Unmanaged<NSString>?
            withExtendedLifetime((provider, pasteboard, data)) {
                implementation(UnsafeRawPointer(Unmanaged.passUnretained(provider).toOpaque()), selector,
                               UnsafeRawPointer(Unmanaged.passUnretained(pasteboard).toOpaque()),
                               UnsafeRawPointer(Unmanaged.passUnretained(data).toOpaque()), &output)
            }
            return output.map { $0.takeUnretainedValue() as String }
        }
    }

    private static func expectAlert(title: String, message: String) async {
        func descendants(_ view: NSView) -> [NSView] {
            [view] + view.subviews.flatMap { descendants($0) }
        }
        var found: (NSWindow, NSWindow, NSButton)?
        let shown = await Autopilot.waitUntil({
            for window in NSApp.windows {
                guard let sheet = window.attachedSheet, sheet.isVisible, let content = sheet.contentView else { continue }
                let views = descendants(content)
                let texts = views.compactMap { ($0 as? NSTextField)?.stringValue }
                if texts.contains(title), texts.contains(message),
                   let button = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == "OK" }) {
                    found = (window, sheet, button)
                    return true
                }
            }
            return false
        }, timeout: .seconds(10))
        guard shown, let (window, _, button) = found else {
            let visible = NSApp.windows.compactMap(\.attachedSheet).flatMap { sheet in
                sheet.contentView.map { descendants($0).compactMap { ($0 as? NSTextField)?.stringValue } } ?? []
            }
            finish("Alert missing: \(title) — \(message). Visible text: \(visible)", status: 1)
        }
        button.performClick(nil)
        let dismissed = await Autopilot.waitUntil({ window.attachedSheet == nil }, timeout: .seconds(10))
        guard dismissed else { finish("Alert did not dismiss: \(title)", status: 1) }
    }

    private static func finish(_ message: String, status: Int32) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(status)
    }
}
#endif
