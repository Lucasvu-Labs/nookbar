import AppKit
import NookBarCore
import Observation
import os

/// Every adapter the screens use, handed over by the composition root in the app target.
public struct FurlServices {
    public let reader: any MenuBarReading
    public let mover: any ItemMoving
    public let clicker: any ItemClicking
    public let icons: any IconCapturing
    public let surroundings: any MenuBarSurroundings
    public let pointer: any PointerMonitoring
    public let hotKeys: any HotKeyRegistering
    public let ruleEvents: any RuleEventSource
    public let scripts: any ScriptRunning
    public let approvals: any CommandApproving
    public let spacing: any SpacingPreferences
    public let permissions: any PermissionChecking
    public let loginItem: any LoginItemManaging
    public let language: any InterfaceLanguageStoring
    public let relauncher: any AppRelaunching
    public let scanner: any ScannerHealthChecking
    public let store: any FurlStoring
    public let session: any SessionRecording
    public let concealer: any StatusItemConcealing
    /// "0.1.0 (1)".
    public let version: String

    public init(
        reader: any MenuBarReading, mover: any ItemMoving, clicker: any ItemClicking, icons: any IconCapturing,
        surroundings: any MenuBarSurroundings, pointer: any PointerMonitoring, hotKeys: any HotKeyRegistering,
        ruleEvents: any RuleEventSource, scripts: any ScriptRunning, approvals: any CommandApproving,
        spacing: any SpacingPreferences, permissions: any PermissionChecking, loginItem: any LoginItemManaging,
        language: any InterfaceLanguageStoring, relauncher: any AppRelaunching, scanner: any ScannerHealthChecking,
        store: any FurlStoring, session: any SessionRecording, version: String,
        concealer: any StatusItemConcealing = NoOpStatusItemConcealer()
    ) {
        self.reader = reader
        self.mover = mover
        self.clicker = clicker
        self.icons = icons
        self.surroundings = surroundings
        self.pointer = pointer
        self.hotKeys = hotKeys
        self.ruleEvents = ruleEvents
        self.scripts = scripts
        self.approvals = approvals
        self.spacing = spacing
        self.permissions = permissions
        self.loginItem = loginItem
        self.language = language
        self.relauncher = relauncher
        self.scanner = scanner
        self.store = store
        self.session = session
        self.concealer = concealer
        self.version = version
    }
}

/// The state behind every screen and the actions that change the menu bar. It reads the menu bar, keeps the
/// active profile in step with it, moves items for profiles and Focus Mode, and clicks hidden items for the user.
@MainActor
@Observable
public final class FurlModel {
    public let services: FurlServices
    public var settings: FurlSettings {
        didSet { settingsDidChange(from: oldValue) }
    }
    /// Other apps' items, left to right, from the last scan.
    public private(set) var items: [MenuBarItem] = []
    /// PNG pictures of items by ID, when icon pictures are on and Screen Recording is allowed.
    public private(set) var images: [String: Data] = [:]
    /// Which zone each item belongs to. Items macOS just added are counted in the zone for new items.
    public private(set) var arrangement = Arrangement()
    public private(set) var profiles: [Profile] = []
    public private(set) var layout = BarLayout()
    /// True while Furl drags items into place.
    public private(set) var isArranging = false
    /// Furl's own moves may have left items away from the active profile: a move did not finish, or Furl quit while
    /// a move, Focus Mode or a rule had items out of place. Nothing is saved until a scan matches the active profile
    /// again or a layout is applied in full.
    public private(set) var recordingPaused = false
    /// The last thing that went wrong or needs the user, shown in Settings and the menu.
    public var notice: String?
    /// The user dragged Furl's dividers out of order; every zone stays open until they are put back.
    public private(set) var controlsOutOfOrder = false
    /// Furl could not find its own items, so it cannot tell which zone an item is in. Right after launch, while
    /// macOS 26 places the items, this is briefly true.
    public private(set) var zonesUnknown = false
    /// Some items have no name to know them by (since macOS 26, without Accessibility), so the layout is not saved.
    public private(set) var identitiesUnknown = false
    public private(set) var focusModeOn = false
    /// A wide display has room for everything, so nothing is hidden (HIDE-05).
    public private(set) var keepsAllShown = false
    /// Global x where the frontmost app's menus end, when Accessibility lets Furl read it.
    public private(set) var appMenuRightEdge: CGFloat?
    /// Shortcuts macOS refused, usually because another app holds them.
    public private(set) var failedHotKeys: [HotKeyBinding] = []
    public private(set) var scannerHealth: ScannerHealth?

    @ObservationIgnored private(set) var menuBar: any MenuBarControlling
    public let rules: RulesController
    public let language: LanguageModel
    @ObservationIgnored private var secondaryBar: SecondaryBarController?
    @ObservationIgnored private var quickSearch: QuickSearchController?
    @ObservationIgnored private var settingsWindow: SettingsWindowController?
    @ObservationIgnored private var overlays: StyleOverlayController?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var scanAgain = false
    @ObservationIgnored private var focusRestore: Arrangement?
    @ObservationIgnored private var profileBeforeFocusFilter: UUID?
    /// Items a rule moved into view, with where they came from.
    @ObservationIgnored private var promoted: [String: (zone: MenuBarZone, anchor: ArrangementSlot?)] = [:]
    /// Items Furl already tried to place this session, so a move that fails is not retried on every scan.
    @ObservationIgnored private var attemptedPlacements: Set<String> = []
    /// Counts the moves Furl starts, so a reading that a move overtook is taken again instead of being saved.
    @ObservationIgnored private var moveGeneration = 0
    @ObservationIgnored private var userEditedWithoutAccessibility = false
    @ObservationIgnored private var permissionPollTask: Task<Void, Never>?
    @ObservationIgnored private let crashed: Bool
    @ObservationIgnored let logo: NSImage?
    private let log = Logger(subsystem: "com.lucasvu-labs.nookbar", category: "model")

    public convenience init(services: FurlServices, logo: NSImage? = nil) {
        self.init(services: services, logo: logo) { startExpanded in
            MenuBarController(startExpanded: startExpanded, concealer: services.concealer)
        }
    }

    /// Tests hand in a stand-in for the status items.
    init(
        services: FurlServices, logo: NSImage? = nil,
        makeMenuBar: (_ startExpanded: Bool) -> any MenuBarControlling
    ) {
        self.services = services
        self.logo = logo
        settings = services.store.loadSettings()
        profiles = services.store.loadProfiles()
        layout = services.store.loadLayout()
        crashed = services.session.begin()
        menuBar = makeMenuBar(crashed)
        rules = RulesController(services: services)
        language = LanguageModel(store: services.language, relauncher: services.relauncher)
        menuBar.model = self
        rules.model = self
        recordingPaused = settings.layoutUnsettled
    }

    // MARK: Life cycle

    public func start() {
        menuBar.setFurlIconHidden(settings.hidesFurlIcon)
        menuBar.applyState(animated: false)
        services.pointer.start { [weak self] event in self?.menuBar.handlePointer(event) }
        registerHotKeys()
        observeWorkspace()
        overlays = StyleOverlayController(model: self)
        rules.start()
        if crashed {
            notice = String(
                localized:
                    "Furl did not quit normally last time, so every item is shown. Click the Furl icon to hide them.",
                bundle: .module)
        } else if services.permissions.state(of: .accessibility) != .granted {
            notice = Texts.needsAccessibility
            startPermissionMonitor()
        }
        Task {
            await refreshAppMenuEdge()
            // Since macOS 26 Furl's own items get their places a moment after launch.
            for attempt in 1...4 {
                await rescan()
                if !zonesUnknown { break }
                try? await Task.sleep(for: .milliseconds(400 * attempt))
            }
            scannerHealth = await services.scanner.health()
        }
    }

    private func startPermissionMonitor() {
        permissionPollTask?.cancel()
        permissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1500))
                guard let self, !Task.isCancelled else { return }
                if self.services.permissions.state(of: .accessibility) == .granted {
                    if self.notice == Texts.needsAccessibility {
                        self.notice = nil
                    }
                    await self.rescan()
                    return
                }
            }
        }
    }

    /// Quitting removes Furl's items, so macOS shows every other item again and the menu bar looks as it did.
    public func stop() {
        permissionPollTask?.cancel()
        services.mover.releaseDrag()
        services.pointer.stop()
        services.hotKeys.unregisterAll()
        rules.stop()
        overlays?.removeAll()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        menuBar.removeAll()
        services.session.end()
    }

    // MARK: Reading the menu bar

    /// Reads the menu bar again. Calls while a scan runs are folded into one more scan after it.
    public func rescan() async {
        guard !scanning else {
            scanAgain = true
            return
        }
        scanning = true
        defer { scanning = false }
        repeat {
            scanAgain = false
            await scanOnce()
        } while scanAgain
    }

    private func scanOnce() async {
        let generation = moveGeneration
        let scan = await services.reader.scan(appKitControls: menuBar.appKitControlFrames())
        // A move that started meanwhile makes this reading stale; read again rather than save it.
        guard generation == moveGeneration else {
            scanAgain = true
            return
        }
        var found = scan.items
        let concealed = menuBar.concealedBundleIDs
        if !concealed.isEmpty {
            let foundIDs = Set(found.map(\.id))
            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            let retained = items.filter { item in
                guard !foundIDs.contains(item.id), concealed.contains(item.bundleIdentifier) else { return false }
                return running.isEmpty || running.contains(item.bundleIdentifier)
            }
            if !retained.isEmpty {
                found = (retained + found).sorted {
                    ($0.frame.minX, $0.id) < ($1.frame.minX, $1.id)
                }
            }
        }
        let controls = scan.controls
        menuBar.scannedControls = controls
        items = found
        zonesUnknown = !scan.knowsZones
        identitiesUnknown = !scan.identitiesAreStable
        controlsOutOfOrder = Self.outOfOrder(controls)
        guard scan.knowsZones else {
            // Without Furl's own positions nothing can be read or saved; the hidden zone still opens and closes.
            log.info("Scan found \(found.count) items but not Furl's own; zones unknown")
            arrangement = Arrangement(visible: found.map(\.id))
            menuBar.sync(layout: layout, presentItems: Set(found.map(\.id)))
            overlays?.update()
            return
        }
        let read = ArrangementPlanner.read(items: found, controls: controls)
        let saved = activeProfile?.arrangement
        // macOS adds new items at the far left, beyond the always-hidden divider.
        let known = Set(saved?.allItems ?? read.allItems)
        let newcomers = read.alwaysHidden.filter { !known.contains($0) }
        var logical = read
        let preserveSavedZones =
            (!canMove && userEditedWithoutAccessibility)
            || (!canMove && services.concealer.isAvailable)
            || (!concealed.isEmpty)
            || (services.concealer.isAvailable && userEditedWithoutAccessibility)
        if preserveSavedZones, let saved {
            logical = ArrangementPlanner.target(
                saved: saved, present: found, newItemZone: settings.newItemZone)
        } else if settings.newItemZone != .alwaysHidden {
            for id in newcomers {
                logical.remove(id)
                if settings.newItemZone == .visible {
                    logical.visible.insert(id, at: 0)
                } else {
                    logical.hidden.insert(id, at: 0)
                }
            }
        }
        arrangement = logical
        updateKeepsAllShown()
        menuBar.sync(layout: layout, presentItems: Set(found.map(\.id)))
        menuBar.applyState(animated: false)
        if recordingPaused, !isArranging, !focusModeOn, promoted.isEmpty, scan.identitiesAreStable,
            activeProfile.map({ Self.moves(toward: $0.arrangement, in: scan).isEmpty }) ?? true
        {
            // The items are back where the active profile has them, so following the menu bar is safe again.
            recordingPaused = false
            markUnsettled()
        }
        if scan.identitiesAreStable, !recordingPaused { record(logical) }
        overlays?.update()
        rules.itemsChanged()
        if settings.capturesIconImages {
            images = await services.icons.images(of: found)
        } else if !images.isEmpty {
            images = [:]
        }
        // Moves Furl makes by itself never start while another one runs; the scan at its end lands here too.
        guard !isArranging, canArrange else { return }
        let unplaced = newcomers.filter { !attemptedPlacements.contains($0) }
        if !unplaced.isEmpty, settings.newItemZone != .alwaysHidden {
            attemptedPlacements.formUnion(unplaced)
            await place(unplaced, in: settings.newItemZone)
        } else if settings.movesItemsAwayFromNotch {
            await moveAwayFromNotch()
        }
    }

    /// Dividers out of order would hide the Furl icon itself, so Furl stops hiding until they are fixed.
    static func outOfOrder(_ controls: [ControlItem: CGRect]) -> Bool {
        guard let master = controls[.master], let hidden = controls[.hiddenDivider],
            let always = controls[.alwaysHiddenDivider]
        else { return false }
        return !(always.minX <= hidden.minX && hidden.minX <= master.minX)
    }

    private func updateKeepsAllShown() {
        guard let space = menuBar.space(appMenuRightEdge: appMenuRightEdge) else {
            keepsAllShown = false
            return
        }
        let shown = Set(arrangement.visible + arrangement.hidden)
        let width = items.filter { shown.contains($0.id) }.reduce(CGFloat(0)) { $0 + $1.frame.width } + 60
        keepsAllShown = WideDisplayRule.keepsAllShown(
            space: space, allItemsWidth: width, enabled: settings.keepsAllShownOnWideDisplays)
    }

    func refreshAppMenuEdge() async {
        appMenuRightEdge = await services.surroundings.appMenuRightEdge()
    }

    /// The hidden zone would not fit next to the app's menus or would run under the notch (HIDE-06).
    var isCrowded: Bool {
        guard appMenuRightEdge != nil, let space = menuBar.space(appMenuRightEdge: appMenuRightEdge) else {
            return false
        }
        let shown = Set(arrangement.visible + arrangement.hidden)
        let width = items.filter { shown.contains($0.id) }.reduce(CGFloat(0)) { $0 + $1.frame.width } + 60
        return !space.fits(width: width)
    }

    // MARK: Profiles

    public var activeProfile: Profile? {
        profiles.first { $0.id == settings.activeProfileID } ?? profiles.first
    }

    /// Keeps the active profile in step with the menu bar, unless it is locked or Furl itself is moving things.
    private func record(_ logical: Arrangement) {
        if profiles.isEmpty {
            profiles = Profiles.initial(
                arrangement: logical, name: String(localized: "Everyday", bundle: .module))
            settings.activeProfileID = profiles[0].id
            saveProfiles()
            return
        }
        guard let index = profiles.firstIndex(where: { $0.id == activeProfile?.id }), !isArranging, !focusModeOn,
            promoted.isEmpty
        else { return }
        let merged = logical.merged(keepingAbsentFrom: profiles[index].arrangement)
        guard merged != profiles[index].arrangement else { return }
        if profiles[index].isLocked {
            notice = String(
                localized:
                    "The profile \(profiles[index].name) is locked, so the change was not saved. Apply the profile to put the items back.",
                bundle: .module)
            return
        }
        profiles[index].arrangement = merged
        saveProfiles()
    }

    /// Applies an arrangement chosen in Settings > Menu Bar: moves items physically when Accessibility is granted,
    /// and updates the in-app arrangement and active profile either way so the UI and Secondary Bar respond immediately.
    public func applyFromEditor(_ target: Arrangement) async {
        userEditedWithoutAccessibility = true
        arrangement = target
        record(target)
        updateKeepsAllShown()
        menuBar.applyState(animated: true)
        if canArrange, !services.concealer.isAvailable {
            await apply(target)
        } else if !canMove {
            notice = arrangeRefusal ?? Texts.needsAccessibility
        }
    }

    /// Switches or restores a profile from Settings > Profiles: moves items physically when Accessibility is granted,
    /// and activates the profile's in-app arrangement either way.
    public func activateProfileFromUI(id: UUID) async {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        if canArrange, !services.concealer.isAvailable {
            await switchProfile(id: id)
        } else {
            userEditedWithoutAccessibility = true
            settings.activeProfileID = id
            arrangement = ArrangementPlanner.target(
                saved: profile.arrangement, present: items, newItemZone: settings.newItemZone)
            updateKeepsAllShown()
            menuBar.applyState(animated: true)
            if !canMove {
                notice = arrangeRefusal ?? Texts.needsAccessibility
            }
        }
    }

    public func applyCleanSetupFromUI() async {
        if canArrange, !services.concealer.isAvailable {
            await applyCleanSetup()
        } else {
            userEditedWithoutAccessibility = true
            let profile = Profiles.cleanSetup(from: items, name: String(localized: "Clean Setup", bundle: .module))
            profiles.removeAll { $0.name == profile.name }
            profiles.append(profile)
            saveProfiles()
            settings.activeProfileID = profile.id
            arrangement = profile.arrangement
            updateKeepsAllShown()
            menuBar.applyState(animated: true)
            if !canMove {
                notice = arrangeRefusal ?? Texts.needsAccessibility
            }
        }
    }

    /// Becomes the active profile only once the menu bar matches it, so a refused or half-done switch never saves
    /// one profile's layout into another.
    public func switchProfile(id: UUID) async {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        if await apply(profile.arrangement) { settings.activeProfileID = id }
    }

    /// The profile AppleScript, Shortcuts and links mean by a name (see `match`).
    public func profile(named name: String) -> Profile? {
        Self.match(name, in: profiles, by: \.name)
    }

    public func saveCurrentAsProfile(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !zonesUnknown, !identitiesUnknown else {
            notice = Texts.cannotTellItemsApart
            return
        }
        let profile = Profile(name: String(trimmed.prefix(64)), arrangement: arrangement)
        profiles.append(profile)
        settings.activeProfileID = profile.id
        saveProfiles()
    }

    public func update(_ profile: Profile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        saveProfiles()
    }

    public func deleteProfile(id: UUID) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == id }
        if settings.activeProfileID == id { settings.activeProfileID = profiles.first?.id }
        saveProfiles()
    }

    /// The Clean Setup template: everything that can move goes out of sight (HIDE-15).
    public func applyCleanSetup() async {
        if let refusal = arrangeRefusal {
            notice = refusal
            return
        }
        let profile = Profiles.cleanSetup(from: items, name: String(localized: "Clean Setup", bundle: .module))
        profiles.removeAll { $0.name == profile.name }
        profiles.append(profile)
        saveProfiles()
        await switchProfile(id: profile.id)
    }

    public func exportProfiles(to url: URL) {
        do {
            try Profiles.exportJSON(profiles).write(to: url, options: .atomic)
        } catch {
            notice = error.localizedDescription
        }
    }

    public func importProfiles(from url: URL) {
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            profiles += try Profiles.importJSON(data, existing: profiles)
            saveProfiles()
        } catch let error as ProfileError {
            notice = Texts.message(for: error)
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Focus filters choose a profile while a Focus is on and give `nil` when it ends (PROF-03).
    public func focusFilter(profileID: UUID?) async {
        if let profileID {
            if profileBeforeFocusFilter == nil { profileBeforeFocusFilter = activeProfile?.id }
            await switchProfile(id: profileID)
        } else if let previous = profileBeforeFocusFilter {
            profileBeforeFocusFilter = nil
            await switchProfile(id: previous)
        }
    }

    private func saveProfiles() {
        do {
            try services.store.saveProfiles(profiles)
        } catch {
            notice = error.localizedDescription
        }
    }

    // MARK: Moving items

    var canMove: Bool { services.permissions.state(of: .accessibility) == .granted }

    /// Why Furl cannot move items right now, or `nil` when it can.
    var arrangeRefusal: String? {
        if !canMove || zonesUnknown { return Texts.needsAccessibility }
        if identitiesUnknown { return Texts.cannotTellItemsApart }
        if isArranging { return Texts.stillArranging }
        return nil
    }

    /// Furl can move items now: it has Accessibility, knows its own items and every item's name, and is idle.
    public var canArrange: Bool { arrangeRefusal == nil }

    /// Moves items until the menu bar matches `target` (PROF-02) and returns whether it does. Every zone opens first
    /// and goes back as it was after. Furl comes to the front, whose short menus leave items more room, only for a
    /// move the user asked for in a crowded menu bar, and hands the focus back after.
    @discardableResult
    public func apply(_ target: Arrangement, userInitiated: Bool = true) async -> Bool {
        if let refusal = arrangeRefusal {
            notice = refusal
            return false
        }
        isArranging = true
        moveGeneration += 1
        markUnsettled()
        defer {
            isArranging = false
            markUnsettled()
        }
        let frontmost = userInitiated && isCrowded ? Self.otherFrontmostApp() : nil
        if frontmost != nil { NSApp.activate() }
        let previous = menuBar.revealInstantly(.alwaysHidden)
        try? await Task.sleep(for: .milliseconds(150))
        var stopped = false
        passes: for _ in 0..<2 {
            let scan = await services.reader.scan(appKitControls: menuBar.appKitControlFrames())
            let moves = Self.moves(toward: target, in: scan)
            guard !moves.isEmpty else { break }
            for move in moves {
                guard await drag(move) else {
                    stopped = true
                    break passes
                }
            }
        }
        let final = await services.reader.scan(appKitControls: menuBar.appKitControlFrames())
        let reached = !stopped && Self.moves(toward: target, in: final).isEmpty
        menuBar.restore(previous)
        frontmost?.activate()
        recordingPaused = !reached
        if !reached, notice == nil { notice = Texts.layoutNotReached }
        // Read while still arranging, so this scan neither saves the layout nor starts other moves.
        await rescan()
        return reached
    }

    /// The drags still needed to make `scan` look like `target`, for the items present. Furl's own items the scan
    /// did not find, such as the Furl icon when it is hidden, are left out, so the first visible item goes right
    /// of the hidden divider.
    static func moves(toward target: Arrangement, in scan: MenuBarScan) -> [ItemMove] {
        let present = Set(scan.items.map(\.id))
        let wanted = target.keeping(present).slots.filter { slot in
            if case .control(let role) = slot { return scan.controls[role] != nil }
            return true
        }
        return ArrangementPlanner.moves(
            from: ArrangementPlanner.slots(items: scan.items, controls: scan.controls), to: wanted)
    }

    /// Keeps `settings.layoutUnsettled` in step, so a quit or crash while Furl's own moves have items out of place
    /// pauses recording at the next launch (see `recordingPaused`).
    private func markUnsettled() {
        let unsettled = isArranging || recordingPaused || focusModeOn || !promoted.isEmpty
        if settings.layoutUnsettled != unsettled { settings.layoutUnsettled = unsettled }
    }

    /// The app the user is in, unless that is Furl itself, so focus can go back to it.
    static func otherFrontmostApp() -> NSRunningApplication? {
        let frontmost = NSWorkspace.shared.frontmostApplication
        return frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : frontmost
    }

    /// One ⌘-drag, against fresh positions. Returns `false` when moving should stop altogether.
    private func drag(_ move: ItemMove) async -> Bool {
        let scan = await services.reader.scan(appKitControls: menuBar.appKitControlFrames())
        guard let item = scan.items.first(where: { $0.id == move.itemID }) else { return true }
        var frames: [ArrangementSlot: CGRect] = [:]
        for other in scan.items { frames[.item(other.id)] = other.frame }
        for (role, frame) in scan.controls { frames[.control(role)] = frame }
        guard let point = ArrangementPlanner.dropPoint(moving: item, anchor: move.anchor, frames: frames) else {
            return true
        }
        do {
            try await services.mover.drag(item, to: point)
            return true
        } catch {
            notice = Texts.message(for: error)
            log.error("Could not move \(item.id, privacy: .public): \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private func place(_ newcomers: [String], in zone: MenuBarZone) async {
        var target = arrangement
        for id in newcomers {
            target.remove(id)
            if zone == .visible { target.visible.insert(id, at: 0) } else { target.hidden.insert(id, at: 0) }
        }
        await apply(target, userInitiated: false)
    }

    /// Items that would sit under the notch go to the hidden zone (HIDE-08).
    private func moveAwayFromNotch() async {
        guard let screen = menuBar.screen, let notch = ScreenGeometry(screen).notchSpan else { return }
        let covered = items.filter { item in
            arrangement.visible.contains(item.id) && !item.isFixed && item.frame.maxX > notch.lowerBound
                && item.frame.minX < notch.upperBound && !attemptedPlacements.contains(item.id)
        }
        guard !covered.isEmpty else { return }
        attemptedPlacements.formUnion(covered.map(\.id))
        var target = arrangement
        for item in covered {
            target.remove(item.id)
            target.hidden.append(item.id)
        }
        await apply(target, userInitiated: false)
    }

    /// Brings an item into view for a rule (RULE-09): with Accessibility it moves next to the Furl icon and goes
    /// back later; without, its zone opens instead.
    func promote(_ id: String) async {
        guard let zone = arrangement.zone(of: id), zone != .visible else { return }
        let slots = arrangement.slots
        let anchor = slots.firstIndex(of: .item(id)).flatMap { $0 > 0 ? slots[$0 - 1] : nil }
        var target = arrangement
        target.remove(id)
        target.visible.insert(id, at: 0)
        if canArrange {
            promoted[id] = (zone, anchor)
            if await apply(target, userInitiated: false) { return }
            promoted[id] = nil
            markUnsettled()
        }
        menuBar.pinned.insert(zone)
        menuBar.show(zone)
    }

    func demote(_ id: String) async {
        guard let origin = promoted.removeValue(forKey: id) else {
            if let zone = arrangement.zone(of: id) { menuBar.pinned.remove(zone) }
            menuBar.scheduleAutoCollapse()
            return
        }
        var target = arrangement
        target.remove(id)
        if case .item(let neighbour)? = origin.anchor, let index = target[origin.zone].firstIndex(of: neighbour) {
            target[origin.zone].insert(id, at: index + 1)
        } else {
            target[origin.zone].insert(id, at: 0)
        }
        await apply(target, userInitiated: false)
    }

    /// Focus Mode: only the allowed items stay visible until it is turned off (HIDE-14).
    /// While it is on nothing is saved; if a move fails it stays on, so turning it off puts the layout back.
    public func toggleFocusMode() async {
        if focusModeOn {
            guard let restore = focusRestore else {
                focusModeOn = false
                markUnsettled()
                return
            }
            if await apply(restore) {
                focusModeOn = false
                focusRestore = nil
                markUnsettled()
            }
        } else {
            if let refusal = arrangeRefusal {
                notice = refusal
                if refusal == Texts.needsAccessibility { openSettings(section: .permissions) }
                return
            }
            let fixed = Set(items.filter(\.isFixed).map(\.id))
            let target = Profiles.focusArrangement(
                from: arrangement, allowed: Set(settings.focusAllowedItems), fixed: fixed)
            focusRestore = arrangement
            focusModeOn = true
            await apply(target)
        }
    }

    // MARK: Clicking items

    /// Opens an item's menu for the user (BAR-03): its zone opens at once, the item gets a click once it is on
    /// screen, and the zone closes again when the menu does or after 8 seconds (spec section 4.5).
    public func click(_ item: MenuBarItem, rightButton: Bool = false) async {
        guard canMove else {
            notice = Texts.needsAccessibility
            openSettings(section: .permissions)
            return
        }
        let zone = arrangement.zone(of: item.id) ?? .visible
        let previous = menuBar.revealInstantly(zone)
        try? await Task.sleep(for: .milliseconds(60))
        var frame = await currentFrame(of: item)
        var frontmost: NSRunningApplication?
        var attempt = 0
        while attempt < 12, !isOnScreen(frame) {
            if attempt == 6 {
                // Furl's own short menus leave the items more room.
                frontmost = Self.otherFrontmostApp()
                NSApp?.activate()
            }
            try? await Task.sleep(for: .milliseconds(40))
            frame = await currentFrame(of: item, fallback: frame)
            attempt += 1
        }
        guard isOnScreen(frame) else {
            notice = String(
                localized: "There was no room to show \(item.title). Close some apps' menus or use the secondary bar.",
                bundle: .module)
            menuBar.restore(previous)
            frontmost?.activate()
            return
        }
        do {
            try await services.clicker.click(at: CGPoint(x: frame.midX, y: frame.midY), rightButton: rightButton)
            await services.clicker.waitForMenuToClose(ownerPID: item.ownerPID, timeout: .seconds(8))
            // Popovers, and menus of apps Control Center hosts, close without telling; the zone stays open while a
            // menu still shows, for at most a minute more.
            var waits = 0
            while waits < 120, services.surroundings.isMenuOpen() {
                try? await Task.sleep(for: .milliseconds(500))
                waits += 1
            }
        } catch {
            notice = Texts.message(for: error)
        }
        menuBar.restore(previous)
        frontmost?.activate()
    }

    private func currentFrame(of item: MenuBarItem, fallback: CGRect? = nil) async -> CGRect {
        if item.windowID != 0, let windowFrame = services.reader.frame(ofWindow: item.windowID) {
            return windowFrame
        }
        let scan = await services.reader.scan(appKitControls: menuBar.appKitControlFrames())
        return scan.items.first(where: { $0.id == item.id })?.frame ?? fallback ?? item.frame
    }

    private func isOnScreen(_ frame: CGRect) -> Bool {
        guard let screen = menuBar.screen else { return false }
        let bar = ScreenGeometry(screen).quartzMenuBar
        return frame.minX >= bar.minX && frame.maxX <= bar.maxX && frame.minX > (appMenuRightEdge ?? bar.minX)
    }

    /// The item AppleScript and Shortcuts mean by a name (see `match`).
    public func item(named name: String) -> MenuBarItem? {
        Self.match(name, in: items, by: \.title)
    }

    /// What an outside caller means by a name: the only exact match, ignoring case and accents, else the only one
    /// that starts with it. Blank, missing or ambiguous names match nothing, so a script never acts on a guess.
    static func match<Candidate>(_ name: String, in candidates: [Candidate], by key: (Candidate) -> String)
        -> Candidate?
    {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let exact = candidates.filter { key($0).compare(wanted, options: options) == .orderedSame }
        if !exact.isEmpty { return exact.count == 1 ? exact[0] : nil }
        let prefixed = candidates.filter { key($0).range(of: wanted, options: options.union(.anchored)) != nil }
        return prefixed.count == 1 ? prefixed[0] : nil
    }

    // MARK: Commands, panels and windows

    public func handle(_ command: FurlCommand) async {
        switch command {
        case .toggle(let zone): menuBar.toggle(zone)
        case .show(let zone, let seconds):
            if let seconds { rules.leaseZone(zone, seconds: seconds) } else { menuBar.show(zone) }
        case .hide: menuBar.hide(.hidden)
        case .quickSearch: openQuickSearch()
        case .secondaryBar: openSecondaryBar(group: nil)
        case .profile(.id(let id)): await switchProfile(id: id)
        case .profile(.name(let name)):
            if let profile = profile(named: name) { await switchProfile(id: profile.id) }
        case .settings(let section): openSettings(section: section.flatMap(SettingsSection.init(rawValue:)))
        case .focusMode: await toggleFocusMode()
        }
    }

    /// A click on the Furl icon or an empty stretch of the menu bar.
    public func toggleHiddenFromUser() {
        if menuBar.state.hiddenShown {
            menuBar.hide(.hidden)
        } else if settings.usesSecondaryBarWhenCrowded, isCrowded {
            openSecondaryBar(group: nil)
        } else {
            menuBar.show(.hidden)
        }
    }

    /// Shows every zone for a while, as Shortcuts and AppleScript ask.
    public func showAll(for seconds: TimeInterval) {
        rules.leaseZone(.alwaysHidden, seconds: seconds)
    }

    var isSecondaryBarOpen: Bool { secondaryBar?.isOpen ?? false }

    public func openSecondaryBar(group: UUID?) {
        let controller = secondaryBar ?? SecondaryBarController(model: self)
        secondaryBar = controller
        controller.present(group: group)
        Task { await rescan() }
    }

    public func openQuickSearch() {
        let controller = quickSearch ?? QuickSearchController(model: self)
        quickSearch = controller
        controller.present()
        Task { await rescan() }
    }

    public func openSettings(section: SettingsSection? = nil) {
        let controller = settingsWindow ?? SettingsWindowController(model: self)
        settingsWindow = controller
        controller.present(section: section)
        Task { await rescan() }
    }

    // MARK: Settings and system events

    private func settingsDidChange(from old: FurlSettings) {
        do {
            try services.store.saveSettings(settings)
        } catch {
            notice = error.localizedDescription
        }
        if old.hidesFurlIcon != settings.hidesFurlIcon { menuBar.setFurlIconHidden(settings.hidesFurlIcon) }
        if old.hotKeys != settings.hotKeys { registerHotKeys() }
        if old.style != settings.style { overlays?.update() }
        if old.showsDividerLines != settings.showsDividerLines
            || old.keepsAllShownOnWideDisplays != settings.keepsAllShownOnWideDisplays
            || old.menuBarIcon != settings.menuBarIcon
        {
            updateKeepsAllShown()
            menuBar.applyState(animated: true)
        }
        if old.checksIconChanges != settings.checksIconChanges || old.iconCheckInterval != settings.iconCheckInterval {
            rules.restartIconChecks()
        }
        if !old.capturesIconImages && settings.capturesIconImages { Task { await rescan() } }
    }

    public func saveLayout(_ layout: BarLayout) {
        self.layout = layout
        do {
            try services.store.saveLayout(layout)
        } catch {
            notice = error.localizedDescription
        }
        menuBar.sync(layout: layout, presentItems: Set(items.map(\.id)))
    }

    /// Writes the spacing for every app (BAR-08); `nil` puts back Apple's default (BAR-09).
    public func applySpacing(spacing: Int?, padding: Int?) {
        do {
            try services.spacing.apply(spacing: spacing, padding: padding)
            settings.itemSpacing = spacing
            settings.selectionPadding = padding
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Restores all user settings to defaults while preserving the active profile ID and unsettled layout flag,
    /// and resets system menu bar spacing back to macOS defaults.
    public func resetAllSettings() {
        var reset = FurlSettings()
        reset.activeProfileID = settings.activeProfileID
        reset.layoutUnsettled = settings.layoutUnsettled
        try? services.spacing.apply(spacing: nil, padding: nil)
        settings = reset
    }

    func registerHotKeys() {
        services.hotKeys.unregisterAll()
        var failed: [HotKeyBinding] = []
        for (index, binding) in settings.hotKeys.enumerated() where binding.hotKey.isUsable {
            let action = binding.action
            let registered = services.hotKeys.register(binding.hotKey, id: UInt32(index + 1)) { [weak self] in
                self?.perform(action)
            }
            if !registered { failed.append(binding) }
        }
        failedHotKeys = failed
    }

    func perform(_ action: HotKeyAction) {
        switch action {
        case .toggleHidden: toggleHiddenFromUser()
        case .toggleAlwaysHidden: menuBar.toggle(.alwaysHidden)
        case .secondaryBar: openSecondaryBar(group: nil)
        case .quickSearch: openQuickSearch()
        case .toggleFurlIcon: settings.hidesFurlIcon.toggle()
        case .focusMode: Task { await toggleFocusMode() }
        case .clickItem(let id):
            if let item = items.first(where: { $0.id == id }) { Task { await click(item) } }
        case .switchProfile(let id):
            Task { await activateProfileFromUI(id: id) }
        }
    }

    public func triggerWidget(_ action: WidgetAction) {
        switch action {
        case .toggleHidden: toggleHiddenFromUser()
        case .secondaryBar: openSecondaryBar(group: nil)
        case .quickSearch: openQuickSearch()
        case .focusMode: Task { await toggleFocusMode() }
        case .settings: openSettings()
        }
    }

    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        let rescanning: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didWakeNotification,
        ]
        for name in rescanning {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        // Apps add their items a moment after they launch.
                        try? await Task.sleep(for: .seconds(1))
                        await self?.rescan()
                    }
                })
        }
        observers.append(
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                [weak self] _ in
                Task { @MainActor in
                    await self?.refreshAppMenuEdge()
                    self?.updateKeepsAllShown()
                }
            })
    }
}
