---
name: coop-minigames-trove
description: >-
  Правила разработки кооперативных миниигр, интеграции с ZonePlus, NoiseService,
  очистки ресурсов через Trove и защиты от софтлоков при обморожении или выходе игроков.
---

# Кооп-миниигры, зоны и Trove (The Station #66)

## 1. Единый контракт миниигры
Каждая миниигра в `src/server/Minigames/` реализует единый интерфейс для `MinigameManager`:
- `Id: MinigameId` (`"Sorting" | "FuseBox" | "Boiler" | "RadioTower"`)
- `CanStart(actId: ActId, players: { Player }): (boolean, string?)`
- `Start(roundTrove: Trove, participants: { Player }, onComplete: (success: boolean, reward: number) -> ())`
- `OnClientAction(player: Player, payload: { [string]: any })`
- `Abort()`

Правила работы с `roundTrove`:
1. Все временные объекты миниигры спавнятся внутри `Workspace.ActiveMinigameProps` и добавляются в `roundTrove:Add(instance)`.
2. Все подключения (`ProximityPrompt.Triggered`, `RunService.Heartbeat`, события `ZonePlus`) привязываются через `roundTrove:Connect(...)`.
3. Все фоновые циклы и таймеры миниигры создаются через `roundTrove:Add(task.spawn(...))` или завершаются функцией очистки, добавленной в `roundTrove`.
4. По завершении, провале или прерывании раунда `MinigameManager` вызывает `roundTrove:Clean()` — никаких остаточных коробок, висячих подписок и утечек памяти на телефонах.

## 2. Интеграция с `ZonePlus`
- Все комнатные зоны лежат в `Workspace.Zones` (прозрачные `BasePart` с `Anchored = true`, `CanCollide = false`, `CanTouch = true`, `Transparency = 1`).
- `ZoneService` оборачивает `ReplicatedStorage.Packages.ZonePlus` и отвечает за:
  - вход/выход игрока в крыло (смена музыки и тумана через `AmbienceController`);
  - сбор команды в ключевой зоне перехода между актами;
  - привязку `ProximityPrompt` или триггеров старта миниигры к активному крылу.
- При работе с `ZonePlus` используй безопасные проверки персонажа и `Humanoid`, чтобы не падать при перереспавне.

## 3. Связь с `NoiseService` и монстром
- Любой провал или ошибка в миниигре (неверный жёлоб посылки, промах на щитке, срыв таймера) добавляет очки шума в `NoiseService.AddNoise(amount, originPosition)`.
- По достижении `GameConfig.NOISE_ALERT_THRESHOLD` (или при грубой ошибке) `NoiseService` передаёт координаты шума в `MonsterService.Investigate(originPosition)`.

## 4. Анти-софтлок в кооперативе
Обязательно проверяй три сценария для каждой миниигры:
- **Выход игрока (`Players.PlayerRemoving`):** если участник вышел посреди миниигры, он исключается из списка требуемых игроков; миниигра не зависает в ожидании его действия. Если не осталось никого — раунд отменяется с очисткой `roundTrove`.
- **Обморожение (`ReviveService`):** упавший в обморожение игрок блокируется в миниигре, но оставшиеся друзья могут доиграть раунд или поднять его за 3 секунды.
- **Падение всей команды:** если обморожены все живые игроки на сервере, текущий акт мягко откатывается к хабу (`Hub_Lobby`), купленные предметы остаются, активная миниигра сбрасывается через `roundTrove:Clean()`.
