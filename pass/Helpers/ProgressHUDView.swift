//
//  ProgressHUDView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import UIKit

/// Full-screen overlay with a centred panel holding an indicator and a status text.
final class ProgressHUDView: UIView {
    enum Indicator: Equatable {
        case activity
        case progress(Float)
        case success
        case error
    }

    private static let minimumPanelSize = CGSize(width: 150, height: 100)
    private static let maximumLabelSize = CGSize(width: 200, height: 300)
    private static let padding: CGFloat = 12
    private static let imageSize: CGFloat = 28
    private static let ringSize: CGFloat = 48

    let panel = UIVisualEffectView()
    /// `nil` follows the system appearance and lets touches through.
    var appearance: ProgressAppearance?

    var status: String {
        label.text ?? ""
    }

    private let dimmingView = UIView()
    private let activityIndicator = UIActivityIndicatorView(style: .large)
    private let ring = ProgressRingView()
    private let imageView = UIImageView()
    private let label = UILabel()
    private lazy var stack = UIStackView(arrangedSubviews: [activityIndicator, ring, imageView, label])

    init() {
        super.init(frame: .zero)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        accessibilityIdentifier = "ProgressHUD"
        setUpViews()
        setUpConstraints()
        setContentVisible(false)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(indicator: Indicator, status: String) {
        label.text = status
        label.isHidden = status.isEmpty

        for view in [activityIndicator, ring, imageView] {
            view.isHidden = true
        }
        activityIndicator.stopAnimating()
        switch indicator {
        case .activity:
            activityIndicator.isHidden = false
            activityIndicator.startAnimating()
        case let .progress(progress):
            ring.isHidden = false
            ring.progress = progress
        case .success:
            imageView.isHidden = false
            imageView.image = UIImage(systemName: "checkmark")
        case .error:
            imageView.isHidden = false
            imageView.image = UIImage(systemName: "xmark")
        }

        updateColors()
        updateInteraction()
    }

    /// Fades the content rather than the panel, because a translucent `UIVisualEffectView` loses its blur.
    func setContentVisible(_ isVisible: Bool) {
        dimmingView.alpha = isVisible ? 1 : 0
        stack.alpha = isVisible ? 1 : 0
        panel.effect = isVisible ? UIBlurEffect(style: usesDarkStyle ? .systemMaterialDark : .systemMaterial) : nil
        panel.backgroundColor = isVisible ? (usesDarkStyle ? UIColor.black : .white).withAlphaComponent(0.6) : .clear
    }

    private var usesDarkStyle: Bool {
        switch appearance {
        case .light:
            false
        case .dark:
            true
        case nil:
            traitCollection.userInterfaceStyle == .dark
        }
    }

    private func updateColors() {
        let color: UIColor = usesDarkStyle ? .white : .black
        label.textColor = color
        activityIndicator.color = color
        ring.color = color
        imageView.tintColor = color
        dimmingView.backgroundColor = appearance == nil ? .clear : .black.withAlphaComponent(0.4)
    }

    private func updateInteraction() {
        let isBlocking = appearance != nil
        isUserInteractionEnabled = isBlocking
        accessibilityViewIsModal = isBlocking

        // When blocking, VoiceOver reads the status wherever the user touches.
        dimmingView.isAccessibilityElement = isBlocking
        panel.isAccessibilityElement = !isBlocking
        for view in [dimmingView, panel] {
            view.accessibilityLabel = status.components(separatedBy: .newlines).joined(separator: " ")
        }
    }

    private func setUpViews() {
        dimmingView.frame = bounds
        dimmingView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(dimmingView)

        panel.layer.cornerRadius = 14
        panel.layer.masksToBounds = true
        addSubview(panel)

        imageView.contentMode = .scaleAspectFit
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.numberOfLines = 0
        label.preferredMaxLayoutWidth = Self.maximumLabelSize.width

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        panel.contentView.addSubview(stack)
    }

    private func setUpConstraints() {
        for view in [panel, stack, activityIndicator, ring, imageView, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        keyboardLayoutGuide.usesBottomSafeArea = false

        let content = panel.contentView
        let fittingWidth = panel.widthAnchor.constraint(equalToConstant: Self.minimumPanelSize.width)
        let fittingHeight = panel.heightAnchor.constraint(equalToConstant: Self.minimumPanelSize.height)
        for constraint in [fittingWidth, fittingHeight] {
            constraint.priority = .defaultLow
        }
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: centerXAnchor),
            // Slightly above the middle of the area that the keyboard leaves free.
            NSLayoutConstraint(
                item: panel,
                attribute: .centerY,
                relatedBy: .equal,
                toItem: keyboardLayoutGuide,
                attribute: .top,
                multiplier: 0.45,
                constant: 0
            ),
            panel.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumPanelSize.width),
            panel.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumPanelSize.height),
            fittingWidth,
            fittingHeight,

            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: Self.padding),
            stack.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: Self.padding),

            activityIndicator.widthAnchor.constraint(equalToConstant: Self.ringSize),
            activityIndicator.heightAnchor.constraint(equalToConstant: Self.ringSize),
            ring.widthAnchor.constraint(equalToConstant: Self.ringSize),
            ring.heightAnchor.constraint(equalToConstant: Self.ringSize),
            imageView.widthAnchor.constraint(equalToConstant: Self.imageSize),
            imageView.heightAnchor.constraint(equalToConstant: Self.imageSize),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumLabelSize.width),
            label.heightAnchor.constraint(lessThanOrEqualToConstant: Self.maximumLabelSize.height),
        ])
    }
}

private final class ProgressRingView: UIView {
    private static let lineWidth: CGFloat = 2
    private static let inset: CGFloat = 6

    var progress: Float = 0 {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.strokeEnd = CGFloat(progress)
            CATransaction.commit()
        }
    }

    var color: UIColor = .black {
        didSet {
            track.strokeColor = color.withAlphaComponent(0.1).cgColor
            fill.strokeColor = color.cgColor
        }
    }

    private let track = CAShapeLayer()
    private let fill = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        for ringLayer in [track, fill] {
            ringLayer.fillColor = nil
            ringLayer.lineWidth = Self.lineWidth
            ringLayer.lineCap = .round
            layer.addSublayer(ringLayer)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(
            arcCenter: CGPoint(x: bounds.midX, y: bounds.midY),
            radius: bounds.width / 2 - Self.inset,
            startAngle: -.pi / 2,
            endAngle: .pi * 3 / 2,
            clockwise: true
        )
        track.path = path.cgPath
        fill.path = path.cgPath
    }
}
