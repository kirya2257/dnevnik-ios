import LocalAuthentication
import UIKit

/// Настройки первого запуска, которые спрашивает нативный онбординг.
enum OnboardingStore {
    private static let doneKey = "dn.onboarding.done.v2"
    private static let lockKey = "dn.lock.enabled"

    static var isDone: Bool {
        UserDefaults.standard.bool(forKey: doneKey)
    }

    /// Защита Face ID / код-паролем при запуске. По умолчанию включена
    /// (как и раньше), онбординг может её выключить.
    static var lockEnabled: Bool {
        if UserDefaults.standard.object(forKey: lockKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: lockKey)
    }

    static func setLockPreference(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: lockKey)
    }

    static func setDone() {
        UserDefaults.standard.set(true, forKey: doneKey)
    }
}

/// Нативный онбординг-«сторис» при первом запуске приложения (только IPA, не сайт):
/// 1. Приветствие.
/// 2. Защита дневника Face ID / код-паролем — «Да» показывает настоящий системный запрос.
/// 3. Уведомления об оценках — «Да» показывает системный запрос разрешения.
/// 4. Слежение за уроками в Dynamic Island / Live Activity — «Да» включает островок.
/// 5. Финал «Вот дневник, о котором вы мечтали» с летящими вверх искрами; при нажатии
///    «Открыть дневник» вся шторка плавно утекает вверх и тает, открывая уже
///    предзагруженный главный экран сайта.
final class OnboardingViewController: UIViewController {

    /// Вызывается после того, как шторка улетела вверх и была убрана.
    var onFinish: (() -> Void)?
    /// Вызывается при показе каждого шага (0 — приветствие, 1 — второй слайд…).
    /// По нему WebViewController запускает предзагрузку сайта со второго слайда.
    var onStepChange: ((Int) -> Void)?

    private let stepCount = 5
    private var step = 0
    private var isFinishing = false
    private var didRender = false

    private let accent = SitePolicy.accentColor
    private let background = UIColor { t in
        t.userInterfaceStyle == .dark ? SitePolicy.darkBackground : UIColor(red: 243.0 / 255.0, green: 245.0 / 255.0, blue: 249.0 / 255.0, alpha: 1)
    }
    private let card = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 17.0 / 255.0, green: 23.0 / 255.0, blue: 34.0 / 255.0, alpha: 1)
            : UIColor.white
    }
    private let ink = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.94, green: 0.96, blue: 0.99, alpha: 1)
            : UIColor(red: 0.09, green: 0.13, blue: 0.22, alpha: 1)
    }
    private let ink2 = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.62, green: 0.67, blue: 0.76, alpha: 1)
            : UIColor(red: 0.42, green: 0.47, blue: 0.56, alpha: 1)
    }
    private let neutralFill = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 27.0 / 255.0, green: 36.0 / 255.0, blue: 50.0 / 255.0, alpha: 1)
            : UIColor(red: 233.0 / 255.0, green: 237.0 / 255.0, blue: 244.0 / 255.0, alpha: 1)
    }

    private let sparkleHost = UIView()
    private let progressStack = UIStackView()
    private var segments: [UIView] = []
    private let contentHost = UIView()
    private var actionButtons: [UIButton] = []
    private weak var pageStack: UIStackView?

    override var preferredStatusBarStyle: UIStatusBarStyle {
        traitCollection.userInterfaceStyle == .dark ? .lightContent : .darkContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .unspecified
        view.backgroundColor = background
        buildChrome()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !didRender {
            didRender = true
            render(animated: false)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Поворачиваем/меняем размер — перезапускаем искры на финальном шаге.
        if didRender, step == stepCount - 1, !isFinishing, sparkleHost.subviews.isEmpty {
            startSparkles()
        }
    }

    // MARK: - Каркас

    private func buildChrome() {
        sparkleHost.translatesAutoresizingMaskIntoConstraints = false
        sparkleHost.isUserInteractionEnabled = false
        sparkleHost.isHidden = true
        view.addSubview(sparkleHost)

        progressStack.translatesAutoresizingMaskIntoConstraints = false
        progressStack.axis = .horizontal
        progressStack.spacing = 6
        progressStack.distribution = .fillEqually
        for _ in 0..<stepCount {
            let seg = UIView()
            seg.backgroundColor = ink2.withAlphaComponent(0.22)
            seg.layer.cornerRadius = 2
            seg.heightAnchor.constraint(equalToConstant: 4).isActive = true
            segments.append(seg)
            progressStack.addArrangedSubview(seg)
        }
        view.addSubview(progressStack)

        contentHost.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(contentHost)

        NSLayoutConstraint.activate([
            sparkleHost.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sparkleHost.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            sparkleHost.topAnchor.constraint(equalTo: view.topAnchor),
            sparkleHost.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            progressStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
            progressStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22),
            progressStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            progressStack.heightAnchor.constraint(equalToConstant: 4),

            contentHost.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentHost.topAnchor.constraint(equalTo: progressStack.bottomAnchor, constant: 8),
            contentHost.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
        ])
    }

    private func updateProgress() {
        for (i, seg) in segments.enumerated() {
            let color = i <= step ? accent : ink2.withAlphaComponent(0.22)
            UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                seg.backgroundColor = color
            }
        }
    }

    // MARK: - Страницы

    private struct PageAction {
        let title: String
        let primary: Bool
        let selector: Selector
    }

    private func render(animated: Bool) {
        updateProgress()
        actionButtons.removeAll()
        contentHost.subviews.forEach { $0.removeFromSuperview() }
        pageStack = nil

        let page: (emoji: String, title: String, text: String, note: String?, actions: [PageAction])
        switch step {
        case 0:
            page = (
                "📘",
                "Добро пожаловать в Дневник",
                "Оценки, расписание, чаты и рейтинг — всё в одном приложении. Настроим всё за пару секунд.",
                "Оценки · Расписание · Чаты · Рейтинг",
                [PageAction(title: "Далее", primary: true, selector: #selector(nextTapped))]
            )
        case 1:
            page = (
                "🔐",
                "Защитить дневник?",
                "При запуске приложение будет спрашивать Face ID или код-пароль устройства, чтобы никто чужой не открыл твои оценки.",
                nil,
                [
                    PageAction(title: "Да, включить защиту", primary: true, selector: #selector(lockYesTapped)),
                    PageAction(title: "Нет, без защиты", primary: false, selector: #selector(lockNoTapped)),
                ]
            )
        case 2:
            page = (
                "🔔",
                "Уведомления об оценках",
                "Присылать уведомление, когда в дневнике появляется новая оценка? Это работает даже когда приложение свёрнуто.",
                nil,
                [
                    PageAction(title: "Да, присылать", primary: true, selector: #selector(notifyYesTapped)),
                    PageAction(title: "Нет", primary: false, selector: #selector(notifyNoTapped)),
                ]
            )
        case 3:
            page = (
                "⚡️",
                "Следить за уроками?",
                "Текущий урок, перемена с колокольчиком и следующий урок — в Dynamic Island и на экране блокировки. Островок сам открывается в 08:00 и закрывается в 14:00 по Иркутску в учебные дни.",
                nil,
                [
                    PageAction(title: "Да, показывать уроки", primary: true, selector: #selector(liveYesTapped)),
                    PageAction(title: "Нет", primary: false, selector: #selector(liveNoTapped)),
                ]
            )
        default:
            page = (
                "✨",
                "Вот дневник, о котором вы мечтали",
                "Всё готово: оценки, расписание, чаты и любимые уроки уже ждут внутри.",
                nil,
                [PageAction(title: "Открыть дневник", primary: true, selector: #selector(finishTapped))]
            )
        }

        let stack = makePage(emoji: page.emoji, title: page.title, text: page.text, note: page.note, actions: page.actions)
        contentHost.addSubview(stack)
        pageStack = stack

        if step == stepCount - 1 {
            sparkleHost.isHidden = false
            startSparkles()
        } else {
            sparkleHost.isHidden = true
            sparkleHost.subviews.forEach { $0.removeFromSuperview() }
        }

        if animated {
            stack.alpha = 0
            stack.transform = step == stepCount - 1
                ? CGAffineTransform(translationX: 0, y: 30)
                : CGAffineTransform(translationX: 26, y: 0)
            UIView.animate(
                withDuration: 0.5,
                delay: 0,
                usingSpringWithDamping: 0.86,
                initialSpringVelocity: 0.4,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                stack.alpha = 1
                stack.transform = .identity
            }
        }
        onStepChange?(step)
    }

    private func makePage(emoji: String, title: String, text: String, note: String?, actions: [PageAction]) -> UIStackView {
        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 14

        // Иконка в мягкой плашке-карточке.
        let iconRow = UIView()
        iconRow.translatesAutoresizingMaskIntoConstraints = false
        iconRow.heightAnchor.constraint(equalToConstant: 128).isActive = true

        let iconCard = UIView()
        iconCard.translatesAutoresizingMaskIntoConstraints = false
        iconCard.backgroundColor = card
        iconCard.layer.cornerRadius = 36
        iconCard.layer.cornerCurve = .continuous
        iconCard.layer.borderWidth = 1
        iconCard.layer.borderColor = ink.withAlphaComponent(traitCollection.userInterfaceStyle == .dark ? 0.10 : 0.06).cgColor

        let iconLabel = UILabel()
        iconLabel.translatesAutoresizingMaskIntoConstraints = false
        iconLabel.text = emoji
        iconLabel.font = .systemFont(ofSize: 58)
        iconLabel.textAlignment = .center
        iconCard.addSubview(iconLabel)
        iconRow.addSubview(iconCard)

        NSLayoutConstraint.activate([
            iconCard.centerXAnchor.constraint(equalTo: iconRow.centerXAnchor),
            iconCard.centerYAnchor.constraint(equalTo: iconRow.centerYAnchor),
            iconCard.widthAnchor.constraint(equalToConstant: 120),
            iconCard.heightAnchor.constraint(equalToConstant: 120),
            iconLabel.centerXAnchor.constraint(equalTo: iconCard.centerXAnchor),
            iconLabel.centerYAnchor.constraint(equalTo: iconCard.centerYAnchor),
        ])
        stack.addArrangedSubview(iconRow)
        stack.setCustomSpacing(8, after: iconRow)

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 27, weight: .bold)
        titleLabel.textColor = ink
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        stack.addArrangedSubview(titleLabel)
        stack.setCustomSpacing(10, after: titleLabel)

        let textLabel = UILabel()
        textLabel.text = text
        textLabel.font = .systemFont(ofSize: 16, weight: .regular)
        textLabel.textColor = ink2
        textLabel.textAlignment = .center
        textLabel.numberOfLines = 0
        stack.addArrangedSubview(textLabel)

        if let note = note {
            let noteLabel = UILabel()
            noteLabel.text = note
            noteLabel.font = .systemFont(ofSize: 13, weight: .semibold)
            noteLabel.textColor = accent
            noteLabel.textAlignment = .center
            noteLabel.numberOfLines = 0
            stack.addArrangedSubview(noteLabel)
        }

        let spacer = UIView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.heightAnchor.constraint(equalToConstant: 14).isActive = true
        stack.addArrangedSubview(spacer)

        for action in actions {
            let button = makeButton(title: action.title, primary: action.primary, selector: action.selector)
            actionButtons.append(button)
            stack.addArrangedSubview(button)
        }

        contentHost.addSubview(stack)
        // Высокие экраны выравнивают блок по центру, на маленьких — блока больше не
        // остаётся места: верх и низ прижимаются к safe-area, а не обрезаются.
        let center = stack.centerYAnchor.constraint(equalTo: contentHost.centerYAnchor)
        center.priority = UILayoutPriority(750)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor, constant: -24),
            center,
            stack.topAnchor.constraint(greaterThanOrEqualTo: contentHost.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentHost.bottomAnchor, constant: -8),
        ])
        return stack
    }

    private func makeButton(title: String, primary: Bool, selector: Selector) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.cornerStyle = .large
        config.baseBackgroundColor = primary ? accent : neutralFill
        config.baseForegroundColor = primary ? .white : ink
        config.contentInsets = NSDirectionalEdgeInsets(top: 15, leading: 22, bottom: 15, trailing: 22)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
            return out
        }
        let button = UIButton(configuration: config)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true
        button.addTarget(self, action: selector, for: .touchUpInside)
        return button
    }

    private func setButtonsEnabled(_ enabled: Bool) {
        for button in actionButtons {
            button.isEnabled = enabled
            button.alpha = enabled ? 1 : 0.55
        }
    }

    // MARK: - Шаги

    private func goTo(_ next: Int) {
        guard !isFinishing else { return }
        let clamped = max(0, min(stepCount - 1, next))
        guard clamped != step else { return }
        step = clamped
        Haptics.trigger("selection")
        render(animated: true)
    }

    @objc private func nextTapped() {
        goTo(step + 1)
    }

    @objc private func lockYesTapped() {
        Haptics.trigger("selection")
        // «Да» — настоящий системный запрос Face ID / Touch ID / кода-пароля.
        OnboardingStore.setLockPreference(true)
        let context = LAContext()
        context.localizedCancelTitle = "Пропустить"
        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
            goTo(step + 1)
            return
        }
        setButtonsEnabled(false)
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Защита дневника при запуске") { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.setButtonsEnabled(true)
                self.goTo(self.step + 1)
            }
        }
    }

    @objc private func lockNoTapped() {
        OnboardingStore.setLockPreference(false)
        goTo(step + 1)
    }

    @objc private func notifyYesTapped() {
        Haptics.trigger("selection")
        // «Да» — настоящий системный запрос разрешения на уведомления.
        setButtonsEnabled(false)
        NativeNotifications.request { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.setButtonsEnabled(true)
                self.goTo(self.step + 1)
            }
        }
    }

    @objc private func notifyNoTapped() {
        goTo(step + 1)
    }

    @objc private func liveYesTapped() {
        if #available(iOS 16.1, *) {
            LiveActivityController.shared.setEnabled(true)
        }
        goTo(step + 1)
    }

    @objc private func liveNoTapped() {
        if #available(iOS 16.1, *) {
            LiveActivityController.shared.setEnabled(false)
        }
        goTo(step + 1)
    }

    @objc private func finishTapped() {
        finishFlow()
    }

    // MARK: - Финал: шторка утекает вверх в главный экран

    private func finishFlow() {
        guard !isFinishing else { return }
        isFinishing = true
        OnboardingStore.setDone()
        Haptics.trigger("success")
        view.isUserInteractionEnabled = false
        let height = max(view.bounds.height, 1)
        UIView.animate(
            withDuration: 0.58,
            delay: 0,
            usingSpringWithDamping: 0.92,
            initialSpringVelocity: 0.2,
            options: [.curveEaseIn, .allowUserInteraction, .beginFromCurrentState]
        ) {
            self.contentHost.transform = CGAffineTransform(translationX: 0, y: -height * 0.34).scaledBy(x: 0.9, y: 0.9)
            self.contentHost.alpha = 0
            self.pageStack?.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
            self.pageStack?.alpha = 0
            self.progressStack.transform = CGAffineTransform(translationX: 0, y: -height * 0.5)
            self.progressStack.alpha = 0
            self.sparkleHost.transform = CGAffineTransform(translationX: 0, y: -height * 0.55)
            self.sparkleHost.alpha = 0
            self.view.alpha = 0
        } completion: { [weak self] _ in
            guard let self = self else { return }
            let done = self.onFinish
            self.dismiss(animated: false) {
                done?()
            }
        }
    }

    // MARK: - Искры, летящие вверх

    private func startSparkles() {
        sparkleHost.subviews.forEach { $0.removeFromSuperview() }
        let bounds = view.bounds
        guard bounds.width > 40, bounds.height > 120 else { return }
        let emojis = ["✨", "🎉", "⭐️", "💫", "🎊"]
        let colors: [UIColor] = [.systemYellow, .systemOrange, .systemPink, .systemGreen, accent]
        for i in 0..<24 {
            let item: UIView
            if i % 3 == 0 {
                let label = UILabel()
                label.text = emojis[i % emojis.count]
                label.font = .systemFont(ofSize: CGFloat.random(in: 14...24))
                label.sizeToFit()
                item = label
            } else {
                let dot = UIView(frame: CGRect(x: 0, y: 0, width: 7, height: 7))
                dot.backgroundColor = colors[i % colors.count].withAlphaComponent(0.7)
                dot.layer.cornerRadius = 3.5
                item = dot
            }
            let x = CGFloat.random(in: 18...(bounds.width - 18))
            let startY = bounds.height + CGFloat.random(in: 10...180)
            let endY = CGFloat.random(in: -50...110)
            let duration = Double.random(in: 3.4...5.8)
            let delay = Double.random(in: 0...2.4)

            item.center = CGPoint(x: x, y: startY)
            item.alpha = 0
            item.isUserInteractionEnabled = false
            sparkleHost.addSubview(item)

            let drift = CGFloat.random(in: -36...36)
            let swirl = CGFloat.random(in: -56...56)
            let rise = CAKeyframeAnimation(keyPath: "position")
            rise.values = [
                NSValue(cgPoint: CGPoint(x: x, y: startY)),
                NSValue(cgPoint: CGPoint(x: x + drift, y: startY + (endY - startY) * 0.55)),
                NSValue(cgPoint: CGPoint(x: x + swirl, y: endY)),
            ]
            rise.keyTimes = [0, 0.55, 1]
            rise.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            rise.duration = duration
            rise.beginTime = CACurrentMediaTime() + delay
            rise.repeatCount = .infinity

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]
            fade.keyTimes = [0, 0.16, 0.72, 1]
            fade.duration = duration
            fade.beginTime = CACurrentMediaTime() + delay
            fade.repeatCount = .infinity

            item.layer.add(rise, forKey: "dn.rise")
            item.layer.add(fade, forKey: "dn.riseFade")
        }
    }
}
