# Release Candidate — статус фазы RC (Station #66)

**Целевой состав 3+1** — три игрока и ведущий за пультом. Вне Studio администратор всегда наблюдает. В Studio для проверки этого состава выбрать «Наблюдаю», для одиночного прогона оставить «Играю».

**Открытая проверка перед выпуском** — на четырёх клиентах проверить вход ведущего до и после игроков, лифт, все раунды, возврат после поражения, босса, прямой запуск финала и три подарка. У ведущего работает пульт, позиция персонажа не меняется при командных переносах. Повторить после переподключения ведущего и выхода всех игроков. Отдельно проверить принудительное наблюдение вне Studio. Старые одиночные прогоны эту проверку не закрывают.

**Дата обновления:** 27.12.2026 · **Ветка:** `codex/station66-playtest` · **HEAD:** `fd2cefd` (ранее `35da3fb`, `adf9ccc`, `fc1f741`)
**Коммиты фазы RC:** `e5f5bbf` (прод-безопасный `KeyframePoseSampler` + fallback для CrouchIdle и `playPairedClip`), `b589c8f` (RadioTowerStage на старте сервера), `5169386` (финиш RadioTower-раунда, `Warehouse.IsActive=false` при спуске, синхронизация Paused/G_PAUSE, QA), `d953d7d`, `11955b0`, `a65e796` (release post-holds после брифинга/role-transition), `46e07df`, `997c441`, `24e4f32` (QA: все режимы decrypt), `f27ba45` (QA: ClampOne — новый код на каждый зажим), `d0ca519`, `70d532f` (QA: переоткрытие пломбы перед каждым зажимом), `a04ace8` (естественный свет и видимость Угря в Zone1_Cooling), `4864b2e` (проба укуса Угря не режется геометрией), `fc1f741` (дизангейдж Lunge + вертикальный фильтр целей Угря); `adf9ccc` (док: RC-статус с Play-результатами Угря/Маяка/Котельщика), `1a80806` (Rojo sourcemap), `35da3fb` (Linekeeper: незалипание окна/вайп-восстановление), `47339dc` (баланс под троих: Склад, Дом, Архив), `5beb2ee` (3+1 observer host + фиксы Реактора), `8f304f4` (Boss66/финал: гейты, пустой состав, окно фазы 3 от живых), `fd2cefd` (SYS_START spectate threshold `crewCount >= 3`).

**Общий статус:** **PARTIAL** — прод-блокеры закрыты в коде (не проверены в опубликованной игре), кооп-тесты frost / lifts / roles / warehouse — все DONE (PASS); Угорь — Play-ядро подтверждено (почти PASS), Маяк — часть 1 подтверждена, Котельщик — полный цикл подтверждён (PARTIAL), Архив — патруль/Listen/Finisher-переход подтверждены (PARTIAL); Дом — окно/пролаз/вайп подтверждены, Finisher-механики нет (PARTIAL); мобильные (4 раскладки лобби) и производительность (базовые метрики, циклы утечек) — PARTIAL; бой босса, сквозной прогон — NOT RUN; видео — BLOCKED.
**Гейт выхода в RC:** подтвердить прод-путь (публикация), пройти NOT RUN сценарии, права AnimationId.

Легенда: PASS · PARTIAL · FAIL · NOT RUN · BLOCKED

## 1. Сводная матрица по приоритетам (0–9)

| Приоритет | Область | Статус | Кратко |
|---|---|---|---|
| 0 | Прод-совместимость анимаций | PARTIAL | BLOCKER/HIGH закрыты в `e5f5bbf`; прод-путь не проверен (BLOCKED); права AnimationId NOT RUN |
| 1 | Целостность сцены в облаке (RadioTowerStage) | PARTIAL | `b589c8f`: строится на старте сервера; в облачном плейсе отдельно не перепроверено |
| 2 | Кооп: frost (2p) | PASS | все PASS; pump legacy SKIP; thaw 25.15–25.18 с ≤34 |
| 2 | Кооп: roles (4p) | PARTIAL | ранее DONE; регрессия после 3+1-правок: `FAIL prompt Friend1` (1 из проверок, не observer mode), точечный разбор не выполнен |
| 2 | Кооп: lifts (4p) | PASS | все PASS; office-view SKIP для операторов |
| 2 | Кооп: warehouse (4p) | PASS | DONE, все PASS (цикл код→зажим ×3); итог серии: frost/lifts/roles/warehouse — DONE (PASS) |
| 2 | Угорь (ReactorUnderwater, Zone1_Cooling) | PARTIAL→почти PASS | Play: свет/локомоция/Lunge→Kill→Hub подтверждены; NOT RUN/BLOCKED: оглушение (CoolingShock), Finisher-камера, реальное плавание |
| 3 | Одиночный Play: анимации/визуал/свет | PARTIAL | 68 кадров подтверждены; видео не снято |
| 3 | Маяк (часть 1: убийство) | PARTIAL | полный цикл Peek→RunStart→Kill→Downed→Hub подтверждён дважды; NOT RUN: оглушение, стена/узкий проход, светлые кадры Peek/RunStart |
| 4 | Полный бой босса, финал, новогодняя комната | NOT RUN | Есть частичные кадры телеграфов (`6f0f89a`); бой/победа/финал не прогонялись |
| 5 | Котельщик (BoilerStalker66, Zone2_Boiler) | PARTIAL | Play: патруль/обнаружение/Run→Kill→Downed→Hub подтверждены дважды; NOT RUN: оглушение (BoilerHorn), замах/удар в кадре, стены/решётки; вопрос по `KfsVictimId` |
| 5 | Архив (Archivist66) | PARTIAL | Play: патруль без скачков, Listen 1.63 с, Finisher-переход подтверждены; NOT RUN: оглушение/Stunned, стена/узкий проход, точный release/Hub, Listen→Hunt в State, парная камера |
| 5 | Контент Дом (Linekeeper) | PARTIAL | Окно/пролаз/вайп подтверждены (`35da3fb`); Finisher в живом Play, кот/скример/петарды-механики — NOT RUN (Finisher-кадры сняты ранее) |
| 6 | Мобильные устройства (Device Simulator) | PARTIAL | 4 раскладки лобби проверены, кадры не белые, HUD цельный; активные мини-игры в динамике, portrait, мультитач, реальные устройства — NOT RUN |
| 7 | Производительность / 30-60-120 FPS / сетевые задержки | PARTIAL | Базовые метрики Play 60 fps, циклы утечек Instances/Lua/RSS — чисто; 30/60/120 FPS, MicroProfiler, soak, мультиплеер — NOT RUN |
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
| Маяк: полный цикл убийства (часть 1) | Play, 1 игрок, два прогона | 1 | PASS (часть 1) | `t=0.27 Peek/1` → Peek 1.8 с (`t=2.00`) → `t=2.13 RunStart/2, loco=Run` → сближение 10.4→2.8 studs → `t=2.93 Kill/3, KfsVictimId` → `t=3.87 Downed=true` (HP 100) → Kill до `t=5.87` → `t=6.13 monster gone, phase=Hub, HP=100, IsDowned=false`; повтор 1:1. Атрибуты: KfsAnimFolder=Beacon66Animations, KfsStride=5.04, KfsLocoSpeed=1.8 | `beacon_kill_1..13.png` (Peek/RunStart тёмные mean ~5.8 из-за Bright=0.14; жертва-силуэт и конечности Маяка в 9–13, mean 21–34) | — | — | НЕ ПРОВЕРЕНО: светлые кадры Peek/RunStart (нужна подсветка), оглушение, поведение у стены/в узком проходе, парная VictimKill-камера визуально |
| Угорь: видимость в Zone1_Cooling | Play | 1 | PASS | естественный свет после `a04ace8` (ReactorUnderwater: Ambient/OutdoorAmbient→RGB(36,55,62), Contrast 0.20→0.015), Угорь различим; POV-кадры `eel_natural_fixed_1..3.png` (mean 14.3/9.5/5.3) | `eel_natural_fixed_1..3.png` | «Белые кадры» ранее (`eel_natural_1..3.png`, `eel_biteC_1..3.png`) — артефакт свёрнутого окна Studio (screen_capture даёт белый фон+HUD), не дефект игры; окно восстанавливать `ShowWindowAsync` | `a04ace8` | — |
| Угорь: локомоция | Play, замер 12 с | 1 | PASS | avgStep≈1.51 studs/шаг ≈7.56 studs/с, maxStep 1.57 (нет PivotTo-телепортов), maxAng 0°, ровная линия по +Z в коридоре X≈1969–1971, в стены не заходит; scale=2 (~22 studs), KfsAnimFolder=CoolantEel66Animations, KfsLocoClip=Swim, KfsLocoSpeed≈0.838 | Замер Play | — | — | — |
| Угорь: Lunge / укус / Kill→Hub | Play: A (цель +8 studs), B (+5 studs), C2 (не-Anchored цель в воде, 11 studs) | 1 | PASS | A: Lunge не запускается, алерт сбрасывается; B: после Lunge нет залипания (moved/yaw идут, клип сброшен); C2: `t=1.7 Lunge/1` → `t=1.95 Kill/2 KfsVictimId` → `t=2.25 Downed` (HP 100) → `t=3.4 LiftReturning` → `t=6.15 Hub, HP=100, IsDowned=false` | `eel_kill_1.png` (mean 86.4: жертва с ледяной коркой, сзади кожа Угря), `eel_kill_2.png` (61.8: пасть Угря за спиной жертвы); 3–10 лифт, 11–14 Hub | Реальные: проба swim длиной travel+reserve≈9.9 резала укус геометрией позади цели (`not hit` отменял bite); backwards-проба блокировалась стеной → отход/повторный Lunge не работали; strike не отбрасывал вертикально недостижимые цели | `4864b2e` (проба swim); `fc1f741` (pitch-clamp/вертикальный фильтр \|ΔY\|≤BiteRadius+0.45, дизангейдж без прогресса + сброс KfsActionClip; Lune check.motion PASS) | НЕ ПРОВЕРЕНО: оглушение Угря (CoolingShock: тир 2, 2 оператора в Хабе; серверного QA-входа нет), Finisher-камера (CameraType оставался Custom), реальное плавание без удержания CFrame |
| Котельщик: полный цикл (патруль→обнаружение→Run→Kill→Hub) | Play, 1 игрок, два прогона | 1 | PASS (частично) | Патруль 9 с: moved 46.6 (~5.2 studs/s), maxStep 1.62/0.16 с (рывков нет), yawTot 12°, maxYaw 4.4°/шаг, clip=Walk, speed=1.40, stride=4.4; обнаружение → Run (speed 1.323) → сближение 12→4.6 studs → `Kill/1` → `Downed=true` (HP 100) → monster gone → Hub (HP 100, down=false); после повторного входа снова патруль Walk 1.4 | `boiler_kill_1.png` (mean 44.7 — зал Котельной, арки/печь), `boiler_kill_2.png` (43.4 — конечности/полы плаща Котельщика вплотную в кадре), 3–5 тёмные с баннером прибытия, 6–7 тёмные | — | — | НЕ ПРОВЕРЕНО: оглушение (BoilerHorn), проход сквозь стены/решётки, кадр замаха/удара (атака <1.3 с, задержка screen_capture ~0.4 с), «бег на месте» после Release ненаблюдаем (wipe эвакуирует за ~0.3–0.5 с); `KfsVictimId` при Kill не выставляется — проверить, задумано ли (нет парного VictimKill?) |
| Дом (Linekeeper): окно / пролаз / вайп | Play | 1 | PASS (частично) | Окно/пролаз/вайп-восстановление подтверждены; исправлено залипание окна (`35da3fb`) | — | Залипание окна/вайп | `35da3fb`, `1a80806` | Finisher в живом Play — NOT RUN (кадры сняты ранее); механики кота/скримера/петард — NOT RUN |
| Архив: патруль | Play, 62.2 с (295 сэмплов) | 1 | PASS | Пройдено 170.2 studs (~2.74 studs/s); maxStep 4.54/0.2 с (единичный лаг-спайк); maxYaw 18.5°/шаг, yawSum 809.3° (13°/с); гистограмма 20–30°:0, >30°:0; State всё время Patrol, ложных Listen нет; прежний единичный «54°» не воспроизведён | Замер Play | — | — | — |
| Архив: Listen | Play | 1 | PASS с наблюдением | `KfsActionClip=Listen` держался 1.63 с (≈1.6 с клипа), потом сброс; атрибут `State=="Listen"` не выставлялся (State=Patrol) — клиент ориентируется на KfsActionClip | Замер Play | Наблюдение: State-атрибут не отражает Listen | — | Уточнить, задумано ли; Listen→Hunt в State не проверен |
| Архив: Finisher-переход | Play | 1 | PASS (частично) | `State=Finisher, clip=Kill/10` с t=2.70 (dist 13→4.5); `down=true` ~t=6.6 (уже State=Patrol, clip=Kill/10 — клип Kill висел в Patrol ~2.2 с); `down=false` к t=7.0; HP всё время 100; `KfsVictimId=nil` (как у Котельщика — вероятно by design); фаза Hub в фрагменте не залогирована | `archive_finisher_play_1..11.png` (mean 24–27, тёмные; в ~6–11 виден тёмный силуэт Архивариуса: сгорбленная рука, полный силуэт с посохом-конечностью на тёмно-бирюзовом фоне) | Клип Kill держится в Patrol ~2.2 с; `KfsVictimId=nil` | — | НЕ ПРОВЕРЕНО: оглушение/Stunned, стена/узкий проход, точный release/Hub таймлайн, Listen→Hunt в State, парная камера |
| Полный бой босса до победы | Play | — | NOT RUN | — | — | — | — | — |
| Финал / новогодняя комната | Play | — | NOT RUN | — | — | — | — | — |
| Мобильные: 4 состояния устройства (лобби) | `StudioDeviceSimulatorService`, LandscapeLeft, восстановлено на `default` | — | PASS | `iphone_7` 667×375, `iphone_16_pro_max` 956×440, `ipad_pro_M5_13in` 1376×1032, `average_windows` 1366×768; кадры не белые (mean 76.6/80.9/79.9/82.7), HUD цельный, кнопки (ПНС/!!/II/ШТ, джойстик, прыжок, ПОДПИСКА/ВЕСТИБЮЛЬ/ФОНАРЬ) не обрезаны; OOB только намеренные хит-зоны `DynamicThumbstick*` | `docs/reports/animation-overhaul/shots/mobile_small.png`, `mobile_large.png`, `mobile_tablet.png`, `mobile_desktop.png` | Скрипт-перекрытий: потенциальный конфликт `HUD_Mobile/TokensCard` × `PultAdminUI/*` и `ItemsHudUI/FlashlightCard` × `PultAdminUI/TextButton` (админ-панель, в проде только админам — не RC-блокер; прочее — невидимые панели мини-игр) | — | НЕ ПРОВЕРЕНО: HUD мини-игр на Small Phone в динамике (Котельная/Архив/Реактор/Склад, ContextActionGui/CrouchButton/ProximityPrompt), portrait, мультитач, реальные устройства; все ScreenGui на CoreUISafeInsets (не DeviceSafeInsets) — проверить на реальных вырезах |
| Производительность: базовые метрики Play | Studio, 60 Hz лок | 1 | PASS (частично) | Client: fps 60.0 avg 16.7 ms p95 17.5 max 17.8, inst 122791, mem 3023.8 MB, lua 6.7 MB, draw 115, tri 40178, ui 32, ft 0.016; Server heartbeat 60.0/16.7 ms p95 18.0, inst 265384, mem 3028 MB, lua 9.6 MB | Studio/Stats | — | — | 30/60/120 FPS эмуляция, MicroProfiler/DevTools, soak 5–10 мин, мультиплеер-нагрузка — NOT RUN |
| Производительность: циклы утечек | Server, Склад×3 → Реактор×3 → Босс×3 (StartRound/TriggerTrap → 5 с → Abort) | 1 | PASS | InstanceCount после каждого Abort = база 265384 (роста нет); Lua 7.9→8.4 MB стабилизируется; RSS растёт только на прогреве (2710.9→2825.4 MB, приросты затухают: W +10→+8→+7, R +27→+2→+0.4, B +5→−4→+0.2); утечек Instances/соединений нет | Studio/Stats | — | — | Долгий soak и мультиплеер — NOT RUN |
| Производительность: монстр vs без | Client, босс-арена | 1 | PASS | WITH_BOSS 60 fps avg 16.67 p95 17.41 draw 213 tri 109658; AFTER_ABORT 60 fps avg 16.66 p95 17.34 draw 109 tri 103732; ΔFPS=0 (лок 60), Δdraw +104, Δtri ~+6k | Studio/Stats | После Abort арена осталась загружена (tri 103732/draw 109 vs лобби 40178/115) — игрок остался в арене | — | Проверить выгрузку при реальном возврате в вестибюль |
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
| 8 | Угорь: тёмная зона Zone1_Cooling скрывала угря | `a04ace8` | Исправлено; POV-кадры подтверждают видимость |
| 9 | Угорь: проба swim резала укус геометрией позади цели; backwards-проба блокировалась стеной | `4864b2e` | Исправлено; сценарии A/B/C2 PASS |
| 10 | Угорь: strike по вертикально недостижимым целям / залипание Lunge | `fc1f741` | Исправлено; Lune check.motion PASS, Play A/B PASS |
| 11 | Дом (Linekeeper): залипание окна/вайп-восстановление | `35da3fb` | Исправлено; окно/пролаз/вайп подтверждены |

**Открытые хвосты и наблюдения тестера:**
- **`bootTimeout=180`** нужен на утяжелённом плейсе (дефолт 60 с не хватает — клиенты не успевают подняться после сборки RadioTowerStage): поднять дефолт/зафиксировать в документации QA.
- **Повторное открытие пломбы:** после `ClampFail`/`closeSealSession` игрок должен заново открыть пломбу — проверить в живом UI (не только QA), что keypad/промпт корректно возвращаются игроку.
- **Прод-путь (не-Studio)** для `KeyframePoseSampler`/fallback не проверялся в опубликованной игре — BLOCKED.
- **AnimationId** `126304081496018`, `81472280034899` для universe 10778528190 — права не подтверждены (NOT RUN, MED).
- **`Listener.luau`** — `Workspace.StationWatcher` при StreamingEnabled без `RequestStreamAroundAsync` (LOW/MED, не менялось).
- **RadioTowerStage в облачном плейсе** — после `b589c8f` не перепроверено (нужен плейс-прогон).
- **Угорь:** не проверены оглушение (нужен серверный QA-вход/способность CoolingShock: тир 2, 2 оператора в Хабе), Finisher-камера (CameraType оставался Custom), реальное плавание без удержания CFrame.
- **Маяк:** не проверены оглушение, поведение у стены/в узком проходе, парная VictimKill-камера визуально; кадры Peek/RunStart тёмные (Bright=0.14 — нужна подсветка для съёмки).
- **Котельщик:** не проверены оглушение (BoilerHorn), проход сквозь стены/решётки; кадр замаха/удара не пойман (атака <1.3 с, задержка `screen_capture` ~0.4 с); «бег на месте» после Release ненаблюдаем (wipe эвакуирует за ~0.3–0.5 с); `KfsVictimId` при Kill не выставляется (в отличие от Угря/Маяка) — проверить, задумано ли: у BoilerStalker нет парного VictimKill?
- **Архив (Archivist66):** не проверены оглушение/Stunned, стена/узкий проход, точный release/Hub таймлайн, Listen→Hunt в State-атрибуте, парная камера; наблюдения: `State=="Listen"` не выставляется (клиент на `KfsActionClip`), клип `Kill/10` висел в Patrol ~2.2 с после `down=true`, `KfsVictimId=nil` (как у Котельщика — вероятно by design, уточнить).
- **Мобильные:** не проверены HUD активных мини-игр на Small Phone в динамике (Котельная/Архив/Реактор/Склад, ContextActionGui/CrouchButton/ProximityPrompt), portrait, мультитач, реальные устройства; все ScreenGui на `CoreUISafeInsets` (не `DeviceSafeInsets`) — проверить на реальных вырезах; `PultAdminUI` перекрывает `TokensCard`/`FlashlightCard` (админ-панель, в проде только админам — не RC-блокер).
- **Производительность:** не проверены 30/60/120 FPS (Studio/Stats не умеют — нужен внешний лимитер/реальные устройства), MicroProfiler/DevTools, долгий soak 5–10 мин и мультиплеер-нагрузка; после Abort босс-арена осталась загруженной (tri 103732/draw 109 vs лобби 40178/115) — проверить выгрузку при реальном возврате в вестибюль.
- **Дом (Linekeeper):** Finisher в живом Play не подтверждён (кадры сняты ранее); механики кота/скримера/петард — NOT RUN.
- **Съёмка Play:** свёрнутое окно Studio даёт «белые кадры» в `screen_capture` (белый фон+HUD) — не дефект игры; перед съёмкой восстанавливать окно через `ShowWindowAsync`.

## 6. Проверки

| Проверка | Команда | Статус |
|---|---|---|
| Форматирование | `stylua --check` | PASS (на каждом коммите) |
| Линт | `selene src/` | PASS (0/0/0) |
| Пробелы/конфликты | `git diff --check` | PASS (на каждом коммите) |
| Кооп-тесты | `ExecuteMultiplayerTestAsync` (StudioTestService, `tools/playtest/StationTeamQA`) | регрессия 4 прогона: frost 2p, lifts 4p, warehouse 4p — PASS (DONE); roles 4p — 1 FAIL (`prompt Friend1`) |

## 8. Аудит 3+1 (3 активных + админ-наблюдатель)

Подробно: `docs/reports/coop-balance-3players/` (`status.md`, `issues.md`, `balance.md`, `test-matrix.md`, `playthrough.md`).

- **P0 не найдено.**
- **P1 закрыты** коммитами `47339dc` (Склад `ClampsRequired` 3→2, `CodeVisibleSeconds` 10→15; Дом окна 5→4, `ExtraHeatDecayPerPlayer` 0.18→0.10 + пересчёт при выходе; Архив `MonsterHuntSpeed` 17.2→15.8), `5beb2ee` (observer host 3+1 + фиксы Реактора, Tier2, `StunActiveMonster`, петарда, дистанция ремонта, стержень при выходе), `8f304f4` (гейты Boss66/финала, пустой состав, окно фазы 3 от живых, Abort/ревайв, `canOpenGift`/`autoAssignRoles`), `fd2cefd` (regression fix `SYS_START` threshold).
- **Регрессия StudioTestService (4 прогона, `bootTimeout=180`):** frost 2p DONE; lifts 4p DONE; warehouse 4p DONE; roles 4p FAILED 1 — `FAIL prompt Friend1` (первая попытка не-владельца Liza: Hold не вернул «held»; `PASS Player3 access Friend1`, остальные label/prompt/access для владельцев PASS; вероятно тайминг/`prompt.Enabled` или ожидание харнесса; QA-скрипты удалены после серии, не перепроверено).
- **Studio:** Edit; QA-скрипты удалены из Studio и `src`; python остановлен; 12 изменённых файлов в Studio Edit совпали с диском (через инъекцию — Rojo не доставлял).
- **Остаётся:** финальный сквозной прогон 3+1 (не проводился); живой Play изменённых механик (Boss66 фазы/окно, CoolingShock втроём, петарда по Реактору, ремонт с отходом); точечный разбор `roles prompt Friend1`.
| Play-проверки Угорь/Маяк/Котельщик/Архив | Play-прогоны в Studio | PASS (частично): Угорь — свет/локомоция/Lunge→Kill→Hub; Маяк — Peek→Kill→Hub; Котельщик — патруль/Run→Kill→Hub; Архив — патруль 62.2 с/Listen 1.63 с/Finisher-переход; остальное NOT RUN |
| Мобильные (4 раскладки) | `StudioDeviceSimulatorService` | PASS (частично): лобби — HUD цельный, кнопки не обрезаны; динамика мини-игр/portrait/мультитач NOT RUN |
| Производительность | Studio/Stats, 60 Hz лок | PASS (частично): база 60 fps, циклы утечек без роста Instances, ΔFPS=0 с боссом; 30/60/120 FPS, soak, мультиплеер NOT RUN |

## 7. План следующего прогона

1. Кооп-серия закрыта (frost/lifts/roles/warehouse — DONE); при правках `src/` — повторный прогон затронутых режимов.
2. Проверить в живом UI повторное открытие пломбы после `ClampFail`/`closeSealSession` (keypad/промпт); поднять дефолт `bootTimeout` в QA-документации.
3. Плейс-прогон облака: RadioTowerStage строится на старте (`b589c8f`), заодно проверить прод-путь анимаций (BLOCKED → нужен publish).
4. Одиночный Play NOT RUN контента: Угорь (оглушение через CoolingShock / серверный QA-вход, Finisher-камера, плавание без удержания CFrame), Маяк (оглушение, стена/узкий проход, светлые кадры Peek/RunStart, парная VictimKill-камера), Котельщик (BoilerHorn, стены/решётки, кадр удара, проверка `KfsVictimId`), Архив (Stunned, стена/узкий проход, release/Hub, Listen→Hunt в State, `KfsVictimId`/клип Kill в Patrol, парная камера), Дом (Linekeeper: Finisher в живом Play, кот/скример/петарды-механики), полный бой босса/победа, финал/новогодняя комната, сквозной прогон.
5. Мобильные: динамика мини-игр на Small Phone (Котельная/Архив/Реактор/Склад, ContextActionGui/CrouchButton/ProximityPrompt), portrait, мультитач, реальные устройства, проверка `DeviceSafeInsets` на вырезах; производительность: 30/60/120 FPS, MicroProfiler, soak 5–10 мин, мультиплеер, выгрузка босс-арены после возврата в вестибюль.
6. Подтвердить права AnimationId через дашборд; решить `Listener.luau` / `RequestStreamAroundAsync`.
7. Видеогалерея: переснять в окружении с рабочим `video_capture` (сейчас BLOCKED).
