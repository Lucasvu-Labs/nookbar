/// The welcome window's steps, in order (ONB-01). The raw value is what `settings.json` keeps.
public enum WelcomeStep: String, CaseIterable, Sendable {
    /// What NookBar is and where its icon is.
    case about
    /// Accessibility and Screen Recording, with Allow… and Not Now.
    case permissions
    /// Open at login, off until the user turns it on.
    case openAtLogin = "open-at-login"
    /// Where Settings are, with Open Settings.
    case settings

    /// 1 to 4.
    public var number: Int {
        (Self.allCases.firstIndex(of: self) ?? 0) + 1
    }

    public var next: WelcomeStep? {
        let index = Self.allCases.firstIndex(of: self) ?? 0
        return index + 1 < Self.allCases.count ? Self.allCases[index + 1] : nil
    }

    public var previous: WelcomeStep? {
        let index = Self.allCases.firstIndex(of: self) ?? 0
        return index > 0 ? Self.allCases[index - 1] : nil
    }
}

/// Where the welcome window stands (ONB-01): done once the user presses Done, Skip or Open Settings, or closes the
/// window; until then, the step it shows, where the next launch opens it again.
public struct WelcomeState: Equatable, Sendable {
    /// `-NookBarOnboarding show` or `skip` (ONB-04): Debug and measure builds only.
    public enum Override: String, Sendable {
        case show, skip
    }

    public var done: Bool
    public var step: WelcomeStep
    /// The fields of the state this build does not know, written back as they were.
    public var otherFields: [String: JSONValue]

    public init(done: Bool = false, step: WelcomeStep = .about, otherFields: [String: JSONValue] = [:]) {
        self.done = done
        self.step = step
        self.otherFields = otherFields
    }

    /// The step the welcome window opens at as NookBar starts, or nil when it stays closed.
    public func stepToShow(override: Override?) -> WelcomeStep? {
        switch override {
        case .skip: nil
        case .show: done ? .about : step
        case nil: done ? nil : step
        }
    }
}

extension WelcomeState: Codable {
    private enum CodingKeys: String, CodingKey {
        case done, step
    }

    /// A missing value reads as its default, and a step this build does not know as the first one.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let step = (try? container.decodeIfPresent(String.self, forKey: .step)).flatMap { WelcomeStep(rawValue: $0) }
        self.init(
            done: (try? container.decodeIfPresent(Bool.self, forKey: .done)) ?? false,
            step: step ?? .about,
            otherFields: JSONValue.otherFields(in: decoder, besides: ["done", "step"]))
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.encode(otherFields, to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(done, forKey: .done)
        try container.encode(step.rawValue, forKey: .step)
    }
}
