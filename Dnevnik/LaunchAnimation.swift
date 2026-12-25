import CoreHaptics
import UIKit

// MARK: - Haptics

/// Тактильные отклики приложения: сборка логотипа на запуске и открытие
/// мини-окошка. На iPhone используется CoreHaptics (мягкие короткие паттерны),
/// на устройствах без Taptic Engine — обычные UIFeedbackGenerator'ы.
enum Haptics {

    private static var engine: CHHapticEngine?

    /// Прогревает движок и генераторы, чтобы первый отклик не запаздывал.
    static func prepare() {
        _ = ensureEngine()
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.prepare()
    }

    /// Мини-окошко (модалка на сайте или нативный попап входа): мягкий «тук-тук».
    static func popupOpen() {
        play(events: [
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.52),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.38),
            ], relativeTime: 0),
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.26),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.24),
            ], relativeTime: 0.07),
        ]) {
            impact(.soft, intensity: 0.72)
        }
    }

    /// Универсальный отклик для JS-моста.
    static func trigger(_ kind: String) {
        switch kind {
        case "popup", "modal", "sheet":
            popupOpen()
        case "success":
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case "warning":
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case "selection":
            UISelectionFeedbackGenerator().selectionChanged()
        case "medium":
            impact(.medium, intensity: 0.8)
        case "heavy":
            impact(.heavy, intensity: 0.8)
        default:
            impact(.light, intensity: 0.7)
        }
    }

    /// Сборка логотипа: тихие «щелчки» в момент приземления деталей и мягкое
    /// завершение, когда весь логотип встал на место.
    static func launchAssembly(landingTimes: [TimeInterval]) {
        let settleTime: TimeInterval = 0.75
        let echoTime: TimeInterval = 0.86
        var events: [CHHapticEvent] = []
        for (index, time) in landingTimes.enumerated() {
            let intensity = index == 0 ? Float(0.46) : Float(0.28 + 0.05 * Double(index - 1))
            let sharpness = index == 0 ? Float(0.30) : Float(0.40)
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ], relativeTime: time))
        }
        // Мягкое «дыхание» после сборки.
        events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.18),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.12),
        ], relativeTime: settleTime, duration: 0.30))
        events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.46),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.20),
        ], relativeTime: settleTime + 0.02))
        events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.24),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.16),
        ], relativeTime: echoTime))

        play(events: events) {
            let soft = UIImpactFeedbackGenerator(style: .soft)
            soft.prepare()
            for (index, time) in landingTimes.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + time) {
                    soft.impactOccurred(intensity: index == 0 ? 0.55 : 0.38)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + settleTime + 0.02) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.45)
            }
        }
    }

    /// Упрощённый отклик, когда анимация отключена (Reduce Motion).
    static func launchReduced() {
        play(events: [
            CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.16),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.12),
            ], relativeTime: 0.02, duration: 0.24),
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.42),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22),
            ], relativeTime: 0.10),
        ]) {
            impact(.soft, intensity: 0.6)
        }
    }

    // MARK: Private

    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred(intensity: intensity)
    }

    private static func ensureEngine() -> CHHapticEngine? {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
        if let engine = engine { return engine }
        do {
            let newEngine = try CHHapticEngine()
            newEngine.playsHapticsOnly = true
            newEngine.isAutoShutdownEnabled = true
            newEngine.stoppedHandler = { _ in
                DispatchQueue.main.async { Haptics.engine = nil }
            }
            newEngine.resetHandler = {
                DispatchQueue.main.async { try? Haptics.engine?.start() }
            }
            try newEngine.start()
            engine = newEngine
            return newEngine
        } catch {
            return nil
        }
    }

    private static func play(events: [CHHapticEvent], fallback: () -> Void) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            fallback()
            return
        }
        guard let pattern = try? CHHapticPattern(events: events, parameters: []) else {
            fallback()
            return
        }
        for attempt in 0..<2 {
            guard let engine = ensureEngine() else {
                fallback()
                return
            }
            do {
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
                return
            } catch {
                Haptics.engine = nil
                if attempt == 1 { fallback() }
            }
        }
    }
}

// MARK: - Launch animation

/// Экран запуска поверх окна: шесть деталей логотипа (синяя «D» и пять
/// разноцветных пальцев) слетаются из сторон, собираются в ладонь и мягко
/// «дышат» под тактильные щелчки. Длится около 1,4 с и сама убирается.
final class LaunchAnimationView: UIView {

    private struct PieceSpec {
        let imageName: String
        let frame: CGRect
        let delay: TimeInterval
        let duration: TimeInterval
        let offset: CGVector
        let angle: CGFloat
        let scale: CGFloat
        let landingTime: TimeInterval
    }

    private static let canvas: CGFloat = 1024

    // Координаты деталей — в долях от квадрата 1024×1024 исходного логотипа.
    private static let specs: [PieceSpec] = [
        PieceSpec(imageName: "LaunchPieceBlue", frame: CGRect(x: 0.271484, y: 0.418945, width: 0.475586, height: 0.510742),
                  delay: 0.02, duration: 0.52, offset: CGVector(dx: 0, dy: 210), angle: -0.32, scale: 0.55, landingTime: 0.31),
        PieceSpec(imageName: "LaunchPieceOrange", frame: CGRect(x: 0.291016, y: 0.084961, width: 0.145508, height: 0.336914),
                  delay: 0.13, duration: 0.50, offset: CGVector(dx: -300, dy: -520), angle: -0.85, scale: 0.32, landingTime: 0.44),
        PieceSpec(imageName: "LaunchPieceYellow", frame: CGRect(x: 0.450195, y: 0.03418, width: 0.151367, height: 0.383789),
                  delay: 0.175, duration: 0.50, offset: CGVector(dx: 70, dy: -580), angle: 0.55, scale: 0.32, landingTime: 0.485),
        PieceSpec(imageName: "LaunchPieceGreen", frame: CGRect(x: 0.574219, y: 0.117188, width: 0.19043, height: 0.351562),
                  delay: 0.22, duration: 0.50, offset: CGVector(dx: 380, dy: -450), angle: 0.90, scale: 0.32, landingTime: 0.53),
        PieceSpec(imageName: "LaunchPieceCyan", frame: CGRect(x: 0.688477, y: 0.293945, width: 0.186523, height: 0.262695),
                  delay: 0.265, duration: 0.50, offset: CGVector(dx: 560, dy: -150), angle: 0.85, scale: 0.32, landingTime: 0.575),
        PieceSpec(imageName: "LaunchPiecePurple", frame: CGRect(x: 0.097656, y: 0.522461, width: 0.182617, height: 0.279297),
                  delay: 0.31, duration: 0.50, offset: CGVector(dx: -520, dy: 260), angle: -0.90, scale: 0.32, landingTime: 0.62),
    ]

    private static let background = UIColor { traits in
        traits.userInterfaceStyle == .dark ? SitePolicy.darkBackground : SitePolicy.lightBackground
    }

    private let glowView = UIView()
    private let glowLayer = CAGradientLayer()
    private let stage = UIView()
    private var pieceViews: [UIImageView] = []
    private var baseStageTransform: CGAffineTransform = .identity
    private var hasStarted = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    /// Показывает анимацию поверх окна и запускает её на следующем тике
    /// run loop, чтобы первый кадр (цвет системного Launch Screen) успел смениться.
    static func present(in window: UIWindow) {
        let overlay = LaunchAnimationView(frame: window.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(overlay)
        DispatchQueue.main.async {
            overlay.play()
        }
    }

    private func setUp() {
        backgroundColor = Self.background
        clipsToBounds = true

        glowView.isUserInteractionEnabled = false
        glowView.alpha = 0
        glowLayer.type = .radial
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        glowView.layer.addSublayer(glowLayer)
        addSubview(glowView)

        stage.isUserInteractionEnabled = false
        stage.bounds = CGRect(x: 0, y: 0, width: Self.canvas, height: Self.canvas)
        addSubview(stage)

        pieceViews = Self.specs.map { spec in
            let imageView = UIImageView(image: UIImage(named: spec.imageName))
            imageView.contentMode = .scaleToFill
            imageView.frame = CGRect(
                x: spec.frame.minX * Self.canvas,
                y: spec.frame.minY * Self.canvas,
                width: spec.frame.width * Self.canvas,
                height: spec.frame.height * Self.canvas
            )
            imageView.alpha = 0
            stage.addSubview(imageView)
            return imageView
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let side = min(max(min(bounds.width, bounds.height) * 0.56, 180), 300)
        let scale = side / Self.canvas
        let center = CGPoint(x: bounds.midX, y: bounds.midY - side * 0.04)
        stage.center = center
        let glowSide = side * 2.3
        glowView.bounds = CGRect(x: 0, y: 0, width: glowSide, height: glowSide)
        glowView.center = center
        glowLayer.frame = glowView.bounds
        glowLayer.cornerRadius = glowSide / 2
        updateGlowColors()
        if !hasStarted {
            baseStageTransform = CGAffineTransform(scaleX: scale, y: scale)
            stage.transform = baseStageTransform
        }
    }

    private func updateGlowColors() {
        let style = window?.traitCollection.userInterfaceStyle ?? traitCollection.userInterfaceStyle
        let isDark = style == .dark
        let inner = SitePolicy.accentColor.withAlphaComponent(isDark ? 0.40 : 0.22)
        let outer = SitePolicy.accentColor.withAlphaComponent(0)
        glowLayer.colors = [inner.cgColor, outer.cgColor]
    }

    private func startTransform(for spec: PieceSpec) -> CGAffineTransform {
        var transform = CGAffineTransform(translationX: spec.offset.dx, y: spec.offset.dy)
        transform = transform.rotated(by: spec.angle)
        transform = transform.scaledBy(x: spec.scale, y: spec.scale)
        return transform
    }

    func play() {
        guard !hasStarted, superview != nil else { return }
        hasStarted = true
        layoutIfNeeded()

        if UIAccessibility.isReduceMotionEnabled {
            for view in pieceViews {
                view.alpha = 1
                view.transform = .identity
            }
            stage.alpha = 0
            glowView.alpha = 0
            Haptics.launchReduced()
            UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.stage.alpha = 1
                self.glowView.alpha = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self] in
                self?.finish()
            }
            return
        }

        let specs = Self.specs
        for (index, view) in pieceViews.enumerated() {
            view.transform = startTransform(for: specs[index])
            view.alpha = 0
        }
        glowView.alpha = 0
        glowView.transform = CGAffineTransform(scaleX: 0.72, y: 0.72)
        stage.transform = baseStageTransform

        Haptics.launchAssembly(landingTimes: specs.map { $0.landingTime })

        UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.glowView.alpha = 1
            self.glowView.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
        }

        for (index, view) in pieceViews.enumerated() {
            let spec = specs[index]
            UIView.animate(withDuration: 0.14, delay: spec.delay, options: [.curveEaseOut, .allowUserInteraction]) {
                view.alpha = 1
            }
            UIView.animate(
                withDuration: spec.duration,
                delay: spec.delay,
                usingSpringWithDamping: 0.68,
                initialSpringVelocity: 0.55,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                view.transform = .identity
            }
        }

        // Лёгкий «вдох» всего логотипа, когда все детали встали на место.
        UIView.animate(withDuration: 0.32, delay: 0.73, options: [.curveEaseOut, .allowUserInteraction]) {
            self.stage.transform = self.baseStageTransform.scaledBy(x: 1.035, y: 1.035)
            self.glowView.transform = CGAffineTransform(scaleX: 1.18, y: 1.18)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.08) { [weak self] in
            self?.finish()
        }
    }

    private func finish() {
        guard superview != nil else { return }
        UIView.animate(withDuration: 0.34, delay: 0, options: [.curveEaseIn, .allowUserInteraction]) {
            self.alpha = 0
            self.stage.transform = self.baseStageTransform.scaledBy(x: 1.06, y: 1.06)
        } completion: { _ in
            self.removeFromSuperview()
        }
    }
}
