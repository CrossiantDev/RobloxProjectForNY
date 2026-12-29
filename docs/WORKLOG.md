# Worklog

## 28.12.2026 — завершение сеанса после v502

- Остановлен Play, проверен Edit, save_place вернул Saved без публикации. В Edit обнаружены обе статические комнаты Склада и Wing3_Archive, 6 PackageLink Реактора, временные объекты QA при проверке не найдены. Декор сцены хранится в плейсе отдельно от Git.
- В WarehouseCameraFeed исправлено имя события выгрузки объектов на DescendantRemoving. Правка есть в Studio Edit. StyLua, Selene (0/0/0), Rojo sourcemap и git diff --check прошли. Повторный игровой прогон сегодня не запускался.
- Уточнение к визуальному аудиту: статические DispatcherRoom и CoordinatorRoom не показывают клиентские рабочие места. После назначения роли WarehouseOffice.Start строит отдельный кабинет со столом, камерой и тремя экранами. Не переделывать их по кадрам 7729 и 7734. В следующем тесте проверить оба вида от лица игроков и переключение камер.
- Последние кадры 8090/8099 показывают QA_StationWatcher на стенде. Изменение цвета тестовой копии не переносилось в исходный риг. Галерея v2 не завершена. Новую съёмку не начинать до проверки фактически используемых объектов в раунде.

## 27.12.2026 — состав смены 3+1

- Играют Алиса, Лиза и Макс. Администратор ведёт смену с пульта. Вне Studio сервер назначает ему Host и IsSpectatorHost при входе независимо от числа игроков и настроек клиента. В Studio оставлен выбор участия для тестов.
- Ведущий исключён из командного возврата, набора в реактор при пустой команде и запасного переноса в финал. Он не открывает подарки. Прямой старт финала учитывает наблюдение.
- Изолированная проверка Luau с подставными игроками прошла для ролей 3+1, допуска в лифт, состава реактора и финала, гибели команды, ведущего без игроков, одиночного теста Studio и выбора наблюдения перед финалом. Полный прогон на четырёх клиентах и проверка вне Studio остаются открытыми. Публикации не было.

## 21.12.2026, 00:49 (локальное время)

- **Цель:** зафиксировать регистрацию субагентов `logger` и `reporter`, параметры оркестратора и обновление маршрутизации.
- **Что изменено:**
  - зарегистрирован субагент `logger` (DeepSeek V4.1 Flash default, append-only журнал, 8 шагов);
  - зарегистрирован субагент `reporter` (GPT-6.3 Astra low, отчёт с картинками в `docs/reports`, 12 шагов);
  - оркестратор закреплён на GPT-6.3 Astra default с лимитом 18 шагов и разрешениями на `logger`/`reporter`;
  - ранее обновлена маршрутизация `GUI/UI-designer` и `3dModdeler/Animator` (без изменений в этом шаге).
- **Изменённые файлы:** `docs/WORKLOG.md` (создан, запись добавлена).
- **Проверки:** агенты видны через `GET /api/agent` — PASS (по данным оркестратора; локально не перепроверялось).
- **Артефакты:** нет.
- **Следующий шаг:** при необходимости вызвать `reporter` для подробного отчёта.

## 21.12.2026, 17:14 (локальное время)

- **Цель:** журнал этапа 1 по слушателю (Listener); этап в работе и **не принят**.
- **Что изменено:**
  - `src/client/Util/ListenerMotion.luau`, `src/client/Util/Listener.luau`, `src/client/Util/ListenerGrab.luau` — неотслеживаемые, все пять движений;
  - `src/client/Controllers/CombatFeedbackController.luau` — пауза, отмена камеры, скорость;
  - `src/server/Services/MonsterService.luau` — пауза, отмена камеры, скорость.
- **Проверки:** StyLua — PASS; Selene — PASS; Rojo build — PASS; `git diff --check` — PASS; Studio — BLOCKED (все 5 движений старые, Rojo не запущен); Play/визуал — NOT RUN.
- **Ревью (P2, открыто):** респавн после ragdoll; устаревшая скорость; стык таза Patrol/Investigate.
- **Артефакты/отчёты:** `docs/reports/2026-12-21-listener-stage1.md`.
- **Следующий шаг:** закрыть P2, синхронизация и ListenerQA; этапы 2/3 не начинать.

## 21.12.2026, 17:41 (локальное время)

- **Цель:** журнал второго прохода по слушателю (задача 1 **не принята**): перепостановка погони, `Finisher`, «УВОЛЕН» при impact бегуна (`DownPlayer`) без голоса, численно меньше рывков.
- **Что изменено:**
  - `src/client/Util/ListenerMotion.luau`, `src/client/Util/ListenerGrab.luau`, `src/client/Util/ListenerBlackout.luau` (отсутствует в Studio) — файлы второго прохода;
  - `src/client/Util/Listener.luau`;
  - `src/client/Controllers/CombatFeedbackController.luau`;
  - `src/server/Services/MonsterService.luau`.
- **Проверки:** StyLua — PASS; Selene — PASS; Rojo build — PASS; `git diff --check` — PASS.
- **Studio/визуал:** Studio — BLOCKED/FAIL (5 устаревших файлов, `ListenerBlackout` отсутствует, Play не запускался); визуал — NOT RUN. Локальный Rojo запущен, требуется Connect.
- **Ревью (P2, открыто):** стык таза; гонка роли; коррекция скорости/прыжка; очистка обычной камеры.
- **Артефакты/отчёты:** `docs/reports/2026-12-21-listener-chase.md`.
- **Следующий шаг:** синхронизация и адресная проверка после закрытия P2; этапы 2/3 не начаты.

## 21.12.2026, 18:22 (локальное время)

- **Цель:** журнал этапа 2 (Warehouse): реализован в коде, **не принят**.
- **Что изменено:**
  - `src/client/Controllers/HudController.luau`, `src/client/Controllers/WarehouseMinigameController.luau`;
  - `src/client/Util/WarehouseBriefing.luau`, `src/client/Util/WarehouseMonitors.luau`, `src/client/Util/WarehouseOffice.luau`, `src/client/Util/WarehouseOfficeSet.luau`, `src/client/Util/WarehouseOfficeBreach.luau`;
  - `src/server/Services/WarehouseMinigameService.luau`, `src/server/Services/MonsterService.luau`, `src/server/Services/ReviveService.luau`;
  - `src/server/Util/WarehouseLives.luau`.
- **Реализовано:** брифинг 3 карточки по 9 с (суммарно); HP и батарея; кабинеты по 3 монитора (схема вместо live CCTV); роли/жизни/патруль/вторжение 6 с; без обморожения.
- **Проверки:** финальные Selene `src/` — PASS (0 ошибок, 0 предупреждений); StyLua `--check` — PASS; Rojo build — PASS; `git diff --check` — PASS; визуал — BLOCKED (старый Play `WarehouseAudit_1`).
- **Ревью (риски, открыто):** ложный Lethal; ветка breach; разные часы карточек; вспышка HUD.
- **Артефакты/отчёты:** `reports/2026-12-21-warehouse-stage2.md`.
- **Следующий шаг:** исправления и синхронизация перед адресной проверкой; этап 3 не начинать.

## 21.12.2026 19:15 — Склад: код на каждый зажим, задержанная карта, живой CCTV
- **Статус:** правки внесены в рабочую копию, НЕ закоммичены; Play/визуал NOT RUN. Локальный Rojo остановлен пользователем.
- **Сделано:** сервер требует головоломку/код 10 с перед каждым зажимом (соло — авто); Диспетчер видит монстра live на карте, Координатор — снимок 6 с давности; у Диспетчера монитор №3 открывает живой CCTV: реальная Workspace.CurrentCamera на SecurityCam_1..6, панорама ±26°, переключение К1–К6, Q/Esc/Backspace выход, оверлей-корпус, авто-открытие по серверному prompt, SelectCamera 0 при закрытии/Destroy.
- **Файлы:** src/server/Services/WarehouseMinigameService.luau; src/client/Util/WarehouseCctv.luau, WarehouseCctvUI.luau, WarehouseOffice.luau, WarehouseMonitors.luau; src/client/Controllers/WarehouseMinigameController.luau.
- **Проверки:** stylua --check, selene (0/0/0), rojo build в TEMP, git diff --check — PASS.
- **Открытые P2:** CctvUI не сбрасывает pending при повторном открытии (до 2 с старая камера); смена роли с открытым lockpick-оверлеем может вернуть TouchControlsEnabled=true поверх Office/CCTV; MonsterService Lethal=true игнорирует результат ReportLethal.
- **Дальше:** исправить P2, перезапустить Rojo/Studio и проверить в Play: камеры/панорама/переключение/выход, код перед каждым зажимом, карта 6 с, соло/кооп, смена роли, мобилки, возврат камеры/HUD.
- **Handoff:** docs/reports/2026-12-21-warehouse-handoff.md. Бэкапы: %TEMP%\opencode (warehouse-stage3-backup, warehouse-cctv-backup, WarehouseMinigameService.luau.reviewfix-20261221-190926.bak, warehouse-stage2-backup).

## 2026-12-21 19:33 — Склад: закрыты 3 открытых P2
- **Цель:** закрыть 3 открытых P2 из `docs/reports/2026-12-21-warehouse-handoff.md`.
- **Изменено:** `WarehouseCctvUI.luau` (`resetPending` при закрытии/повторном открытии); `WarehouseMinigameController.luau` + `InputController.luau` (`SyncModal` до `Office.Start`, guard в `BindModal` для `TouchControlsEnabled`); `MonsterService.luau` (`lethalImpact` из `WarehouseLives.ReportLethal`).
- **Проверки:** `stylua --check`, `selene src/` (0 ошибок/предупреждений), `rojo sourcemap`, `git diff --check` — PASS.
- **Studio Playtest (после синхронизации Rojo, 127.0.0.1:34872):** соло-старт; Диспетчер (`MonsterDelaySeconds=0`, `TouchControlsEnabled=false`); CCTV Cam 1 (`fov=78`, быстрый reopen `active=2`); Координатор (`MonsterDelaySeconds=6`); возврат в Бегуна (`TouchControlsEnabled=true`, `Custom`); 0 ошибок игры в консоли.
- **Визуальная находка (скриншоты, VGA):** свёрнутые кнопки ПНС (`ПНС` + `!!`) в левом верхнем углу перекрывают левую часть плашки HP/батареи Склада у ведущего.
- **Следующий шаг:** поправить позицию плашки HP/батареи (или ПНС), закоммитить чистое дерево на `codex/station66-playtest`, провести 3–4p прогон.

## 2026-12-21 — Склад: живой вид камер в мониторе №3
- **Цель:** переделать 3-й монитор Диспетчера («КАМЕРЫ») без вылета камеры на `SecurityCam_N` и полноэкранного `WarehouseCctvUI`.
- **Изменено:** `src/client/Util/WarehouseCameraFeed.luau` (живой вид камер 1..6 в `ViewportFrame`, бюджет ≤140 статичных партов + 6 прокси-силуэтов актёров 10 Гц, очистка через `Trove`); `WarehouseMonitors.luau` (тап/клик по экрану +1, крупные стрелки `◀`/`▶`, клавиши `Left`/`Right` в кабинете Диспетчера; убраны кнопки К1–К6 и текст «кто на камере»); исправлена утечка дублирования `WarehouseMonitor1/2/3` (`_monitorsBuilding` + `SelectCamera 1` после записи `_monitors`, `M3Count = 1`).
- **Проверки:** `stylua --check`, `selene src/` (0 ошибок/предупреждений), `rojo sourcemap` — PASS; Studio Playtest: Камера 1 и 2 (`146` партов в VPF, `КАМ 1/6 · LIVE` → `КАМ 2/6 · LIVE`), 0 ошибок игры, подтверждено скриншотами.
- **Следующий шаг:** не задан.

## 2026-12-21, Часть 1 — Камеры склада: `SecurityCam_4` и текстуры монитора №3
- **Studio:** проверены все 6 камер `SecurityCam_1..6` — `SecurityCam_4` пересекалась с `Hull`, выдвинута в `(-180, 22.7, -1033.5)`, теперь все 6 камер `ov=0` — PASS.
- **Изменено:** `src/client/Util/WarehouseCameraFeed.luau` — обновлён `FALLBACK[4]`; в `cloneLightPart` сохранены `SurfaceAppearance`, `Texture`, `Decal`, `SpecialMesh`, `BlockMesh`, `CylinderMesh`, восстановлены текстуры в `ViewportFrame` монитора №3.
- **Проверки:** Studio — PASS; линтеры/тесты — NOT RUN. **Следующий шаг:** не задан.

## 2026-12-21 — Итог спринта Склада
- **Камеры и текстуры:** `SecurityCam_4` выведена из `Hull` в `(-180, 22.7, -1033.5)` (все 6 камер `ov=0`); в `WarehouseCameraFeed.luau` сохранены `SurfaceAppearance`/`Texture`/`Decal`/`SpecialMesh` — в Playtest подтверждены 78 реальных текстур на мониторе №3.
- **Жизни и роли:** в `WarehouseMinigameService.luau` (`handleRunnerLethal`) при смерти Бегуна с оставшимися жизнями в коопе (`>=2` игроков) — та же ротация ролей, что при доставке ящика (`_roleCycle += 1`, `FadeIn` → смена ролей → `ShowText` → `FadeOut`); при 0 жизнях — 6-сек сцена прорыва `WarehouseOfficeBreach`.
- **Брифинг и арт:** перенесён в `StartRound` строго ПОСЛЕ `ElevatorService.Descend` и спавна (Playtest: во время лифта `brief=false`, после высадки появился на 8.6 с); через `image-generator` созданы и загружены 3 ретро-плаката (`78251200451874`, `115485269016328`, `117458376015669`), подключены в `WarehouseBriefing.luau`.
- **Миниигры Координатора (код на 10 с):** в `WarehouseMinigameService.luau` и `WarehouseMonitors.luau` — 3 чередующихся режима: `Signal` (импульсы `+`/`×`), `Sequence` (`1→2→3→4`), `Relays` (4 тумблера 0/1 по цели).
- **3D-тактическая миникарта:** в `WarehouseMonitors.luau` — интерактивный `HoloMap3D` (`ViewportFrame`, 16 примитивов, плавное орбитальное покачивание, кнопка `3D ●` / `2D`) для Диспетчера и Координатора, подтверждён скриншотом.
- **Ребаланс Склада:** `GameConfig` (`PATROL 15.2`, `INVESTIGATE 17.8`, `CHASE 19.6`, `VISION 88`, `MEMORY 9.5`), `MonsterService` (`HEARING_RANGE 48`, `HEARING_MIN_SPEED 9.2`, `huntBias 0.78`), `MinigameConfig` (`CarryWalkSpeed 13.8`, `ClampSpeed 0.98`, `ClampZoneWidth 0.21`, `ClampHitNoise 24`, `DecoyCooldownSeconds 18`).
- **Проверки:** `stylua --check`, `selene src/` (0 ошибок/предупреждений), `rojo sourcemap`, `git diff --check` — PASS; Studio Playtest — 0 ошибок игры.

## 2026-12-21 — Склад: шкафы, расстановка и 2D-радар
- **Цель:** переставить и сбалансировать шкафы, снять конфликты камер и заменить 3D-голограмму на чёткую тактическую 2D-карту.
- **Изменено:** через `3dModdeler/Animator` (GPT-6.3 Astra) перестроены 12 3D-шкафов `HideLocker_1..12` (по 3 на сектор А/Б/В/Г, clearance 15–109 studs, `ov=0`, 288 треуг./шкаф, `DoorModel` с петлёй 82° и 5 сквозными жалюзи), поправлены `SecurityCam_4` (`-180,22,-785`) и `SecurityCam_6` (`48,22,-750`), обновлён `FALLBACK` в `WarehouseCameraFeed.luau`; в `WarehouseMinigameService.luau` подключены 12/12 `HideLocker_*`, добавлены `pulseLockerDoor`, шкала O₂ (6.8/с, при 30% подсказка Дежурного, при 0% выброс с шумом 90) и обработка `ExitLocker`/`LockerBreathResult`; создан `src/client/Util/WarehouseLockerView.luau` и подключён в `WarehouseMinigameController.luau` (вид через жалюзи с покачиванием дыхания, шкала `ВОЗДУХ В ШКАФУ`, ритм-миниигра «ЗАДЕРЖИ ДЫХАНИЕ» (`ТИХО`) при монстре <=44 studs, кнопка `ВЫЙТИ ИЗ ШКАФА`); в `WarehouseMonitors.luau` 3D-голограмма заменена на 2D-карту (сетка 4×5, `RadarSweep`, пульсирующая заливка сектора угрозы, маркер активной камеры `К1..К6`, ворота, ящик, бегун).
- **Проверки:** `stylua`, `selene` (0 errors/warnings), `rojo sourcemap` — PASS; Studio Playtest: шкаф `HideLocker_9` (жалюзи, воздух 100→89→6%, подсказка, выход), Диспетчер (2D-радар `К4`, текстурированная `Cam_4` без стен), 0 ошибок игры, плейс сохранён (v289).
- **Правка асимметрии камер и радаров (22:07):** у Диспетчера на камерах (`WarehouseCameraFeed.luau`) и на 2D-карте (`WarehouseMinigameService.luau`, `WarehouseMonitors.luau`) виден только Бегун (`MonsterSector = nil`, `enemyProxy` удалён); у Координатора на 2D-карте виден только Дежурный с задержкой `6 с`, а Бегун скрыт (`RunnerSector/RunnerNorm = nil`). `stylua` + `selene` — 0 ошибок/предупреждений.

## 2026-12-21 — Камеры Склада: 8 точек, сканирование и ручное PTZ с помехами
- **Расстановка (`Workspace.Map.Warehouse.SecurityCameras`):** починены и расширены камеры до **8 (`SecurityCam_1..8`)**, все `ov=0`, свободный конус `15.1–35.1` studs (покрыты грузовой лифт, все 4 шлюза В1..В4 и главные проходы секторов А/Б/В/Г; `Cam_5` выведена из стены/ящика). Обновлены `FALLBACK` в `WarehouseCameraFeed.luau` и `CAM_MAP_POINTS` в `WarehouseMonitors.luau`.
- **Сканирование (`ScanCamera`):** в `WarehouseMinigameService.luau` добавлен серверный скан (радиус 88 studs, КД 1.5 с, TTL 5.5 с) — в `WarehouseMonitors.luau` добавлена кнопка `СКАН` (`Space`/`E`), звуковой сигнал и верхний индикатор на нужной камере (`● БЕГУН В ЗОНЕ` / `⚠ ДЕЖУРНЫЙ В ЗОНЕ!` / `○ ЧИСТО`).
- **Ручное PTZ и деградация сигнала:** в `WarehouseCameraFeed.luau` и `WarehouseMonitors.luau` добавлена кнопка `РУЧН: ВКЛ/ВЫКЛ` + крест `◀/▲/▼/▶` (`W/A/S/D` или стрелки) с поворотом ±78° по горизонтали и -42°..+24° по вертикали; в ручном режиме качество сигнала падает (`-8.5%/с`) с нарастающими помехами `GlitchOverlay`, и восстанавливается (`+16%/с`), когда уходишь на другую камеру.
- **Проверки:** `stylua --check`, `selene src/` (0 errors/warnings), `rojo sourcemap` — PASS; Studio Playtest: `Cam 5` (`КАМ 5 / 8 · LIVE`, `143` детали, `СИГНАЛ 100%`, `○ ЧИСТО`), 0 ошибок игры, плейс сохранён.

## 2026-12-21 — Камеры Склада: фикс высоты/стриминга всех 8 камер и глобальный скан
- **Причины пустых камер найдены и устранены:** (1) старые камеры на `Y=21..22` смотрели выше проёмов ворот (`Y=20`), в бетонные перемычки `NS_G1Top`/`NS_G4Top`; (2) при переключении на дальние камеры `WarehouseCameraFeed` останавливал ребилд кэша до того, как `StreamingEnabled` успевал подгрузить стеллажи `V_Archive`/`G_Dispatch`.
- **Новые позиции всех 8 камер (`Y=17.2`, проверены глазами через `screen_capture` в Edit):** К1 `(-168,17.2,-375)` на лифт `CargoDropoff`; К2 `(-118,17.2,-476)` в проём В1; К3 `(48,17.2,-345)` аллея Б; К4 `(-180,17.2,-745)` в проём В2; К5 `(-180,17.2,-920)` аллея В; К6 `(48,17.2,-745)` в проём В3; К7 `(-118,17.2,-855)` в проём В4; К8 `(48,17.2,-900)` аллея Г. В `WarehouseMinigameService` добавлен `RequestStreamAroundAsync`, в `WarehouseCameraFeed` — прогрессивный ребилд кэша на 3.2 с + подписка на `DescendantAdded` (`MAX_PARTS=175`, `MAX_DISTANCE=115`).
- **Скан по всем 8 камерам сразу:** `ScanCamera` проверяет сразу `SecurityCam_1..8` и возвращает `RunnerCams` и `MonsterCams`; на 3-м мониторе (`WarehouseMonitors.luau`) добавлена верхняя полоса `К1..К8` со значками `⚠` (Дежурный) и `●` (Бегун) на каждой найденной камере + быстрый переход по клику.
- **Проверки:** `stylua`, `selene` (0 errors/warnings), `rojo sourcemap` — PASS; Studio Playtest: все 8 камер (`K1..K8`) живые и текстурированные (`178` партов и `96–147` текстур на каждой камере), глобальный скан подсветил `К2 ⚠` со звуком, 0 ошибок игры, плейс сохранён.

## 2026-12-21 — Два сквозных плейтест-прогона миниигры «Склад»
- **Прогон 1 (полный цикл ролей и доставки):**
  - Лифт и инструктаж: `seenElevator=true`, `briefDuringElevator=false` — постер инструктажа открылся строго после спуска лифта и закрылся по `BriefingReady`.
  - Инвентаризация сцены: 8 камер (`SecurityCam_1..8`), 12 шкафов (`HideLocker_1..12`), 4 шлюза (`WarehouseGate_1..4`), монстр `StationWatcher` активно патрулирует (35.5 studs за 2.5 с).
  - Шкаф `HideLocker_1`: вход, вид изнутри, расход O₂ (`96% -> 80%`), реплика Дежурного про 14 с, чистый выход через `ExitLocker`.
  - Диспетчер: мониторы `(1,1,1)` без дублей; все 8 камер живые и текстурированные (`K1=178p/96t` .. `K8=178p/118t`); глобальный скан с `К1` засёк монстра на `К2` (`⚠ ДЕЖУРНЫЙ: К2`); шлюз `В1` переключился (`ЗАКРЫТЫ`); на 2D-радаре виден только Бегун (`ДЕЖУРНЫЙ нет сигнала`); PTZ-панель и `СИГНАЛ 100%` на месте.
  - Координатор: на 2D-радаре скрыт Бегун (`БЕГУН нет сигнала`) и показан `ДЕЖУРНЫЙ СЛЕД · 6 с` с красной заливкой сектора; сирена `СИРЕНА Б` сработала с КД `18 с`. Замечание соло-теста: при старте в одиночку ящик спавнится с `CodeSolved=true` (защита от софтлока), поэтому переключение через `DebugSwitchRole` на Координатора показывает `ЗАЖИМ ВЗВЕДЁН`; в коопе (2+ игрока) Координатор есть со старта и `CodeSolved=false`.
  - Бегун: открыта пломба на `CrateBody`, сняты 3 зажима (`Hits=3`, `Carrying=true`, `WalkSpeed=13.8`), посылка сдана в `CargoDropoff` (`Delivered=1/3`, спавн новой посылки №1 в секторе А, `WalkSpeed=16.0`).
- **Прогон 2 (рестарт, задержка дыхания, потери жизней и Breach):**
  - Рестарт через `PultCommand` `S1_C2`: лифт, инструктаж после лифта, чистый сброс (`Delivered=0`, `Lives=3/3`, `Dups=[]`, без гонок таймеров).
  - Шкаф `HideLocker_9` + `StationWatcher` на 18 studs: вид через жалюзи, сработала панель `ДЕЖУРНЫЙ РЯДОМ · ЗАДЕРЖИ ДЫХАНИЕ!` (`ТИХО`), расход O₂ до 0%.
  - Атаки монстра и Breach: `Lives 3 -> 2 -> 1 -> 0`, на 0 жизнях запустился `WarehouseBreachAt`, через 6 с раунд завершился (`Active=false`, `BreachAt=nil`) и вернул игрока в хаб `(-70, 14, 6)`.
- **Консоль:** 0 игровых ошибок Luau за оба прогона (Studio возвращена в `Edit`).
- **3-игроковый кооп-прогон (`StudioTestService:ExecuteMultiplayerTestAsync(3)`, `Player1`/`Player2`/`Player3`, без 4-го игрока / наблюдателя):**
  - Лифт и инструктаж: `PASS` на всех 3 клиентах (`seen=true`, `duringElev=false`).
  - Роли: `PASS` — 3 уникальные роли (`Runner=Player1`, `Dispatcher=Player2`, `Coordinator=Player3`).
  - Диспетчер: `M=(1,1,1)`, живая текстурированная `K1=178p/96t`, `Scan=true`, `RunnerSec=А`, `MonSec=nil` (Дежурный скрыт).
  - Координатор: `M=(1,1,1)`, `RunnerSec=nil` (Бегун скрыт), `MonDel=true` (задержка 6 с), сирена `Decoy1` сработала.
  - Кооп-связка Координатор → Бегун: `CodeSolved=false` со старта; Координатор прошёл дешифровку №1 (`OK:Signal:515`), приватность кода подтверждена (`Code=???` у Бегуна и Диспетчера), Бегун ввёл `515` и снял 1-й зажим (`done=1`, после чего сервер штатно запросил новый код для следующего зажима), следующая дешифровка переключилась на 2-й режим (`Sequence`).
  - Шкаф `HideLocker_9`: расход O₂ `97% -> 83%` и выход через `ExitLocker`.
  - Смерть Бегуна и Breach: при `Lives 3 -> 2` сработала ротация ролей (`Player1 -> Player2`); при `0` жизнях запустился Breach и все 3 игрока чисто вернулись в хаб (`Active=false`). Временные QA-драйверы удалены из `src/`.
- **Итог дня (21 дек, 23:26):** метод автоматических мультиплеерных прогонов `StudioTestService:ExecuteMultiplayerTestAsync` и работа с `tools/playtest/` сохранены в `.agents/skills/roblox-mcp-workflow/SKILL.md`. Плейс сохранён на v295 (Edit), локальные изменения на ветке `codex/station66-playtest` оставлены до следующего сеанса (нужен финальный аудит/коммит).

## 2026-12-22 — Редизайн 2-й миниигры «Дом» (Пост 66): референсы, 3D-карта v306, мрачный свет и UI
- **Референсы и 3D-карта (GPT-6.3 Astra в Codex):** созданы 3 стиль-референса в `docs/references/cabin/` (`01_cabin_exterior.jpg`, `02_cabin_interior_furnace.jpg`, `03_cabin_attic_radio.jpg`). Астра полностью пересобрала `Workspace.Map.CabinArena` (версия плейса 306, отчёт `docs/reports/cabin-v306/README.md`, бэкап в `ServerStorage.BeforeCabinRedesign`): `568` PBR `MeshPart` (`18` уникальных мешей, атлас 1024×1024, `1` тень в печи, `0` незакреплённых деталей), все 6 окон, печь, 4 уличных дровника, чердак с радиорубкой «Р-66 / 4.82 МГц» и все вейпоинты сохранены.
- **Защита арта и мрачный свет:** в `src/client/Util/ArenaArt.luau` отключён `OutpostArt` для `CabinArena` (чтобы не перекрашивал PBR-карту v306); в `src/client/Controllers/LightingController.luau` профиль `Cabin` переведён на зимнюю хоррор-ночь (`Brightness = 0.28`, `ExposureCompensation = -0.24`, холодный `Atmosphere` с `Haze = 1.65` против тёплой печи и абажуров).
- **Реворк `CabinDefenseUI` (`src/client/Controllers/CabinMinigameController.luau`):** единая тёмная палитра `DangerHud`, `UIListLayout` + `AutomaticSize = Y` без ручных Y-сдвигов, подключён живой индикатор `ColdBanner` (`CabinColdActive` / `CabinColdRateMultiplier`).
- **Проверки:** `stylua --check`, `selene src/` — 0 ошибок/предупреждений; Studio Playtest на v306: `0` ошибок Luau в консоли, `CabinMonster` (Вендиго, 22 кости, 5 анимаций) свободно патрулирует/преследует (`13.1` studs за `2` с) и проламывает окна (`О4:0`).
- **Кот Поста №66 и `IMAGE_FRIEND`:** добавлены [CabinCatHazard.luau](src/server/Util/CabinCatHazard.luau) и [ImageFriendArt.luau](src/shared/Util/ImageFriendArt.luau) (нативный пиксель-арт 16×16 без зависимости от CDN); загружены 4 звука из DELTARUNE (`snd_meow`, `snd_meow_quick`, `snd_meow_angry`, `snd_crowd_laugh`); корм под постером `buy food / feed ur cat` `(64.7, 26.8, 940.5)`, кот на 1-м этаже `(27, 7, 895)`; исправлены невидимость `IMAGE_FRIEND`, полноэкранный скример (`CabinFriendScareUI`, `IgnoreGuiInset = true`, `DisplayOrder = 80`) и баг с зависшим UI в лобби (перевод на `ReviveService.DownPlayer`).
- **Интеграция Обходчика (`Linekeeper66`, 6 кастомных анимаций от GPT-6.3 Astra, v317):**
  - В [MonsterAnimatorController.luau](src/client/Controllers/MonsterAnimatorController.luau) добавлена папка `Linekeeper66Animations` и масштабирование переносов костей `Root`/таза на `model:GetScale()` (`~3.57`) при прямой записи в `Bone.Transform`.
  - В [CabinMonsterService.luau](src/server/Services/CabinMonsterService.luau) `Linekeeper66` поставлен первым в `RIG_CANDIDATES`, добавлена репликация `Linekeeper66Animations` из `ServerStorage.Assets` в `ReplicatedStorage`, подключены все 6 клипов (`Walk`, `Run`, `Stunned`, `BreakWindow`, `CrawlWindow` с удержанием `HRP` снаружи и синхронным переносом внутрь без двойного смещения, `Kill` — инстакилл с переводом жертвы в обморожение через `ReviveService.DownPlayer` на маркере `0.333` с).
  - В [CabinMinigameService.luau](src/server/Services/CabinMinigameService.luau) прорыв окна переключён с телепорта на `CabinMonsterService.PlayWindowCrawl`.
  - **Проверки:** `stylua --check`, `selene src/` — 0 ошибок/предупреждений; Studio Playtest: `Linekeeper66` (`31` кость, `6` клипов в `ReplicatedStorage`, `Scale = 3.57`), `0` ошибок Luau, плейс сохранён.

### Дом · Обходчик в игре · Studio v320

- Исправлено положение копыт относительно HumanoidRootPart. Опорная точка импортированной модели читается до смены PrimaryPart. На снегу центр HRP имеет Y 10,9, на полу Y 11,9.
- Клиент ждёт полный комплект поз. Завершённые одноразовые действия очищаются. При входе через окно Root сбрасывается после двух секунд, навигация возобновляется внутри. Разрушение доски привязано к 10/30 с.
- Один захват переводит игрока в IsDowned с RevivePrompt без импульса прежнего удара.
- Studio Play, один игрок. Лифт → подход → шесть BreakWindow → CrawlWindow → Run → Kill. Отдельно проверены Stunned, завершение действий и падение у места захвата. [Окно](../assets/linekeeper/motion/Crawl66.jpg) и [пол](../assets/linekeeper/motion/Grounded66.jpg). StyLua и Selene прошли. Не проверены совместное спасение и мобильное устройство. Консоль сообщала о несоответствии типа ассета 203785492 и недоступности DataStore в Studio. Плейс сохранён без публикации.
- **3-игроковый кооп-фулл-тест Дома (`StudioTestService:ExecuteMultiplayerTestAsync(3)`, `Player1`/`Player2`/`Player3`, v320, 1 мин 11 с):**
  - Старт на всех 3 клиентах: `PASS` (`Panel=true`, `ПОСТ 66`, `Bright=0.28`, `Exp=-0.24`, `Bones=31`, `Clips=6`).
  - `Linekeeper66`: `PASS` — стоит на снегу (`Y=10.9`), `Stunned` (state + клип), `Kill -> IsDowned` на `Player3`, и **совместное спасение**: `Player1` успешно поднял обмороженного `Player3` через `RevivePrompt`!
  - Мороз во дворе: `PASS` — у `Player3` снаружи сработал `ColdBanner` (`Cold=true`).
  - Кот и `IMAGE_FRIEND`: `PASS` — заспавнились `CabinCat` и `CatFoodStation`, при 0% сытости кот превратился в `ImageFriendEntity` с нативным `ImageFriendPixelArt`, команда легла, раунд чисто завершился (`CabinMinigameActive=false`) и все 3 клиента вернулись в хаб без зависшего UI (`Panel=false` у `Player1..3`, `Scare=true` у пойманных `Player2` и `Player3`).
  - Логи всех 4 окон (`Server` + `Player1..3`): **0 ошибок Luau**. `stylua --check`, `selene src/`, `rojo sourcemap` — PASS. Временные QA-драйверы удалены из `src/`.

## 2026-12-22 — Архив (Fonds66 + Archivist66): интеграция завершена

- **Цель:** довести до конца интеграцию миниигры «Архив» с 3D-монстром `Archivist66` и кооп-механиками.
- **Монстр `Archivist66`:** подключён новый 3D-риг (33 кости, 5 анимаций `Walk/Run/Listen/Stunned/Kill`); масштабирование `Bone.Transform` добавлено в `MonsterAnimatorController.luau`; наземный пивот с `clearance = 4.5` настроен в `ArchiveMonsterService.luau`.
- **Кооп-механики в `ArchiveMinigameService.luau`:** смерть переведена на обморожение с подъёмом союзником через `ReviveService.DownPlayer`; добавлены телефоны-приманки `DecoyPhones` (16 с КД, звук `94964245942654`), шумовые ловушки `NoiseTraps` (стекло/бумаги при беге стоя), давление хлопка шкафом (-4 с воздуха в радиусе 38 studs), импульс `Listen` раз в 22 с и промпт `ExitDoor` на `Attachment` на уровне груди.
- **Арт, свет и UI:** старый `OutpostArt` для `ArchiveArena` отключён; настроен тёмный изумрудно-янтарный свет (`Brightness = 0.24`, `ExposureCompensation = -0.32`); переработан `ArchiveMinigameUI` («АРХИВ 66 • ШИФР», верхний `ListenBanner`, сенсорные кнопки >= 124×52).
- **Проверки:** 3-игроковый кооп-тест `ExecuteMultiplayerTestAsync(3)` — PASS: у всех 3 игроков подтверждены UI, освещение и анимация 30/33 костей `Archivist66`; пройдены `DecoyPhones` -> `Hunt`, `NoiseTraps`, `Stunned`, `Kill` -> обморожение + подъём по `RevivePrompt`, сбор 4/4 улик, выход через `ExitDoor` и чистый возврат в Хаб (`Panel=false`); 0 ошибок Luau и звуков в 4 логах и в сольном Playtest; временные QA-драйверы удалены. `stylua --check`, `selene src/` (0 ошибок, 0 предупреждений) и `rojo sourcemap` — PASS. Визуальный аудит `Gemini Helium (Medium)` подтвердил читаемость обновлённого HUD без перекрытий.
- **Фиксация:** плейс сохранён в Roblox Studio (`v329`, режим `Edit`), весь накопленный код переделок Склада, Дома (`Linekeeper66` + кот/`IMAGE_FRIEND`) и Архива (`Fonds66` + `Archivist66`) зафиксирован в ветке `codex/station66-playtest`.
- **Следующий шаг:** живой осмотр освещения Архива в активном окне Studio и переход к этапу Радиовышки (миниигра 4) до контент-фриза 24 декабря.

## 2026-12-23 — Реакторный блок №66 (Этап 4 V2): арена в Studio + игровая механика 4 зон

- **Арена V2 (`Workspace.Map.RadioTowerArena`):** завершён перенос всех `3 553` мешей из `Reactor66.glb` (`1800×94×1500`, центр `(2000, 10, 0)`), расставлены все `155` `PointLight` (1 с тенями) и `6` паровых `ParticleEmitter` (`Vent_1..6`), старая V1 убрана в `ServerStorage.Reactor66_V1Backup`, `Workspace.Zones.Zone_RadioTower` подогнан под `(2000, 10, 0)` / `(1820, 112, 1520)`. Проверка `PathfindingService` в Studio Edit: **60/60** точек в Котельной (`Height=9`) и **60/60** в Электрощитовой (`Height=9.5`) без прыжков — PASS.
- **`Beacon66` (Этап 4 Астры):** все `7` анимаций (`Walk`, `Run`, `RunStart`, `Peek`, `Stunned`, `Kill`, `VictimKill`, 60 FPS) находятся в `ServerStorage.Assets.Beacon66Animations`; подготовлен `stage04/Beacon66.glb` и `stage04/after_import.luau` для импорта самой 3D-модели в `ServerStorage.Assets.MonsterRig.Beacon66`.
- **Новая игровая механика Этапа 4:** переписаны [RadioTowerMinigameService.luau](src/server/Services/RadioTowerMinigameService.luau) и [RadioTowerMinigameController.luau](src/client/Controllers/RadioTowerMinigameController.luau) (разогрев реактора `0→100%`, табло `StatusBoard.ScreenPart`, пульт помощи смертникам в Зоне 0, подводная Зона 1 с кислородом, воздушными карманами и мобильными кнопками `ВСПЛЫТЬ/НЫРНУТЬ`, тактильные миниигры кручения/дёрганья вентилей, поиск предохранителей и щитков `1..6` в Зоне 3, ИИ 3 монстров). Обновлены [ElevatorConfig.luau](src/shared/Config/ElevatorConfig.luau), [ArenaArt.luau](src/client/Util/ArenaArt.luau), [MonsterAnimatorController.luau](src/client/Controllers/MonsterAnimatorController.luau) и [LightingController.luau](src/client/Controllers/LightingController.luau) (4 локальных профиля света по `ZoneVolumes`).
- **Проверки:** `stylua --check`, `selene src/` (0 ошибок, 0 предупреждений), `rojo sourcemap` — PASS. Studio Playtest: 0 ошибок Luau, переключение всех 4 подпрофилей света (`0.34 / 0.24 / 0.22 / 0.15`), подводный `OxygenPanel` + `SwimUpButton`, живое табло `РЕАКТОР №66`, все 3 монстра активны на сервере.
- **Следующий шаг:** импортировать `Beacon66.glb` (и сделать `CoolantEel66` + `BoilerStalker66`), провести 3-игроковой кооп-тест Реакторного блока.

### Beacon66 (Зона 3) · интеграция в MonsterRig и боевой цикл
- Импортированный `stage04/Beacon66.glb` привязан и перенесён в `ServerStorage.Assets.MonsterRig.Beacon66` (`4` PBR-меша `Head/Thorax/Arms/Legs`, `44` кости, `Model:GetScale() = 1.0`, пивот `(0,0,0)` между подошвами, `3` `Attachment` `Lens_R/Lens_L/Lens_Lower` + `3` `SpotLight` `Spill` на кости `BeaconHead`; временная `Workspace.Scene` удалена).
- В [RadioTowerMinigameService.luau](src/server/Services/RadioTowerMinigameService.luau) подключён полный цикл охоты `Beacon66`: патруль `Walk` с подгонкой `KfsLocoSpeed` под `3.6 stud/s`, первое обнаружение `Peek` (`1.35` с) → `RunStart` (`0.5` с) → `Run` (`15.0 stud/s`), оглушение `Stunned` с миганием линз от вспышки `FlashLamps`, захват `Kill` (`3.0` с) с синхронизацией яркости/цвета всех трёх линз по маркерам `Grab 0.45 / Kill 0.90 / Charred 2.00 / Release 2.30`. Исправлена передача `team` в `DialogueService.TriggerVictoryQuip` / `TriggerDefeatTaunt`.
- **Проверки:** `stylua --check`, `selene src/` (`0` ошибок, `0` предупреждений) — PASS. Studio Playtest: `Beacon66` на полу Зоны 3 (`Y = 10.5`, пол `Y = 6.0`), `3` `SpotLight`, `7` клипов в `ReplicatedStorage.Beacon66Animations`, полный цикл `Peek -> RunStart -> Run -> Kill -> AllPlayersDowned` прошёл с **0 ошибок Luau**.
- **Следующий шаг:** после сброса лимитов доделать `CoolantEel66` (Зона 1) и `BoilerStalker66` (Зона 2), провести 3-игроковой кооп-тест `ExecuteMultiplayerTestAsync(3)` по всему Реакторному блоку, затем перейти к боссу «Ночной Экспресс».

### Звуковой пакет SFX по всей игре (ElevenLabs + Roblox Open Cloud)
- Сгенерирован, нормализован (`ffmpeg loudnorm` + обрезка начальной тишины `silenceremove` на one-shot шагах) и загружен в Roblox через `open_cloud_invoke` полный пакет из **31 аудио-ассета** (расход ElevenLabs — `1 210` кредитов, на озвучку осталось `13 255` кредитов; прослушка в `assets/audio/sfx_pack/preview.html`).
- Все 31 ID добавлены в [AudioConfig.luau](src/shared/Config/AudioConfig.luau).
- В [MonsterAnimatorController.luau](src/client/Controllers/MonsterAnimatorController.luau) реализована фазовая синхронизация одиночных one-shot шагов (`STEP_SYNC`) по `LocoTime` для всех 5 монстров (`StepWatcher`, `StepHoofWood`, `StepArchivist`, `StepBoiler`, `StepBeacon` с точными фазами `Walk` F0/F46 и `Run` F0/F20 и случайным `PlaybackSpeed 0.93..1.07`).
- Подключены событийные звуки и локальные эмбиенты: [ArchiveMinigameService.luau](src/server/Services/ArchiveMinigameService.luau) (`RotaryPhone`, `GlassCrunch`, `PaperRustle`, `LockerSlam`), [ArchiveMonsterService.luau](src/server/Services/ArchiveMonsterService.luau) (`ArchivistListen`), [CabinMonsterService.luau](src/server/Services/CabinMonsterService.luau) (`PlankBreak` на `0.32` с удара, `WindowCrawl`, `LinekeeperGrowl`), [RadioTowerMinigameService.luau](src/server/Services/RadioTowerMinigameService.luau) (`BeaconHeadBuzz`, `BeaconPeek`, `BeaconStun`, `BeaconKill`, `SonarPing`, `SteamVent`, `EelLunge`, `ReactorAlarm`, `FuseInsert`, `ReactorPowerup`) и [RadioTowerMinigameController.luau](src/client/Controllers/RadioTowerMinigameController.luau) (зацикленные `AmbReactorHum`, `AmbUnderwater`, `AmbZone3Hum50`, плюс `WaterSplash`, `AirGasp`, `ValveTurn`, `LeverPull`).
- **Проверки:** `stylua --check`, `selene src/` (`0` ошибок, `0` предупреждений), `rojo sourcemap` — PASS. Studio Playtest: 0 ошибок Luau, переключение всех 3 локальных эмбиентов Реакторного блока (`z0/z1/z3 = true`) и `BeaconHeadBuzz = true`.
- **Следующий шаг:** после сброса лимитов доделать `CoolantEel66` (Зона 1) и `BoilerStalker66` (Зона 2), прогнать 3-игроковой кооп-тест Реакторного блока, перейти к боссу «Ночной Экспресс» и озвучке (в резерве `13 255` кредитов).

### Реакторный блок №66 · полный комплект 3 монстров и 3-игроковой кооп-тест
- Импортированы и привязаны в `ServerStorage.Assets.MonsterRig` оба оставшихся монстра:
  - `CoolantEel66` (`21` кость, `Model:GetScale() = 1.0`, длина `11.09` studs, `LureGlow` на `LureTip`, `3` анимации в `CoolantEel66Animations`).
  - `BoilerStalker66` (`27` костей, `Model:GetScale() = 1.0`, рост `8.395` studs, `Firebox` + `PointLight Embers` на `Spine`, `Vent.R/Vent.L` на плечах, `4` анимации в `BoilerStalker66Animations`).
- В [RadioTowerMinigameService.luau](src/server/Services/RadioTowerMinigameService.luau) добавлена подгонка `KfsLocoSpeed` для `BoilerStalker66` (`Walk = 4.0`, `Run = 13.0`) и исключено дублирование света на `CoolantEel66`.
- Проведён 3-игроковой кооп-тест `ExecuteMultiplayerTestAsync(3)`: у всех 3 клиентов подтверждены `ReactorPanel`, освещение (`0.34`) и `AmbZ0`; на сервере одновременно заспавнены все 3 уникальных рига (`CoolantEel66` 21 кость, `BoilerStalker66` 27 костей, `Beacon66` 44 кости); подтверждены переходы всех 3 подзон (`Zone1_Cooling`, `Zone2_Boiler`, `Zone3_Switchgear` с `Bright=0.14` и `AmbZ3=true`), чистое завершение победой и скрытие UI/эмбиентов у всех 3 игроков (`Panel=false`, `Amb=false`). Временные QA-драйверы удалены.
- **Следующий шаг:** переходить к финальному 5-му этапу — босс-локации «Ночной Экспресс» (поезд в метели + главный босс) и озвучке диалогов (резерв ElevenLabs `13 255` кредитов).

## 2026-12-24 — Реакторный блок №66 · камерная V3-арена (`256×48×191`) и полировка

- **Новая арена V3 (`Workspace.Map.RadioTowerArena`, собрана Астрой):** раздутая V2 (`1800×1500`) заменена камерным комплексом `256.4 × 48 × 190.9` studs с центром `(1400, 7, 0)` (`1 234` PBR-меша, `1 522` детали, `60` ламп, `2` источника с тенями, обновлена `Zone_RadioTower`). Все 4 зоны выполнены в человеческом масштабе с чётким PBR и герметичными коллизиями (`175 692` лучевых проверок без дыр, `112/112` маршрутов `PathfindingService`, выход из воды по 6 пандусам без прыжка).
- **Визуальный аудит (`Gemini Helium Medium`) и фиксы:**
  - Убран просвет хайлайта вентиля сквозь стены (`Highlight.DepthMode = Enum.HighlightDepthMode.Occluded` в [RadioTowerMinigameService.luau](src/server/Services/RadioTowerMinigameService.luau)).
  - `StatusBoard` в Зоне 0 сдвинут на `+1.2` stud вперёд к оператору, чтобы колонна не перекрывала надпись «БЛОК № 66».
  - В [HudController.luau](src/client/Controllers/HudController.luau) название `Zone_RadioTower` обновлено на `РЕАКТОР #66`; в [LightingController.luau](src/client/Controllers/LightingController.luau) вынесен отдельный профиль `ReactorHub`.
  - Откалиброваны камерные радиусы обнаружения монстров под V3 (`58` studs в Зоне 3, `50` studs в Зонах 1–2) и пороги воды (`WATER_SURFACE_Y = 5.75` для появления мобильных кнопок `ВСПЛЫТЬ/НЫРНУТЬ` уже на поверхности воды, `WATER_SUBMERGE_Y = 4.3` для расхода кислорода под водой).
- **Проверки:** 3-игроковой кооп-тест `ExecuteMultiplayerTestAsync(3)` на V3 — все 3 клиента подтвердили UI/свет/эмбиенты и все 3 уникальных рига (`CoolantEel66` 21, `BoilerStalker66` 27, `Beacon66` 44), **0 ошибок Luau** в 4 логах; `stylua --check`, `selene src/` (`0` ошибок, `0` предупреждений), `rojo sourcemap` — PASS. Временные QA-драйверы удалены.
- **Следующий шаг:** переходить к босс-локации «Ночной Экспресс» (или озвучке диалогов на оставшихся `13 255` кредитах ElevenLabs).

## 2026-12-24 22:05 — Reactor V7

- `assets/reactor_v7/ReactorV7.blend`: свет и поверхность воды V5, износ V6, рябь и 275 движущихся частиц. `assets/reactor_v7/swim.json` — границы и выходы, не физика плавания.
- По данным автора Blender: PASS — 3 рига, 24 исходные анимации, 16 камер, 25 целей, 2 новых цикла; Ruff PASS. Просмотрены 13 рендеров. [Отчёт и сравнения](reports/reactor-v7-blender.md).
- Независимое ревью без заключения. Studio, плавание и FPS — NOT RUN. Стоп до согласования внедрения.

## 2026-12-25 — Реакторный блок №66 · полная переработка механик, 3-мониторный пульт из Blender и тактильные миниигры

- **Сохранение контрольных точек (откат):** `6e8e622` (чистая V3-арена, фикс `SoundService.Music.Warehouse` с `139935905572584` на `124200270469498`, предрепликация папок анимаций в `Start()` + троттлинг `MonsterAnimatorController`, удаление `GlobalQA`), `30e6efb` (Blender-пульт `ReactorDispatchDesk` v384 и 2D-текстуры), `d7044b2` (переписанные модули Этапа 4).
- **Новый геймплей (`src/shared/Config/Reactor66Config.luau`, `src/server/Services/RadioTowerMinigameService.luau`):**
  - Вместо зарядки `0→100%` — последовательная зачистка трёх зон через лифты в духе Doors (`Котельная → Охлаждение → Электрощитовая`) с сохранением пройденных зон при обморожении всей выездной группы (автоэвакуация в Хаб и воскрешение).
  - **Зона 1 (Котельная):** `3` (соло) / `4` (кооп) узла ремонта (`Wheel` / `Lever`).
  - **Зона 2 (Охлаждение):** зелёные светящиеся стержни под водой (`CoolingFuse_1..N`) + коробки наверху (`CoolingBox_1..N`) с защёлкой (`CoolingLatch`); экранные кнопки плавания убраны, плавание ведётся естественно по наклону камеры.
  - **Зона 3 (Электрощитовая):** `FuseLatch` (поиск ПН-2 и ввод в нужный щиток с табло Хаба; при 0 операторах — аварийный шильдик у входа), `TurbineSync` (50 Гц), `BreakerSurge` (сброс 6 перегруженных автоматов + удержание главного ввода). Бесконечный фонарик в Зоне 3 сохранён.
- **5 тактильных миниигр (`src/client/Util/ReactorTactileGames.luau`) и 4 советские 2D-текстуры (Open Cloud, Approved):**
  - Вентиль `ValveWheel`: `rbxassetid://77116268525776`
  - Циферблат 50 Гц `FreqGauge`: `rbxassetid://137988259296568`
  - Молотковая панель `SwitchPanelBg`: `rbxassetid://110667938019363`
  - Предохранитель ПН-2 `FuseCartridge`: `rbxassetid://125452716069550`
- **Физический 3-мониторный пульт из Blender (`ReactorDispatchDesk`, asset `86234700249734`):**
  - Собран headless в Blender 5.3.1 (`assets/reactor66/dispatch_console/build_desk.py`, `13 512` трисов, UV + 4 запечённые PBR-карты `1024×1024`, старая `ControlConsole` и `Console_0141..0143` убраны в `ServerStorage.Reactor66_V3ConsoleBackup`).
  - Установлен в `Zone0_Hub` с `ModelStreamingMode = Atomic` и тремя выровненными экранами `Screen1..3`.
  - Вся работа помощников (`0–2` сидящих оператора за `Post1_Anchor`/`Post2_Anchor`) перенесена на живые `SurfaceGui` `640×400` в `PlayerGui` ([ReactorOperatorOffice.luau](src/client/Util/ReactorOperatorOffice.luau), [ReactorMonitors.luau](src/client/Util/ReactorMonitors.luau), [ReactorCameraFeed.luau](src/client/Util/ReactorCameraFeed.luau)): схема/прогресс/радар/код щитка (`Screen1`), живые камеры `ViewportFrame` со сканом (`Screen2`), пульт помощи со строгим серверным гейтом `Тир 1 (1+) / Тир 2 (2)` и сбросом перезарядок между зонами (`Screen3`). Громоздкий экранный `ReactorPanel` удалён ([RadioTowerMinigameController.luau](src/client/Controllers/RadioTowerMinigameController.luau)).
- **Проверки:**
  - `ExecuteMultiplayerTestAsync(3)` (`ReactorReworkQA66`): **28/28 PASS** (`DONE failures=0`, 1м03с). Подтверждены: минимальный HUD, гейтинг `Тир 1 / Тир 2`, лифты и эвакуация при вайпе с сохранением пройденной Котельной, `BoilerStalker66` (`-Z -0.88`, `MOVED=24/27`), `CoolantEel66` (`-Z -5.53`, `MOVED=21/21`), `Beacon66` (`-Z -1.00`, `SpotLights=3`, `Beams=3`, `MOVED=41/44`), бесконечный фонарик в Зоне 3, победа и чистая уборка UI/эмбиентов. Лог `20261225T161231Z_Studio_FCDC0_last.log`: **0 ошибок Luau, 0 ошибок звука**.
  - Временные QA-скрипты удалены; соло Playtest с `screen_capture` подтвердил читаемость трёх CRT-мониторов, вентиля, циферблата 50 Гц со стрелкой и предохранителя ПН-2 (после правки `ZIndex` в `ReactorTactileGames` и `Brightness = 1.65` в `ReactorMonitors`).
  - `stylua --check`, `selene src/` (`0` ошибок, `0` предупреждений), `rojo sourcemap`, `git diff --check` — PASS.
  - Плейс сохранён в Studio Edit: **версия 390**.


## 2026-12-25 — Реакторный блок №66 · Blender V7.7 (свет, палитра, вывески, экспорт без импорта)

- **Источник:** дельта [assets/reactor_v7_7/build.py](assets/reactor_v7_7/build.py) поверх неизменяемого `assets/reactor_v7_6/ReactorV7_6.blend` (`SHA-256: 9c5b32cc...`). `src/`, `assets/reactor_v7_6/`, `assets/reactor_v7_5/` и Roblox Studio не трогались; импорт в Studio не выполнялся.
- **Правки:**
  - **Boiler:** убраны 4 оранжевые щели на `Furnace01.001..004` (`04 | Vulcanised`), приглушены `Stoke door`/`Kiln glow` до `415`, подсвечен правый проход `Boiler POV` и пространство под арками `BoilerGallery` (`Skywalk`/`Rolling Mill`), добавлены raking-акценты для `BoilerKilns`/`BoilerStack`.
  - **Cooling:** вертикальные подвесы `Deck strips` переведены на ржавую сталь, ~70% плафонов погашено (`V74 Dead tubes`), ~30% переведено на `V77 Damp lamp`; вывески `BOX01..04` и `AIR / 01..08` заменены на компактные трафареты `R-01..04` и `H-01..08`; приглушены `* depth standard`; подсвечены `CoolingMill`, `CoolingTurbine` и `CoolingFuse01..04` без выбеливания воды и без сферического блика у `R-01`.
  - **Electrical:** холодные голубые лампы и `V74 Tired tubes` переведены в тёплый янтарь (`V77 Warm tube`, красные `Emergency`/`Oil recess` сохранены), сняты оранжевые полки с `AisleWiring`/`AisleBreaker`, добавлены 4 секции сетки-рабицы `V74 Cell end` (`Y=33.4`), потолочные кабельные лотки `V77 Crosscut1 cable trays` (`Z=12.75..13.40`) и тёплый raking-свет в `Electrical POV`, `ElectricalLoft`, `ElectricalVault`.
  - **Hub / лифты:** увеличены таблички (`BOILER / 01`, `COOLING / 02`, `ELECTRICAL / 03`), выровнена подсветка боковых порталов (`Landing practical`, `threshold`).
- **Проверки:** `check.py` — `PASS 0 errors 41 targets` (`89` исходных SHA-256); `export.py` — `Atlas 27 / 36`, `74` активные лампы (`37 local`, `32 task`, `5 flash`, тени выключены); `verify.py` — `PASS` (`806 813` треугольников GLB с текстом); `plates.py` — `40 frames / SHA / ROI PASS` (`Hub 45.89`, `Boiler 37.56 / br 20.78`, `Cooling 15.96 / br 3.69`, `Electrical 30.48 / br 23.22`, пересветов `<= 0.002%`). Подробности в [assets/reactor_v7_7/README.md](assets/reactor_v7_7/README.md).


## 2026-12-25 — Реакторный блок №66: V7.8 (офлайн) и перебалансировка геймплея (`c08148d`)
- **Track B (Luau, коммит `c08148d`):** удалены расход кислорода и утопление; в `Cooling` внедрены подводная видимость в духе Subnautica (`FogEnd = 28`, узкий фонарь) и 10-секундный импульс `CoolingSonar` (`FogEnd = 64`), `CoolingShock` замедляет под водой, у `CoolantEel66` добавлено свечение глаз. Перебалансированы все 3 монстра (погоня `17.2 / 17.8 / 18.5` studs/s, `Peek 0.75` с, LOS через `Workspace:Raycast`, скрытность в `HidingSpots`, притяжение к шуму ремонта, активный патруль секторов). Проверки `stylua --check`, `selene src/`, `rojo sourcemap` — `PASS`.
- **Track A (`assets/reactor_v7_8/`, офлайн поверх `V7.7`):** `ReactorV7_8.blend` (`SHA-256: 2509cec524333f04ff050d9265ae713ee9c98db34b74e87169c7699a477325bf`), открыт в Blender 5.3.1 через MCP (`2 340` объектов). В Roblox Studio **не импортировалась** (`v390`).
  - **Изменения:** перекрыты лишние проходы `SEALED_RUNS` (`Boiler 14→7`, `Cooling 13→7`, `Electrical 20→8`); объём `Brine` и свет в `Cooling` переведены к бездне Subnautica (`Depths_001 mean=9.0, dark<15=75.1%`); заменены `Capstan.011` (`V78 HydroMillWheel`, 32 сегмента) и `Pressure rotor` (`V78 HydroTurbine`, 28 сегментов), обновлены `CoolingFuse01..04` + кожухи + `BoxDock01..04` + декор причала вне `Air 6`; `Electrical` разделён по цвету от `Boiler` (`r/b 0.88` против `3.48`), подсушена плитка `12 | Substation tile`, удалены `AisleWiring`/`AisleBreaker`/`AisleBreaker_Handle`/`AisleRelay`, добавлены пролёты `V78 BayWiring`/`BayRelay`/`BayBreaker` и шинная галерея `V78 VaultBusbars` (`Y=306.1, Z=11.5`); в `Boiler` переименована вывеска `STEAM MAIN`, добавлены стояки `V78 ValvePipe01..03` и высветлены потолки `BoilerKilns`/`BoilerStack`; в `Hub` сдвинуты частицы пыли, добавлена `V78 HubUpperTruss` и разная обвязка порталов лифтов.
  - **Проверки:** `check.py` — `PASS 0 errors 41 targets` (`103` исходника, `74` активные / `773` всего ламп, треугольники `781 527 → 818 527`); `export.py` — `Atlas 27 / 36`, `843 757` GLB-треугольников с текстом; `verify.py --factory-startup` — `PASS`; `plates.py` — `40 frames / SHA / ROI PASS`.
  - **Независимый ре-аудит (`Gemini Helium Medium`):** `Hub 6.0→6.1`, `Boiler 5.2→5.5`, `Cooling 3.7→4.0`, `Electrical 4.2→4.9` — вердикт **`NEEDS WORK (< 6.5)`**. Упор в ограничения базы V7.5 (прямоугольные решётки, зеркальные `ElectricalCells` и `Slipway/Air`, коробочные пропсы) плюс локальные правки (`STEAM MAIN`, обрывок `MES...`, плоские лопасти турбины, одинокая бочка в `Depths`, пустые стенки `01/03` в `Hub`). Отчёт: [assets/reactor_v7_8/README.md](assets/reactor_v7_8/README.md).


## 2026-12-25 — Реакторный блок №66: V8 (сборка Astra, локальный экспорт, рендеры и ре-аудит)
- **Сборка и контракт (`assets/reactor_v8/`):** Astra собрала `ReactorV8.blend` (`SHA-256: e8fcfa406319d22a837a5553025367092ceb7b0e87c01c5d968336480b2eafef`) поверх неизменяемой `V7.8` по [REACTOR_V8_BRIEF.md](REACTOR_V8_BRIEF.md); открыта в Blender 5.3.1 через MCP (`2 412` объектов, `74` активные лампы). В Roblox Studio **не импортировалась** (`v390`).
  - **Изменения:** в `Cooling` пересобрана криволинейная турбина без лишних стоек, добавлен затонувший батискаф в `Depths`, выровнен подводный свет (`dark<15`: `CoolingMill 64.0%`, `CoolingTurbine 62.3%`, `Depths 56.5%`), доработаны кожухи `Fuse`/`Box` и спуски; в `Electrical` сломан копипаст `ElectricalCells` (открытые створки, провисшие жгуты, кабель на полу, сетчатые клетки), добавлены расширительные баки и подмезонинная ферма в `ElectricalVault`, улучшены `Wiring` (без `MES...`), `Relay` и `Breaker`; в `Boiler` освобождена табличка `STEAM MAIN` и улучшен манометр у `BoilerKilns`; в `Hub` добавлены номера шахт `01 / 02 / 03` и убраны белые листы с пола.
  - **Проверки:** `check.py` — `PASS 0 errors 41 targets` (`840 587` треугольников, `74` активные лампы, `25` каналов мигания, `30` материалов, петли `7 / 7 / 8`); автономный `export.py` — `Atlas 24 / 36`, 4 GLB (`Hub 15.84`, `Boiler 19.36`, `Cooling 18.08`, `Electrical 23.28` MB); `verify.py --factory-startup` — `PASS` (`845 394` GLB-треугольников; в `V8 Broken cell C` дедуплицированы `12` компланарных треугольников: `3860 → 3848`); `plates.py` — `40 frames / SHA / ROI PASS`.
  - **Независимый ре-аудит (`Gemini Helium Medium`):** `Hub 6.1→6.3`, `Boiler 5.5→6.2`, `Cooling 4.0→5.8` (`+1.8`), `Electrical 4.9→6.6` (`+1.7`, прошла порог `6.5`). Формальный вердикт `NEEDS WORK`: тёмный офлайн-рендер `Cooling_001` (`luma 15.76`, `bottom_right 3.63`), гранёный бак-расширитель в `ElectricalVault`, простые цилиндры котлов в `Boiler` и симметрия `Hub`. Отчёт: [assets/reactor_v8/README.md](assets/reactor_v8/README.md).


## 2026-12-25 — Реакторный блок №66: V8.1 (локальный полиш, 5 GLB < 20 MB и ре-аудит)
- **Локальный полиш (`assets/reactor_v8_1/`, без расхода квоты Astra):** собрана `ReactorV8_1.blend` поверх неизменяемой `V8`, открыта в Blender 5.3.1 через MCP (`2 427` объектов, `74` активные лампы). В Roblox Studio **не импортировалась** (`v390`).
  - **Исправления:** заменены гранёные расширительные баки на гладкие 32-сегментные `V81 Conservator030/.031` со смотровыми стёклами; поднят контровой свет наземного `Cooling_001` (`luma 15.76→21.93`, `bottom_right 3.63→14.55`, `0.0%` пересветов) и окружения `CoolingFuse01..04`; разведены по силуэтам котлы `BoilerKilns` (`V81 Kiln01Dress`) и `BoilerStack` (`V81 Kiln04Dress`); добавлена начинка `V81 WiringDetail` в `WIRING` (DIN-рейки, шина, 3 индикатора); добавлен асимметричный декор в `Hub` (`V81 HubLeftRig`, `V81 HubRightRig`, `V81 HubCrane`, `V81 HubFloorCable`); вычищены `12` компланарных треугольников в `V8 Broken cell C`; усилена амплитуда цикличного мигания (`×1.45`); пакет `Electrical` разбит на `Electrical_A.glb` (`9.63 MB`) и `Electrical_B.glb` (`15.80 MB`).
  - **Проверки:** `check.py` — `PASS 0 errors 41 targets` (`845 451` треугольников, `74` активные лампы, `25` каналов мигания, `30` материалов, `18` рамп, петли `7 / 7 / 8`); `export.py` — `Atlas 24 / 36`, 5 GLB `< 20 MB` (`Hub 15.92`, `Boiler 19.51`, `Cooling 18.08`, `Electrical_A 9.63`, `Electrical_B 15.80` MB); `verify.py --factory-startup` — `PASS` с **`0` дедупликациями** по всем 1 475 мешам; `plates.py` — `40 frames / SHA / ROI PASS`.
  - **Независимый ре-аудит (`Gemini Helium Medium`):** `Hub 6.3` (`Fair 6.7 / Atm 6.5`), `Boiler 6.2` (`Fair 6.5 / Atm 6.5`), **`Cooling 5.8→6.5` (PASS, `+2.8` к V7.7)**, **`Electrical 6.6` (PASS, `+2.4` к V7.7)**. Во всех четырёх зонах честность и атмосфера `>= 6.5`; остаточные `0.2–0.3` по разнообразию в `Hub`/`Boiler` связаны с базовой маской луж и модульными стенами V7.5. Отчёт: [assets/reactor_v8_1/README.md](assets/reactor_v8_1/README.md).


## 2026-12-26 — Реакторный блок №66: импорт и интеграция V8.1 в Roblox Studio (`v399`, `af768fe`)

- **Резервная копия:** старая арена V3 сохранена целиком в `ServerStorage.BeforeV81_RadioTowerArena`.
- **Загрузка моделей через Open Cloud (аккаунт `11919799843`, 6 постоянных Model-ассетов, 0 отдельных Image-загрузок):**
  - `Hub.glb` → `ReactorV81_Hub` (`72354450615770`, `202` MeshParts, Approved).
  - `Boiler.glb` → `ReactorV81_Boiler` (`71551842832434`, `402` MeshParts, Approved).
  - `Cooling_A.glb` → `ReactorV81_Cooling_A` (`101399399769906`, `194` MeshParts, Approved) и `Cooling_B.glb` → `ReactorV81_Cooling_B` (`84431193480944`, `195` MeshParts, Approved). Исходный `Cooling.glb` (`389` мешей) дважды падал с `Unknown Error` на сервере Open Cloud; без изменения оригинала выполнен сплит на две половины (`194 + 195 = 389` мешей, `10.73` + `9.39` МБ), обе одобрены с первой попытки.
  - `Electrical_A.glb` → `ReactorV81_Electrical_A` (`96618272145963`, `268` MeshParts, Approved).
  - `Electrical_B.glb` → `ReactorV81_Electrical_B` (`113479034395262`, `269` MeshParts, Approved).
  - Итого `1 530` MeshParts ([roblox_assets.json](../assets/reactor_v8_1/export/roblox_assets.json)), авто-создано Roblox 15 Image-ассетов (`71266498646682`, `73691457510906`, `77765909424992`, `77810940828789`, `82817014592579`, `85040891518118`, `90017886258895`, `99460560134991`, `101362804729456`, `102758285091784`, `115220535081457`, `118285280448280`, `124375867976736`, `125381400075460`, `134517613304524`).
- **Позиционирование и исправления импорта (`ORIGIN = (2000, 300, 0)`):**
  - Масштаб `1:1` (`GetScale() = 1`, без пересчёта): `Zone0_Hub` (`192×39×192`, пол `Y = 300.0`), `Zone2_Boiler` (`312×36×392`, пол `Y = 236.0`), `Zone1_Cooling` (`360×117×464`, настил `Y = 148.0`, зеркало воды `Y = 145.0`, дно `Y = 64.0`), `Zone3_Switchgear` (`324×31×422`, пол `Y = 12.0`).
  - Убран поворот камеры импортёра + разворот на `180°` вокруг `Y` по опорным мешам (`Hub_Shell`, `Boiler_Shell`, `Cooling_Shell`, `Stand CoolingBox01`, `Electrical_Shell`, `Stand Breaker`) с точностью до `0.01` stud.
  - Исправлен сбой TexturePack (`EmissiveMaskContent = rbxassetid://6` на 1 467 Atlas-мешах): все `1 467` Atlas-частей переведены на `TextureID = rbxassetid://134517613304524` + `Material.Metal` / `Material.Concrete` (циферблаты, осциллографы, ржавчина, вентили и трансформаторы читаются без ошибок и без белого выцветания); `64` PBR `SurfaceAppearance` (`Wet`, `Brick`, `Tile`) сохранены без изменений.
  - Коллизии и мобильная оптимизация: все `1 530` деталей закреплены (`Anchored = true`, `CastShadow = false`); `CanCollide = true` на плитах/стенах (`29`), `Pier promenade` / `Pier promenade.001` (`2`), твёрдых блоках и баррикадах (`157`), рампах/мостиках/слипвеях (`23`, `CollisionFidelity = PreciseConvexDecomposition`); `CanCollide = false` на полых арках/тоннелях (`82`) и декоре (`1 235`); скрыты статические `CoolingFuse01..04`.
  - Собраны игровые контейнеры в `Workspace.Map.RadioTowerArena`: `PlayerSpawns`, `ZoneVolumes`, `SafeZones`, `ReactorCore`, `StatusBoard.ScreenPart`, клонированный 3-мониторный `ReactorDispatchDesk` (`1996.85, 300, 14.8`), `LiftPortals`, `BoilerValves` (5), `SteamVents` (6), `WaterVolume` (`Y = 145`), `CoolingValves` (4), `CoolingBoxes` (4), `AirPockets` (8), `FusePanels` (6), `FuseSpawns` (9), `HidingSpots` (16), `316` вейпоинтов, `74` манифестных + `18` бестеневых коридорных источников света.
- **Скрипты (`af768fe`, Rojo live-sync):** обновлены `Reactor66Config.luau`, `RadioTowerMinigameService.luau`, `RadioTowerMinigameController.luau` (динамический порог всплытия от `WaterVolume`), `ReactorCameraFeed.luau`. Проверено: `stylua --check`, `selene src/` (`0` ошибок, `0` предупреждений), `rojo sourcemap` — PASS.
- **Проверки и сохранение:**
  - `PathfindingService`: Котельная `5/5` PASS, Электрощитовая `6/6` PASS; рейкасты опоры (`RespectCanCollide = true`) на всех точках спавна, входа и настилов `Cooling` — `100%` твёрдый пол.
  - Живой Play-тест всех 4 зон (`Hub → Boiler → Cooling [подводный триггер ReactorUnderwater=true] → Switchgear`): `0` ошибок Luau, `0` ошибок `TexturePack`, все 3 монстра (`BoilerStalker66`, `CoolantEel66`, `Beacon66`) заспавнены, сняты и проверены скриншоты всех 4 зон.
  - **Замечание по пакетам (`isPackage = true`):** все 6 вставленных моделей связаны с загруженными пакетами; исправления сцены (поворот, коллизии, `TextureID`) хранятся только в локальной копии плейса.
  - Плейс сохранён в Studio Edit: **версия 399** (память Edit `1010 MB`).

## 2026-12-26 — Реакторный блок №66 V8.1, живой QA и исправления

Проверен The Station #66, placeId `101400960448860`, `Workspace.Map.RadioTowerArena`, начало координат `(2000, 300, 0)`. База — плейс 399, ветка `codex/station66-playtest`, HEAD до прогона `55f1e26`. После остановки Play вызов `save_place` в Edit вернул `Saved`, Team Create, **версия 403**. Публикации не было. В открытой сессии `game.PlaceVersion` по-прежнему показывал исходную 399. Перенос старой сцены хранится в плейсе, отдельно от Luau в Git.

### Что воспроизведено и исправлено

- При входе в воду персонаж успевал провалиться с Y=142 до 130,5 до получения состояния с сервера. При подходе из глубины на выходах 01 и 02 он попадал под настил. В `RadioTowerMinigameController` движение теперь рассчитывается в `PreSimulation` по локальным границам `WaterVolume` с компенсацией гравитации. Перед кромкой проверяется наличие `Slipway` впереди, чтобы успеть подняться на склон. Сервер продолжает определять подводное состояние и эффекты. При зеркале Y=145 порог `_waterClimbY` равен 143,65.
- На пути к 05 и 07 рейкасты попали в невидимые стены `Scour flooded works_00` и `Ballast flooded works_05` из `Workspace.R75Stage.Zone1_Cooling.Collision`. Вся тестовая сборка V7.5 частично перекрывала V8.1. В Play проверен перенос папки, затем в Edit она целиком перемещена в `ServerStorage.R75Stage` (2 578 потомков, без скриптов). Данные сохранены. Для сравнения старую сцену можно вернуть в отдельной копии плейса. `R75Import` не пересекает арену и оставлен на месте.
- В соло на iPhone 7 аварийный шильдик заходил под HUD и выходил за правый край. Относительное смещение изменено с `(5, 3, -5.5)` на `(3, 1.8, -8.5)`. При взгляде вдоль −Z из точки прибытия все углы попадают в экран, проекция X≈368–497 при ширине 666. Верхние уведомления также больше не заходят под кнопки администратора. [До](reports/reactor-v81-qa/PlateBefore.jpg) · [После](reports/reactor-v81-qa/SwitchFinal.jpg).
- Когда оператор включал `SwitchgearPhaseAssist` при уже открытой турбине, сервер фиксировал усиление, но клиент продолжал использовать прежний диапазон. Теперь сервер обновляет `ActiveRepair.Assist`, а `ReactorTactileGames` меняет допуск 0,40–0,66 → 0,28–0,78 → 0,40–0,66 без пересоздания прибора. В тесте с тремя клиентами подсказка сменилась при активации и вернулась после 18 с, в обоих случаях `sameDial=true`.

### Результаты Play

| Проверка | Наблюдение |
| --- | --- |
| [Hub](reports/reactor-v81-qa/HubReal.jpg) и лифты | Пройдены штатные ProximityPrompt и спуски по 12 с. Состояния доступности 100 → 010 → 001. [−32 м](reports/reactor-v81-qa/Ride1.jpg), [−64 м](reports/reactor-v81-qa/Ride2.jpg), [−96 м](reports/reactor-v81-qa/Ride3.jpg). Корень персонажа после высадки на Y≈239, 151, 15 соответственно. Рейкасты по семи точкам у каждого выхода нашли пол на Y=236, 148, 12. |
| Обморожение | В соло каждый из трёх монстров перевёл игрока в `IsDowned`, затем лифт вернул его в Hub с 0, 1 и 2 закрытыми зонами. Отдельно в бассейне вызван `ReviveService.DownPlayer` для всех трёх участников. `LiftReturning` → Hub, все трое на Y≈303, у всех `IsDowned=false`, закрыта Котельная, доступен только бассейн. |
| [Котельная](reports/reactor-v81-qa/BoilerPhone.jpg) | [BoilerStalker66](reports/reactor-v81-qa/BoilerStalker.jpg), габариты ≈6,67 × 8,39 × 3,79 studs. Walk → Run → Kill, оглушение от BoilerHorn. Путь от входа к 5/5 рабочим позициям в 6 studs перед вентилями в радиусе взаимодействия. Внутри самих корпусов Pathfinding возвращал NoPath. |
| [Бассейн](reports/reactor-v81-qa/PoolFinal.jpg) | [CoolantEel66](reports/reactor-v81-qa/Eel.jpg), ≈3,41 × 2,46 × 11,09. Swim → Lunge → Kill, оглушение от CoolingShock. [При включённом фонаре виден стержень](reports/reactor-v81-qa/RodLit.jpg), дальность фонаря 26, FogEnd 28, с сонаром 64. Без света отдельные участки почти чёрные. |
| Рампы | В сцене восемь выходов. На повторном прогоне 01–08 от Y=134 с движением к настилу и взглядом вверх все 8/8 дали Concrete, Y≈151, без Jumping, `ReactorUnderwater=false`. При обратном спуске по 08 Y плавно изменился с 151 до 129,7 за 3 с, под водой флаг стал true. [Под кромкой до исправления](reports/reactor-v81-qa/Ramp1.jpg) · [Выход 07 с фонарём](reports/reactor-v81-qa/RampLight.jpg). |
| [Электрощитовая](reports/reactor-v81-qa/SwitchFinal.jpg) | [Beacon66](reports/reactor-v81-qa/BeaconPatrol2.jpg), ≈5,82 × 10,03 × 4,37. Walk → Peek → RunStart → Kill, SwitchgearFlash оглушил Маяк. Доступны 6/6 щитков. У всех трёх монстров на клиенте подтверждено изменение Bone.Transform в движении. |
| [Стойка](reports/reactor-v81-qa/DeskActive.jpg) | На трёх клиентах все три SurfaceGui активны. Центральный ViewportFrame показывает копии реальных мешей [Котельной](reports/reactor-v81-qa/CCTVBoiler.jpg), [бассейна](reports/reactor-v81-qa/CCTVPool.jpg) и [Электрощитовой](reports/reactor-v81-qa/CCTVElectrical.jpg). В последнем прогоне 140, 81 и 138 MeshPart. При стриминге число меняется, в одном раннем замере Котельной было 12. |
| Операторы | При 0 Tier 1 отклонён, при 1 доступен Tier 1 и отклонён Tier 2, при 2 сработали BoilerBeaconBoost, CoolingShock и SwitchgearPhaseAssist. Баннер разряда стартовал с 2,50 с. От команды до наблюдения оглушения прошло 2,58 с с учётом доставки и частоты опроса. У пловца WalkSpeed 16 → 8 → 16. |
| Device Simulator | iPhone 7, LandscapeSensor, 667 × 375, клиент 666 × 374, PreferredInput.Touch. Через сенсорные события пройдены [вентиль](reports/reactor-v81-qa/Wheel.jpg), [рычаг](reports/reactor-v81-qa/Lever.jpg) 6/6, [обе защёлки стержня](reports/reactor-v81-qa/Latch.jpg) для трёх коробок, [ПН-2](reports/reactor-v81-qa/Fuse.jpg), [50 Гц](reports/reactor-v81-qa/Turbine.jpg) и [BreakerSurge](reports/reactor-v81-qa/Breaker.jpg) с удержанием ввода. Все флаги финального щита true, раунд завершён. Краткие подсказки читаются мелко. Проверка на физическом телефоне не проводилась. |

[Протокол трёх клиентов](reports/reactor-v81-qa/three-clients.txt). После имени зоны и этапа указаны число операторов, оглушение, ускорение ремонта, помощь турбине, срок сонара (при отсутствии пропущен), признак погружения и скорость. Для отдельных сценариев использовались перемещение к точкам, ускоренные повторные поездки и DebugBoardPlayer/DebugCompleteCurrentZone. В первом соло-прогоне задачи завершены через интерфейс. Для многопользовательского теста команды пульта отправлялись клиентами через RadioTowerAction. Это проверка игровых узлов, без непрерывного пешего обхода всей карты и перебора всех ракурсов CCTV.

### Edit и консоль

- Сохранены шесть PackageLink у `V81_Hub`, `V81_Boiler`, `V81_Cooling_A/B`, `V81_Electrical_A/B`. Закреплены 1 530/1 530 MeshPart, 211 с коллизией, 1 467 с текстурой атласа. Все 94 включённых источника света зон находятся вне этих шести моделей. Обновление или замена пакетов может откатить локальные настройки мешей и нарушить совмещение с внешним светом. Доступ к AutoUpdate из MCP ограничен. Не отвязывали и не обновляли пакеты. Перед обновлением сверить указанные числа, повороты и свет в копии.
- `get_console_output` на чистом финальном старте показал готовность клиента и сервера, предупреждение Studio о недоступном DataStore и три сообщения `203785492`. Ошибок игровых Luau и TexturePack не обнаружено. Поиск ID в src, свойствах, атрибутах и скриптах Edit и Client не дал совпадений. В установленном `%LOCALAPPDATA%\Roblox\Plugins\Rojo.rbxm` найден `Assets.Sounds.Notification` с этим ID. Плагин рекурсивно передаёт URL в PreloadAsync. По MarketplaceService это аудио Pop Close Sound, в логе AssetProvider запрос KTX2. Исправлять следует предзагрузку в плагине, исключив аудио из списка изображений. Удалять в плейсе нечего. Плагин не изменялся, предупреждение остаётся.
- Rojo 7.7.1 подключён к TheStation66. Временные Studio-тесты удалены из src и Edit до сохранения. Симулятор возвращён в default, качество Automatic. `stylua --check src/shared src/server src/client`, `selene src/` и `rojo sourcemap default.project.json -o sourcemap.json` завершились с кодом 0. Selene показал 0 ошибок и предупреждений.


## 2026-12-26 — Загрузка и подключение аудиопакета `reactor_v2` (18 ассетов)

Все 18 OGG загружены в Roblox Open Cloud (аккаунт `11919799843`, все `done: true`, `Active`, `isPublished: true`), таблица ID сохранена в `assets/audio/reactor_v2/roblox_audio_ids.json`. Для лифта утверждён 15-секундный трек `Gentle Stinger`; резервный мрачный вариант `Broken Shaft` сохранён локально как `music_reactor_lift_dark.ogg`.

### Загруженные Asset ID

| Ключ | Asset ID | Источник |
| --- | --- | --- |
| `ReactorHub` (и `RadioTower`) | `78947480313874` | Google Flow Music (`Chernobyl Control Room`, 48.2 с) |
| `ReactorBoiler` | `102679127413053` | Google Flow Music (`Subterranean Furnace`, 53.2 с) |
| `ReactorCooling` | `129365047918119` | Google Flow Music (`Void Depths`, 58.2 с) |
| `ReactorSwitchgear` | `128042688513274` | Google Flow Music (`Silent Current`, 54.6 с) |
| `ReactorLift` | `73081766242288` | Google Flow Music (`Gentle Stinger`, 15.2 с) |
| `AmbReactorHum` | `103710406276467` | `sfx_pack/ogg/amb_reactor_hum.ogg` (Approved) |
| `MonsterGrowl` | `103061856834972` | ElevenLabs v3 (замена стока `9113980319`) |
| `Heartbeat` | `132113400182457` | ElevenLabs v3 (замена стока `6556968450`) |
| `FirecrackerBlast` | `81977002378027` | ElevenLabs v3 (замена стока `18412266536`) |
| `ShopBuy` | `127761378391722` | ElevenLabs v3 (замена стока `1319346243`) |
| `MetalDoorOpen` | `88747590657513` | ElevenLabs v3 (замена стока `7309105153`) |
| `StaticGlitch` | `129671158696180` | ElevenLabs v3 (замена стока `9119592127`) |
| `ButtonClick` | `107116312076532` | ElevenLabs v3 (чинит клики `WarehouseMonitors` + `ReactorMonitors`) |
| `ItemPickup` | `117799237257002` | ElevenLabs v3 (подбор стержней и ПН-2 вместо `ShopBuy`) |
| `LiftArriveChime` | `80675509665776` | ElevenLabs v3 (прибытие лифта вместо `RadarBeep`) |
| `LiftRideLoop` | `113362070453894` | ElevenLabs v3 (фоновый ход грузового лифта) |
| `TurbineSyncLock` | `110676431435224` | ElevenLabs v3 (фиксация 50 Гц) |
| `BreakerSnap` | `121336848307863` | ElevenLabs v3 (рубильники `BreakerSurge`) |

### Подключение в `src/`
- `AudioConfig.luau`: заменены сток `RadioTower`, ошибочный `AmbReactorHum` (ранее ссылался на музыку Склада) и 6 стоковых SFX; добавлены 5 треков зон/лифта и 6 новых SFX.
- `AudioController.luau`: добавлен `SetTrackOverride(trackId, restart)` с приоритетом `ReactorLift` над погоней.
- `RadioTowerMinigameController.luau`: переключение музыки по подзонам (`Hub` / `Boiler` / `Cooling` / `Switchgear`), запуск `ReactorLift` + `LiftRideLoop` в поездке, `LiftArriveChime` на прибытии и `ReactorAlarm` на предупреждении `CoolingShock`.
- `RadioTowerMinigameService.luau`, `ReactorTactileGames.luau`, `ReactorMonitors.luau`, `ElevatorController.luau`: подключены `ItemPickup`, `TurbineSyncLock`, `BreakerSnap`, `ButtonClick` и `LiftArriveChime`.
- **Бюджет ElevenLabs:** на 12 новых SFX потрачен 371 кредит (`13 255 → 12 884`).

## 2026-12-26 — Полный 3D и аудио-аудит игры, правки Astra (Studio v405 → v406)

- **Аудио:** все 18/18 загруженных ассетов `reactor_v2` в статусе `Approved`, предзагрузка `SoundService` прошла без ошибок (`TOTAL=19 BAD=0`), остаток ElevenLabs — `12 884` кредита.
- **Чистка `Workspace` (v405):** проверены `Map/*` (`0` незакреплённых деталей, `0` битых `EmissiveMaskContent`, `0` пустых `MeshId`, `3` тени всего: `Hub_Lobby`, `CabinArena`, `ArchiveArena`). В `ServerStorage.BeforeFullQACleanup` перенесены `R75Import` (238 незакреплённых деталей), `Scary guy 2` и 4 незакреплённых `Wooden Plank` у двора Дома. Плакат кота `Workspace.Part` (`64.7, 34.2, 942`) и `Sec1_SW_LiquidDrums_84` оставлены.
- **Плейтест и визуальный аудит (13 кадров):** в консоли `0` ошибок Luau и `0` новых ошибок аудио (кроме известного предупреждения плагина `Rojo.rbxm` про `203785492`). Независимый аудит (`Gemini Helium Medium`): Архив `5/5`, Вестибюль `4/5`, Дом `4/5`, Электрощитовая `4/5`. Выявлены просвет в Котельной, пересечение пультов в Хабе реактора и две устаревшие блочные комнаты (`DispatcherRoom`, `Finale_NewYearRoom`).
- **Правки Astra (`ses_d4e3e1c8effevDxM0030fRIT2T`, сохранено в Edit v406, +12 треугольников, все 6 `PackageLink` V8.1 нетронуты):**
  - `Zone2_Boiler`: щель в верхнем левом шве за котлом закрыта `FeedPumps_VaultCap` (`1991.5, 253.32, -3`, тёмный бетон, `CastShadow = false`, проверено `253/253` лучами).
  - `Cooling Aft` (`2000, 122.5, -422.5`): стена сплошная (`861/861` попаданий), заглушка не потребовалась.
  - `Zone0_Hub`: `ReactorDispatchDesk` смещён в `(2018.75, 303.27, 9.15)` без пересечения с задней белой аналоговой консолью; дистанция между `Post_Anchor` `5.6` studs (норма `<= 12`).
  - `MailSackCorner` (`-25.5, 7.45, -18.5`) оставлен — декоративный мешок с материалом `Fabric`.
  - Наклонные доски за правым окном чердака Дома — штатный наружный декор `StormBoard`.
- **Повторная проверка (Edit v406):** сняты новые кадры `Hub` и `Boiler` — просвет полностью закрыт, оба пульта в Хабе разнесены и читаются. Посадку оператора за смещённым `ReactorDispatchDesk` нужно дополнительно проверить в Play.
- **Кандидаты на переделку в Blender:** `Finale_NewYearRoom` (`~30×16×32` studs, кубичная ёлка и голая коробка) и `DispatcherRoom` склада (`WarehouseMinigameService.luau:L3087`, старый блочный интерьер с неоном).

## 2026-12-26 — Полная интеграция босса «Дежурный №66» (плейс v423)

- **Сохранение плейса:** TeamCreate `v423` (`placeId: 101400960448860`, режим `Edit`). Чекпоинт после восстановления материалов — `v419`.
- **3D-ассеты в Open Cloud (`11/11 Approved`):**
  - `DezhurnyBoss66`: `119430548540213`, `FloorHammer66`: `114914589451296`, `WallBlade66`: `113679253484148`, `CeilingTurret66`: `87193722844125`, `SurgePylon66`: `125870666606569`
  - `FinaleTrapRoom_A/B/C`: `79655214241400` / `137302863833949` / `134216820221436`
  - `BossArena66_A/B/C`: `77175141529460` / `104680045326523` / `123135615092576`
- **Сцена и материалы:**
  - Восстановлены цвета и материалы для `29/29` мешей без `SurfaceAppearance` в `Finale_NewYearRoom` и `447/447` в `BossArena66` (сверка с GLB, без пропусков и дублей).
  - Приглушены 12 боковых табличек `CRT_Enclosure_*.001/.011` (`Neon` → `SmoothPlastic`).
  - Старые коробки `GiftBox_Host`, `GiftBox_Friend1..3` из `Workspace.Interactables` перенесены в `ServerStorage.BeforeBoss66Finale`.
  - В `ReplicatedStorage` и `ServerStorage.Assets` присутствуют все 5 папок анимаций (10 клипов: `DezhurnyBoss66Animations`=6, `FloorHammer66Animations`=1, `WallBlade66Animations`=1, `CeilingTurret66Animations`=1, `SurgePylon66Animations`=1).
- **Аудио в Open Cloud (`12/12 Approved`, `PreloadAsync BAD=0`, остаток ElevenLabs `12,653` кредита):**
  - Интершум без музыки (`flowmusic.app`, `Intershum`, 60,2 с): `BossAmbience` — `rbxassetid://81845312761474`.
  - Механические SFX (`elevenlabs.io/app/sound-effects`, все 12 SHA-256 уникальны):
    `BossTrapOpen` `122132826741326`, `BossHatchOpen` `83653210198987`, `BossHammerSlam` `135451379408408`, `BossBladeSwipe` `140281437069225`, `BossClawGrab` `77739875046610`, `BossClawThrow` `78237694006808`, `BossTurretSweep` `95692212806473`, `BossSurgeCharge` `80932729732106`, `BossSurgeDischarge` `123007569321941`, `BossOverload` `75644686191800`, `BossShutdown` `129030769823191`.
- **Изменённые файлы в `src/` (7 файлов):**
  - `src/shared/Config/AudioConfig.luau` — добавлены `BossAmbience` и 11 механических SFX.
  - `src/client/Controllers/MonsterAnimatorController.luau` — подключены 5 папок анимаций босса/атак, `KfsActionHoldEnd`, `KfsActionLoop` и поиск моделей по `Workspace:GetDescendants()`.
  - `src/client/Controllers/AudioController.luau` — приоритет `BossAmbience` над `Finale` во время боя и пространственная озвучка речи Дежурного через 4 потолочных динамика `BossSpeaker_1..4` (`EqualizerSoundEffect` + `ReverbSoundEffect`). Исправлен поиск через `GetDescendants()`, так как динамики лежат внутри `BossSpeakerModel_1..4`.
  - `src/client/Controllers/DialogueController.luau` — скрыты всплывающие окна и угловые плашки во время боя, голос маршрутизируется в `AudioController.PlayBossPaSound`.
  - `src/client/Controllers/Boss66Controller.luau` — исправлен `Face = Back` на `Boss66ScreenCarrier`, фильтр `ArenaWallScreen_%d+` (ровно 7 экранов), управление 6 анимациями босса и 4 ригами атак с точными координатами крепления, подключены все 11 SFX, убраны текстовые баннеры для реплик в бою, ширина `BossBanner` сужена до `0.52` (макс. `520px`).
  - `src/server/Services/Boss66Service.luau` — `openTrapdoors`/`restoreTrapdoors` двигают все 5 частей каждой створки и отключают `CanCollide`; `Init()` гарантирует наличие 5 папок анимаций в `ReplicatedStorage` и ставит `Idle` на `DezhurnyBoss66`.
  - `src/server/Services/FinaleService.luau` — при наличии `BossArena66` пропускается поиск старых `Workspace.Interactables.GiftBox_*`, подарки спавнятся на `GiftSlot_1..3` / `RealGiftRig`.
- **Результаты проверок и плейтеста:**
  - `stylua --check`, `selene src/` (`0` ошибок, `0` предупреждений), `rojo sourcemap` — пройдены.
  - `Play`: `TriggerTrap` открыл все `5/5` частей левой и правой створок (`CanCollide = false`), перевёл в `BossArena66`, `BossAmbience` (`v=0.36`), `PA=4(play=4,eq=4,rev=4)`, `CORNER=false`, `WRAP=false`, `GUIS=7` (`ArenaWallScreen_1..6:Front`, `Boss66ScreenCarrier:Back`). Все 4 рига атак заспавнились с `KfsAnimFolder`. После `Boss66Defeated=true` и `MatchStateChanged { Phase = "Finale" }` музыка переключилась на `Finale` (`v=0.45`), снег из люка и зелёный статус `Happy2027` включились.
  - Консоль: `0` Luau-ошибок, `0` новых ошибок аудио/текстур (только предупреждение DataStore в Studio и `203785492` из плагина `Rojo.rbxm`).
- **Замечания на будущую полировку:** при `Reboot2027` свет в центре арены ярковат (`Brightness = 2.2` на перекрашенных лампах); многопользовательский тест на 3 реальных смартфонах пока не проводился.

## 2026-12-26 — Настоящая финальная комната «Новый 2027 год» (`TrueFinaleRoom`, плейс v428)

- **Сохранение плейса:** TeamCreate `v428` (`placeId: 101400960448860`, режим `Edit`, без публикации). Промежуточный чекпоинт сборки — `v427`.
- **3D-пакеты в Open Cloud (`4/4 Approved`, 51 678 треугольников суммарно):**
  - `TrueFinaleRoom_A`: `97624035596671`
  - `TrueFinaleRoom_B`: `81811327627830`
  - `TrueFinaleRoom_C`: `115504286554820`
  - `TrueFinaleRoom_D`: `105186023742078`
- **Сцена (`Workspace.Map.TrueFinaleRoom`):** собрана в точке `(-420, 40, -78)` с выравниванием `180°` по Y (`err = 0.000`, `PackageLink` сняты только с этих 4 новых импортов), добавлены 10 коллайдеров, 7 источников света (1 с тенями), маркеры `TrueSpawn_1..4`, `TrueGiftSlot_1..4`, `TrueSummaryBoard` и зона `Workspace.Zones.Zone_TrueFinale`. Для `FrostBorder` и `Garland_Tinsel` настроены `SurfaceAppearance` с `AlphaMode = Transparency`, статичные `TrueGift_1..3` скрыты.
- **Изменённые файлы в `src/` (9 файлов):**
  - `src/shared/Config/Boss66Config.luau` — добавлен блок настроек `Boss66Config.TrueFinale`.
  - `src/shared/Config/AudioConfig.luau` — привязка `Zone_TrueFinale = "Finale"`.
  - `src/server/Services/ZoneService.luau` — добавлена зона `Zone_TrueFinale` в `TRACKED_ZONES`.
  - `src/server/Services/FinaleService.luau` — спавн `TrueSummaryBoard` и динамических подарков на `TrueGiftSlot_1..4`, салюты за окном и `teleportTeamToTrueFinale()` при `StartTrueCelebration()`.
  - `src/server/Services/Boss66Service.luau` — сброс `TrueFinaleActive = false` в `Init()` и `Abort()`.
  - `src/client/Controllers/HudController.luau` — название зоны `НОВЫЙ 2027 ГОД`.
  - `src/client/Controllers/LightingController.luau` — профиль `TrueFinale` с приоритетом по `TrueFinaleActive` и финальной экспозицией (`ExposureCompensation = -0.52`, `Brightness = 0.18`, `Ambient = (26,20,16)`, `EnvironmentDiffuseScale = 0.16`, `Saturation = 0.04`, `Contrast = 0.12`).
  - `src/client/Controllers/Boss66Controller.luau` — приглушена подсветка `Reboot2027`, скрывается полоса босса при `TrueFinaleActive = true`.
  - `src/client/Controllers/FinaleController.luau` — золотистый переход `TransitionFade`, снег за окном `TrueFinaleSnowVFX` и обновлённый футер карточки подарка (`СМЕНА №66 • 31 ДЕКАБРЯ 2026 → 2027`).
- **Настройка света в Edit (v428):** `CenterWarm = 0.78`, `SouthWarm = 0.55`, `TreeWarm = 0.85`, `TorchiereLamp = 0.72`, `BoardFill = 0.35`, `Lantern_L/R = 1.25`; цвет плафона `Torchiere_Shade` приглушён с `(255,187,88)` до `(205,148,74)`.
- **Проверки и плейтест:**
  - `stylua --check`, `selene src/` (`0` ошибок, `0` предупреждений), `rojo sourcemap` — пройдены.
  - `Play`: `TrueFinaleActive = true`, `Boss66ArenaActive = false`, зона `Zone_TrueFinale`, точные параметры света (`EXP=-0.520`, `BRI=0.180`, `AMB=(26,20,16)`, `EDS=0.160`), читаемая `TrueSummaryBoard`, динамический подарок с промптом, салюты и снег за чистым панорамным окном, карточка подарка.
  - Консоль: `0` Luau-ошибок и `0` новых ошибок ассетов (предупреждение `127560224143684` исчезло); остались только стандартные сообщения Studio про DataStore, TopbarPlus и `203785492` из плагина `Rojo.rbxm`.
- **Превью для телефона:** `true_finale_review.html` (3 кадра из Studio Play с встроенным base64).
- **Следующий шаг:** авторские диалоги, финальная полировка всей игры и многопользовательский прогон на смартфонах.

## 2026-12-26 — final polish (промежуточный, база 6754abc v428)
- Код: src/server/Services/RadioTowerMinigameService.luau — выход последнего полевого, защита спуска и возврата epoch; ревью возврата PASS. Без save/publish, без коммита.
- Проверки: stylua --check (src/shared src/server src/client) PASS; selene src/ 0 ошибок/0 предупреждений; rojo sourcemap default.project.json -o sourcemap.json; git diff --check -- src PASS; синхронизация подтверждена.
- Play: Server+3 клиента старт OK, timeout 55с без драйвера EndTest, уход NOT RUN, 4 зависших процесса; Edit ZonePlus чистый старт OK; ассет 127839330943083 не установлен (источник неизвестен); Edit-кадры только в чате (файлов нет). Бассейн тёмный — перепроверить Play; FakeGiftPrimary коллизия — проверить; 6 люков арены свободны.
- Edit/откат: Samovar Brass #D1A053→#A86E3D, Gold #E3A34A→#E7BD70; FakeGift .001/.002/.003 #F8B33F/#8B0907/#BB0A10→#C68A32/#640E15/#9A1722, .002/.003 Metal→SmoothPlastic; Range BoardFill 18→10, TorchiereLamp 24→17.
- NOT RUN: мобильные сценарии, анимации, полный бой.
- Детали: docs/reports/final-polish/status.md.

## 2026-12-26 — финал v436 (save_place Edit TeamCreate, без публикации и коммита)
- Код: PultService.luau — настоящий финал, перенос команды, ограничение ожидания 5 с и отмена при ловушке; Boss66Service.luau — падение подарка и restore. Ревью без блокеров.
- Проверки: stylua --check src/shared src/server src/client PASS; selene src/ 0 ошибок/0 предупреждений; rojo sourcemap default.project.json -o sourcemap.json; git diff --check -- src PASS.
- Play G_FINALE_NOW: 8.51/9 prompt, 10 частей створок, 4 части подарка Y ~7 до -52.5 синхронно, коллизии и prompt отключены, игрок (-9,-47,-78), бой активен; ранее FloorHammerImpact 2/2 узла до замерзания. Скриншоты HUD белый фон без визуальной проверки.
- Остается: кооп disconnect, Abort, мобильные, остальные атаки, Reboot/финал. Детали: docs/reports/final-polish/status.md.

## 2026-12-26 — актуализация v436 (Edit, без новой версии/публикации/коммита)
- Соло Play №1: штатная ловушка, PA 4/4, CeilingTurret 7/14, FloorHammer 11/22, WallBlade 13/21 суставов, 2 узла, HP 100→66, HUD фазы 2.
- Соло Play №2 (победный): HP 100→66→33→0, 3 реле, SurgePylon66 7/12 суставов и разряды, PA 4/4, антивирус, оверлей, DefeatShutdown → Reboot2027 → Happy2027 (движение 42/53 суставов), TrueCelebration (-426,43,-66), доска, активный GiftPrompt, снег Rate 28, два салюта; 0 клиентских ошибок. Assisted: перемещение и 2×G_REVIVE в победном прогоне без подмены HP/фаз/таймеров.
- Доказательства — телеметрия; кадры белый 3D-фон, визуальная плавность/пересвет, открытие подарка, кооп и мобильный тест не подтверждены.
- P2 (статикой, не доказано): возможный остаточный VFX арены и сброс fade при Abort.
- Детали: docs/reports/final-polish/status.md.

## 2026-12-26 — дополнение после v436 (база 5e5e7fe/v436, Edit, без пересохранения плейса/публикации/коммита)
- src: MonsterAnimatorController (StationWatcher >24°/720°/с, limitArchiveRigYaw ≤720°/с); ArchiveMonsterService (PivotTo 720°/с); Boss66Controller (очистка осиротевших CRT; основной Boss66ScreenCarrier в Workspace, clearVfx его не удаляет); FinaleController (cancelTransitionFade: _transitionSeq/твины/_toastSeq при ResetTrueFinale и перед новым переходом); ReactorCameraFeed (Target 0.14с + интерполяция RenderStepped, snap при смене зоны).
- Проверки: stylua --check src/shared src/server src/client PASS; selene src/ 0/0; rojo sourcemap PASS; git diff --check -- src PASS.
- Play: StationWatcher PASS 177.6→23.13°/кадр, шов Run нога 22.06°, дубли Boss66ScreenCarrier 4→1 на фазах и после победы, Reboot2027→TrueFinale PASS 0 клиентских ошибок. Архив после 1-го патча FAIL 74.49° за 16.6 мс (Humanoid.AutoRotate при MoveTo), добавлен limitArchiveRigYaw; повторный замер НЕ ВЫПОЛНЕН (лимит Codex Acc3, Acc2 мост не переключил, тестер DeepSeek потерял инструменты). Studio в Edit.
- НЕ ПРОВЕРЯЛИСЬ в Play: CRT после Aborted, FinaleController, ReactorCameraFeed — только ревью без блокеров. P2: carrier остаётся до Destroy после победы (один объект).
- Остается: Play-замер Архива ≤12°/кадр, экран босса после Aborted, плавность маркеров CCTV, мобильные и кооп, визуал анимаций.

## 2026-12-26 — итог полировки Архива / Archivist66 (база 4ccc2be/v436, без коммита/публикации)
- MonsterAnimatorController: клиентский limitArchiveRigYaw убран (skinned MeshPart, 33 кости, клиентский PivotTo не авторитетен); сглаживание StationWatcher LastPose оставлено.
- ArchiveMonsterService: hum.AutoRotate=false; Heartbeat в _activeTrove; updateArchivistYaw PivotTo по yaw к _faceTargetPos → MoveDirection → горизонтальной AssemblyLinearVelocity (>0.5) → _heardPos → сохранить yaw; лимит 540°/с; отмена _manualTurnSeq при входе в финнишер; fallback ≤540°/с для не-Archivist.
- Play: старт 74,49°/кадр (4481°/с), клиентский лимит не сработал (54,76°/кадр), серверный патруль 5,18°/кадр (~300°/с), отклонение до 130° при MoveDirection=0 → velocity fallback. Финал: финишер сервер 607,5°/с PASS (клиент 1141°/с — кость/репликация, удар достигает); патруль 51,5 studs за 12с без дрожания; отклонение до 0,13с; НО скачок 54° за 12с (сервер 3160°/с, клиент 3435°/с) — вероятно служебный телепорт, не подтверждено. Клиент 0 ошибок; серверный DataStore отключён Studio API.
- Ранее: StationWatcher PASS 177,6→23,13°/кадр, дубли экранов 4→1, CRT ростер 1 carrier валиден. Aborted/сброс TrueFinaleTransition в Play не проверялись.
- Статика: stylua/selene 0/0/rojo sourcemap/git diff --check PASS. Остается: источник скачка 54°, мобильные и кооп, визуал.
## 2026-12-27 — переработка анимаций: этап 9 и Play-смоук (5909d82)
- Босс: завершены и закоммичены геометрия/синхронизация атак (WallBlade, FloorHammer, CeilingTurret, ClawGrabThrow, SectorSurge), падение команды, Abort/CRT, отмена FinaleService.CancelTrueCelebration; Boss66Controller синхронизирован по KfsActionStartedAt и ClipDuration.
- Play-смоук: найден и исправлен рекурсивный require ZonePlus в клиенте; после фикса сервер и клиент стартуют без Luau-ошибок, снят непустой кадр лобби.
- Проверки: stylua --check PASS, selene 0/0, git diff --check PASS, загрузка новых модулей в Studio Edit OK.
- Отчёт готовности: docs/reports/animation-overhaul/status.md (этапы 1-12; CrouchIdle, этапы 7/8/10/11 и визуальные Play-тесты остаются открытыми). Детали: eel-beacon.md, boss-arena.md.
- Следующий шаг: целевые Play-тесты монстров с записью, исправить CrouchIdle/камеру приседа, закрыть этапы 7/8/10/11 и собрать showcase.html.

## 2026-12-27 — Станция №66: свет реактора и целевые Play-проверки (27.12.2026)
- Код `cfbe612`…`664ccbd`: общие часы и швы (`cfbe612`), механизмы/CCTV/фонарь (`4db64a5`), контрольная точка (`4867fdd`), захваты и Маяк (`e55f0d4`), арена (`5909d82`), загрузка ZonePlus (`a1f45be`), присед и камера (`1547d87`), шаги, замыкание CrouchIdle и подсказка турбины (`2276ff3`), активация ListenerVisual и жизненный цикл треков (`e2bc30f`), свет Котельной/Электрощитовой и ослабление конусов Маяка (`664ccbd`).
- Play, один игрок, тестовый запуск раундов: Маяк доворачивает голову, линзы усиливаются на 1,567 с, RunStart на 1,851 с. Котельщик снят с фонарём и без; 100% — заряд, не признак включения. Обходчик и Архивариус: оба FinisherImpact, разные позы и камеры. CrouchIdle: временный клип применён, 511 кадров × 15 суставов, максимум 7,96° вместо скачка 61°. Склад по прогону тестера: ListenerVisualActive=true, 16 частей, BodyMesh скрыт локально; тёмный силуэт — ListenerEcho.
- Босс: FloorHammer → Impact → PhaseReset, радиус 11,5 studs совпадает с проверкой по X/Z; луч ScanSweep снят, WallBlade подтверждён только событием. Studio в Edit, без правок сцены и публикации.
- Проверки: `stylua --check src/shared src/server src/client` PASS, `selene src/` 0/0/0, `git diff --check` PASS. [Матрица и методика](reports/animation-overhaul/status.md) · [Галерея Play](reports/animation-overhaul/showcase.html).
- Галерея: 63 PNG и 5 статичных JPEG (не доказательство движения). Локальный Chrome, ширина 375 и 1280 px: 153 ссылки и источника, пропусков нет, все изображения декодируются, просмотр и раскрытие подборок работают. Это проверка HTML, не мобильный Play.
- Следующий шаг / NOT RUN: кооператив и наблюдатель, мобильные и 30/60/120 FPS, захваты у стен, отмена/повтор, окна, Угорь без пересвета, полный бой (Claw/Surge) и финал.

## 2026-12-27 - RC-фаза: production-compat, кооп-StudioTestService, Угорь/Маяк/Котельщик/Архив в Play
- Production-аудит (доки Roblox): AnimationClipProvider:RegisterAnimationClip — Studio-only temp ID → e5f5bbf (KeyframePoseSampler + прод-fallback для CrouchIdle и playPairedClip); 589c8f (init.server вызывает RadioTowerGreybox.EnsureBuilt — в облачном плейсе не было RadioTowerStage).
- Кооп через StudioTestService (tools/playtest/StationTeamQA, bootTimeout=180): frost 2p, roles 4p, lifts 4p, warehouse 4p — все DONE/PASS.
- Исправления по кооп-тестам: 5169386 (RadioTower финиш раунда при уходе/нет живых; Warehouse.IsActive=false в спуске; PultService Paused/G_PAUSE), 65e796 (Warehouse releaseAllPostHolds после брифинга/role-transition), QA-харнесс: d953d7d, 11955b0, 46e07df, 997c441, 24e4f32, f27ba45, d0ca519, 70d532f.
- Play: Угорь — 04ace8 (профиль ReactorUnderwater; «белые кадры» = свёрнутое окно Studio, не дефект), 4864b2e (проба swim резала укус о геометрию позади цели), c1f741 (вертикальный фильтр strike + дизангейдж Lunge): C2 Lunge→Kill→KfsVictimId→Downed→Hub 6.15 с, кадры eel_kill_1..14. Маяк — Peek 1.8→RunStart→Run→Kill→Downed→Hub (дважды 1:1, beacon_kill_1..13). Котельщик — патруль ~5.2 studs/s, KfsStride 4.4, Run→Kill→Downed→Hub (boiler_kill_1..7). Архив — патруль 62 с maxYaw 18.5°/шаг (скачок 54° не воспроизведён), Listen 1.63 с, Finisher (archive_finisher_play_1..11).
- Документы: docs/reports/release-candidate/status.md (131 строка, общий статус PARTIAL; NOT RUN: Дом, полный бой босса, мобильные, производительность, сквозной прогон, видео-галерея). Коммиты adf9ccc и финальный docs-коммит.
- Studio: QA-скрипты/атрибуты вычищены, save_place v479 (TeamCreate, Edit), публикации не было. QA-копии из src удалены, харнесс в tools/playtest.
- Проверки: stylua --check PASS, selene src/ 0/0/0, git diff --check PASS; rojo sourcemap перегенерирован.
- Следующий шаг: Приоритет 4 Дом (окна/петарды/уникальное убийство), Приоритет 5 полный бой босса, 6 мобильные, 7 производительность, 8 сквозной прогон, 9 motion-showcase (video_capture в этом окружении даёт статичный ролик — ограничение).

## 2026-12-27 - RC-фаза (продолжение): Дом, мобильные, производительность
- Дом (Linekeeper66, Play): найден и исправлен дефект залипания Chase у окна + вайп-раунд — 35da3fb (CabinMonsterService: сброс Chase при Clear=false/парковке 0.8 с, пороги атаки нормированы на GetScale; CabinMinigameService: игрок у окна изнутри = внутри, заблокированный Chase → Patrol для удара/краула, тик сам финиширует раунд при всех Downed, StartRound чинит зависший раунд; ReviveService: inCurrentTeam по InCabinMinigame). Play подтвердил: BreakWindow×6 → CrawlWindow 1.33–1.87 с → Chase внутри; после вайпа возврат в лобби и успешный повторный StartRound. Кадры linekeeper_play_01..34 / play2_01..30 / window_01..36.
- Мобильные (StudioDeviceSimulatorService): iphone_7 667×375, iphone_16_pro_max 956×440, ipad_pro_M5_13in 1376×1032, average_windows 1366×768 (LandscapeLeft; восстановлено default). Кадры mobile_small/large/tablet/desktop.png (mean 76–83) — HUD цельный, ключевые кнопки не обрезаны; OOB только хит-зоны DynamicThumbstick; потенциальный конфликт TokensCard/FlashlightCard × PultAdminUI (админ-панель). HUD активных мини-игр на Small Phone, portrait, мультитач — NOT RUN.
- Производительность (Stats/RenderStepped/Heartbeat): лобби 60 fps (avg 16.7 ms, p95 17.5), client inst 122791/draw 115/tri 40178, server inst 265384; циклы Склад×3→Реактор×3→Босс×3: InstanceCount после Abort точно 265384 (утечек нет), Lua 7.9→8.4 MB стабилизируется, RSS-рост только на прогреве; босс-арена vs без: 60 fps, Δdraw +104, Δtri ~+6k. 30/60/120 FPS, MicroProfiler, soak/мультиплеер — NOT RUN.
- Документы: docs/reports/release-candidate/status.md (139 строк, PARTIAL); коммиты: 35da3fb + этот docs-коммит.
- Studio: Play остановлен, Edit; устройство симулятора default; QA-скриптов/атрибутов нет; сохранение плейса — v479 (ранее).
- Следующий шаг: Приоритет 5 полный бой босса/победа/финал, Приоритет 8 сквозной прогон, Приоритет 9 motion-showcase (видео — BLOCKED: video_capture даёт статичный ролик), HUD активных мини-игр на Small Phone.

## 2026-12-27 - Аудит 3+1 и баланс под троих
- Аудит под состав «3 активных игрока + админ-наблюдатель»: 4 read-only аудита (состав/наблюдатель; Склад/Дом/Архив; Реактор+монстры; Boss66+финал) — P0 не найдено. Документы: docs/reports/coop-balance-3players/ (7 файлов).
- Коммиты: 47339dc (баланс: Склад ClampsRequired 3->2, CodeVisibleSeconds 10->15; Дом WindowsByPlayerCount[3] 5->4, ExtraHeatDecayPerPlayer 0.18->0.10 + syncActiveWindowsToPlayerCount; Архив MonsterHuntSpeed 17.2->15.8), 5beb2ee (3+1 observer host + фиксы Реактора/монстров: SYS_START >=1 не-наблюдателя, spectate, Host-роль, observerId, buildSnapshot, StunActiveMonster+петарда, Tier2 при 1 операторе, Boiler Kill через CombatGeometry.Clear, стержень охлаждения, дистанция ремонта, finishRound-перепроверка и др.), 8f304f4 (Boss66/финал: гейты TriggerTrap/FireFakeGift, пустой состав, респавн на арену, окно фазы 3 от живых 2с/5.5с/3.25с, Abort ревайвит, ReviveService при Boss66Active, canOpenGift, autoAssignRoles), fd2cefd (регрессия: PultService spectate crewCount >= 3 — 4 игрока в Studio снова дают observer host).
- Регрессия StudioTestService (bootTimeout=180): frost 2p DONE; lifts 4p DONE; warehouse 4p DONE; roles 4p FAILED 1 (prompt Friend1 у не-владельца; access/label/PASS — PARTIAL, вероятно флейк/ожидание харнесса). QA-скрипты удалены из Studio и src; Studio Edit; 12 изменённых файлов синхронизированы в Edit инъекцией.
- Остаётся: сквозной прогон 3+1, живой Play изменённых механик (Boss66 фазы/окно, CoolingShock втроём, петарда по Реактору, ремонт с отходом), точечный разбор roles prompt Friend1.

## 2026-12-27 — Синхронизация Rojo 106/106, тест `roles3plus1`, новый баланс Склада и полировка Boss66 (плейс v491)

- **Причина и закрытие расхождения `MinigameConfig.luau`:** в v481 Studio отставала на 1 из 106 файлов (`MinigameConfig`: `10/3/0.18/5/17.2` вместо `15/2/0.10/4/15.8`), так как предыдущая ручная инъекция 12 файлов при отключённом плагине Rojo пропустила конфиг. После переподключения плагина `Rojo 7.7.1` (`localhost:34872`, `TheStation66`) все **106/106** скриптов (`shared=19`, `server=37`, `client=50`) совпали побайтово по DJB2 с диском, а живой `Play` (`Server` + `Client`) подтвердил runtime `CodeVisible=15.0, Clamps=2, HeatDecay=0.10, CabinWin3=4, ArchHunt=15.8`.
- **Исправление стриминга подарков (`src/server/Services/FinaleService.luau`):** первопричина сбоя `FAIL prompt Friend1` на первом `Hold` после телепорта в `TrueFinaleRoom` — динамические коробки `GiftBox_Dynamic_*` создавались с `ModelStreamingMode.Default`, а `teleportTeamToTrueFinale()` не вызывал `RequestStreamAroundAsync`. Добавлены `ModelStreamingMode.Persistent` на `GiftBox_Dynamic_*` и `player:RequestStreamAroundAsync(targetPos)` при переносе.
- **Кооп-тесты (`StudioTestService`, 4 клиента, `bootTimeout = 165`):**
  - `roles` 4p (4 играющих): **DONE (PASS)** (`54` с).
  - Новый сценарий `roles3plus1` 4p (3 активных игрока + Host с `IsSpectatorHost = true`, добавлен в `tools/playtest/StationTeamQA.server.luau` и `README.md`): **DONE (PASS)** (`45` с) — ровно 3 подарка `Friend1..3`, `host drift 0.00`, отказ чужим и наблюдателю, доступ ведущего к пульту, сводка `3/3`, чистое управление и без зависшего затемнения.
  - `warehouse` 4p на **новом синхронизированном балансе** (`ClampsRequired = 2`, `CodeVisibleSeconds = 15`, обновлён таймер ожидания истечения кода в `StationTeamQA.server.luau`): **DONE (PASS)** (`2м 20с`, пройдено за 2 зажима, отказ просроченного кода через 15.6 с).
- **Полировка Boss66 и HUD (`Boss66Config.luau`, `Boss66Service.luau`, `Boss66Controller.luau`, `HudController.luau`):**
  - `ClawGrabThrow`: добавлен `PreTelegraphSeconds = 0.35` перед стартом клипа (`0.35 + 0.85 = 1.20` с общего предупреждения, запас реакции на телефоне вырос с `0.256` с до `0.606` с при сохранении точной синхронизации захвата на кадре `25.5`).
  - `HudController.luau`: в арене босса плашка зоны показывает `АРЕНА ДЕЖУРНОГО №66` вместо `ЗА ПОРОГОМ`.
  - В живом `Play` сняты и проверены кадры `BossArena66` (свободное пространство пола `105` studs, босс под потолком `(-17, -19.5, -100)`, узлы на дистанции `~36.8` studs, обморожение, чёткие текстуры и экраны) и обновлённый самовар в `TrueFinaleRoom` (`#A86E3D` / `#E7BD70`, без засвета).
- **Документы и проверки:** починена разорванная таблица в `docs/reports/release-candidate/status.md`; добавлены `docs/reports/boss66-final-polish/status.md` и `docs/reports/visual-quality-audit/status.md`. `stylua --check`, `selene` (`0/0/0`), `rojo sourcemap`, `git diff --check` — PASS; `106/106` совпадение со Studio; `6/6` `PackageLink` Реактора целы; временные QA-скрипты удалены (`QA_SERVER=false`, `QA_CLIENT=false`); `0` Luau-ошибок в консоли. Плейс сохранён в `Edit`: TeamCreate **v491** (без публикации).

## 2026-12-27 — Полировка Boss66, холодный свет арены, очистка HUD по всей игре и фикс Фазы 3 (плейс v494)

- **Объяснение `game.PlaceVersion = 481` vs `save_place = 491/494`:** в открытой сессии Roblox Studio Team Create свойство `game.PlaceVersion` кэширует номер версии на момент открытия окна (`481`) и не обновляется в рантайме после `save_place`; при этом облачные версии `491` и `494` реально сохранены, а правки сцены (самовар `#A86E3D`/`#E7BD70` + `Reflectance = 0.18`, `TorchiereLamp.Range = 17`, `BoardFill.Range = 10` и новый свет `BossArena66`) присутствуют в `Edit`.
- **Чистка HUD по всей игре (подсказки даёт только Дежурный):**
  - `Boss66Controller.luau`: `BossBarFrame` сужен до `0.44×0.072` (макс. `420×52`), скрыты нижняя строка инструкций `_objectiveLabel` и лишние баннеры `NodeActivated`/`ActionDenied`; добавлен `_clawSeq` для безопасной отмены отложенного `ClawGrabThrow` при смене фазы, стане или сбросе; добавлена динамическая эскалация `EmergencyRed_1..6` по фазам (`0.55 → 1.05 → 1.55 → 0`).
  - `HudController.luau`: проверка `Boss66ArenaActive` перенесена выше общей `zoneName` + добавлена подписка на `Boss66ArenaActive`/`TrueFinaleActive` (плашка показывает `АРЕНА ДЕЖУРНОГО №66`); отключены кнопка «Цель» (`ObjectiveToggle`) и карточка `_objectiveCard`; `TokensCard` скрывается во всех активных минииграх и на арене босса.
  - `CabinMinigameController.luau`, `ArchiveMinigameController.luau`, `RadioTowerMinigameController.luau`: отключены плавающие текстовые баннеры подсказок `showNotice` и `Archive.StatusLabel` (оставлены только физические индикаторы выживания, шифр, `ListenBanner` и таймер разряда воды).
- **Холодный промышленный свет `BossArena66` и самовар (`Edit`, v494):** `BossSilhouetteLight` → холодная сталь `(135, 178, 228)` `bri=2.10 rng=44`; `CenterFill` → холодный промышленный белый `(190, 212, 234)` `bri=1.35 rng=54`; `EmergencyRed_1..6` → локальный глубокий красный `(220, 38, 32)` `rng=26` с эскалацией по фазам; на `Samovar_Brass`/`Samovar_Gold` выставлен `Reflectance = 0.18`.
- **Найден и закрыт P0-баг Фазы 3 (`Boss66Service.luau`, `Boss66Controller.luau`):** при `aliveCount == 3` окно `Phase3TeamSyncSeconds = 2.0` с (и `3.25` с при `aliveCount == 1`) истекало до того, как игрок успевал добежать `21` stud от энергоузла до центрального рубильника (`1.33` с) и удержать кнопку (`1.2` с); кроме того, `_antivirusBtn` требовал `nodesActive >= 3` вместо `_nodesRequired`. Исправлено: `getPhase3WindowSeconds` даёт `>= 6.0` с на синхронизацию, при достижении `nodesRequired` окно продлевается до `now + 10.0` с на рывок к Антивирусу, а `_antivirusBtn` проверяет `nodesActive >= _nodesRequired`.
- **Полный непрерывный Play-бой без читов (реальный игровой VM через `FireFakeGift`):** `P1 = 39.1` с → `P2 = 13.5` с → `P3 = 8.8` с → `DefeatShutdown` + `Reboot2027` + переход (`6.1` с) → `TrueFinaleRoom` (`70.1` с суммарно, `1` обморожение, `FloorHammer=2`, `ScanSweep=2`, `WallBlade=3`, заполненная `TrueSummaryBoard`, `0` Luau-ошибок).
- **Мобильная проверка (`Device Simulator` `iphone_7` 667×375):** снят и проверен кадр Фазы 2 (`СБРОС РЕЛЕ`, `BossBar`, `ПНС`, `АРЕНА ДЕЖУРНОГО №66`, джойстик, прыжок) — `0` перекрытий; симулятор возвращён в `default`.
- **Проверки и сохранение:** `stylua --check`, `selene src/` (`0/0/0`), `rojo sourcemap`, `106/106` совпадение со Studio Edit, `6/6` `PackageLink` Реактора целы, `save_place` в `Edit` → TeamCreate **v494** (без публикации). Превью для телефона: `boss66_final_polish_v2.html` (6 кадров).

## 2026-12-27 — 4-клиентный кооп-бой `boss3plus1` PASS, баланс атак/клешни и аудит подсказок (плейс v500)

- **Новый воспроизводимый 4-клиентный тест `boss3plus1` (`tools/playtest/StationTeamQA.{server,client}.luau`, `README.md`):**
  - Запущен через `StudioTestService:ExecuteMultiplayerTestAsync(4)` (`Player1` = Host с `IsSpectatorHost = true`, `Player2..4` = Алиса/Лиза/Макс), без подмены HP/фаз/урона — реальный `FireFakeGift`, пеший ход, удержания `PowerNodePrompt_1..3` и `OverloadLeverPrompt`, `ToggleRelay`, реальные спасения союзников, `PressAntivirus`, переход в `TrueFinaleRoom` и открытие 3 персональных подарков.
  - **Итог `boss3plus1` 4p: DONE (PASS), `0` отказов:** `intro = 1.8` с, `P1 = 34.5` с, `P2 = 9.6` с, `P3 = 9.6` с, `outro = 5.9` с, **итого `59.6` с** (автоматизированные боты с мгновенной навигацией; для живых новичков на телефонах ожидается ~2.5–3.5 мин), `revives = 2`, `sd = true`, `rb = true`.
  - **Атаки в естественном 3+1 бою:** `ClawGrabThrow = 1` (`1.20` с!), `FloorHammer = 2`, `ScanSweep = 4`, `WallBlade = 2` (плюс `SectorSurge` подтверждён в предыдущем прогоне `boss3plus1` и 4× в соло).
  - **Администратор-наблюдатель:** `hostPos` не сдвинулся (`before = (2.8,9.1,12.5)`, `fight = (2.8,9.2,12.3)`), `IsSpectatorHost = true`, не обмораживался, пульт сохранён, 4-й коробки нет, на `TrueSummaryBoard` — `Подарков открыто: 3/3` и только 3 активных игрока без Host.
- **Баланс атак и конфиг (`Boss66Config.luau`, `Boss66Service.luau`):**
  - Найдена причина нулевого срабатывания `ClawGrabThrow` ранее: `BossCloseZThreshold = -94` лежал севернее всех энергоузлов (`Z = -88.6 / -56.8`). Порог расширен до `-82` с чередованием (`_slamMountCounter % 2 == 1`), чтобы клешня стабильно появлялась в северной половине без спама.
  - В `startAttackLoop` заменены `math.random` на детерминированный цикл по `AttackPattern` и добавлен `FirstAttackDelaySeconds = 1.6` с (вместо ожидания полного `AttackInterval` `6.5` с до первой атаки); `AttackInterval` настроен на `5.2 / 4.6 / 4.0` с, Фаза 2 требует `3` узла + `3` реле, `PowerNodeHold = 1.8` с.
  - Параметры Фазы 3 вынесены из хардкода в `Boss66Config.Overload` (`Phase3TeamSyncSeconds = 6.0`, `Phase3SoloBaseMarginSeconds = 5.0`, `Phase3PostSyncHoldSeconds = 10.0`), убрано устаревшее `"14 секунд"` из `Phase3WindowExpired`.
  - Подтверждено, что `"СБОЙ 64 КБ"` на экране в Фазе 3 — одна из строк циклического `GlitchLines` в режиме `Glitch`, а не рассинхронизация.
- **Аудит скрытых подсказок (`docs/reports/dialogue-readiness/missing-cues.md`, выполнен через OpenCode `implementer` `deepseek-v4.1-flash#high`):**
  - Зафиксированы **63** строки (60 скрытых `Notice`/`ActionDenied`: Cabin 17, Archive 13, RadioTower 27, Boss66 3; 2 скрытые метки `Archive StatusLabel` / `Boss66 Objective`; 1 тихий отказ ремонта Реактора `>26`).
  - **4** события уже имеют реплику Дежурного, для **59** событий реплики нет (в том числе в Реакторе есть 26 ключей `RadioTower_*` в `DialogueConfig.Hints`, но `0` вызовов `TriggerHint`).
- **Проверки и сохранение:** `stylua --check`, `selene` (`0/0/0`), `rojo sourcemap`, `git diff --check` — PASS; `106/106` совпадение со Studio `Edit`; `QA_SERVER = false`, `QA_CLIENT = false`, `6/6` `PackageLink` Реактора целы; `save_place` в `Edit` → TeamCreate **v500** (без публикации).

## 2026-12-27 — Полный визуальный и технический аудит всех локаций и 7 монстров (плейс v502)

- **Охват аудита:** проверены все 9 локаций/переходов (`Hub_Lobby`, `Shop_Kiosk`, `Wing1..3`, `Warehouse` + обе рубки, `CabinArena`, `ArchiveArena`, `RadioTowerArena` V8.1 все 4 этажа, `Garage_Exit`, `Finale_NewYearRoom`, `BossArena66`, `TrueFinaleRoom`) и все 7 монстров (`StationWatcher`, `Linekeeper66`, `Archivist66`, `CoolantEel66`, `BoilerStalker66`, `Beacon66`, `DezhurnyBoss66`). Снято и визуально проверено **50** реальных кадров из Roblox Studio Play; собрана автономная интерактивная HTML-галерея `station66_full_visual_review.html` с 7 парами «ДО / ПОСЛЕ» и честными оценками по 10-балльной шкале.
- **Исправленные P1/P2-дефекты (подтверждены кадрами ПОСЛЕ в Play):**
  - `Workspace.Zones.Zone_RadioTower` перенесена со старых координат V3 `(1400,7,2)` на V8.1 `(2000,176,-187)`, `sz=(380,340,490)` — HUD в Реакторе теперь автоматически показывает `РЕАКТОР #66` вместо `ЗА ПОРОГОМ`.
  - `Wing3_Archive`: заменены устаревшие надписи («Депо дрезины / Катушка Теслы» → `РЕАКТОРНЫЙ БЛОК №66`), ярко-жёлтые наличники `ArchHazardL/R` переведены в `CorrodedMetal`, деревянный блок `Start_Archive` оформлен в тумбу `АРХИВ №66 · ПУЛЬТ ВХОДА` без смещения хитбокса.
  - `Warehouse`: кислотно-мятная `CargoDropoff` и 8 жёлто-неоновых `CargoSpawn_1..8` переведены в рифлёный металл `DiamondPlate`; в `CoordinatorRoom.Sign` пересобран `SurfaceGui` (`Right` + `Left`, `LightInfluence = 0`) для читаемой вывески `РАДИОРУБКА КООРДИНАТОРА #66`.
  - `Garage_Exit`: пустая серая коробка перед финалом получила отделку `CorridorFinish_V2` (зелёные деревянные панели, стальные балки и пилястры, сланцевый пол, кабельные гирлянды с тёплыми лампами, ржавый портал и табличка `СМЕНА №66 · ЗАЛ ВЫДАЧИ`).
  - `LightingController.luau`: откалиброваны мобильные профили `Warehouse` (`-0.39 → -0.25`), `ReactorHub` (`-0.22 → -0.32`, убран пересвет), `ReactorBoiler` (`-0.26 → -0.16`, читаем `VALVE03`), `ReactorSwitchgear` (`-0.34 → -0.22`, читаем `PANEL04`), `ReactorUnderwater` (`FogEnd 28 → 38`, `-0.36 → -0.26`) — все 6 `PackageLink` Реактора не тронуты.
  - `Finale_NewYearRoom`: смягчён свет (`PendantLight 2.60 → 1.45`, `GiftRimLight 1.60 → 1.15`) для усиления контраста ловушки.
- **Отчёты и проверки:** оформлены 6 файлов в `docs/reports/visual-quality-audit/` (`status.md`, `locations.md`, `materials.md`, `monsters.md`, `performance.md`, `issues.md`, включая 4 методических замечания по `boss3plus1`). `stylua --check`, `selene src/` (`0/0/0`), `rojo sourcemap`, `git diff --check` — PASS; `106/106` скриптов в Studio, `6/6` `PackageLink` целы, `0` временных QA-скриптов, `0` Luau-ошибок в консоли Play; `save_place` в `Edit` → TeamCreate **v502** (без публикации).


## 2026-12-28 — Финальный кооперативный QA 3+1 (`warehouse3plus1`, `cabin3plus1`, `archive3plus1`, `reactor3plus1`, `boss3plus1`, `fullrun3plus1`)
- **Карта актуальных runtime-моделей и кабинетов (`docs/reports/final-gameplay-qa/runtime-assets.md`):**
  - Подтверждено в 4-клиентном Play: операторы Склада используют динамические 3-мониторные кабинеты `WarehouseOffice_Dispatcher` и `WarehouseOffice_Coordinator` (`Y=70.2`, `CameraType=Scriptable`, `WarehouseMonitor1..3`), а `Workspace.Map.Warehouse.DispatcherRoom/CoordinatorRoom` — серверные комнаты-парковки.
  - Подтверждён скин `Workspace.ListenerVisual` (`ReplicatedStorage.ListenerJoints`) поверх скрытого серверного рига `StationWatcher` (`lv=true attr=true hidden=true`); составлена карта всех 7 активных монстров + `CabinCatHazard` и список неиспользуемых легаси-моделей без удаления.
- **Прогоны `StudioTestService:ExecuteMultiplayerTestAsync(4)` (3 активных + 1 `IsSpectatorHost=true`):**
  - `warehouse3plus1`: **PASS** (3-мониторные кабинеты, все 8 камер, `DescendantRemoving` из `7785236`, 3 режима расшифровки, отказ 15 с кода, 2 зажима, 3 доставки, 2 ротации, возврат в лобби, Host observer).
  - `cabin3plus1`: **DONE (0 FAIL)** (`1м 17с`, 4 активных окна, `Linekeeper66`, дрова/печь/чердак/двор, ремонт окна, кот, сбой и починка радио `14.3 с`, ревайв, `CompletedStage_2=true`).
  - `archive3plus1`: **DONE (0 FAIL)** (`1м 01с`, `Archivist66`, присед, 2 шкафа одновременно, телефон-приманка → `Hunt`, ревайв, 4/4 улики, выход, код `3405` → `RadioTowerUnlocked=true`).
  - `reactor3plus1`: **PASS** (`1м 32с`, 1 диспетчер + 2 полевых, пульт/смена оператора, `Zone2_Boiler` с отказом ремонта `>26` studs, `Zone1_Cooling` сонар/разряд/4 стержня, `Zone3_Switchgear` `Beacon66`/`TargetPanelNumber`/ревайв/ПН-2, `CompletedStage_3=true`).
  - `boss3plus1` (с исправленными замерами и контролем Host): **DONE (0 FAIL)** (`2м 06с`, `fightOnly=92.3 с`, `fromFakeGift=94.3 с`, `downs=2`, `revives=3`, `host healthy & observer throughout fight`, `3/3` подарка без Host). `boss3plus1_leave` — **PARTIAL** (бой продолжился после выхода, `TIMEOUT` в Фазе 1).
  - `fullrun3plus1` (одна непрерывная 4-клиентная сессия): **PARTIAL** — этапы 1→2→3→4 + `RadioTowerUnlocked` + все 4 межэтапные проверки пройдены с `0 FAIL`, вход в `FinaleActive=true` → `Boss66Phase=1`, далее `TIMEOUT` на Фазе 1 при `0` Luau-ошибок.
- **Документация и чистота:** оформлены отчёты в `docs/reports/final-gameplay-qa/` и [playtest-observations.md](file:///c:/ROBLOXPROJECT/docs/reports/dialogue-readiness/playtest-observations.md); временные `StationTeamQA` удалены из `src/`, проверки `stylua --check`, `selene src/`, `rojo sourcemap`, `git diff --check` — **PASS**, `6/6` `PackageLink` целы, `DialogueConfig.luau` не изменялся.

## 2026-12-28 — Видеопоказ катсцены ловушки и статус R15-анимаций
- Ветка `codex/station66-playtest`, HEAD `4390dee`, TeamCreate `v523`.
- Записано и нарезано рабочее видео катсцены `Finale_NewYearRoom` (`cutscene_fake_gift.mp4`, 9 с, 1088x576, H.264 `yuv420p`) и 4 стоп-кадра (`cutscene_poster_tug.jpg`, `cutscene_poster_alarm.jpg`, `cutscene_poster_drop.jpg`, `cutscene_landing_arena.jpg`).
- Собран HTML-показ `station66_animations_showcase.html` (артефакты диалога).
- Найден баг камеры: на отрезках `00:18–00:20` и `00:22–00:29` исходного захвата `wob-9444000058.mp4` камера после падения проваливается ниже пола `BossArena66`.
- Все 9 R15-клипов игрока (`FlashlightHold`, `CarryHeavy`, `SwimIdle`, `SwimForward`, `FrostDowned`, `ReviveKneel`, `RepairWork`, `ConsoleOperate`, `LockerHide`) предварительно зарегистрированы и импортированы в `ReplicatedStorage.PlayerAnimations`. Пакетный захват через блокирующий `execute_luau` замер на `CarryHeavy`; при повторной записи через `task.spawn` экземпляр Studio отключился (`studio_id` потерян).
- Открытые задачи до 31 декабря:
  1. Исправить провал камеры после `TrapCutscene` ниже пола `BossArena66`.
  2. Перевести 14 R15-клипов с `RegisterKeyframeSequence` (Studio-only) на live-совместимый `Motor6D.Transform` плеер или опубликованные `AnimationId`.
  3. Докачать трек `Soviet New Year` (0:54) с `flowmusic.app` для `TrueFinaleRoom` и подключить в `AudioConfig.Music.TrueFinale`.

## 2026-12-28 — Полное внедрение озвучки v3 (192 реплики, 4 атласа), синхронизация Босса №66/катсцен и пульт
- Скопированы 4 финальных атласа `Station66_RU_1..4.ogg` + `manifest.json` в `assets/audio/dialogue_ru/` (добавлено `assets/audio/dialogue_ru/*.ogg` в `.gitignore`, старые `Dezhurny_Atlas_1..2.ogg` не тронуты).
- Все 4 атласа загружены в Roblox Open Cloud (`CreatorId=11919799843`): A1=`78327103546776`, A2=`105169744031677`, A3=`109309158332918`, A4=`102689443940066`; все 4 подтверждены `IsLoaded=true` в Studio Play с точными длительностями (`276.83`, `273.20`, `277.67`, `181.81` с).
- Сгенерирован `VoiceAtlasConfig.luau` (`192` клипа: `186 Joker`, `6 Joe`, `27 Manual`, `0` тегов `[...]`, `0` перекрытий, мин. зазор `0.400 с`). Покрытие по `src/` — `192/192` (`165` авто + `27` пульт + `3` текстовых `F_QA01/06/12`).
- Обновлены `AudioController` (ducking музыки, снят дублирующий EQ в PA-режиме), `DialogueService` (приоритеты 1..6, `PlayVoice`, `ShowTextCue`, `CancelAll`, убран ранний `KioskFinale` и добавлен `F_LB03`), `DialogueController` (фикс `playVoiceClip`, очередь, `BossSubtitle` на `Y=0.81`, `TextCueToast`, `PreviewVoiceLocal`, `PreloadAtlases`, `FinaleDialogueDone` при закрытии `F_FN03`).
- Обновлён `DialogueConfig.luau` (`0` мёртвых legacy ID), синхронизированы `Boss66Config`/`Boss66Service`/`Boss66Controller` (ловушка `10.5 с`, вступление `9.85 с`, П1→П2 с короткой `F_BS06` `3.83 с`, П2→П3 борьба двух голосов, `F_BS13/15/16/09/05/14`, `F_QA12`), `FinaleService`/`FinaleController` (убран салют в ложной комнате и `RebootApology`, `GiftClosed` → `F_FN09` → салют через `7.8 с`, `ForceFinishCards`), мини-игры (Склад, Дом + радиоперехват `F_HO12→F_HO08`, Архив, Реактор с `CoolingShock 3.3 с` и `F_RX13 +1.7 с`), и пульт администратора (`PultConfig`/`PultService`/`PultController` с 27 ручными репликами, поиском, превью, КД `45 с`, защитой сюжета и `G_FINALE_SALUTE`).
- Проверки: `stylua --check = 0`, `selene src/ = 0/0/0`, `rojo sourcemap = 0`, `git diff --check = 0`, `20/20` Rojo sync, `6/6` `PackageLink`, `qaS=qaC=qaS2=false`, 4-клиентный `StudioTestService` `12/14 PASS` при `0` серверных и клиентских ошибках. Плейс сохранён в `TeamCreate v530` (без публикации). Отчёт: `docs/reports/voice-integration/status.md`.

## 2026-12-29 — Автономная стабилизация: 14 R15-клипов live, смерть/наблюдение без обморожения, багфиксы и 3+1 тесты
- Запущен Rojo (`localhost:34872`), выполнены 3 параллельных аудита кода и замер геометрии `BossArena66` (~5,990 кв. studs открытого пола, узлы `r=21.3` / `36.8` studs друг от друга, укрытия `r=28.0`).
- **Анимации (Коммит `013d93a`):** все 14 R15 `KeyframeSequence` (`PlayerAnimations` 9 + `Boss66CutsceneAnimations` 5) переведены с Studio-only `RegisterKeyframeSequence` на live-совместимый `KeyframePoseSampler` (`Motor6D.Transform` на `RenderStepped` с `EasingStyle`/`EasingDirection` и `applyBlended` 0.18 с). Добавлена репликация `PlayerHoldAction` (`src/server/init.server.luau`). `RegisterKeyframeSequence` полностью убран из рабочего кода `src/`.
- **Смерть сразу + «УВОЛЕН» + наблюдение (Склад, Дом, Архив):** `ReviveService.DownPlayer` отключён в `Warehouse`/`Cabin`/`Archive` (обморожение осталось только в Реакторе и Боссе №66). В `WarehouseOfficeBreach` добавлен «УВОЛЕН» на `HIT=4.98с` (прорыв идёт полные 6 с), в `WarehouseMinigameService` — `finishTail=0.82с` и фикс постоянного рэгдолла Бегуна в коопе (`Unragdoll`), в `CombatFeedbackController` снят преждевременный сброс `ListenerBlackout` на `ActiveRound`/`CharacterRemoving`. В Доме и Архиве включены `CabinDead`/`ArchiveDead`, парковка после полного добивания (`1.45`/`1.35с`), `SpectateBar` (с задержкой `1.4с`) и `KillByCold`.
- **Прочие фиксы (`013d93a`):** разблокирован Тир 2 в `ReactorMonitors` при 1 операторе + 2 полевых (`HelperAbilities.Tier2.Unlocked`); поправлены CRT `Boss66Controller` (`Virus->KioskGlitch`, `Dezhurny->KioskHappy`, анимация `GlitchBar` в `Virus`, защита камеры `IsSpectatorHost`, движения на `BossIntroReady`/`DezhurnyBreakthrough`), репликация `Workspace.Boss66CutsceneActive`, `OverloadStunStart` Ф2→Ф3 `12.10с`, фильтры `IsSpectatorHost` в `PultService` (`S1_A3`/`G_PANIC`/`G_TOKENS`), `F_HO12` на `RoundClock`, утечка `hum.Died` в `AudioController`, таймеры/отмена `DialogueController`, синхронизация `HideRemaining` в Архиве.
- **Проверки 3+1:** `PreReleaseQA` `9/10 PASS` (`0` srv/cli ошибок; `R15ClipsLoadedLive 4/4`, `CarryHeavy ang=0.35 rad` на удалённом клиенте, `PriorityAndTextCue PASS`, `HostSpectatorUntouched drift=0.70 PASS`, Склад/Дом/Архив смерть+«УВОЛЕН»+наблюдение PASS); `boss3plus1` **`DONE (0 FAIL)`** (`intro=10.8с, p1=9.5с, p2=23.2с, p3=40.9с, outro=6.0с, 3/3` без Host); `archive3plus1` **`DONE (0 FAIL)`** (код `7516`, без обморожения); `reactor3plus1` **`38/39 PASS`** (1 FAIL: `Beacon66 active` по имени в `Zone3_Switchgear`); `fullrun3plus1` прошёл Этап 1 + очистку и честно упёрся в 155 с лимит MCP внутри Дома (`120 с`).
- **Финал:** временные QA-скрипты удалены (`qaS=qaC=false`), `RadioTowerArena` `6/6 PackageLink`, Rojo `13/13`, `stylua --check = 0`, `selene src/ = 0/0/0`, `rojo sourcemap = 0`, `git diff --check = 0`, плейс сохранён в **`TeamCreate v540`** (без публикации). Отчёт: `docs/reports/pre-release-autonomous/status.md`.

## 2026-12-29 — Переработка пульта администратора (9 разделов), 3+1 репетиция и соло-режим для реального Roblox
- **Пульт администратора (`939e79a`):** переработаны `PultConfig`, `PultService`, `PultController`, добавлен `RecoveryController` (тихий клиентский сброс `ListenerBlackout`/`TrueFinaleFadeUI`/камеры/управления). Заменены устаревшие элементы дрезины/ЭМП Этапа 4 на Реактор №66 + добавлены команды Босса №66, Дома, Архива, Склада и трекер открыток Финала. Реализованы 9 разделов ПК-консоли + компактная верхняя полоса (`F4`), `FreeCam`/`Follow`/`POV`/13 камер локаций с корректным `RemoveReplicationFocus`, панель 27 ручных реплик (фильтры, поиск, превью, избранное, история, причины отказа только в пульте), аварийное воскрешение всех состояний смерти и защищённый раздел `9. Репетиция` для соло-проверки с одного аккаунта владельца (`OwnerRehearsalPlay`).
- **Исправления сервисов (`939e79a`):** `Beacon66` и монстры Реактора переведены на `ModelStreamingMode.Persistent`, `WarehouseMinigameService.startBreach` на `RoundClock.Wait`, `Boss66Config.WipeRecoverDelay` `3.0 → 4.6 с`, в `DialogueService` выделен флаг `IsManual` (убран конфликт с 16-секундным КД).
- **4-клиентная репетиция (`50a5e45`):** добавлены и прогнаны сценарии `rehearsal3plus1`, `rehearsal3plus1_part2`, `rehearsal3plus1_boss_finale`, `rehearsal3plus1_deaths` и `rehearsal3plus1_cabin120`. Закрыты `Beacon66` (`meshes=4, bones=45`), репликация `FlashlightHold` (`ov=FlashlightHold`), гибель последнего игрока и восстановление после поражения в Складе/Доме/Архиве, раздельное закрытие 3 открыток (`1/3`, `2/3` держат салют, `3/3` запускает `F_FN09` + салют), `G_PAUSE` и `G_REVIVE` по `CabinDead`. Полный 120-секундный Дом прогнан до `116.2 с` (2 ремонта рации, 4 кормления кота, 7 досок, проигрыш одного бота-ремонтника при прорыве в панике на `16 с` до конца — подтверждена честность 120 с таймера).
- **Чистота и сохранение:** временные QA-скрипты удалены (`qaS=qaC=false`), `6/6 PackageLink`, `pultFocus=0`, `stylua --check = 0`, `selene src/ = 0/0/0`, `rojo sourcemap = 0`, `git diff --check = 0`, плейс сохранён в **`TeamCreate v553`** (без публикации). Отчёт: `docs/reports/pult-and-rehearsal/status.md`.

## 2026-12-29 — Адаптивный мобильный пульт, «Тихий ведущий», фикс `FlashlightHold` и честный Дом 120 с
- **Мобильный и ПК-пульт + `TouchCameraRig`:** `PultController.luau` получил адаптацию `MobilePortrait` (5 нижних вкладок, `MobilePill`, сетка 3x2 в `Ещё`) и `MobileLandscape` (полоса наблюдения + правая панель), `CoreUISafeInsets`, ориентацию `Sensor` только для ведущего, защиту `bindSafeTap`, замену `✕` на `X` и подавление `TouchGui`. Свободная сенсорная камера вынесена в отдельный `src/client/Util/TouchCameraRig.luau`. Снято 21 чистых скриншотов в `docs/reports/pult-mobile-review/` (`pc_00..09`, `mob_00..10`), на iPhone 7 (`374x608`) `issues=0`.
- **«Тихий ведущий» и клиентские SFX:** в `AudioController.luau` добавлены режимы `Normal` / `VoiceOnly` / `Silent` и шина `HostPreview` (`DialogueController.PreviewVoiceLocal` работает даже в `Silent`); клиентские звуки (`PultController`, `MonsterAnimatorController`, `Listener`, `RadioTowerMinigameController`, `ReactorCameraFeed`, `ReactorMonitors`, `ReactorTactileGames`) переведены на `SoundGroup = SoundService.SFX`.
- **Исправления `FlashlightHold` и `PultService`:** `PlayerAnimController.luau` переведён с `BindToRenderStep` на `RunService.Stepped` (подтверждён угол плеча `68.8°` локально и `1.16 rad` удалённо на `liza -> alisa` при `CarryHeavy -> Idle -> FlashlightHold`). В `PultService.luau` `restartStage` больше не передаёт наблюдателя, `REH_LAUNCH_TRAP` вызывает `abortAllMinigames()`, добавлен счётчик отмены `_restartSeq` для защиты от гонки с `G_RESET_SHIFT`.
- **Проверки и сохранение:** `pult_live_audit` **`DONE (38.4 с, 0 FAIL)`**, честный `rehearsal3plus1_cabin120` **`DONE (won=true, dur=129.7 с, alive=3, CompletedStage_2=true)`**, честный `rehearsal3plus1_cabin120_1dead` (`max` убит на `55.1 с`) **`DONE (won=true, dur=129.7 с, alive=2, CompletedStage_2=true)`**, соло-проход `Я ИГРАЮ` подтверждён. Добавлен `tools/playtest/FullRehearsalHelper.server.luau`. Временные `StationTeamQA` удалены из `src/`, `6/6 PackageLink`, `pultFocus=0`, `stylua --check = 0`, `selene src/ = 0/0/0`, `rojo sourcemap = 0`, `git diff --check = 0`, плейс сохранён в **`TeamCreate v565`** (без публикации). Отчёт: `docs/reports/pult-mobile-review/status.md`.

## Управление монстрами и личная почта станции

- TeamCreate v568, коммит `598178a`. Наблюдатель может взять активного монстра через пульт. Склад, Дом, Архив, зоны Реактора используют серверные правила попаданий. В бою №66 предусмотрен выбор следующей штатной атаки фазы. В Play проверен Архивариус, 11,6 studs за движение W при нулевом смещении ведущего, выход с телефона. Остальные монстры и очередь босса требуют живой проверки. В клиенте загрузились все 13 позиций AudioConfig.Music.
- TeamCreate v571 без публикации. Серверный `Util/GiftLetters.luau` содержит отдельные письма Алисе, Лизе и Максу. Профили Friend1/2/3 сопоставляются через ROLE_BY_PROFILE. Если ImageId пуст или картинка недоступна, выводится текст с подписью. На эмуляторе 374 × 608 проверены показ тестового изображения и прокрутка длинного письма до подписи. Порядок открытия коробок и салюта сохранён.
- Локальный `Station66-Cards/Station66.html` открывается без сети, доступен выбор из 85 стикеров. Папка исключена из Git. После выбора автором нужны три финальных PNG 4:5 и их Roblox ImageId. Набор и PNG не загружены в Roblox. Проверки StyLua, Selene, Rojo и git diff --check прошли. В консоли остаётся предупреждение о типе ассета 203785492.

### Финальные открытки со стикерами · TeamCreate v573

- Загружены три авторских PNG 1024 × 1280. В GiftLetters подключены Алиса (Friend1, 106633705340235), Лиза (Friend2, 73051836436112), Макс (Friend3, 81707773691380). Локальные копии в Station66-Cards/Final. Резервное текстовое письмо сохранено.
- В Studio Play через OpenGift на одном клиенте проверены все три роли и показ изображений (IsLoaded=true, текст скрыт). На эмуляторе 374 × 608 проверены подписи и кнопка закрытия. После выравнивания проверен ПК. Полную смену и салют заново не прогоняли.
- StyLua, Selene, Rojo и git diff --check прошли. Play остановлен, Studio в Edit, сохранено без публикации.

## Режим ведущего · охота и босс

- В «Обзоре», «Камерах» и на вкладке текущего этапа доступен быстрый вход. Для телефона добавлены ограничитель шага, два ракурса, индикация оглушения и восстановления удара, возврат ИИ. На ПК дистанция меняется колесом. Во время боя панель атак можно закрепить поверх наблюдения.
- Studio Play, Архивариус. На эмуляторе iPhone 7 проверены вход через «Обзор», «Шаг», «Вид», поворот экрана и выход. В отдельном макете третьей фазы проверены размеры кнопок и выбор «Разряд». На настоящем телефоне ещё не проверено.
- StudioTestService, 4 клиента. DIRECTOR PASS, drift=0. Игрок не смог выбирать атаку, команда вне текущей фазы отклонена, очередь ведущего принята и отменена, затем удар выполнен в штатном слоте. В этом прогоне использовались команды пульта. Живое закрепление интерфейса в бою и остальные монстры остаются для точечной проверки.
- После Play уточнены клиентская блокировка повторного удара и видимость подписи при смене раскладки. StyLua, Selene, Rojo и git diff --check прошли. Временные скрипты DirectorSmoke66 удалены из проекта и Studio. Кадры эмулятора и задание для следующего прогона находятся в docs/reports/host-director/.
- Код и кадры сохранены в 47c0433. Studio в Edit, Rojo синхронизировал изменения. Сохранение в TeamCreate завершилось ошибкой Internal server error через 240 с после обрыва соединения. Новая версия не подтверждена, публикации не было. Подробности в docs/reports/host-director/NEON-MAX.md.

## 2026-12-29 — Доводка режима ведущего (`NEON-MAX`): Дом, Реактор, сенсорный удар и статус TeamCreate
- **TeamCreate и Rojo:** `save_place` в Studio снова завис на облаке (`Failed to download place file. Save failed.`, `Another save in progress`, `Internal server error.`). Публикации и перезаписи плейса локальной сборкой Rojo не было. Rojo (`7.7.1`, `127.0.0.1:34872`) видел все правки на диске, но плагин в Studio перестал применять in-place обновления `.Source` на фоне ошибки TeamCreate (`BossControls` и `PultController` при старте уже были загружены, `DirectorSmoke66` и `StationTeamQA` отсутствовали). Для проверки 4 точечных правок в Studio они временно продублированы точно байт-в-байт в `Edit`.
- **Четыре точечных исправления:**
  - `src/server/Services/CabinMonsterService.luau`: добавлен `IsDriven()`, а `PlayWindowStrike` и `PlayWindowCrawl` выходят сразу при `Drive.matches(_monsterRoot)`, чтобы осадные `PivotTo` и `Anchored` не перехватывали ручное управление.
  - `src/server/Services/CabinMinigameService.luau`: ветка осады окон в цикле (`mState ~= "Stunned"`) дополнена `and not CabinMonsterService.IsDriven()`, чтобы ИИ не ломал доски во время ручного управления и продолжал после возврата ИИ.
  - `src/server/Services/RadioTowerMinigameService.luau`: убран фриз `PeekUntil`/`RunStartUntil` у Маяка (`Zone3_Switchgear`) при ручном управлении (`if m.IsBeacon and not Drive.matches(m.Root)` и сброс таймеров в ветке `Drive.matches`), и убран авто-нырок Угря (`Zone1_Cooling`) при ручном зависании около пловца (`not Drive.matches(m.Root)`).
  - `src/client/Util/TouchCameraRig.luau`: кнопка удара срабатывает сразу по `Touch` в `InputBegan` (не теряется при лёгком сдвиге пальца, когда левый джойстик зажат; повтор отсекается `hunt.pulse = 0.45 с`), и добавлен сброс ввода по `UserInputService.WindowFocusReleased`.
- **Живые 4-клиентные прогоны (`StudioTestService`, `DirectorNeonQA`):**
  - `warehouse_cabin` — **`DONE (1m34s, 0 FAIL)`**: Склад (`DRIVE_START`, ход `9.97` стадов, сохранение yaw при `move+strike`, `DriveStatus=Stun`, ход после оглушения `6.97`, авто-отпускание при `StartWarehouseBreach`, `host_drift=0.00`), Дом (`DRIVE_START`/`IsDriven=true`, ход `13.92` около окна, доски не ломаются под управлением, `DriveStatus=Stun`, ход после оглушения `10.59`, `PlayWindowCrawl` подавлен, сброс `IsDriven`, `host_drift=0.51`).
  - `reactor_boss` (проверки босса) — **PASS по серверной логике**: отказ не-админу `DIRECT_BOSS`, сброс `IntroLocked`, очередь `TentacleSlam`, очистка `Auto`, авто-скрытие `BossControls` после `Boss66Service.Abort()`, `host_drift=0.00`. Нажатие `PinBoss` через `VirtualInputManager` недоступно в LocalScript (`lacking capability RobloxScript`).
  - `reactor_zones` — **`0 FAIL`, `TIMEOUT` после эвакуации Охлаждения**: `Zone2_Boiler` (посадка, `DRIVE_START`, ход `4.06`, естественная эвакуация автоматически отпускает `Drive`), `Zone1_Cooling` (посадка, `DRIVE_START`, погружение `dyDown=-4.53`, `dyUp=-0.47` у поверхности воды, остановка без авто-нырка `releaseDrift=0.00`, `alert=false`, естественная эвакуация). `Zone3_Switchgear` (Маяк) и реальный выпад Угря в воде не успели уложиться в 155 с — правка Маяка проверена по коду.
- **Чистота и гейты:** временные `DirectorNeonQA` удалены с диска и из Studio (`bad=none`, `running=false`, `6/6 PackageLink`, `pultFocus=0`, `ReactorLiftDuration=nil`), `stylua --check src/` = 0, `selene src/` = 0/0/0, `rojo sourcemap` = 0, `git diff --check` = 0. Для облачного сохранения нужно переподключить TeamCreate и Rojo в Studio (без публикации).
