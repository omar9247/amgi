//
//  ReviewGestures.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AppCore
import SwiftUI
#if canImport(UIKit)
import PencilKit
import UIKit
#endif

/// Observes AnkiDroid-style touch gestures over the review card surface
/// without blocking `WKWebView` scrolling, links, audio controls, or lookup.
struct ReviewGestureOverlay: View {
    let isActive: Bool
    let bindingsRaw: String
    let preferScrollOverVerticalSwipes: Bool
    let hapticsEnabled: Bool
    let whiteboard: WhiteboardState
    let onAction: (ReviewShortcutAction) -> Void

    var body: some View {
        #if canImport(UIKit)
        ReviewGestureHostRepresentable(
            isActive: isActive,
            bindings: GesturePreferences.decodeBindings(bindingsRaw),
            preferScrollOverVerticalSwipes: preferScrollOverVerticalSwipes,
            hapticsEnabled: hapticsEnabled,
            whiteboard: whiteboard,
            onAction: onAction
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        #else
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        #endif
    }
}

#if canImport(UIKit)
private struct ReviewGestureHostRepresentable: UIViewRepresentable {
    let isActive: Bool
    let bindings: [ReviewGestureTrigger: ReviewShortcutAction]
    let preferScrollOverVerticalSwipes: Bool
    let hapticsEnabled: Bool
    let whiteboard: WhiteboardState
    let onAction: (ReviewShortcutAction) -> Void

    func makeUIView(context: Context) -> ReviewGestureAnchorView {
        let view = ReviewGestureAnchorView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.configure(
            isActive: isActive,
            bindings: bindings,
            preferScrollOverVerticalSwipes: preferScrollOverVerticalSwipes,
            hapticsEnabled: hapticsEnabled,
            whiteboard: whiteboard,
            onAction: onAction
        )
        return view
    }

    func updateUIView(_ uiView: ReviewGestureAnchorView, context: Context) {
        uiView.configure(
            isActive: isActive,
            bindings: bindings,
            preferScrollOverVerticalSwipes: preferScrollOverVerticalSwipes,
            hapticsEnabled: hapticsEnabled,
            whiteboard: whiteboard,
            onAction: onAction
        )
    }

    static func dismantleUIView(_ uiView: ReviewGestureAnchorView, coordinator: ()) {
        uiView.detachRecognizers()
    }
}

/// Invisible anchor pinned to the card flip region. Its gesture recognizers
/// attach to the enclosing view controller's root view so touches hitting
/// `WKWebView` or SwiftUI `ScrollView` are observed transparently while
/// native hit-testing, scrolling, and tap-lookup remain untouched.
@MainActor
private final class ReviewGestureAnchorView: UIView, UIGestureRecognizerDelegate {
    private var isActive: Bool = false
    private var bindings: [ReviewGestureTrigger: ReviewShortcutAction] = [:]
    private var preferScrollOverVerticalSwipes: Bool = true
    private var hapticsEnabled: Bool = true
    private weak var whiteboard: WhiteboardState?
    private var onAction: ((ReviewShortcutAction) -> Void)?

    private weak var attachedHostView: UIView?
    private var singleTapRecognizer: UITapGestureRecognizer?
    private var doubleTapRecognizer: UITapGestureRecognizer?
    private var longPressRecognizer: UILongPressGestureRecognizer?
    private var twoFingerTapRecognizer: UITapGestureRecognizer?
    private var threeFingerTapRecognizer: UITapGestureRecognizer?
    private var swipeUpRecognizer: UISwipeGestureRecognizer?
    private var swipeDownRecognizer: UISwipeGestureRecognizer?
    private var swipeLeftRecognizer: UISwipeGestureRecognizer?
    private var swipeRightRecognizer: UISwipeGestureRecognizer?
    private var singleTapRequiresDoubleTapFailure = false

    private let haptic = UIImpactFeedbackGenerator(style: .light)

    private var hasAnyTapZone: Bool {
        ReviewGestureTrigger.tapZones.contains { (bindings[$0] ?? .none) != .none }
    }

    private var allRecognizers: [UIGestureRecognizer] {
        [
            singleTapRecognizer,
            doubleTapRecognizer,
            longPressRecognizer,
            twoFingerTapRecognizer,
            threeFingerTapRecognizer,
            swipeUpRecognizer,
            swipeDownRecognizer,
            swipeLeftRecognizer,
            swipeRightRecognizer,
        ].compactMap { $0 }
    }

    func configure(
        isActive: Bool,
        bindings: [ReviewGestureTrigger: ReviewShortcutAction],
        preferScrollOverVerticalSwipes: Bool,
        hapticsEnabled: Bool,
        whiteboard: WhiteboardState,
        onAction: @escaping (ReviewShortcutAction) -> Void
    ) {
        self.isActive = isActive
        self.bindings = bindings
        self.preferScrollOverVerticalSwipes = preferScrollOverVerticalSwipes
        self.hapticsEnabled = hapticsEnabled
        self.whiteboard = whiteboard
        self.onAction = onAction

        ensureAttached()
        syncRecognizerActivation()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            detachRecognizers()
        } else {
            ensureAttached()
            syncRecognizerActivation()
        }
    }

    func detachRecognizers() {
        guard let host = attachedHostView else { return }
        for recognizer in allRecognizers {
            host.removeGestureRecognizer(recognizer)
        }
        singleTapRecognizer = nil
        doubleTapRecognizer = nil
        longPressRecognizer = nil
        twoFingerTapRecognizer = nil
        threeFingerTapRecognizer = nil
        swipeUpRecognizer = nil
        swipeDownRecognizer = nil
        swipeLeftRecognizer = nil
        swipeRightRecognizer = nil
        singleTapRequiresDoubleTapFailure = false
        attachedHostView = nil
    }

    // MARK: - Attachment

    private func findHostView() -> UIView? {
        var responder: UIResponder? = next
        while let current = responder {
            if let vc = current as? UIViewController, let rootView = vc.viewIfLoaded {
                return rootView
            }
            responder = current.next
        }
        var candidate = superview
        var best: UIView?
        while let current = candidate, !(current is UIWindow) {
            best = current
            if Self.containsScrollView(current) {
                return current
            }
            candidate = current.superview
        }
        return best
    }

    private func ensureAttached() {
        guard window != nil, let host = findHostView() else { return }
        if attachedHostView === host { return }
        detachRecognizers()
        attachedHostView = host
        syncRecognizerActivation()
    }

    /// Only install recognizers whose mapped actions are non-`.none` so
    /// unbound gestures add zero latency or interference with WebView links,
    /// text selection, or scrolling.
    private func syncRecognizerActivation() {
        guard let host = attachedHostView else { return }

        let wantsDoubleTap = isActive && (bindings[.doubleTap] ?? .none) != .none
        let wantsSingleTap = isActive && hasAnyTapZone
        let wantsLongPress = isActive && (bindings[.longPress] ?? .none) != .none
        let wantsTwoFinger = isActive && (bindings[.twoFingerTap] ?? .none) != .none
        let wantsThreeFinger = isActive && (bindings[.threeFingerTap] ?? .none) != .none
        let wantsSwipeUp = isActive && (bindings[.swipeUp] ?? .none) != .none
        let wantsSwipeDown = isActive && (bindings[.swipeDown] ?? .none) != .none
        let wantsSwipeLeft = isActive && (bindings[.swipeLeft] ?? .none) != .none
        let wantsSwipeRight = isActive && (bindings[.swipeRight] ?? .none) != .none

        // Double tap must exist before single tap sets its failure requirement.
        updateRecognizer(
            &doubleTapRecognizer,
            enabled: wantsDoubleTap,
            on: host
        ) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
            tap.numberOfTapsRequired = 2
            tap.numberOfTouchesRequired = 1
            return tap
        }

        // Rebuild single tap whenever the double-tap failure requirement flips
        // so disabling double tap immediately removes any tap delay.
        if wantsSingleTap && singleTapRequiresDoubleTapFailure != wantsDoubleTap {
            if let existing = singleTapRecognizer {
                host.removeGestureRecognizer(existing)
                singleTapRecognizer = nil
            }
        }
        updateRecognizer(
            &singleTapRecognizer,
            enabled: wantsSingleTap,
            on: host
        ) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
            tap.numberOfTapsRequired = 1
            tap.numberOfTouchesRequired = 1
            if wantsDoubleTap, let doubleTap = doubleTapRecognizer {
                tap.require(toFail: doubleTap)
            }
            singleTapRequiresDoubleTapFailure = wantsDoubleTap
            return tap
        }
        if !wantsSingleTap {
            singleTapRequiresDoubleTapFailure = false
        }

        updateRecognizer(
            &longPressRecognizer,
            enabled: wantsLongPress,
            on: host
        ) {
            let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            press.minimumPressDuration = 0.5
            press.allowableMovement = 12
            return press
        }

        updateRecognizer(
            &twoFingerTapRecognizer,
            enabled: wantsTwoFinger,
            on: host
        ) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap))
            tap.numberOfTapsRequired = 1
            tap.numberOfTouchesRequired = 2
            return tap
        }

        updateRecognizer(
            &threeFingerTapRecognizer,
            enabled: wantsThreeFinger,
            on: host
        ) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap))
            tap.numberOfTapsRequired = 1
            tap.numberOfTouchesRequired = 3
            return tap
        }

        updateSwipe(&swipeUpRecognizer, direction: .up, enabled: wantsSwipeUp, on: host)
        updateSwipe(&swipeDownRecognizer, direction: .down, enabled: wantsSwipeDown, on: host)
        updateSwipe(&swipeLeftRecognizer, direction: .left, enabled: wantsSwipeLeft, on: host)
        updateSwipe(&swipeRightRecognizer, direction: .right, enabled: wantsSwipeRight, on: host)
    }

    private func updateSwipe(
        _ slot: inout UISwipeGestureRecognizer?,
        direction: UISwipeGestureRecognizer.Direction,
        enabled: Bool,
        on host: UIView
    ) {
        updateRecognizer(&slot, enabled: enabled, on: host) {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
            swipe.direction = direction
            swipe.numberOfTouchesRequired = 1
            return swipe
        }
    }

    private func updateRecognizer<R: UIGestureRecognizer>(
        _ slot: inout R?,
        enabled: Bool,
        on host: UIView,
        make: () -> R
    ) {
        if enabled {
            if slot == nil {
                let recognizer = make()
                recognizer.cancelsTouchesInView = false
                recognizer.delaysTouchesBegan = false
                recognizer.delaysTouchesEnded = false
                recognizer.delegate = self
                host.addGestureRecognizer(recognizer)
                slot = recognizer
            }
        } else if let existing = slot {
            host.removeGestureRecognizer(existing)
            slot = nil
        }
    }

    // MARK: - Actions

    @objc private func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let trigger = tapZone(for: recognizer)
        dispatch(bindings[trigger] ?? .none)
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        dispatch(bindings[.doubleTap] ?? .none)
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        dispatch(bindings[.longPress] ?? .none)
    }

    @objc private func handleTwoFingerTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        dispatch(bindings[.twoFingerTap] ?? .none)
    }

    @objc private func handleThreeFingerTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        dispatch(bindings[.threeFingerTap] ?? .none)
    }

    @objc private func handleSwipe(_ recognizer: UISwipeGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let trigger: ReviewGestureTrigger
        switch recognizer.direction {
        case .up: trigger = .swipeUp
        case .down: trigger = .swipeDown
        case .left: trigger = .swipeLeft
        case .right: trigger = .swipeRight
        default: return
        }
        dispatch(bindings[trigger] ?? .none)
    }

    private func dispatch(_ action: ReviewShortcutAction) {
        guard isActive, action != .none else { return }
        if hapticsEnabled {
            haptic.impactOccurred()
        }
        onAction?(action)
    }

    private func tapZone(for recognizer: UIGestureRecognizer) -> ReviewGestureTrigger {
        let point = recognizer.location(in: self)
        let normX = bounds.width > 0 ? Double(point.x / bounds.width) : 0.5
        let normY = bounds.height > 0 ? Double(point.y / bounds.height) : 0.5
        return GesturePreferences.zone(for: normX, normalizedY: normY)
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard isActive, window != nil, bounds.width >= 1, bounds.height >= 1 else {
            return false
        }
        if let whiteboard, whiteboard.isCanvasReceivingTouches || whiteboard.isMenuOpen {
            return false
        }
        let localPoint = touch.location(in: self)
        guard bounds.contains(localPoint) else { return false }

        if let whiteboard, whiteboard.isPointInBubble(localPoint, containerSize: bounds.size) {
            return false
        }
        if let hitView = touch.view, shouldIgnoreHitView(hitView) {
            return false
        }
        return true
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isActive else { return false }

        if gestureRecognizer === singleTapRecognizer {
            let trigger = tapZone(for: gestureRecognizer)
            return (bindings[trigger] ?? .none) != .none
        }

        if preferScrollOverVerticalSwipes,
           gestureRecognizer === swipeUpRecognizer || gestureRecognizer === swipeDownRecognizer,
           let scrollView = findCardScrollView() {
            let minY = -scrollView.adjustedContentInset.top
            let maxY = max(minY, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
            let edgeTolerance: CGFloat = 12
            if gestureRecognizer === swipeUpRecognizer {
                // Finger swiping up scrolls down; only fire when already near bottom.
                return scrollView.contentOffset.y >= maxY - edgeTolerance
            } else {
                // Finger swiping down scrolls up; only fire when already near top.
                return scrollView.contentOffset.y <= minY + edgeTolerance
            }
        }

        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    // MARK: - View tree helpers

    private func shouldIgnoreHitView(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let node = current {
            if node === attachedHostView { break }
            if node is UIControl
                || node is PKCanvasView
                || node is UINavigationBar
                || node is UITabBar
                || node is UIToolbar
                || node is UITextField
                || node is UITextView {
                return true
            }
            current = node.superview
        }
        return false
    }

    private func findCardScrollView() -> UIScrollView? {
        guard let host = attachedHostView else { return nil }
        let cardFrameInHost = convert(bounds, to: host)
        var best: (view: UIScrollView, area: CGFloat)?
        collectScrollViews(in: host, cardFrameInHost: cardFrameInHost, best: &best)
        return best?.view
    }

    private func collectScrollViews(
        in root: UIView,
        cardFrameInHost: CGRect,
        best: inout (view: UIScrollView, area: CGFloat)?
    ) {
        for subview in root.subviews {
            if subview is PKCanvasView || subview.isHidden || subview.alpha <= 0.01 {
                continue
            }
            if let sv = subview as? UIScrollView, let host = attachedHostView {
                let frame = sv.convert(sv.bounds, to: host)
                let overlap = frame.intersection(cardFrameInHost)
                if !overlap.isNull {
                    let area = overlap.width * overlap.height
                    if area > (best?.area ?? 0) {
                        best = (sv, area)
                    }
                }
            }
            collectScrollViews(in: subview, cardFrameInHost: cardFrameInHost, best: &best)
        }
    }

    private static func containsScrollView(_ root: UIView) -> Bool {
        for subview in root.subviews {
            if subview is UIScrollView { return true }
            if containsScrollView(subview) { return true }
        }
        return false
    }
}
#endif
