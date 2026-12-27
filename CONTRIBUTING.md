# Сборка и устройство

## Сборка

- Нужны macOS и Xcode 26 или новее с поддержкой tvOS (Xcode → Settings → Components). Приложение работает на tvOS 26 и новее.
- Проект `VideoLib.xcodeproj`, схема `VideoLib`. `VideoLib` — внутреннее имя, приложение называется «КиноЗал» (`KinoZal.app`, bundle id `com.kinozal.tv`).
- Тесты и сборка для симулятора: `bash scripts/check.sh`. GitHub запускает её для каждого pull request.
- На приставку: в Xcode выберите свою команду в Signing & Capabilities, свою Apple TV и нажмите ⌘R. С бесплатным аккаунтом приложение работает 7 дней.

## Как устроен код

- Swift 6, SwiftUI, [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture).
- `VideoLib/Core`, `Data`, `Domain` перенесены из kinozal-macos: адрес сайта, запросы, разбор страниц, модели, история, MyShows. Исправили там ошибку в общем коде — перенесите исправление и сюда.
- `VideoLib/Presentations` — экраны, сделаны заново для пульта. Редьюсеры (`*Feature.swift`) почти те же, что в kinozal-macos.
- `Presentations/Player` — системный `AVPlayerViewController`; `PlayerModel` открывает потоки, переключает серии и озвучки и сообщает, где остановились.
- Общая история: `SyncJournal.swift` — правила, `SyncFile.swift` — файлы на Диске и их шифрование, `YandexDisk.swift` — вход и запросы, `HistorySync.swift` — сам обмен. Номер приложения на oauth.yandex.ru в код не попадает, его дают при сборке: `xcodebuild … YANDEX_CLIENT_ID=…`. Без него подключить Диск нельзя.
- Загрузок, автообновления и трейлеров YouTube нет.

## Правила

- **Никаких адресов сайта в коде, коммитах и скриншотах.** По умолчанию стоит заглушка `https://example.invalid/`.
- Никакой аналитики и трекеров.
- Тексты интерфейса — на русском.
- Система может очистить файлы приложения на приставке (`Const.dataFolder`), пока оно закрыто: только там ничего важного не хранить. Сейчас там журнал просмотров, при включённой синхронизации он вернётся с Яндекс Диска; токен MyShows, доступ к Диску и ключ истории — в связке ключей.
