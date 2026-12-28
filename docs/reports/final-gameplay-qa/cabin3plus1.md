# Отчёт QA: Дом №66 в составе 3+1 (`cabin3plus1`)

**Дата:** 2026-12-28 · **Инструмент:** `StudioTestService:ExecuteMultiplayerTestAsync(4)` (`mode="cabin3plus1"`), длительность `1м 17с`, итоговый статус: **DONE (0 FAIL)**.
**Состав:** 3 активных клиента (Alisa, Liza, Max) + 1 Host-наблюдатель (`IsSpectatorHost = true`).

## Результаты проверок

| Блок | Что проверено | Результат | Детали |
|---|---|---|---|
| **Администратор (Host)** | `IsSpectatorHost = true`, не телепортирован (`InCabinMinigame ~= true`), 0 дрейфа в хабе | **PASS** | Host остался в лобби на протяжении всего раунда |
| **Активные окна (3 игрока)** | `WindowsByPlayerCount[3] = 4` | **PASS** | `prompts=4, shutters=2, snap=table:4` |
| **Монстр `Linekeeper66`** | Фактический экземпляр `Workspace.CabinMonsterActive` | **PASS** | `OK state=Patrol meshes=1 bones=31` |
| **Дрова и печь** | Домашняя поленница, сухие дрова с чердака, дрова во дворе, топка печи | **PASS** | `CarryingWood = true`, оба типа дров приняты печью |
| **Ремонт окна** | Заколачивание активного окна | **PASS** | `CabinRepairPrompt_*` сработал штатно |
| **Кот (`CabinCatHazard`)** | Взятие корма на 2-м этаже и кормление на 1-м | **PASS** | `TakeCatFoodPrompt` + `FeedCatPrompt` PASS |
| **Радио (2-й этаж)** | Сбой радио и починка в раунде | **PASS** | Сбой произошёл и починен на `14.3 с` |
| **Обморожение и спасение** | `DownPlayer(liza)` + `RevivePrompt` от партнёра | **PASS** | Снятие `IsDowned` подтверждено |
| **Выход игрока посреди раунда** | Проверка `PlayerRemoving` | **STATIC / NOT TRIGGERED** | Раунд успешно завершился до таймера `42 с` на отключение; логика `syncActiveWindowsToPlayerCount` подтверждена статически |
| **Завершение и возврат** | `CompletedStage_2 = true`, выход из `InCabinMinigame`, свободное управление в лобби | **PASS** | `OK ws=16.0 anch=false cam=Custom down=false` |

**Итог по Дому 3+1:** **PASS** (0 игровых багов P0/P1).
