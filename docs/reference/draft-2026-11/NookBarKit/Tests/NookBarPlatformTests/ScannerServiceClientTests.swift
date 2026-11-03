import CoreGraphics
import Foundation
import NookBarCore
import NookBarPlatform
import NookBarScannerInterface
import Testing

@Suite("ScannerServiceClient")
struct ScannerServiceClientTests {
    @Test("reports the version the service sends back")
    func reportsVersion() async {
        let service = InProcessService(exported: AnsweringScanner(version: "9.9.1"))
        let client = ScannerServiceClient(timeout: 5, makeConnection: service.connect)

        #expect(await client.health() == .running(version: "9.9.1"))
    }

    @Test("gives up after the timeout when the service never answers")
    func timesOut() async {
        let service = InProcessService(exported: SilentScanner())
        let client = ScannerServiceClient(timeout: 0.2, makeConnection: service.connect)
        let started = ContinuousClock.now

        #expect(await client.health() == .unreachable)
        #expect(ContinuousClock.now - started < .seconds(3))
    }

    @Test("reports unreachable when no such service exists")
    func missingService() async {
        let client = ScannerServiceClient(timeout: 2) {
            NSXPCConnection(serviceName: "com.lucasvu-labs.nookbar.NoSuchService")
        }

        #expect(await client.health() == .unreachable)
        #expect(await client.scan(processIDs: [1]) == nil)
    }

    @Test("scanned elements cross the connection intact; a silent service gives nil within the timeout")
    func scans() async {
        let element = FurlScannedElement(
            processID: 42, frame: CGRect(x: 10, y: 0, width: 30, height: 24), title: "Sync", label: nil,
            identifier: "com.example.sync")
        let answering = InProcessService(exported: AnsweringScanner(version: "1", elements: [element]))
        let client = ScannerServiceClient(timeout: 5, makeConnection: answering.connect)
        let silent = ScannerServiceClient(
            timeout: 0.2, makeConnection: InProcessService(exported: SilentScanner()).connect)

        let elements = await client.scan(processIDs: [42])
        #expect(elements?.count == 1)
        #expect(elements?.first?.frame == element.frame)
        #expect(elements?.first?.identifier == "com.example.sync")
        #expect(elements?.first?.label == nil)
        #expect(await silent.scan(processIDs: [42]) == nil)
    }
}

@Suite("StatusItemMatcher")
struct StatusItemMatcherTests {
    let ownPID: Int32 = 99

    func window(_ id: UInt32, x: CGFloat, width: CGFloat = 30, pid: Int32 = 7, name: String? = nil) -> StatusWindow {
        StatusWindow(windowID: id, processID: pid, frame: CGRect(x: x, y: 0, width: width, height: 24), name: name)
    }

    func element(x: CGFloat, width: CGFloat = 30, pid: Int32 = 7, title: String? = nil, identifier: String? = nil)
        -> FurlScannedElement
    {
        FurlScannedElement(
            processID: pid, frame: CGRect(x: x, y: 0, width: width, height: 24), title: title, label: nil,
            identifier: identifier)
    }

    func scan(_ windows: [StatusWindow], _ elements: [FurlScannedElement] = [], appKit: [ControlItem: CGRect] = [:])
        -> MenuBarScan
    {
        StatusItemMatcher.scan(
            windows: windows, elements: elements, appKitControls: appKit, ownPID: ownPID,
            bundleIdentifier: { $0 == 7 ? "com.example.app" : $0 == 5 ? "com.apple.controlcenter" : nil },
            appName: { $0 == 7 ? "Example" : $0 == 5 ? "Control Center" : nil })
    }

    @Test("before macOS 26, Furl's own windows are its own and AppKit's positions count")
    func classicControls() {
        let appKit: [ControlItem: CGRect] = [
            .alwaysHiddenDivider: CGRect(x: 100, y: 0, width: 9, height: 24),
            .hiddenDivider: CGRect(x: 200, y: 0, width: 9, height: 24),
            .master: CGRect(x: 220, y: 0, width: 26, height: 24),
        ]
        let result = scan(
            [window(1, x: 100, width: 9, pid: ownPID), window(2, x: 300), window(3, x: 400, pid: 8)], appKit: appKit)
        #expect(result.knowsZones)
        #expect(result.items.map(\.windowID) == [2, 3])
        #expect(result.items.first?.id == "com.example.app/#0")
        #expect(result.items.first?.title == "Example")
    }

    @Test(
        "since macOS 26, Furl finds its items by window name or accessibility identifier, never at AppKit's placeholder"
    )
    func hostedControls() {
        let placeholder: [ControlItem: CGRect] = [
            .master: CGRect(x: 0, y: 958, width: 42, height: 24),
            .hiddenDivider: CGRect(x: 0, y: 958, width: 42, height: 24),
            .alwaysHiddenDivider: CGRect(x: 0, y: 958, width: 42, height: 24),
        ]
        #expect(!StatusItemMatcher.appKitPositionsAreReal(placeholder))
        let named = scan(
            [
                window(1, x: 50, width: 17, pid: 5, name: "FurlAlwaysHiddenDivider"),
                window(2, x: 70, width: 17, pid: 5, name: "FurlHiddenDivider"),
                window(3, x: 90, width: 42, pid: 5, name: "FurlMaster"),
                window(4, x: 140, pid: 5, name: "Item-0"),
            ], appKit: placeholder)
        #expect(named.knowsZones)
        #expect(named.controls[.master]?.minX == 90)
        #expect(named.items.map(\.windowID) == [4])

        let byIdentifier = scan(
            [
                window(1, x: 50, width: 17, pid: 5), window(2, x: 70, width: 17, pid: 5),
                window(3, x: 90, width: 42, pid: 5),
            ],
            [
                element(x: 50, width: 17, pid: 5, identifier: ControlItem.alwaysHiddenDivider.accessibilityIdentifier),
                element(x: 70, width: 17, pid: 5, identifier: ControlItem.hiddenDivider.accessibilityIdentifier),
                element(x: 90, width: 42, pid: 5, identifier: ControlItem.master.accessibilityIdentifier),
            ], appKit: placeholder)
        #expect(byIdentifier.knowsZones)
        #expect(byIdentifier.items.isEmpty)

        let unknown = scan([window(1, x: 50, pid: 5), window(2, x: 90, pid: 5)], appKit: placeholder)
        #expect(!unknown.knowsZones)
        #expect(unknown.items.count == 2)
    }

    @Test("items Control Center hosts for other apps take their names from Accessibility")
    func hostedItems() {
        let result = scan(
            [window(1, x: 10, pid: 5), window(2, x: 50, pid: 5), window(3, x: 90, pid: 5)],
            [
                element(x: 10, pid: 5, title: "Dropbox"),
                element(x: 50, pid: 5, identifier: "com.apple.menuextra.wifi"),
                element(x: 91, pid: 5, title: "Dropbox"),
            ])
        #expect(
            result.items.map(\.id) == [
                "com.apple.controlcenter/Dropbox", "com.apple.controlcenter/com.apple.menuextra.wifi",
                "com.apple.controlcenter/Dropbox 2",
            ])
        #expect(result.items.first?.title == "Dropbox")
    }

    @Test("an item Control Center hosts belongs to the app its element names")
    func realOwner() {
        let result = scan([window(1, x: 10, pid: 5)], [element(x: 10, pid: 7, title: "Example")])
        #expect(result.items.first?.ownerPID == 7)
        #expect(result.items.first?.bundleIdentifier == "com.example.app")
        #expect(result.items.first?.id == "com.example.app/#0")
    }

    @Test("other managers' wide dividers and windows off the menu bar's row are not items")
    func filters() {
        let result = scan([
            window(1, x: 10), window(2, x: 50, width: 5_000),
            StatusWindow(windowID: 3, processID: 7, frame: CGRect(x: 90, y: 500, width: 30, height: 24)),
            window(4, x: 130),
        ])
        #expect(result.items.map(\.windowID) == [1, 4])
        #expect(result.items.map(\.id) == ["com.example.app/#0", "com.example.app/#1"])
    }

    @Test("a window and an element are the same item only when they overlap enough")
    func overlap() {
        let matched = StatusItemMatcher.items(
            windows: [window(1, x: 10)], elements: [element(x: 30, title: "Far")], bundleIdentifier: { _ in "b" },
            appName: { _ in "App" })
        #expect(matched.first?.title == "App")
        let close = StatusItemMatcher.items(
            windows: [window(1, x: 10)], elements: [element(x: 12, title: "Near")], bundleIdentifier: { _ in "b" },
            appName: { _ in "App" })
        #expect(close.first?.title == "Near")
    }

    @Test("scanned elements survive secure coding")
    func coding() throws {
        let element = FurlScannedElement(
            processID: 3, frame: CGRect(x: 1, y: 2, width: 3, height: 4), title: "T", label: "L", identifier: nil)
        let data = try NSKeyedArchiver.archivedData(withRootObject: element, requiringSecureCoding: true)
        let decoded = try NSKeyedUnarchiver.unarchivedObject(ofClass: FurlScannedElement.self, from: data)
        #expect(decoded?.frame == element.frame)
        #expect(decoded?.label == "L")
        #expect(decoded?.identifier == nil)
    }

    @Test("when macOS 27 MenuBarAgent exposes no per-item status windows, items come from Accessibility elements")
    func menuBarAgentElementsWithoutStatusWindows() {
        let appKit: [ControlItem: CGRect] = [
            .alwaysHiddenDivider: CGRect(x: 100, y: 0, width: 9, height: 24),
            .hiddenDivider: CGRect(x: 200, y: 0, width: 9, height: 24),
            .master: CGRect(x: 220, y: 0, width: 26, height: 24),
        ]
        let elements = [
            element(x: 150, pid: 7, title: "Example"),
            element(x: 260, pid: 5, title: "Wi-Fi", identifier: "com.apple.menuextra.wifi"),
            element(x: 300, pid: 5, title: "Clock", identifier: "com.apple.menuextra.clock"),
            element(x: 220, width: 26, pid: ownPID, identifier: ControlItem.master.accessibilityIdentifier),
        ]
        let result = scan([], elements, appKit: appKit)
        #expect(result.knowsZones)
        #expect(result.identitiesAreStable)
        #expect(
            result.items.map(\.id) == [
                "com.example.app/#0",
                "com.apple.controlcenter/com.apple.menuextra.wifi",
                "com.apple.controlcenter/com.apple.menuextra.clock",
            ])
        #expect(result.items.map(\.windowID) == [0, 0, 0])
        #expect(result.items.last?.isFixed == true)
    }

    @Test("ScreenCaptureIcons crops an item slice when sharing a wide MenuBarAgent backing window")
    func menuBarAgentIconCropRect() {
        let sharedBar = CGRect(x: 0, y: 0, width: 2560, height: 30)
        let itemFrame = CGRect(x: 1840, y: 3, width: 28, height: 24)
        let crop = ScreenCaptureIcons.cropRect(for: itemFrame, in: sharedBar)
        #expect(crop == CGRect(x: 1840, y: 3, width: 28, height: 24))

        let singleItemWindow = CGRect(x: 1840, y: 3, width: 28, height: 24)
        #expect(ScreenCaptureIcons.cropRect(for: itemFrame, in: singleItemWindow) == nil)
    }

    @Test(
        "collapsed AppKit divider frames do not invert control order when MenuBarAgent leaves alwaysHiddenDivider unshifted"
    )
    func menuBarAgentCollapsedAppKitControlsRemainInOrder() throws {
        let appKit: [ControlItem: CGRect] = [
            .master: CGRect(x: 1910, y: 0, width: 26, height: 24),
            .hiddenDivider: CGRect(x: 1135, y: 0, width: 775, height: 24),
            .alwaysHiddenDivider: CGRect(x: 1893, y: 0, width: 0.01, height: 24),
        ]
        let result = scan([], [], appKit: appKit)
        let always = try #require(result.controls[.alwaysHiddenDivider])
        let hidden = try #require(result.controls[.hiddenDivider])
        let master = try #require(result.controls[.master])
        #expect(always.minX <= hidden.minX && hidden.minX <= master.minX)
    }

    @Test(
        "when Accessibility finds master at its real spot but dividers are absent, dividers anchor left of master instead of taking out-of-order AppKit placeholders"
    )
    func masterElementWithoutDividerElementsSynthesizesDividersLeftOfMaster() throws {
        let appKit: [ControlItem: CGRect] = [
            .master: CGRect(x: 1921, y: 0, width: 26, height: 24),
            .hiddenDivider: CGRect(x: 1909, y: 0, width: 9, height: 24),
            .alwaysHiddenDivider: CGRect(x: 1897, y: 0, width: 9, height: 24),
        ]
        let elements = [
            element(x: 1810, pid: 7, title: "Hammer"),
            element(x: 1850, width: 26, pid: ownPID, identifier: ControlItem.master.accessibilityIdentifier),
            element(x: 1890, pid: 5, title: "Cone", identifier: "com.example.cone"),
        ]
        let result = scan([], elements, appKit: appKit)
        let always = try #require(result.controls[.alwaysHiddenDivider])
        let hidden = try #require(result.controls[.hiddenDivider])
        let master = try #require(result.controls[.master])
        #expect(always.minX < hidden.minX && hidden.minX < master.minX)
        #expect(master.minX == 1850)
        let arranged = ArrangementPlanner.read(items: result.items, controls: result.controls)
        #expect(arranged.hidden == ["com.example.app/#0"])
        #expect(arranged.visible == ["com.apple.controlcenter/com.example.cone"])
    }
}

/// An anonymous listener in the test process that exports one scanner object.
private final class InProcessService: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    private let listener = NSXPCListener.anonymous()
    private let exported: NSObject

    init(exported: NSObject) {
        self.exported = exported
        super.init()
        listener.delegate = self
        listener.resume()
    }

    deinit {
        listener.invalidate()
    }

    @Sendable func connect() -> NSXPCConnection {
        NSXPCConnection(listenerEndpoint: listener.endpoint)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = FurlScannerService.makeInterface()
        connection.exportedObject = exported
        connection.resume()
        return true
    }
}

private final class AnsweringScanner: NSObject, FurlScannerProtocol, @unchecked Sendable {
    private let version: String
    private let elements: [FurlScannedElement]

    init(version: String, elements: [FurlScannedElement] = []) {
        self.version = version
        self.elements = elements
    }

    func serviceVersion(withReply reply: @escaping @Sendable (String) -> Void) {
        reply(version)
    }

    func scanMenuBarItems(processIDs: [NSNumber], withReply reply: @escaping @Sendable ([FurlScannedElement]) -> Void) {
        reply(elements)
    }
}

private final class SilentScanner: NSObject, FurlScannerProtocol {
    func serviceVersion(withReply reply: @escaping @Sendable (String) -> Void) {}
    func scanMenuBarItems(processIDs: [NSNumber], withReply reply: @escaping @Sendable ([FurlScannedElement]) -> Void) {
    }
}
