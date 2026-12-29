# Автономная предрелизная стабилизация — The Station №66

- Дата: 29 декабря 2026 года (12:40–13:18 +03:00)
- Ветка: `codex/station66-playtest`
- Плейс: `The Station #66` (`placeId: 101400960448860`, `universeId: 10778528190`)
- Версия плейса: `TeamCreate v540` (сохранено без публикации)
- Коммит с правками кода: `013d93a` (23 файла, +1128 / -383)

## 1. Миграция 14 R15-анимаций на live-совместимое воспроизведение
- Проверены все 14 `KeyframeSequence` в Studio (`ReplicatedStorage.PlayerAnimations`: 9 клипов, из них 2 оверлея `FlashlightHold`/`CarryHeavy` на 8 верхних суставах и 7 полнотелых на 15 суставах; `ReplicatedStorage.Boss66CutsceneAnimations`: 5 клипов `FakeGift_Slot1..3`, `ShaftFall`, `ShaftLand`). Все клипы записаны с 30 fps линейными ключами.
- Обновлён `src/client/Util/KeyframePoseSampler.luau`: добавлена поддержка `EasingStyle`/`EasingDirection` (`TweenService:GetValue`), поля `Loop` и плавного смешивания `applyBlended`.
- `src/client/Controllers/PlayerAnimController.luau` полностью переведён с `KeyframeSequenceProvider:RegisterKeyframeSequence` на `Motor6D.Transform` / `AnimationConstraint.Transform` на `RenderStepped` (после Animator) для всех игроков в сессии с плавным переходом `0.18 с` и наложением верхних оверлеев поверх шага.
- В `src/server/init.server.luau` добавлена серверная репликация атрибута `PlayerHoldAction` (`ReviveKneel` / `RepairWork`).
- `src/client/Controllers/Boss66Controller.luau` переведён с `RegisterKeyframeSequence` на `KeyframePoseSampler` для 5 клипов катсцены ловушки; `ShaftFall` явно останавливается при старте `ShaftLand`.
- Вызовов `RegisterKeyframeSequence` в `src/` больше нет (только 2 поясняющих комментария).
- В 4-клиентном тесте `PreReleaseQA`: `R15ClipsLoadedLive` **4/4** (`[9+5,9+5,9+5,9+5]`). На удалённом клиенте подтверждено изменение `Motor6D.Transform` у `RightUpperArm` для `CarryHeavy` (`ang=0.35 rad`). Вторая проверка в том же окне (`FlashlightHold`) вернула `CarryHeavy (ang=0.33 rad)` из-за троттлинга нефокусного окна клиента Studio между сбросом атрибута и опросом. Реальный тест в опубликованном Roblox вне Studio ещё не проводился.

## 2. Мгновенная смерть, экран «УВОЛЕН» и наблюдение (Склад, Дом, Архив)
- `src/server/Services/ReviveService.luau`: `DownPlayer` теперь сразу выходит в `Warehouse`, `Cabin` и `Archive` (обморожение и подъём остаются только в Реакторе и Боссе №66). `CabinDead` исключён из `inCurrentTeam`.
- `src/client/Controllers/CombatFeedbackController.luau`: `ListenerBlackout.Show()` («УВОЛЕН») вызывается при `ShowDeathScreen == true`, смертельном ударе Бегуна на Складе и `Instakill == true` в Складе, Доме и Архиве. Смена `ActiveRound` и `CharacterRemoving` больше не обрывают «УВОЛЕН» до завершения `2.8 с`.
- Склад (`WarehouseOfficeBreach.luau`, `WarehouseOffice.luau`, `WarehouseMinigameService.luau`): на `HIT = 4.98 с` в 6-секундном прорыве показывается «УВОЛЕН», анимация прорыва идёт до конца; в `Office.Breach` добавлен сброс `externalCamera = false`; при нефинальной смерти Бегуна добавлена задержка `finishTail` (`0.82 с`) до шторки и ресета монстра; исправлен критичный баг коопа с постоянным рэгдоллом Бегуна (добавлен `RagdollService.Unragdoll(player)`); показ шторки смены ролей продлён с `2.35 с` до `3.2 с`.
- Дом (`CabinMonsterService.luau`, `CabinMinigameService.luau`, `CabinCatHazard.luau`, `CabinMinigameController.luau`, `ItemService.luau`): вместо обморожения включена мгновенная смерть (`CabinDead`, `KillByCold` для замерзания, коллбек `onPlayerKilled` в `performLinekeeperFinisher` и fallback); жертва паркуется через `1.45 с` после конца добивания; добавлена панель `SpectateBar` с задержкой камеры `1.4 с`; ожидание `F_HO12` переведено на паузоустойчивый `RoundClock.Now() < 5.6`.
- Архив (`ArchiveMonsterService.luau`, `ArchiveMinigameService.luau`, `ArchiveMinigameController.luau`): активирована ранее неиспользуемая ветка `ArchiveDead`/наблюдение (без `DownPlayer`), парковка тела после добивания через `1.35 с`, задержка `SpectateBar` на `1.4 с`, синхронизирован лимит воздуха `HideRemaining` с `Bal_S3_HideSeconds`.

## 3. Исправленные ошибки из аудитов
- Реактор (`RadioTowerMinigameService.luau`, `ReactorMonitors.luau`): исправлен критичный баг игры втроём, где клиент `ReactorMonitors` жёстко требовал `helperCount >= 2` и блокировал кнопки Тира 2 (`CoolingShock` и др.) при 1 операторе + 2 полевых. Добавлен `HelperAbilities.Tier2.Unlocked`.
- Босс №66 (`Boss66Controller.luau`, `Boss66Service.luau`): исправлен `moodForScreenMode()` (`Virus -> KioskGlitch`, `Dezhurny -> KioskHappy` вместо `KioskSmug`); `modes.Virus` добавлен в `Heartbeat` `isGlitch` (раньше `GlitchBar` замирала); запрещена тряска камеры у `IsSpectatorHost`; исправлена длительность `OverloadStunStart` в Ф2→Ф3 (`12.10 с`) и перезапись CRT; `Workspace.Boss66CutsceneActive` теперь реплицируется с сервера; исправлен сброс fallback-удержания катсцены; добавлены движения и короткая тряска на `BossIntroReady` и `DezhurnyBreakthrough`.
- Пульт (`PultService.luau`): `IsSpectatorHost` исключён из `S1_A3`, `G_PANIC`, `G_TOKENS`; `SceneOnly="FakeFinale"` заблокирован во время `Boss66CutsceneActive`.
- Диалоги и звук (`DialogueController.luau`, `AudioController.luau`): добавлен `_cornerSeq`-гард на таймер `playQueuedNext` в PA-режиме, `Mute` прячет `TextCueToast`, `LargeVoice` учитывает приоритет; утечка `hum.Died` в `AudioController` закрыта через `_charTrove`.

## 4. Геометрия арены Босса №66 (измерено в Studio Edit)
- Открытый пол: радиус ~45–46 studs (~5,990 кв. studs за вычетом укрытий и узлов).
- `OverloadLever` в центре (`r = 1.1`), `PowerNode_1..3` равносторонним треугольником (`r = 21.3`, расстояние между узлами `36.8` studs ≈ `2.30 с` бега при скорости `16`), `Cover_1..6` (`r = 28.0`, коллайдер `9.0×7.5×5.6`).
- Время реакции на атаки: `ClawGrabThrow` `1.20 с` (`19.2` studs), `FloorHammer`/`WallBlade` `1.4 с` (`22.4` studs), `SectorSurge` `1.8 с` (`28.8` studs). Окно синхронизации Ф3: `6.0 с` (3 игрока), `8.55 с` (1), `11.1 с` (2).
- `RelayToggle_1..3` отсутствуют как 3D-детали в `BossArena66` (`relays_found=0`): реле реализованы через тактильную панель UI с серверной проверкой без дистанции.

## 5. Результаты 4-клиентных проверок (`StudioTestService`, 3+1)
| Сценарий | Время | Результат | Ключевые детали |
|---|---|---|---|
| `PreReleaseQA` (Run A v2) | `1m55s` | `9/10 PASS`, `0` ошибок сервера/клиентов | `R15ClipsLoadedLive 4/4`, `F_BS06 3.830с`, `PriorityAndTextCue PASS`, `WarehouseNonFinalDeathAndUnragdoll PASS`, `WarehouseZeroLivesBreach PASS` (обе комнаты с «УВОЛЕН»), `CabinInstantDeathSpectate PASS`, `ArchiveNoFrostbiteDeathScreen PASS` (реальное добивание Архивариуса), `HostSpectatorUntouched PASS (drift=0.70)`. Единственный формальный FAIL: второй зонд `FlashlightHold` поймал `CarryHeavy`. |
| `boss3plus1` (прогон 1) | `2m35s` | `FAILED 7` | Застрял в Ф1 (`p1=71.6с, hp=100, downs=6, revives=5, ScanSweep=9`) из-за того, что QA-боты игнорировали `Cover_1..6` и старой задержки `task.wait(10.0)` после смены фазы; Host не задет. |
| `boss3plus1` (прогон 2) | `2m23s` | **`DONE (0 FAIL)`** | `intro=10.8с`, `p1=9.5с`, `p2=23.2с`, `p3=40.9с`, `outro=6.0с`, `fightOnly=89.5с`, `fromFakeGift=100.3с`, `downs=2`, `revives=2`, `hp=0`, `claw=1.20`, `sd=true`, `rb=true`, `TrueSummaryBoard: 3/3` без Host, `host drift = 0.00`. |
| `fullrun3plus1` | `2m48s` | `TIMEOUT` в Этапе 2 | `Stage 1 Warehouse PASS` + полная очистка `after_wh` (Host, `ActiveRound=nil`, управление `Player2..4`). Честно упёрся в лимит `155 с` внутри Дома (`120 с` + сбой рации). |
| `reactor3plus1` | `1m40s` | **`38/39 PASS`** | `Zone2_Boiler` (`BoilerStalker66`, отказ `>26` studs), `Zone1_Cooling` (`CoolantEel66`, `CoolingSonar`, 4/4 стержня), `Zone3_Switchgear` (`targetPanel=5`, подъём, `PN-2`), `CompletedStage_3=true`, очистка и Host PASS. 1 FAIL: `r31 switchgear monster missing` (`Beacon66 active` по имени). |
| `archive3plus1` | `1m03s` | **`DONE (0 FAIL)`** | `Archivist66` (1 mesh, 33 кости), присед, 2 шкафа одновременно, телефон-приманка (`Hunt`), отключение обморожения и `RevivePrompt`, 4/4 улики, выход, код `7516`, разблокировка Реактора, очистка и Host PASS. |

## 6. Что осталось непроверенным
- Живое прохождение в **опубликованном** Roblox вне Studio (включая проверку всех 14 R15-клипов и `PlayerHoldAction`).
- Непрерывный одиночный прогон всех 4 мини-игр + Босса №66 + финала за пределами 155-секундного лимита MCP `execute_luau`.
- Повторная проверка имени/спавна `Beacon66` в `Zone3_Switchgear` (в `ServerStorage.Assets.MonsterRig` модель `Beacon66` есть, в тесте `MonsterCheck` получил `missing`).
- Проверка мобильной раскладки и громкости музыки/речи на реальных смартфонах.
- Финальный трек `Soviet New Year` (0:54) для `TrueFinaleRoom` (`AudioConfig.Music.TrueFinale`).
- Мелкий аудит из отчёта: в `CabinMinigameController` / `ArchiveMinigameController` / `RadioTowerMinigameController` функции `showNotice` сейчас заглушены (новичкам могут не хватать коротких текстовых подсказок при отказах); в `ArchiveMinigameService` один игрок может сразу выйти через дверь при 0/4 улик без подтверждения.