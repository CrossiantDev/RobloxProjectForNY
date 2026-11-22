---
name: roblox-mcp-workflow
description: >-
  Регламент работы с Roblox_Studio MCP: порядок инспекции, чанкование execute_luau,
  разделение с Rojo, автотест через start_stop_play + get_console_output + screen_capture
  и вызов встроенных Roblox-скиллов.
---

# Регламент работы с Roblox Studio MCP

## 1. Первый шаг в любой сессии
1. Вызови `list_roblox_studios` и выбери нужный `studio_id` (проверяй имя плейса и `placeId`).
2. Вызови `get_studio_state`, чтобы убедиться в текущем режиме (`Edit` или `Play`).
3. Перед изменением сцены осмотри структуру через `search_game_tree` и конкретные объекты через `inspect_instance`.

## 2. Строгая граница: Rojo vs MCP
- Скрипты в `ReplicatedStorage.Shared`, `ReplicatedStorage.Packages`, `ServerScriptService.Server`, `ServerScriptService.Packages`, `StarterPlayer.StarterPlayerScripts.Client` принадлежат **Rojo** и редактируются только в локальной папке `src/`. Не переписывай их внутри Studio.
- Через `Roblox_Studio` MCP создавай и редактируй объекты сцены: `Workspace`, `Lighting`, `StarterGui`, `ServerStorage`, `SoundService`.
- Перед серией правок проверяй, что запущен `rojo serve default.project.json`, а в Studio нажата кнопка Connect у плагина Rojo.

## 3. Безопасный `execute_luau` (без зависания Studio)
`execute_luau` выполняется в главном потоке Studio и замораживает интерфейс до возврата или `task.wait()`:
- Разбивай массовое создание деталей/пропсов на логические чанки (до ~500–800 объектов на шаг).
- Собирай модель или папку **до** присвоения `.Parent` к `Workspace` / `ServerStorage`, чтобы снизить число пересчётов DataModel, но не вставляй гигантские поддеревья за один приём.
- Вызывай `task.wait()` между чанками.
- Любой скрипт построения сцены пиши **идемпотентно**: перед созданием папки или `ScreenGui` проверяй `FindFirstChild(name)`, чтобы повторный прогон не плодил дубликаты.

## 4. Цикл проверки после изменений
1. Локально прогони `stylua --check src/shared src/server src/client` и `selene src/`.
2. Запусти плейтест: `start_stop_play(is_start=true)`.
3. Вызови `get_console_output` и убедись, что нет красных ошибок и предупреждений `Infinite yield possible`.
4. Сделай визуальную проверку UI и освещения через `screen_capture`.
5. Останови тест: `start_stop_play(is_start=false)`.
6. После возврата в `Edit` сохрани плейс командой `save_place` (никогда не вызывай `save_place` во время активного Play-теста).

## 5. Встроенные Roblox MCP-скиллы (`get_roblox_skill`)
Перед специфической задачей подгружай нужный официальный гайд из MCP:
- `rbx-device-simulator-lua` — тестирование UI на разрешениях смартфонов.
- `rbx-network-simulator` — симуляция плохого 4G/3G-соединения и пинга.
- `rbx-scene-analysis` и `rbx-perf-profiling` — аудит числа треугольников, памяти и просадок FPS на телефоне.
- `rbx-import-asset` — загрузка внешних `.glb`/`.fbx` моделей из Tripo AI, Mixamo или CC0 через Open Cloud.
- `rbx-open-cloud-usage` и `rbx-permissions` — управление ресурсами Open Cloud и проверкой прав.
- `rbx-debug` — пошаговая отладка точек останова в Studio.
- `rbx-docs-search` — точная справка по Roblox Engine API через `http_get`.

## 6. Генерация ассетов и ForgeMCP
- Встроенные генераторы MCP (`generate_procedural_model`, `generate_material`, `generate_texture`, `generate_mesh`) используй для стен, труб, полок, снега, бетона и быстрого блокинга.
- Промпты для 3 аккаунтов ForgeMCP распределяй так: Аккаунт 1 — геометрия крыльев и освещение, Аккаунт 2 — UI магазина и миниигр, Аккаунт 3 — резерв под Новогоднюю комнату и полировку.
