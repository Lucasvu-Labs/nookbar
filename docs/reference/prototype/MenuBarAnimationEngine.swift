//
//  MenuBarAnimationEngine.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core & UI Layer
//  Description: High-performance motion and animation engine for Furl.
//               Drives 60Hz/120Hz ProMotion display link interpolation for physical divider sliding,
//               analytic damped spring physics, master button 180° rotation, and capsule pill morphing.
//

import Cocoa
import QuartzCore

public enum AnimationCurveMode {
    case spring(stiffness: Double, damping: Double, mass: Double)
    case easeInOutCubic
    case easeOutQuad
}

@MainActor
public final class MenuBarAnimationEngine {
    public static let shared = MenuBarAnimationEngine()
    
    // Active CADisplayLink or CVDisplayLink driver
    private var activeDisplayLink: CADisplayLink?
    private var animationStartTime: CFTimeInterval = 0
    private var animationDuration: CFTimeInterval = 0.22 // 220ms optimal human perception
    
    private var initialDividerLength: CGFloat = 0
    private var targetDividerLength: CGFloat = 0
    private weak var activeAnimatedItem: NSStatusItem?
    private var animationCompletionHandler: (() -> Void)?
    
    private init() {}
    
    // MARK: - Animate Divider Length (Function 1/6)
    /// Smoothly interpolates NSStatusItem.length from current to target over CADisplayLink at 60Hz/120Hz.
    /// Eliminates abrupt snapping and creates a physical sliding effect across the menu bar.
    public func animateDividerLength(
        item: NSStatusItem,
        from startLength: CGFloat,
        to endLength: CGFloat,
        duration: TimeInterval = 0.22,
        completion: (() -> Void)? = nil
    ) {
        // Cancel any active animation in flight
        stopCurrentAnimation()
        
        self.activeAnimatedItem = item
        self.initialDividerLength = startLength
        self.targetDividerLength = endLength
        self.animationDuration = duration
        self.animationCompletionHandler = completion
        self.animationStartTime = CACurrentMediaTime()
        
        if #available(macOS 14.0, *) {
            // Modern CADisplayLink on macOS 14+ (supports ProMotion 120Hz automatically)
            let link = NSScreen.main?.displayLink(target: self, selector: #selector(handleDisplayLinkTick(_:)))
            link?.add(to: .main, forMode: .common)
            self.activeDisplayLink = link
        } else {
            // Fallback for earlier versions: High-precision 120Hz Timer
            let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self] t in
                Task { @MainActor [weak self] in
                    guard let self = self else { t.invalidate(); return }
                    self.processAnimationStep(currentTime: CACurrentMediaTime(), timerToInvalidate: t)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    
    @objc private func handleDisplayLinkTick(_ displayLink: CADisplayLink) {
        processAnimationStep(currentTime: CACurrentMediaTime(), timerToInvalidate: nil)
    }
    
    private func processAnimationStep(currentTime: CFTimeInterval, timerToInvalidate: Timer?) {
        guard let item = activeAnimatedItem else {
            stopCurrentAnimation()
            timerToInvalidate?.invalidate()
            return
        }
        
        let elapsed = currentTime - animationStartTime
        let progress = min(max(elapsed / animationDuration, 0.0), 1.0)
        
        // Compute progress via Damped Spring formula (tuned for unit interval progress [0, 1])
        let springFactor = solveSpring(t: progress, stiffness: 45.0, damping: 12.0, mass: 1.0)
        let currentLength = initialDividerLength + CGFloat(springFactor) * (targetDividerLength - initialDividerLength)
        
        // Assign interpolated length to NSStatusItem
        item.length = currentLength
        
        // Update overlay styling views synchronously
        MenuBarOverlayController.shared.updateOverlays()
        
        if progress >= 1.0 {
            // Settle precisely on target
            item.length = targetDividerLength
            let completion = animationCompletionHandler
            stopCurrentAnimation()
            timerToInvalidate?.invalidate()
            completion?()
        }
    }
    
    // MARK: - Solve Damped Spring Physics (Function 2/6)
    /// Analytical solution to the standard damped harmonic oscillator equation:
    /// m*x'' + c*x' + k*x = 0, with boundary conditions x(0) = 0, x(1) = 1.
    public func solveSpring(t: Double, stiffness: Double, damping: Double, mass: Double) -> Double {
        if t <= 0.0 { return 0.0 }
        if t >= 1.0 { return 1.0 }
        
        let omega0 = sqrt(stiffness / mass) // Natural frequency
        let zeta = damping / (2.0 * sqrt(stiffness * mass)) // Damping ratio
        
        if zeta < 1.0 {
            // Under-damped system (subtle bounce / organic deceleration)
            let omegaD = omega0 * sqrt(1.0 - (zeta * zeta))
            let decay = exp(-zeta * omega0 * t)
            let oscillation = cos(omegaD * t) + (zeta / sqrt(1.0 - (zeta * zeta))) * sin(omegaD * t)
            return 1.0 - (decay * oscillation)
        } else {
            // Critically damped or over-damped
            let decay = exp(-omega0 * t)
            return 1.0 - (decay * (1.0 + omega0 * t))
        }
    }
    
    // MARK: - Animate Master Button Chevron Rotation (Function 3/6)
    /// Smoothly rotates the chevron icon 180 degrees over CoreAnimation layer.
    public func animateMasterChevron(button: NSStatusBarButton, isExpanded: Bool) {
        guard let layer = button.layer else { return }
        
        button.wantsLayer = true
        let targetAngle: CGFloat = isExpanded ? CGFloat.pi : 0.0
        
        let rotationAnimation = CASpringAnimation(keyPath: "transform.rotation.z")
        rotationAnimation.damping = 18.0
        rotationAnimation.stiffness = 250.0
        rotationAnimation.mass = 0.8
        rotationAnimation.fromValue = isExpanded ? 0.0 : CGFloat.pi
        rotationAnimation.toValue = targetAngle
        rotationAnimation.duration = rotationAnimation.settlingDuration
        rotationAnimation.fillMode = .forwards
        rotationAnimation.isRemovedOnCompletion = false
        
        layer.add(rotationAnimation, forKey: "furl.chevron.rotation")
    }
    
    // MARK: - Animate Pill Capsule Morphing (Function 4/6)
    /// Animates CAShapeLayer path expansion behind status items when zones expand/collapse.
    public func animatePillExpansion(layer: CAShapeLayer, fromPath: CGPath, toPath: CGPath, duration: TimeInterval = 0.22) {
        let pathAnimation = CABasicAnimation(keyPath: "path")
        pathAnimation.fromValue = fromPath
        pathAnimation.toValue = toPath
        pathAnimation.duration = duration
        pathAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pathAnimation.fillMode = .forwards
        pathAnimation.isRemovedOnCompletion = false
        
        layer.add(pathAnimation, forKey: "furl.pill.morph")
        layer.path = toPath
    }
    
    // MARK: - Animate Secondary Bar Presentation (Function 5/6)
    /// Animates floating secondary bar dropping down with spring physics and alpha fade.
    public func animateSecondaryBarPresentation(panel: NSPanel, targetFrame: NSRect, isPresenting: Bool, completion: (@Sendable () -> Void)? = nil) {
        let initialY = isPresenting ? targetFrame.origin.y + 12.0 : targetFrame.origin.y
        let finalY = isPresenting ? targetFrame.origin.y : targetFrame.origin.y + 12.0
        let initialAlpha: CGFloat = isPresenting ? 0.0 : 1.0
        let finalAlpha: CGFloat = isPresenting ? 1.0 : 0.0
        
        var startFrame = targetFrame
        startFrame.origin.y = initialY
        panel.setFrame(startFrame, display: true)
        panel.alphaValue = initialAlpha
        
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = isPresenting ? 0.24 : 0.16
            context.timingFunction = isPresenting ? CAMediaTimingFunction(name: .easeOut) : CAMediaTimingFunction(name: .easeIn)
            context.allowsImplicitAnimation = true
            
            var endFrame = targetFrame
            endFrame.origin.y = finalY
            panel.animator().setFrame(endFrame, display: true)
            panel.animator().alphaValue = finalAlpha
        }, completionHandler: completion)
    }
    
    // MARK: - Stop Current Animation (Function 6/6)
    /// Cancels active display link and cleans up state.
    public func stopCurrentAnimation() {
        if #available(macOS 14.0, *) {
            activeDisplayLink?.invalidate()
            activeDisplayLink = nil
        }
        activeAnimatedItem = nil
        animationCompletionHandler = nil
    }
}
