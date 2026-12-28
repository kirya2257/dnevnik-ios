import ActivityKit
import Foundation
import UIKit

/// Управляет Live Activity «Текущий урок / Перемена» для Dynamic Island.
///
/// Веб-страница присылает расписание на сегодня через JS-мост
/// (`DnevnikNative.setSchedule(json)`), контроллер сохраняет его в `UserDefaults`
/// и синхронизирует активность:
/// * в учебный день (пн–пт) с 08:00 до 14:00 по Иркутску;
/// * идёт урок → показываем предмет, учителя, кабинет, балл и обратный отсчёт;
/// * перемена (или время до первого урока) → яркая плашка «Перемена», колокольчик,
///   конфетти, следующий урок и отсчёт до звонка;
/// * в 14:00 по Иркутску активность закрывается.
///
/// ActivityKit не умеет менять состояние, пока приложение приостановлено системой,
/// без push-уведомлений, поэтому границы (звонок, 14:00) планируются задачами,
/// пока приложение живо, а при возврате в приложение расписание синхронизируется
/// заново. Активность остаётся в Dynamic Island и когда приложение открыто —
/// как у Яндекс Go: островок всегда показывает текущий урок или перемену.
@available(iOS 16.1, *)
final class LiveActivityController {
    static let shared = LiveActivityController()

    private let defaultsKey = "dn.live.schedule"
    private let enabledKey = "dn.live.enabled"

    private var schedule: Schedule?
    private var boundaryTask: Task<Void, Never>?
    private var openTask: Task<Void, Never>?
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid
    private var lastPushedKey = ""
    private var lastPushedState: LessonActivityAttributes.ContentState?

    static let irkutsk: TimeZone = TimeZone(identifier: "Asia/Irkutsk") ?? TimeZone(secondsFromGMT: 8 * 3600) ?? .current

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

    private struct Display {
        let schedule: Schedule
        let state: LessonActivityAttributes.ContentState
        let key: String
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode(Schedule.self, from: data) {
            schedule = saved
        }
    }

    // MARK: - Настройка из онбординга / веба

    /// Включено ли слежение за уроками (онбординг может выключить).
    var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: enabledKey)
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        if enabled {
            sync()
        } else {
            stopTimers()
            endAll()
        }
    }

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
        DispatchQueue.main.async { [weak self] in
            self?.sync()
        }
    }

    // MARK: - События жизненного цикла

    /// Приложение уходит в фон: синхронизируем активность и берём немного фонового
    /// времени, чтобы успеть переключить состояние на ближайшем звонке.
    func appDidEnterBackground() {
        beginBackgroundGrace()
        sync()
    }

    /// Приложение снова на экране: островок не закрываем — он продолжает показывать
    /// текущий урок или перемену (как в Яндекс Go), просто обновляем состояние.
    func appWillEnterForeground() {
        endBackgroundGrace()
        sync()
    }

    private func beginBackgroundGrace() {
        endBackgroundGrace()
        let app = UIApplication.shared
        backgroundTaskId = app.beginBackgroundTask(withName: "dn.live.boundary") { [weak self] in
            self?.endBackgroundGrace()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
            self?.endBackgroundGrace()
        }
    }

    private func endBackgroundGrace() {
        guard backgroundTaskId != .invalid else { return }
        let id = backgroundTaskId
        backgroundTaskId = .invalid
        UIApplication.shared.endBackgroundTask(id)
    }

    // MARK: - Окно 08:00–14:00 по Иркутску

    private static var irkutskCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = irkutsk
        return cal
    }

    private static func dateKey(_ date: Date) -> String {
        let c = irkutskCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Границы учебного окна на дату `now`: 08:00 и 14:00 по Иркутску.
    private func window(for now: Date) -> (start: Date, end: Date, weekday: Int, key: String) {
        let cal = Self.irkutskCalendar
        let startOfDay = cal.startOfDay(for: now)
        let weekday = cal.component(.weekday, from: now) // 1 = вс, 7 = сб
        let start = cal.date(byAdding: .hour, value: 8, to: startOfDay) ?? startOfDay
        let end = cal.date(byAdding: .hour, value: 14, to: startOfDay) ?? startOfDay.addingTimeInterval(6 * 3600)
        return (start, end, weekday, Self.dateKey(now))
    }

    // MARK: - Состояние для Dynamic Island

    private func state(for lesson: Lesson, phase: LessonActivityAttributes.Phase, next: Lesson?, bellAt: Date, windowEnd: Date) -> LessonActivityAttributes.ContentState {
        LessonActivityAttributes.ContentState(
            phase: phase,
            lessonNumber: lesson.n,
            slot: lesson.slot,
            subject: lesson.subject,
            emoji: lesson.emoji,
            teacher: lesson.teacher,
            room: lesson.room,
            avg: lesson.avg,
            lessonStart: Date(timeIntervalSince1970: lesson.start / 1000),
            lessonEnd: Date(timeIntervalSince1970: lesson.end / 1000),
            nextNumber: next?.n,
            nextSubject: next?.subject,
            nextEmoji: next?.emoji,
            nextTeacher: next?.teacher,
            nextRoom: next?.room,
            nextStart: next.map { Date(timeIntervalSince1970: $0.start / 1000) },
            nextEnd: next.map { Date(timeIntervalSince1970: $0.end / 1000) },
            nextAvg: next?.avg,
            bellAt: bellAt,
            windowEnd: windowEnd
        )
    }

    /// Что показывать прямо сейчас, либо nil — если активность должна быть закрыта.
    private func display(at now: Date) -> Display? {
        guard isEnabled else { return nil }
        guard let schedule = schedule, !schedule.lessons.isEmpty else { return nil }
        let w = window(for: now)
        // Учебные дни — понедельник–пятница; выходные островок не открываем.
        guard w.weekday >= 2, w.weekday <= 6 else { return nil }
        guard now >= w.start, now < w.end else { return nil }
        // Расписание должно быть на сегодняшний день по Иркутску.
        guard schedule.date == w.key else { return nil }

        let lessons = schedule.lessons.sorted { $0.start < $1.start }
        let t = now.timeIntervalSince1970 * 1000

        // 1. Идёт урок.
        if let current = lessons.first(where: { t >= $0.start && t < $0.end }) {
            let next = lessons.first(where: { $0.start >= current.end })
            let end = Date(timeIntervalSince1970: current.end / 1000)
            let st = state(for: current, phase: .lesson, next: next, bellAt: end, windowEnd: w.end)
            let key = "\(schedule.date)|lesson|\(current.n)|\(Int(current.start))|\(Int(current.end))"
            return Display(schedule: schedule, state: st, key: key)
        }

        // 2. Уроки ещё впереди: до первого урока или перемена.
        if let upcoming = lessons.first(where: { $0.start > t }) {
            let hadLesson = lessons.contains(where: { $0.end <= t })
            let phase: LessonActivityAttributes.Phase = hadLesson ? .breakTime : .before
            let bell = Date(timeIntervalSince1970: upcoming.start / 1000)
            let st = state(for: upcoming, phase: phase, next: nil, bellAt: bell, windowEnd: w.end)
            let key = "\(schedule.date)|\(phase.rawValue)|\(upcoming.n)|\(Int(upcoming.start))|\(Int(upcoming.end))"
            return Display(schedule: schedule, state: st, key: key)
        }

        // 3. Все уроки закончились, но окно до 14:00 ещё открыто — яркая плашка
        //    «Уроки закончились» с конфетти, закрывается ровно в 14:00.
        if let last = lessons.last {
            let doneState = LessonActivityAttributes.ContentState(
                phase: .breakTime,
                lessonNumber: last.n,
                slot: last.slot,
                subject: "Уроки закончились",
                emoji: "🎉",
                teacher: "",
                room: "",
                avg: nil,
                lessonStart: Date(timeIntervalSince1970: last.end / 1000),
                lessonEnd: w.end,
                nextNumber: nil,
                nextSubject: nil,
                nextEmoji: nil,
                nextTeacher: nil,
                nextRoom: nil,
                nextStart: nil,
                nextEnd: nil,
                nextAvg: nil,
                bellAt: w.end,
                windowEnd: w.end
            )
            let key = "\(schedule.date)|done|\(Int(w.end.timeIntervalSince1970 * 1000))"
            return Display(schedule: schedule, state: doneState, key: key)
        }
        return nil
    }

    // MARK: - Синхронизация

    func sync() {
        let now = Date()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            endAll()
            return
        }
        let w = window(for: now)
        guard let item = display(at: now) else {
            // До 08:00 в учебный день — планируем включение ровно в 08:00,
            // если приложение в этот момент ещё живо.
            endAll()
            scheduleOpenIfNeeded(now: now, w: w)
            return
        }
        openTask?.cancel()
        openTask = nil

        let state = item.state
        let boundary = state.bellAt
        scheduleBoundary(boundary)

        if lastPushedKey == item.key, lastPushedState == state,
           !Activity<LessonActivityAttributes>.activities.isEmpty {
            return
        }

        let attrs = LessonActivityAttributes(
            totalLessons: item.schedule.lessons.count,
            className: item.schedule.cls ?? "",
            date: item.schedule.date,
            lessonKey: item.key
        )
        let key = item.key
        Task { [weak self] in
            guard let self = self else { return }
            let same = Activity<LessonActivityAttributes>.activities.filter {
                $0.attributes.lessonKey == attrs.lessonKey
            }
            for other in Activity<LessonActivityAttributes>.activities where !same.contains(where: { $0.id == other.id }) {
                await self.end(other)
            }
            if let existing = same.first {
                await self.update(existing, state: state, boundary: boundary)
            } else {
                await self.request(attrs: attrs, state: state, boundary: boundary)
            }
            self.lastPushedKey = key
            self.lastPushedState = state
        }
    }

    /// Планирует пересинхронизацию на ближайший звонок (конец урока / начало
    /// следующего / 14:00), пока приложение не приостановлено системой.
    private func scheduleBoundary(_ date: Date) {
        boundaryTask?.cancel()
        let remaining = date.timeIntervalSinceNow
        guard remaining > -1 else { return }
        boundaryTask = Task { [weak self] in
            let ns = UInt64(min(max(remaining, 0) + 0.35, 8 * 3600) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled else { return }
            DispatchQueue.main.async { self?.sync() }
        }
    }

    /// До 08:00 в учебный день: просыпаемся в 08:00 и, если расписание уже на
    /// сегодня и приложение живо, открываем островок.
    private func scheduleOpenIfNeeded(now: Date, w: (start: Date, end: Date, weekday: Int, key: String)) {
        guard isEnabled, let schedule = schedule, schedule.date == w.key, !schedule.lessons.isEmpty else { return }
        guard w.weekday >= 2, w.weekday <= 6 else { return }
        let delta = w.start.timeIntervalSince(now)
        guard delta > 0, delta < 10 * 3600 else { return }
        openTask?.cancel()
        openTask = Task { [weak self] in
            let ns = UInt64((delta + 0.5) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled else { return }
            DispatchQueue.main.async { self?.sync() }
        }
    }

    private func stopTimers() {
        boundaryTask?.cancel()
        boundaryTask = nil
        openTask?.cancel()
        openTask = nil
    }

    // MARK: - ActivityKit (iOS 16.1 и 16.2+)

    private func request(
        attrs: LessonActivityAttributes,
        state: LessonActivityAttributes.ContentState,
        boundary: Date
    ) async {
        do {
            if #available(iOS 16.2, *) {
                _ = try Activity.request(
                    attributes: attrs,
                    content: ActivityContent(state: state, staleDate: boundary),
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
        boundary: Date
    ) async {
        if #available(iOS 16.2, *) {
            await activity.update(ActivityContent(state: state, staleDate: boundary))
        } else {
            await activity.update(using: state)
        }
    }

    private func end(_ activity: Activity<LessonActivityAttributes>) async {
        if #available(iOS 16.2, *) {
            await activity.end(nil, dismissalPolicy: .immediate)
        } else {
            let finalState: LessonActivityAttributes.ContentState? = nil
            await activity.end(using: finalState, dismissalPolicy: .immediate)
        }
    }

    private func endAll() {
        if lastPushedKey.isEmpty, lastPushedState == nil, Activity<LessonActivityAttributes>.activities.isEmpty { return }
        lastPushedKey = ""
        lastPushedState = nil
        Task { [weak self] in
            guard let self = self else { return }
            for activity in Activity<LessonActivityAttributes>.activities {
                await self.end(activity)
            }
        }
    }
}
