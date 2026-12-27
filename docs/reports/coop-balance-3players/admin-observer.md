# Coop Balance 3+1 — Админ-наблюдатель (Host)

**Дата:** 27.12.2026 · Ветка `codex/station66-playtest`, HEAD `9810b49` + незакоммиченный diff
**Правило:** `PultConfig.IsObserverOnly = admin && not Studio`.
В Studio админ остаётся играющим host (для соло/кооп-тестов); вне Studio админ только наблюдает.
**Метод проверки:** STATIC (код) — Live-режим вне Studio **NOT TESTED**.

## Что админ-наблюдатель МОЖЕТ

- Видеть пульт с подписью «ВЕДУЩИЙ · ТОЛЬКО НАБЛЮДЕНИЕ» (`PultController`).
- Наблюдать за этапами, камеры (`ArenaCamera`), паузу.
- Запускать этапы (`SYS_START`) — но см. риск ниже.
- Видеть аудит/статистику.

## Что админ-наблюдатель НЕ ДОЛЖЕН

- Получать роль, предметы, цели монстров, урон, попадание в подсчёты.
- Участвовать в подсчёте побед/подарков/подключённых.
- Открывать финальные подарки и влиять на финал.

## Что закрыто (STATIC PASS)

- `PultService.IsSpectatorHost` — исключён из автораздачи ролей, команд, телепортов, наград.
- `FinaleService.getActivePlayers` + `canOpenGift` — подарки без наблюдателя.
- `Boss66Service.getTeamPlayers` — наблюдатель не в составе.
- `RadioTowerMinigameService.StartRound` — без fallback на всех.
- `ReviveService.inCurrentTeam` — не поднимает наблюдателя.
- Цели монстров: MonsterService / CabinMonsterService / ArchiveMonsterService.
- `RadioTowerHorde`, `FuseBox`, `ItemService`, Warehouse participants, `ElevatorService`, `GameStateService`, `Lighting`.

## Риски (STATIC, в работе)

- `IsAdminPlayer` включает `CreatorId`: если создатель — один из друзей, он случайно станет
  наблюдателем → не получит роль/подарок.
- `SYS_START` не требует ≥1 не-наблюдателя: админ один запускает этап.
- `autoAssignRoles` может выдать роль Host игроку.
- Два админа перезаписывают `observerId`.
- `buildSnapshot playersInfo` показывает наблюдателя `Alive=true Role=Host`.
- `FinaleService IsAdminPlayer` может открыть чужую коробку (P3).
- `PultService autoAssignRoles` в финале срабатывает только при заданном `observerId`.

## NOT TESTED

- Live-режим вне Studio (поведение `IsObserverOnly`).
- Сценарии G (админ вышел/вернулся/подключился) и H (админ один) из `test-matrix.md`.
- Совпадение создателя с одним из игроков.
