import SwiftUI
import UIKit

/// Wrapper for the private `_UILiquidLensView` class that UIKit uses for the
/// lifted Liquid Glass knob on an iOS 26 slider. Referenced from Aidoku's
/// `LiquidLensView` (`Features/Reader/Toolbar/LiquidLensView.swift`).
@available(iOS 26.0, *)
final class LiquidLensView: UIView {
    private let lensView: UIView
    private let usesPrivateLens: Bool

    var restingBackgroundColor: UIColor = .clear {
        didSet {
            guard restingBackgroundColor != oldValue else { return }
            applyRestingColor()
        }
    }

    override init(frame: CGRect) {
        let cls = NSClassFromString("_UILiquidLensView") as AnyObject as? NSObjectProtocol
        var instance: UIView?
        if let cls {
            let alloc = cls.perform(NSSelectorFromString("alloc")).takeUnretainedValue()
            instance = alloc
                .perform(NSSelectorFromString("initWithFrame:"), with: NSValue(cgRect: .zero))
                .takeUnretainedValue() as? UIView
        }
        let liftedSelector = NSSelectorFromString("setLifted:animated:alongsideAnimations:completion:")
        self.lensView = instance ?? UIView()
        self.usesPrivateLens = instance?.responds(to: liftedSelector) ?? false
        super.init(frame: frame)

        backgroundColor = .clear
        clipsToBounds = false
        lensView.isUserInteractionEnabled = false
        lensView.frame = bounds
        lensView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(lensView)
        if !usesPrivateLens {
            lensView.clipsToBounds = true
            lensView.layer.cornerCurve = .continuous
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !usesPrivateLens {
            lensView.layer.cornerRadius = bounds.height / 2
        }
    }

    private func applyRestingColor() {
        guard usesPrivateLens else {
            lensView.backgroundColor = restingBackgroundColor
            return
        }
        let colorSelector = NSSelectorFromString("setRestingBackgroundColor:")
        if lensView.responds(to: colorSelector) {
            lensView.perform(colorSelector, with: restingBackgroundColor)
        }
        let updateSelector = NSSelectorFromString("updateRestingBackgroundView")
        if lensView.responds(to: updateSelector) {
            lensView.perform(updateSelector)
        }
    }

    func setLifted(_ lifted: Bool, animated: Bool) {
        if usesPrivateLens {
            let selector = NSSelectorFromString("setLifted:animated:alongsideAnimations:completion:")
            guard let method = lensView.method(for: selector) else { return }
            typealias SetLifted = @convention(c) (AnyObject, Selector, Bool, Bool, UnsafeRawPointer?, UnsafeRawPointer?) -> Void
            let function = unsafeBitCast(method, to: SetLifted.self)
            function(lensView, selector, lifted, animated, nil, nil)
        } else {
            UIView.animate(
                withDuration: animated ? 0.24 : 0,
                delay: 0,
                usingSpringWithDamping: 0.72,
                initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.lensView.transform = lifted
                    ? CGAffineTransform(scaleX: 1.06, y: 1.16)
                    : .identity
            }
        }
    }
}

final class LiquidLensPillHostView: UIView {
    private let pillContainer = UIView()
    private let lensView: UIView
    private var applyRestingColor: (UIColor) -> Void = { _ in }
    private var applyLift: (Bool) -> Void = { _ in }
    private var appliedColor: UIColor?
    private var lifted = false

    override init(frame: CGRect) {
        if #available(iOS 26.0, *) {
            let lens = LiquidLensView(frame: .zero)
            self.lensView = lens
            self.applyRestingColor = { [weak lens] color in
                lens?.restingBackgroundColor = color
            }
            self.applyLift = { [weak lens] value in
                lens?.setLifted(value, animated: true)
            }
        } else {
            let fallback = UIView()
            fallback.clipsToBounds = true
            self.lensView = fallback
            self.applyRestingColor = { [weak fallback] color in
                fallback?.backgroundColor = color
            }
            self.applyLift = { [weak fallback] value in
                fallback?.transform = value
                    ? CGAffineTransform(scaleX: 1.05, y: 1.16)
                    : .identity
            }
        }

        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false

        pillContainer.backgroundColor = .clear
        pillContainer.clipsToBounds = false
        pillContainer.isUserInteractionEnabled = false
        pillContainer.layer.shadowColor = UIColor.black.cgColor
        pillContainer.layer.shadowRadius = 2
        pillContainer.layer.shadowOffset = CGSize(width: 0, height: 1)
        pillContainer.layer.shadowOpacity = 0.10
        addSubview(pillContainer)

        lensView.isUserInteractionEnabled = false
        pillContainer.addSubview(lensView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(restingColor: UIColor) {
        guard appliedColor != restingColor else { return }
        appliedColor = restingColor
        applyRestingColor(restingColor)
    }

    func setLifted(_ value: Bool) {
        guard value != lifted else { return }
        lifted = value
        UIView.animate(
            withDuration: 0.22,
            delay: 0,
            options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            self.pillContainer.transform = value
                ? CGAffineTransform(scaleX: 1.035, y: 1.09)
                : .identity
            self.applyLift(value)
        }
    }

    func movePill(to frame: CGRect, animated: Bool) {
        guard frame.width > 0, frame.height > 0 else { return }
        let cornerRadius = frame.height / 2
        pillContainer.layer.shadowPath = UIBezierPath(
            roundedRect: CGRect(origin: .zero, size: frame.size),
            cornerRadius: cornerRadius
        ).cgPath
        if #available(iOS 26.0, *) {
            // `_UILiquidLensView` draws its own capsule shape.
        } else {
            lensView.layer.cornerRadius = cornerRadius
        }

        let changes = {
            self.pillContainer.bounds = CGRect(origin: .zero, size: frame.size)
            self.pillContainer.center = CGPoint(x: frame.midX, y: frame.midY)
            self.lensView.frame = CGRect(origin: .zero, size: frame.size)
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.38,
                delay: 0,
                usingSpringWithDamping: 0.82,
                initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction],
                animations: changes
            )
        } else {
            UIView.performWithoutAnimation(changes)
        }
    }
}

/// The selected pill itself, backed by the iOS 26 Liquid Lens so pressing and
/// dragging it gets the real glass-lift animation instead of a static capsule.
struct LiquidLensPill: UIViewRepresentable {
    let centerX: CGFloat
    let pillWidth: CGFloat
    let pillHeight: CGFloat
    let animateMovement: Bool
    let lifted: Bool
    let restingColor: UIColor

    func makeUIView(context: Context) -> LiquidLensPillHostView {
        LiquidLensPillHostView(frame: .zero)
    }

    func updateUIView(_ uiView: LiquidLensPillHostView, context: Context) {
        uiView.apply(restingColor: restingColor)
        uiView.setLifted(lifted)
        uiView.movePill(
            to: CGRect(
                x: centerX - pillWidth / 2,
                y: 0,
                width: pillWidth,
                height: pillHeight
            ),
            animated: animateMovement
        )
    }
}