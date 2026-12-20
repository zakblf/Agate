import Foundation

// "Agate" in Share, as Settings › Save to Agate sets it: the app writes
// these in the app group, the sheet reads them. Shared by both targets.

/// A base of a vault: the vault's id in the app's list, and the base's
/// path as Save to Agate keeps it, without `.lockedbase`, so locking a
/// base or removing its lock changes nothing.
struct SharePlace: Hashable, Codable {
    var vault: UUID
    var base: String
}

/// How the sheet behaves, picked in Settings › Save to Agate.
struct ShareSettings: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        /// The sheet shows the note to check and change before Save.
        case full
        /// The note is saved at once; the sheet confirms it, with Edit
        /// and Undo for a moment.
        case quick

        var id: Self { self }
    }

    /// The base the sheet starts on when no rule names the site.
    enum Proposal: String, Codable, CaseIterable, Identifiable {
        case lastUsed
        case lastOpened
        case fixed

        var id: Self { self }
    }

    /// What follows Save.
    enum After: String, Codable, CaseIterable, Identifiable {
        /// Back to the page shared.
        case stay
        /// A notification opens the note in Agate; Agate also opens on it
        /// the next time it comes up.
        case openNote

        var id: Self { self }
    }

    /// What the sheet fills in a base: the fields given, nil for all of
    /// them, the page's text, and the template, nil for the base's first.
    struct BasePick: Codable, Equatable {
        var fields: [String]?
        var content = true
        var template: String?
    }

    /// A site's base: pages of this site start on it, whatever the
    /// proposal.
    struct SiteRule: Codable, Equatable, Identifiable {
        var id = UUID()
        /// The site, without `www.`: `x.com`, `lemonde.fr`.
        var site: String
        var place: SharePlace
    }

    var mode = Mode.full
    var proposal = Proposal.lastUsed
    /// The base `Proposal.fixed` starts on.
    var fixed: SharePlace?
    var after = After.stay
    var rules: [SiteRule] = []
    /// Bases left out of the sheet. Every other base is offered, so a new
    /// base shows up without a visit to Settings.
    var hidden: [SharePlace] = []
    /// What is filled in each base; a base without one gets every field
    /// and the page's text.
    var picks: [String: BasePick] = [:]

    // MARK: Reading

    func pick(for place: SharePlace) -> BasePick {
        picks[Self.pickKey(place)] ?? BasePick()
    }

    mutating func setPick(_ pick: BasePick, for place: SharePlace) {
        picks[Self.pickKey(place)] = pick == BasePick() ? nil : pick
    }

    func isOffered(_ place: SharePlace) -> Bool {
        !hidden.contains(place)
    }

    mutating func setOffered(_ isOffered: Bool, _ place: SharePlace) {
        hidden.removeAll { $0 == place }
        if !isOffered { hidden.append(place) }
    }

    func rule(forSite site: String) -> SiteRule? {
        guard !site.isEmpty else { return nil }
        // `news.lemonde.fr` follows the rule for `lemonde.fr`.
        return rules.first { site == $0.site || site.hasSuffix("." + $0.site) }
    }

    /// Makes `place` the base of `site`, or removes the rule with nil.
    mutating func setRule(_ place: SharePlace?, forSite site: String) {
        rules.removeAll { $0.site == site }
        if let place { rules.append(SiteRule(site: site, place: place)) }
    }

    private static func pickKey(_ place: SharePlace) -> String {
        place.vault.uuidString + "/" + place.base
    }

    /// A site as rules name it: the host of an address or of what is
    /// typed, lowercase, without `www.`.
    static func site(of text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let host = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed)?.host() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: Stored

    private static let key = "shareSettings"
    private static let lastUsedKey = "shareLastBase"
    private static let lastOpenedKey = "shareLastOpenedBase"
    private static let pendingKey = "sharePendingNote"

    static func load() -> ShareSettings {
        guard let data = AppGroup.defaults?.data(forKey: key),
              let settings = try? JSONDecoder().decode(ShareSettings.self, from: data)
        else { return ShareSettings() }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { AppGroup.defaults?.set(data, forKey: Self.key) }
    }

    /// The base a note was last saved to from the sheet.
    static var lastUsed: SharePlace? {
        get { read(lastUsedKey) }
        set { write(newValue, lastUsedKey) }
    }

    /// The base last opened in Agate.
    static var lastOpened: SharePlace? {
        get { read(lastOpenedKey) }
        set { write(newValue, lastOpenedKey) }
    }

    /// A note the sheet saved for Agate to open, and when.
    struct PendingNote: Codable {
        var vault: UUID
        /// The note's path in the vault.
        var path: String
        var date: Date
    }

    static var pendingNote: PendingNote? {
        get { read(pendingKey) }
        set { write(newValue, pendingKey) }
    }

    private static func read<T: Decodable>(_ key: String) -> T? {
        guard let data = AppGroup.defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func write<T: Encodable>(_ value: T?, _ key: String) {
        guard let value, let data = try? JSONEncoder().encode(value) else {
            AppGroup.defaults?.removeObject(forKey: key)
            return
        }
        AppGroup.defaults?.set(data, forKey: key)
    }
}
