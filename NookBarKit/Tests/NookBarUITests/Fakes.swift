import NookBarCore

final class FakeLanguageStore: LanguagePreferenceStoring {
    var appleLanguages: [String]?

    init(_ appleLanguages: [String]? = nil) {
        self.appleLanguages = appleLanguages
    }
}

final class FakeRestarter: AppRestarting {
    var restarts = 0

    func restart() {
        restarts += 1
    }
}
