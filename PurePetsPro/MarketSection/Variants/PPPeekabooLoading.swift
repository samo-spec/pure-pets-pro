import SwiftUI
import UIKit

public enum PPPeekabooPolicy {
    public static let photoReferenceSize = CGSize(width: 300, height: 200)
    public static let compactAvatarThreshold: CGFloat = 32
    public static let minimumSpinnerSide: CGFloat = 44
    public static let largeSpinnerSide: CGFloat = 100
    public static let minimumAnimatedButterflyScale: CGFloat = 0.35

    public static func avatarInitial(for name: String?) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return String(trimmed.prefix(1).uppercased().prefix(1))
    }

    public static func isCompactAvatar(side: CGFloat) -> Bool {
        side < compactAvatarThreshold
    }

    public static func showsSpinner(for size: CGSize) -> Bool {
        min(size.width, size.height) >= minimumSpinnerSide
    }

    public static func spinnerPadding(for size: CGSize) -> CGFloat {
        min(size.width, size.height) >= largeSpinnerSide ? 10 : 2
    }

    public static func photoScale(for size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 0 }
        return min(size.width / photoReferenceSize.width, size.height / photoReferenceSize.height)
    }

    public static func animatesButterfly(scale: CGFloat, reduceMotion: Bool, isActive: Bool) -> Bool {
        !reduceMotion && isActive && scale >= minimumAnimatedButterflyScale
    }
}

@MainActor
private func ppPeekabooLoadingLabel() -> String {
    let localized: String? = Language.get("Loading", alter: "Loading")
    let trimmed = localized?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? "Loading" : trimmed
}

/// Temporary artwork only. The caller owns the image request, mask, and terminal states.
public struct PPPeekabooMedia: View {
    public enum Kind: Equatable, Sendable { case photo, sticker }
    public let kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }

    public var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: kind == .photo ? .topTrailing : .bottomTrailing) {
                Group {
                    switch kind {
                    case .photo:
                        photo(size: size)
                    case .sticker:
                        Image(decorative: "PPPeekabooSticker").resizable().scaledToFit()
                    }
                }
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)

                // Keep the loading cue away from the faces, inside the existing bubble.
                if PPPeekabooPolicy.showsSpinner(for: size) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(kind == .photo ? Color("PPPeekabooInitial") : .secondary)
                        .accessibilityLabel(Text(ppPeekabooLoadingLabel()))
                        .padding(PPPeekabooPolicy.spinnerPadding(for: size))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func photo(size: CGSize) -> some View {
        // The approved drawing is 300 × 200. Extend the sky and sill for other ratios.
        let scale = PPPeekabooPolicy.photoScale(for: size)
        return ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color("PPPeekabooSky"), Color("PPPeekabooSun")],
                           startPoint: UnitPoint(x: 0.32, y: 0), endPoint: UnitPoint(x: 0.68, y: 1))
            Color("PPPeekabooSill").frame(height: 11.4 * scale)
            ZStack {
                Image(decorative: "PPPeekabooPhoto").resizable()
                PPPeekabooButterfly(scale: scale)
                    .position(x: 197 * scale, y: 37 * scale)
            }
            .frame(width: 300 * scale, height: 200 * scale)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct PPPeekabooButterfly: View {
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var lifted = false

    var body: some View {
        let butterfly = Image(decorative: "PPPeekabooButterfly")
            .resizable().frame(width: 40 * scale, height: 32 * scale)
        if !PPPeekabooPolicy.animatesButterfly(scale: scale, reduceMotion: reduceMotion, isActive: scenePhase == .active) {
            butterfly
        } else {
            butterfly
                .rotationEffect(.degrees(lifted ? -10 : 0))
                .offset(x: lifted ? 11 * scale : 0, y: lifted ? -7 * scale : 0)
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                        lifted = true
                    }
                }
                .onDisappear { lifted = false }
        }
    }
}

public struct PPPeekabooPet: View {
    public init() {}

    public var body: some View {
        Image(decorative: "PPPeekabooPet")
            .resizable().scaledToFit()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Both the UIKit and SwiftUI avatars use the same initial and illustration.
@objc(PPPeekabooAvatarView)
public final class PPPeekabooAvatarView: UIView {
    private let kitten = UIImageView(image: UIImage(named: "PPPeekabooUser"))
    private let initial = UILabel()

    @objc(initWithName:)
    public init(name: String?) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        backgroundColor = UIColor(named: "PPPeekabooAvatarBase")
        kitten.contentMode = .scaleAspectFill
        addSubview(kitten)
        initial.textColor = UIColor(named: "PPPeekabooInitial")
        initial.textAlignment = .center
        initial.adjustsFontSizeToFitWidth = true
        initial.minimumScaleFactor = 0.5
        addSubview(initial)
        setName(name)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc(setName:)
    public func setName(_ name: String?) {
        initial.text = PPPeekabooPolicy.avatarInitial(for: name)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        guard side > 0 else { return }
        let compact = PPPeekabooPolicy.isCompactAvatar(side: side)
        kitten.isHidden = compact
        kitten.frame = bounds
        let fontSize = side * (compact ? 0.83 : 0.54)
        initial.font = UIFont(name: "Beiruti-Bold", size: fontSize) ?? .boldSystemFont(ofSize: fontSize)
        initial.bounds.size = CGSize(width: side * (compact ? 0.92 : 0.56), height: side)
        initial.center = CGPoint(x: side * (compact ? 0.50 : 0.39), y: side * (compact ? 0.47 : 0.35))
    }
}

public struct PPPeekabooAvatar: UIViewRepresentable {
    public let name: String

    public init(name: String) {
        self.name = name
    }

    public func makeUIView(context: Context) -> PPPeekabooAvatarView {
        PPPeekabooAvatarView(name: name)
    }

    public func updateUIView(_ view: PPPeekabooAvatarView, context: Context) {
        view.setName(name)
    }
}

/// UIKit photo loading artwork matching ``PPPeekabooMedia(kind: .photo)`` for Objective-C surfaces.
@objc(PPPeekabooPhotoLoadingView)
public final class PPPeekabooPhotoLoadingView: UIView {
    private let skyLayer = CAGradientLayer()
    private let sillView = UIView()
    private let stageView = UIView()
    private let photoView = UIImageView(image: UIImage(named: "PPPeekabooPhoto"))
    private let butterflyView = UIImageView(image: UIImage(named: "PPPeekabooButterfly"))
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var animatedScale: CGFloat = 0

    @objc
    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        semanticContentAttribute = .forceLeftToRight

        skyLayer.startPoint = CGPoint(x: 0.32, y: 0)
        skyLayer.endPoint = CGPoint(x: 0.68, y: 1)
        layer.addSublayer(skyLayer)

        sillView.backgroundColor = UIColor(named: "PPPeekabooSill")
        addSubview(sillView)

        stageView.semanticContentAttribute = .forceLeftToRight
        stageView.clipsToBounds = false
        addSubview(stageView)

        photoView.contentMode = .scaleToFill
        stageView.addSubview(photoView)

        butterflyView.contentMode = .scaleToFill
        stageView.addSubview(butterflyView)

        spinner.hidesWhenStopped = true
        spinner.color = UIColor(named: "PPPeekabooInitial")
        spinner.accessibilityLabel = ppPeekabooLoadingLabel()
        addSubview(spinner)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshAnimationState),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshAnimationState),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshAnimationState),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil
        )
        updateGradientColors()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshAnimationState()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        skyLayer.frame = bounds
        updateGradientColors()
        CATransaction.commit()

        let scale = PPPeekabooPolicy.photoScale(for: size)
        let sillHeight = 11.4 * scale
        sillView.frame = CGRect(x: 0, y: size.height - sillHeight, width: size.width, height: sillHeight)

        let stageWidth = 300 * scale
        let stageHeight = 200 * scale
        stageView.frame = CGRect(
            x: (size.width - stageWidth) * 0.5,
            y: size.height - stageHeight,
            width: stageWidth,
            height: stageHeight
        )
        photoView.frame = stageView.bounds
        butterflyView.bounds = CGRect(x: 0, y: 0, width: 40 * scale, height: 32 * scale)
        butterflyView.center = CGPoint(x: 197 * scale, y: 37 * scale)

        if PPPeekabooPolicy.showsSpinner(for: size) {
            let inset = PPPeekabooPolicy.spinnerPadding(for: size)
            let spinnerSize = CGSize(width: 20, height: 20)
            let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
            let x = isRTL ? inset : (size.width - spinnerSize.width - inset)
            spinner.frame = CGRect(x: x, y: inset, width: spinnerSize.width, height: spinnerSize.height)
            spinner.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
            if window != nil && !spinner.isAnimating { spinner.startAnimating() }
        } else {
            spinner.stopAnimating()
        }

        if abs(animatedScale - scale) > 0.01 {
            animatedScale = scale
            refreshAnimationState()
        }
    }

    private func updateGradientColors() {
        let sky = (UIColor(named: "PPPeekabooSky") ?? .secondarySystemBackground)
            .resolvedColor(with: traitCollection).cgColor
        let sun = (UIColor(named: "PPPeekabooSun") ?? .secondarySystemBackground)
            .resolvedColor(with: traitCollection).cgColor
        skyLayer.colors = [sky, sun]
    }

    @objc private func refreshAnimationState() {
        butterflyView.layer.removeAnimation(forKey: "pp_peekaboo_flutter")
        guard window != nil else {
            spinner.stopAnimating()
            return
        }
        if PPPeekabooPolicy.showsSpinner(for: bounds.size) && !spinner.isAnimating {
            spinner.startAnimating()
        }
        let isActive = UIApplication.shared.applicationState == .active
        let scale = PPPeekabooPolicy.photoScale(for: bounds.size)
        guard PPPeekabooPolicy.animatesButterfly(
            scale: scale,
            reduceMotion: UIAccessibility.isReduceMotionEnabled,
            isActive: isActive
        ) else { return }

        let group = CAAnimationGroup()
        group.duration = 1.6
        group.autoreverses = true
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        let translateX = CABasicAnimation(keyPath: "transform.translation.x")
        translateX.fromValue = 0
        translateX.toValue = 11 * scale

        let translateY = CABasicAnimation(keyPath: "transform.translation.y")
        translateY.fromValue = 0
        translateY.toValue = -7 * scale

        let rotate = CABasicAnimation(keyPath: "transform.rotation.z")
        rotate.fromValue = 0
        rotate.toValue = -10.0 * .pi / 180.0

        group.animations = [translateX, translateY, rotate]
        butterflyView.layer.add(group, forKey: "pp_peekaboo_flutter")
    }
}

/// UIKit pet portrait loading artwork matching ``PPPeekabooPet`` for Objective-C surfaces.
@objc(PPPeekabooPetLoadingView)
public final class PPPeekabooPetLoadingView: UIView {
    private let petView = UIImageView(image: UIImage(named: "PPPeekabooPet"))

    @objc
    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        petView.contentMode = .scaleAspectFill
        addSubview(petView)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        petView.frame = bounds
    }
}

/// UIKit sticker loading artwork matching ``PPPeekabooMedia(kind: .sticker)`` for Objective-C surfaces.
@objc(PPPeekabooStickerLoadingView)
public final class PPPeekabooStickerLoadingView: UIView {
    private let stickerView = UIImageView(image: UIImage(named: "PPPeekabooSticker"))
    private let spinner = UIActivityIndicatorView(style: .medium)

    @objc
    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        stickerView.contentMode = .scaleAspectFit
        addSubview(stickerView)
        spinner.hidesWhenStopped = true
        spinner.color = .secondaryLabel
        spinner.accessibilityLabel = ppPeekabooLoadingLabel()
        addSubview(spinner)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            spinner.stopAnimating()
        } else if PPPeekabooPolicy.showsSpinner(for: bounds.size) {
            spinner.startAnimating()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        stickerView.frame = bounds
        let size = bounds.size
        if PPPeekabooPolicy.showsSpinner(for: size) {
            let inset = PPPeekabooPolicy.spinnerPadding(for: size)
            let spinnerSize = CGSize(width: 20, height: 20)
            let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
            let x = isRTL ? inset : (size.width - spinnerSize.width - inset)
            spinner.frame = CGRect(x: x, y: size.height - spinnerSize.height - inset,
                                   width: spinnerSize.width, height: spinnerSize.height)
            spinner.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
            if window != nil && !spinner.isAnimating { spinner.startAnimating() }
        } else {
            spinner.stopAnimating()
        }
    }
}

/// Lightweight UIKit helper for attaching/removing temporary Peekaboo overlays during network loads.
@objc(PPPeekabooOverlay)
@MainActor
public final class PPPeekabooOverlay: NSObject {
    private static let overlayTag = 749182

    @objc(showPhotoOn:)
    public static func showPhoto(on container: UIView) {
        attach(PPPeekabooPhotoLoadingView(frame: container.bounds), to: container)
    }

    @objc(showStickerOn:)
    public static func showSticker(on container: UIView) {
        attach(PPPeekabooStickerLoadingView(frame: container.bounds), to: container)
    }

    @objc(showPetOn:)
    public static func showPet(on container: UIView) {
        attach(PPPeekabooPetLoadingView(frame: container.bounds), to: container)
    }

    @objc(showAvatarWithName:on:)
    public static func showAvatar(name: String?, on container: UIView) {
        let view = PPPeekabooAvatarView(name: name)
        view.frame = container.bounds
        attach(view, to: container)
    }

    @objc(hideFrom:)
    public static func hide(from container: UIView) {
        container.viewWithTag(overlayTag)?.removeFromSuperview()
    }

    private static func attach(_ overlay: UIView, to container: UIView) {
        hide(from: container)
        overlay.tag = overlayTag
        overlay.frame = container.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(overlay)
    }
}
