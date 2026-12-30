/// What decides whether decorative motion (the living background, the edge beam, idle shimmer) may run in a window.
/// The app fills this in from window, application and power notifications; see `Shell/AmbientActivity.swift`.
public struct AmbientConditions: Equatable, Sendable {
    /// Some part of the window is on screen and not covered.
    public var windowVisible: Bool
    public var windowMiniaturised: Bool
    public var applicationActive: Bool
    /// The system's Reduce Motion or the app's own setting.
    public var reduceMotion: Bool
    public var lowPowerMode: Bool

    public init(windowVisible: Bool = false, windowMiniaturised: Bool = false, applicationActive: Bool = false,
                reduceMotion: Bool = false, lowPowerMode: Bool = false) {
        self.windowVisible = windowVisible
        self.windowMiniaturised = windowMiniaturised
        self.applicationActive = applicationActive
        self.reduceMotion = reduceMotion
        self.lowPowerMode = lowPowerMode
    }

    public var allowsMotion: Bool {
        windowVisible && !windowMiniaturised && applicationActive && !reduceMotion && !lowPowerMode
    }
}
