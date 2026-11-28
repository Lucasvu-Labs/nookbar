#if DEBUG
    import AppKit
    import NookBarCore
    import NookBarUI

    /// `make snapshots` (Debug builds only): started with `-NookBarSnapshots <folder>`, NookBar draws its windows there:
    /// Settings' General, Permissions and About in light and dark, the reset and restart questions, the restart note,
    /// About naming a set-aside data file, Permissions with one permission granted and one turned off, the permission
    /// helper for each permission, Open at login
    /// on, waiting for approval and failing, the welcome window's four steps, and Menu Bar read, not allowed, stale,
    /// partial, reading and not answering, and Permissions naming NookBarScanner, Menu Bar's Hiding section after an
    /// unclean session, with its items out of order and with its other notices, Settings › Secondary Bar, Widgets and
    /// Shortcuts, the secondary bar's and Quick Search's states, and the six icon styles, each as a PNG with its text. It
    /// writes its menus' items as text and quits. It adds no status item, skips the single-copy check, opens no data
    /// folder, asks macOS for nothing and writes none of NookBar's defaults: its stores are in memory, and the
    /// adapters behind About, Permissions and Open at login do nothing.
    enum NookBarSnapshots {
        static let folder = UserDefaults.standard.string(forKey: "NookBarSnapshots")

        static func run(in path: String) async {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            var failed: [String] = []
            func write(_ data: Data?, as name: String) {
                do {
                    try (data ?? Data()).write(to: folder.appending(path: name))
                    if data == nil { failed.append(name) } else { print("snapshot \(name)") }
                } catch {
                    failed.append(name)
                }
            }
            func write(_ picture: Snapshots.Picture, as name: String) {
                write(picture.png, as: name + ".png")
                write(Data(picture.text.utf8), as: name + ".txt")
            }

            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Snapshots.capture = { await SnapshotCapture.png(of: $0) }
            let shown = Bundle.main.preferredLocalizations.first ?? "en"
            let language = LanguageModel(
                store: MemoryLanguageStore([shown]),
                restarter: NoRestart(),
                shipped: Bundle.main.localizations.filter { $0 != "Base" }
            )
            let store = MemorySettingsStore()
            let modelPermissions = permissions(store: store)
            let model = SettingsModel(
                store: store, language: language, about: about(), permissions: modelPermissions,
                loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar(permissions: modelPermissions))
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .aqua),
                as: "settings-general-light")
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .darkAqua),
                as: "settings-general-dark")
            write(
                await Snapshots.settingsWindow(model: model, section: .about, appearance: .aqua),
                as: "settings-about-light")
            write(
                await Snapshots.settingsWindow(model: model, section: .about, appearance: .darkAqua),
                as: "settings-about-dark")
            model.permissions.refresh()
            write(
                await Snapshots.settingsWindow(model: model, section: .permissions, appearance: .aqua),
                as: "settings-permissions-light")
            write(
                await Snapshots.settingsWindow(model: model, section: .permissions, appearance: .darkAqua),
                as: "settings-permissions-dark")
            // Accessibility granted, Screen Recording turned off after it was granted, both paths shown.
            var turnedOff = NookBarSettings.defaults
            turnedOff.permissions[.screenRecording].seenGranted = true
            let states = settingsModel(
                language: language, store: MemorySettingsStore(turnedOff), granted: [.accessibility])
            states.permissions.refresh()
            states.permissions.openSystemSettings(.accessibility)
            states.permissions.openSystemSettings(.screenRecording)
            write(
                await Snapshots.settingsWindow(model: states, section: .permissions, appearance: .aqua),
                as: "settings-permissions-states")
            // SPEC-FURL-2026-11-16-001: the helper NookBar shows beside System Settings for each permission (R3, R6).
            let appIcon = NSApp.applicationIconImage
            for (content, appearance, name) in [
                (
                    PermissionHelperContent(permission: .accessibility, offersRestart: false), NSAppearance.Name.aqua,
                    "permission-helper-accessibility"
                ),
                (
                    PermissionHelperContent(permission: .screenRecording, offersRestart: true), .aqua,
                    "permission-helper-screen-recording"
                ),
                (
                    PermissionHelperContent(permission: .screenRecording, offersRestart: true), .darkAqua,
                    "permission-helper-screen-recording-dark"
                ),
                // SPEC-FURL-2026-11-18-007: asked for while Accessibility's row reads Allowed (R1).
                (
                    PermissionHelperContent(permission: .accessibility, offersRestart: true, readsAllowed: true), .aqua,
                    "permission-helper-read-as-allowed"
                ),
            ] {
                write(
                    await Snapshots.permissionHelper(content, icon: appIcon, appearance: appearance), as: name)
            }
            for (name, item) in [
                ("on", MemoryLoginItem(.enabled)), ("approval", MemoryLoginItem(.requiresApproval)),
                ("error", MemoryLoginItem(failure: NSError(domain: "SMAppServiceErrorDomain", code: 3))),
            ] {
                let login = settingsModel(language: language, store: MemorySettingsStore(), loginItem: item)
                login.loginItem.refresh()
                if name == "error" {
                    login.loginItem.set(true)
                }
                write(
                    await Snapshots.settingsWindow(model: login, section: .general, appearance: .aqua),
                    as: "settings-general-login-\(name)")
            }
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let read = await menuBarSettings(language: language, replies: [MenuBarSample.scan])
                write(
                    await Snapshots.settingsWindow(model: read, section: .menuBar, appearance: appearance),
                    as: "settings-menu-bar-\(name)")
            }
            let notAllowed = await menuBarSettings(language: language, granted: [], replies: [MenuBarSample.scan])
            write(
                await Snapshots.settingsWindow(model: notAllowed, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-not-allowed")
            let stale = await menuBarSettings(language: language, replies: [MenuBarSample.scan, nil], scans: 2)
            write(
                await Snapshots.settingsWindow(model: stale, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-stale")
            let partial = await menuBarSettings(language: language, replies: [MenuBarSample.partial])
            write(
                await Snapshots.settingsWindow(model: partial, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-partial")
            let reading = await menuBarSettings(language: language, replies: [MenuBarSample.scan], scans: 0)
            write(
                await Snapshots.settingsWindow(model: reading, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-reading")
            let silent = await menuBarSettings(language: language, replies: [nil])
            write(
                await Snapshots.settingsWindow(model: silent, section: .menuBar, appearance: .aqua),
                as: "settings-menu-bar-not-answering")
            let items = await menuBarSettings(language: language, replies: [MenuBarSample.scan])
            write(
                await Snapshots.settingsWindow(model: items, section: .menuBar, appearance: .aqua, height: 1240),
                as: "settings-menu-bar-items")
            // The zones' other notices come with the arrangement's, in ArrangementScenario.notices.
            for (name, scenario) in [("unclean", ZoneScenario.unclean), ("out-of-order", .outOfOrder)] {
                let zoned = await menuBarSettings(language: language, replies: [MenuBarSample.scan], zones: scenario)
                write(
                    await Snapshots.settingsWindow(model: zoned, section: .menuBar, appearance: .aqua),
                    as: "settings-menu-bar-\(name)")
            }
            // Slice 10 (R6 of SPEC-FURL-2026-11-10-001): the notch switch on, and two displays with their choices.
            let displays = await menuBarSettings(language: language, replies: [MenuBarSample.scan], zones: .displays)
            write(
                await Snapshots.settingsWindow(model: displays, section: .menuBar, appearance: .aqua, height: 1240),
                as: "settings-menu-bar-displays")
            for scenario in ArrangementScenario.allCases {
                let arranged = await arrangementSettings(language: language, scenario: scenario)
                write(
                    await Snapshots.settingsWindow(
                        model: arranged, section: .menuBar, appearance: .aqua, height: 1400),
                    as: "settings-menu-bar-\(scenario.rawValue)")
            }
            // Settings › Menu Bar's zones in dark (SPEC-FURL-2026-11-09-009 R7).
            let arrangedDark = await arrangementSettings(language: language, scenario: .arrangement)
            write(
                await Snapshots.settingsWindow(
                    model: arrangedDark, section: .menuBar, appearance: .darkAqua, height: 1400),
                as: "settings-menu-bar-arrangement-dark")
            // Slice 8: Settings › Profiles in each state, in light and dark (R1 to R7, R9 of SPEC-FURL-2026-11-09-010).
            for scenario in ProfileScenario.allCases {
                let profiles = await profilesSettings(language: language, scenario: scenario)
                write(
                    await Snapshots.settingsWindow(
                        model: profiles, section: .profiles, appearance: .aqua, height: 1400),
                    as: scenario.rawValue)
            }
            let profilesDark = await profilesSettings(language: language, scenario: .plain)
            write(
                await Snapshots.settingsWindow(
                    model: profilesDark, section: .profiles, appearance: .darkAqua, height: 1400),
                as: "settings-profiles-dark")
            // Slice 9: Settings › Rules in each state, and Permissions with the rules' two (R1, R4, R7, R8, R10 of
            // SPEC-FURL-2026-11-09-013).
            for scenario in RulesScenario.allCases {
                let rules = await rulesSettings(language: language, scenario: scenario)
                write(
                    await Snapshots.settingsWindow(model: rules, section: .rules, appearance: .aqua, height: 1400),
                    as: scenario.rawValue)
            }
            let rulePermissions = rulePermissionsSettings(language: language)
            write(
                await Snapshots.settingsWindow(
                    model: rulePermissions, section: .permissions, appearance: .aqua, height: 1100),
                as: "settings-permissions-rules")
            // Slice 11: Settings › Appearance in each state, and the overlays' looks (R3, R5, R8, R10, R12 of
            // SPEC-FURL-2026-11-10-002).
            for scenario in AppearanceScenario.allCases {
                let appearanceModel = await appearanceSettings(language: language, scenario: scenario)
                write(
                    await Snapshots.settingsWindow(
                        model: appearanceModel, section: .appearance, appearance: scenario == .dark ? .darkAqua : .aqua,
                        height: 1100),
                    as: scenario.rawValue)
            }
            // Slice 13: Settings › Advanced with no key set, and after Apply Spacing (R4 of SPEC-FURL-2026-11-10-004).
            for applied in [false, true] {
                let spacingModel = await advancedSettings(language: language, applied: applied)
                write(
                    await Snapshots.settingsWindow(
                        model: spacingModel, section: .advanced, appearance: .aqua, height: 760),
                    as: applied ? "settings-advanced-applied" : "settings-advanced")
            }
            let looks = [
                MenuBarStyle(
                    fill: .solid(StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6)), cornerRadius: 8,
                    borderWidth: 1),
                MenuBarStyle(
                    fill: .gradient(
                        StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6),
                        StyleColor(red: 0.14, green: 0.28, blue: 0.46, alpha: 0.6)), cornerRadius: 15, shadow: true),
                MenuBarStyle(fill: .material(.menu), borderWidth: 2),
                MenuBarStyle(
                    fill: .glass(.clear, tint: StyleColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 0.5)),
                    cornerRadius: 12),
            ]
            write(await Snapshots.styleOverlays(looks, appearance: .aqua), as: "style-overlays")
            write(await Snapshots.styleOverlays(looks, appearance: .darkAqua), as: "style-overlays-dark")
            // Slice 14: the same looks as pills behind five items of 24 to 60 pt (STYLE-09, R4 of
            // SPEC-FURL-2026-11-10-005).
            let margin = StyleGeometry.pillMargin
            let pills = [(330.0, 24.0), (362, 40), (410, 22), (440, 60), (508, 30)].map { x, width in
                ScreenRect(x: x - margin, y: margin, width: width + 2 * margin, height: 30 - 2 * margin)
            }
            write(await Snapshots.styleOverlays(looks, pills: pills, appearance: .aqua), as: "style-overlays-pills")
            let splitCapsules = [
                ScreenRect(x: 6, y: 2, width: 220, height: 26),
                ScreenRect(x: 410, y: 2, width: 198, height: 26),
            ]
            write(
                await Snapshots.styleOverlays(looks, pills: splitCapsules, appearance: .aqua),
                as: "style-overlays-split")
            // Slice 6: Settings › Secondary Bar and Widgets, and the secondary bar's states (R1, R3, R7).
            for (name, appearance) in [
                ("settings-secondary-bar", NSAppearance.Name.aqua), ("settings-secondary-bar-dark", .darkAqua),
            ] {
                let bar = await secondaryBarSettings(language: language, scenario: .plain)
                write(
                    await Snapshots.settingsWindow(
                        model: bar, section: .secondaryBar, appearance: appearance, height: 1000),
                    as: name)
            }
            let barNoAccess = await secondaryBarSettings(language: language, scenario: .noAccess)
            write(
                await Snapshots.settingsWindow(
                    model: barNoAccess, section: .secondaryBar, appearance: .aqua, height: 1000),
                as: "settings-secondary-bar-no-access")
            let widgets = await secondaryBarSettings(language: language, scenario: .plain)
            write(
                await Snapshots.settingsWindow(model: widgets, section: .widgets, appearance: .aqua, height: 760),
                as: "settings-widgets")
            for (name, content, width) in SecondaryBarSample.pictures {
                write(
                    await Snapshots.secondaryBar(
                        content, appIcon: SecondaryBarSample.icon(_:), maximumWidth: width, appearance: .aqua),
                    as: name)
            }
            // Slice 7: Quick Search's states, and Settings › Shortcuts plain, recording and with its problems (R2, R4,
            // R5, R6, R8, R11).
            for (name, content) in QuickSearchSample.pictures {
                write(
                    await Snapshots.quickSearch(content, appIcon: SecondaryBarSample.icon(_:), appearance: .aqua),
                    as: name)
            }
            for (name, scenario) in [
                ("settings-shortcuts", ShortcutsScenario.plain), ("settings-shortcuts-recording", .recording),
                ("settings-shortcuts-problems", .problems),
            ] {
                let shortcuts = await shortcutsSettings(language: language, scenario: scenario)
                write(
                    await Snapshots.settingsWindow(
                        model: shortcuts, section: .shortcuts, appearance: .aqua, height: 1100),
                    as: name)
            }
            write(
                await Snapshots.iconStyles(logo: NSImage(named: "MenuBarIcon"), appearance: .aqua), as: "icon-styles")
            write(
                await Snapshots.iconStyles(logo: NSImage(named: "MenuBarIcon"), appearance: .darkAqua),
                as: "icon-styles-dark")
            // R1, R2 of SPEC-FURL-2026-11-19-002: the arrow beside the divider, and Customize with the Arrow gap.
            write(await Snapshots.dividerGap(appearance: .aqua), as: "divider-gap-arrow")
            write(await Snapshots.dividerGap(appearance: .darkAqua), as: "divider-gap-arrow-dark")
            let arrowGap = await menuBarSettings(language: language, replies: [MenuBarSample.scan])
            arrowGap.zones?.dividerGap = .arrow
            write(
                await Snapshots.settingsWindow(model: arrowGap, section: .menuBar, appearance: .aqua, height: 1400),
                as: "settings-menu-bar-gap-arrow")
            let scannerOff = await menuBarSettings(language: language, replies: [MenuBarSample.untrusted])
            write(
                await Snapshots.settingsWindow(model: scannerOff, section: .permissions, appearance: .aqua),
                as: "settings-permissions-scanner")
            let welcomeStore = MemorySettingsStore()
            let welcome = WelcomeModel(
                store: welcomeStore, permissions: permissions(store: welcomeStore),
                loginItem: LoginItemModel(item: MemoryLoginItem()))
            let icon = NSImage(named: "MenuBarIcon")
            for step in WelcomeStep.allCases {
                write(
                    await Snapshots.welcomeWindow(model: welcome, icon: icon, step: step, appearance: .aqua),
                    as: "welcome-\(step.number)-\(step.rawValue)")
            }
            write(
                await Snapshots.welcomeWindow(model: welcome, icon: icon, step: .permissions, appearance: .darkAqua),
                as: "welcome-2-permissions-dark")
            write(await Snapshots.resetQuestion(model: model), as: "settings-reset-question")
            write(await Snapshots.restartQuestion(model: model, choosing: .system), as: "settings-restart-question")
            language.restartLater()
            write(
                await Snapshots.settingsWindow(model: model, section: .general, appearance: .aqua),
                as: "settings-general-restart")
            let noticeStore = MemorySettingsStore()
            let noticePermissions = permissions(store: noticeStore)
            let notice = SettingsModel(
                store: noticeStore,
                language: language,
                about: about(
                    setAside: SetAsideNotice(file: "settings.json", copy: "settings.unreadable-20261107-101500.json")),
                permissions: noticePermissions,
                loginItem: LoginItemModel(item: MemoryLoginItem()),
                menuBar: menuBar(permissions: noticePermissions)
            )
            write(
                await Snapshots.settingsWindow(model: notice, section: .about, appearance: .aqua),
                as: "settings-about-notice")
            write(
                Data(Snapshots.describe(StatusItemController.makeMenu(openSettings: {}, quit: {})).utf8),
                as: "status-menu.txt")
            write(
                Data(
                    Snapshots.describe(
                        StatusItemController.makeMenu(allowAccessibility: {}, openSettings: {}, quit: {})
                    ).utf8),
                as: "status-menu-no-accessibility.txt")
            write(
                Data(
                    Snapshots.describe(
                        StatusItemController.makeMenu(profiles: ProfileSample.menu, openSettings: {}, quit: {})
                    ).utf8),
                as: "status-menu-profiles.txt")
            write(
                Data(
                    Snapshots.describe(
                        StatusItemController.makeMenu(
                            quickActions: StatusItemController.QuickActions(
                                hiddenShown: false, alwaysHiddenShown: false, isUnsettled: true, canRestore: true,
                                toggleHidden: {}, toggleAlwaysHidden: {}, openSecondaryBar: {}, openQuickSearch: {},
                                restoreLayout: {}),
                            profiles: ProfileSample.menu,
                            openSettings: {}, quit: {})
                    ).utf8),
                as: "status-menu-quick-actions.txt")
            write(Data(Snapshots.describe(MainMenu.make(openSettings: {})).utf8), as: "main-menu.txt")
            if !failed.isEmpty {
                print("snapshots failed: \(failed.joined(separator: ", "))")
            }
            exit(failed.isEmpty ? 0 : 1)
        }
    }

    /// About with nothing behind it: no pasteboard, no data folder, no log.
    @MainActor
    private func about(setAside: SetAsideNotice? = nil) -> AboutModel {
        AboutModel(
            version: "0.1 (1)",
            setAside: setAside,
            diagnostics: { "" },
            copier: NoCopy(),
            dataFolder: NoDataFolder(newestSetAside: setAside?.copy),
            logs: NoLogs()
        )
    }

    /// A Settings window's model with nothing behind it.
    @MainActor
    private func settingsModel(
        language: LanguageModel, store: any SettingsStoring, granted: Set<Permission> = [],
        loginItem: MemoryLoginItem = MemoryLoginItem()
    ) -> SettingsModel {
        let access = permissions(store: store, granted: granted)
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: loginItem), menuBar: menuBar(permissions: access))
    }

    /// Settings › Menu Bar with nothing behind it: its scanner answers the scans in turn with `replies`, failing for
    /// nil, the last one again once only one is left.
    @MainActor
    private func menuBar(permissions: PermissionsModel, replies: [MenuBarScan?] = [MenuBarSample.scan]) -> MenuBarModel
    {
        MenuBarModel(
            scanner: MemoryScanner(replies: replies), apps: MemoryApps(), windows: MemoryWindows(),
            permissions: permissions, date: { Date().addingTimeInterval(-3) })
    }

    /// Settings whose menu bar has made `scans` Read Again scans with `replies`, Accessibility granted to NookBar as
    /// `granted` says, and nothing asked or opened.
    @MainActor
    private func menuBarSettings(
        language: LanguageModel, granted: Set<Permission> = [.accessibility], replies: [MenuBarScan?], scans: Int = 1,
        zones scenario: ZoneScenario = .plain
    ) async -> SettingsModel {
        let store = MemorySettingsStore()
        let zones = await zones(store: store, scenario: scenario)
        let access = permissions(store: store, granted: granted)
        access.refresh()
        let menuBar = menuBar(permissions: access, replies: replies)
        var answers = 0
        menuBar.onScan = { _, _, _, _ in answers += 1 }
        menuBar.onNotAnswering = { _, _ in answers += 1 }
        for _ in 0..<scans {
            let before = answers
            menuBar.readAgain()
            for _ in 0..<200 where answers == before {
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar, zones: zones,
            pointerReveal: pointerReveal(store: store))
    }

    /// What Menu Bar's arrangement shows in a picture (R9).
    private enum ArrangementScenario: String, CaseIterable {
        /// The items by zone, nothing to say.
        case arrangement
        /// A run that moves an item, under way.
        case arranging
        /// A run macOS did not take, after two passes.
        case arrangeFailed = "arrange-failed"
        /// The bar away from the saved layout: Restore and Keep This Layout.
        case unsettled
        /// macOS does not let NookBar post events.
        case arrangeNoAccess = "arrange-no-access"
        /// A Debug copy that records its drags instead of posting them.
        case arrangeRecorded = "arrange-recorded"
        /// The profile in use is locked: the zones take no item (R5 of slice 8).
        case locked
        /// The zones' notices (Hidden collapsed with its pair still drawn and the icon without room) above the click hint and, below it, a run refused since NookBar's icon is not drawn: both lists in
        /// one section, as the owner saw them on 2026-11-09 (SPEC-FURL-2026-11-13-002 R1).
        case notices
    }

    /// Settings › Menu Bar over the arrangeable sample bar, with a layout controller whose drags happen in memory, in
    /// `scenario`: nothing is posted, saved or opened.
    @MainActor
    private func arrangementSettings(language: LanguageModel, scenario: ArrangementScenario) async -> SettingsModel {
        var settings = NookBarSettings.defaults
        settings.layoutUnsettled = scenario == .unsettled
        let withPictures = scenario != .arrangeNoAccess && scenario != .notices
        settings.secondaryBar.itemPictures = withPictures
        let store = MemorySettingsStore(settings)
        let zones = await zones(store: store, scenario: scenario == .notices ? .notices : .plain)
        let granted: Set<Permission> = withPictures ? [.accessibility, .screenRecording] : [.accessibility]
        let access = permissions(store: store, granted: granted)
        access.refresh()
        let menuBar = menuBar(permissions: access, replies: [MenuBarSample.arrangeable])
        var answered = false
        menuBar.onScan = { _, _, _, _ in answered = true }
        menuBar.readAgain()
        for _ in 0..<200 where !answered {
            try? await Task.sleep(for: .milliseconds(10))
        }
        var saved = MenuBarSample.arrangeableLayout
        if scenario == .unsettled {
            // The saved layout keeps Weather visible, while the bar has it in Hidden.
            saved = saved.applying(.move(MenuBarSample.key("com.example.weather"), to: .visible))
        }
        var profiles = ProfileSet.recording(saved, into: nil)
        if scenario == .locked {
            profiles = profiles.updatingActive { $0.locked = true }
        }
        let main = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        let layout = LayoutController(
            store: MemoryLayoutStore(profiles), settings: store,
            scanner: MemoryScanner(replies: [MenuBarSample.arrangeable]), apps: MemoryApps(), zones: zones,
            dragger: MemoryDragger(
                canPost: scenario != .arrangeNoAccess && scenario != .arrangeRecorded, waits: scenario == .arranging),
            conditions: MemoryConditions(),
            displays: { [main] },
            accessibilityGranted: { true }, sleep: { _ in await Task.yield() },
            recordsDrags: scenario == .arrangeRecorded)
        if let reading = menuBar.reading {
            layout.noteReading(
                reading, mainMenuBarOnScreen: true,
                decision: scenario == .unsettled ? .hold([.recordingPaused]) : .hold([.unsettled]))
        }
        var secondaryBar: SecondaryBarController?
        if withPictures {
            let delegator = ClickDelegator(
                zones: MemoryLeases(), scanner: MemoryScanner(replies: [MenuBarSample.arrangeable]), apps: MemoryApps(),
                clicker: MemoryClicker(), conditions: MemoryConditions(), windows: MemoryWindows(),
                displays: { [main] },
                accessibilityGranted: { true }, menuBarOwner: { nil })
            let bar = SecondaryBarController(
                settings: store, zones: zones, delegator: delegator,
                scanner: MemoryScanner(replies: [MenuBarSample.arrangeable]), apps: MemoryApps(),
                pictures: SampleArrangementPictures(),
                screenRecordingGranted: { true }, accessibilityGranted: { true },
                zonesShown: { true }, menuBarOwner: { nil }, displays: { [main] }, ownItems: { OwnItems() },
                presenter: { MemoryPresenter() })
            if let reading = menuBar.reading {
                bar.noteReading(reading, mainMenuBarOnScreen: true)
                await bar.finishPendingCapture(timeout: .milliseconds(500))
            }
            secondaryBar = bar
        }
        switch scenario {
        case .arrangement, .unsettled, .arrangeNoAccess, .arrangeRecorded, .locked:
            break
        case .arranging, .arrangeFailed, .notices:
            layout.move(MenuBarSample.key("com.example.notes"), to: .hidden)
            for _ in 0..<300 {
                if scenario == .arranging, case .running(_, _, let total) = layout.activity, total > 0 { break }
                if scenario != .arranging, layout.lastArrangement != nil, layout.activity == .idle { break }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar, zones: zones, layout: layout,
            secondaryBar: secondaryBar, pointerReveal: pointerReveal(store: store),
            appIcon: { SecondaryBarSample.icon($0) })
    }

    /// What Settings › Profiles shows in a picture (R1 to R7 of SPEC-FURL-2026-11-09-010), by its picture's name.
    private enum ProfileScenario: String, CaseIterable {
        /// Everyday in use, Work locked, Presenting, Focus Mode's list, New Profile, Clean Setup, Import… and Export….
        case plain = "settings-profiles"
        /// A switch to Work under way, with Stop.
        case switching = "settings-profiles-switching"
        /// Focus Mode on after a restart, with Turn Off.
        case focusMode = "settings-profiles-focus-mode"
        /// Clean Setup on, with Done.
        case cleanSetup = "settings-profiles-clean-setup"
        /// Accessibility missing, and a file of profiles refused.
        case problems = "settings-profiles-problems"
        /// No profile yet, since an app's items are known only by their place.
        case empty = "settings-profiles-empty"
    }

    /// The profiles of the pictures: Everyday in use with the arrangeable bar's layout and Notes kept in Focus Mode, Work
    /// locked with Notes hidden, and Presenting with every item in Always Hidden.
    @MainActor
    private enum ProfileSample {
        static let everyday = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xE1))
        static let work = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xE2))
        static let presenting = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xE3))

        static var set: ProfileSet {
            let notes = MenuBarSample.key("com.example.notes")
            let weather = MenuBarSample.key("com.example.weather")
            let tools = MenuBarSample.key("com.example.tools")
            let cpu = MenuBarSample.key("com.example.stats/CPU")
            let memory = MenuBarSample.key("com.example.stats/Memory")
            return ProfileSet(
                profiles: [
                    Profile(
                        id: everyday, name: "Everyday", focusAllowlist: [notes],
                        arrangement: MenuBarSample.arrangeableLayout),
                    Profile(
                        id: work, name: "Work", symbol: "briefcase", locked: true,
                        arrangement: Arrangement(
                            visible: [weather, cpu, memory], hidden: [notes], alwaysHidden: [tools])),
                    Profile(
                        id: presenting, name: "Presenting", symbol: "display",
                        arrangement: Arrangement(alwaysHidden: [tools, weather, notes, cpu, memory])),
                ], activeProfile: everyday)
        }

        /// The icon's menu over `set`.
        static var menu: ProfileMenu {
            ProfileMenu(
                entries: set.profiles.map {
                    ProfileMenu.Entry(id: $0.id, name: $0.name, symbol: $0.symbol, active: $0.id == everyday)
                }, mode: nil, choose: { _ in }, toggleFocusMode: {}, cleanSetup: {})
        }
    }

    /// Settings › Profiles over the arrangeable sample bar, with a layout controller whose drags happen in memory, in
    /// `scenario`: nothing is posted, saved, read or written.
    @MainActor
    private func profilesSettings(language: LanguageModel, scenario: ProfileScenario) async -> SettingsModel {
        var settings = NookBarSettings.defaults
        if scenario == .focusMode || scenario == .cleanSetup {
            settings.layoutUnsettled = true
            settings.profiles.mode = scenario == .focusMode ? .focusMode : .cleanSetup
        }
        let store = MemorySettingsStore(settings)
        let zones = await zones(store: store, scenario: .plain)
        let access = permissions(store: store, granted: scenario == .problems ? [] : [.accessibility])
        access.refresh()
        let replies = [scenario == .empty ? MenuBarSample.scan : MenuBarSample.arrangeable]
        let menuBar = menuBar(permissions: access, replies: replies)
        var answered = false
        menuBar.onScan = { _, _, _, _ in answered = true }
        menuBar.readAgain()
        for _ in 0..<200 where !answered {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let layout = LayoutController(
            store: MemoryLayoutStore(scenario == .empty ? nil : ProfileSample.set), settings: store,
            scanner: MemoryScanner(replies: replies), apps: MemoryApps(), zones: zones,
            dragger: MemoryDragger(canPost: scenario != .problems, waits: scenario == .switching),
            conditions: MemoryConditions(),
            displays: {
                [
                    DisplayMetrics(
                        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
                        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
                ]
            },
            accessibilityGranted: { scenario != .problems }, sleep: { _ in await Task.yield() })
        if let reading = menuBar.reading {
            layout.noteReading(reading, mainMenuBarOnScreen: true, decision: .hold([.unsettled]))
        }
        let profiles = ProfilesController(layout: layout, settings: store, files: MemoryProfileFiles())
        switch scenario {
        case .switching:
            profiles.request(ProfileSample.work, source: .settings)
            for _ in 0..<300 {
                if case .running(_, _, let total) = layout.activity, total > 0 { break }
                try? await Task.sleep(for: .milliseconds(10))
            }
        case .problems:
            profiles.importProfiles(from: URL(fileURLWithPath: "/nowhere/NookBar Profiles.json"))
        case .plain, .focusMode, .cleanSetup, .empty:
            break
        }
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar, zones: zones, layout: layout,
            pointerReveal: pointerReveal(store: store), profiles: profiles, appIcon: { SecondaryBarSample.icon($0) })
    }

    /// What Settings › Appearance shows in a picture (slice 11).
    private enum AppearanceScenario: String, CaseIterable {
        /// Apple's look: no overlay.
        case plain = "settings-appearance"
        case dark = "settings-appearance-dark"
        /// A gradient with a radius, a border and the shadow.
        case gradient = "settings-appearance-gradient"
        /// Translucent white over a light wallpaper, with the bar's items white: the contrast warning (R5.a).
        case warning = "settings-appearance-warning"
        /// A material with Reduce Transparency on: the opaque note (R10.a).
        case opaque = "settings-appearance-opaque"
        /// Styles per display, the built-in display's own, and a display with a saved style that is not connected.
        case perDisplay = "settings-appearance-per-display"
        /// An overlay that stood in front of the built-in display's menu bar (R2.b).
        case covered = "settings-appearance-covered"
        /// Pills and Measure the Menu Bar on, with neither Accessibility nor Screen Recording: both notes (R4.d, R5.b
        /// of slice 14).
        case pills = "settings-appearance-pills"
    }

    /// Settings › Appearance over overlays in memory, two displays as slice 10 measured them, a wallpaper of luminance
    /// 0.8 and nothing drawn on screen but the window.
    @MainActor
    private func appearanceSettings(language: LanguageModel, scenario: AppearanceScenario) async -> SettingsModel {
        var settings = NookBarSettings.defaults
        let main = displayKey("37D8832A-2D66-4A47-9B5A-7F0C2B5E8E01")
        let builtIn = displayKey("39EC9B15-6C3B-4F8E-A2D4-1B9E0C7D5A22")
        let gray = StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6)
        switch scenario {
        case .plain, .dark:
            break
        case .gradient, .covered:
            settings.appearance.shared = MenuBarStyle(
                fill: .gradient(gray, StyleColor(red: 0.14, green: 0.28, blue: 0.46, alpha: 0.6)), cornerRadius: 12,
                borderWidth: 1, shadow: true)
        case .warning:
            settings.appearance.shared = MenuBarStyle(fill: .solid(StyleColor(red: 1, green: 1, blue: 1, alpha: 0.5)))
        case .pills:
            settings.appearance.shared = MenuBarStyle(fill: .solid(gray), cornerRadius: 8, borderWidth: 1)
            settings.appearance.pills = true
            settings.appearance.measureMenuBar = true
        case .opaque:
            settings.appearance.shared = MenuBarStyle(fill: .material(.sidebar))
        case .perDisplay:
            settings.appearance.shared = MenuBarStyle(fill: .solid(gray))
            settings.appearance.perDisplay = true
            settings.appearance.set(
                MenuBarStyle(fill: .material(.hud), cornerRadius: 8),
                for: displayKey("0F0F0F0F-0000-4000-8000-000000000001"), name: "LG HDR 4K")
            settings.appearance.set(
                MenuBarStyle(fill: .glass(.regular, tint: nil), cornerRadius: 10), for: builtIn,
                name: "Built-in Retina Display")
        }
        let store = MemorySettingsStore(settings)
        let displays = [
            DisplayMetrics(
                frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
                visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410), key: main, name: "Studio Display"),
            DisplayMetrics(
                frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
                visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32, key: builtIn,
                name: "Built-in Retina Display"),
        ]
        let overlays = MemoryOverlays()
        let style = StyleController(
            store: store, windows: MemoryMenuLevelWindows(overlays: overlays, coverSecond: scenario == .covered),
            displays: { displays }, makeOverlay: { _, _ in overlays.make() },
            darkBar: { scenario == .dark || scenario == .warning },
            options: { AccessibilityOptions(reduceTransparency: scenario == .opaque) },
            wallpaper: MemoryWallpaper(luminance: 0.8))
        style.start()
        if scenario == .perDisplay {
            style.select(.display(builtIn))
        }
        if scenario == .pills {
            style.itemsRead(
                MenuBarReading(
                    scan: MenuBarSample.untrusted, readAt: .now, readDate: Date(timeIntervalSince1970: 1_800_000_000)),
                trusted: false)
        }
        await style.refreshContrast()
        let access = permissions(store: store)
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar(permissions: access), style: style)
    }

    /// Settings › Advanced over a spacing store in memory: nothing reads or writes the real global domain.
    private func advancedSettings(language: LanguageModel, applied: Bool) async -> SettingsModel {
        let store = MemorySettingsStore(NookBarSettings())
        let spacing = SpacingModel(store: MemorySpacingStore())
        if applied {
            spacing.spacing = 6
            spacing.padding = 4
            spacing.apply()
        }
        let access = permissions(store: store)
        let ownItems = OwnItemsController(
            store: MemoryOwnItemsStore(OwnItems()), makeItem: { _, _ in MemoryOwnItem() },
            mover: MemoryMover(allowed: false), showEveryZone: {})
        let zones = await zones(store: store, scenario: .plain)
        let layout = LayoutController(
            store: MemoryLayoutStore(nil), settings: store, scanner: MemoryScanner(replies: []), apps: MemoryApps(),
            zones: zones, dragger: MemoryDragger(canPost: false, waits: false), conditions: MemoryConditions(),
            displays: { [] }, accessibilityGranted: { false })
        let rules = RulesController(
            store: MemoryRulesStore(rules: [], kept: [], setAsideName: nil), logStore: MemoryRuleLog(RuleLog()),
            sources: RuleSourceSet(
                apps: QuietSource(), power: QuietSource(), wifi: QuietSource(), bluetooth: QuietSource(),
                clock: QuietSource()),
            runner: NoShellRunner(), approvals: NoApprovals(), automation: NoAutomation(), holder: NoRuleHolder(),
            profiles: nil, clock: StillRuleClock(fixed: RuleSample.now), copier: NoCopy(),
            systemSettings: NoSystemSettings())
        let backup = BackupModel(
            files: MemoryProfileFiles(), settingsStore: store, ownItems: ownItems, layout: layout, rules: rules)
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar(permissions: access), spacing: spacing,
            backup: backup)
    }

    /// The spacing keys in memory, for the pictures.
    private final class MemorySpacingStore: SystemSpacingStoring, @unchecked Sendable {
        private var reading = SpacingReading()

        func current() -> SpacingReading {
            reading
        }

        func apply(_ spacing: SystemSpacing) throws {
            reading = SpacingReading(spacing: spacing.spacing, padding: spacing.padding)
        }

        func restore() throws {
            reading = SpacingReading()
        }
    }

    /// A display's key from a made-up UUID.
    private func displayKey(_ uuid: String) -> DisplayKey {
        guard let key = DisplayKey(uuid: uuid) else { preconditionFailure("not a display UUID: \(uuid)") }
        return key
    }

    /// The style's overlays in memory: shown as asked, never on screen.
    @MainActor
    private final class MemoryOverlays {
        private(set) var all: [MemoryOverlay] = []

        func make() -> MemoryOverlay {
            let overlay = MemoryOverlay(windowNumber: 900 + all.count)
            all.append(overlay)
            return overlay
        }
    }

    @MainActor
    private final class MemoryOverlay: StyleOverlayHosting {
        let windowNumber: Int
        var overlayFrame = ScreenRect(x: 0, y: 0, width: 0, height: 0)
        var isShown = false
        var isTransitioning: Bool { false }

        init(windowNumber: Int) {
            self.windowNumber = windowNumber
        }

        func place(_ frame: ScreenRect) { overlayFrame = frame }
        func apply(_ look: OverlayLook, animated: Bool) {}
        func show() { isShown = true }
        func reveal() {}
        func hide() { isShown = false }
        func close() { isShown = false }
    }

    /// The window list at the menu level: both menu bars, each overlay behind its own, or the second one in front of
    /// its menu bar when `coverSecond`.
    @MainActor
    private struct MemoryMenuLevelWindows: MenuLevelWindowReading {
        let overlays: MemoryOverlays
        let coverSecond: Bool
        var menuLevel: Int { 24 }

        func menuLevelWindows() -> [MenuLevelWindow]? {
            let bars = [
                MenuLevelWindow(owner: .windowServer, bounds: ScreenRect(x: 0, y: 0, width: 2560, height: 30)),
                MenuLevelWindow(owner: .windowServer, bounds: ScreenRect(x: 2560, y: 363, width: 1512, height: 33)),
            ]
            let shown = overlays.all.filter(\.isShown).enumerated().map { index, overlay in
                (index, MenuLevelWindow(owner: .this(window: overlay.windowNumber), bounds: overlay.overlayFrame))
            }
            let front = shown.filter { coverSecond && $0.0 == 1 }.map(\.1)
            return front + bars + shown.filter { !(coverSecond && $0.0 == 1) }.map(\.1)
        }
    }

    /// A wallpaper strip of one luminance on every display.
    private struct MemoryWallpaper: WallpaperSampling {
        let luminance: Double

        func sample(_ request: WallpaperRequest) async -> WallpaperSample { .luminance(luminance) }
    }

    /// What Settings › Rules shows in a picture (slice 9).
    private enum RulesScenario: String, CaseIterable {
        /// Five rules, each in another state, with a log and the links.
        case plain = "settings-rules"
        case empty = "settings-rules-empty"
        /// rules.json was set aside, and a rule of a later build was kept.
        case unreadable = "settings-rules-unreadable"
        /// The editor on a Wi-Fi rule, with Location's note.
        case editor = "settings-rules-editor"
        /// The editor on a shell rule.
        case editorShell = "settings-rules-editor-shell"
        /// Approve… on a command another program wrote.
        case approve = "settings-rules-approve"
        /// The editor on an icon-changed rule, with the item picked from the last reading (RULE-08, slice 14).
        case editorIcon = "settings-rules-editor-icon"
        /// Three AppleScript rules, started: one whose app denied Automation, with Allow…, one allowed, and one another
        /// program wrote, not approved (RULE-14, SPEC-FURL-2026-11-10-006).
        case appleScript = "settings-rules-applescript"
        /// The editor on an AppleScript rule, with its app, its script and its note.
        case editorAppleScript = "settings-rules-editor-applescript"
        /// Approve… on an AppleScript rule's script, with its app.
        case approveScript = "settings-rules-approve-script"
    }

    private enum RuleSample {
        static let work = uuid("00000000-0000-4000-8000-0000000000A1")
        static let home = uuid("00000000-0000-4000-8000-0000000000A2")

        static func uuid(_ text: String) -> UUID {
            guard let id = UUID(uuidString: text) else { preconditionFailure("not a UUID: \(text)") }
            return id
        }

        static func rule(_ id: Int, _ name: String, _ trigger: RuleTrigger, _ action: RuleAction) -> Rule {
            Rule(
                id: uuid(String(format: "00000000-0000-4000-8000-%012d", id)), name: name, trigger: trigger,
                action: action)
        }

        static let office = rule(1, "Office", .wifiJoined(networkName: "Office"), .showZone(.hidden, seconds: 30))
        static let slack = rule(
            2, "Slack running",
            .shellCommand(ShellCheck(command: "pgrep -x Slack", intervalSeconds: 300, approval: Data([1]))),
            .showZone(.alwaysHidden, seconds: 60))
        static let workHours = rule(
            3, "Work hours", .timeWindow(TimeWindow(startMinute: 540, endMinute: 1020, weekdays: [2, 3, 4, 5, 6])),
            .showZone(.hidden, seconds: nil))
        static let battery = rule(4, "Low battery", .batteryBelow(percent: 20), .showZone(.hidden, seconds: 10))
        static let presenting = Rule(
            id: uuid("00000000-0000-4000-8000-000000000005"), name: "Presenting", revertsWhenEnded: true,
            trigger: .appActivated(bundleIdentifier: "com.apple.iWork.Keynote"), action: .switchProfile(work))
        static let all = [office, slack, workHours, battery, presenting]
        static let badge = rule(
            6, "Weather alert", .iconChanged(item: MenuBarSample.key("com.example.weather"), intervalSeconds: 60),
            .showItem(MenuBarSample.key("com.example.weather"), seconds: 30))
        static let music = rule(
            7, "Music playing",
            .appleScript(
                AppleScriptCheck(
                    target: "com.apple.Music", script: #"tell application "Music" to player state is playing"#,
                    intervalSeconds: 300, approval: Data([1]))),
            .showZone(.hidden, seconds: 30))
        static let keynote = rule(
            8, "Presenting",
            .appleScript(
                AppleScriptCheck(
                    target: "com.apple.iWork.Keynote", script: #"tell application "Keynote" to playing"#,
                    intervalSeconds: 600, approval: Data([1]))),
            .showZone(.alwaysHidden, seconds: 20))
        static let written = rule(
            9, "Mail unread",
            .appleScript(
                AppleScriptCheck(
                    target: "com.apple.mail", script: #"tell application "Mail" to unread count of inbox"#,
                    intervalSeconds: 900)),
            .showZone(.alwaysHidden, seconds: 60))
        static let appleScripts = [music, keynote, written]
        /// The time the AppleScript rules' log names, the same in every picture.
        static let now = Date(timeIntervalSince1970: 1_794_211_200)

        static var log: RuleLog {
            let start = Date(timeIntervalSince1970: 1_794_211_200)
            return RuleLog(entries: [
                RuleLogEntry(date: start.addingTimeInterval(3600), rule: presenting.id, outcome: .switchedProfile),
                RuleLogEntry(date: start.addingTimeInterval(1800), rule: office.id, outcome: .skipped(.needsLocation)),
                RuleLogEntry(date: start.addingTimeInterval(600), rule: slack.id, outcome: .skipped(.notApproved)),
                RuleLogEntry(
                    date: start, rule: workHours.id, outcome: .showedZone(.hidden, seconds: nil)),
            ])
        }
    }

    /// Settings › Rules over stores in memory and sources that watch nothing, in `scenario`. The rules do not start,
    /// so no source, timer or check runs, and the picture is the same whenever it is taken; the AppleScript rules'
    /// scenario starts them on a clock that stands still, reads each app's Automation from memory once and waits for
    /// those answers, and runs no process.
    @MainActor
    private func rulesSettings(language: LanguageModel, scenario: RulesScenario) async -> SettingsModel {
        let store = MemorySettingsStore()
        let access = permissions(store: store, granted: [.accessibility])
        let samples: [Rule] =
            switch scenario {
            case .empty, .unreadable: []
            case .appleScript: RuleSample.appleScripts
            default: RuleSample.all
            }
        let rules = RulesController(
            store: MemoryRulesStore(
                rules: samples,
                kept: scenario == .unreadable ? [.object(["name": .string("Lunar"), "trigger": .object([:])])] : [],
                setAsideName: scenario == .unreadable ? "rules.unreadable-20261109-101500.json" : nil),
            logStore: MemoryRuleLog(scenario == .plain ? RuleSample.log : RuleLog()),
            sources: RuleSourceSet(
                apps: QuietSource(), power: QuietSource(), wifi: QuietSource(), bluetooth: QuietSource(),
                clock: QuietSource()),
            runner: NoShellRunner(),
            approvals: scenario == .appleScript ? HeldApprovals() : NoApprovals(),
            automation: scenario == .appleScript
                ? SampleAutomation(answers: ["com.apple.Music": .denied, "com.apple.iWork.Keynote": .granted])
                : NoAutomation(),
            holder: NoRuleHolder(), profiles: SampleRuleProfiles(), clock: StillRuleClock(fixed: RuleSample.now),
            copier: NoCopy(), systemSettings: NoSystemSettings())
        rules.onNeedsChange = { access.setNeeded($0) }
        rules.appChoices = {
            [(name: "Music", bundle: "com.apple.Music"), (name: "Finder", bundle: "com.apple.finder")]
        }
        rules.appName = { bundle in
            bundle == "com.apple.Music" ? "Music" : bundle == "com.apple.finder" ? "Finder" : nil
        }
        rules.chooseApp = { nil }
        switch scenario {
        case .editor:
            rules.openEditor(RuleSample.office)
        case .editorShell:
            rules.openEditor(RuleSample.slack)
        case .editorIcon:
            rules.noteReading(
                MenuBarReading(
                    scan: MenuBarSample.arrangeable, readAt: .now, readDate: Date(timeIntervalSince1970: 1_800_000_000)),
                mainMenuBarOnScreen: true)
            rules.openEditor(RuleSample.badge)
        case .approve:
            rules.approving = RuleSample.slack
        case .appleScript:
            await rules.start(granted: [.accessibility])
            var tries = 0
            while rules.automationStates != ["com.apple.Music": .denied, "com.apple.iWork.Keynote": .granted],
                tries < 200
            {
                tries += 1
                try? await Task.sleep(for: .milliseconds(10))
            }
        case .editorAppleScript:
            rules.openEditor(RuleSample.music)
        case .approveScript:
            rules.approving = RuleSample.written
        case .plain, .empty, .unreadable:
            break
        }
        access.refresh()
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar(permissions: access), rules: rules,
            appIcon: { bundle in
                bundle == "com.apple.Music"
                    ? NSImage(systemSymbolName: "music.note", accessibilityDescription: nil) : nil
            })
    }

    /// Settings › Permissions while a Wi-Fi and a Bluetooth rule need Location, not asked yet, and Bluetooth, which a
    /// configuration profile restricts.
    @MainActor
    private func rulePermissionsSettings(language: LanguageModel) -> SettingsModel {
        let store = MemorySettingsStore()
        let access = PermissionsModel(
            checker: RulePermissions(), requester: RulePermissions(), systemSettings: NoSystemSettings(), store: store)
        access.setNeeded([.location, .bluetooth])
        access.refresh()
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar(permissions: access))
    }

    private struct RulePermissions: PermissionChecking, PermissionRequesting {
        func isGranted(_ permission: Permission) -> Bool { permission == .accessibility }
        func authorization(_ permission: Permission) -> PermissionAuthorization {
            switch permission {
            case .accessibility: .granted
            case .screenRecording: .notGranted
            case .location: .notDetermined
            case .bluetooth: .restricted
            }
        }
        func request(_ permission: Permission) -> Bool { false }
    }

    private final class MemoryRulesStore: RulesStoring {
        var rules: RuleSet
        let setAsideName: String?

        init(rules: [Rule], kept: [JSONValue], setAsideName: String?) {
            self.rules = RuleSet(rules: rules, keptAsWritten: kept)
            self.setAsideName = setAsideName
        }

        func save(_ rules: RuleSet) {
            self.rules = rules
        }
    }

    private final class MemoryRuleLog: RuleLogStoring {
        var log: RuleLog

        init(_ log: RuleLog) {
            self.log = log
        }

        func update(_ log: RuleLog) {
            self.log = log
        }

        func flush() {}
    }

    /// A source of every kind that reports nothing.
    private final class QuietSource: AppEventsWatching, PowerSourceWatching, WiFiWatching, BluetoothWatching,
        ClockChangeWatching
    {
        func startAppEvents(_ handler: @escaping @MainActor (AppEvent) -> Void) -> String? { nil }
        func stopAppEvents() {}
        func start(_ handler: @escaping @MainActor (PowerReading) -> Void) -> PowerReading {
            PowerReading(batteryPercent: 80, onAdapter: true)
        }
        func start(_ handler: @escaping @MainActor (String?) -> Void) -> String? { nil }
        func start(_ handler: @escaping @MainActor (BluetoothEvent) -> Void) -> Set<String> { [] }
        func start(_ handler: @escaping @MainActor () -> Void) {}
        func stop() {}
    }

    nonisolated private final class NoShellRunner: ShellCommandRunning {
        func run(_ command: String) async -> ShellOutcome { .notStarted(ECANCELED) }
        func runAppleScript(_ script: String, target: String) async -> ShellOutcome { .notStarted(ECANCELED) }
        func stopAll() {}
    }

    nonisolated private final class NoApprovals: CommandApproving {
        func approve(_ text: ApprovedText) async throws -> Data { throw ApprovalError.keychain(-1) }
        func verify(_ text: ApprovedText, approval: Data?) async -> Bool { false }
    }

    /// Automation that answers for no app, as when no target runs; nothing asks macOS.
    nonisolated private struct NoAutomation: AutomationPermitting {
        func automation(of bundleIdentifier: String) -> AutomationState { .notRunning }
        func requestAutomation(of bundleIdentifier: String) -> AutomationState { .notRunning }
    }

    /// Automation answers in memory for the AppleScript rules' picture; nothing asks macOS.
    nonisolated private struct SampleAutomation: AutomationPermitting {
        let answers: [String: AutomationState]

        func automation(of bundleIdentifier: String) -> AutomationState { answers[bundleIdentifier] ?? .notRunning }
        func requestAutomation(of bundleIdentifier: String) -> AutomationState { automation(of: bundleIdentifier) }
    }

    /// Approvals without a keychain: every rule that holds an approval is approved, and nothing is approved anew.
    nonisolated private final class HeldApprovals: CommandApproving {
        func approve(_ text: ApprovedText) async throws -> Data { throw ApprovalError.keychain(-1) }
        func verify(_ text: ApprovedText, approval: Data?) async -> Bool { approval != nil }
    }

    /// A clock that stands still: the time the pictures name, and sleeps that never end, so each check runs once.
    nonisolated private struct StillRuleClock: RuleClock {
        let fixed: Date

        func now() -> Date { fixed }
        func sleep(until date: Date) async throws {
            try await Task.sleep(for: .seconds(365 * 86_400))
        }
    }

    private final class NoRuleHolder: RuleLeaseHolding {
        func beginRuleLease(_ zone: Zone) -> UUID { UUID() }
        func endLease(_ id: UUID) {}
        func holdsLease(_ id: UUID) -> Bool { false }
    }

    private final class SampleRuleProfiles: RuleProfileSwitching {
        var ruleProfiles: [(id: UUID, name: String)] { [(RuleSample.work, "Work"), (RuleSample.home, "Home")] }
        func requestForRule(_ id: UUID) -> ProfileRequestResult { .refused(.noAccessibility) }
    }

    /// A file of profiles whose second profile lists Notes in two zones, which Import… refuses whole.
    nonisolated private final class MemoryProfileFiles: ProfileFileAccessing {
        func read(_ url: URL, limit: Int) throws -> Data {
            Data(
                #"""
                {"format": "nookbar-profiles", "version": 1, "profiles": [
                 {"name": "Home", "arrangement": {"visible": ["com.example.notes"]}},
                 {"name": "Trip", "arrangement": {"visible": ["com.example.notes"], "hidden": ["com.example.notes"]}}]}
                """#.utf8)
        }

        func write(_ data: Data, to url: URL) throws {}
    }

    /// What Settings › Secondary Bar shows in a picture.
    private enum SecondaryBarScenario {
        /// Pictures on with Screen Recording, a group with a member, two spacers and three widgets, one for Quick Search.
        case plain
        /// Pictures on without Screen Recording, and a member refused for want of Accessibility.
        case noAccess
    }

    /// Settings with the secondary bar and the user's items in memory over the arrangeable sample bar: nothing is
    /// posted, captured, saved or made in the menu bar.
    @MainActor
    private func secondaryBarSettings(
        language: LanguageModel, scenario: SecondaryBarScenario, base: NookBarSettings = .defaults,
        hotkeys: MemoryHotkeys = MemoryHotkeys(), withProfiles: Bool = false,
        prepare: (ShortcutsController) -> Void = { _ in }
    ) async -> SettingsModel {
        var settings = base
        settings.secondaryBar.itemPictures = true
        let store = MemorySettingsStore(settings)
        let zones = await zones(store: store, scenario: .plain)
        let granted: Set<Permission> = scenario == .plain ? [.accessibility, .screenRecording] : []
        let access = permissions(store: store, granted: granted)
        access.refresh()
        let menuBar = menuBar(permissions: access, replies: [MenuBarSample.arrangeable])
        let mover = MemoryMover(allowed: scenario == .plain)
        let ownItems = OwnItemsController(
            store: MemoryOwnItemsStore(SecondaryBarSample.items), makeItem: { _, _ in MemoryOwnItem() }, mover: mover,
            showEveryZone: {})
        let main = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
        let delegator = ClickDelegator(
            zones: MemoryLeases(), scanner: MemoryScanner(replies: [MenuBarSample.arrangeable]), apps: MemoryApps(),
            clicker: MemoryClicker(), conditions: MemoryConditions(), windows: MemoryWindows(), displays: { [main] },
            accessibilityGranted: { scenario == .plain }, menuBarOwner: { nil })
        let pictures: any ItemPictureCapturing =
            scenario == .plain ? SampleArrangementPictures() : MemoryPictures()
        let bar = SecondaryBarController(
            settings: store, zones: zones, delegator: delegator,
            scanner: MemoryScanner(replies: [MenuBarSample.arrangeable]), apps: MemoryApps(),
            pictures: pictures,
            screenRecordingGranted: { scenario == .plain }, accessibilityGranted: { scenario == .plain },
            zonesShown: { true }, menuBarOwner: { nil }, displays: { [main] }, ownItems: { ownItems.items },
            presenter: { MemoryPresenter() })
        let reading = MenuBarReading(
            scan: MenuBarSample.arrangeable, readAt: .now, readDate: Date().addingTimeInterval(-3))
        bar.noteReading(reading, mainMenuBarOnScreen: true)
        await bar.finishPendingCapture()
        if scenario == .noAccess, let group = ownItems.items.groups.first {
            ownItems.addMember(
                MenuBarSample.key("com.example.notes"), toGroup: group.id, reading: bar.lastFullReading,
                running: bar.running)
        }
        // Shortcuts registered in memory only: the snapshots never take a key from the Mac they run on.
        let shortcuts = ShortcutsController(settings: store, registrar: hotkeys)
        shortcuts.start()
        prepare(shortcuts)
        // Slice 8: Settings › Shortcuts lists the sample profiles, each with its recorder.
        var profiles: ProfilesController?
        if withProfiles {
            let layout = LayoutController(
                store: MemoryLayoutStore(ProfileSample.set), settings: store,
                scanner: MemoryScanner(replies: [MenuBarSample.arrangeable]), apps: MemoryApps(), zones: zones,
                dragger: MemoryDragger(canPost: false, waits: false), conditions: MemoryConditions(),
                displays: { [main] }, accessibilityGranted: { scenario == .plain }, sleep: { _ in await Task.yield() })
            profiles = ProfilesController(layout: layout, settings: store, files: MemoryProfileFiles())
        }
        return SettingsModel(
            store: store, language: language, about: about(), permissions: access,
            loginItem: LoginItemModel(item: MemoryLoginItem()), menuBar: menuBar, zones: zones,
            secondaryBar: bar, ownItems: ownItems, shortcuts: shortcuts, pointerReveal: pointerReveal(store: store),
            profiles: profiles, appIcon: { SecondaryBarSample.icon($0) })
    }

    /// What Settings › Shortcuts shows in a picture (R5, R6, R8, R11 of slice 7).
    private enum ShortcutsScenario {
        /// Quick Search's ⌘⇧Space, ⌃⌥H for Hidden and ⌃⌥W for the Weather item, all registered.
        case plain
        /// Always hidden recording, after ⌥⇧K was refused for want of ⌘ or ⌃.
        case recording
        /// Hidden's keys again for the secondary bar, Always hidden's keys refused by macOS, Quick Search on the keys of
        /// the Dock's macOS shortcut, ⌘K for the icon, which ⌘ alone makes reserved, an item whose app does not run, and
        /// the icon kept shown for want of a working shortcut.
        case problems
    }

    /// Settings › Shortcuts over the secondary bar's sample reading, its shortcuts registered in memory.
    @MainActor
    private func shortcutsSettings(language: LanguageModel, scenario: ShortcutsScenario) async -> SettingsModel {
        let controlOption: KeyModifiers = [.control, .option]
        var settings = NookBarSettings.defaults
        settings.shortcuts.set(KeyCombo(keyCode: 4, modifiers: controlOption), for: .toggleHidden)
        settings.shortcuts.set(
            KeyCombo(keyCode: 13, modifiers: controlOption), for: .item(MenuBarSample.key("com.example.weather")))
        // Slice 8: Focus Mode's shortcut and one for the profile Work.
        settings.shortcuts.set(KeyCombo(keyCode: 3, modifiers: controlOption), for: .focusMode)
        settings.shortcuts.set(KeyCombo(keyCode: 18, modifiers: controlOption), for: .profile(ProfileSample.work))
        let hotkeys = MemoryHotkeys()
        if scenario == .problems {
            settings.shortcuts.set(KeyCombo(keyCode: 4, modifiers: controlOption), for: .secondaryBar)
            let alwaysHidden = KeyCombo(keyCode: 0, modifiers: controlOption)
            settings.shortcuts.set(alwaysHidden, for: .toggleAlwaysHidden)
            hotkeys.refuse[alwaysHidden] = -9878
            let dock = KeyCombo(keyCode: 2, modifiers: [.command, .option])
            settings.shortcuts.set(dock, for: .quickSearch)
            hotkeys.system = [dock]
            settings.shortcuts.set(KeyCombo(keyCode: 40, modifiers: [.command]), for: .hideIcon)
            settings.shortcuts.set(
                KeyCombo(keyCode: 18, modifiers: controlOption), for: .item(MenuBarSample.key("com.example.gone/Gone")))
        }
        return await secondaryBarSettings(
            language: language, scenario: .plain, base: settings, hotkeys: hotkeys, withProfiles: true
        ) { shortcuts in
            switch scenario {
            case .plain:
                break
            case .recording:
                shortcuts.beginRecording(.toggleAlwaysHidden)
                shortcuts.record(KeyCombo(keyCode: 40, modifiers: [.option, .shift]))
            case .problems:
                shortcuts.setIconHidden(true)
            }
        }
    }

    /// Hover, click and scroll as `settings.json` keeps them, with no monitor installed.
    @MainActor
    private func pointerReveal(store: any SettingsStoring) -> PointerRevealController {
        PointerRevealController(
            settings: store, frames: { [:] }, visibility: { .collapsed }, displays: { [] },
            monitor: MemoryPointerMonitor())
    }

    /// Quick Search's states in the pictures (R2.d, R4.a, R4.d).
    @MainActor
    private enum QuickSearchSample {
        static let rows = [
            QuickSearchContent.Row(
                key: MenuBarSample.key("com.example.tools"), name: "Example Tools", appName: "Example Tools",
                zone: .alwaysHidden),
            QuickSearchContent.Row(
                key: MenuBarSample.key("com.example.weather"), name: "Example Weather", appName: "Example Weather",
                zone: .hidden, shortcut: "⌃⌥W"),
            QuickSearchContent.Row(
                key: MenuBarSample.key("com.example.music"), name: "Example Music", appName: "Example Music",
                zone: .hidden, picture: SecondaryBarSample.picture),
            QuickSearchContent.Row(
                key: MenuBarSample.key("com.example.stats/CPU"), name: "CPU", appName: "Example Stats", zone: .visible),
        ]

        static var pictures: [(String, QuickSearchContent)] {
            [
                ("quick-search", QuickSearchContent(query: "ex", rows: rows, selection: 1)),
                ("quick-search-empty", QuickSearchContent(query: "xyz")),
                ("quick-search-no-access", QuickSearchContent(notice: .noAccessibility)),
                // Slice 14: Navigate the Menu Bar, the items in their order on the bar (SEARCH-07, R3).
                ("quick-search-navigation", QuickSearchContent(query: "", rows: rows, selection: 2, navigation: true)),
            ]
        }
    }

    /// The user's items and the secondary bar's contents in the pictures.
    @MainActor
    private enum SecondaryBarSample {
        static let items = OwnItems(
            spacers: [Spacer(width: 16), Spacer(width: 32, style: .line)],
            groups: [
                ItemGroup(
                    name: "Work", symbol: "folder", showsName: true, showsBadge: true, opensOnHover: true,
                    members: [
                        GroupMember(key: MenuBarSample.key("com.example.weather"), previousZone: .visible),
                        GroupMember(key: MenuBarSample.key("com.example.tools"), previousZone: .visible),
                    ])
            ],
            widgets: [
                Widget(symbol: "bolt", badge: "Hide", action: .toggleHidden),
                Widget(symbol: "star", badge: "", action: .secondaryBar),
                // R2 of SPEC-FURL-2026-11-13-004: the widget's text is the action's when it has none.
                Widget(symbol: "tag", badge: "", action: .quickSearch),
            ])

        static func cell(
            _ bundle: String, _ name: String, width: Double = 24, picture: ItemPicture? = nil, itemName: String? = nil
        )
            -> BarContent.Cell
        {
            BarContent.Cell(
                key: MenuBarSample.key(bundle), appName: name, width: width, picture: picture, itemName: itemName)
        }

        /// A picture of an item as the capture gives it: a 2× bitmap of a symbol.
        static let picture: ItemPicture? = {
            guard let symbol = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil),
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 44, pixelsHigh: 48, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            symbol.draw(in: NSRect(x: 8, y: 10, width: 28, height: 28))
            NSGraphicsContext.restoreGraphicsState()
            guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
            return ItemPicture(
                png: png, pixelWidth: 44, pixelHeight: 48, pointWidth: 22, pointScale: 2,
                hasTransparentBackground: true, glyphsAreLight: false)
        }()

        /// Wide 2× Retina sample picture for the Secondary Bar snapshot (`> 64 pt`, white telemetry glyph).
        static let statsPicture: ItemPicture? = {
            let pxW = 176
            let pxH = 48
            guard
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: pxW, pixelsHigh: pxH, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.clear.setFill()
            NSRect(x: 0, y: 0, width: pxW, height: pxH).fill()
            let config = NSImage.SymbolConfiguration(pointSize: 24, weight: .regular)
                .applying(.init(paletteColors: [.white]))
            if let icon = NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            {
                icon.draw(in: NSRect(x: 6, y: 9, width: 30, height: 30))
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 21, weight: .medium),
                .foregroundColor: NSColor.white,
            ]
            ("52°C / 48°C" as NSString).draw(at: NSPoint(x: 40, y: 12), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
            guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
            return ItemPicture(
                png: png, pixelWidth: pxW, pixelHeight: pxH, pointWidth: 88, pointScale: 2,
                hasTransparentBackground: true, glyphsAreLight: true)
        }()

        static let members = [
            cell("com.example.tools", "Example Tools"), cell("com.example.weather", "Example Weather"),
            cell("com.example.music", "Example Music", width: 26, picture: picture),
            cell("com.example.stats/CPU", "Example Stats", width: 92, picture: statsPicture, itemName: "CPU"),
        ]

        /// Each picture's name, contents and the width of its display less its margins.
        static var pictures: [(String, BarContent, Double)] {
            [
                (
                    "secondary-bar",
                    BarContent(
                        cells: members,
                        alwaysHiddenToggle: BarContent.AlwaysHiddenToggle(isExpanded: false, count: 1),
                        groupPills: [
                            BarContent.GroupFilterPill(id: nil, title: String(localized: "All"), selected: true),
                            BarContent.GroupFilterPill(
                                id: UUID(uuidString: "00000000-0000-0000-0000-000000000001"),
                                title: "Work", symbol: "folder", selected: false),
                        ]),
                    2544
                ),
                (
                    // R5 of SPEC-FURL-2026-11-20-003: one row that scrolls, shown at its right end.
                    "secondary-bar-scroll",
                    BarContent(
                        cells: (0..<24).map { index in
                            cell("com.example.app\(index)", "Example App \(index)")
                        }), 260
                ),
                ("secondary-bar-empty", BarContent(cells: []), 2544),
                ("secondary-bar-notice", BarContent(cells: members, notice: .noAccessibility), 2544),
                // SPEC-FURL-2026-11-19-004: an item macOS left out of the display's menu bar, with another display; since
                // SPEC-FURL-2026-11-21-003 on a display with a notch, as the MacBook's.
                (
                    "secondary-bar-not-shown",
                    BarContent(cells: members, notice: .notShown(otherDisplay: true, notch: true)), 2544
                ),
            ]
        }

        /// A symbol for each sample app, as an app's icon would show.
        static func icon(_ bundle: String) -> NSImage? {
            let name =
                switch bundle {
                case "com.example.tools": "wrench.and.screwdriver"
                case "com.example.weather": "cloud.sun"
                case "com.example.stats": "cpu"
                default: "app"
                }
            return NSImage(systemSymbolName: name, accessibilityDescription: nil)
        }
    }

    /// Shortcuts registered in memory: no key is taken from the Mac the snapshots run on.
    private final class MemoryHotkeys: HotkeyRegistering {
        var refuse: [KeyCombo: Int32] = [:]
        var system: [KeyCombo] = []
        var onPress: ((UInt32, Double) -> Void)?
        var now: Double { 0 }

        func register(_ combo: KeyCombo, id: UInt32) -> Int32 { refuse[combo] ?? 0 }
        func unregister(_ id: UInt32) {}
        func unregisterAll() {}
        func systemShortcuts() -> [KeyCombo] { system }
    }

    /// No mouse monitor: the pictures only show the settings.
    private final class MemoryPointerMonitor: PointerMonitoring {
        var isRunning: Bool { false }

        func start(_ handler: @escaping (PointerEvent) -> Void) {}
        func stop() {}
    }

    /// The user's items in memory: nothing is written.
    private final class MemoryOwnItemsStore: OwnItemsStoring {
        var items: OwnItems

        init(_ items: OwnItems) {
            self.items = items
        }

        func save(_ items: OwnItems) {
            self.items = items
        }
    }

    /// A status item of the user's that is never made.
    private final class MemoryOwnItem: OwnStatusItemHosting {
        var onClick: (() -> Void)?
        var onHoverChanged: ((Bool) -> Void)?
        var anchor: BarAnchor? { nil }
        func show(length: Double?, style: SpacerStyle, symbol: String?, title: String, label: String) {}
        func remove(clearingPosition: Bool) {}
    }

    /// Moves that never happen; `allowed` says whether NookBar may drag.
    private final class MemoryMover: ItemMoving {
        let allowed: Bool

        init(allowed: Bool) {
            self.allowed = allowed
        }

        var canDrag: Bool { allowed }
        var accessibilityAllowed: Bool { allowed }
        var recordsDrags: Bool { false }
        var editBlock: ArrangeReason? { nil }
        func move(_ key: ItemKey, to zone: Zone) {}
    }

    /// Leases that show nothing.
    private final class MemoryLeases: LeaseHolding {
        var canArrange: Bool { true }
        func beginLease(_ zone: Zone) -> UUID { UUID() }
        func endLease(_ id: UUID) {}
        func holdsLease(_ id: UUID) -> Bool { false }
        func isSettled(showing zone: Zone) -> Bool { true }
    }

    /// Clicks that post nothing.
    nonisolated private final class MemoryClicker: ItemClicking {
        var canPost: Bool { false }
        func click(at point: ScreenPoint, button: ClickButton) async throws {}
    }

    /// Pictures that are never taken.
    nonisolated private final class MemoryPictures: ItemPictureCapturing {
        func capture(_ frames: [ItemKey: ScreenRect], menuBar: ScreenRect) async -> [ItemKey: ItemPicture] { [:] }
    }

    /// Crisp transparent menu-bar sample captures (wide telemetry + system clock) for Menu Bar arrangement snapshots.
    nonisolated private final class SampleArrangementPictures: ItemPictureCapturing {
        func capture(_ frames: [ItemKey: ScreenRect], menuBar: ScreenRect) async -> [ItemKey: ItemPicture] {
            [:]
        }

        func capture(_ request: PictureCaptureRequest) async -> PictureCaptureResult {
            var items: [ItemKey: ItemPicture] = [:]
            for (key, frame) in request.items {
                let text: String? =
                    switch key.text {
                    case "com.example.stats/CPU": "52°C / 48°C"
                    default: nil
                    }
                let symbol =
                    switch key.text {
                    case "com.example.stats/CPU": "thermometer.medium"
                    case "com.example.stats/Memory": "memorychip"
                    case "com.example.notes": "note.text"
                    case "com.example.weather": "cloud.sun"
                    case "com.example.tools": "wrench.and.screwdriver"
                    default: "menubar.rectangle"
                    }
                if let pic = Self.render(symbol: symbol, text: text, pointWidth: frame.width) {
                    items[key] = pic
                }
            }
            var system: [Int: ItemPicture] = [:]
            let sortedPositions = request.system.keys.sorted()
            for (offset, position) in sortedPositions.enumerated() {
                guard let frame = request.system[position] else { continue }
                let isClock = offset == sortedPositions.count - 1
                let symbol = isClock ? "clock" : "switch.2"
                let label: String? = isClock ? "Tue 09:43" : nil
                if let pic = Self.render(symbol: symbol, text: label, pointWidth: frame.width) {
                    system[position] = pic
                }
            }
            return PictureCaptureResult(items: items, system: system)
        }

        private static func render(symbol: String, text: String?, pointWidth: Double) -> ItemPicture? {
            let widthPoints = Int(max(pointWidth, text == nil ? 24 : 84).rounded())
            let pxW = widthPoints * 2
            let pxH = 48
            guard
                let bitmap = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: pxW, pixelsHigh: pxH, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.clear.setFill()
            NSRect(x: 0, y: 0, width: pxW, height: pxH).fill()
            let config = NSImage.SymbolConfiguration(pointSize: 24, weight: .regular)
                .applying(.init(paletteColors: [.white]))
            if let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            {
                let iconX: CGFloat = text == nil ? CGFloat(pxW - 30) / 2 : 6
                icon.draw(in: NSRect(x: iconX, y: 9, width: 30, height: 30))
            }
            if let text {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 21, weight: .medium),
                    .foregroundColor: NSColor.white,
                ]
                (text as NSString).draw(at: NSPoint(x: 40, y: 12), withAttributes: attrs)
            }
            NSGraphicsContext.restoreGraphicsState()
            guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
            return ItemPicture(
                png: png, pixelWidth: pxW, pixelHeight: pxH, pointWidth: Double(widthPoints), pointScale: 2,
                hasTransparentBackground: true, glyphsAreLight: true)
        }
    }

    /// A secondary bar that is never shown.
    private final class MemoryPresenter: BarPresenting {
        var onClick: ((ItemKey, ClickButton) -> Void)?
        var onOpenSettings: (() -> Void)?
        var onDismissRequest: ((SecondaryBarController.CloseReason) -> Void)?
        func present(_ content: BarContent, anchor: BarAnchor) {}
        func dismiss() {}
    }

    /// What Menu Bar's Hiding section shows in a picture.
    private enum ZoneScenario {
        /// Every zone shown, nothing to say.
        case plain
        /// The session before ended abnormally.
        case unclean
        /// The always-hidden divider ⌘-dragged right of the hidden one.
        case outOfOrder
        /// Hidden collapsed with its pair still drawn, and the icon without room.
        case notices
        /// Two displays, the built-in one set to keep the zones shown, and the notch switch on (slice 10).
        case displays

        /// The two displays of the Displays picture: a 2560 pt main display and the built-in one with its notch.
        static let sampleDisplays = [
            DisplayMetrics(
                frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
                visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410),
                key: DisplayKey(uuid: "00000000-0000-0000-0000-00000000000A"), name: "Studio Display"),
            DisplayMetrics(
                frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
                visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32,
                auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 1045, width: 663.5, height: 32),
                auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 1045, width: 663.5, height: 32),
                key: DisplayKey(uuid: "00000000-0000-0000-0000-00000000000B"), name: "Built-in Retina Display"),
        ]
    }

    /// NookBar's zones over items in memory, in `scenario`: no status item is made.
    @MainActor
    private func zones(store: MemorySettingsStore, scenario: ZoneScenario) async -> ZonesController {
        let bar = MemoryBar()
        let icon = bar.make(.icon, length: 22)
        if scenario == .displays, let builtIn = ZoneScenario.sampleDisplays.last?.key {
            var settings = store.settings
            settings.menuBar.moveFromNotch = true
            settings.menuBar.displays = DisplayRecords([DisplayRecord(display: builtIn, autoCollapse: .off)])
            store.update(settings)
        }
        let zones = ZonesController(
            icon: icon, makeItem: { bar.make($0, length: 0) }, store: store, windows: MemoryWindows(),
            pointerInMenuBar: { false },
            reduceMotion: { true }, ticker: DisplayLinkTicker(), uncleanStart: scenario == .unclean,
            displays: { scenario == .displays ? ZoneScenario.sampleDisplays : [] })
        await zones.start()
        zones.noteLaunchScanEnded()
        switch scenario {
        case .plain, .unclean, .displays:
            break
        case .outOfOrder:
            bar.swap(.alwaysHiddenDivider, .hiddenDivider)
        case .notices:
            zones.hideItems()
            zones.showHiddenItems()
            zones.hideItems()
            for _ in 0..<100 where !zones.hiddenMayShow {
                try? await Task.sleep(for: .milliseconds(20))
            }
            icon.drawn = false
            icon.onChange?()
        }
        return zones
    }

    /// NookBar's items in memory, laid out right to left from x 2000 as the window server would, each its length plus
    /// 16 pt; nothing ever overflows.
    @MainActor
    private final class MemoryBar {
        private(set) var items: [MemoryItem] = []

        func make(_ control: ControlItem, length: Double) -> MemoryItem {
            let item = MemoryItem(control, length: length, bar: self)
            items.insert(item, at: 0)
            layout()
            return item
        }

        /// Swaps two items' places, as a ⌘-drag would, and tells them.
        func swap(_ first: ControlItem, _ second: ControlItem) {
            guard let a = items.firstIndex(where: { $0.control == first }),
                let b = items.firstIndex(where: { $0.control == second })
            else { return }
            items.swapAt(a, b)
            layout()
            items.forEach { $0.onChange?() }
        }

        func layout() {
            var x = 2000.0
            for item in items.reversed() where item.isVisible {
                let padding = item.isTrimmed ? 0.0 : 16.0
                let width = item.length + padding
                x -= width
                item.frame = ScreenRect(x: x, y: 1408, width: width, height: 33)
            }
        }
    }

    @MainActor
    private final class MemoryItem: StatusItemHosting {
        let control: ControlItem
        private weak var bar: MemoryBar?
        var frame = ScreenRect.zero
        var drawn = true
        private(set) var isTrimmed = false
        var onChange: (() -> Void)?

        init(_ control: ControlItem, length: Double, bar: MemoryBar) {
            self.control = control
            self.length = length
            self.bar = bar
        }

        var length: Double {
            didSet { bar?.layout() }
        }

        var isVisible = true {
            didSet { bar?.layout() }
        }

        var controlFrame: ControlFrame { ControlFrame(frame: frame, drawn: drawn, visible: isVisible) }
        var screenWidth: Double? { 2560 }
        var onPress: (() -> Void)?
        func setLine(_ line: ControlState.Line?) {}
        func setTrimmed(_ trimmed: Bool) {
            guard control != .icon, isTrimmed != trimmed else { return }
            isTrimmed = trimmed
            bar?.layout()
        }
        func remove() {}
    }

    /// A menu bar like a Mac's, with no real app in it: NookBar's icon, dividers, extensions and the Hidden zone's
    /// filler, apps named by their bundles, an app with two named items, one with two unnamed items, and Control
    /// Center's clock, which is locked.
    private enum MenuBarSample {
        static let targets = [
            ScanTarget(processIdentifier: 1, bundleIdentifier: "com.lucasvu-labs.nookbar", name: "NookBar"),
            ScanTarget(processIdentifier: 2, bundleIdentifier: "com.example.notes", name: "Example Notes"),
            ScanTarget(processIdentifier: 3, bundleIdentifier: "com.example.weather", name: "Example Weather"),
            ScanTarget(processIdentifier: 4, bundleIdentifier: "com.example.stats", name: "Example Stats"),
            ScanTarget(processIdentifier: 5, bundleIdentifier: "com.example.tools", name: "Example Tools"),
            ScanTarget(processIdentifier: 6, bundleIdentifier: "com.apple.MenuBarAgent", name: "MenuBarAgent"),
            ScanTarget(processIdentifier: 7, bundleIdentifier: "com.example.finder", name: "Example Finder"),
            ScanTarget(processIdentifier: 8, bundleIdentifier: "com.apple.controlcenter", name: "Control Center"),
        ]

        static func item(
            _ target: Int, x: Double, width: Double = 24, identifier: String? = nil, title: String? = nil
        ) -> ScannedItem {
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: targets[target].bundleIdentifier, identifier: identifier, title: title,
                    frame: ScreenRect(x: x, y: 3.5, width: width, height: 24)),
                appName: targets[target].name)
        }

        static let scan = MenuBarScan(
            trusted: true,
            apps: targets.enumerated().map { index, target in
                AppScan(target: target, outcome: index == 6 ? .noExtrasBar : .read)
            },
            items: [
                item(4, x: 1813), item(4, x: 1843),
                item(0, x: 1865, identifier: ControlItem.alwaysHiddenDivider.identifier),
                item(0, x: 1872, identifier: ControlItem.alwaysHiddenExtension.identifier),
                item(0, x: 1879, identifier: ControlItem.hiddenDivider.identifier),
                item(0, x: 1886, identifier: ControlItem.hiddenFiller.identifier),
                item(0, x: 1893, identifier: ControlItem.hiddenExtension.identifier),
                item(0, x: 1900, identifier: ControlItem.icon.identifier),
                item(1, x: 1930), item(2, x: 1960),
                item(3, x: 1990, title: "CPU"), item(3, x: 2020, title: "Memory"),
                item(5, x: 2380), item(5, x: 2420),
                item(7, x: 2460, identifier: "com.apple.menuextra.clock"),
            ],
            duration: .milliseconds(38))

        /// A bar NookBar can arrange: every item named, Tools always hidden, Weather hidden, Notes, Stats' CPU and
        /// Memory visible, and Control Center's clock, which is locked.
        static let arrangeable = MenuBarScan(
            trusted: true,
            apps: targets.map { AppScan(target: $0, outcome: .read) },
            items: [
                item(4, x: 1764),
                item(0, x: 1794, identifier: ControlItem.alwaysHiddenDivider.identifier),
                item(0, x: 1811, identifier: ControlItem.alwaysHiddenExtension.identifier),
                item(2, x: 1827),
                item(0, x: 1851, identifier: ControlItem.hiddenDivider.identifier),
                item(0, x: 1867, identifier: ControlItem.hiddenFiller.identifier),
                item(0, x: 1884, identifier: ControlItem.hiddenExtension.identifier),
                item(0, x: 1900, identifier: ControlItem.icon.identifier),
                item(1, x: 1930), item(3, x: 1960, width: 88, title: "CPU"), item(3, x: 2054, title: "Memory"),
                item(5, x: 2406, width: 26), item(5, x: 2440, width: 76),
            ],
            duration: .milliseconds(36))

        /// The key `text` names; every text here is one.
        static func key(_ text: String) -> ItemKey {
            guard let key = ItemKey(text: text) else { preconditionFailure("not an item key: \(text)") }
            return key
        }

        /// The arrangement `arrangeable` shows.
        static let arrangeableLayout = Arrangement(
            visible: [
                MenuBarSample.key("com.example.notes"), MenuBarSample.key("com.example.stats/CPU"),
                MenuBarSample.key("com.example.stats/Memory"),
            ],
            hidden: [MenuBarSample.key("com.example.weather")], alwaysHidden: [MenuBarSample.key("com.example.tools")])

        /// The same bar, with one app that did not answer in time.
        static let partial = MenuBarScan(
            trusted: true,
            apps: scan.apps.map { app in
                AppScan(target: app.target, outcome: app.target.processIdentifier == 7 ? .timedOut : app.outcome)
            },
            items: scan.items, duration: .milliseconds(612))

        /// NookBarScanner not trusted while NookBar's own check is.
        static let untrusted = MenuBarScan(
            trusted: false, apps: targets.map { AppScan(target: $0, outcome: .notTrusted) }, items: [])
    }

    private final class MemoryScanner: ScannerConnecting, @unchecked Sendable {
        struct Failure: Error {}
        var replies: [MenuBarScan?]

        init(replies: [MenuBarScan?]) {
            self.replies = replies
        }

        func version() async throws -> String { "0.1 (1)" }

        func scan(_ targets: [ScanTarget]) async throws -> MenuBarScan {
            let reply = replies.count > 1 ? replies.removeFirst() : replies.first ?? nil
            guard let reply else { throw Failure() }
            return reply
        }
    }

    private struct MemoryApps: RunningAppsListing {
        func scanTargets() -> [ScanTarget] { MenuBarSample.targets }
    }

    /// The saved layout in memory: nothing is written.
    private final class MemoryLayoutStore: LayoutStoring {
        var profiles: ProfileSet?

        init(_ profiles: ProfileSet?) {
            self.profiles = profiles
        }

        func save(_ profiles: ProfileSet) {
            self.profiles = profiles
        }
    }

    /// Drags that post nothing: each one changes nothing, or waits as long as the picture takes.
    nonisolated private final class MemoryDragger: ItemDragging {
        let canPost: Bool
        let waits: Bool

        init(canPost: Bool, waits: Bool) {
            self.canPost = canPost
            self.waits = waits
        }

        func drag(from start: ScreenPoint, to end: ScreenPoint, pace: DragPace) async throws {
            if waits {
                try await Task.sleep(for: .seconds(3600))
            }
        }

        func releaseHeld() {}
    }

    /// Nothing in the way of a drag.
    private final class MemoryConditions: DragConditionsReading {
        var onSpaceChange: (() -> Void)?
        var missionControlOpen: Bool { false }
        var mainMenuBarOnScreen: Bool { true }

        func conditions() -> DragConditions { DragConditions() }
    }

    private struct MemoryWindows: MenuBarWindowChecking {
        var mainMenuBarOnScreen = true
        var isMenuOpen = false
    }

    /// Permissions with nothing behind them: `granted` is what macOS would grant, and nothing is asked or opened.
    @MainActor
    private func permissions(store: any SettingsStoring, granted: Set<Permission> = []) -> PermissionsModel {
        let access = MemoryPermissions(granted: granted)
        // A restarter that does nothing, so that a row whose pane was opened shows Restart NookBar (R6.a).
        return PermissionsModel(
            checker: access, requester: access, systemSettings: NoSystemSettings(), store: store, restarter: NoRestart()
        )
    }

    private struct MemoryPermissions: PermissionChecking, PermissionRequesting {
        let granted: Set<Permission>

        func isGranted(_ permission: Permission) -> Bool { granted.contains(permission) }
        func request(_ permission: Permission) -> Bool { false }
    }

    private struct NoSystemSettings: SystemSettingsOpening {
        func openPane(for permission: Permission) {}
    }

    /// A login item in memory: its status, and the error a change throws, if any.
    private final class MemoryLoginItem: LoginItemManaging {
        var status: LoginItemStatus
        let failure: (any Error)?

        init(_ status: LoginItemStatus = .notRegistered, failure: (any Error)? = nil) {
            self.status = status
            self.failure = failure
        }

        func register() throws {
            if let failure { throw failure }
            status = .enabled
        }

        func unregister() throws {
            if let failure { throw failure }
            status = .notRegistered
        }

        func openSystemSettings() {}
    }

    private final class MemorySettingsStore: SettingsStoring {
        var settings: NookBarSettings

        init(_ settings: NookBarSettings = .defaults) {
            self.settings = settings
        }

        func update(_ settings: NookBarSettings) {
            self.settings = settings
        }

        func flush() {}
    }

    private struct NoCopy: TextCopying {
        func copy(_ text: String) {}
    }

    private struct NoDataFolder: DataFolderShowing {
        let newestSetAside: String?

        func open() throws {}
        func revealNewestSetAside() {}
    }

    private struct NoLogs: LogExporting {
        func exportLastHour(to url: URL) throws -> Int { 0 }
    }

    private final class MemoryLanguageStore: LanguagePreferenceStoring {
        var appleLanguages: [String]?

        init(_ appleLanguages: [String]?) {
            self.appleLanguages = appleLanguages
        }
    }

    private struct NoRestart: AppRestarting {
        func restart() {}
    }
#endif
