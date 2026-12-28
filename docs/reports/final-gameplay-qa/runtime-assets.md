# Актуальные runtime-модели и рабочие места (The Station #66)

**Дата:** 2026-12-28 · **База:** `codex/station66-playtest` (`7785236`), Studio Edit `placeId=101400960448860`.
**Метод:** анализ исходников `src/server/` + `src/client/`, инвентаризация `ServerStorage` / `ReplicatedStorage` / `Workspace` в Edit, подтверждение в 4-клиентном Play (`warehouse3plus1`).

---

## 1. Рабочие места Склада №66

| Объект | Кто создаёт | Где в Play | Роль / назначение | Статус |
|---|---|---|---|---|
| `Workspace.WarehouseOffice_Dispatcher` | `WarehouseOffice.Start("Dispatcher")` → `WarehouseOfficeSet.Build` + `WarehouseMonitors.Build` | Над складом (`Y ≈ 70.2`), `CameraType = Scriptable` | **Настоящий игровой кабинет Диспетчера**: стол, 3 физических монитора (`Receiver1..3` / `Screen1..3`), `WarehouseMonitor1..3` (`ШЛЮЗЫ`, `СХЕМА СКЛАДА`, `КАМЕРЫ` с `ViewportFrame` / 8 камер) | **ACTIVE (PASS в `warehouse3plus1`)** |
| `Workspace.WarehouseOffice_Coordinator` | `WarehouseOffice.Start("Coordinator")` → `WarehouseOfficeSet.Build` + `WarehouseMonitors.Build` | Над складом (`Y ≈ 70.2`), `CameraType = Scriptable` | **Настоящий игровой кабинет Координатора**: стол, 3 физических монитора (`Receiver1..3` / `Screen1..3`), `WarehouseMonitor1..3` (`КАРТА СКЛАДА`, `ПЕРЕХВАТ КОДА`, `КОД И СИРЕНЫ`) | **ACTIVE (PASS в `warehouse3plus1`)** |
| `Workspace.Map.Warehouse.DispatcherRoom` | Статическая карта | `Y ≈ 10` (`-256, 10, -319`) | Комната-парковка аватара на сервере; оператор в раунде её не видит | **DECORATION / SERVER PARK** |
| `Workspace.Map.Warehouse.CoordinatorRoom` | Статическая карта | `Y ≈ 10` (`124, 10, -1010`) | Комната-парковка аватара на сервере; оператор в раунде её не видит | **DECORATION / SERVER PARK** |

---

## 2. Карта реально используемых монстров

| Игровое имя | Локация | Модуль создания | Исходная модель (Template) | Активный путь в Play | MeshId / кости | Контроллер анимаций | Подтверждение |
|---|---|---|---|---|---|---|---|
| **Дежурный / Listener** (`StationWatcher` + `ListenerVisual`) | Склад №66 (Этап 1) | Сервер: `MonsterService.luau:1369`; Клиентский скин: `Listener.luau:102` (через `ArenaArt.luau:70`); Брич кабинета: `WarehouseOfficeBreach.luau:28` | Серверный риг навигации/боя: `ServerStorage.Assets.MonsterRig.StationWatcher` (20 костей, `rbxassetid://83625380698673`). **Видимый скин игрока:** `ReplicatedStorage.ListenerJoints` (16 мешей, 0 костей, процедурный); брич fallback: `ReplicatedStorage.U66Listener` (6 мешей) | Сервер: `Workspace.StationWatcher` (`BodyMesh.LocalTransparencyModifier = 1`, `ListenerVisualActive = true`). Визуал клиента: `Workspace.ListenerVisual` | `StationWatcher`: `83625380698673` (скрыт на клиенте); `ListenerVisual`: 16 шарнирных мешей `ListenerJoints` (`107535149991036`, `95409967141591`, `111633521183727` и др.) | Процедурный `Listener.luau` + `ListenerMotion.luau` + `ListenerGrab.luau` (подавляет `MonsterAnimatorController` при `ListenerVisualActive = true`) | **PASS (подтверждено в `warehouse3plus1`: `lv=true attr=true hidden=true`)** |
| **Обходчик** (`Linekeeper66`) | Дом №66 (Этап 2) | `CabinMonsterService.luau:1615` | `ServerStorage.Assets.MonsterRig.Linekeeper66` | `Workspace.CabinMonsterActive` | `rbxassetid://116650971066941`, **31 кость** | `Linekeeper66Animations` → `MonsterAnimatorController.luau` + `CabinArchiveMotion.luau`; захват `CabinArchiveGrab.Linekeeper` | **STATIC** (проверяется в `cabin3plus1`) |
| **Архивариус** (`Archivist66`) | Архив №66 (Этап 3) | `ArchiveMonsterService.luau:1285` | `ServerStorage.Assets.MonsterRig.Archivist66` | `Workspace.ArchiveMonsterActive` | `rbxassetid://75722773576850`, **33 кости** | `Archivist66Animations` → `MonsterAnimatorController.luau` + `CabinArchiveMotion.luau`; захват `CabinArchiveGrab.Archivist` | **STATIC** (проверяется в `archive3plus1`) |
| **Кочегар** (`BoilerStalker66`) | Реактор №66 — `Zone2_Boiler` | `RadioTowerMinigameService.luau:975` | `ServerStorage.Assets.MonsterRig.BoilerStalker66` | `Workspace.ReactorMonster_Zone2_Boiler` | `rbxassetid://94919089375884`, **27 костей** | `BoilerStalker66Animations` → `MonsterAnimatorController.luau` (`rebase = true`) | **STATIC** (проверяется в `reactor3plus1`) |
| **Угорь** (`CoolantEel66`) | Реактор №66 — `Zone1_Cooling` | `RadioTowerMinigameService.luau:975`, физика `ReactorMotion.luau` | `ServerStorage.Assets.MonsterRig.CoolantEel66` | `Workspace.ReactorMonster_Zone1_Cooling` | `rbxassetid://131500932779058`, **21 кость** | `CoolantEel66Animations` → `MonsterAnimatorController.luau` + `CoolantPose.luau` | **STATIC** (проверяется в `reactor3plus1`) |
| **Маяк** (`Beacon66`) | Реактор №66 — `Zone3_Switchgear` | `RadioTowerMinigameService.luau:975` | `ServerStorage.Assets.MonsterRig.Beacon66` | `Workspace.ReactorMonster_Zone3_Switchgear` | 4 меша (`108544896069823`, `115759341053494`, `127047392812843`, `131016554451191`), **44 кости**, 4 Motor6D | `Beacon66Animations` → `MonsterAnimatorController.luau` | **STATIC** (проверяется в `reactor3plus1`) |
| **Дежурный №66** (`DezhurnyBoss66`) | Босс-арена (`BossArena66`) | `Boss66Service.luau:1947`, `Boss66Claw.luau`, `Boss66Carry.luau`, `Boss66Controller.luau` | Предразмещён на сцене: `Workspace.Map.BossArena66.DezhurnyBoss66` (+ вспомогательные риги атак в `ReplicatedStorage.Assets.Boss66AttackRigs`) | `Workspace.Map.BossArena66.DezhurnyBoss66` | 10 мешей (`103356755037512`, `120521398664419` и др.), **43 кости**, 10 Motor6D | `DezhurnyBoss66Animations` (+ 4 папки атак) → `MonsterAnimatorController.luau` | **PASS** (ранее в `boss3plus1`) |
| **Кот / `IMAGE_FRIEND`** | Дом №66 (Этап 2) | `CabinCatHazard.luau` (из `CabinMinigameService.luau:1017`) | Процедурный (`ImageFriendArt.luau`), без шаблона в `ServerStorage` | `ActiveMinigameProps.CabinCat` → `ImageFriendEntity` | Billboard-спрайт, 0 костей | Без костного контроллера | **STATIC** (проверяется в `cabin3plus1`) |

### Особая проверка `StationWatcher`
- Сервер действительно клонирует `ServerStorage.Assets.MonsterRig.StationWatcher` в `Workspace.StationWatcher` и использует его для навигации, лучей зрения и захвата (`MonsterService.luau`).
- На клиенте, когда `StationWatcher` находится в Складе (`Z <= -284`), модуль `src/client/Util/Listener.luau` скрывает `StationWatcher.BodyMesh` (`LocalTransparencyModifier = 1`), выставляет `ListenerVisualActive = true` и рендерит поверх него процедурный скин `Workspace.ListenerVisual` из `ReplicatedStorage.ListenerJoints`.
- Следовательно, **в бою и погоне игрок видит именно `ListenerVisual` (`ListenerJoints`), а не меш `StationWatcher`** — предыдущие оценки блёклости `StationWatcher.BodyMesh` относились к скрытому серверному прокси-ригу.

---

## 3. Старые / неиспользуемые модели и архивы (НЕ удалялись)

1. `ServerStorage.Assets.MonsterRig.StationWatcher_LegacyBackup` — старый прототип (13 частей, 0 костей).
2. `ServerStorage.Assets.MonsterRig.FrostStalker` — старый прототип (32 части, 0 костей), только крайний fallback.
3. `ServerStorage.Assets.MonsterRig.CabinMonster` — старый риг Дома (22 кости, `110477725606405`), заменён на `Linekeeper66`.
4. `ServerStorage.Assets.MonsterRig.ArchiveMonster` — старый риг Архива (15 мешей, 0 костей), заменён на `Archivist66`.
5. `ServerStorage.Station 66 Listener Joints` — дубль/исходник в `ServerStorage` (клиент берёт `ReplicatedStorage.ListenerJoints`).
6. `RadioTowerHordeService.luau` (`RT_*`) — легаси-сервис орды, `Activate()` и `SpawnWaveMember()` не вызываются нигде в коде.
7. Архивные бэкапы карт в `ServerStorage`: `BeforeUnderstation`, `BeforeArchiveRedesign`, `BeforeCabinRedesign`, `BeforeEngineRoomRedesign`, `BeforeBoss66Finale`, `BeforeFullQACleanup`, `BeforeV3_Block66`, `BeforeV81_RadioTowerArena`, `Reactor66_V1Backup`, `Reactor66_V3Backup`, `Reactor66_V3ConsoleBackup`, `Reactor66_Staging`, `R75Stage`, `R66V3_Structure`, `R66V3_Mechanisms`, `Assets.WarehousePack_Backup`.
