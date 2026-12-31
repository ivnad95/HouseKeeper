import Foundation
import Testing
@testable import HousekeepingCore

@Suite("Interface preferences")
struct InterfacePreferencesTests {
    private func decode(_ json: String) throws -> AppSettings {
        try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    }

    @Test func defaults() throws {
        #expect(AppSettings().navigationMode == .automatic)
        #expect(AppSettings().appearance == .dark)
        #expect(try decode("{}") == AppSettings())
    }

    /// The earlier build wrote `system` by default; those files open in the house look.
    @Test func earlierSystemChoiceOpensInTheHouseLook() throws {
        #expect(try decode(#"{"appearance":"system"}"#).appearance == .dark)
        #expect(try decode(#"{"appearance":"light"}"#).appearance == .light)
    }

    @Test func olderFilesKeepTheSidebarChoice() throws {
        #expect(try decode(#"{"keepSidebarExpanded":true}"#).navigationMode == .expanded)
        #expect(try decode(#"{"keepSidebarExpanded":false}"#).navigationMode == .automatic)
        #expect(try decode(#"{"keepSidebarExpanded":true,"navigationMode":"compact"}"#).navigationMode == .compact)
    }

    @Test(arguments: NavigationMode.allCases, AppearancePreference.allCases)
    func roundTrip(mode: NavigationMode, appearance: AppearancePreference) throws {
        var settings = AppSettings()
        settings.navigationMode = mode
        settings.appearance = appearance
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }

    /// Removals stay available: an unknown name from another edition is not a damaged settings file.
    @Test func unknownNamesFallBackAndWrongTypesThrow() throws {
        let settings = try decode(#"{"navigationMode":"floating","appearance":"sepia","reduceMotion":true}"#)
        #expect(settings.navigationMode == .automatic)
        #expect(settings.appearance == .dark)
        #expect(settings.reduceMotion)
        #expect(throws: DecodingError.self) { try decode(#"{"navigationMode":3}"#) }
    }
}
