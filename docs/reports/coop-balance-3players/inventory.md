# Coop Balance 3+1 — Инвентарь «уже в порядке» (STATIC PASS)

Все пункты ниже — результат **аудита кода** (STATIC), без запуска. Состав: Алиса, Лиза, Макс + Host-наблюдатель.

## Босс

- HP и фазы **не масштабируются** на 4: `100 → 66 → 33 → 0`, `HpDamage = 34` (один overload на фазу, 3 фазы).
- Атаки босса только по участникам; наблюдатель не цель и не переносится:
  `getTeamPlayers`, `startTeamFall`, `teleportTeamToFakeGift`, `ResetAllToHub`, `TrueFinale`.
- Победа **не ждёт 4-го подарка**: `countOpenedGifts >= #_activeRoles = 3`.
- Роли `Alisa/Liza/Max/Host` дают 3 персональных подарка; Host не обязателен.
- Повторный `TriggerTrap` заблокирован.
- `Abort` чистит состояние боя.
- Финал: `Reboot2027 → Happy2027 → callback` через 6 с.

## Реактор

- 4 одновременных места не требуется:
  - Cooling — 4 стержня по 1 в руках = 2 рейса/игрока;
  - Switchgear — 3 узла;
  - Boiler — 4 задачи последовательно.
- Эвакуация ждёт только полевых участников.
- Лежачие/иммунные/в укрытиях/safe-зонах исключены из целей.
- Смена оператора сохраняет прогресс.

## Склад

- 3 участника закрывают все роли: Runner + Dispatcher + Coordinator.
- 12 шкафов; при 2 игроках ворота открыты.

## Дом

- 4 дровника; 6 окон в арене.

## Архив

- 10 шкафов на 3 игроков; 4 шифра.

## Наблюдатель (Host) — закрытые утечки

- `PultService`: `IsSpectatorHost` исключён из автораздачи ролей, команд, телепортов, наград.
- `FinaleService`: `getActivePlayers` + `canOpenGift` — подарки без наблюдателя.
- `Boss66Service.getTeamPlayers`: наблюдатель не попадает в состав.
- `RadioTowerMinigameService.StartRound`: без fallback на всех.
- `ReviveService`: `inCurrentTeam` — не поднимает и не считает наблюдателя.
- Цели монстров: MonsterService / CabinMonsterService / ArchiveMonsterService.
- `RadioTowerHorde`, `FuseBox`, `ItemService`, Warehouse participants.
- `PultController`: «ВЕДУЩИЙ · ТОЛЬКО НАБЛЮДЕНИЕ».
- `ArenaCamera`, `Lighting`.
- `ElevatorService`, `GameStateService`.

## Примечание

STATIC PASS = логика кода соответствует составу 3+1 по чтению исходников.
Поведением в рантайме это **не подтверждено** — см. `test-matrix.md` и `status.md`.
