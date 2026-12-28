# Отчёт QA: Реакторный блок №66 в составе 3+1 (`reactor3plus1`)

**Дата:** 2026-12-28 · **Инструмент:** `StudioTestService:ExecuteMultiplayerTestAsync(4)` (`mode="reactor3plus1"`), длительность `1м 32с`.
**Состав:** 1 диспетчер в Хабе (Alisa) + 2 полевых игрока (Liza, Max) + 1 Host-наблюдатель (`IsSpectatorHost = true`).

## Результаты проверок

| Блок | Что проверено | Результат | Детали |
|---|---|---|---|
| **Администратор (Host)** | `IsSpectatorHost = true`, не телепортирован, 0 дрейфа в хабе | **PASS** | Host остался в лобби на протяжении всего раунда |
| **Центральный хаб и пульт** | Посадка за пульт (`SitConsole`), выход (`LeaveConsole`), смена оператора (`f1 → disp`) | **PASS** | Смена оператора работает без блокировки |
| **Зона 1 (`Zone2_Boiler`)** | Посадка 2 полевых в лифт, `BoilerHorn` (Tier 1), `BoilerBeaconBoost` (Tier 2 при 1 операторе + 3 участниках), отказ ремонта на дистанции >26 studs, выполнение `BoilerTask_1..4`, автоэвакуация | **PASS** | `PASS r31 repair >26 studs rejected`; все 4 задачи закрыты и команда эвакуирована в Хаб. Серверный `ReactorMonster_Zone2_Boiler` (`BoilerStalker66`) не успел застримиться на клиент `f1` через 0.6 с из-за `StreamingEnabled` (не игровой баг) |
| **Зона 2 (`Zone1_Cooling`)** | Посадка 2 полевых, `CoolingSonar` (Tier 1, `ReactorCoolingSonarUntil > 0`), `CoolingShock` (Tier 2), сбор и установка 4 стержней (`TakeCoolingFuse_1..4` → `InsertCoolingFuse_1..4` + `CompleteRepair`), автоэвакуация | **PASS** | Все 4 стержня установлены, зона завершена и эвакуирована в Хаб |
| **Зона 3 (`Zone3_Switchgear`)** | Посадка 2 полевых, `Beacon66` (`OK meshes=4 bones=45`), `SwitchgearFlash` + `SwitchgearPhaseAssist`, чтение `TargetPanelNumber=6` диспетчером из Хаба, обморожение и спасение в зоне, предохранитель ПН-2 + целевой щиток + турбина и автомат | **PASS** | Все 3 задачи закрыты, партнёр спасён, `CompletedStage_3 = true` |
| **Возврат в лобби** | Свободное управление всех 3 клиентов (`WalkSpeed=16`, `Anchored=false`, `CameraType=Custom`) | **PASS** | `ActiveRound = nil`, `InRadioTowerMinigame ~= true`, Host остался наблюдателем |
| **Защита сцены** | Сохранность 6 `PackageLink` в `RadioTowerArena` | **PASS** | 6/6 нетронуты |

**Итог по Реактору 3+1:** **PASS** (0 игровых багов P0/P1; прохождение составом 1 диспетчер + 2 полевых подтверждено).
