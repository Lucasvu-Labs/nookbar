#if DEBUG
    import AppKit
    import Foundation
    import NookBarCore
    import ObjectiveC
    import ScreenCaptureKit
    import Synchronization

    /// G6 (D7): the macOS 27 concealer in the private MenuBarClientCore framework. The owner allowed these private
    /// calls for S0 only, in this Debug-only file (SPEC-FURL-2026-11-03-003 Q5); Release builds have none of it (R6).
    /// The default step only loads the framework and reads the classes' types, so its verdict is at most `partial`;
    /// the assertion itself waits for `PROBE=G6-activate` while the owner watches.
    enum ConcealerProbe {
        static let path = "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"
        static let classes = ["MBAssessmentModeConfiguration", "MBAssessmentModeAssertion"]
        static let selectors = [
            ("MBAssessmentModeConfiguration", "initWithAllowedSystemItems:allowedBundleIdentifiers:"),
            ("MBAssessmentModeAssertion", "activateWithConfiguration:completionHandler:"),
            ("MBAssessmentModeAssertion", "invalidate"),
        ]

        static func inspect(_ run: ProbeRun) async -> ProbeResult {
            guard dlopen(path, RTLD_LAZY) != nil else {
                let message = dlerror().map { String(cString: $0) } ?? "unknown"
                return ProbeResult(
                    name: "G6", verdict: .no, reason: "MenuBarClientCore did not load: \(message)",
                    measurements: ["loaded": false])
            }
            var encodings: [String: Any] = [:]
            var complete = true
            for (className, selector) in selectors {
                let type: AnyClass? = NSClassFromString(className)
                if let type, let method = class_getInstanceMethod(type, NSSelectorFromString(selector)),
                    let encoding = method_getTypeEncoding(method)
                {
                    encodings[className + " " + selector] = String(cString: encoding)
                } else {
                    encodings[className + " " + selector] = NSNull()
                    complete = false
                }
            }
            var types: [String: Any] = [:]
            for className in classes {
                guard let type = NSClassFromString(className) else { continue }
                let entry: [String: Any] = [
                    "properties": properties(of: type), "instanceMethods": methods(of: type),
                    "classMethods": object_getClass(type).map { methods(of: $0) } ?? [:],
                ]
                types[className] = entry
            }
            return ProbeResult(
                name: "G6",
                verdict: complete ? .partial : .no,
                reason: complete
                    ? "MenuBarClientCore loads and has both classes and the three selectors; activation was not tried"
                    : "MenuBarClientCore loads, but a class or a selector is missing",
                measurements: ["loaded": true, "encodings": encodings, "types": types, "activationTried": false]
            )
        }

        /// `PROBE=G6-activate` (D7), only while the owner watches: an assertion that allows every running app but
        /// NookBar, and the system items from Control Center, SystemUIServer and MenuBarAgent. While it holds, for 3 s
        /// at most, the probe reads the allowed items' frames every 100 ms and invalidates at once when one leaves the
        /// menu bar; one picture meanwhile shows whether NookBar's own red item is hidden.
        static func activate(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G6-activate", verdict: .error, reason: "")
            guard dlopen(path, RTLD_LAZY) != nil,
                let configurationType = NSClassFromString("MBAssessmentModeConfiguration"),
                let assertionType = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type
            else {
                result.reason = "MenuBarClientCore or its classes did not load"
                return result
            }
            // Both parameters must be lists of objects, as the configuration's properties declare them.
            let declared = properties(of: configurationType)
            result.measurements["configurationProperties"] = declared
            guard let systemKind = collectionKind(declared, named: "systemitems"),
                let bundleKind = collectionKind(declared, named: "bundleidentifiers")
            else {
                result.reason =
                    "the configuration's properties do not declare both parameters as lists of objects, so no assertion was made"
                return result
            }

            let item = run.statusItem(title: "P")
            item.button?.title = ""
            item.button?.image = ReadingProbes.redSquare()
            await ProbeEvents.waitForOwnItems([ItemProbes.probeItem])
            let allowed = ProbeMenuBar.items()
            guard !allowed.isEmpty, let probeFrame = ProbeEvents.ownFrames()[ItemProbes.probeItem] else {
                result.reason = "Accessibility listed no other app's item or not the probe's item, so nothing was tried"
                return result
            }
            let mapped = allowed.map { ($0.bundleID, $0.identifier) }
            let bundles = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
                .union(allowed.map(\.bundleID))
                .union(SystemMenuBarItems.allowedBundles(from: mapped))
                .subtracting([ProbeMenuBar.nookBarID])
                .sorted()
            let systemItems = SystemMenuBarItems.allowed(from: mapped)
            let systemCodes = SystemMenuBarItems.allowedRawValues(from: mapped)
            result.measurements["allowedBundleIdentifiers"] = bundles
            result.measurements["allowedSystemItems"] = systemItems
            result.measurements["allowedSystemItemCodes"] = systemCodes
            result.measurements["parameterKinds"] = [systemKind, bundleKind]
            let drawnBefore = await ReadingProbes.isDrawn(
                probeFrame, blue: false, savingAs: "G6-activate-before.png", in: run.folder)

            guard
                let allocated = (configurationType as AnyObject).perform(NSSelectorFromString("alloc"))?
                    .takeUnretainedValue(),
                let configuration = allocated.perform(
                    NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:"),
                    with: collection(systemCodes.map(NSNumber.init(value:)), as: systemKind),
                    with: collection(bundles, as: bundleKind))?
                    .takeRetainedValue()
            else {
                result.reason = "the configuration could not be made"
                return result
            }
            let assertion = Assertion(assertionType.init())
            run.onCleanup { assertion.invalidate() }
            let reply = Reply()
            let completion: @Sendable @convention(block) (UnsafeRawPointer?) -> Void = { reply.record($0) }
            let began = Date()
            assertion.activate(with: configuration, completion: unsafeBitCast(completion, to: AnyObject.self))

            var left: [String] = []
            var drawnDuring: Bool?
            while Date().timeIntervalSince(began) < 3 {
                try? await Task.sleep(for: .milliseconds(100))
                left = leftTheMenuBar(allowed, now: ProbeMenuBar.items())
                if !left.isEmpty { break }
                if drawnDuring == nil && Date().timeIntervalSince(began) > 1 {
                    drawnDuring = await ReadingProbes.isDrawn(
                        probeFrame, blue: false, savingAs: "G6-activate-during.png", in: run.folder)
                }
            }
            assertion.invalidate()
            let heldSeconds = Date().timeIntervalSince(began)
            try? await Task.sleep(for: .milliseconds(700))
            let drawnAfter = await ReadingProbes.isDrawn(
                probeFrame, blue: false, savingAs: "G6-activate-after.png", in: run.folder)
            let answer = reply.answer
            result.measurements["completionCalled"] = answer.called
            result.measurements["completionArgument"] = answer.argument ?? NSNull()
            result.measurements["heldSeconds"] = heldSeconds
            result.measurements["allowedItemsThatLeft"] = left
            let drawn: [String: Any] = [
                "before": drawnBefore ?? NSNull(), "during": drawnDuring ?? NSNull(), "after": drawnAfter ?? NSNull(),
            ]
            result.measurements["probeDrawn"] = drawn
            if !left.isEmpty {
                result.reason =
                    "\(left.count) allowed items left the menu bar, so the assertion was invalidated at once"
            } else if drawnBefore == true && drawnDuring == false && drawnAfter == true {
                result.verdict = .yes
                result.reason =
                    "the assertion hid NookBar's item while every allowed item stayed, and invalidate brought the item back"
            } else if drawnDuring == true {
                result.verdict = .no
                result.reason = "the assertion was made, but NookBar's item stayed drawn"
            } else {
                result.verdict = .partial
                result.reason = "the pictures of NookBar's item before, during and after the assertion do not agree"
            }
            return result
        }

        /// The class's declared properties with their runtime attributes, such as `T@"NSArray",R,C,N`.
        private static func properties(of type: AnyClass) -> [String: String] {
            var count: UInt32 = 0
            guard let list = class_copyPropertyList(type, &count) else { return [:] }
            defer { free(list) }
            var properties: [String: String] = [:]
            for index in 0..<Int(count) {
                let property = list[index]
                properties[String(cString: property_getName(property))] =
                    property_getAttributes(property).map { String(cString: $0) } ?? ""
            }
            return properties
        }

        /// The class's method names with their type encodings.
        private static func methods(of type: AnyClass) -> [String: String] {
            var count: UInt32 = 0
            guard let list = class_copyMethodList(type, &count) else { return [:] }
            defer { free(list) }
            var methods: [String: String] = [:]
            for index in 0..<Int(count) {
                let method = list[index]
                methods[NSStringFromSelector(method_getName(method))] =
                    method_getTypeEncoding(method).map { String(cString: $0) } ?? ""
            }
            return methods
        }

        /// The collection class of the property whose name ends in `name`, when it is NSArray, NSSet or NSOrderedSet.
        private static func collectionKind(_ properties: [String: String], named name: String) -> String? {
            guard let attributes = properties.first(where: { $0.key.lowercased().hasSuffix(name) })?.value else {
                return nil
            }
            return ["NSArray", "NSSet", "NSOrderedSet"].first { attributes.hasPrefix("T@\"\($0)\"") }
        }

        private static func collection(_ values: [Any], as kind: String) -> AnyObject {
            switch kind {
            case "NSSet": NSSet(array: values)
            case "NSOrderedSet": NSOrderedSet(array: values)
            default: NSArray(array: values)
            }
        }

        /// The identities of allowed items that are no longer on a menu bar.
        private static func leftTheMenuBar(_ allowed: [MenuBarItemReading], now: [MenuBarItemReading]) -> [String] {
            let shown = Dictionary(grouping: now.filter { ProbeMenuBar.isOnMenuBar($0.frame) }, by: \.bundleID)
            return Dictionary(grouping: allowed.filter { ProbeMenuBar.isOnMenuBar($0.frame) }, by: \.bundleID)
                .compactMap { bundleID, items in (shown[bundleID]?.count ?? 0) < items.count ? bundleID : nil }
                .sorted()
        }
    }

    /// The concealer's assertion, invalidated once however the run ends.
    private final class Assertion {
        private let object: NSObject
        private var active = false

        init(_ object: NSObject) {
            self.object = object
        }

        func activate(with configuration: AnyObject, completion: AnyObject) {
            active = true
            _ = object.perform(
                NSSelectorFromString("activateWithConfiguration:completionHandler:"), with: configuration,
                with: completion)
        }

        func invalidate() {
            guard active else { return }
            active = false
            _ = object.perform(NSSelectorFromString("invalidate"))
        }
    }

    /// What the concealer's completion handler passed, from whatever thread it runs on. Its block type is unknown, so
    /// the first argument is read as a pointer and looked at as an object only when it lies in a malloc zone.
    private nonisolated final class Reply: Sendable {
        private let state = Mutex<(called: Bool, argument: String?)>((false, nil))

        var answer: (called: Bool, argument: String?) { state.withLock { $0 } }

        func record(_ first: UnsafeRawPointer?) {
            let argument: String
            if let first {
                if UInt(bitPattern: first) < 0x1000 {
                    argument = "value \(UInt(bitPattern: first))"
                } else if malloc_zone_from_ptr(first) != nil {
                    let object = Unmanaged<AnyObject>.fromOpaque(first).takeUnretainedValue()
                    argument = (object as? NSError).map { "NSError \($0.domain) \($0.code)" } ?? "\(type(of: object))"
                } else {
                    argument = "a pointer outside the heap"
                }
            } else {
                argument = "nil"
            }
            state.withLock { $0 = (true, argument) }
        }
    }
#endif
