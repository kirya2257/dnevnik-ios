import ActivityKit
import Foundation

/// Общие данные Live Activity «Текущий урок» между приложением и виджетом
/// расширения `DnevnikWidget` (файл входит в обе цели).
///
/// В `attributes` лежит то, что не меняется в течение урока (сколько уроков в дне,
/// класс, дата), в `ContentState` — сам урок: эмодзи, предмет, номер урока в дне,
/// учитель, кабинет, средневзвешенный балл и время окончания (до него Dynamic
/// Island и экран блокировки показывают обратный отсчёт).
@available(iOS 16.1, *)
struct LessonActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Номер урока по счёту в этот день (1…N).
        var lessonNumber: Int
        /// Номер урока по расписанию звонков.
        var slot: Int?
        /// Название предмета.
        var subject: String
        /// Эмодзи предмета.
        var emoji: String
        /// Учитель (может быть пустым).
        var teacher: String
        /// Кабинет: настоящий для гимназии №2 (10-е классы), иначе «555».
        var room: String
        /// Средневзвешенный балл по предмету, если он есть.
        var avg: Double?
        /// Время окончания урока.
        var lessonEnd: Date
    }

    /// Сколько всего уроков в этот день.
    var totalLessons: Int
    /// Класс, например «10а».
    var className: String
    /// Дата расписания, YYYY-MM-DD.
    var date: String
    /// Ключ урока (`дата|номер|предмет|конец`) — по нему приложение понимает,
    /// что активность уже показывает этот урок и её нужно обновить, а не создавать заново.
    var lessonKey: String
}
