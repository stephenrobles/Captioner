import Foundation
import Observation

/// The keyboard control settings, kept in user defaults. Mac only.
@Observable
final class ControlSettings {
    static let shared = ControlSettings()

    static let skipIntervalRange: ClosedRange<Double> = 1...60

    var style: ControlStyle {
        didSet { defaults.set(style.rawValue, forKey: "controlStyle") }
    }
    var shortcuts: PlaybackShortcuts {
        didSet { if let data = try? JSONEncoder().encode(shortcuts) { defaults.set(data, forKey: "playbackShortcuts") } }
    }
    /// How far Skip Back and Skip Forward move, in seconds.
    var skipInterval: Double {
        didSet {
            let clamped = min(max(skipInterval, Self.skipIntervalRange.lowerBound), Self.skipIntervalRange.upperBound)
            if clamped != skipInterval { skipInterval = clamped; return }
            defaults.set(skipInterval, forKey: "skipInterval")
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style = defaults.string(forKey: "controlStyle").flatMap(ControlStyle.init) ?? .editor
        shortcuts = defaults.data(forKey: "playbackShortcuts").flatMap { try? JSONDecoder().decode(PlaybackShortcuts.self, from: $0) } ?? .default
        let saved = defaults.double(forKey: "skipInterval")
        skipInterval = saved > 0 ? min(max(saved, Self.skipIntervalRange.lowerBound), Self.skipIntervalRange.upperBound) : 5
    }

    func resetToDefaults() {
        style = .editor
        shortcuts = .default
        skipInterval = 5
    }
}
