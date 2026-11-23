# Дорожная карта на 5 спринтов (22 ноября – 31 декабря 2026)

Общий срок: **39 дней**. Жёсткая заморозка нового контента: **24 декабря 2026 года**.

## 1. Обзор спринтов

| Спринт | Даты | Дни | Главная цель и критерий завершения |
| :--- | :--- | :--- | :--- |
| **1. Фундамент и хаб** | 22 ноя – 29 ноя | 7 дн. | Git + Rojo + `GEMINI.md` + 5 скиллов + вендоренные пакеты, каркас `src/`, контейнеры в Studio, серый прототип вестибюля, тестовый магазин и фонарик через `ContextActionService`. |
| **2. Карта, 3D и монстр** | 29 ноя – 7 дек | 8 дн. | Блокинг всех 3 крыльев и гаража, трата ноябрьских 300 кредитов Tripo (до 30 ноя!) + декабрьские модели, риг монстра в Mixamo, рабочий серверный FSM (`Patrol`, `Investigate`, `Chase`, `Stunned`). |
| **3. Миниигры и 3 акта** | 7 дек – 17 дек | 10 дн. | Все 4 миниигры на `Trove`, интеграция с `ZonePlus` и `NoiseService`, полный магазин (предметы + ключи), система обморожения/подъёма, сквозное прохождение Актов 1–3 в `Local Server (4 Players)`. |
| **4. Звук, свет и финал** | 17 дек – 25 дек | 8 дн. | Озвучка Mirelo/ElevenLabs/Suno, мягкий `Atmosphere` под телефоны, диалоги Киоска, 3 аудиозаписки, Новогодняя комната с 4 именными подарками и статистикой. **24 дек — контент-фриз.** |
| **5. Тесты и релиз** | 25 дек – 31 дек | 6 дн. | Тесты в `Device Simulator`, прогоны через `rbx-network-simulator` (4G/3G) и с друзьями на 4 телефонах, баланс цен/таймеров, фикс багов, публикация приватного плейса к 31 декабря. |

## 2. Чек-лист Спринта 1 (Дни 1–7)

### Блок А — Инфраструктура, правила и зависимости (День 1)
- [x] Инициализирован Git (`main`), настроены `.gitignore`, `default.project.json`, `selene.toml`, `stylua.toml`, `.styluaignore`, `.luaurc`, сгенерирован `roblox.yml`.
- [x] Написаны корневой `GEMINI.md` и правила `.agents/rules/` (`mobile-first.md`, `dialogue-and-localization.md`).
- [x] Созданы 5 скиллов в `.agents/skills/` (`luau-architecture`, `mobile-first-ui`, `coop-minigames-trove`, `roblox-mcp-workflow`, `dialogue-and-story`).
- [x] Написана проектная документация в `docs/` (`GDD.md`, `STORY_AND_DIALOGUES.md`, `ASSET_BUDGET.md`, `SPRINT_PLAN.md`).
- [x] Вендорены проверенные пакеты без Wally: `Trove`, `Signal`, `ProfileStore`, `ZonePlus`, `TopbarPlus`, `Lucide`, зафиксированы лицензии в `THIRD_PARTY_LICENSES.md`.
- [x] Собран строгий типизированный каркас `src/` (`GameTypes`, `RemoteNames`, `SafeWait`, конфиги с заглушками, `GameStateService`, `BootController`, точки входа).
- [x] Подготовлена структура папок и `ScreenGui` в открытом плейсе `The Station #66` через `Roblox_Studio` MCP, запущен `rojo serve`.

### Блок Б — Серый прототип хаба и первый вертикальный тест (Дни 2–7)
- [x] Подключить Rojo в Studio (`Plugins -> Rojo -> Connect`) и убедиться в выводе `[Station66 Server] Ready` и `[Station66 Client] Ready`.
- [x] Собрать серый прототип вестибюля (`Hub_Lobby`), стойки Киоска «Дежурный», стартовых спавнов и запертой двери Акта 1.
- [x] Настроить зимний холодный туман и атмосферу (`Lighting` / `Atmosphere`) и разметить `Zone_HubLobby` для `ZoneService` (`ZonePlus`).
- [x] Реализовать `EconomyService`, `InventoryService` (с авто-разблокировкой дверей по пропускам) и `ShopController` с покупкой через `ProximityPrompt` киоска.
- [x] Привязать включение фонарика (`LightingController` + `InputController`) через `ContextActionService` и собрать мобильный `HUD_Mobile` (`TopbarPlus` + `Lucide`) и `ShopUI`.
- [x] Проверить хаб, HUD и `ShopUI` в `Device Simulator` (`iPhone 17 Pro`) с `screen_capture` и нулём ошибок в `get_console_output`.
- [ ] До 30 ноября сгенерировать в Tripo AI первую партию моделей (Монстр, Киоск, Шкатулка, Снегоход), чтобы не потерять ноябрьские 300 кредитов.

## 3. Чек-лист Спринта 2 — Карта, 3D и монстр (Дни 8–15)
- [x] Собраны крылья `Wing1_Sorting`, `Wing2_Boiler`, `Wing3_Archive`, `Garage_Exit` и `Finale_NewYearRoom` с очисткой террейна, зонами `ZonePlus` и вейпоинтами `MonsterWaypoints`.
- [x] Создан базовый `Humanoid`-риг монстра `ServerStorage.Assets.MonsterRig.StationWatcher` (с красным фонарём и читаемым силуэтом; позже заменяется моделью из Tripo AI + Mixamo).
- [x] Реализованы `NoiseService`, `ReviveService` (обморожение 25с, подъём за 3с, мягкий сброс при падении команды) и серверный FSM монстра в `MonsterService` (`Patrol`, `Investigate`, `Chase`, `Stunned`).
- [x] `ZoneService` и `HudController` обновлены под все 6 зон станции.
- [x] Подключить Rojo в Studio после перезапуска и протестировать живой FSM монстра + `ReviveService` в плейтесте.
