import Foundation
import Observation
import CastleKit

/// A complete presentation of the same screens and state (ADR 0013). Cinema is the default.
enum Look: String, CaseIterable, Identifiable, Sendable, Codable {
    case cinema, signal, gallery

    var id: String { rawValue }

    /// Cinema and Signal are dark always; Gallery follows the system appearance (ADR 0013).
    var alwaysDark: Bool { self != .gallery }

    var displayName: String {
        switch self {
        case .cinema: String(localized: "Cinema")
        case .signal: String(localized: "Signal")
        case .gallery: String(localized: "Gallery")
        }
    }

    /// One line under the name in Settings › Appearance.
    var tagline: String {
        switch self {
        case .cinema: String(localized: "Dark, lit by what's playing.")
        case .signal: String(localized: "Your screens, on the air around you.")
        case .gallery: String(localized: "Big type, fine lines, light or dark.")
        }
    }
}

/// The person's look and primary colour (ADR 0012, 0013), kept in the app group's defaults so the
/// "Cast with Castle" share extension shows the same look. Both apply instantly.
@MainActor @Observable
final class Appearance {
    private(set) var look: Look
    private(set) var primaryFamily: String

    @ObservationIgnored private let defaults: UserDefaults

    private static let lookKey = "appearance.look"
    private static let primaryKey = "appearance.primary"

    init(defaults: UserDefaults? = nil) {
        let store = defaults ?? UserDefaults(suiteName: ShareInbox.appGroup) ?? .standard
        self.defaults = store
        look = store.string(forKey: Self.lookKey).flatMap(Look.init(rawValue:)) ?? .cinema
        primaryFamily = Self.validFamily(store.string(forKey: Self.primaryKey))
    }

    func setLook(_ look: Look) {
        guard look != self.look else { return }
        self.look = look
        defaults.set(look.rawValue, forKey: Self.lookKey)
    }

    func setPrimary(_ family: String) {
        let valid = Self.validFamily(family)
        guard valid != primaryFamily else { return }
        primaryFamily = valid
        defaults.set(valid, forKey: Self.primaryKey)
    }

    /// Picks up a change made by the other process (app or extension).
    func reload() {
        let storedLook = defaults.string(forKey: Self.lookKey).flatMap(Look.init(rawValue:)) ?? .cinema
        if storedLook != look { look = storedLook }
        let storedFamily = Self.validFamily(defaults.string(forKey: Self.primaryKey))
        if storedFamily != primaryFamily { primaryFamily = storedFamily }
    }

    static func validFamily(_ family: String?) -> String {
        guard let family, CastlePrimaryOptions.families.contains(family) else { return CastlePrimaryOptions.defaultFamily }
        return family
    }

    /// The family's name, for VoiceOver and the colour picker.
    static func familyName(_ family: String) -> String {
        switch family {
        case "pink": String(localized: "Pink")
        case "red": String(localized: "Red")
        case "orange": String(localized: "Orange")
        case "amber": String(localized: "Amber")
        case "yellow": String(localized: "Yellow")
        case "lime": String(localized: "Lime")
        case "green": String(localized: "Green")
        case "emerald": String(localized: "Emerald")
        case "teal": String(localized: "Teal")
        case "cyan": String(localized: "Cyan")
        case "sky": String(localized: "Sky")
        case "blue": String(localized: "Blue")
        case "indigo": String(localized: "Indigo")
        case "violet": String(localized: "Violet")
        case "purple": String(localized: "Purple")
        default: family.capitalized
        }
    }
}
