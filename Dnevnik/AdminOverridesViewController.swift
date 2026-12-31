import UIKit
import WebKit

/// Скрытая IPA-панель «шало-админка»: открывается ровно 15 тапами по фамилии
/// в приветствии на главной («Добрый день, Кирилл О» → по «Кирилл О»).
///
/// Возможности:
/// * поиск по ученикам класса;
/// * удалить любую «настоящую» оценку ученика (в списке дисциплин) или вернуть её;
/// * добавить оценку 2–5 по предмету с датой;
/// * все правки локальные (OverrideStore) и попадают в сайт через
///   `window.__dnOverrides` — в Дневник.ру ничего не уходит.
final class AdminOverridesViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {

    struct Student {
        let id: String
        let name: String
        let cls: String
    }
    struct Subj {
        let id: String
        let name: String
        let base: Double?
        let avg: Double?
    }
    struct Mark {
        let key: String
        let value: String
        let date: String
        let subjectId: String
        let subject: String
        let kind: String
        let removed: Bool
    }

    private let accent = SitePolicy.accentColor
    private let background = UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 11.0 / 255.0, green: 15.0 / 255.0, blue: 22.0 / 255.0, alpha: 1)
            : UIColor(red: 243.0 / 255.0, green: 245.0 / 255.0, blue: 249.0 / 255.0, alpha: 1)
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

    private var students: [Student] = []
    private var filteredStudents: [Student] = []
    private var selected: Student?
    private var subjects: [Subj] = []
    private var marks: [Mark] = []

    private let searchBar = UISearchBar()
    private let searchToggle = UIButton(type: .system)
    private let headerLabel = UILabel()
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let addButton = UIButton(type: .system)
    private let emptyLabel = UILabel()
    private var searchActive = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Правки оценок"
        overrideUserInterfaceStyle = .unspecified
        view.backgroundColor = background

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Готово", style: .done, target: self, action: #selector(closeTapped))
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Сбросить всё", style: .plain, target: self, action: #selector(resetAllTapped))
        navigationItem.leftBarButtonItem?.tintColor = .systemRed

        buildUI()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Снимок класса берём из сайта, когда панель уже в окне: в viewDidLoad
        // view.window == nil, и evaluateJSON не выполнялся — список учеников оставался пустым.
        if students.isEmpty || selected != nil {
            loadSnapshot(keepingSelection: selected != nil)
        }
    }

    // MARK: - UI

    private func buildUI() {
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.placeholder = "Поиск ученика по имени, классу или id"
        searchBar.delegate = self
        searchBar.searchBarStyle = .minimal
        searchBar.overrideUserInterfaceStyle = .unspecified
        view.addSubview(searchBar)

        searchToggle.translatesAutoresizingMaskIntoConstraints = false
        searchToggle.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
        searchToggle.tintColor = accent
        searchToggle.addTarget(self, action: #selector(toggleSearch), for: .touchUpInside)
        searchToggle.accessibilityLabel = "Поиск ученика"
        view.addSubview(searchToggle)

        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        headerLabel.textColor = ink
        headerLabel.numberOfLines = 0
        view.addSubview(headerLabel)

        table.translatesAutoresizingMaskIntoConstraints = false
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.separatorStyle = .singleLine
        table.keyboardDismissMode = .onDrag
        table.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        view.addSubview(table)

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = .systemFont(ofSize: 15, weight: .medium)
        emptyLabel.textColor = ink2
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        view.addSubview(emptyLabel)

        addButton.translatesAutoresizingMaskIntoConstraints = false
        var config = UIButton.Configuration.filled()
        config.title = "Добавить оценку"
        config.image = UIImage(systemName: "plus")
        config.imagePadding = 8
        config.cornerStyle = .large
        config.baseBackgroundColor = accent
        config.baseForegroundColor = .white
        config.contentInsets = NSDirectionalEdgeInsets(top: 13, leading: 20, bottom: 13, trailing: 20)
        addButton.configuration = config
        addButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        addButton.isHidden = true
        view.addSubview(addButton)

        let guides = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            searchToggle.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            searchToggle.topAnchor.constraint(equalTo: guides.topAnchor, constant: 6),
            searchToggle.widthAnchor.constraint(equalToConstant: 40),
            searchToggle.heightAnchor.constraint(equalToConstant: 40),

            headerLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            headerLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            headerLabel.topAnchor.constraint(equalTo: guides.topAnchor, constant: 52),

            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 4),
            table.bottomAnchor.constraint(equalTo: addButton.topAnchor, constant: -8),

            emptyLabel.centerYAnchor.constraint(equalTo: table.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),

            addButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            addButton.bottomAnchor.constraint(equalTo: guides.bottomAnchor, constant: -12),
            addButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 50),
        ])

        // Полоса поиска показывается поверх шапки, когда поиск открыт.
        searchBar.isHidden = true
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            searchBar.leadingAnchor.constraint(equalTo: searchToggle.trailingAnchor, constant: -2),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            searchBar.topAnchor.constraint(equalTo: guides.topAnchor, constant: 4),
            searchBar.heightAnchor.constraint(equalToConstant: 44),
        ])
        searchToggle.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
        view.bringSubviewToFront(searchToggle)
    }

    private func layoutSearch(active: Bool) {
        searchActive = active
        searchBar.isHidden = !active
        if active {
            // поиск всегда ищет ученика: если был открыт чей-то список оценок — возвращаемся к выбору
            if selected != nil {
                selected = nil
                marks = []
                addButton.isHidden = true
            }
            view.bringSubviewToFront(searchBar)
            view.bringSubviewToFront(searchToggle)
            searchToggle.setImage(UIImage(systemName: "xmark"), for: .normal)
            searchBar.searchTextField.becomeFirstResponder()
            applyFilter(searchBar.text ?? "")
        } else {
            searchToggle.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
            searchBar.searchTextField.resignFirstResponder()
            searchBar.text = ""
            if let sel = selected {
                table.isHidden = false
                addButton.isHidden = false
                emptyLabel.isHidden = true
                headerLabel.text = "\(sel.name) · загрузка…"
                selectedMarks()
            } else {
                showStudents()
            }
        }
    }

    /// Список учеников (кандидаты) показывается, когда никто не выбран.
    private func showStudents() {
        selected = nil
        marks = []
        table.isHidden = false
        addButton.isHidden = true
        emptyLabel.isHidden = true
        let q = searchActive ? (searchBar.text ?? "") : ""
        filteredStudents = q.isEmpty ? students : filter(q)
        emptyLabel.isHidden = !filteredStudents.isEmpty || !searchActive
        emptyLabel.text = students.isEmpty ? "Нет данных класса" : "Никого не нашли по запросу «\(q)»"
        if !q.isEmpty {
            headerLabel.text = "Выберите ученика · найдено \(filteredStudents.count)"
        } else {
            headerLabel.text = "Выберите ученика · всего \(students.count)"
        }
        table.reloadData()
    }

    // MARK: - Данные из сайта

    /// WebViewController, который показывает сайт: панель открыта модально поверх него.
    /// В viewDidLoad окна ещё нет, поэтому смотрим и вверх по цепочке presenting/parent,
    /// и в ключевое окно приложения.
    private var webController: WebViewController? {
        if let web = view.window?.rootViewController as? WebViewController { return web }
        var cur: UIViewController? = self
        var depth = 0
        while let vc = cur, depth < 8 {
            if let web = vc as? WebViewController { return web }
            if let web = vc.presentingViewController as? WebViewController { return web }
            if let nav = vc.presentingViewController as? UINavigationController {
                for child in nav.viewControllers {
                    if let web = child as? WebViewController { return web }
                }
            }
            cur = vc.presentingViewController ?? vc.parent
            depth += 1
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        if let key = windows.first(where: { $0.isKeyWindow })?.rootViewController as? WebViewController { return key }
        for w in windows {
            if let web = w.rootViewController as? WebViewController { return web }
        }
        return nil
    }

    private func loadSnapshot(keepingSelection: Bool = false, attempt: Int = 0) {
        let js = """
        (function () {
          try {
            if (!window.DN || !DN.overrides || typeof DN.overrides.snapshot !== 'function') return '';
            var s = DN.overrides.snapshot();
            return s ? JSON.stringify(s) : '';
          } catch (e) { return ''; }
        })();
        """
        guard let web = webController else {
            // панель ещё не привязана к окну — пробуем чуть позже
            if attempt < 8 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    self?.loadSnapshot(keepingSelection: keepingSelection, attempt: attempt + 1)
                }
            }
            return
        }
        web.evaluateJSON(js) { [weak self] value in
            guard let self = self else { return }
            guard let str = value as? String, !str.isEmpty,
                  let data = str.data(using: .utf8),
                  let snap = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                // сессия сайта могла ещё не догрузиться — пара повторов перед честным сообщением
                if attempt < 5 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                        self?.loadSnapshot(keepingSelection: keepingSelection, attempt: attempt + 1)
                    }
                    return
                }
                if self.students.isEmpty {
                    self.headerLabel.text = "Данные дневника ещё не загружены. Откройте главную и подождите пару секунд."
                    self.emptyLabel.text = "Нет данных класса для правок"
                    self.emptyLabel.isHidden = false
                }
                return
            }
            let rawStudents = (snap["students"] as? [[String: Any]]) ?? []
            if rawStudents.isEmpty && attempt < 6 {
                // кэш класса на сайте мог ещё не заполниться — пробуем ещё раз
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.loadSnapshot(keepingSelection: keepingSelection, attempt: attempt + 1)
                }
                return
            }
            self.apply(snap: snap, keepingSelection: keepingSelection)
        }
    }

    private func apply(snap: [String: Any], keepingSelection: Bool) {
        let rawStudents = (snap["students"] as? [[String: Any]]) ?? []
        students = rawStudents.compactMap { item in
            guard let id = self.string(item["id"]), !id.isEmpty else { return nil }
            let name = self.string(item["name"]) ?? "Ученик"
            let cls = self.string(item["cls"]) ?? ""
            return Student(id: id, name: name, cls: cls)
        }.sorted { a, b in
            if a.name != b.name { return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending }
            return a.id < b.id
        }

        let rawSubj = (snap["subjects"] as? [[String: Any]]) ?? []
        subjects = rawSubj.compactMap { item in
            let id = self.string(item["id"]) ?? ""
            let name = self.string(item["name"]) ?? ""
            guard !id.isEmpty || !name.isEmpty else { return nil }
            return Subj(id: id, name: name.isEmpty ? "Предмет" : name, base: self.double(item["base"]), avg: self.double(item["avg"]))
        }

        if keepingSelection, let sel = selected, let fresh = students.first(where: { $0.id == sel.id }) {
            selected = fresh
        }

        if selected == nil {
            showStudents()
            return
        }
        selectedMarks()
    }

    private func selectedMarks() {
        guard let sel = selected else { showStudents(); return }
        let targetId = sel.id
        let js = """
        (function () {
          try {
            if (!window.DN || !DN.overrides || typeof DN.overrides.snapshot !== 'function') return '';
            var s = DN.overrides.snapshot(\(quoteJS(targetId)));
            return s ? JSON.stringify(s) : '';
          } catch (e) { return ''; }
        })();
        """
        webController?.evaluateJSON(js) { [weak self] value in
            guard let self = self, let sel = self.selected, sel.id == targetId else { return }
            guard let str = value as? String, !str.isEmpty,
                  let data = str.data(using: .utf8),
                  let snap = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let store = OverrideStore.shared
            let removedSet = Set(store.removedKeys(for: targetId))
            let rawSubj = (snap["subjects"] as? [[String: Any]]) ?? []
            self.subjects = rawSubj.compactMap { item in
                let id = self.string(item["id"]) ?? ""
                let name = self.string(item["name"]) ?? ""
                guard !id.isEmpty || !name.isEmpty else { return nil }
                return Subj(id: id, name: name.isEmpty ? "Предмет" : name, base: self.double(item["base"]), avg: self.double(item["avg"]))
            }
            let rawMarks = (snap["marks"] as? [[String: Any]]) ?? []
            var list: [Mark] = rawMarks.compactMap { m in
                guard let key = self.string(m["key"]), !key.isEmpty else { return nil }
                return Mark(
                    key: key,
                    value: self.string(m["value"]) ?? "",
                    date: self.string(m["date"]) ?? "",
                    subjectId: self.string(m["subjectId"]) ?? "",
                    subject: self.string(m["subject"]) ?? "",
                    kind: self.string(m["kind"]) ?? "",
                    removed: removedSet.contains(key)
                )
            }
            // Удалённые нами переносим вниз — чтобы их было удобно вернуть.
            list.sort { a, b in
                if a.removed != b.removed { return !a.removed }
                return a.date > b.date
            }
            var addedRows: [Mark] = []
            for item in store.added(for: targetId) {
                addedRows.append(Mark(
                    key: "ADD|\(self.string(item["id"]) ?? "")",
                    value: self.string(item["value"]) ?? "",
                    date: self.string(item["date"]) ?? "",
                    subjectId: self.string(item["subjectId"]) ?? "",
                    subject: self.string(item["subjectName"]) ?? "",
                    kind: "Добавлено",
                    removed: false
                ))
            }
            self.marks = addedRows + list
            let baseOv = self.double(snap["overallBase"])
            let curOv = self.double(snap["overall"])
            let baseText = baseOv.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? "—"
            let curText = curOv.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? "—"
            self.headerLabel.text = "\(sel.name) · средний: \(curText) (было \(baseText))"
            self.table.isHidden = false
            self.addButton.isHidden = false
            self.emptyLabel.isHidden = true
            self.table.reloadData()
        }
    }

    // MARK: - Помощники JSON

    private func string(_ any: Any?) -> String? {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return nil
    }

    private func double(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) }
        return nil
    }

    private func quoteJS(_ text: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [text]),
           let arr = String(data: data, encoding: .utf8) {
            // ["..."] → "..."
            return String(arr.dropFirst().dropLast())
        }
        return "\"\""
    }

    // MARK: - Поиск

    private func filter(_ query: String) -> [Student] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return students }
        return students.filter {
            $0.name.lowercased().contains(q)
                || $0.cls.lowercased().contains(q)
                || $0.id.contains(q)
        }
    }

    @objc private func toggleSearch() {
        layoutSearch(active: !searchActive)
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        applyFilter(searchText)
    }

    private func applyFilter(_ query: String) {
        guard selected == nil else { return }
        filteredStudents = filter(query)
        table.isHidden = false
        addButton.isHidden = true
        emptyLabel.isHidden = !filteredStudents.isEmpty
        emptyLabel.text = students.isEmpty ? "Нет данных класса" : "Никого не нашли по запросу «\(query)»"
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        headerLabel.text = q.isEmpty
            ? "Выберите ученика · всего \(students.count)"
            : "Выберите ученика · найдено \(filteredStudents.count)"
        table.reloadData()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        toggleSearch()
    }

    // MARK: - Действия

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    @objc private func resetAllTapped() {
        let alert = UIAlertController(title: "Сбросить все правки?", message: "Все удалённые и добавленные оценки вернутся к настоящим.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Сбросить", style: .destructive) { [weak self] _ in
            OverrideStore.shared.clearAll()
            Haptics.trigger("success")
            self?.webController?.pushOverrides()
            self?.loadSnapshot(keepingSelection: true)
        })
        present(alert, animated: true)
    }

    @objc private func addTapped() {
        guard let sel = selected else { return }
        if subjects.isEmpty {
            let alert = UIAlertController(title: "Нет предметов", message: "Дождитесь загрузки оценок.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "ОК", style: .default))
            present(alert, animated: true)
            return
        }
        let sheet = AddMarkViewController(student: sel, subjects: subjects, accent: accent)
        sheet.onAdd = { [weak self] subject, value, kind in
            guard let self = self else { return }
            let date = self.todayString()
            OverrideStore.shared.addMark(
                personId: sel.id,
                subjectId: subject.id,
                subjectName: subject.name,
                date: date,
                value: value,
                kind: kind
            )
            Haptics.trigger("success")
            self.webController?.pushOverrides()
            self.headerLabel.text = "\(sel.name) · обновляю…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.selectedMarks()
            }
        }
        let nav = UINavigationController(rootViewController: sheet)
        nav.modalPresentationStyle = .pageSheet
        if let sheetController = nav.sheetPresentationController {
            sheetController.detents = [.medium()]
            sheetController.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }

    private func todayString() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    // MARK: - UITableView

    func numberOfSections(in tableView: UITableView) -> Int {
        if selected == nil { return 1 }
        return marks.isEmpty ? 1 : 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if selected == nil { return filteredStudents.count }
        return section == 0 ? subjects.count : marks.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if selected == nil { return nil }
        if section == 0 { return "Предметы · нажмите на предмет: добавить или убрать оценку" }
        return "Оценки в дневнике · нажмите, чтобы скрыть или вернуть"
    }

    /// Действия по предмету: добавить оценку 2–5 или убрать одну оценку 2–5 из среднего.
    /// Для удаления используется уникальный ключ с суффиксом `ov-…`, чтобы можно было
    /// убрать несколько одинаковых оценок за один день.
    private func openSubjectActions(_ subj: Subj, personId: String) {
        func fmt(_ v: Double?) -> String {
            guard let v = v else { return "—" }
            return String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
        }
        let title = subj.name
        let message = "Сейчас \(fmt(subj.avg)) · было \(fmt(subj.base)). Правки видны только в этом приложении."
        let sheet = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
        for v in ["5", "4", "3", "2"] {
            sheet.addAction(UIAlertAction(title: "Добавить оценку «\(v)»", style: .default) { [weak self] _ in
                guard let self = self else { return }
                OverrideStore.shared.addMark(
                    personId: personId,
                    subjectId: subj.id,
                    subjectName: subj.name,
                    date: self.todayString(),
                    value: v,
                    kind: "Добавлено"
                )
                Haptics.trigger("success")
                self.webController?.pushOverrides()
                self.headerLabel.text = "\(self.selected?.name ?? "") · обновляю…"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { self.selectedMarks() }
            })
        }
        for v in ["5", "4", "3", "2"] {
            sheet.addAction(UIAlertAction(title: "Убрать оценку «\(v)» из среднего", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                let key = "k:\(v):\(self.todayString()):\(subj.id):ov-\(UUID().uuidString)"
                OverrideStore.shared.removeMark(personId: personId, key: key)
                Haptics.trigger("warning")
                self.webController?.pushOverrides()
                self.headerLabel.text = "\(self.selected?.name ?? "") · обновляю…"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { self.selectedMarks() }
            })
        }
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.backgroundColor = card
        cell.accessoryView = nil
        cell.accessoryType = .none
        cell.selectionStyle = .default

        if selected == nil {
            let st = filteredStudents[indexPath.row]
            var config = UIListContentConfiguration.subtitleCell()
            config.text = st.name
            config.secondaryText = [st.cls, st.id].filter { !$0.isEmpty }.joined(separator: " · ")
            config.textProperties.font = .systemFont(ofSize: 16, weight: .medium)
            config.textProperties.color = ink
            config.secondaryTextProperties.font = .systemFont(ofSize: 11, weight: .regular)
            config.secondaryTextProperties.color = ink2
            cell.contentConfiguration = config
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        guard let sel = selected else { return cell }

        if indexPath.section == 0 {
            let s = subjects[indexPath.row]
            var config = UIListContentConfiguration.subtitleCell()
            config.text = s.name
            func fmt(_ v: Double?) -> String {
                guard let v = v else { return "—" }
                return String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
            }
            config.secondaryText = "сейчас \(fmt(s.avg)) · было \(fmt(s.base))"
            config.textProperties.font = .systemFont(ofSize: 16, weight: .medium)
            config.textProperties.color = ink
            config.secondaryTextProperties.font = .systemFont(ofSize: 12, weight: .regular)
            config.secondaryTextProperties.color = ink2
            cell.contentConfiguration = config
            cell.selectionStyle = .default
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        let m = marks[indexPath.row]
        let isAdded = m.key.hasPrefix("ADD|")
        var config = UIListContentConfiguration.subtitleCell()
        config.text = "\(m.value) · \(m.subject.isEmpty ? "Предмет" : m.subject)"
        config.textProperties.font = .systemFont(ofSize: 16, weight: .semibold)
        config.textProperties.color = m.removed ? ink2 : ink
        var sub = [m.date]
        if !m.kind.isEmpty { sub.append(m.kind) }
        if isAdded { sub.append("добавлено вами") }
        if m.removed { sub.append("скрыта из дневника — нажмите, чтобы вернуть") }
        config.secondaryText = sub.filter { !$0.isEmpty }.joined(separator: " · ")
        config.secondaryTextProperties.font = .systemFont(ofSize: 12, weight: .regular)
        config.secondaryTextProperties.color = m.removed ? .systemOrange : ink2
        cell.contentConfiguration = config

        let badge = UILabel()
        badge.text = m.removed ? "↩︎" : (isAdded ? "✎" : "✕")
        badge.font = .systemFont(ofSize: 17, weight: .semibold)
        badge.textColor = m.removed ? .systemGreen : (isAdded ? accent : .systemRed)
        badge.sizeToFit()
        cell.accessoryView = badge
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if selected == nil {
            let st = filteredStudents[indexPath.row]
            selected = st
            Haptics.trigger("selection")
            if searchActive {
                searchActive = false
                searchBar.isHidden = true
                searchBar.resignFirstResponder()
                searchBar.text = ""
                searchToggle.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
                emptyLabel.isHidden = true
            }
            headerLabel.text = "\(st.name) · загрузка…"
            table.isHidden = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.table.isHidden = false
                self?.selectedMarks()
            }
            return
        }
        guard let sel = selected, indexPath.row < subjects.count || indexPath.row < marks.count else { return }
        if indexPath.section == 0 {
            guard indexPath.row < subjects.count else { return }
            Haptics.trigger("selection")
            openSubjectActions(subjects[indexPath.row], personId: sel.id)
            return
        }
        guard indexPath.row < marks.count else { return }
        let m = marks[indexPath.row]
        let store = OverrideStore.shared
        if m.key.hasPrefix("ADD|") {
            let id = String(m.key.dropFirst(4))
            store.removeAdded(personId: sel.id, id: id)
        } else if m.removed {
            store.restoreMark(personId: sel.id, key: m.key)
        } else {
            store.removeMark(personId: sel.id, key: m.key)
        }
        Haptics.trigger("selection")
        webController?.pushOverrides()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.selectedMarks()
        }
    }
}

/// Лист «Добавить оценку»: предмет, оценка 2–5, тип работы.
final class AddMarkViewController: UIViewController, UIPickerViewDataSource, UIPickerViewDelegate {
    let student: AdminOverridesViewController.Student
    let subjects: [AdminOverridesViewController.Subj]
    let accent: UIColor
    var onAdd: ((AdminOverridesViewController.Subj, String, String) -> Void)?

    private let picker = UIPickerView()
    private let valueControl = UISegmentedControl(items: ["2", "3", "4", "5"])
    private let kindControl = UISegmentedControl(items: ["Ответ на уроке", "Контрольная", "Домашняя"])
    private var chosenSubjectIndex = 0
    private var chosenValue = "5"
    private var chosenKind = "Ответ на уроке"

    init(student: AdminOverridesViewController.Student, subjects: [AdminOverridesViewController.Subj], accent: UIColor) {
        self.student = student
        self.subjects = subjects
        self.accent = accent
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Новая оценка · \(student.name)"
        overrideUserInterfaceStyle = .unspecified
        view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Добавить", style: .done, target: self, action: #selector(addTapped))
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Отмена", style: .plain, target: self, action: #selector(cancelTapped))

        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.dataSource = self
        picker.delegate = self

        valueControl.translatesAutoresizingMaskIntoConstraints = false
        valueControl.selectedSegmentIndex = 3
        valueControl.addTarget(self, action: #selector(valueChanged), for: .valueChanged)

        kindControl.translatesAutoresizingMaskIntoConstraints = false
        kindControl.selectedSegmentIndex = 0
        kindControl.addTarget(self, action: #selector(kindChanged), for: .valueChanged)

        let valueLabel = UILabel()
        valueLabel.text = "Оценка"
        valueLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        valueLabel.textColor = .secondaryLabel

        let kindLabel = UILabel()
        kindLabel.text = "Тип работы"
        kindLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        kindLabel.textColor = .secondaryLabel

        let stack = UIStackView(arrangedSubviews: [picker, valueLabel, valueControl, kindLabel, kindControl])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(14, after: picker)
        stack.setCustomSpacing(16, after: valueControl)
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            picker.heightAnchor.constraint(equalToConstant: 120),
        ])
        if let first = subjects.first {
            chosenSubjectIndex = 0
            _ = first
        }
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int { subjects.count }
    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        let s = subjects[row]
        if let avg = s.avg {
            return "\(s.name) — \(String(format: "%.2f", avg).replacingOccurrences(of: ".", with: ","))"
        }
        return s.name
    }
    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        chosenSubjectIndex = row
    }

    @objc private func valueChanged() {
        let values = ["2", "3", "4", "5"]
        let idx = valueControl.selectedSegmentIndex
        if idx >= 0 && idx < values.count { chosenValue = values[idx] }
    }

    @objc private func kindChanged() {
        let kinds = ["Ответ на уроке", "Контрольная", "Домашняя"]
        let idx = kindControl.selectedSegmentIndex
        if idx >= 0 && idx < kinds.count { chosenKind = kinds[idx] }
    }

    @objc private func addTapped() {
        guard chosenSubjectIndex >= 0, chosenSubjectIndex < subjects.count else { return }
        let subject = subjects[chosenSubjectIndex]
        onAdd?(subject, chosenValue, chosenKind)
        dismiss(animated: true)
    }

    @objc private func cancelTapped() {
        dismiss(animated: true)
    }
}
