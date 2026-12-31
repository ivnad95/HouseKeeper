import Foundation

/// How the navigation sidebar behaves (Settings › General).
public enum NavigationMode: String, Codable, CaseIterable, Sendable {
    /// Compact at rest; opens as an overlay when the pointer or keyboard focus reaches it.
    case automatic
    /// Always icons only, with a label beside the item under the pointer.
    case compact
    /// Always open with labels.
    case expanded
}

/// Which appearance the app's windows use (Settings › General). The house look is dark and is the default; the
/// earlier `system` value is no longer a choice, so files that still hold it fall back to the house look.
public enum AppearancePreference: String, Codable, CaseIterable, Sendable {
    case dark, light
}

extension KeyedDecodingContainer {
    /// A preference written by a newer edition falls back to the default. The Free and Pro apps share one settings
    /// file, and an unreadable file blocks removals until it is repaired, so an unknown name must not count as damage.
    /// A value of the wrong type still throws.
    func decodePreference<P: RawRepresentable>(_ type: P.Type, forKey key: Key) throws -> P? where P.RawValue == String {
        try decodeIfPresent(String.self, forKey: key).flatMap(P.init(rawValue:))
    }
}
