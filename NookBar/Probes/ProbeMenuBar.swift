#if DEBUG
    import AppKit
    import ApplicationServices

    /// One status item as a running app's accessibility extras menu bar lists it. The frame is in global Quartz
    /// coordinates. Titles can name the user's things, so only the G3 result file keeps them (R5).
    struct MenuBarItemReading {
        let pid: pid_t
        let bundleID: String
        let role: String?
        let subrole: String?
        let identifier: String?
        let title: String?
        let detail: String?
        let frame: CGRect?

        /// What tells two readings of the same item apart from other items, without its position.
        var identity: String { bundleID + "|" + (identifier ?? title ?? detail ?? "") }
    }

    /// Reads the extras menu bars of running apps through Accessibility, each app with a 0.5 s messaging timeout.
    enum ProbeMenuBar {
        static let nookBarID = "com.lucasvu-labs.nookbar"

        static func items(includingNookBar: Bool = false) -> [MenuBarItemReading] {
            readings(
                of: NSWorkspace.shared.runningApplications.filter {
                    includingNookBar || $0.bundleIdentifier != nookBarID
                })
        }

        /// The items of NookBar's own processes, the probe's and the helper's, read without asking any other app.
        static func nookBarItems() -> [MenuBarItemReading] {
            readings(of: NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == nookBarID })
        }

        /// The items of the running apps with these bundle identifiers only, such as MenuBarAgent's chevron button, so
        /// that a probe sampling often asks no other app (G11).
        static func items(ofBundles bundles: Set<String>) -> [MenuBarItemReading] {
            readings(
                of: NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map(bundles.contains) ?? false }
            )
        }

        private static func readings(of apps: [NSRunningApplication]) -> [MenuBarItemReading] {
            var readings: [MenuBarItemReading] = []
            for app in apps {
                let bundleID = app.bundleIdentifier ?? ""
                let application = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(application, 0.5)
                guard let bar = element(application, kAXExtrasMenuBarAttribute) else { continue }
                for child in elements(bar, kAXChildrenAttribute) {
                    readings.append(
                        MenuBarItemReading(
                            pid: app.processIdentifier,
                            bundleID: bundleID,
                            role: string(child, kAXRoleAttribute),
                            subrole: string(child, kAXSubroleAttribute),
                            identifier: string(child, kAXIdentifierAttribute),
                            title: string(child, kAXTitleAttribute),
                            detail: string(child, kAXDescriptionAttribute),
                            frame: frame(of: child)
                        ))
                }
            }
            return readings
        }

        /// A string attribute; an empty one counts as absent, since it names nothing.
        static func string(_ element: AXUIElement, _ name: String) -> String? {
            (value(element, name) as? String).flatMap { $0.isEmpty ? nil : $0 }
        }

        static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
            guard let value = value(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return unsafeDowncast(value, to: AXUIElement.self)
        }

        static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
            guard let values = value(element, name) as? [AnyObject] else { return [] }
            return values.compactMap { value in
                CFGetTypeID(value) == AXUIElementGetTypeID() ? unsafeDowncast(value, to: AXUIElement.self) : nil
            }
        }

        static func frame(of element: AXUIElement) -> CGRect? {
            guard let position = axValue(element, kAXPositionAttribute), let size = axValue(element, kAXSizeAttribute)
            else { return nil }
            var origin = CGPoint.zero
            var extent = CGSize.zero
            guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(size, .cgSize, &extent) else {
                return nil
            }
            return CGRect(origin: origin, size: extent)
        }

        private static func axValue(_ element: AXUIElement, _ name: String) -> AXValue? {
            guard let value = value(element, name), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
            return unsafeDowncast(value, to: AXValue.self)
        }

        private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
            return value
        }
    }
#endif
