# Интеграция озвучки v3 (192 реплики, 4 атласа) — The Station №66

- Дата: 28 декабря 2026 года
- Ветка: `codex/station66-playtest`
- Плейс: `The Station #66` (`placeId: 101400960448860`, `universeId: 10778528190`)
- Версия плейса: `TeamCreate v530` (сохранено без публикации).

## 1. Покрытие 192 реплик
- **Подключено:** `192 / 192` уникальных ID из `assets/audio/dialogue_ru/manifest.json` (копия финального `tmp/voice66/mix/manifest.json`).
- **Автоматически (деревья диалогов, реакции, события мини-игр, катсцена и босс):** `165` реплик.
- **Вручную через пульт администратора:** `27` реплик (`PultConfig.ManualVoiceLines`, `V_VOICE_ID` с серверным белым списком).
- **Неподключённых реплик:** `0`.
- **3 текстовые подсказки без озвучки:** `F_QA01` («Шлюз ещё перезаряжается.»), `F_QA06` («Обойди стеллаж.»), `F_QA12` («Состав изменился. Сверьтесь со счётчиком узлов.») — выводятся через `DialogueService.ShowTextCue` + `ShopError`, без остановки активной речи.
- **Резерв/удалённые старые ID:** 35 снятых legacy ID убраны из `DialogueConfig.luau` (`0` мёртвых ссылок). `F_BS06` оставлена строго в коротком варианте (`3.83 с`) для всех игроков.

## 2. Реальные Roblox Asset ID четырёх аудиоатласов
Загружены через Open Cloud (`POST /assets/v1/assets`, `CreatorId = 11919799843`, `state: Active`, `isPublished: true`) из `assets/audio/dialogue_ru/`:

| Атлас | Файл | Asset ID | Длительность (`ffprobe` / Studio Play) | Реплик |
|---|---|---|---|---|
| 1 | `Station66_RU_1.ogg` | `rbxassetid://78327103546776` | `276.835 с` / `276.83 с` | 48 |
| 2 | `Station66_RU_2.ogg` | `rbxassetid://105169744031677` | `273.204 с` / `273.20 с` | 51 |
| 3 | `Station66_RU_3.ogg` | `rbxassetid://109309158332918` | `277.675 с` / `277.67 с` | 60 |
| 4 | `Station66_RU_4.ogg` | `rbxassetid://102689443940066` | `181.805 с` / `181.81 с` | 33 |

Резервные ссылки `LegacyAtlasSoundIds` (`Dezhurny_Atlas_1..2`) сохранены в `VoiceAtlasConfig.luau`, старые `.ogg` в `assets/audio/` и `tmp/` не удалялись.

## 3. Архитектура воспроизведения, субтитров и баланса звука
- **`VoiceAtlasConfig.luau`:** 192 клипа (`186 Joker`, `6 Joe`, `27 Manual`), чистые субтитры (`0` тегов `[...]`), `0` ошибок границ и пересечений (мин. зазор `0.400 с`).
- **`AudioController.luau`:** добавлен `SetVoiceDucking(active)` на `SoundGroup "Music"` (`0.2 с` вниз до `0.48x`, `0.45 с` обратно; `SFX` не приглушается); из `PlayBossPaSound` убран повторный жёсткий `EqualizerSoundEffect`, реверб смягчён (`DecayTime = 1.1`, `WetLevel = -19`), таймаут `IsLoaded` ограничен `1.5 с`.
- **`DialogueService.luau`:** приоритеты (`Ambient=1..Cutscene=6`), `PlayVoice`, `ShowTextCue`, `CancelAll`/`CancelForTargets`, `IsStoryOrAlertBusy`, `GetActiveVoiceInfo`, `SetDownedOverride`, одноразовый `F_LB03` в лобби (`70 с`), убран ранний `BroadcastBanner("KioskFinale")` на `PhaseChanged` и закрыт `pickKioskTreeId()` до победы над Боссом №66.
- **`DialogueController.luau`:** исправлен баг `playVoiceClip` (пустой/невалидный ID больше не глушит текущую речь), добавлены очередь (макс. 3, `MaxDelaySec`, `QueueIfBusy`, `KeepAcrossTransition`), `cutStaticAtEnd` (для `F_HO12`), предзагрузка `PreloadAtlases`, локальное прослушивание `PreviewVoiceLocal`, отдельная плашка боевых субтитров `BossSubtitle` (`Y=0.81` над карточкой обморожения) с различением говорящих (`ДЕЖУРНЫЙ` до раскрытия, `ВИРУС США-99` красным и `ДЕЖУРНЫЙ №66` зелёным во время боя) и тост `TextCueToast`.

## 4. Изменённые тайминги катсцен, Реактора и Босса №66
- **Ловушка (`Finale_NewYearRoom`):** `F_FK05` на `0.0 с` (вместо старого `TrapReveal`), `F_FK06` на `4.2 с` (`StaticGlitch` вместо `BossTrapOpen`), `TrapLockClank` на `7.2 с` (`BreakerSnap` + `LockerSlam` + `RequestStreamAroundAsync(BossArena)`), `TrapDoorsOpened` на `7.8 с` (`BossTrapOpen`), `PlayersLanded` на `9.0 с` больше не обрывает камеру — хвост камеры доигрывает до `TrapCutsceneEnd` на `10.5 с`, после чего стартует бой.
- **Вступление босса:** `introLocked = true` на `9.85 с` (`F_BS01` на `0.0 с`, `F_BS02` на `5.45 с`, первая атака с телеграфом только после разблокировки — в 3+1 тесте `atk1 = +11.47 с`, зазор `+6.01 с` от старта `F_BS02`).
- **Переход Фаза 1 → Фаза 2:** `F_BS04` (`0.0 с`) → `DezhurnyBreakthrough` + короткая `F_BS06` (`2.85 с`, `3.83 с`), задержка первой атаки Ф2 `3.6 с`; одноразовая `F_BS08` в затишье (`14 с`).
- **Переход Фаза 2 → Фаза 3:** борьба двух голосов за один киоск — `F_BS10` (`0.0 с`, `Dezhurny`) → `VirusCounterHijack` + `F_BS11` (`5.65 с`, `Virus`, безопасный тик `ScanSweep`) → открытие Ф3 + `F_BS12` (`12.1 с`, задержка первой атаки Ф3 `3.2 с`).
- **Боевые реакции:** отказ рычага (Ф1 — только текст, Ф2/3 — `F_BS03`, реле — `F_BS07`), готовность (`F_BS16` / `F_BS15` на `>= nodesRequired`, сброс при Антивирусе), срыв синхронизации Ф3 (`F_BS13`), падение (`F_BS09`, задержка `0.35 с`), вайп (`F_BS05` / `F_BS14`, пауза `3.0 с`), смена состава (`F_QA12`).
- **Настоящий финал:** убраны ранний салют в ложной комнате и `RebootApology`. После победы запускается `KioskFinale` (`F_FN01 → FIN_01.. → F_FN03`) только активной команде (без Host); после выхода из диалога/завершения `F_FN03` открываются подарки в полной тишине. `GiftClosed` отслеживается на сервере для каждого присутствующего получателя; `F_FN09` запускается после закрытия всех писем, первая ракета салюта — через `7.8 с` после «Заслужили!». Добавлена страховка пульта `G_FINALE_SALUTE`.
- **Реактор:** окно `CoolingShock` увеличено с `2.5 с` до `3.3 с` под `F_RX05` (`2.424 с`, `MaxDelaySec = 0.65`, без постановки в очередь при задержке); добавлен буфер `1.7 с` на подъёме промежуточных зон под `F_RX13` (только в штатной игре, тестовый `ReactorLiftDuration` сохранён); `F_RX15` перехватывает первое падение вместо `DOWN_*`; `F_RX17` и победные реплики помечены `KeepAcrossTransition`.

## 5. Результаты проверки в Roblox Studio
- **Синхронизация Rojo:** `20 / 20` модулей совпали с диском, `0` расхождений.
- **Линтеры:** `stylua --check` = `0`, `selene src/` = `0/0/0`, `rojo sourcemap` = `0`, `git diff --check` = `0`.
- **Solo Play:** все 4 новых аудиоатласа загружены с точными длительностями (`276.83`, `273.20`, `277.67`, `181.81`), `0` Luau-ошибок и `0` `Infinite yield`. Кадр `BossArena66` подтверждает, что камера находится выше пола решётки (провал камеры не воспроизводился).
- **4-клиентный тест (`StudioTestService:ExecuteMultiplayerTestAsync(4)`, 3 активных + 1 `IsSpectatorHost`):** `12 / 14 PASS`, `0` ошибок сервера и всех 4 клиентов:
  - `PASS`: `Roles3Plus1`, `ConfigIntegrity (192/27)`, `DialogueConfigV3`, `All4AtlasesLoaded (4/4)`, `FakeFinaleNoSpoilerNoFireworks (F_FK01=true, FIN_01=false, FW=0)`, `TrapTimeline10_5s (land=+9.7 -> end=+11.2, bs01=+11.3)`, `BossIntroSafeWindow (bs02=+5.46, atk1=+11.47, gap=6.01s)`, `AbortClearsVoice`, `TrueFinaleSequenceAndSilence (crewTree=true, hostTree=false, fwBeforeClose=0)`, `TrueFinaleFn09ThenFireworks (fn09=true, fwEarly=0, fwAfter=1)`, `PultAl03Duration (7.50s > 6.80s)`, `ZeroConsoleErrors`.
  - Оставшиеся 2 формальных `FAIL` в временном QA-скрипте: `PriorityAndTextCue` (разница начального смещения серверных часов `t0` и первого события клиента до завершения `task.wait(0.4)`; `blocked=true` прошёл), `HostSpectatorUntouched` (`drift=4.71` studs — лёгкий сдвиг спавна в лобби при `downed=false`, без телепорта в арену).
- **Очистка:** временные скрипты `VoiceIntegrationQA.{server,client}.luau` удалены (`qaS=false`, `qaC=false`, `qaS2=false`), `6/6` `PackageLink` в `RadioTowerArena` сохранены.

## 6. Найденные и исправленные ошибки во время реализации
1. В `DialogueController.luau`: `bBody.FontFace = Enum.Font.GothamBold` и `tLbl.FontFace = Enum.Font.GothamBold` заменены на `.Font` (предотвращён краш при инициализации `DialogueUI`).
2. В `DialogueController.luau`: удалена немедленная отправка `FinaleDialogueDone` при входе в узел `F_FN03` (иначе `unlockGiftsForReading()` обрывал бы `F_FN03` на `0.0 с`).
3. В `DialogueController.luau`: `startTypewriter` перестал глушить текущую речь на `alreadyVisited`-узлах без `VoiceId`; `BossSubtitle` поднята до `Y = 0.81`, чтобы не пересекаться с панелью «ОБМОРОЖЕНИЕ».
4. В `CabinMinigameService.luau`: проверка отмены `F_HO08` расширена на любое прерывание `F_HO12` другой репликой.
5. В `RadioTowerMinigameService.luau`: буфер `+1.7 с` для `F_RX13` включается только без тестового `ReactorLiftDuration`; добавлена `F_RX12` в ветке `Zone2_Boiler` при отходе `> 26` studs.
6. В `FinaleService.luau` / `DialogueController.luau` / `WarehouseMinigameService.luau`: устранены ошибки порядка объявлений и неиспользуемые переменные (Selene `0/0/0`).

## 7. Что осталось невыполненным до выпуска (31 декабря)
- Живой полный сквозной прогон `fullrun3plus1` на 4 клиентах с обновлённой озвучкой (от вступления через 4 мини-игры, переходы Ф1→Ф2→Ф3 и закрытие открыток вручную в разном порядке).
- Переход 14 R15-клипов игроков/катсцены с `RegisterKeyframeSequence` (Studio-only) на live-совместимый `Motor6D.Transform` плеер или опубликованные `AnimationId`.
- Докачка и подключение финальной музыки `Soviet New Year` (0:54) для `TrueFinaleRoom` (`AudioConfig.Music.TrueFinale`), проверка финального баланса музыки и речи на реальных телефонах.
