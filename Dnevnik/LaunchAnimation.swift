import CoreHaptics
import UIKit

// MARK: - Haptics

/// Тактильные отклики приложения: сборка логотипа на запуске и открытие
/// мини-окошка. На iPhone используется CoreHaptics (мягкие короткие паттерны),
/// на устройствах без Taptic Engine — обычные UIFeedbackGenerator'ы.
enum Haptics {

    private static var engine: CHHapticEngine?

    // Генераторы создаём один раз и держим прогретыми: новый генератор,
    // созданный в момент нажатия, часто не успевает дать отклик.
    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let heavyGenerator = UIImpactFeedbackGenerator(style: .heavy)
    private static let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    /// Прогревает движок и генераторы, чтобы первый отклик не запаздывал.
    static func prepare() {
        _ = ensureEngine()
        let arm = {
            softGenerator.prepare()
            lightGenerator.prepare()
            mediumGenerator.prepare()
            heavyGenerator.prepare()
            rigidGenerator.prepare()
            notificationGenerator.prepare()
        }
        if Thread.isMainThread { arm() } else { DispatchQueue.main.async(execute: arm) }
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
        if !Thread.isMainThread {
            DispatchQueue.main.async { trigger(kind) }
            return
        }
        switch kind {
        case "popup", "modal", "sheet":
            popupOpen()
        case "success":
            notificationGenerator.prepare()
            notificationGenerator.notificationOccurred(.success)
            notificationGenerator.prepare()
        case "warning", "error":
            notificationGenerator.prepare()
            notificationGenerator.notificationOccurred(.warning)
            notificationGenerator.prepare()
        case "selection", "select":
            // Переключение разделов: отчётливый «тик». UIKit-удар (rigid, макс.
            // интенсивность) — основной и срабатывает всегда, сверху — короткий
            // паттерн CoreHaptics, если движок доступен.
            rigidGenerator.prepare()
            rigidGenerator.impactOccurred(intensity: 1.0)
            rigidGenerator.prepare()
            play(events: [
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.80),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.55),
                ], relativeTime: 0),
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.36),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.38),
                ], relativeTime: 0.045),
            ]) {}
        case "soft", "light":
            softGenerator.prepare()
            softGenerator.impactOccurred(intensity: 0.85)
            softGenerator.prepare()
            play(events: [
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.55),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.32),
                ], relativeTime: 0),
            ]) {}
        case "medium":
            impact(.medium, intensity: 0.9)
        case "heavy":
            impact(.heavy, intensity: 1.0)
        default:
            impact(.light, intensity: 0.85)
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
        let fire = {
            let generator: UIImpactFeedbackGenerator
            switch style {
            case .heavy: generator = heavyGenerator
            case .medium: generator = mediumGenerator
            case .light: generator = lightGenerator
            case .rigid: generator = rigidGenerator
            default: generator = softGenerator
            }
            generator.prepare()
            generator.impactOccurred(intensity: intensity)
            generator.prepare()
        }
        if Thread.isMainThread { fire() } else { DispatchQueue.main.async(execute: fire) }
    }

    private static func ensureEngine() -> CHHapticEngine? {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
        if let engine = engine { return engine }
        do {
            let newEngine = try CHHapticEngine()
            newEngine.playsHapticsOnly = true
            // Держим движок запущенным: авто-выключение «съедало» первый отклик
            // после паузы, и переключение разделов оставалось без вибрации.
            newEngine.isAutoShutdownEnabled = false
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
/// разноцветных пальцев) слетаются из сторон, собираются в ладонь, а затем
/// бесконечно и бесшовно «дышат» — пока страница не загрузится по-настоящему.
///
/// Циклы не имеют стыков: сборка → плавное дыхание масштаба (autoreverse),
/// лёгкое покачивание, медленная орбита и расходящиеся пульс-кольца.
/// Экран убирается только через `complete(in:)`: по `ready` из JS или по
/// фолбэку из `WebViewController`, если страница так и не ответила.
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
    private static weak var current: LaunchAnimationView?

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
    private let pulseHost = UIView()
    private let orbitLayer = CAShapeLayer()
    private let pulseLayerA = CAShapeLayer()
    private let pulseLayerB = CAShapeLayer()
    private let stage = UIView()
    private var pieceViews: [UIImageView] = []
    private var baseStageTransform: CGAffineTransform = .identity
    private var hasStarted = false
    private var isFinishing = false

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
        if let existing = current, existing.superview != nil {
            window.bringSubviewToFront(existing)
            return
        }
        let overlay = LaunchAnimationView(frame: window.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(overlay)
        current = overlay
        DispatchQueue.main.async {
            overlay.play()
        }
    }

    /// Плавно убирает экран запуска. Можно звать сколько угодно раз и из любого потока.
    static func complete(in window: UIWindow? = nil) {
        DispatchQueue.main.async {
            if let overlay = current {
                overlay.finish()
                return
            }
            if let window = window {
                window.subviews.compactMap { $0 as? LaunchAnimationView }.forEach { $0.finish() }
            }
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

        pulseHost.isUserInteractionEnabled = false
        pulseHost.alpha = 0
        for layer in [orbitLayer, pulseLayerA, pulseLayerB] {
            layer.fillColor = UIColor.clear.cgColor
            layer.lineCap = .round
            pulseHost.layer.addSublayer(layer)
        }
        orbitLayer.lineWidth = 2
        orbitLayer.lineDashPattern = [3, 9]
        pulseLayerA.lineWidth = 1.5
        pulseLayerB.lineWidth = 1.5
        addSubview(pulseHost)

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

        let orbit = side * 1.34
        pulseHost.bounds = CGRect(x: 0, y: 0, width: orbit, height: orbit)
        pulseHost.center = center
        if pulseHost.layer.animation(forKey: "dn.loop.spin") == nil {
            pulseHost.layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            pulseHost.layer.position = center
        } else {
            pulseHost.layer.position = center
        }
        let ringPath = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: orbit, height: orbit).insetBy(dx: 4, dy: 4)).cgPath
        for layer in [orbitLayer, pulseLayerA, pulseLayerB] {
            layer.frame = pulseHost.bounds
            layer.path = ringPath
        }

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
        orbitLayer.strokeColor = SitePolicy.accentColor.withAlphaComponent(isDark ? 0.62 : 0.5).cgColor
        pulseLayerA.strokeColor = SitePolicy.accentColor.withAlphaComponent(isDark ? 0.55 : 0.42).cgColor
        pulseLayerB.strokeColor = SitePolicy.accentColor.withAlphaComponent(isDark ? 0.4 : 0.3).cgColor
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
            // Без движения: ждём настоящей загрузки страницы (или фолбэка), без таймера.
            isUserInteractionEnabled = false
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
        isUserInteractionEnabled = false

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

        // После сборки — бесконечный бесшовный цикл, пока страница не готова.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self] in
            self?.beginLoop()
        }
    }

    /// Бесконечный цикл: дыхание масштаба + покачивание + медленная орбита +
    /// расходящиеся пульс-кольца. Все анимации autoreverse/repeat, поэтому
    /// между циклами нет ни скачков, ни стыков.
    private func beginLoop() {
        guard superview != nil, !isFinishing, hasStarted else { return }
        let base = baseStageTransform

        UIView.animate(withDuration: 1.75, delay: 0.02, options: [.repeat, .autoreverse, .curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]) {
            self.stage.transform = base.scaledBy(x: 1.035, y: 1.035)
            self.glowView.transform = CGAffineTransform(scaleX: 1.24, y: 1.24)
        }
        UIView.animate(withDuration: 1.35, delay: 0.02, options: [.repeat, .autoreverse, .curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]) {
            self.glowView.alpha = 0.58
        }

        let sway = CABasicAnimation(keyPath: "transform.rotation.z")
        sway.fromValue = -0.04
        sway.toValue = 0.04
        sway.duration = 2.6
        sway.autoreverses = true
        sway.repeatCount = .infinity
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        stage.layer.add(sway, forKey: "dn.loop.sway")

        pulseHost.alpha = 1
        pulseHost.layer.position = stage.center
        pulseHost.layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = CGFloat.pi * 2
        spin.duration = 18
        spin.repeatCount = .infinity
        pulseHost.layer.add(spin, forKey: "dn.loop.spin")

        for (index, layer) in [pulseLayerA, pulseLayerB].enumerated() {
            let group = CAAnimationGroup()
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.82
            scale.toValue = 1.46
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.9
            fade.toValue = 0
            group.animations = [scale, fade]
            group.duration = 2.9
            group.beginTime = CACurrentMediaTime() + Double(index) * 1.45
            group.repeatCount = .infinity
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            group.isRemovedOnCompletion = false
            layer.add(group, forKey: "dn.loop.pulse")
        }
    }

    private func finish() {
        guard superview != nil, !isFinishing else { return }
        isFinishing = true
        stage.layer.removeAllAnimations()
        pulseHost.layer.removeAllAnimations()
        glowView.layer.removeAllAnimations()
        UIView.animate(withDuration: 0.46, delay: 0, options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]) {
            self.alpha = 0
            self.stage.transform = self.baseStageTransform.scaledBy(x: 1.07, y: 1.07)
            self.pulseHost.transform = CGAffineTransform(scaleX: 1.1, y: 1.1)
            self.pulseHost.alpha = 0
            self.glowView.alpha = 0
        } completion: { _ in
            self.removeFromSuperview()
            if LaunchAnimationView.current === self { LaunchAnimationView.current = nil }
        }
    }
}
