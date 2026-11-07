import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

@Suite("Open at login")
struct LoginItemModelTests {
    @Test("turning it on registers NookBar, and the toggle shows on once macOS says enabled")
    func turnsOn() {
        let item = FakeLoginItem(.notRegistered)
        let model = LoginItemModel.fake(item)
        model.refresh()
        #expect(!model.isOn)
        model.set(true)
        #expect(item.registrations == 1)
        #expect(model.status == .enabled)
        #expect(model.isOn)
        #expect(model.problem == nil)
    }

    @Test("waiting for approval reads as off with the note, and turning it on opens Login Items", .tags(.negative))
    func needsApproval() {
        let item = FakeLoginItem(.requiresApproval)
        let model = LoginItemModel.fake(item)
        model.refresh()
        #expect(!model.isOn)
        #expect(model.needsApproval)
        model.set(true)
        #expect(item.registrations == 0)
        #expect(item.openedSystemSettings == 1)
        #expect(!model.isOn)
        model.set(false)
        #expect(item.unregistrations == 0)
    }

    @Test("a failed register leaves the toggle off and names the error by domain and code", .tags(.negative))
    func registerFails() {
        let item = FakeLoginItem(.notRegistered)
        item.failure = NSError(domain: "SMAppServiceErrorDomain", code: 3)
        let model = LoginItemModel.fake(item)
        model.set(true)
        #expect(item.registrations == 1)
        #expect(!model.isOn)
        #expect(model.problem == "Could not change Open at login (SMAppServiceErrorDomain 3).")
    }

    @Test(
        "an error after which macOS reads as the user asked, such as already registered, shows nothing",
        .tags(.negative))
    func alreadyRegistered() {
        let item = FakeLoginItem(.notRegistered)
        item.failure = NSError(domain: "SMAppServiceErrorDomain", code: 12)
        item.afterFailure = .enabled
        let model = LoginItemModel.fake(item)
        model.set(true)
        #expect(model.isOn)
        #expect(model.problem == nil)
    }

    @Test("an error stays while macOS is not where the user asked, and clears once a later read shows it is")
    func errorClearsOnceMacOSCatchesUp() {
        let item = FakeLoginItem(.notRegistered)
        item.failure = NSError(domain: "SMAppServiceErrorDomain", code: 3)
        let model = LoginItemModel.fake(item)
        model.set(true)
        #expect(model.problem != nil)
        model.refresh()
        #expect(model.problem != nil)
        item.status = .enabled
        model.refresh()
        #expect(model.isOn)
        #expect(model.problem == nil)
    }

    @Test("turning it off unregisters once, and a toggle already in place calls nothing")
    func turnsOff() {
        let item = FakeLoginItem(.enabled)
        let model = LoginItemModel.fake(item)
        model.set(true)
        #expect(item.registrations == 0)
        model.set(false)
        #expect(item.unregistrations == 1)
        #expect(model.status == .notRegistered)
        model.set(false)
        #expect(item.unregistrations == 1)
    }

    @Test("reading the status never registers, and each read is reported for the log", .tags(.negative))
    func readsNeverRegister() {
        let item = FakeLoginItem(.notRegistered)
        let model = LoginItemModel.fake(item)
        var reads: [LoginItemStatus] = []
        model.onRead = { reads.append($0) }
        model.refresh()
        model.refresh()
        item.status = .requiresApproval
        model.refresh()
        #expect(item.registrations == 0)
        #expect(reads == [.notRegistered, .notRegistered, .requiresApproval])
    }
}
