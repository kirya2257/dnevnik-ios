import UIKit

/// Локальное хранилище «шало-правок» оценок в IPA-приложении.
///
/// Живёт только на устройстве (UserDefaults) и только в IPA. Затрагивает
/// исключительно отображение нашего сайта (через `window.__dnOverrides`);
/// в Дневник.ру ничего не отправляется.
///
/// Формат совместим с потреблением на сайте (core.js → overrides):
///   { byPerson: { "<personId>": {
///       removed: ["k:<оценка>:<дата>:<предмет>[:<работа>]"],
///       added: [{ id, personId, subjectId, subjectName, date, value, work, kind }] } } }
final class OverrideStore {
    static let shared = OverrideStore()

    private let key = "dn.admin.overrides.v1"
    private var data: [String: [String: Any]] = [:]

    private init() {
        load()
    }

    private func load() {
        guard let raw = UserDefaults.standard.data(forKey: key),
              let json = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let byPerson = json["byPerson"] as? [String: [String: Any]] else {
            data = [:]
            return
        }
        data = byPerson
    }

    private func save() {
        guard JSONSerialization.isValidJSONObject(["byPerson": data]),
              let raw = try? JSONSerialization.data(withJSONObject: ["byPerson": data]) else { return }
        UserDefaults.standard.set(raw, forKey: key)
    }

    /// Готовый объект для `window.__dnOverrides` (или JSON-строка).
    func overridesJSON() -> String {
        let obj: [String: Any] = ["byPerson": data]
        if let raw = try? JSONSerialization.data(withJSONObject: obj),
           let str = String(data: raw, encoding: .utf8) {
            return str
        }
        return "{\"byPerson\":{}}"
    }

    func hasAny(for personId: String) -> Bool {
        guard let entry = data[personId] else { return false }
        let removed = (entry["removed"] as? [String]) ?? []
        let added = (entry["added"] as? [[String: Any]]) ?? []
        return !removed.isEmpty || !added.isEmpty
    }

    func removedKeys(for personId: String) -> [String] {
        (data[personId]?["removed"] as? [String]) ?? []
    }

    func added(for personId: String) -> [[String: Any]] {
        (data[personId]?["added"] as? [[String: Any]]) ?? []
    }

    func removeMark(personId: String, key: String) {
        var entry = data[personId] ?? [:]
        var removed = (entry["removed"] as? [String]) ?? []
        if !removed.contains(key) { removed.append(key) }
        entry["removed"] = removed
        data[personId] = entry
        save()
    }

    func restoreMark(personId: String, key: String) {
        guard var entry = data[personId] else { return }
        var removed = (entry["removed"] as? [String]) ?? []
        removed.removeAll { $0 == key }
        entry["removed"] = removed
        data[personId] = entry
        save()
    }

    /// Добавить отметку. Возвращает ключ добавленной записи (по нему можно удалить).
    @discardableResult
    func addMark(personId: String, subjectId: String, subjectName: String, date: String, value: String, kind: String) -> String {
        var entry = data[personId] ?? [:]
        var added = (entry["added"] as? [[String: Any]]) ?? []
        let id = "a\(Int(Date().timeIntervalSince1970 * 1000))\(Int.random(in: 100...999))"
        let item: [String: Any] = [
            "id": id,
            "personId": personId,
            "subjectId": subjectId,
            "subjectName": subjectName,
            "date": date,
            "value": value,
            "work": "dnadd-\(id)",
            "kind": kind.isEmpty ? "Добавлено" : kind,
        ]
        added.append(item)
        entry["added"] = added
        data[personId] = entry
        save()
        return id
    }

    func removeAdded(personId: String, id: String) {
        guard var entry = data[personId] else { return }
        var added = (entry["added"] as? [[String: Any]]) ?? []
        added.removeAll { ($0["id"] as? String) == id }
        entry["added"] = added
        data[personId] = entry
        save()
    }

    func clearAll() {
        data = [:]
        save()
    }
}
