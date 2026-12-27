# Release Candidate — статус фазы RC (Station #66)

**Дата обновления:** 27.12.2026 · **Ветка:** `codex/station66-playtest` · **HEAD:** `70d532f`
**Коммиты фазы RC:** `e5f5bbf` (прод-безопасный `KeyframePoseSampler` + fallback для CrouchIdle и `playPairedClip`), `b589c8f` (RadioTowerStage на старте сервера), `5169386` (финиш RadioTower-раунда, `Warehouse.IsActive=false` при спуске, синхронизация Paused/G_PAUSE, QA), `d953d7d`, `11955b0`, `a65e796` (release post-holds после брифинга/role-transition), `46e07df`, `997c441`, `24e4f32` (QA: все режимы decrypt), `f27ba45` (QA: ClampOne — новый код на каждый зажим), `d0ca519`, `70d532f` (QA: переоткрытие пломбы перед каждым зажимом).

**Общий статус:** **PARTIAL** — прод-блокеры закрыты в коде (не проверены в опубликованной игре), кооп-тесты frost / lifts / roles / warehouse — все DONE (PASS) на текущем коде; контент, босс, мобилки, производительность и сквозной прогон не прогонялись.
**Гейт выхода в RC:** подтвердить прод-путь (публикация), пройти NOT RUN сценарии, права AnimationId.

Легенда: PASS · PARTIAL · FAIL · NOT RUN · BLOCKED

## 1. Сводная матрица по приоритетам (0–9)

| Приоритет | Область | Статус | Кратко |
|---|---|---|---|
| 0 | Прод-совместимость анимаций | PARTIAL | BLOCKER/HIGH закрыты в `e5f5bbf`; прод-путь не проверен (BLOCKED); права AnimationId NOT RUN |
| 1 | Целостность сцены в облаке (RadioTowerStage) | PARTIAL | `b589c8f`: строится на старте сервера; в облачном плейсе отдельно не перепроверено |
| 2 | Кооп: frost (2p) | PASS | все PASS; pump legacy SKIP; thaw 25.15–25.18 с ≤34 |
| 2 | Кооп: roles (4p) | PASS | все PASS (после перехода на `FinaleService.StartTrueCelebration`) |
| 2 | Кооп: lifts (4p) | PASS | все PASS; office-view SKIP для операторов |
| 2 | Кооп: warehouse (4p) | PASS | DONE, все PASS (цикл код→зажим ×3); итог серии: frost/lifts/roles/warehouse — DONE (PASS) |
| 3 | Одиночный Play: анимации/визуал/свет | PARTIAL | 68 кадров подтверждены; видео не снято |
| 4 | Полный бой босса, финал, новогодняя комната | NOT RUN | — |
| 5 | Контент Угорь / Маяк / Котельщик / Дом / Архив / Склад | NOT RUN | — |
| 6 | Мобильные устройства (Device Simulator) | NOT RUN | — |
| 7 | Производительность / 30-60-120 FPS / сетевые задержки | NOT RUN | — |
| 8 | Сквозной прогон (end-to-end) | NOT RUN | — |
| 9 | Видеогалерея `motion-showcase.html` | BLOCKED | `video_capture` даёт статичный ролик в этом окружении |
| — | Статика кода (stylua/selene/diff) | PASS | на каждом коммите |

## 2. Прод-совместимость (аудит по докам Roblox)

| Сценарий | Условия | Игроков | Результат | Измерения/детали | Доказательства | Дефекты | Исправления | Повторный тест |
|---|---|---|---|---|---|---|---|---|
| CrouchIdle через `AnimationClipProvider:RegisterAnimationClip` | Прод, `ArchiveMinigameController.luau` | — | PASS (код) / BLOCKED (прод) | Studio-only temp ID в проде не работает | Аудит доков Roblox | BLOCKER | `KeyframePoseSampler.luau` + прод-fallback сэмплинг; Studio-путь сохранён (`e5f5bbf`) | NOT RUN — не-Studio путь в опубликованной игре не проверялся |
| `CombatFeedbackController.playPairedClip` | Прод, RegisterAnimationClip | — | PASS (код) / BLOCKED (прод) | — | Аудит доков | HIGH | Прод-fallback (`e5f5bbf`) | NOT RUN — как выше |
| Права/наличие AnimationId `126304081496018` (CrouchIdle), `81472280034899` (CrouchWalk) | universe 10778528190 | — | NOT RUN | `ReplicatedStorage.ArchivePlayerAnimations` содержит Animation с этими id (Studio Edit) | Studio Edit | MED | — | Нужна публикация/дашборд |
| `Listener.luau` ищет `Workspace.StationWatcher` без `RequestStreamAroundAsync` | StreamingEnabled | — | NOT RUN (открыто) | Возможен необработанный nil/таймаут | Код | LOW/MED | Не менялось | — |
| `RunService:IsStudio()`-гейты | — | — | PASS | Только админ/дебаг | Код | — | — | — |
| R15-суставы (Motor6D / AnimationConstraint+Transform) | — | — | PASS | Корректно | Код | — | — | — |

## 3. Кооп-тесты (StudioTestService, `tools/playtest/StationTeamQA`)

Вызов: `ExecuteMultiplayerTestAsync(N, {game="Station66-QA", mode, players, timeout, bootTimeout=180})`; скрипты синхронизированы в Studio Edit.

| Сценарий | Условия | Игроков | Результат | Измерения/детали | Доказательства | Дефекты | Исправления | Повторный тест |
|---|---|---|---|---|---|---|---|---|
| frost | 2p, bootTimeout=180 | 2 | PASS | все PASS; pump legacy SKIP; automatic thaw 25.15–25.18 с (≤34); wipe / back to lobby PASS (ранее FAIL) | Вывод ExecuteMultiplayerTestAsync | Раунд не завершался при уходе игроков и оставшемся downed | `5169386` | DONE (PASS) |
| roles | 4p, bootTimeout=180 | 4 | PASS | все PASS: `FinaleService.StartTrueCelebration` + снят `IsSpectatorHost`; динамические `GiftBox_Dynamic_*`, билборды, доступы, подписи PASS | Вывод теста | `GiftNameBillboard` nil (харнесс читал раньше времени) | `d953d7d`, `11955b0` | DONE (PASS) |
| lifts | 4p, bootTimeout=180 | 4 | PASS | Warehouse distribution PASS (`a65e796`+`46e07df`): Host/Runner/Dispatcher/Coordinator anch=false; office-view SKIP для операторов (`997c441`); Cabin/Archive/RadioTower-ветка (без лифта, Abort+break)/G_PAUSE/финальная поездка/смена камеры/возврат лобби PASS | Вывод теста | `Warehouse.IsActive()` true при спуске; G_PAUSE no-op; Anchored после брифинга | `5169386`, `a65e796`, `46e07df`, `997c441` | DONE (PASS) |
| warehouse | 4p, bootTimeout=180 | 4 | PASS (DONE) | Все PASS: four roles, map on tablets, гейты, камера, keypad, exclusive decrypt, only owner closes, timer pauses, expired code refused, coordinator reads three digits, приватность, все 3 режима (Signal/Sequence/Relays); цикл код→зажим ×3; доставка, ротация ролей, carrier departure restores crate, gate closed before departure, two players keep decrypt and open gates, solo fallback/keypad, solo recovery cargo, third shipment, warehouse completion, stage recorded and victory sent, role/cargo/UI clear, one reward for last player, return to sorting hall | Вывод ExecuteMultiplayerTestAsync | Вечные post-hold; QA-цикл зажимов; stale decrypt panel | `a65e796`, `24e4f32`, `f27ba45`, `d0ca519`, `70d532f` | DONE (PASS) |

**Итог серии кооп-тестов (текущий код):** `frost` (2p), `lifts` (4p), `roles` (4p), `warehouse` (4p) — все **DONE (PASS)**.

**Правки QA-харнесса:** `11955b0` (убраны legacy pump, thaw-тайминг, динамические gift-боксы), `46e07df` (ожидание конца брифинга), `997c441` (SKIP released/perspective для office-view Dispatcher/Coordinator), `24e4f32` (decrypt() для всех режимов: Signal/Sequence/Relays), `f27ba45` (ClampOne: новый код на каждый ClampAttempt), `d0ca519` (убран устаревший чек decrypt-панели), `70d532f` (переоткрытие пломбы перед каждым кооп-зажимом). `bootTimeout=60` недостаточно после сборки RadioTowerStage → 180.

## 4. Одиночный Play и визуал

| Сценарий | Условия | Игроков | Результат | Измерения/детали | Доказательства | Дефекты | Исправления | Повторный тест |
|---|---|---|---|---|---|---|---|---|
| Анимации персонажей | Одиночный Play, Studio-путь | 1 | PASS | Peek Маяка: доворот 1.567 с, RunStart 1.851 с; уникальные финишеры Обходчика/Архивариуса; CrouchIdle 7.96° вместо 61° | `docs/reports/animation-overhaul/showcase.html` (68 кадров) | — | — | — |
| Босс-телеграфы | Одиночный Play | 1 | PASS | Молот: радиус 11.5 = серверной проверке; луч турели | showcase.html | — | — | — |
| ListenerVisual | Одиночный Play | 1 | PASS | 16 частей | showcase.html | — | — | — |
| Свет Котельной / Электрощитовой | Одиночный Play | 1 | PASS | — | коммит `664ccbd` | — | — | — |
| RadioTowerStage | Старт сервера (облачный плейс) | — | PARTIAL | `EnsureBuilt()` вызывается в `src/server/init.server.luau` в pcall перед `services.Init` с логом | `b589c8f`; сцена в Edit: 1772 descendants | Отсутствовала в облачном плейсе | `b589c8f` | NOT RUN в облачном плейсе |
| Маяк: полный цикл убийства | Play | — | NOT RUN | — | — | — | — | — |
| Котельщик: скольжение / удары | Play | — | NOT RUN | — | — | — | — | — |
| Дом: окна / петарды / уникальное убийство | Play | — | NOT RUN | — | — | — | — | — |
| Архив: 60 с патруля / Listen / шкафы | Play | — | NOT RUN | — | — | — | — | — |
| Угорь: проходимость / заглатывание / оглушение | Play | — | NOT RUN | — | — | — | — | — |
| Полный бой босса до победы | Play | — | NOT RUN | — | — | — | — | — |
| Финал / новогодняя комната | Play | — | NOT RUN | — | — | — | — | — |
| Мобильные устройства | Device Simulator | — | NOT RUN | — | — | — | — | — |
| Производительность / 30-60-120 FPS / сетевые задержки | Профайлер | — | NOT RUN | — | — | — | — | — |
| Сквозной прогон | Полный матч | — | NOT RUN | — | — | — | — | — |
| Видеогалерея | `motion-showcase.html` | — | BLOCKED | `video_capture` в этом окружении даёт статичный ролик | — | Ограничение окружения | — | — |

## 5. Дефекты: найдено → исправлено

| # | Дефект (нашёл) | Коммит | Статус |
|---|---|---|---|
| 1 | RadioTowerStage отсутствовала в облачном плейсе (`EnsureBuilt()` не вызывался) | `b589c8f` | Исправлено; повтор в облаке NOT RUN |
| 2 | RadioTower-раунд не завершался, если остался один лежачий, а остальные вышли | `5169386` | Исправлено; frost 2p PASS |
| 3 | `Warehouse.IsActive()` = true во время спуска лифта `_descending` | `5169386` | Исправлено; lifts 4p PASS |
| 4 | Тумблер G_PAUSE no-op при рассинхроне `Workspace.Paused` с RoundClock; дубли QA-скриптов | `5169386` | Исправлено; lifts 4p PASS |
| 5 | Dispatcher/Coordinator оставались Anchored после брифинга/role-transition (вечные post-hold) | `a65e796` | Исправлено; lifts 4p PASS |
| 6 | `GiftNameBillboard` nil в roles (харнесс читал до динамического создания) | `d953d7d`, `11955b0` | Исправлено; roles 4p PASS |
| 7 | CrouchIdle через RegisterAnimationClip (прод BLOCKER); playPairedClip (HIGH) | `e5f5bbf` | Исправлено в коде; прод-путь BLOCKED |

**Открытые хвосты и наблюдения тестера:**
- **`bootTimeout=180`** нужен на утяжелённом плейсе (дефолт 60 с не хватает — клиенты не успевают подняться после сборки RadioTowerStage): поднять дефолт/зафиксировать в документации QA.
- **Повторное открытие пломбы:** после `ClampFail`/`closeSealSession` игрок должен заново открыть пломбу — проверить в живом UI (не только QA), что keypad/промпт корректно возвращаются игроку.
- **Прод-путь (не-Studio)** для `KeyframePoseSampler`/fallback не проверялся в опубликованной игре — BLOCKED.
- **AnimationId** `126304081496018`, `81472280034899` для universe 10778528190 — права не подтверждены (NOT RUN, MED).
- **`Listener.luau`** — `Workspace.StationWatcher` при StreamingEnabled без `RequestStreamAroundAsync` (LOW/MED, не менялось).
- **RadioTowerStage в облачном плейсе** — после `b589c8f` не перепроверено (нужен плейс-прогон).

## 6. Проверки

| Проверка | Команда | Статус |
|---|---|---|
| Форматирование | `stylua --check` | PASS (на каждом коммите) |
| Линт | `selene src/` | PASS (0/0/0) |
| Пробелы/конфликты | `git diff --check` | PASS (на каждом коммите) |
| Кооп-тесты | `ExecuteMultiplayerTestAsync` (StudioTestService, `tools/playtest/StationTeamQA`) | PASS: frost/lifts/roles/warehouse — все DONE (на текущем коде `70d532f`) |

## 7. План следующего прогона

1. Кооп-серия закрыта (frost/lifts/roles/warehouse — DONE); при правках `src/` — повторный прогон затронутых режимов.
2. Проверить в живом UI повторное открытие пломбы после `ClampFail`/`closeSealSession` (keypad/промпт); поднять дефолт `bootTimeout` в QA-документации.
3. Плейс-прогон облака: RadioTowerStage строится на старте (`b589c8f`), заодно проверить прод-путь анимаций (BLOCKED → нужен publish).
3. Одиночный Play NOT RUN контента: Маяк, Котельщик, Дом, Архив, Угорь, полный бой босса, финал/новогодняя комната.
4. Мобильный прогон (Device Simulator), FPS/профайлер/сетевые задержки, сквозной матч.
5. Подтвердить права AnimationId через дашборд; решить `Listener.luau` / `RequestStreamAroundAsync`.
6. Видеогалерея: переснять в окружении с рабочим `video_capture` (сейчас BLOCKED).
