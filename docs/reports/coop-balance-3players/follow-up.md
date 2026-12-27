# Coop Balance 3+1 — Follow-up (этап 1, подготовка измерений)

**Дата:** 27.12.2026 · **Ветка:** `codex/station66-playtest` · **HEAD:** `ce68434`
**Статус:** только STATIC-подготовка; PLAY не выполнялся (им занимается tester). Studio не изменялась.

## Что изменено (QA-харнесс, только диагностика)

- `tools/playtest/StationTeamQA.client.luau`: в `Hold` добавлен отдельный ответ `"orphan"` при `data.Parent == nil` (раньше падало в `pcall` как `"error ..."`). Ожидание `"held"` не изменено.
- `tools/playtest/StationTeamQA.server.luau`: `finaleRoles` сохраняет фактический ответ `rpc(player, "Hold", prompt)` в `holdResult`, при отличии от `"held"` пишет `diag <key> enabled=... parent=... boxParent=... char=...`; проверка осталась `holdResult == "held"` (не ослаблена).
- Игровой контракт и `src/` не менялись.

## STATIC-факты (подтверждено чтением кода/конфига)

- Склад: `MinigameConfig.Warehouse.ClampsRequired = 2`, `CodeVisibleSeconds = 15`.
- Дом: `MinigameConfig.Cabin.WindowsByPlayerCount[3] = 4`, `ExtraHeatDecayPerPlayer = 0.10`.
- Архив: `MinigameConfig.Archive.MonsterHuntSpeed = 15.8`.
- Реактор: `CoolingShock` (tier 2) доступен при `helperCount >= 2` или `helperCount >= 1 and #_participants >= 3`; через 2.5 с стан Угря 8 с; игроки в воде вне `airPocket` получают `WalkSpeed = 8` на `ShockSlowSeconds = 2.5`; `CompleteRepair` проверяет дистанцию ≤26 (`isRepairInRange`) и сбрасывает `_playerRepairing` при отходе/лежачем состоянии.
- Финал: `FinaleService.canOpenGift` запрещает наблюдателю и чужим владельцам; админ-байпас только для неназначенной и ещё не открытой коробки.
- Studio Edit `101400960448860` (id `e2ed3697-4337-4db1-90a6-b4117807c790`): режим Edit, `Workspace.StreamingEnabled = true`; длины ключевых модулей Studio Edit совпали с диском. Rojo serve запущен (PID 32692, `default.project.json`, порт 34872), но новые файлы QA в Studio не доставлялись (`QAserver=false`, `QAclient=false` до ручного подключения плагина).

## Ограничения и открытые вопросы

- Первопричина `roles` 4p `FAIL prompt Friend1` **не доказана**. Рабочая гипотеза (STATIC): при `StreamingEnabled=true` первая попытка `Hold` по только что созданной динамической коробке может вернуть `"not streamed"` из-за задержки репликации на клиенте; диагностика в харнессе покажет фактический ответ при следующем Play.
- Контракт для проверки в Play: не-владелец получает `Hold == "held"`, но модалка закрыта и метка без `✓` (тост); владельцы Friend1/Friend2/Friend3 открывают каждый свою коробку; Host-коробка доступна только Host (в Studio-режиме играющего host).
- PLAY-проверки склада (2/15, повтор), дома (4 окна/тепло/выход Linekeeper), Архива (15.8, прямая/круг/проходы/укрытие/смена целей/возрождение), Реактора (CoolingShock, петарда/стан/LOS, ремонт, стержень, пульт, эвакуация, смерть/рестарт) — NOT RUN.
- Временные копии QA в `src/server/StationTeamQA.server.luau` и `src/client/StationTeamQA.client.luau` и любые Play-следы — на стороне tester; перед коммитом/сохранением сцены убедиться, что их нет.
- Проверки этого этапа: `stylua --check` (2 файла) PASS, `selene` (2 файла) 0/0/0 PASS, `git diff --check` PASS.
