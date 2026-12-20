# MyShikiPlayer

Нативное macOS-приложение для просмотра аниме с каталогом [Shikimori](https://shikimori.one) и видео [Kodik](https://kodik.cc) и [Anime365](https://smotret-anime.org/). Написано на Swift / SwiftUI.

![MyShikiPlayer — раздел поиска](screenshots/screenshot_01.webp)

## Возможности

- **Вход через Shikimori.** Приложение автоматически обновляет токен OAuth.
- **Каталог.** Фильтруйте аниме по году, жанру, типу, рейтингу и статусу.
- **Поиск.** Нажмите `⌘K`, чтобы открыть раздел поиска. Выберите недавний запрос или введите новый и уточните результаты фильтрами каталога.
- **Онгоинги.** Смотрите расписание выхода серий в календаре и проверяйте свежие релизы.
- **Мои списки и история.** Приложение сохраняет историю просмотра и синхронизирует статусы, оценки и число просмотренных серий с Shikimori.
- **Навигация.** При возврате из карточки аниме список сохраняет позицию прокрутки.
- **Перевод.** В карточке аниме откройте «Перевод», выберите студию и нажмите «Смотреть эпизод». Если для серии доступны Kodik и Anime365, в карточке и плеере появятся вкладки сервисов. Для Anime365 нужна активная подписка. Смена вкладки только фильтрует список. Первым идёт язык интерфейса, студии внутри каждой группы отсортированы по алфавиту.
- **Плеер.** Меняйте перевод в нижней панели. Плеер сохраняет позицию, скорость, паузу и качество, если оно доступно. При разном монтаже сцена на той же секунде может отличаться.
- **Следующая серия.** Приложение запоминает перевод для этого аниме. Если перевод недоступен, плеер предложит другие варианты и оставит текущую серию открытой.
- **Другие переводы.** Кнопка рядом с заголовком «Эпизоды» открывает Shikicinema. Здесь можно выбрать Anime365 ещё до подключения подписки. Если в основном меню нет переводов, кнопка появится под названием аниме. При просмотре в браузере отмечайте просмотренные серии вручную.
- **Автопропуск.** В настройках можно включить пропуск опенинга и эндинга для серий, где Kodik передаёт тайм-коды.
- **Субтитры.** Выберите язык и сохраните оформление студии или настройте свой стиль.
- **Лента.** Следите за активностью друзей и читайте обсуждения. В комментариях доступны изображения, цитаты и раскрываемые спойлеры.
- **Темы.** Выберите одну из четырёх тем или включите автоматическую смену темы по настройкам macOS.
- **Домены.** В настройках можно изменить домены Shikimori и Kodik или выбрать готовый вариант для API Kodik.

## Как подключить видео Anime365

1. Откройте «Настройки → Видео Anime365 → Подключить или проверить подписку». [Войдите на сайт](https://smotret-anime.org/users/login). Если у вас нет подписки, [оформите её на Anime365](https://smotret-anime.org/support).
2. Нажмите «Получить токен на Anime365». Скопируйте ответ сайта целиком или только токен.
3. Вставьте его в защищённое поле и нажмите «Проверить и сохранить».

Если вы ещё не подключили Anime365 или подписка закончилась, при запуске видео приложение откроет раздел «Видео Anime365». Нажмите «Проверить и смотреть». После успешной проверки плеер откроет выбранную серию с тем же переводом.

Если токен уже сохранён, нажмите «Проверить подписку» в настройках видео. Чтобы подключить другой аккаунт, нажмите «Сменить токен». Приложение заменит токен только после успешной проверки. Кнопка «Отключить на этом Mac» удаляет локальный токен. Подписка на сайте продолжает действовать.

Держите токен в секрете. Не добавляйте личные токены в сборку или исходный код.

## Требования

Для запуска нужна **macOS 26.4 или новее**.

### Для сборки из исходников

- Xcode с SDK macOS 26.4 или новее
- Аккаунт разработчика Shikimori для получения OAuth `client_id` / `client_secret`
- Токен Kodik `/search` API (выдаётся партнёрам сервиса)

## Установка из исходников

```bash
git clone https://github.com/korenskoy/MyShikiPlayer.git
cd MyShikiPlayer
```

### 1. Настроить секреты

Создать `Configuration/Secrets.xcconfig` из примера:

```bash
cp Configuration/Secrets.example.xcconfig Configuration/Secrets.xcconfig
```

Заполнить:

```
SHIKIMORI_CLIENT_ID = <ваш OAuth client_id>
SHIKIMORI_CLIENT_SECRET = <ваш OAuth client_secret>
SHIKIMORI_REDIRECT_URI = myshikiplayer:/$()/oauth
KODIK_API_TOKEN = <ваш токен Kodik>
```

OAuth-приложение регистрируется в [личном кабинете Shikimori](https://shikimori.one/oauth/applications). В поле `Redirect URI` указать `myshikiplayer://oauth` (схема описана в `Configuration/OAuthURLTypes.plist`). Запрашиваемые scope: `user_rates topics comments`.

### 2. (Опционально) Подпись для локальной сборки

```bash
cp Configuration/Local.example.xcconfig Configuration/Local.xcconfig
# Указать DEVELOPMENT_TEAM = <ваш Apple Team ID> либо оставить пустым для "Sign to Run Locally"
```

### 3. Собрать и запустить

```bash
xed MyShikiPlayer.xcodeproj
# Запуск Cmd+R в Xcode
```

или из CLI:

```bash
xcodebuild -project MyShikiPlayer.xcodeproj \
  -scheme MyShikiPlayer \
  -configuration Debug \
  -destination 'platform=macOS' build
```

### 4. Сборка релизного DMG

```bash
./scripts/build-dmg.sh
```

Скрипт инкрементит `CURRENT_PROJECT_VERSION` в `Configuration/Version.xcconfig`, делает Release-сборку и упаковывает подписанный DMG в `build/`.

## Структура проекта

```
MyShikiPlayer/
├── Shikimori/         # API/auth-клиенты (REST, GraphQL, OAuth, retry, конфигурация)
├── Sources/KodikSdk/  # Kodik /search клиент, /ftor резолвер, классификация ошибок
├── Sources/Shikicinema/ # Каталог переводов и проверка ссылок для браузера
├── Sources/Anime365Adapter.swift # Выбранный перевод и проверка соответствия серии
├── Sources/           # Адаптеры провайдеров и выбор источника видео
├── Player/            # AVPlayer engine, координаторы prefetch/resume/stream
├── Subtitles/        # Субтитры и их оформление
├── Search/           # Раздел поиска, история запросов и подсказки
├── Ongoings/         # Календарь и свежие релизы
├── Schedule/         # Расписание выхода серий
├── AnimeDetails/      # Страница тайтла, эпизоды, выбор студии, скриншоты
├── Library/           # Список тайтлов, фильтрация, пагинация, кэш на диск
├── Catalog/, Home/, Explore/, History/, Profile/, Social/, Settings/, Filters/
├── Repositories/      # Слой кэширования (TTL + дисковые JSON-бэкапы)
├── Progress/          # WatchProgressStore + WatchHistoryStore
├── DesignSystem/      # Темы, цвета, типография, общие компоненты
└── UI/, AppShell/     # Навигация, окно, тулбар, оверлеи

Configuration/         # xcconfig-файлы (хосты, версии, секреты)
scripts/               # lint.sh, build-dmg.sh
MyShikiPlayerTests/    # XCTest (юнит + декодинг + HTTP-моки)
MyShikiPlayerUITests/  # UI smoke + launch performance
```

## Архитектура

- **Многослойность**: API → Repositories → ViewModels (фасады) → SwiftUI views.
- **Координаторы плеера**: `PrefetchCoordinator`, `ResumeCoordinator`, `StreamSelector` вынесены из `PlaybackSession`, который остаётся фасадом для UI-стабильности.
- **Авторизация**: `ShikimoriAuthController` хранит сессию в Keychain. На 401/403 от refresh не чистит хранилище — выставляет `requiresReauth`, UI показывает баннер. Только явный `signOut()` очищает сессию.
- **Кэши**: `PersonalCacheCleaner.purge()` дропает все персональные данные (history, library, profile, social) при `requiresReauth` и `signOut()`. Kodik-токен и UI-настройки сохраняются.
- **Ошибки источников**: `KodikSourceError {auth, banned, transient(status:), parse, network}` маппится в `PlayerError`. Транзиентные ошибки ретраятся через `RetryPolicy.withRateLimitRetry` (exponential backoff). При наличии резервных адаптеров `SourceRegistry.resolveWithFallback` пробует следующий провайдер.
- **Кастомные хосты**: `ShikimoriHostsStore` и `KodikConfiguration` берут оверрайды из `UserDefaults` (Settings → «Домены»), дефолты приходят из xcconfig.

## Roadmap

Ниже — направления, в которых проект развивается. Без жёстких сроков, в порядке приоритета внутри каждой группы.

### Социальные функции (форумы, лента, комментарии)

- **Создание и редактирование комментариев** к тайтлам и в топиках. OAuth-scope `comments` уже запрашивается, осталось довести UI и API-обвязку.
- **Голоса (votes/likes)** за комментарии и топики через `/api/v2/abuse_requests` и `/votes`.
- **Топики на странице тайтла** — список обсуждений конкретного аниме (отдельный таб в `AnimeDetailsView`), переход в `TopicDetailView`.
- **Создание новых топиков** (если scope позволит) и подписка на обновления.
- **Лента активности**: фильтры по типу события (rates / комментарии / друзья), бесконечная прокрутка, отметка прочитанного.
- **Уведомления Shikimori** (личные сообщения, ответы) — отдельный счётчик в тулбаре.

### Источники видео и плеер

- **Резервные источники.** Оценить автоматическое переключение отдельно от ручного выбора Anime365.
- **Уважение `Retry-After`** в `RetryPolicy` для Shikimori и Kodik (сейчас фиксированный exponential backoff).
- **Выбор качества по умолчанию** в Settings (1080p / auto / экономия трафика).

### Архитектура и технический долг

- **Миграция на `@Observable`**.
- **Декомпозиция `PlaybackSession`** глубже — выделить `PlayerErrorRouter` и `StudioSwitcher` (после стабилизации текущих координаторов).
- **Тесты на сетевой слой** через `MockURLProtocol`: 401/403/429/451 для Kodik и Shikimori, refresh-flow, fallback между адаптерами.
- **CI** (GitHub Actions) с матрицей `xcodebuild build` + `test` + `swiftlint` на каждый PR.

### UX

- **Локализация** (`en` в дополнение к `ru`).
- **Подсказки по названиям аниме** из Shikimori в дополнение к недавним запросам.
- **Клавиатурные шорткаты** для плеера и навигации (полный список в Settings).

## Тесты и линтер

```bash
xcodebuild test -project MyShikiPlayer.xcodeproj \
  -scheme MyShikiPlayer \
  -destination 'platform=macOS'

./scripts/lint.sh        # проверка
./scripts/lint.sh --fix  # авто-фикс
```

## Дисклеймер

Это **неофициальный** клиент. Проект не аффилирован с Shikimori, Kodik или какими-либо правообладателями. Используются публичные API сервисов. Контент предоставляется самими сервисами; приложение лишь отображает то, что они отдают по своим протоколам. Используйте на свой риск и в соответствии с условиями сервисов.

## Благодарности

- [Shikimori](https://shikimori.one) — каталог, OAuth и социальные функции.
- [Kodik](https://kodik.cc) — источник видео.
- [Shikicinema](https://smarthard.net/docs/swagger/) — архив ссылок на переводы.
- [Anime365](https://smotret-anime.org/) — видео по подписке.

## Лицензия

[MIT](LICENSE)
