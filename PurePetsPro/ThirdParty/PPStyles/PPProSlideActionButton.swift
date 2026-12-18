//
//  PPProSlideActionButton.swift
//  PurePetsPro
//
//  Shared Pure Pets Pro slide-to-confirm dock control adapted from Admin's
//  AdminSlideActionButton and redesigned for Pro's luminous outer pill shell,
//  crimson confirmation runway, porcelain circular thumb, and integrated
//  trailing blush circular more-options button.
//
//  Provides both:
//    - `PPProSlideActionButton`: SwiftUI View for SwiftUI screens in Pro.
//    - `PPProSlideActionDockView`: @objc native UIKit view for Objective-C/UIKit
//      controllers such as `PPFulfillmentDetailViewController`.
//

import SwiftUI
import UIKit

// MARK: - Shared Style Constants

private enum PPProSlideMetrics {
    static let outerHeight: CGFloat = 68
    static let outerInset: CGFloat = 6
    static let innerHeight: CGFloat = 56
    static let itemGap: CGFloat = 8
    static let knobInset: CGFloat = 4
    static let thresholdRatio: CGFloat = 0.82
    static let hysteresisResetRatio: CGFloat = 0.76
    static let commitRatio: CGFloat = 0.84
}

private enum PPProSlidePalette {
    static var outerShellFill: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.118, green: 0.090, blue: 0.102, alpha: 1.0) // #1E171A
                : UIColor.ppSurface // #FFFFFF
        }
    }

    static var outerShellBorder: UIColor {
        UIColor { traits in
            if UIAccessibility.isDarkerSystemColorsEnabled {
                return UIColor.ppTextPrimary
            }
            return traits.userInterfaceStyle == .dark
                ? UIColor.ppSurfaceBorder.withAlphaComponent(0.90)
                : UIColor.ppSurfaceBorder.withAlphaComponent(0.75)
        }
    }

    static func trackTopColor(for tint: UIColor) -> UIColor {
        tint
    }

    static func trackBottomColor(for tint: UIColor) -> UIColor {
        if tint.isEqual(UIColor.ppPrimary) {
            return UIColor(red: 0.588, green: 0.075, blue: 0.231, alpha: 1.0) // #96133B
        }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a) {
            return UIColor(hue: h, saturation: min(1.0, s * 1.08), brightness: max(0.25, b * 0.76), alpha: a)
        }
        return UIColor.ppPressedAction
    }

    static var thumbFill: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.996, green: 0.976, blue: 0.980, alpha: 1.0) // #FEF9FA
                : UIColor(red: 0.996, green: 0.988, blue: 0.980, alpha: 1.0) // #FEFCFA warm ivory
        }
    }

    static var moreCircleFill: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.243, green: 0.133, blue: 0.173, alpha: 1.0) // #3E222C
                : UIColor(red: 0.984, green: 0.859, blue: 0.890, alpha: 1.0) // #FBDBE3 soft blush
        }
    }

    static var moreCirclePressedFill: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.310, green: 0.165, blue: 0.216, alpha: 1.0)
                : UIColor(red: 0.957, green: 0.773, blue: 0.824, alpha: 1.0)
        }
    }

    static var moreDotsTint: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1.000, green: 0.580, blue: 0.698, alpha: 1.0) // #FF94B2
                : UIColor(red: 0.588, green: 0.075, blue: 0.231, alpha: 1.0) // #96133B
        }
    }
}

private func ppLocalizedSlideString(_ key: String, fallbackAr: String, fallbackEn: String) -> String {
    let fallback = Language.isRTL() ? fallbackAr : fallbackEn
    let resolved = Language.get(key, alter: fallback)
    if !resolved.isEmpty, resolved != key {
        return resolved
    }
    return fallback
}

// MARK: - SwiftUI Shared Pro Slide Action Button

/// Shared Pure Pets Pro slide-to-confirm control, copied and evolved from Admin's
/// `AdminSlideActionButton` to fit Pro's signature pill capsule dock with optional
/// trailing circular more-options trigger.
public struct PPProSlideActionButton: View {
    public let actionID: String
    public let title: String
    public let tint: Color
    public var releaseTextOverride: String? = nil
    public var progressTextOverride: String? = nil
    public var accessibilityHintOverride: String? = nil
    public var isBusy: Bool = false
    public var isEnabled: Bool = true
    public var showsMoreOptions: Bool = false
    public var moreOptionsAccessibilityLabel: String? = nil
    public var onMoreOptionsTap: (() -> Void)? = nil
    public let onSlideComplete: () -> Bool

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @GestureState private var gestureIsActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var dragIntent: SlideIntent?
    @State private var dragWasInvalidated = false
    @State private var isSubmissionPending = false
    @State private var didFireThresholdHaptic = false

    private struct SlideIntent: Equatable {
        let actionID: String
        let isBusy: Bool
        let isEnabled: Bool
        let isRTL: Bool
        let dynamicTypeSize: DynamicTypeSize
        let title: String
    }

    public init(
        actionID: String,
        title: String,
        tint: Color = Color(uiColor: .ppPrimary),
        releaseTextOverride: String? = nil,
        progressTextOverride: String? = nil,
        accessibilityHintOverride: String? = nil,
        isBusy: Bool = false,
        isEnabled: Bool = true,
        showsMoreOptions: Bool = false,
        moreOptionsAccessibilityLabel: String? = nil,
        onMoreOptionsTap: (() -> Void)? = nil,
        onSlideComplete: @escaping () -> Bool
    ) {
        self.actionID = actionID
        self.title = title
        self.tint = tint
        self.releaseTextOverride = releaseTextOverride
        self.progressTextOverride = progressTextOverride
        self.accessibilityHintOverride = accessibilityHintOverride
        self.isBusy = isBusy
        self.isEnabled = isEnabled
        self.showsMoreOptions = showsMoreOptions
        self.moreOptionsAccessibilityLabel = moreOptionsAccessibilityLabel
        self.onMoreOptionsTap = onMoreOptionsTap
        self.onSlideComplete = onSlideComplete
    }

    private var isRTL: Bool { layoutDirection == .rightToLeft || Language.isRTL() }
    private var isSubmitting: Bool { isBusy || isSubmissionPending }
    private var canSubmit: Bool { isEnabled && !isBusy && !isSubmissionPending }

    private var currentIntent: SlideIntent {
        SlideIntent(
            actionID: actionID,
            isBusy: isBusy,
            isEnabled: isEnabled,
            isRTL: isRTL,
            dynamicTypeSize: dynamicTypeSize,
            title: title
        )
    }

    private var releasePrompt: String {
        releaseTextOverride ?? ppLocalizedSlideString(
            "ProFulfillment_SlideRelease",
            fallbackAr: "أفلت للتأكيد",
            fallbackEn: "Release to confirm"
        )
    }

    private var progressText: String {
        progressTextOverride ?? ppLocalizedSlideString(
            "ProFulfillment_SlideConfirming",
            fallbackAr: "جارٍ التأكيد…",
            fallbackEn: "Confirming…"
        )
    }

    private var accessibilityHintText: String {
        accessibilityHintOverride ?? ppLocalizedSlideString(
            "ProFulfillment_SlideA11yHint",
            fallbackAr: "انقر مرتين لتأكيد هذه الخطوة للطلب.",
            fallbackEn: "Double-tap to confirm this order step."
        )
    }

    private var resolvedMoreOptionsLabel: String {
        moreOptionsAccessibilityLabel ?? ppLocalizedSlideString(
            "ProFulfillment_OtherActions",
            fallbackAr: "إجراءات أخرى للطلب",
            fallbackEn: "Other order actions"
        )
    }

    public var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibilityDock
            } else {
                pillDock
            }
        }
        .onChange(of: actionID) { _, _ in invalidateGesture() }
        .onChange(of: isBusy) { _, _ in
            invalidateGesture()
            isSubmissionPending = false
        }
        .onChange(of: isEnabled) { _, _ in
            invalidateGesture()
            if !isEnabled { isSubmissionPending = false }
        }
        .onChange(of: layoutDirection) { _, _ in invalidateGesture() }
        .onChange(of: dynamicTypeSize) { _, _ in invalidateGesture() }
        .onChange(of: reduceMotion) { _, _ in invalidateGesture() }
        .onChange(of: title) { _, _ in invalidateGesture() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else {
                invalidateGesture()
                isSubmissionPending = false
                return
            }
        }
        .onChange(of: gestureIsActive) { _, active in
            guard !active else { return }
            dragIntent = nil
            dragWasInvalidated = false
            didFireThresholdHaptic = false
            if !isSubmitting {
                settleDragOffset()
            }
        }
        .onDisappear {
            invalidateGesture()
            isSubmissionPending = false
        }
    }

    private var pillDock: some View {
        let rtl = isRTL
        return HStack(spacing: PPProSlideMetrics.itemGap) {
            if rtl, showsMoreOptions {
                moreOptionsCircleButton
            }
            slideRunway(rtl: rtl)
            if !rtl, showsMoreOptions {
                moreOptionsCircleButton
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(PPProSlideMetrics.outerInset)
        .frame(height: PPProSlideMetrics.outerHeight)
        .background(Color(uiColor: PPProSlidePalette.outerShellFill), in: Capsule(style: .continuous))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(
                    Color(uiColor: PPProSlidePalette.outerShellBorder),
                    lineWidth: contrast == .increased ? 2 : 0.75
                )
        }
        .shadow(
            color: contrast == .increased
                ? .clear
                : Color.black.opacity(colorScheme == .dark ? 0.34 : 0.10),
            radius: 16,
            x: 0,
            y: 6
        )
    }

    private func slideRunway(rtl: Bool) -> some View {
        let trackHeight = PPProSlideMetrics.innerHeight
        let knobInset = PPProSlideMetrics.knobInset
        let knobSize = trackHeight - knobInset * 2
        let coordinateSpaceName = "proSlideTrack.\(actionID)"
        let uiTint = UIColor(tint)
        let topFill = Color(uiColor: PPProSlidePalette.trackTopColor(for: uiTint))
        let bottomFill = Color(uiColor: PPProSlidePalette.trackBottomColor(for: uiTint))

        return GeometryReader { geometry in
            let trackWidth = geometry.size.width
            let maxSlide = max(0, trackWidth - knobSize - knobInset * 2)
            let progress: CGFloat = maxSlide > 0 ? min(1, max(0, dragOffset / maxSlide)) : 0
            let nearCompletion = maxSlide > 0 && progress >= PPProSlideMetrics.thresholdRatio
            let curtainWidth = isSubmitting ? trackWidth : min(trackWidth, knobSize + knobInset * 2 + dragOffset)
            let idleOpacity = (isSubmitting || nearCompletion) ? 0.0 : Double(max(0, 1 - progress * 1.55))

            ZStack(alignment: rtl ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: canSubmit || isSubmitting
                                ? [topFill, bottomFill]
                                : [Color(uiColor: .ppSecondarySurface), Color(uiColor: .ppSecondarySurface)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                if canSubmit || isSubmitting {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(isSubmitting ? 0.14 : (0.06 + Double(progress) * 0.16)))
                        .frame(width: max(knobSize + knobInset * 2, curtainWidth), height: trackHeight)
                        .frame(maxWidth: .infinity, alignment: rtl ? .trailing : .leading)
                        .accessibilityHidden(true)
                }

                // Centered resting title
                Text(title)
                    .font(AdminType.headlineBold)
                    .foregroundStyle(canSubmit ? Color.white : Color(uiColor: .ppTextSecondary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
                    .padding(rtl ? .trailing : .leading, knobSize + knobInset * 2 + 6)
                    .padding(rtl ? .leading : .trailing, 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(idleOpacity)
                    .accessibilityHidden(true)

                // Release prompt
                if nearCompletion && !isSubmitting {
                    Text(releasePrompt)
                        .font(AdminType.headlineBold)
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
                        .padding(rtl ? .leading : .trailing, knobSize + knobInset * 2 + 6)
                        .padding(rtl ? .trailing : .leading, 18)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }

                // Submitting indicator
                if isSubmitting {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                        Text(progressText)
                            .font(AdminType.subheadlineBold)
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                    }
                    .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
                }

                // Circular porcelain thumb
                if !isSubmitting {
                    ZStack {
                        Circle()
                            .fill(Color(uiColor: PPProSlidePalette.thumbFill))
                        Image(systemName: nearCompletion ? "checkmark" : (rtl ? "chevron.left" : "chevron.right"))
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(canSubmit ? bottomFill : Color(uiColor: .ppTextSecondary))
                    }
                    .frame(width: knobSize, height: knobSize)
                    .shadow(
                        color: contrast == .increased ? .clear : Color.black.opacity(0.22),
                        radius: gestureIsActive ? 9 : 6,
                        x: 0,
                        y: gestureIsActive ? 4 : 2
                    )
                    .scaleEffect(reduceMotion ? 1.0 : (nearCompletion ? 1.06 : (gestureIsActive ? 0.96 : 1.0)))
                    .animation(reduceMotion ? nil : .spring(response: 0.20, dampingFraction: 0.76), value: nearCompletion)
                    .frame(width: knobSize + knobInset * 2, height: trackHeight)
                    .contentShape(Rectangle())
                    .offset(x: rtl ? -dragOffset : dragOffset)
                    .gesture(
                        DragGesture(minimumDistance: 4, coordinateSpace: .named(coordinateSpaceName))
                            .updating($gestureIsActive) { _, active, _ in active = true }
                            .onChanged { value in
                                guard canSubmit, maxSlide > 0, !dragWasInvalidated else { return }
                                if dragIntent == nil {
                                    dragIntent = currentIntent
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                                guard dragIntent == currentIntent else {
                                    invalidateGesture()
                                    return
                                }
                                let distance = rtl ? -value.translation.width : value.translation.width
                                let clamped = min(maxSlide, max(0, distance))
                                dragOffset = clamped

                                let ratio = clamped / maxSlide
                                if ratio >= PPProSlideMetrics.thresholdRatio && !didFireThresholdHaptic {
                                    didFireThresholdHaptic = true
                                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                                } else if ratio < PPProSlideMetrics.hysteresisResetRatio && didFireThresholdHaptic {
                                    didFireThresholdHaptic = false
                                }
                            }
                            .onEnded { _ in
                                let intent = dragIntent
                                let mayCommit = !dragWasInvalidated
                                    && maxSlide > 0
                                    && dragOffset >= maxSlide * PPProSlideMetrics.commitRatio
                                    && intent == currentIntent
                                dragIntent = nil
                                didFireThresholdHaptic = false
                                if mayCommit {
                                    commit()
                                }
                                settleDragOffset()
                                dragWasInvalidated = false
                            }
                    )
                }
            }
            .coordinateSpace(name: coordinateSpaceName)
            .frame(width: trackWidth, height: trackHeight)
            .clipShape(Capsule(style: .continuous))
            .accessibilityRepresentation {
                Button(action: commit) {
                    Text(title)
                }
                .accessibilityLabel(title)
                .accessibilityHint(accessibilityHintText)
                .accessibilityValue(isSubmitting ? progressText : "")
                .accessibilityIdentifier("pro.slideAction.\(actionID)")
                .disabled(!canSubmit)
            }
            .onChange(of: geometry.size.width) { _, _ in invalidateGesture() }
        }
        .frame(height: trackHeight)
    }

    private var moreOptionsCircleButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onMoreOptionsTap?()
        } label: {
            ZStack {
                Circle()
                    .fill(Color(uiColor: PPProSlidePalette.moreCircleFill))
                if contrast == .increased {
                    Circle()
                        .strokeBorder(Color(uiColor: .ppTextPrimary), lineWidth: 1.5)
                }
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color(uiColor: PPProSlidePalette.moreDotsTint))
            }
            .frame(width: PPProSlideMetrics.innerHeight, height: PPProSlideMetrics.innerHeight)
        }
        .buttonStyle(.plain)
        .disabled(isSubmitting || !isEnabled)
        .opacity((isSubmitting || !isEnabled) ? 0.5 : 1.0)
        .accessibilityLabel(resolvedMoreOptionsLabel)
        .accessibilityIdentifier("pro.slideAction.moreOptions")
    }

    private var accessibilityDock: some View {
        HStack(alignment: .center, spacing: PPProSlideMetrics.itemGap) {
            Button(action: commit) {
                HStack(spacing: 10) {
                    if isSubmitting {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: isRTL ? "chevron.left.circle.fill" : "chevron.right.circle.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .accessibilityHidden(true)
                    }
                    Text(isSubmitting ? progressText : title)
                        .font(AdminType.headlineBold)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: PPProSlideMetrics.innerHeight)
                .background(canSubmit || isSubmitting ? tint : Color(uiColor: .ppSecondarySurface), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
            .accessibilityHint(accessibilityHintText)
            .accessibilityIdentifier("pro.slideAction.\(actionID)")

            if showsMoreOptions {
                moreOptionsCircleButton
            }
        }
        .padding(PPProSlideMetrics.outerInset)
        .background(Color(uiColor: PPProSlidePalette.outerShellFill), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Color(uiColor: PPProSlidePalette.outerShellBorder), lineWidth: contrast == .increased ? 2 : 0.75)
        }
    }

    private func commit() {
        guard canSubmit else { return }
        isSubmissionPending = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if !onSlideComplete() {
            isSubmissionPending = false
        }
    }

    private func invalidateGesture() {
        if gestureIsActive { dragWasInvalidated = true }
        dragIntent = nil
        didFireThresholdHaptic = false
        settleDragOffset()
    }

    private func settleDragOffset() {
        guard !reduceMotion else {
            dragOffset = 0
            return
        }
        withAnimation(AdminAnimation.standard) {
            dragOffset = 0
        }
    }
}

// MARK: - Accessible Track Proxy for VoiceOver Double-Tap

private final class PPProSlideTrackView: UIView {
    var onAccessibilityActivateAction: (() -> Bool)?

    override func accessibilityActivate() -> Bool {
        onAccessibilityActivateAction?() ?? false
    }
}

// MARK: - Native UIKit Shared Pro Slide Action Dock (Objective-C / UIKit Bridge)

/// Native UIKit implementation of Pro's unified slide-to-confirm pill dock.
/// Renders the exact reference geometry:
///   - Outer luminous white pill capsule shell with sculpted shadow
///   - Rich crimson full-capsule slide runway with porcelain circular thumb + bold chevron
///   - Integrated trailing blush-rose circular `•••` more-options button
/// Automatically adapts for Arabic RTL / English LTR, Dark Mode, High Contrast,
/// Reduce Motion, VoiceOver double-tap activation, and Dynamic Type AX1–AX5.
@objc(PPProSlideActionDockView)
public final class PPProSlideActionDockView: UIView, UIGestureRecognizerDelegate {
    private var actionID: String = ""
    private var actionTitle: String = ""
    private var releaseTitle: String = ""
    private var progressTitle: String = ""
    private var moreOptionsTitle: String = ""
    private var primaryTint: UIColor = .ppPrimary
    private var showsMoreOptions: Bool = false
    private var isBusy: Bool = false
    private var isControlEnabled: Bool = true
    private var isSubmissionPending: Bool = false

    private var onSlideCompleteBlock: (() -> Bool)?
    private var onMoreOptionsBlock: (() -> Void)?

    // State & gesture tracking
    private var dragOffset: CGFloat = 0
    private var isDragging: Bool = false
    private var dragWasInvalidated: Bool = false
    private var didFireThresholdHaptic: Bool = false
    private var nearCompletion: Bool = false
    private var dragIntentToken: String = ""

    // Views — Standard Pill Mode
    private let outerCapsule = UIView()
    private let trackView = PPProSlideTrackView()
    private let trackGradientLayer = CAGradientLayer()
    private let trackSheenLayer = CAGradientLayer()
    private let progressCurtainView = UIView()
    private let idleLabel = UILabel()
    private let releaseLabel = UILabel()
    private let submittingStack = UIStackView()
    private let submittingSpinner = UIActivityIndicatorView(style: .medium)
    private let submittingLabel = UILabel()
    private let thumbView = UIView()
    private let thumbGlyphView = UIImageView()
    private let moreButton = UIButton(type: .custom)

    // Views — Accessibility AX1–AX5 Mode
    private let accessibilityContainer = UIStackView()
    private let accessibilityPrimaryButton = UIButton(type: .system)
    private let accessibilityMoreButton = UIButton(type: .custom)

    private var panGesture: UIPanGestureRecognizer!

    private var isRTL: Bool { Language.isRTL() }
    private var isSubmitting: Bool { isBusy || isSubmissionPending }
    private var canSubmit: Bool { isControlEnabled && !isBusy && !isSubmissionPending }
    private var isAccessibilityTextMode: Bool {
        traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func commonInit() {
        backgroundColor = .clear
        clipsToBounds = false
        translatesAutoresizingMaskIntoConstraints = false
        semanticContentAttribute = .forceLeftToRight

        setupOuterCapsule()
        setupStandardTrack()
        setupMoreButton()
        setupAccessibilityFallback()

        panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        panGesture.delegate = self
        panGesture.cancelsTouchesInView = true
        trackView.addGestureRecognizer(panGesture)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLifecycleInterrupt),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLifecycleInterrupt),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAccessibilityChange),
            name: UIAccessibility.darkerSystemColorsStatusDidChangeNotification,
            object: nil
        )

        applyPalette()
        updateLayoutMode()
    }

    private func setupOuterCapsule() {
        outerCapsule.translatesAutoresizingMaskIntoConstraints = false
        outerCapsule.layer.cornerCurve = .continuous
        outerCapsule.clipsToBounds = false
        outerCapsule.semanticContentAttribute = .forceLeftToRight
        addSubview(outerCapsule)

        NSLayoutConstraint.activate([
            outerCapsule.leadingAnchor.constraint(equalTo: leadingAnchor),
            outerCapsule.trailingAnchor.constraint(equalTo: trailingAnchor),
            outerCapsule.topAnchor.constraint(equalTo: topAnchor),
            outerCapsule.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func setupStandardTrack() {
        trackView.clipsToBounds = true
        trackView.layer.cornerCurve = .continuous
        trackView.semanticContentAttribute = .forceLeftToRight
        trackView.isAccessibilityElement = true
        trackView.accessibilityTraits = .button
        trackView.onAccessibilityActivateAction = { [weak self] in
            guard let self, self.canSubmit else { return false }
            self.commitSlide()
            return true
        }
        outerCapsule.addSubview(trackView)

        trackGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        trackGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        trackView.layer.addSublayer(trackGradientLayer)

        trackSheenLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        trackSheenLayer.endPoint = CGPoint(x: 0.5, y: 0.55)
        trackSheenLayer.colors = [
            UIColor.white.withAlphaComponent(0.14).cgColor,
            UIColor.white.withAlphaComponent(0.0).cgColor
        ]
        trackView.layer.addSublayer(trackSheenLayer)

        progressCurtainView.isUserInteractionEnabled = false
        progressCurtainView.layer.cornerCurve = .continuous
        progressCurtainView.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        trackView.addSubview(progressCurtainView)

        idleLabel.font = Styling.fontBold(18)
        idleLabel.textColor = .white
        idleLabel.textAlignment = .center
        idleLabel.numberOfLines = 1
        idleLabel.adjustsFontSizeToFitWidth = true
        idleLabel.minimumScaleFactor = 0.76
        idleLabel.isUserInteractionEnabled = false
        idleLabel.isAccessibilityElement = false
        trackView.addSubview(idleLabel)

        releaseLabel.font = Styling.fontBold(18)
        releaseLabel.textColor = .white
        releaseLabel.textAlignment = .center
        releaseLabel.numberOfLines = 1
        releaseLabel.adjustsFontSizeToFitWidth = true
        releaseLabel.minimumScaleFactor = 0.80
        releaseLabel.alpha = 0
        releaseLabel.isUserInteractionEnabled = false
        releaseLabel.isAccessibilityElement = false
        trackView.addSubview(releaseLabel)

        submittingStack.axis = .horizontal
        submittingStack.alignment = .center
        submittingStack.spacing = 8
        submittingStack.isHidden = true
        submittingStack.isUserInteractionEnabled = false
        submittingStack.isAccessibilityElement = false
        submittingSpinner.color = .white
        submittingSpinner.hidesWhenStopped = true
        submittingLabel.font = Styling.fontBold(16)
        submittingLabel.textColor = .white
        submittingLabel.numberOfLines = 1
        submittingStack.addArrangedSubview(submittingSpinner)
        submittingStack.addArrangedSubview(submittingLabel)
        trackView.addSubview(submittingStack)

        thumbView.isUserInteractionEnabled = false
        thumbView.layer.cornerCurve = .continuous
        thumbView.isAccessibilityElement = false
        trackView.addSubview(thumbView)

        thumbGlyphView.contentMode = .scaleAspectFit
        thumbGlyphView.isUserInteractionEnabled = false
        thumbGlyphView.isAccessibilityElement = false
        thumbView.addSubview(thumbGlyphView)
    }

    private func setupMoreButton() {
        moreButton.layer.cornerCurve = .continuous
        let symConfig = UIImage.SymbolConfiguration(pointSize: 20, weight: .bold)
        moreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: symConfig), for: .normal)
        moreButton.addTarget(self, action: #selector(moreButtonTouchDown), for: [.touchDown, .touchDragEnter])
        moreButton.addTarget(self, action: #selector(moreButtonTouchUp), for: [.touchUpOutside, .touchCancel, .touchDragExit])
        moreButton.addTarget(self, action: #selector(moreButtonTapped), for: .touchUpInside)
        moreButton.accessibilityIdentifier = "pro.slideAction.moreOptions"
        outerCapsule.addSubview(moreButton)
    }

    private func setupAccessibilityFallback() {
        accessibilityContainer.axis = .horizontal
        accessibilityContainer.alignment = .center
        accessibilityContainer.spacing = PPProSlideMetrics.itemGap
        accessibilityContainer.translatesAutoresizingMaskIntoConstraints = false
        accessibilityContainer.isHidden = true
        outerCapsule.addSubview(accessibilityContainer)

        accessibilityPrimaryButton.titleLabel?.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: Styling.fontBold(17))
        accessibilityPrimaryButton.titleLabel?.adjustsFontForContentSizeCategory = true
        accessibilityPrimaryButton.titleLabel?.numberOfLines = 0
        accessibilityPrimaryButton.titleLabel?.textAlignment = .center
        accessibilityPrimaryButton.contentEdgeInsets = UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        accessibilityPrimaryButton.layer.cornerRadius = 24
        accessibilityPrimaryButton.layer.cornerCurve = .continuous
        accessibilityPrimaryButton.setTitleColor(.white, for: .normal)
        accessibilityPrimaryButton.addTarget(self, action: #selector(accessibilityPrimaryTapped), for: .touchUpInside)
        accessibilityPrimaryButton.translatesAutoresizingMaskIntoConstraints = false
        accessibilityPrimaryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: PPProSlideMetrics.innerHeight).isActive = true

        accessibilityMoreButton.layer.cornerRadius = PPProSlideMetrics.innerHeight / 2
        accessibilityMoreButton.layer.cornerCurve = .continuous
        let symConfig = UIImage.SymbolConfiguration(pointSize: 20, weight: .bold)
        accessibilityMoreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: symConfig), for: .normal)
        accessibilityMoreButton.addTarget(self, action: #selector(moreButtonTapped), for: .touchUpInside)
        accessibilityMoreButton.translatesAutoresizingMaskIntoConstraints = false
        accessibilityMoreButton.widthAnchor.constraint(equalToConstant: PPProSlideMetrics.innerHeight).isActive = true
        accessibilityMoreButton.heightAnchor.constraint(equalToConstant: PPProSlideMetrics.innerHeight).isActive = true
        accessibilityMoreButton.accessibilityIdentifier = "pro.slideAction.moreOptions"

        accessibilityContainer.addArrangedSubview(accessibilityPrimaryButton)
        accessibilityContainer.addArrangedSubview(accessibilityMoreButton)

        NSLayoutConstraint.activate([
            accessibilityContainer.leadingAnchor.constraint(equalTo: outerCapsule.leadingAnchor, constant: PPProSlideMetrics.outerInset),
            accessibilityContainer.trailingAnchor.constraint(equalTo: outerCapsule.trailingAnchor, constant: -PPProSlideMetrics.outerInset),
            accessibilityContainer.topAnchor.constraint(equalTo: outerCapsule.topAnchor, constant: PPProSlideMetrics.outerInset),
            accessibilityContainer.bottomAnchor.constraint(equalTo: outerCapsule.bottomAnchor, constant: -PPProSlideMetrics.outerInset),
        ])
    }

    // MARK: - Objective-C Configuration API

    @objc public func configureWithActionID(
        _ actionID: String,
        title: String,
        releaseTitle: String?,
        progressTitle: String?,
        tintColor: UIColor?,
        isBusy: Bool,
        isEnabled: Bool,
        showsMoreOptions: Bool,
        moreOptionsTitle: String?,
        onSlideComplete: @escaping () -> Bool,
        onMoreOptions: (() -> Void)?
    ) {
        let intentChanged = self.actionID != actionID
            || self.actionTitle != title
            || self.isBusy != isBusy
            || self.isControlEnabled != isEnabled
            || self.showsMoreOptions != showsMoreOptions

        self.actionID = actionID
        self.actionTitle = title
        self.releaseTitle = (releaseTitle?.isEmpty == false ? releaseTitle! : nil)
            ?? ppLocalizedSlideString("ProFulfillment_SlideRelease", fallbackAr: "أفلت للتأكيد", fallbackEn: "Release to confirm")
        self.progressTitle = (progressTitle?.isEmpty == false ? progressTitle! : nil)
            ?? ppLocalizedSlideString("ProFulfillment_SlideConfirming", fallbackAr: "جارٍ التأكيد…", fallbackEn: "Confirming…")
        self.moreOptionsTitle = (moreOptionsTitle?.isEmpty == false ? moreOptionsTitle! : nil)
            ?? ppLocalizedSlideString("ProFulfillment_OtherActions", fallbackAr: "إجراءات أخرى للطلب", fallbackEn: "Other order actions")
        self.primaryTint = tintColor ?? .ppPrimary
        self.isBusy = isBusy
        self.isControlEnabled = isEnabled
        self.showsMoreOptions = showsMoreOptions
        self.onSlideCompleteBlock = onSlideComplete
        self.onMoreOptionsBlock = onMoreOptions

        if !isBusy {
            self.isSubmissionPending = false
        }
        if intentChanged {
            invalidateActiveGesture()
        }

        idleLabel.text = actionTitle
        releaseLabel.text = self.releaseTitle
        submittingLabel.text = self.progressTitle
        accessibilityPrimaryButton.setTitle(isSubmitting ? self.progressTitle : actionTitle, for: .normal)
        accessibilityPrimaryButton.isEnabled = canSubmit
        accessibilityPrimaryButton.accessibilityIdentifier = "pro.slideAction.\(actionID)"

        let hint = ppLocalizedSlideString(
            "ProFulfillment_SlideA11yHint",
            fallbackAr: "اسحب أو انقر مرتين لتأكيد هذه الخطوة للطلب.",
            fallbackEn: "Slide or double-tap to confirm this order step."
        )
        trackView.accessibilityIdentifier = "pro.slideAction.\(actionID)"
        trackView.accessibilityLabel = actionTitle
        trackView.accessibilityHint = hint
        trackView.accessibilityValue = isSubmitting ? self.progressTitle : nil
        trackView.accessibilityTraits = canSubmit ? .button : [.button, .notEnabled]

        moreButton.accessibilityLabel = self.moreOptionsTitle
        accessibilityMoreButton.accessibilityLabel = self.moreOptionsTitle
        let moreEnabled = isControlEnabled && !isSubmitting
        moreButton.isEnabled = moreEnabled
        moreButton.alpha = moreEnabled ? 1.0 : 0.45
        accessibilityMoreButton.isEnabled = moreEnabled
        accessibilityMoreButton.alpha = moreEnabled ? 1.0 : 0.45

        applyPalette()
        updateLayoutMode()
        updateVisualProgress(animated: false)
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    @objc public func resetSlideState() {
        isSubmissionPending = false
        invalidateActiveGesture()
        updateVisualProgress(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: - Sizing & Layout

    public override var intrinsicContentSize: CGSize {
        if isAccessibilityTextMode {
            return CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
        }
        return CGSize(width: UIView.noIntrinsicMetric, height: PPProSlideMetrics.outerHeight)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            invalidateActiveGesture()
            isSubmissionPending = false
        }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyPalette()
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            invalidateActiveGesture()
            updateLayoutMode()
            invalidateIntrinsicContentSize()
        }
        setNeedsLayout()
    }

    private func updateLayoutMode() {
        let axMode = isAccessibilityTextMode
        trackView.isHidden = axMode
        moreButton.isHidden = axMode || !showsMoreOptions
        accessibilityContainer.isHidden = !axMode
        accessibilityMoreButton.isHidden = !showsMoreOptions
        accessibilityContainer.semanticContentAttribute = Language.semanticAttributeForCurrentLanguage()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()

        let bounds = outerCapsule.bounds
        let isAx = isAccessibilityTextMode
        outerCapsule.layer.cornerRadius = isAx ? 30 : (bounds.height / 2.0)

        if !isAx {
            let inset = PPProSlideMetrics.outerInset
            let innerH = max(44, bounds.height - inset * 2)
            let circleD = innerH
            let gap = PPProSlideMetrics.itemGap
            let rtl = isRTL

            let trackFrame: CGRect
            if showsMoreOptions {
                let trackW = max(120, bounds.width - inset * 2 - circleD - gap)
                if rtl {
                    moreButton.frame = CGRect(x: inset, y: inset, width: circleD, height: circleD)
                    trackFrame = CGRect(x: inset + circleD + gap, y: inset, width: trackW, height: innerH)
                } else {
                    trackFrame = CGRect(x: inset, y: inset, width: trackW, height: innerH)
                    moreButton.frame = CGRect(x: inset + trackW + gap, y: inset, width: circleD, height: circleD)
                }
                moreButton.layer.cornerRadius = circleD / 2.0
            } else {
                trackFrame = CGRect(x: inset, y: inset, width: max(120, bounds.width - inset * 2), height: innerH)
            }

            if abs(trackView.bounds.width - trackFrame.width) > 1.0, isDragging {
                invalidateActiveGesture()
            }

            trackView.frame = trackFrame
            trackView.layer.cornerRadius = innerH / 2.0

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            trackGradientLayer.frame = trackView.bounds
            trackSheenLayer.frame = trackView.bounds
            CATransaction.commit()

            layoutTrackContents()
        }

        let highContrast = UIAccessibility.isDarkerSystemColorsEnabled
        outerCapsule.layer.shadowPath = highContrast
            ? nil
            : UIBezierPath(roundedRect: bounds, cornerRadius: outerCapsule.layer.cornerRadius).cgPath
    }

    private func maxSlideDistance() -> CGFloat {
        let trackH = trackView.bounds.height
        let knobSize = max(36, trackH - PPProSlideMetrics.knobInset * 2)
        return max(0, trackView.bounds.width - knobSize - PPProSlideMetrics.knobInset * 2)
    }

    private func layoutTrackContents() {
        let trackW = trackView.bounds.width
        let trackH = trackView.bounds.height
        guard trackW > 0, trackH > 0 else { return }

        let rtl = isRTL
        let knobInset = PPProSlideMetrics.knobInset
        let knobSize = max(36, trackH - knobInset * 2)
        let maxSlide = max(0, trackW - knobSize - knobInset * 2)
        let clampedOffset = min(maxSlide, max(0, dragOffset))

        // Circular porcelain thumb
        let thumbX: CGFloat = rtl
            ? (trackW - knobInset - knobSize - clampedOffset)
            : (knobInset + clampedOffset)
        thumbView.bounds = CGRect(x: 0, y: 0, width: knobSize, height: knobSize)
        thumbView.center = CGPoint(x: thumbX + knobSize / 2.0, y: trackH / 2.0)
        thumbView.layer.cornerRadius = knobSize / 2.0
        thumbView.layer.shadowPath = UIBezierPath(ovalIn: thumbView.bounds).cgPath
        thumbGlyphView.frame = CGRect(
            x: (knobSize - 22) / 2.0,
            y: (knobSize - 22) / 2.0,
            width: 22,
            height: 22
        )

        // Sweeping progress curtain
        let curtainW = isSubmitting ? trackW : min(trackW, knobSize + knobInset * 2 + clampedOffset)
        let curtainX = rtl ? (trackW - curtainW) : 0
        progressCurtainView.frame = CGRect(x: curtainX, y: 0, width: curtainW, height: trackH)
        progressCurtainView.layer.cornerRadius = trackH / 2.0

        // Idle label centered inside unobstructed track space
        let startPadding = knobSize + knobInset * 2 + 8
        let endPadding: CGFloat = 18
        let idleLeft = rtl ? endPadding : startPadding
        let idleRight = rtl ? startPadding : endPadding
        idleLabel.frame = CGRect(
            x: idleLeft,
            y: 0,
            width: max(0, trackW - idleLeft - idleRight),
            height: trackH
        )

        // Release label centered in swept runway behind thumb
        let releaseLeft = rtl ? startPadding : endPadding
        let releaseRight = rtl ? endPadding : startPadding
        releaseLabel.frame = CGRect(
            x: releaseLeft,
            y: 0,
            width: max(0, trackW - releaseLeft - releaseRight),
            height: trackH
        )

        // Submitting indicator centered in runway
        let stackSize = submittingStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        submittingStack.frame = CGRect(
            x: (trackW - min(trackW - 24, stackSize.width)) / 2.0,
            y: (trackH - stackSize.height) / 2.0,
            width: min(trackW - 24, stackSize.width),
            height: stackSize.height
        )
    }

    private func applyPalette() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let highContrast = UIAccessibility.isDarkerSystemColorsEnabled

        outerCapsule.backgroundColor = PPProSlidePalette.outerShellFill
        outerCapsule.layer.borderColor = PPProSlidePalette.outerShellBorder.cgColor
        outerCapsule.layer.borderWidth = highContrast ? 2.0 : 0.75
        outerCapsule.layer.shadowColor = UIColor.black.cgColor
        outerCapsule.layer.shadowOpacity = highContrast ? 0.0 : (isDark ? 0.36 : 0.10)
        outerCapsule.layer.shadowRadius = 16
        outerCapsule.layer.shadowOffset = CGSize(width: 0, height: 6)

        let topColor = PPProSlidePalette.trackTopColor(for: primaryTint)
        let bottomColor = PPProSlidePalette.trackBottomColor(for: primaryTint)
        if canSubmit || isSubmitting {
            trackGradientLayer.colors = [topColor.cgColor, bottomColor.cgColor]
            idleLabel.textColor = .white
            thumbGlyphView.tintColor = bottomColor
            accessibilityPrimaryButton.backgroundColor = primaryTint
        } else {
            let disabledColor = UIColor.ppSecondarySurface.resolvedColor(with: traitCollection)
            trackGradientLayer.colors = [disabledColor.cgColor, disabledColor.cgColor]
            idleLabel.textColor = .ppTextSecondary
            thumbGlyphView.tintColor = .ppTextSecondary
            accessibilityPrimaryButton.backgroundColor = disabledColor
        }

        thumbView.backgroundColor = PPProSlidePalette.thumbFill
        thumbView.layer.shadowColor = UIColor.black.cgColor
        thumbView.layer.shadowOpacity = highContrast ? 0.0 : 0.22
        thumbView.layer.shadowRadius = isDragging ? 9 : 6
        thumbView.layer.shadowOffset = CGSize(width: 0, height: isDragging ? 4 : 2)

        moreButton.backgroundColor = PPProSlidePalette.moreCircleFill
        moreButton.tintColor = PPProSlidePalette.moreDotsTint
        moreButton.layer.borderWidth = highContrast ? 1.5 : 0
        moreButton.layer.borderColor = UIColor.ppTextPrimary.cgColor

        accessibilityMoreButton.backgroundColor = PPProSlidePalette.moreCircleFill
        accessibilityMoreButton.tintColor = PPProSlidePalette.moreDotsTint
        accessibilityMoreButton.layer.borderWidth = highContrast ? 1.5 : 0
        accessibilityMoreButton.layer.borderColor = UIColor.ppTextPrimary.cgColor

        updateThumbGlyph()
    }

    private func updateThumbGlyph() {
        let symbolName: String
        if nearCompletion {
            symbolName = "checkmark"
        } else {
            symbolName = isRTL ? "chevron.left" : "chevron.right"
        }
        let config = UIImage.SymbolConfiguration(pointSize: 19, weight: .bold)
        thumbGlyphView.image = UIImage(systemName: symbolName, withConfiguration: config)
    }

    private func updateVisualProgress(animated: Bool) {
        let maxSlide = maxSlideDistance()
        let progress: CGFloat = maxSlide > 0 ? min(1, max(0, dragOffset / maxSlide)) : 0
        let nowNear = maxSlide > 0 && progress >= PPProSlideMetrics.thresholdRatio
        let crossedThreshold = nowNear != nearCompletion
        nearCompletion = nowNear

        let submitting = isSubmitting
        thumbView.isHidden = submitting
        submittingStack.isHidden = !submitting
        if submitting {
            submittingSpinner.startAnimating()
        } else {
            submittingSpinner.stopAnimating()
        }

        let idleAlpha: CGFloat = (submitting || nowNear) ? 0.0 : max(0.0, 1.0 - progress * 1.55)
        let releaseAlpha: CGFloat = (!submitting && nowNear) ? 1.0 : 0.0
        let curtainAlpha: CGFloat = submitting ? 0.16 : (progress > 0.01 ? (0.06 + progress * 0.18) : 0.0)

        let applyChanges = {
            self.layoutTrackContents()
            self.idleLabel.alpha = idleAlpha
            self.releaseLabel.alpha = releaseAlpha
            self.progressCurtainView.backgroundColor = UIColor.white.withAlphaComponent(curtainAlpha)
            if !UIAccessibility.isReduceMotionEnabled {
                let scale: CGFloat = nowNear ? 1.06 : (self.isDragging ? 0.96 : 1.0)
                self.thumbView.transform = CGAffineTransform(scaleX: scale, y: scale)
            } else {
                self.thumbView.transform = .identity
            }
            self.thumbView.layer.shadowRadius = self.isDragging ? 9 : 6
            self.thumbView.layer.shadowOffset = CGSize(width: 0, height: self.isDragging ? 4 : 2)
        }

        if crossedThreshold {
            updateThumbGlyph()
        }

        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.28,
                delay: 0,
                usingSpringWithDamping: 0.78,
                initialSpringVelocity: 0.6,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: applyChanges,
                completion: nil
            )
        } else {
            applyChanges()
        }
    }

    // MARK: - Gesture Handling

    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGesture else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        guard canSubmit, !isAccessibilityTextMode else { return false }

        let velocity = panGesture.velocity(in: trackView)
        // Require horizontal dominance so vertical dossier scrolling never fights the slider.
        guard abs(velocity.x) >= abs(velocity.y) * 0.65 else { return false }

        let location = panGesture.location(in: trackView)
        let hitZone = thumbView.frame.insetBy(dx: -18, dy: -10)
        return hitZone.contains(location)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let maxSlide = maxSlideDistance()
        let intentKey = "\(actionID)|\(actionTitle)|\(isRTL)|\(canSubmit)"

        switch gesture.state {
        case .began:
            guard canSubmit, maxSlide > 0 else {
                gesture.isEnabled = false
                gesture.isEnabled = true
                return
            }
            isDragging = true
            dragWasInvalidated = false
            didFireThresholdHaptic = false
            dragIntentToken = intentKey
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            updateVisualProgress(animated: false)

        case .changed:
            guard isDragging, !dragWasInvalidated, canSubmit, maxSlide > 0, dragIntentToken == intentKey else {
                invalidateActiveGesture()
                return
            }
            let translation = gesture.translation(in: trackView)
            let distance = isRTL ? -translation.x : translation.x
            dragOffset = min(maxSlide, max(0, distance))

            let ratio = dragOffset / maxSlide
            if ratio >= PPProSlideMetrics.thresholdRatio && !didFireThresholdHaptic {
                didFireThresholdHaptic = true
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            } else if ratio < PPProSlideMetrics.hysteresisResetRatio && didFireThresholdHaptic {
                didFireThresholdHaptic = false
            }
            updateVisualProgress(animated: false)

        case .ended:
            let mayCommit = isDragging
                && !dragWasInvalidated
                && canSubmit
                && maxSlide > 0
                && dragIntentToken == intentKey
                && dragOffset >= maxSlide * PPProSlideMetrics.commitRatio
            isDragging = false
            didFireThresholdHaptic = false
            dragIntentToken = ""
            if mayCommit {
                commitSlide()
            }
            dragOffset = 0
            nearCompletion = false
            updateThumbGlyph()
            updateVisualProgress(animated: !UIAccessibility.isReduceMotionEnabled)
            dragWasInvalidated = false

        case .cancelled, .failed:
            invalidateActiveGesture()

        default:
            break
        }
    }

    private func commitSlide() {
        guard canSubmit else { return }
        isSubmissionPending = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let accepted = onSlideCompleteBlock?() ?? false
        if !accepted {
            isSubmissionPending = false
        }
        updateVisualProgress(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func invalidateActiveGesture() {
        if isDragging {
            dragWasInvalidated = true
        }
        isDragging = false
        didFireThresholdHaptic = false
        dragIntentToken = ""
        dragOffset = 0
        nearCompletion = false
        updateThumbGlyph()
        updateVisualProgress(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: - Actions & Lifecycle

    @objc private func accessibilityPrimaryTapped() {
        commitSlide()
    }

    @objc private func moreButtonTouchDown() {
        moreButton.backgroundColor = PPProSlidePalette.moreCirclePressedFill
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.moreButton.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        }
    }

    @objc private func moreButtonTouchUp() {
        moreButton.backgroundColor = PPProSlidePalette.moreCircleFill
        guard !UIAccessibility.isReduceMotionEnabled else {
            moreButton.transform = .identity
            return
        }
        UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.8, options: [.allowUserInteraction]) {
            self.moreButton.transform = .identity
        }
    }

    @objc private func moreButtonTapped() {
        moreButtonTouchUp()
        guard isControlEnabled, !isSubmitting else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onMoreOptionsBlock?()
    }

    @objc private func handleLifecycleInterrupt() {
        invalidateActiveGesture()
        isSubmissionPending = false
    }

    @objc private func handleAccessibilityChange() {
        applyPalette()
    }
}
