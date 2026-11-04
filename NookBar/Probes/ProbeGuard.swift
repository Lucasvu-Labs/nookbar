#if DEBUG
    import AppKit
    import CoreGraphics

    /// The target check in front of every synthetic mouse or scroll event that `make probes` posts
    /// (SPEC-FURL-2026-11-03-003 R3, INV1). Points and frames are global Quartz coordinates, with the origin at the top
    /// left of the main display, as CGEvent and Accessibility use them.
    enum ProbeGuard {
        enum Decision: Equatable {
            case allowed
            case refused(String)
        }

        /// An event may start only inside one of NookBar's own items, and start and end only on a menu bar.
        static func check(from start: CGPoint, to end: CGPoint, ownItems: [CGRect], menuBars: [CGRect]) -> Decision {
            guard ownItems.contains(where: { $0.contains(start) }) else {
                return .refused("the start point is not inside one of NookBar's own items")
            }
            guard menuBars.contains(where: { $0.contains(start) }), menuBars.contains(where: { $0.contains(end) })
            else {
                return .refused("the start or end point is not on a menu bar")
            }
            return .allowed
        }

        /// Each display's menu bar strip, in Quartz coordinates.
        static var menuBars: [CGRect] {
            guard let main = NSScreen.screens.first else { return [] }
            return NSScreen.screens.map { screen in
                let height = max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top, 24)
                return CGRect(
                    x: screen.frame.minX, y: main.frame.maxY - screen.frame.maxY, width: screen.frame.width,
                    height: height)
            }
        }

        /// `PROBE=guard`: asks the check about three made-up events and posts nothing, so it needs no permission.
        static func selfTest() -> ProbeResult {
            let bars = menuBars
            guard let bar = bars.first else {
                return ProbeResult(name: "guard", verdict: .error, reason: "no display")
            }
            let item = CGRect(x: bar.midX, y: bar.minY + 2, width: 24, height: bar.height - 4)
            let inside = CGPoint(x: item.midX, y: item.midY)
            let cases: [(name: String, start: CGPoint, end: CGPoint, allowed: Bool)] = [
                ("starts outside every own item", CGPoint(x: bar.minX + 4, y: bar.midY), inside, false),
                ("own item to the menu bar", inside, CGPoint(x: item.maxX + 40, y: bar.midY), true),
                ("own item to below the menu bar", inside, CGPoint(x: item.midX, y: bar.maxY + 200), false),
            ]
            var answers: [[String: Any]] = []
            var asExpected = true
            for event in cases {
                let allowed = check(from: event.start, to: event.end, ownItems: [item], menuBars: bars) == .allowed
                asExpected = asExpected && allowed == event.allowed
                answers.append(["case": event.name, "allowed": allowed])
            }
            let refused = check(from: cases[0].start, to: cases[0].end, ownItems: [item], menuBars: bars) != .allowed
            return ProbeResult(
                name: "guard",
                verdict: asExpected ? .yes : .error,
                reason: asExpected
                    ? "only events that start in an own item and stay on a menu bar pass"
                    : "the check answered a case wrongly",
                measurements: ["refused": refused, "cases": answers, "menuBars": bars.count]
            )
        }
    }
#endif
