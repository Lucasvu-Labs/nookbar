import AppKit
import NookBarCore
import QuartzCore

/// Calls back once per refresh of the main display, with the time in seconds, until stopped (HIDE-27).
@MainActor
public protocol FrameTicker: AnyObject {
    func start(_ frame: @escaping @MainActor (Double) -> Void)
    func stop()
}

/// The main display's display link: 60 to 120 frames per second on this Mac's displays. A display link ticks only
/// while its display refreshes, and an idle display may not refresh again after a first step that changed nothing on
/// it, so a 30 Hz timer on the main queue steps in whenever the link has been quiet for that long (R11.d).
public final class DisplayLinkTicker: NSObject, FrameTicker {
    private static let fallbackInterval = 1.0 / 30
    private var link: CADisplayLink?
    private var timer: (any DispatchSourceTimer)?
    private var frame: (@MainActor (Double) -> Void)?
    /// The last time handed on, so that the times only grow, whichever source gives them.
    private var lastTime = 0.0
    /// When a time was last handed on, on the same clock.
    private var lastDelivery = 0.0
    private let screen: () -> NSScreen?
    private let fullRate: Bool
    /// Called with each display link frame's time stamp, never the fallback timer's: `make measure`'s fade grades only
    /// the display link (R6.b of slice 11).
    public var onLinkTick: ((Double) -> Void)?

    /// `screen` gives the display whose refreshes pace the steps: the main one, unless a test has none. `fullRate`
    /// asks the link for the display's highest rate, 120 Hz on a ProMotion display: left to macOS, the built-in
    /// display's link ticked at 60 Hz in the measure build on 2026-11-10 (R6.b of SPEC-FURL-2026-11-10-002).
    public init(screen: @escaping () -> NSScreen? = { NSScreen.main }, fullRate: Bool = false) {
        self.screen = screen
        self.fullRate = fullRate
    }

    /// The rate range the running display link asks for, nil while none runs.
    public var linkRateRange: CAFrameRateRange? {
        link?.preferredFrameRateRange
    }

    public func start(_ frame: @escaping @MainActor (Double) -> Void) {
        stop()
        self.frame = frame
        lastTime = 0
        lastDelivery = CACurrentMediaTime()
        if let screen = screen() {
            let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
            if fullRate {
                let rate = Float(max(screen.maximumFramesPerSecond, 1))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
            }
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now() + Self.fallbackInterval, repeating: Self.fallbackInterval, leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            // The handler runs on the main queue, which the timer was made with.
            MainActor.assumeIsolated {
                self?.fallback()
            }
        }
        timer.resume()
        self.timer = timer
    }

    public func stop() {
        link?.invalidate()
        link = nil
        timer?.cancel()
        timer = nil
        frame = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        onLinkTick?(link.timestamp)
        deliver(link.timestamp)
    }

    private func fallback() {
        let now = CACurrentMediaTime()
        guard now - lastDelivery >= Self.fallbackInterval * 0.9 else { return }
        deliver(now)
    }

    private func deliver(_ time: Double) {
        guard time > lastTime else { return }
        lastTime = time
        lastDelivery = CACurrentMediaTime()
        frame?(time)
    }
}

/// Moves items' lengths along the dividers' spring, one step per display frame (HIDE-27, R11): from where each length
/// is to its target in `SpringCurve.dividerDuration`, then exactly to the target. The first step is written at once,
/// so that a change answers its click or shortcut without waiting for a display frame (R7 of slice 7). A second change
/// replaces the first, starting from the lengths it reached; with Reduce Motion on, the lengths are set in one step.
public final class LengthAnimation {
    /// How far along the spring the step written at once is: one frame at 60 Hz.
    static let firstStep = 1.0 / 60

    private let ticker: any FrameTicker
    private let reduceMotion: () -> Bool

    public init(ticker: any FrameTicker, reduceMotion: @escaping () -> Bool) {
        self.ticker = ticker
        self.reduceMotion = reduceMotion
    }

    /// Whether a change is under way.
    public private(set) var isRunning = false
    /// Called on every write of the lengths, the first one in `run`, and once for a change made at once with Reduce
    /// Motion: where a shortcut's latency ends (SEARCH-08, R7 of slice 7).
    public var onFrame: (() -> Void)?

    private var changes: [(item: any StatusItemHosting, from: Double, to: Double)] = []
    private var start: Double?
    private var completion: (() -> Void)?

    /// Moves each item to its length, then calls `completion` once; a change it replaces never calls its own.
    public func run(_ changes: [(item: any StatusItemHosting, length: Double)], completion: @escaping () -> Void) {
        ticker.stop()
        self.completion = nil
        if reduceMotion() {
            isRunning = false
            self.changes = []
            for change in changes where change.item.length != change.length {
                change.item.length = change.length
            }
            onFrame?()
            completion()
            return
        }
        self.changes = changes.map { (item: $0.item, from: $0.item.length, to: $0.length) }
        start = nil
        self.completion = completion
        isRunning = true
        // A new display link's first frame came 16 to 32 ms after it started on 2026-11-09, or none came until the
        // 30 Hz timer stepped in, past the 40 ms a shortcut may take (R7 of slice 7).
        write(at: Self.firstStep)
        ticker.start { [weak self] time in
            self?.frame(at: time)
        }
    }

    /// The first frame takes the place of the step `run` wrote, one step after the start; each later one sets the
    /// lengths along the curve, and the frame at or after `SpringCurve.dividerDuration` sets them exactly.
    private func frame(at time: Double) {
        guard let start else {
            start = time - Self.firstStep
            return
        }
        let elapsed = time - start
        guard elapsed < SpringCurve.dividerDuration else {
            for change in changes {
                change.item.length = change.to
            }
            onFrame?()
            finish()
            return
        }
        write(at: elapsed)
    }

    /// Sets each length `elapsed` seconds along the spring.
    private func write(at elapsed: Double) {
        let progress = SpringCurve.dividers.progress(at: elapsed)
        for change in changes {
            change.item.length = change.from + (change.to - change.from) * progress
        }
        onFrame?()
    }

    /// Stops an in-flight spring immediately without firing the previous completion handler.
    public func cancel() {
        ticker.stop()
        isRunning = false
        changes = []
        completion = nil
    }

    private func finish() {
        ticker.stop()
        isRunning = false
        changes = []
        let completion = completion
        self.completion = nil
        completion?()
    }
}
