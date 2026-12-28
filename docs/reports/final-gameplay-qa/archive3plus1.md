# Отчёт QA: Архив №66 в составе 3+1 (`archive3plus1`)

**Дата:** 2026-12-28 · **Инструмент:** `StudioTestService:ExecuteMultiplayerTestAsync(4)` (`mode="archive3plus1"`), длительность `1м 01с`, итоговый статус: **DONE (0 FAIL)**.
**Состав:** 3 активных клиента (Alisa, Liza, Max) + 1 Host-наблюдатель (`IsSpectatorHost = true`).

## Результаты проверок

| Блок | Что проверено | Результат | Детали |
|---|---|---|---|
| **Администратор (Host)** | `IsSpectatorHost = true`, не телепортирован (`InArchiveMinigame ~= true`), 0 дрейфа в хабе | **PASS** | Host остался в лобби на протяжении всего раунда |
| **Монстр `Archivist66`** | Фактический экземпляр `Workspace.ArchiveMonsterActive` | **PASS** | `OK state=Patrol meshes=1 bones=33`, `MonsterHuntSpeed = 15.8` подтверждён в рантайме |
| **Приседание** | `ArchiveAction { Kind = "ToggleCrouch" }` | **PASS** | `IsCrouching` корректно включается и выключается |
| **Шкафы (одновременно)** | 2 игрока одновременно в разных шкафах (`10` шкафов на карте) и выход (`ExitLocker`) | **PASS** | Оба игрока скрылись (`IsHiding=true`) и вышли чисто |
| **Телефон-приманка** | `ArchiveDecoyPhonePrompt` + реакция Архивариуса | **PASS** | `Archivist66` перешёл в `Hunt` на звонок |
| **Обморожение и спасение** | `DownPlayer(max)` + `RevivePrompt` от партнёра | **PASS** | Снятие `IsDowned` подтверждено (первый прогон также подтвердил, что при перекрытой линии обзора ревайв блокируется и упавший не может собирать улики) |
| **Сбор 4 частей кода** | Распределённый сбор `ArchiveCluePrompt_1..4` тремя игроками | **PASS** | `FoundCount = 4/4` |
| **Выход и код Радиовышки** | `ArchiveExitDoorPrompt` → `ArchiveCompleted = true` → `SubmitRadioCode` у `Start_RadioTower` | **PASS** | Сгенерирован 4-значный код (`3405`), `RadioTowerUnlocked = true` |
| **Возврат в лобби** | Свободное управление всех 3 клиентов (`WalkSpeed=16`, `Anchored=false`, `CameraType=Custom`) | **PASS** | Все 3 игрока очищены, Host остался наблюдателем |

**Итог по Архиву 3+1:** **PASS** (0 игровых багов P0/P1).
