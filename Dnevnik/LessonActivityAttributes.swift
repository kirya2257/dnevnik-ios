import ActivityKit
import Foundation

/// Общие данные Live Activity «Текущий урок / Перемена» между приложением и виджетом
/// расширения `DnevnikWidget` (файл входит в обе цели).
///
/// В `attributes` лежит то, что не меняется в течение дня (сколько уроков, класс,
/// дата), в `ContentState` — всё остальное: фаза (`lesson` — идёт урок, `before` —
/// до первого урока, `breakTime` — перемена или уроки уже закончились), предмет,
/// эмодзи, учитель, кабинет, средний балл, следующий урок и время звонка.
@available(iOS 16.1, *)
struct LessonActivityAttributes: ActivityAttributes {
    enum Phase: String, Codable, Hashable {
        case lesson
        case before
        case breakTime = "break"
    }

    struct ContentState: Codable, Hashable {
        /// Текущая фаза: урок, до первого урока или перемена.
        var phase: Phase
        /// Номер урока по счёту в этот день (1…N) — текущего или ближайшего.
        var lessonNumber: Int
        /// Номер урока по расписанию звонков.
        var slot: Int?
        /// Название предмета текущего/ближайшего урока.
        var subject: String
        /// Эмодзи предмета.
        var emoji: String
        /// Учитель (может быть пустым).
        var teacher: String
        /// Кабинет: настоящий для гимназии №2 (10-е классы), иначе «555».
        var room: String
        /// Средневзвешенный балл по предмету, если он есть.
        var avg: Double?
        /// Время начала урока (для перемены — время начала следующего урока).
        var lessonStart: Date
        /// Время окончания урока (для перемены — момент звонка).
        var lessonEnd: Date
        /// Следующий урок (для фазы `lesson`).
        var nextNumber: Int?
        var nextSubject: String?
        var nextEmoji: String?
        var nextTeacher: String?
        var nextRoom: String?
        var nextStart: Date?
        var nextEnd: Date?
        var nextAvg: Double?
        /// Ближайший звонок: конец урока, начало следующего урока или 14:00.
        var bellAt: Date
        /// 14:00 по Иркутску — момент, когда активность закрывается.
        var windowEnd: Date

        /// Остались ли уроки на сегодня (для фазы перемены).
        var hasUpcomingLesson: Bool {
            subject != "Уроки закончились"
        }
    }

    /// Сколько всего уроков в этот день.
    var totalLessons: Int
    /// Класс, например «10а».
    var className: String
    /// Дата расписания, YYYY-MM-DD.
    var date: String
    /// Ключ элемента (`дата|фаза|номер|начало|звонок`) — по нему приложение
    /// понимает, что активность уже показывает этот элемент и её нужно обновить.
    var lessonKey: String
}
