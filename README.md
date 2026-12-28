# Дневник — iOS (IPA)

Нативная обёртка над **https://dnevnik.gymcontrol.workers.dev/** на `WKWebView`.
Короткий адрес сайта — **https://dnevnic.pages.dev** (открывается и внутри приложения).
Внутри — тот же сайт: Liquid Glass, переходы, чаты, итоговые, уведомления.
Версия 1.7.1 (build 9), iPhone, iOS 16+.

**Новое в 1.7.1**
- **Короткий адрес `dnevnic.pages.dev`** добавлен в `SitePolicy.allowedHosts`: ссылки на
  него открываются внутри приложения, а не в Safari. Стартовый адрес прежний
  (`dnevnik.gymcontrol.workers.dev`), поэтому вход и настройки у существующих
  пользователей сохраняются.

**Новое в 1.7.0**
- **Dynamic Island / Live Activity «Текущий урок».** Когда в приложении идёт урок и вы
  сворачиваете Дневник, расписание плавно «перетекает» в Dynamic Island:
  - компактный вид — эмодзи + предмет + номер урока в дне (`№3`);
  - развёрнутый вид (долгое нажатие) — слева эмодзи, посередине название предмета,
    «Урок №3 из 7», учитель и кабинет, справа средневзвешенный балл по предмету;
    внизу — учитель, кабинет и обратный отсчёт до конца урока;
  - на экране блокировки — та же карточка с полосой прогресса урока;
  - простое нажатие открывает приложение на главной странице (`dnevnik://home`).
- Кабинеты считаются на сайте (`DN.live` в `public/js/core.js`) по правилам гимназии №2
  для 10-х классов; для других школ/параллелей и нераспознанных предметов — `555`.
- В `Info.plist` добавлены `NSSupportsLiveActivities` и схема `dnevnik://`,
  в проект — расширение `DnevnikWidget` (WidgetKit, iOS 16.1+) и
  `LiveActivityController` (ActivityKit, `if #available(iOS 16.1, *)`).
- Ограничение: ActivityKit не умеет запускать и переключать уроки, пока приложение
  приостановлено системой, без push-уведомлений от сервера. Поэтому активность
  стартует в момент выхода из приложения во время урока, закрывается в конце урока
  (пока процесс жив в фоне — точно, иначе помечается устаревшей и снимается при
  следующем открытии/выходе в фон), а при возврате в приложение закрывается сразу.
- Сайт 3.4.0 — SPA: все разделы (`home`, `diary`, `stats`, `rating`, `chats`, `profile`)
  загружаются один раз при запуске, переходы мгновенные и без сети.

**Версия 1.6.0 (build 7)**
- Блокировка при запуске: приложение открывается только после Face ID / Touch ID
  (при отказе или недоступности биометрии — по коду-паролю устройства,
  `LAContext.evaluatePolicy(.deviceOwnerAuthentication)`). Пока идёт проверка,
  веб-страница скрыта за непрозрачным экраном блокировки; при отмене или ошибке
  остаётся кнопка «Разблокировать». Если на устройстве вообще не задан код-пароль,
  приложение не запирается навсегда и открывается сразу.
- `NSFaceIDUsageDescription` добавлен в `Info.plist` (системное пояснение Face ID).

**Версия 1.5.0 (build 6)**
- «Потянуть вниз для обновления» внутри приложения отключено (`UIRefreshControl`
  удалён): случайно перезагрузить страницу свайпом больше нельзя, данные
  обновляются в фоне без перезагрузки.
- Быстрый запуск: экран запуска уходит сразу после первой отрисовки страницы,
  а аварийный фолбэк сокращён до 2.4 с — от нажатия на иконку до рабочего экрана
  не больше ~3 секунд.
- Уведомления о новых оценках приходят внутри приложения карточкой-баннером, а
  при включённых уведомлениях — ещё и системным баннером iOS; окно с предложением
  включить уведомления показывается только при запуске.

**Версия 1.4.0 (build 5)**
- Экран запуска больше не исчезает по таймеру: после сборки логотипа запускается
  бесшовный цикл (дыхание масштаба, покачивание, орбита и пульс-кольца) и длится,
  пока страница реально не отрисуется. Сайт шлёт `ready` через JS-мост, а на случай
  молчания есть 5-секундный фолбэк; при ошибке загрузки экран запуска уходит сразу.
- Высота верхней safe-area (Dynamic Island / статус-бар) передаётся в сайт
  (`--dn-safe-top`), поэтому шапка и контент больше не заезжают под системные элементы.
- Reduce Motion: статичный логотип без цикла, но тоже до готовности страницы.

- Репозиторий: <https://github.com/kirya2257/dnevnik-ios>
- Последняя сборка IPA: <https://github.com/kirya2257/dnevnik-ios/releases/latest/download/Dnevnik-unsigned.ipa>

---

## Структура проекта

```
ios/
├── .github/workflows/build-ipa.yml   # сборка unsigned IPA на macOS-раннере GitHub Actions
├── .gitignore
├── Dnevnik.xcodeproj/                # проект Xcode (pbxproj + общая схема Dnevnik)
├── Dnevnik/
│   ├── AppDelegate.swift             # запуск, делегат уведомлений (баннеры, переход по тапу)
│   ├── SceneDelegate.swift           # окно сцены и корневой экран
│   ├── SitePolicy.swift              # адрес сайта, список «внутренних» доменов, цвета
│   ├── WebViewController.swift       # WKWebView, прогресс, ошибки сети, темы, попапы, диалоги, блокировка Face ID / код-пароль
│   ├── PopupViewController.swift     # окно входа VK ID / Mail.ru (window.opener работает)
│   ├── LaunchAnimation.swift         # анимация запуска (сборка логотипа) и CoreHaptics-отклики
│   ├── NativeBridge.swift            # JS-мост: уведомления, тема, тактильный отклик, OAuth-токен, расписание для Dynamic Island
│   ├── LessonActivityAttributes.swift # общие атрибуты Live Activity (входит и в виджет)
│   ├── LiveActivityController.swift  # запуск/обновление/завершение Live Activity «Текущий урок»
│   ├── Info.plist                    # манифест приложения (сцены, ATS, запуск, ориентация, Live Activities, схема dnevnik://)
│   └── Assets.xcassets/              # иконка, AccentColor, LaunchBackground (светлая/тёмная)
├── DnevnikWidget/                    # расширение-виджет: Dynamic Island, экран блокировки, Live Activity
│   ├── LessonActivityWidget.swift    # ActivityConfiguration: компактный/минимальный/развёрнутый вид и карточка блокировки
│   └── Info.plist                    # точка расширения com.apple.widgetkit-extension
├── AppIcon-1024.png                  # исходник иконки (копия; в сборке используется из каталога)
└── README.md
```

Приложение — «тонкий» клиент: почти вся логика (кэш, запросы к API Дневник.ру, темы,
чат, уведомления) живёт на сайте и в Service Worker. Задача iOS-обёртки — быстро
показать сайт, не мешать ему и дать нативные возможности там, где `WKWebView` их не
умеет.

---

## Что оптимизировано и исправлено

**Скорость и стабильность**
- Убран retain-cycle: старый `WKUserContentController` удерживал контроллер через
  `WKScriptMessageHandler`, поэтому экран никогда не освобождался. Теперь мост
  зарегистрирован через `WKScriptMessageHandlerWithReply` с `.page`-миром, а все
  замыкания — `[weak self]`.
- Наблюдение за загрузкой переведено с ручного KVO (`observeValue`, легко забыть
  снять) на `NSKeyValueObservation`, который живёт ровно столько, сколько нужно.
- Убран лишний `viewDidAppear`, упрощены слои представления: веб-вью занимает весь
  экран (`contentInsetAdjustmentBehavior = .never`), сайт сам рисует фон под
  safe-area, поэтому нет двойных отступов и лишних перерасчётов layout.
- Если iOS убьёт web-процесс под давлением памяти (`webViewWebContentProcessDidTerminate`),
  приложение само перезагрузит страницу, а не покажет пустой экран.
- Прогресс-бар не мелькает: показывается только во время навигации и плавно
  скрывается по завершении; `UIProgressView` вынесен в отдельный слой.

**Нативная навигация и ссылки**
- Ссылки `target="_blank"` и `window.open()` разбираются правильно:
  - страницы Дневника и его провайдеров входа открываются внутри;
  - Telegram (`t.me`) открывается в приложении Telegram (раньше `t.me` был в списке
    «внутренних» и открывался веб-страницей внутри обёртки);
  - внешние ссылки (например, домашние задания) уходят в Safari;
  - `mailto:`, `tel:` и другие схемы открываются системой.
- **Вход через Дневник.ру / Госуслуги стал бесшовным.** OAuth идёт без
  `redirect_uri`, поэтому после «Разрешить» Дневник.ру открывает
  `login.dnevnik.ru/oauth2/Authorization/Result#access_token=…`. Внедрённый в
  `NativeBridge.documentStartScript` перехватчик замечает `access_token` во
  фрагменте (в том числе при `hashchange`) и передаёт его нативу; контроллер
  открывает `callback.html#access_token=…`, сайт проверяет `state`, сохраняет
  токен и сразу показывает дневник. Ручной путь «Получить токен вручную» в
  приложении тоже возвращает в аккаунт автоматически.
- Попапы входа **VK ID / Mail.ru** теперь настоящие: под `window.open()` создаётся
  дочерний `WKWebView` с конфигурацией WebKit и показывается шторкой, поэтому
  `window.opener` и `postMessage` работают, а `window.close()` с callback-страницы
  сам закрывает окно. Раньше новые окна грузились в основной вьюер, ломая `opener`.
- Диалоги `alert` / `confirm` / `prompt` из JS показываются нативными окнами.
- iframe-ы (виджет VK ID, ESIA, капча) больше не перехватываются проверкой доменов.
- Отменённые навигации (редиректы, скачивания, смена политики) не считаются ошибкой.

**Ошибки сети**
- Добавлен полноэкранный экран «Нет подключения / Не удалось открыть страницу» с
  кнопкой «Повторить». Раньше при обрыве сети просто исчезал прогресс-бар и
  оставался пустой экран.

**Анимация запуска и тактильный отклик**
- При холодном старте поверх окна проигрывается отдельная анимация: шесть деталей
  логотипа (синяя «D» и пять разноцветных пальцев) слетаются из сторон, пружинно
  собираются в ладонь, логотип мягко «вдыхает» и экран растворяется (около 1,4 с;
  сайт всё это время уже грузится под ним). При включённом Reduce Motion детали
  показываются сразу с плавным появлением.
- Касания синхронизированы со сборкой: CoreHaptics-паттерн даёт тихие «щелчки» в
  момент приземления каждой детали и мягкое завершение, когда логотип собран.
- При открытии мини-окошка (модалки на сайте: распределение оценок, оценки по
  предмету и т. п.) сайт вызывает `window.DnevnikNative.haptic('popup')`, а при
  открытии нативного попапа входа `presentPopup` вызывается `Haptics.popupOpen()` —
  короткий мягкий двойной отклик. Без Taptic Engine используется
  `UIImpactFeedbackGenerator`.
- Новые файлы в `Assets.xcassets`: `LaunchPieceBlue/Orange/Yellow/Green/Cyan/Purple`
  — прозрачные детали логотипа, вырезанные из `AppIcon-1024.png`.

**Темы и внешний вид**
- Статус-бар и фон нативного слоя синхронизируются с темой сайта: JS сообщает о
  смене `data-theme` / `meta[theme-color]`, приложение меняет `preferredStatusBarStyle`,
  `overrideUserInterfaceStyle` и фон (включая экран ошибки).
- `LaunchBackground` теперь поддерживает тёмную тему (`#060a12`), как и сайт, поэтому
  запуск без белой вспышки и в тёмной теме.
- `AccentColor` подключён к проекту (`ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME`).
- Отключён предпросмотр ссылок по долгому нажатию (`allowsLinkPreview = false`) —
  меньше лишних действий и случайных загрузок.

**Уведомления о новых оценках (главное новое)**
- В `WKWebView` нет Web Notifications (`Notification` отсутствует), поэтому на сайте
  в обёртке переключатель «Уведомления о новых оценках» раньше писал «браузер не
  поддерживает».
- Внедрён лёгкий JS-полифил: `Notification.permission`,
  `Notification.requestPermission()` и показ уведомления идут через нативный мост в
  `UNUserNotificationCenter`; `ServiceWorkerRegistration.showNotification` тоже
  перенаправляется в натив. Если в сборке `WKWebView` нет `navigator.serviceWorker`,
  подставляется минимальная заглушка (она нужна сайту только для уведомлений).
- Разрешение спрашивается системным диалогом iOS; при включённом переключателе сайт
  сам проверяет новые оценки (при открытии, при возврате на вкладку и раз в 5 минут,
  пока приложение активно) и присылает нативные баннеры даже в foreground.
- Тап по уведомлению открывает нужный экран: `index.html?mark=5&subject=...` —
  сайт сам показывает окно оценки.
- Ограничение то же, что и у сайта: проверка идёт в JS, поэтому при полностью
  закрытом приложении локальные уведомления не приходят (для этого у сайта есть
  Telegram-бот).

**Проект и сборка**
- Проект переведён на современный жизненный цикл сцен (`SceneDelegate`,
  `UIApplicationSceneManifest`) — это требование актуальных SDK iOS и заодно
  правильное восстановление окна.
- Версия использует `$(MARKETING_VERSION)` / `$(CURRENT_PROJECT_VERSION)` из
  настроек сборки; схема `Dnevnik` дополнена действиями Archive / Profile / Analyze.
- Workflow собирает Release-сборку, проверяет содержимое IPA, кладёт артефакт и
  автоматически обновляет релиз `ios-latest` с постоянной ссылкой на скачивание.

---

## Сборка IPA

Собрать `.ipa` можно только на macOS с Xcode. В этом проекте сборка настроена в
GitHub Actions: репозиторий **https://github.com/kirya2257/dnevnik-ios** после
каждого пуша в `main` автоматически собирает `Dnevnik-unsigned.ipa` на
macOS-раннере (бесплатно для публичных репозиториев).

### Готовый IPA

- **Releases → «Дневник iOS — последняя сборка»** → `Dnevnik-unsigned.ipa`.
- Постоянная прямая ссылка (можно открыть прямо в Safari на iPhone):
  **https://github.com/kirya2257/dnevnik-ios/releases/latest/download/Dnevnik-unsigned.ipa**
- **Actions → последний запуск → Artifacts → `Dnevnik-unsigned-ipa`** (ZIP с IPA
  внутри, хранится 30 дней).

Это **unsigned** IPA: его нельзя установить простым нажатием, но AltStore / Sideloadly
сами подпишут его вашим Apple ID.

### Как пересобрать после изменений

```powershell
cd C:\Users\kiryvoid\DnevnikApp\ios
C:\Users\kiryvoid\tools\git\cmd\git.exe add -A
C:\Users\kiryvoid\tools\git\cmd\git.exe commit -m "Описание изменений"
C:\Users\kiryvoid\tools\git\cmd\git.exe push
```

- Пуш в `main` запускает workflow автоматически. Вручную: **Actions → Build iOS IPA →
  Run workflow → Run workflow**. В диалоге можно выбрать образ раннера в поле
  `runner` (по умолчанию `macos-15-intel`; альтернативы: `macos-26-intel`,
  `macos-15`, `macos-26`, `macos-latest`, `xcode-27`).
- Сборка занимает 2–4 минуты. Шаги: checkout → `xcodebuild` (Release, iphoneos,
  без подписи) → упаковка `Payload/` в `Dnevnik-unsigned.ipa` → артефакт → обновление
  релиза `ios-latest`.
- Git и GitHub CLI лежат в `C:\Users\kiryvoid\tools\git\cmd\git.exe` и
  `C:\Users\kiryvoid\tools\gh\gh.exe` (в PATH не добавлены). Для команд `gh` удобно
  сначала выполнить `$env:PATH = "C:\Users\kiryvoid\tools\git\cmd;$env:PATH"`.
  Если `gh` отказывается пушить `.github/workflows/*` — добавьте разрешение:
  `C:\Users\kiryvoid\tools\gh\gh.exe auth refresh -h github.com -s workflow`.

---

## Установка на iPhone (AltStore)

Понадобится: iPhone на iOS 16+, Windows-ПК с запущенным AltServer (AltStore Classic)
и бесплатный Apple ID.

1. **AltStore на iPhone.** Скачайте AltServer с <https://altstore.io> на ПК,
   установите iCloud и iTunes для Windows, подключите iPhone кабелем (или по Wi-Fi в
   той же сети), запустите AltServer → иконка в трее → **Install AltStore → ваш
   iPhone**, введите Apple ID. На iPhone: **Настройки → Основные → VPN и управление
   устройством → Доверять разработчику**.
2. **Режим разработчика (iOS 16+).** На iPhone: **Настройки → Конфиденциальность и
   безопасность → Режим разработчика → включить → перезагрузить**.
3. **Скачайте IPA на iPhone.** Откройте ссылку на релиз (или прямую ссылку выше) в
   Safari на iPhone → скачайте `Dnevnik-unsigned.ipa` (файл попадёт в «Файлы» →
   «Загрузки»). Альтернатива: скачать на ПК и перекинуть на телефон (iCloud Drive,
   облако, Telegram «Избранное»).
4. **Установите.** На iPhone откройте **AltStore → My Apps → «+»** (справа сверху)
   → выберите `Dnevnik-unsigned.ipa` из «Файлов». Или в «Файлах» нажмите на IPA →
   «Поделиться» → **AltStore** (или «Открыть в AltStore»). AltStore подпишет и
   установит приложение; AltServer на ПК в этот момент должен быть запущен, а iPhone —
   в той же Wi-Fi сети или подключён кабелем.
5. **Запустите «Дневник»** с домашнего экрана. Если iOS попросит подтвердить
   разработчика — снова **Настройки → Основные → VPN и управление устройством →
   Доверять**.

Важно:
- **Срок действия бесплатного Apple ID — 7 дней.** Пока запущен AltServer, AltStore
  обновляет приложения в фоне (AltStore → Settings → Background Refresh). После
  истечения просто нажмите Refresh в My Apps.
- На бесплатном Apple ID одновременно можно подписать не больше 3 приложений и
  10 App ID в неделю.
- Bundle ID приложения — `com.dnevnik.gymcontrol`. Если на телефоне уже стоит
  сборка с таким же ID из другого источника, удалите её перед установкой; при
  обновлении через тот же AltStore новая версия встанет поверх старой.
- **Альтернатива AltStore:** Sideloadly для Windows (<https://sideloadly.io>) —
  подключить iPhone по кабелю, перетащить IPA, ввести Apple ID, Start.
- **TrollStore** (если ваша версия iOS им поддерживается) ставит unsigned IPA
  навсегда и без Apple ID — просто «Open with TrollStore».

---

## Что не удалось сделать в этой среде

- **Собрать IPA локально** — невозможно: на Windows нет Xcode и тулчейна iOS.
  Поэтому сборка вынесена в GitHub Actions (macOS-раннер) — это штатный и
  бесплатный способ получить IPA без Mac. Репозиторий опубликован:
  https://github.com/kirya2257/dnevnik-ios (публичный, чтобы IPA можно было
  скачивать на iPhone без входа в GitHub).
- **Проверить приложение на реальном iPhone/симуляторе** — в этой среде нет iOS.
  Код проверен синтаксическим разбором Swift, валидацией plist/pbxproj/YAML и
  тестами JS-моста; компиляция и сборка проверяются в GitHub Actions (лог шага
  «Build unsigned app»).
- **Получить IPA сразу** — не вышло: GitHub часами не выдавал macOS-раннер,
  задания через 15 минут отменялись с ошибкой «The job was not acquired by Runner
  of type hosted even after multiple attempts». Помог ежечасный авто-ретрай
  (`.github/workflows/retry-ipa.yml`): сборка `51672564028` успешно прошла на
  `macos-15-intel` за 7 мин 46 с, IPA опубликован в релизе `ios-latest`
  (`Dnevnik-unsigned.ipa`, 303 КБ, arm64, iOS 16+). Файл проверен: внутри
  `Payload/Dnevnik.app` с исполняемым файлом `Dnevnik`, версия 1.2.0 (build 3).
  Сам авто-ретрай после публикации IPA больше ничего не запускает и отключён в
  Actions. Если сборка снова понадобится, запускайте `Build iOS IPA` вручную.

---

## Настройки

| Что | Где |
|---|---|
| Адрес сайта | `Dnevnik/SitePolicy.swift` → `startURL` |
| Домены, открываемые внутри приложения | `Dnevnik/SitePolicy.swift` → `allowedHosts` |
| Цвета фона / акцента | `Dnevnik/SitePolicy.swift`, `Assets.xcassets` |
| Bundle ID, версия, номер сборки | `Dnevnik.xcodeproj/project.pbxproj` (`PRODUCT_BUNDLE_IDENTIFIER`, `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`) |
| Виджет / Live Activity | `DnevnikWidget/LessonActivityWidget.swift`, `Dnevnik/LiveActivityController.swift`, `Dnevnik/LessonActivityAttributes.swift` |
| Иконка | `Dnevnik/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` |
| Разрешения и сцены | `Dnevnik/Info.plist` |
| Сборка IPA | `.github/workflows/build-ipa.yml` |
| Авто-повтор сборки при нехватке macOS-раннеров | `.github/workflows/retry-ipa.yml` |

Если сайт переедет на другой домен — поменяйте `startURL` и первую строку
`allowedHosts`. Если у сайта появится новый провайдер входа — добавьте его домен в
`allowedHosts`.

## Если что-то пошло не так

- **Workflow не появился в Actions** — в репозитории нет файла
  `.github/workflows/build-ipa.yml` (скрытая папка не загрузилась). Создайте файл
  вручную через GitHub → Add file → Create new file.
- **Job отменён с «The job was not acquired by Runner of type hosted even after
  multiple attempts»** — GitHub не смог выделить macOS-раннер за 15 минут (нехватка
  мощностей у GitHub, не ошибка кода). Перезапустите сборку в **Actions → Build iOS
  IPA → Run workflow** с другим образом раннера в поле `runner` или позже. Из
  терминала:
  ```powershell
  $env:PATH = "C:\Users\kiryvoid\tools\git\cmd;$env:PATH"
  C:\Users\kiryvoid\tools\gh\gh.exe workflow run build-ipa.yml -R kirya2257/dnevnik-ios -f runner=macos-26-intel
  ```
  Следить за запуском: `gh run watch -R kirya2257/dnevnik-ios`.
- **Шаг Build упал** — откройте лог шага «Build unsigned app»: там будет конкретная
  ошибка Swift/Xcode. Пришлите лог — поправлю.
- **AltStore пишет «Unable to install» / «Could not find AltServer»** — AltServer
  должен быть запущен на ПК, телефон в той же сети (или по кабелю), на ПК
  установлены iCloud/iTunes для Windows.
- **AltStore пишет «maximum number of apps» / «free developer account»** — удалите
  лишние приложения из My Apps или подождите неделю; ограничение Apple ID.
- **Приложение вылетает сразу после запуска** — проверьте, что установлена свежая
  сборка (версия 1.3.0), и что iOS ≥ 16.
- **Не приходят уведомления при закрытом приложении** — так и задумано: локальная
  проверка работает, пока приложение активно. Для фона у сайта есть Telegram-бот
  уведомлений.

## Если нужен подписанный IPA (без AltStore)

Можно добавить в GitHub Actions подпись через секреты репозитория
(`P12_BASE64`, `P12_PASSWORD`, `PROVISIONING_PROFILE_BASE64`, `TEAM_ID`, `BUNDLE_ID`)
и экспорт через `xcodebuild -exportArchive` / `fastlane`. Для установки через AltStore
это не нужно — AltStore подписывает IPA сам.
