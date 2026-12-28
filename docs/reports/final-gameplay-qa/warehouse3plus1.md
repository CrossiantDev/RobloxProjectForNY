# Отчёт QA: Склад №66 в составе 3+1 (`warehouse3plus1`)

**Дата:** 2026-12-28 · **Инструмент:** `StudioTestService:ExecuteMultiplayerTestAsync(4)` (`mode="warehouse3plus1"`), длительность `2м 43с`.
**Состав:** 3 активных клиента (Runner + Dispatcher + Coordinator) + 1 Host-наблюдатель (`IsSpectatorHost = true`).

## Результаты проверок

| Блок | Что проверено | Результат | Детали |
|---|---|---|---|
| **Администратор (Host)** | `IsSpectatorHost = true`, нет роли, 0 дрейфа в хабе на старте и в финале | **PASS** | Host остался в лобби на протяжении всего раунда |
| **Кабинет Диспетчера** | `WarehouseOffice_Dispatcher`, `Desk`, `Receiver1..3` / `Screen1..3`, `WarehouseMonitor1..3` (3/3 adorned), `CameraType = Scriptable`, `Y = 70.2` (не старая `DispatcherRoom`) | **PASS** | `OK model=true other=false desk=true scr=3 mons=3/3 cam=Scriptable y=70.2` |
| **Шлюзы В1–В4** | Закрытие/открытие всех 4 шлюзов | **PASS (уточнено)** | Закрытие 4/4 PASS; повторное нажатие через `0.22 с` отбито штатным `GateToggleCooldownSeconds` (тайминг в тесте поправлен) |
| **Все 8 камер (`SecurityCam_1..8`)** | Последовательный прогон 1→8, ненулевая геометрия в `CameraWorld`, уникальные позиции `FeedCamera` | **PASS** | 8/8 камер отрендерили `parts=178`, 8/8 уникальных координат (`-167.7..48.1`), без чёрных экранов и зависших кадров |
| **Фикс `7785236` (`DescendantRemoving`)** | Добавление и удаление `BasePart` в `Workspace.Map.Warehouse` во время работы камеры | **PASS** | Камера пересобрала `CameraWorld` (`parts=178`), 0 ошибок |
| **Кабинет Координатора** | `WarehouseOffice_Coordinator`, `Desk`, `Receiver1..3` / `Screen1..3`, `WarehouseMonitor1..3` (3/3 adorned), `CameraType = Scriptable`, `Y = 70.2` | **PASS** | `OK model=true other=false desk=true scr=3 mons=3/3 cam=Scriptable y=70.2` |
| **Расшифровка и сирены** | Все 3 режима (`Signal`, `Sequence`, `Relays`), сирены 1–3, срок кода 15 с и отказ просроченного | **PASS** | Все 3 режима пройдены, просроченный код через 15.6 с отклонён (`CrateCode="???"`) |
| **Бегун и скин монстра** | Свободное управление (`WalkSpeed=16`, `Anchored=false`, `CameraType=Custom`), 2 зажима (`ClampsRequired=2`), 3 доставки, клиентский скин `ListenerVisual` | **PASS** | `lv=true attr=true hidden=true` — подтверждён живой скин `ListenerJoints` поверх скрытого `StationWatcher` |
| **Ротация ролей (×2)** | Уничтожение старых кабинетов и мониторов, возврат управления новому Бегуну, создание новых кабинетов без дублей `SurfaceGui` | **PASS** | Обе ротации после доставки #1 и #2 прошли чисто (`mons=0` у Бегуна, `mons=3/3` у новых операторов) |
| **Завершение и возврат в лобби** | `ActiveRound = nil`, `CompletedStage_1 = true`, очистка всех 3 клиентов (`OfficeCheck=OK`, `ControlsCheck=OK`) | **PASS** | Все 3 игрока в лобби с чистым управлением, Host остался наблюдателем |

**Итог по Складу 3+1:** **PASS** (0 игровых багов P0/P1).
