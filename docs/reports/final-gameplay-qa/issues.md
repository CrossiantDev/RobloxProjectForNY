# Реестр подтверждённых ошибок и находок (`final-gameplay-qa`)

**Дата:** 2026-12-28 · **База:** `codex/station66-playtest` (`7785236`)

## P0 / P1 (игровые блокеры и серьёзные дефекты)
- **Игровых блокеров P0 в 4 этапах и Боссе №66 не выявлено:** все 4 миниигры (`warehouse3plus1`, `cabin3plus1`, `archive3plus1`, `reactor3plus1`) и `boss3plus1` пройдены в 4-клиентном составе `3+1` с `0` Luau-ошибок в консоли сервера и клиентов.
- **[P1 — на доразбор] Задержка Фазы 1 Босса №66 в `fullrun3plus1` после `G_FINALE_NOW` и в `boss3plus1_leave` после выхода 1 игрока:**
  - В изолированном `boss3plus1` Фаза 1 проходится за `9.1 с` (весь бой `92.3 с`, **DONE**).
  - В `fullrun3plus1` (после `G_FINALE_NOW` → `FinaleActive=true` → `FireFakeGift`) и в `boss3plus1_leave` (после `leave(max)`) `Boss66Phase` оставался на `1` до `TIMEOUT` при `0` Luau-ошибок. Требуется диагностика логов `bWalkHold` / `ActionDenied` на этих двух путях.

## P2 / P3 (зафиксированы без правок в этом проходе)
- **[P2] `Boss66Service.luau:2013` (`Players.PlayerRemoving`):** при выходе игрока посреди боя `_participants` обновляется, но клиентам не отправляется немедленный `sendState()` с новым `NodesRequired` (счётчик обновится только на следующем событии).
- **[P2] `WarehouseMinigameService.luau:2352` (`ToggleGate`):** при нажатии на шлюз в кулдауне `GateToggleCooldownSeconds` сервер молча игнорирует запрос без визуальной/звуковой обратной связи на кнопке.
- **[P2] Скрытые уведомления и 25 неподключённых подсказок `RadioTower_*`:** детализированы в [missing-cues.md](file:///c:/ROBLOXPROJECT/docs/reports/dialogue-readiness/missing-cues.md) и [playtest-observations.md](file:///c:/ROBLOXPROJECT/docs/reports/dialogue-readiness/playtest-observations.md) для этапа озвучки.

## Исправления тестового харнесса (`tools/playtest/StationTeamQA.*`)
1. Добавлены целевые 3+1 режимы: `warehouse3plus1`, `cabin3plus1`, `archive3plus1`, `reactor3plus1`, `boss3plus1_leave`, `fullrun3plus1`.
2. Исправлен баг `Hold` в `StationTeamQA.client.luau`: при `Attachment`-родителе промпта (`ArchiveExitDoorPrompt`) использовался локальный `.Position` вместо `.WorldPosition`, а также сохранялся `old = Scriptable` при совпадении с `FinisherCamera` (из-за чего `Player3` оставался с `Scriptable` после Дома).
3. Исправлены 3 неточности `boss3plus1`: разделены `fromFakeGift` и `fightOnly`, счётчик `revives` проверяет фактическое снятие `IsDowned`, добавлен непрерывный фоновый контроль `Host` (`IsSpectatorHost`, `Health > 0`, `not IsDowned`) на весь бой.
4. `position()` в `StationTeamQA.server.luau` сделана устойчивой к респавну персонажа (`WaitForChild("HumanoidRootPart", 6)`).
