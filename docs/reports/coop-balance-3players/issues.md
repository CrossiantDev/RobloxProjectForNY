# Coop Balance 3+1 — Остаточные находки (issues)

**Дата:** 27.12.2026 · Ветка `codex/station66-playtest`, HEAD `fd2cefd`
**Статус:** правки P1 **применены и закоммичены** (`47339dc`, `5beb2ee`, `8f304f4`, `fd2cefd`), регрессия StudioTestService пройдена с 1 оговоркой (`roles` 4p: `FAIL prompt Friend1`); живой Play 3+1 и точечный разбор `roles` — открыты. Ниже — исходные находки аудита, статус закрытия см. в таблице «Закрыто коммитами».

## Закрыто коммитами (P1 из таблицы ниже)

| # | Находка | Коммит |
|---|---|---|
| 1 | `SYS_START` без ≥1 не-наблюдателя | `5beb2ee`, `fd2cefd` (spectate threshold `crewCount >= 3` считает «других» без вызывающего) |
| 3 | `RadioTowerHordeService.GetAliveCount` — фильтр наблюдателя | `5beb2ee` (RadioTowerMinigameController игнор наблюдателя) |
| 4 | `RadioTowerMinigameService.PlayerRemoving` — ложное поражение | `5beb2ee` (отложенный `finishRound` перепроверяет) |
| 5 | Tier2 требует 2 операторов; нет стана угря в Cooling | `5beb2ee` (Tier2 при 1 операторе + ≥3 участниках + `_seatedHelpers`/`IsDowned`) |
| 6 | `BoilerStalker` бьёт через стены | `5beb2ee` (`CombatGeometry.Clear` + `IsImmune`) |
| 7 | `TriggerTrap`/`FireFakeGift` без гейта | `8f304f4` (не наблюдатель / член команды / `#team>0` / фаза Finale в live; Studio-вызовы сохранены) |
| 8 | Пустой `_participants` → вечный бой | `8f304f4` (Abort/prune) |
| 9 | Респавн в бою вне арены считается живым | `8f304f4` (возврат на арену; `isParticipantAlive` требует арену) |
| 10 | Окно фазы 3 от `#getTeamPlayers` | `8f304f4` (от живых: 3→2 с/3 узла, 2→5.5 с/2 узла, 1→3.25 с/1 узел, `Phase3AliveMarginSeconds=1.0`) |
| 11 | Склад: 9 циклов, короткое окно кода | `47339dc` (`ClampsRequired` 3→2, `CodeVisibleSeconds` 10→15) |
| 12 | Дом: 5 окон + тепло, выход не пересчитывал | `47339dc` (`WindowsByPlayerCount[3]` 5→4, `ExtraHeatDecayPerPlayer` 0.18→0.10, `syncActiveWindowsToPlayerCount` при `PlayerRemoving`) |
| 13 | Архив: `MonsterHuntSpeed` 17.2 > Walk 16 | `47339dc` (17.2→15.8) |
| 15 | Стержень охлаждения при выходе носителя | `5beb2ee` |
| 16 | `CompleteRepair` без проверки дистанции | `5beb2ee` (≤26 + сброс) |
| 17 | Петарда не глушит монстра Реактора | `5beb2ee` (`StunActiveMonster` экспорт + петарда) |
| — | Host-роль игрокам; `observerId` при 2 админах; `buildSnapshot` с наблюдателем; вспышка; табло Sit/LeaveConsole; вайп `ReviveService` vs `Boss66Active`; Abort не ревайвит downed; `canOpenGift` админ-байпас; `bindPlayerRole`/`autoAssignRoles` для `IsSpectatorHost` | `5beb2ee`, `8f304f4` |

**Открыто (требует проверки):**
- `roles` 4p: `FAIL prompt Friend1` (первая попытка не-владельца Liza: Hold не вернул «held»; `PASS Player3 access Friend1`; не observer mode; вероятно `prompt.Enabled=false`/тайминг или ожидание харнесса) — не перепроверено, QA-скрипты удалены после серии.
- Пункты 2, 14, 18 (админ `CreatorId`, `_deadPlayers`/`ArchiveDead`, скорости погони 17.2–18.5) и P2/P3 ниже — живой Play 3+1 не проводился.
- Живой Play изменённых механик: Boss66 фазы/окно, CoolingShock втроём, петарда по Реактору, ремонт с отходом.

## Исходные находки аудита

### P1

| # | Файл/область | Находка |
|---|---|---|
| 1 | `PultService.SYS_START` | Старт не требует ≥1 не-наблюдателя — админ один может запустить этап |
| 2 | `IsAdminPlayer` | Включает `CreatorId` — риск, если создатель один из друзей |
| 3 | `RadioTowerHordeService.GetAliveCount` | Проверить фильтр наблюдателя в подсчёте живых |
| 4 | `RadioTowerMinigameService` | `PlayerRemoving` — ложное поражение через 3 с без перепроверки |
| 5 | Tier2 | Требует 2 операторов: при 2 полевых + 1 операторе недоступен; в Cooling нет стана угря кроме сонара |
| 6 | `BoilerStalker` | Бьёт через стены (нет `CombatGeometry.Clear` в `KillRange 6.8`) |
| 7 | `Boss66Service` | `TriggerTrap` / `FireFakeGift` без гейта фазы/наблюдателя/члена команды |
| 8 | Boss66 | Пустой `_participants` → вечный бой |
| 9 | Boss66 | Респавн участника в бою вне арены считается живым |
| 10 | Boss66 фаза 3 | Окно считается от `#getTeamPlayers` (подключённых), не живых: 2 живых не успевают 3 узла за 2 с; при выходе — 14 с |
| 11 | Warehouse | 9 циклов код→зажим (10 с код, только Координатору) |
| 12 | Cabin | 5 окон × 6 досок + тепло 1.36/с на троих; выход не пересчитывает |
| 13 | Archive | `MonsterHuntSpeed` 17.2 > `Walk` 16 |
| 14 | Archive | `_deadPlayers` / `ArchiveDead` никогда не выставляются (смерть мягкая: downed → авто-подъём 25 с) |
| 15 | Reactor Cooling | Стержень при выходе носителя не возвращается |
| 16 | `CompleteRepair` | Без проверки дистанции (Cooling/Switchgear) |
| 17 | `ItemService` | Петарда не глушит монстра Реактора |
| 18 | Погоня | Скорости 17.2–18.5 > `Walk` 16 |

## P2 / P3

- Claw: телеграф 0.85 с / радиус 9.5.
- Wipe: `ReviveService` vs `Boss66Active`.
- Фаза 3: интервал 4.5/4.6 с против 4.0/4.36 с атаки.
- `FinaleService:968` — цикл по всем.
- `SYS_START #Players>=4` считает админа в Studio 3+1.
- `autoAssignRoles` может выдать Host игроку.
- Два админа перезаписывают `observerId`.
- `buildSnapshot playersInfo` показывает наблюдателя `Alive=true Role=Host`.
- `G_TOKENS`/`G_PANIC`/MonsterService waypoints/ZoneService/Economy/Inventory — циклы по всем.
- `RadioTowerMinigameService` cleanup/state — всем.
- `handleHelperAbility` без проверки «сидит за пультом» / `Downed`.
- Табло аварий не обновляется при смене `helperCount`.
- Повторная вспышка оставляет свет задранным.
- `immune FinisherImpact`.
- Archive: выход раньше кода = поражение.
- Cabin радио ×0.2 без HUD.
- Boss `Abort` не ревайвит downed.
- Окно Claw.
- `FinaleService IsAdminPlayer` может открыть чужую коробку (P3).
- `PultService autoAssignRoles` в финале только при `observerId`.
- Boss66 интервал атак.

## Рекомендация

Закрывать P1 по порядку; после каждой правки — статус в `status.md` и прогон по `test-matrix.md`.
