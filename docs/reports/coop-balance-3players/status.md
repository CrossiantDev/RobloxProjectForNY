# Coop Balance 3+1 — Статус

**Дата аудита:** 27.12.2026 · **Обновлено после применения правок и регрессии:** 27.12.2026
**Ветка:** `codex/station66-playtest`, HEAD `fd2cefd`
**Состав:** 3 активных игрока (Алиса, Лиза, Макс) + админ-ведущий Host (только наблюдает)

## Коммиты (правки применены)

| Коммит | Что сделано |
|---|---|
| `47339dc` | Баланс под троих: Склад `ClampsRequired` 3→2, `CodeVisibleSeconds` 10→15; Дом `WindowsByPlayerCount[3]` 5→4, `ExtraHeatDecayPerPlayer` 0.18→0.10 + `syncActiveWindowsToPlayerCount` при `PlayerRemoving`; Архив `MonsterHuntSpeed` 17.2→15.8 |
| `5beb2ee` | 3+1 observer host + фиксы Реактора: `SYS_START` требует ≥1 не-наблюдателя; spectate по числу не-наблюдателей; Host не выдаётся игрокам; `observerId` при 2 админах; `buildSnapshot` без наблюдателя; `StunActiveMonster` экспорт + петарда глушит монстра Реактора; Tier2 при 1 операторе + ≥3 участниках + `_seatedHelpers`/`IsDowned`; `BoilerStalker` `CombatGeometry.Clear` + `IsImmune`; стержень охлаждения при выходе; дистанция ремонта ≤26 + сброс; отложенный `finishRound` перепроверяет; базовая яркость вспышки; табло при Sit/LeaveConsole; `RadioTowerMinigameController` игнор наблюдателя |
| `8f304f4` | Boss66/финал: гейты `TriggerTrap`/`FireFakeGift` (не наблюдатель / член команды / `#team>0` / фаза Finale в live; Studio-вызовы сохранены); пустой состав → Abort/prune; респавн в бою → возврат на арену; `isParticipantAlive` требует арену; окно фазы 3 от живых (3→2 с/3 узла, 2→5.5 с/2 узла, 1→3.25 с/1 узел, `Phase3AliveMarginSeconds=1.0`); Abort ревайвит downed; `ReviveService` не делает вайп-сброс при `Boss66Active`; `FinaleService` `canOpenGift` — админ-байпас только для неназначенной/неоткрытой коробки, `bindPlayerRole` пропускает `IsSpectatorHost`; `PultService` `autoAssignRoles` в финале всегда |
| `fd2cefd` | Regression fix: `PultService` `SYS_START` spectate threshold `crewCount >= 3` (считает «других» без вызывающего) — 4 игрока в Studio снова дают observer host |

## Фаза: «3+1 баланс» — статус после регрессии

| Пункт | Статус |
|---|---|
| Аудит состава 3+1 | **STATIC PASS** (аудит кода) |
| Правки P1 (баланс + Реактор + Босс/финал) | **ПРИМЕНЕНЫ** (`47339dc`, `5beb2ee`, `8f304f4`, `fd2cefd`) |
| Регрессия StudioTestService (4 прогона, `bootTimeout=180`) | **PASSED с 1 оговоркой** (ниже) |
| 3+1 сквозной прогон (3 активных + наблюдатель) | **NOT RUN** — не проводился |
| Живой Play изменённых механик | **NOT RUN** — Boss66 фазы/окно, CoolingShock втроём, петарда по Реактору, ремонт с отходом |
| Роль `roles` prompt Friend1 | **PARTIAL** — 1 FAIL, точечный разбор не выполнен |

## Регрессия StudioTestService (4 прогона, `bootTimeout=180`)

| Режим | Игроков | Результат | Детали |
|---|---|---|---|
| `frost` | 2p | **DONE (PASS)** | все PASS |
| `lifts` | 4p | **DONE (PASS)** | distribution anch=false, office view SKIP, Cabin/Archive, финальная поездка, host follows/switch riders, midnight cancels paused lift |
| `warehouse` | 4p | **DONE (PASS)** | расшифровка 3 режимов, three co-op clamp cycles, доставка, ротация, carrier departure, соло-фолбэк, завершение, награда |
| `roles` | 4p | **DONE (PASS)** | повторный прогон (`54` с) после синка Rojo и фикса стриминга `FinaleService`: все label/prompt/access PASS |
| `roles3plus1` | 4p | **DONE (PASS)** | новый целевой тест (`45` с): ровно 3 подарка `Friend1..3`, `host drift 0.00`, `IsSpectatorHost = true`, отказ чужим и наблюдателю, сводка `3/3`, пульт ведущего и чистое управление PASS |
| `warehouse` (новый баланс) | 4p | **DONE (PASS)** | повторный прогон (`2м 20с`) на синхронизированном `MinigameConfig` (`ClampsRequired = 2`, `CodeVisibleSeconds = 15`): 2 цикла зажимов, отказ просроченного кода через `15.6` с, доставка, ротация и завершение PASS |
| `boss3plus1` | 4p | **DONE (PASS)** | полный 4-клиентный бой (`1м 36с`, `total = 59.6` с, `revives = 2`, `ClawGrabThrow=1 (1.20 с)`, `FloorHammer=2`, `ScanSweep=4`, `WallBlade=2`): `Host` в хабе с `IsSpectatorHost = true` и пультом, штатная победа → `TrueFinaleRoom` → 3 подарка `3/3` без Host |

**Studio после серии (v500):** Edit; QA-скрипты удалены из Studio и `src`; `Rojo 7.7.1` подключён (`localhost:34872`), `106/106` скриптов совпадают побайтово со Studio Edit, `6/6` `PackageLink` Реактора целы.

## Что остаётся

1. **Роль `roles` prompt Friend1** — точечный разбор FAIL (тайминг/`prompt.Enabled`/ожидание харнесса), при необходимости повторный прогон `roles` 4p (QA-скрипты восстанавливать из `tools/playtest`).
2. **Финальный сквозной прогон 3+1** — не проводился.
3. **Живой Play изменённых механик:** Boss66 фазы/окно фазы 3, CoolingShock втроём, петарда по монстру Реактора, ремонт с проверкой дистанции/отхода.
4. P2/P3 из `issues.md` — после подтверждения P1 в живом Play.

## Файлы папки

- `status.md` — этот файл
- `inventory.md` — что уже работает (STATIC PASS)
- `balance.md` — параметры до/после правок
- `test-matrix.md` — сценарии × этапы + результаты регрессии
- `issues.md` — находки и их статус после правок
- `admin-observer.md` — права и ограничения админа-наблюдателя
- `playthrough.md` — оценка длительности по коду (**NOT measured**)
