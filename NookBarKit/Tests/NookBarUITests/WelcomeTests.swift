import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The welcome window with fakes behind it: nothing here asks macOS or registers a login item.
@MainActor
private struct Welcome {
    let store: FakeSettingsStore
    let checker = FakePermissionChecker()
    let requester = FakePermissionRequester()
    let item = FakeLoginItem(.notRegistered)
    let model: WelcomeModel

    init(_ settings: NookBarSettings = .defaults) {
        store = FakeSettingsStore(settings)
        model = WelcomeModel(
            store: store,
            permissions: .fake(store: store, checker: checker, requester: requester),
            loginItem: .fake(item))
    }
}

@Suite("Welcome")
struct WelcomeModelTests {
    @Test("Continue and Back walk the four steps, and each step is remembered while the welcome is not done")
    func walksTheSteps() {
        let welcome = Welcome()
        #expect(welcome.model.step == .about)
        welcome.model.next()
        #expect(welcome.model.step == .permissions)
        #expect(welcome.store.settings.welcome == WelcomeState(done: false, step: .permissions))
        welcome.model.next()
        welcome.model.next()
        #expect(welcome.model.step == .settings)
        welcome.model.back()
        #expect(welcome.model.step == .openAtLogin)
        #expect(welcome.store.settings.welcome == WelcomeState(done: false, step: .openAtLogin))
    }

    @Test("a welcome left at step 2 opens there again")
    func resumes() {
        let welcome = Welcome(NookBarSettings(welcome: WelcomeState(done: false, step: .permissions)))
        #expect(welcome.model.step == .permissions)
        #expect(!welcome.model.isDone)
    }

    @Test("the permissions step offers Not Now until something is granted, and the last step offers Done")
    func primaryButton() {
        let welcome = Welcome()
        welcome.model.show(.permissions)
        welcome.model.permissions.refresh()
        #expect(welcome.model.primaryTitle == "Not Now")
        welcome.checker.granted = [.accessibility]
        welcome.model.permissions.refresh()
        #expect(welcome.model.primaryTitle == "Continue")
        welcome.model.show(.about)
        #expect(welcome.model.primaryTitle == "Continue")
        welcome.model.show(.settings)
        #expect(welcome.model.primaryTitle == "Done")
    }

    @Test("Not Now on the permissions step and Done at the end finish the welcome and ask nothing", .tags(.negative))
    func notNowThenDone() {
        let welcome = Welcome()
        var closes = 0
        welcome.model.onFinish = { closes += 1 }
        welcome.model.next()
        welcome.model.next()
        welcome.model.next()
        welcome.model.next()
        #expect(welcome.model.isDone)
        #expect(closes == 1)
        #expect(welcome.requester.requests.isEmpty)
        #expect(welcome.item.registrations == 0)
    }

    @Test("Skip at the Open at login step or the first step finishes it and registers nothing", .tags(.negative))
    func skipRegistersNothing() {
        let first = Welcome()
        first.model.finish()
        #expect(first.model.isDone)
        #expect(first.item.registrations == 0)
        #expect(first.item.status == .notRegistered)
        let third = Welcome()
        third.model.show(.openAtLogin)
        third.model.loginItem.refresh()
        #expect(!third.model.loginItem.isOn)
        third.model.finish()
        #expect(third.model.isDone)
        #expect(third.item.registrations == 0)
    }

    @Test("Open Settings on the last step finishes the welcome and opens Settings")
    func opensSettings() {
        let welcome = Welcome()
        var opened = 0
        welcome.model.onOpenSettings = { opened += 1 }
        welcome.model.show(.settings)
        welcome.model.openSettings()
        #expect(welcome.model.isDone)
        #expect(opened == 1)
    }

    @Test("closing the window finishes the welcome and asks nothing", .tags(.negative))
    func closing() {
        let welcome = Welcome()
        welcome.model.show(.permissions)
        welcome.model.closedByUser()
        #expect(welcome.model.isDone)
        #expect(welcome.requester.requests.isEmpty)
    }

    @Test("showing a welcome already done keeps it done and does not remember the step", .tags(.negative))
    func doneStaysDone() {
        let welcome = Welcome(NookBarSettings(welcome: WelcomeState(done: true, step: .about)))
        let updates = welcome.store.updates
        welcome.model.show(.about)
        welcome.model.next()
        #expect(welcome.model.step == .permissions)
        #expect(welcome.store.settings.welcome == WelcomeState(done: true, step: .about))
        #expect(welcome.store.updates == updates)
    }
}

@Suite("Welcome window")
struct WelcomeWindowTests {
    private func controller(_ welcome: Welcome) -> WelcomeWindowController {
        _ = NSApplication.shared
        return WelcomeWindowController(model: welcome.model, icon: nil, present: { _ in })
    }

    @Test("the window is titled, closable and not resizable, and opens at the step asked for")
    func window() {
        let welcome = Welcome()
        let controller = controller(welcome)
        controller.show(at: .permissions)
        let window = controller.window
        #expect(window?.title == "Welcome to NookBar")
        #expect(window?.styleMask.contains(.closable) == true)
        #expect(window?.styleMask.contains(.resizable) == false)
        #expect(welcome.model.step == .permissions)
        #expect(controller.isShowing)
    }

    @Test("Show Welcome while the window is open keeps its step", .tags(.negative))
    func showAgainKeepsTheStep() {
        let welcome = Welcome()
        let controller = controller(welcome)
        controller.show(at: .about)
        welcome.model.next()
        controller.show(at: .about)
        #expect(welcome.model.step == .permissions)
    }

    @Test("closing the window with its button or ⌘W finishes the welcome", .tags(.negative))
    func closeFinishes() throws {
        let welcome = Welcome()
        let controller = controller(welcome)
        controller.show(at: .permissions)
        let window = try #require(controller.window)
        #expect(controller.windowShouldClose(window))
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
        #expect(welcome.model.isDone)
        #expect(!controller.isShowing)
    }

    @Test("Done closes the window without counting as the user's close")
    func doneCloses() {
        let welcome = Welcome()
        let controller = controller(welcome)
        controller.show(at: .settings)
        welcome.model.finish()
        #expect(!controller.isShowing)
        #expect(welcome.model.isDone)
    }
}

@Suite("Show Welcome")
struct ShowWelcomeTests {
    @Test("About's Show Welcome asks for the welcome window")
    func showWelcome() {
        let about = AboutModel.fake()
        var shown = 0
        about.onShowWelcome = { shown += 1 }
        about.showWelcome()
        #expect(shown == 1)
    }

    @Test("Reset All Settings keeps the welcome and what NookBar knows of permissions", .tags(.negative))
    func resetKeepsWelcomeAndPermissions() {
        var settings = NookBarSettings(
            settingsWindow: SettingsWindowState(section: .about), welcome: WelcomeState(done: true, step: .about))
        settings.permissions[.accessibility].asked = true
        let store = FakeSettingsStore(settings)
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(),
            permissions: .fake(store: store),
            loginItem: .fake(),
            menuBar: .fake())
        model.askToReset()
        model.confirmReset()
        #expect(store.settings.settingsWindow == SettingsWindowState())
        #expect(store.settings.welcome.done)
        #expect(store.settings.permissions[.accessibility].asked)
    }
}
