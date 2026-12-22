# Дневник — iOS (IPA)

## Что это
Нативная обёртка над https://dnevnik.gymcontrol.workers.dev/ на WKWebView.
Внутри — тот же сайт: Liquid Glass, переходы, чаты, итоговые, уведомления.

## Сборка IPA без Mac (через GitHub Actions)
1. Создай репозиторий на GitHub и загрузи туда содержимое папки `ios/`.
2. Открой Actions -> "Build iOS IPA" -> Run workflow.
3. После сборки скачай артефакт `Dnevnik-unsigned-ipa` — это `Dnevnik-unsigned.ipa`.

## Установка на iPhone
Unsigned IPA нельзя просто установить с компьютера:
- **AltStore / Sideloadly / TrollStore** — залей IPA на телефон (нужен Apple ID для подписи).
- **Xcode на Mac** — открой `Dnevnik.xcodeproj`, выбери свою команду (Team) и устройство, Run.
  Для этого нужно изменить Bundle Identifier на свой (сейчас `com.dnevnik.gymcontrol`) и
  выбрать Personal Team.

## Если нужен подписанный IPA
В GitHub Actions добавь секреты: `P12_BASE64`, `P12_PASSWORD`, `PROVISIONING_PROFILE_BASE64`,
`TEAM_ID`, `BUNDLE_ID` и шаг подписи через `fastlane`/`xcodebuild -exportArchive`.
Без этого собирается только unsigned IPA.

## Настройки
- Точка входа: `AppDelegate.swift` — `startURL` (сайт).
- Разрешения и отображение: `Dnevnik/Info.plist`.
- Иконка: `Dnevnik/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`.