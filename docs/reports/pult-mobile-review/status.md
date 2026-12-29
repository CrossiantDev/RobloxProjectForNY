# Пульт администратора (ПК + телефон), `FlashlightHold`, «Тихий ведущий» и честные тесты 3+1

Дата: 2026-12-29
Ветка: `codex/station66-playtest`
Сохранение в Studio: **`TeamCreate v565`** (без публикации)

## Что сделано

1. **Адаптивный пульт администратора (`src/client/Controllers/PultController.luau`)**
   - Полная ПК-версия (9 разделов + компактная верхняя полоса, `F4` / `P`).
   - Портретный режим телефона (`MobilePortrait`): полноэкранная панель с 5 нижними вкладками (`Обзор`, `Камеры`, `Голос`, `Игра`, `Ещё` с сеткой подвкладок 3x2), компактная плашка `MobilePill` (внизу справа в режиме наблюдателя, сверху по центру в режиме «Я играю»).
   - Альбомный режим телефона (`MobileLandscape`): полоса наблюдения + выдвижная правая панель.
   - `CoreUISafeInsets` + `IgnoreGuiInset = false`, чтобы верхняя панель Roblox не перекрывала кнопки пульта.
   - `ScreenOrientation = Sensor` только у ведущего; у обычных игроков сохраняется `LandscapeSensor`.
   - Защита от случайных нажатий при прокрутке (`bindSafeTap`), подавление стандартного `TouchGui` при раскрытом пульте / FreeCam / наблюдении, замена tofu-глифа `✕` на `X` / `X Выход`.

2. **Свободная сенсорная камера (`src/client/Util/TouchCameraRig.luau`)**
   - Отдельный переиспользуемый модуль (джойстик движения, поворот пальцем по правой части экрана, кнопки вверх/вниз, скорость `0.5x / 1x / 2x`, зум FOV `+/-`, верхняя панель с чипами 3 игроков, переключателем камер локаций, кнопкой локального звука, возвратом к пульту и выходом).

3. **Локальный режим «Тихий ведущий» (`AudioController.luau`, `DialogueController.luau`, клиентские SFX)**
   - Режимы `Normal` / `VoiceOnly` / `Silent` действуют только на устройстве ведущего и не влияют на звук у друзей.
   - Отдельная шина `HostPreview`: кнопка `♪ Себе` воспроизводит превью реплики даже при полностью выключенном звуке (`Silent`).
   - Все клиентские звуки переведены на `SoundGroup = SoundService.SFX` (`PultController.playRemoteSfx`, `MonsterAnimatorController`, `Listener`, `RadioTowerMinigameController`, `ReactorCameraFeed`, `ReactorMonitors`, `ReactorTactileGames`).

4. **Исправление `FlashlightHold` и R15-анимаций (`src/client/Controllers/PlayerAnimController.luau`)**
   - Перенос драйвера поз с `BindToRenderStep` на `RunService.Stepped` (выполняется после записи `Transform` встроенным `Animator`).
   - Учтено, что аватары используют `AnimationConstraint`, а не только `Motor6D`.

5. **Исправления серверного пульта (`src/server/Services/PultService.luau`)**
   - `restartStage()` больше не передаёт наблюдателя `host` как инициатора раунда.
   - `REH_LAUNCH_TRAP` сначала вызывает `abortAllMinigames()`, чтобы состояние других мини-игр не протекало в ловушку.
   - Добавлен счётчик отмены `_restartSeq`: `abortAllMinigames()`, `G_RESET_SHIFT` и смена режима отменяют отложенный на 0.65 с запуск `restartStage()`, чтобы перезапуск не срабатывал уже после сброса смены.

6. **Постоянная Studio-only помощь для полной репетиции**
   - Добавлен опциональный скрипт `tools/playtest/FullRehearsalHelper.server.luau` и обновлено описание в `tools/playtest/README.md`.
   - Поправлен тестовый харнесс `tools/playtest/StationTeamQA.server.luau` (проверка пустой домашней поленницы по тексту `"Запас пуст"`, возврат к печи со двора, `StartStage = 2` для честной проверки `CompletedStage_2` в Доме, опрос репликации `AnimCheck` и восстановление `ShiftStarted` в `pult_live_audit`).

## Результаты проверок

| Проверка | Вердикт | Факты |
|---|---|---|
| `FlashlightHold` локально (Desktop Play) | **PASS** | `Idle` RS=7.7° -> `CarryHeavy` RS=37.4° RE=77.2° -> `Idle` RS=7.8° -> `FlashlightHold` RS=68.8° RE=26.3° -> `Idle` RS=8.5° |
| `CarryHeavy -> Idle -> FlashlightHold` удалённо (`liza` видит `alisa`) | **PASS** | `ov=CarryHeavy ang=0.65` -> `ov=nil ang=0.13` -> `ov=FlashlightHold ang=1.16` (~66.5°) |
| «Тихий ведущий» (мобильные кнопки `mob_06_more_audio`) | **PASS** | `Silent`: Music=0, SFX=0, Voice=0, HostPreview=1 (`PultVoicePreview` звучит локально). `VoiceOnly`: Music=0, SFX=0, Voice=1. `Normal`: Music=0.42, SFX=0.85, Voice=1 |
| UI iPhone 7 Portrait (`374x608`) | **PASS** | Автопроверка границ и `TextFits`: `issues=0` |
| `pult_live_audit` (4 клиента, `38.4 с`) | **PASS** | `non-admin denied by PultConfig` x3, `OBS_PLAYER` x3, `host_drift=0.00`, удалённые анимации, одиночная и командная речь, `V_CANCEL_OWN`, `G_PAUSE`, `G_REVIVE`, `S1_C2`, воскрешение `CabinDead`, `FIN_HOLD_SALUTE`, `FIN_UNLOCK_GIFTS`, `FIN_LAUNCH_SALUTE`, наблюдатель не тронут |
| `rehearsal3plus1_cabin120` (4 клиента, БЕЗ читов) | **PASS** | `won=true`, `dur=129.7s`, `lastLeft=1`, `radioFixes=2`, `catFeeds=4`, `winFixes=33`, `alive=3 dead=0`, `heat=63`, `cat=76`, `radio=true`, `broken=0`, `CompletedStage_2=true`, ведущий не тронут |
| `rehearsal3plus1_cabin120_1dead` (4 клиента, БЕЗ читов, `max` убит на `55.1 с`) | **PASS** | `won=true`, `dur=129.7s`, `lastLeft=1`, `radioFixes=2`, `catFeeds=4`, `winFixes=28`, `alive=2 dead=1`, `heat=88`, `cat=82`, `radio=true`, `broken=0`, `CompletedStage_2=true`, ведущий не тронут |
| Соло-проход владельца «Я играю» (1 аккаунт) | **PASS с ограничениями** | Смена в `OwnerRehearsalPlay`, этапы 1–4, ловушка, босс, истинный финал (`gift1=true`, четвёртый подарок ведущего не создаётся), возврат в `IsSpectatorHost=true` |
| Гейты качества и чистоты | **PASS** | `stylua --check src/ tools/playtest/` = 0, `selene src/` = 0/0/0, `rojo sourcemap` = 0, `git diff --check` = 0, временные `StationTeamQA` удалены из `src/`, `6/6` `PackageLink` целы, `pultFocus=0` |

Примечание по `GameStateService`: приватная таблица `_completedStages` не очищается командой `G_RESET_SHIFT` (в рамках задачи не менялось). В обычном прохождении 31 декабря все этапы начинаются со значения `false`.

## Скриншоты (21 файл)

### ПК (10)
| Файл | Экран |
|---|---|
| [pc_00_compact.jpg](./pc_00_compact.jpg) | Компактная полоса поверх живого Лобби |
| [pc_01_overview.jpg](./pc_01_overview.jpg) | 1. Обзор смены |
| [pc_02_observe.jpg](./pc_02_observe.jpg) | 2. Наблюдение |
| [pc_03_stage.jpg](./pc_03_stage.jpg) | 3. Мини-игра |
| [pc_04_voice.jpg](./pc_04_voice.jpg) | 4. Озвучка |
| [pc_05_balance.jpg](./pc_05_balance.jpg) | 5. Угрозы и баланс |
| [pc_06_crew.jpg](./pc_06_crew.jpg) | 6. Участники |
| [pc_07_emergency.jpg](./pc_07_emergency.jpg) | 7. Аварийный |
| [pc_08_finale.jpg](./pc_08_finale.jpg) | 8. Финал |
| [pc_09_rehearsal.jpg](./pc_09_rehearsal.jpg) | 9. Репетиция |

### Телефон (11)
| Файл | Экран |
|---|---|
| [mob_00_collapsed.jpg](./mob_00_collapsed.jpg) | Свёрнутая плашка `MobilePill` поверх Лобби |
| [mob_01_overview.jpg](./mob_01_overview.jpg) | Портрет: Обзор |
| [mob_02_observe.jpg](./mob_02_observe.jpg) | Портрет: Камеры |
| [mob_03_freecam.jpg](./mob_03_freecam.jpg) | Портрет: `TouchCameraRig` (свободная камера) |
| [mob_04_voice.jpg](./mob_04_voice.jpg) | Портрет: Голос |
| [mob_05_stage.jpg](./mob_05_stage.jpg) | Портрет: Игра |
| [mob_06_more_audio.jpg](./mob_06_more_audio.jpg) | Портрет: Ещё -> Аудио («Тихий ведущий») |
| [mob_07_more_finale.jpg](./mob_07_more_finale.jpg) | Портрет: Ещё -> Финал |
| [mob_08_landscape_obs.jpg](./mob_08_landscape_obs.jpg) | Альбом: полоса наблюдения |
| [mob_09_landscape_drawer.jpg](./mob_09_landscape_drawer.jpg) | Альбом: выдвижная панель пульта |
| [mob_10_small_375.jpg](./mob_10_small_375.jpg) | Узкий экран iPhone 7 (`374x608`) |

## Как пользоваться пультом с телефона 31 декабря

1. Зайди с телефона под аккаунтом администратора (`pushing_forward` / `monretty1` / владелец плейса).
2. Нажми на плашку пульта (внизу справа в режиме наблюдателя).
3. В разделе `Ещё -> Аудио` выбери `Тихий` (выключает музыку, SFX и речь только на твоём телефоне; кнопка `♪ Себе` всё равно проигрывает превью локально) или `Только голос`.
4. В портрете держи экран вертикально для работы с вкладками; для обзора комнаты поверни телефон горизонтально (`Альбом`) или открой `Камеры -> Свободная камера` (`TouchCameraRig`).

## Честные ограничения соло-теста с одного аккаунта

- Этапы 1–3 запускаются через стандартный 9-секундный спуск на лифте.
- **Склад**, **Реактор** и **Босс №66** содержат замки на 2–3 игроков; в режиме `Я играю` для их прохождения нажимай `СИМУЛИРОВАТЬ НАПАРНИКОВ` (`REH_SIM_COOP`).
- **Дом** и **Архив** проходимы в одиночку без симуляции, но рассчитаны на баланс троих игроков.
- В истинном финале создаётся только подарок для роли Алисы (`GiftBox_Dynamic_Friend1`); четвёртый подарок ведущего не появляется.
- Для проверки в обычном Roblox потребуется отдельно опубликовать плейс в приватном режиме (сейчас он только сохранён в `TeamCreate v565`, не опубликован), затем зайти одному, открыть раздел `9. Репетиция` и включить `Я играю`.
