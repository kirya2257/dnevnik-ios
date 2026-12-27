import ActivityKit
import Foundation
import UIKit

/// Управляет Live Activity «Текущий урок» для Dynamic Island.
///
/// Веб-страница присылает расписание на сегодня через JS-мост
/// (`DnevnikNative.setSchedule(json)`), контроллер сохраняет его в `UserDefaults`
/// и, когда приложение уходит в фон во время урока, запускает Live Activity с этим
/// уроком (в Dynamic Island и на экране блокировки). Когда урок заканчивается,
/// активность закрывается; при возврате в приложение она тоже закрывается, чтобы
/// не дублировать экран.
///
/// Важно: ActivityKit не умеет запускать и переключать уроки, пока приложение
/// приостановлено системой, без push-уведомлений от сервера. Поэтому активность
/// стартует в момент выхода из приложения (или при следующем выходе в фон, если
/// урок уже идёт), а после окончания урока закрывается сама.
@available(iOS 16.1, *)
final class LiveActivityController {
    static let shared = LiveActivityController()

    private let defaultsKey = "dn.live.schedule"
    private var schedule: Schedule?
    private var endTask: Task<Void, Never>?

    /// Расписание на сегодня в том виде, в каком его собирает `DN.live` на сайте.
    struct Lesson: Codable {
        let n: Int
        let slot: Int?
        let subject: String
        let emoji: String
        let teacher: String
        let room: String
        let start: Double // миллисекунды Unix (локальные метки урока с сайта)
        let end: Double
        let avg: Double?
    }

    struct Schedule: Codable {
        let date: String
        let weekday: String?
        let school: String?
        let cls: String?
        let lessons: [Lesson]
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode(Schedule.self, from: data) {
            schedule = saved
        }
    }

    // MARK: - Расписание из веба

    /// Принимает JSON-строку расписания от JS-моста.
    func update(fromJSON json: String) {
        update(from: Data(json.utf8))
    }

    /// Принимает словарь от JS-моста или JSON-строку (на случай строкового payload).
    func update(from payload: Any) {
        if let json = payload as? String {
            update(from: Data(json.utf8))
            return
        }
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        update(from: data)
    }

    private func update(from data: Data) {
        guard let parsed = try? JSONDecoder().decode(Schedule.self, from: data) else { return }
        schedule = parsed
        UserDefaults.standard.set(data, forKey: defaultsKey)
        // Если приложение уже в фоне (например, пришло обновление с сайта) — сразу синхронизируем.
        if UIApplication.shared.applicationState == .background {
            sync()
        }
    }

    // MARK: - События жизненного цикла

    /// Приложение уходит в фон: если прямо сейчас идёт урок — показываем его в Dynamic Island.
    func appDidEnterBackground() {
        sync()
    }

    /// Приложение снова на экране: активность закрываем, экран и так перед пользователем.
    func appWillEnterForeground() {
        endTask?.cancel()
        endTask = nil
        endAll()
    }

    // MARK: - Текущий урок

    /// Урок, который идёт прямо сейчас (по локальным часам устройства).
    func currentLesson(at now: Date = Date()) -> (Schedule, Lesson)? {
        guard let schedule = schedule else { return nil }
        let t = now.timeIntervalSince1970 * 1000
        guard let lesson = schedule.lessons.first(where: { t >= $0.start && t < $0.end }) else { return nil }
        return (schedule, lesson)
    }

    private func contentState(for lesson: Lesson) -> LessonActivityAttributes.ContentState {
        LessonActivityAttributes.ContentState(
            lessonNumber: lesson.n,
            slot: lesson.slot,
            subject: lesson.subject,
            emoji: lesson.emoji,
            teacher: lesson.teacher,
            room: lesson.room,
            avg: lesson.avg,
            lessonEnd: Date(timeIntervalSince1970: lesson.end / 1000)
        )
    }

    private func attributes(for schedule: Schedule, lesson: Lesson) -> LessonActivityAttributes {
        LessonActivityAttributes(
            totalLessons: schedule.lessons.count,
            className: schedule.cls ?? "",
            date: schedule.date,
            lessonKey: "\(schedule.date)|\(lesson.n)|\(lesson.subject)|\(Int(lesson.end))"
        )
    }

    private func sync() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard let (schedule, lesson) = currentLesson() else {
            endAll()
            return
        }
        let end = Date(timeIntervalSince1970: lesson.end / 1000)
        guard end > Date() else {
            endAll()
            return
        }
        let attrs = attributes(for: schedule, lesson: lesson)
        let state = contentState(for: lesson)

        Task { [weak self] in
            guard let self = self else { return }
            // Активности этого же урока (с теми же атрибутами) — обновляем; все остальные
            // (другие уроки, вчерашние) закрываем: в Dynamic Island только текущий урок.
            let same = Activity<LessonActivityAttributes>.activities.filter {
                $0.attributes.lessonKey == attrs.lessonKey
                    && $0.attributes.totalLessons == attrs.totalLessons
                    && $0.attributes.className == attrs.className
            }
            for other in Activity<LessonActivityAttributes>.activities where !same.contains(where: { $0.id == other.id }) {
                await self.end(other, state: nil)
            }
            if let existing = same.first {
                // Этот же урок уже показан — обновляем данные (кабинет, балл, учитель).
                await self.update(existing, state: state, end: end)
            } else {
                await self.request(attrs: attrs, state: state, end: end)
            }
            self.scheduleAutoEnd(for: lesson)
        }
    }

    // MARK: - ActivityKit (iOS 16.1 и 16.2+)

    private func request(
        attrs: LessonActivityAttributes,
        state: LessonActivityAttributes.ContentState,
        end: Date
    ) async {
        do {
            if #available(iOS 16.2, *) {
                _ = try Activity.request(
                    attributes: attrs,
                    content: ActivityContent(state: state, staleDate: end),
                    pushType: nil
                )
            } else {
                _ = try Activity.request(attributes: attrs, contentState: state, pushType: nil)
            }
        } catch {
            // Live Activities выключены в настройках или недоступны — молча пропускаем.
        }
    }

    private func update(
        _ activity: Activity<LessonActivityAttributes>,
        state: LessonActivityAttributes.ContentState,
        end: Date
    ) async {
        if #available(iOS 16.2, *) {
            await activity.update(ActivityContent(state: state, staleDate: end))
        } else {
            // iOS 16.1: обновление без ActivityContent.
            await activity.update(using: state)
        }
    }

    private func end(
        _ activity: Activity<LessonActivityAttributes>,
        state: LessonActivityAttributes.ContentState?
    ) async {
        if #available(iOS 16.2, *) {
            await activity.end(nil, dismissalPolicy: .immediate)
        } else {
            // iOS 16.1: завершение без ActivityContent (contentState необязателен).
            await activity.end(using: state, dismissalPolicy: .immediate)
        }
    }

    private func endAll() {
        Task { [weak self] in
            guard let self = self else { return }
            for activity in Activity<LessonActivityAttributes>.activities {
                await self.end(activity, state: nil)
            }
        }
    }

    /// Закрывает активность в момент окончания урока. Пока приложение живо в фоне,
    /// задача срабатывает точно; если iOS его приостановила — активность всё равно
    /// помечена устаревшей (`staleDate`) в конце урока, а при возврате в приложение
    /// закрывается сразу же.
    private func scheduleAutoEnd(for lesson: Lesson) {
        endTask?.cancel()
        let end = Date(timeIntervalSince1970: lesson.end / 1000)
        let remaining = end.timeIntervalSinceNow
        guard remaining > 0 else { return }
        endTask = Task { [weak self] in
            let ns = UInt64(min(remaining, 8 * 3600) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled, let self = self else { return }
            let now = Date()
            // Часы могли чуть отставать — если урок всё ещё идёт, ждём его настоящего конца.
            if let (_, current) = self.currentLesson(at: now),
               current.n == lesson.n, current.end == lesson.end, end > now {
                self.scheduleAutoEnd(for: current)
                return
            }
            // Урок закончился — убираем активность из Dynamic Island.
            self.endAll()
        }
    }
}
