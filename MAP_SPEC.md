# MAP_SPEC — техническая разведка (Blender + Roblox Studio)

Дата: 2026-12-15. Источник: живой Roblox Studio (Edit) + ФС репозитория + Blender CLI.
Ограничение: живая сессия Blender через MCP недоступна (порт `9876` закрыт, процесс Blender не запущен, аддон `blender_mcp.py` устарел: ожидается protocol 21). В репозитории нет `.blend`/`.fbx`. Данные Blender ниже — только базовый factory-startup Blender 5.3.1, не проектная сцена.

## 1. Файловая структура и пути экспорта

```text
C:\ROBLOXPROJECT
├─ default.project.json      # Rojo, name: TheStation66; монтирует src/shared, src/server, src/client, packages
├─ src/
│  ├─ shared/Config/         # RadioTowerLayout.luau, GameConfig.luau, ...
│  ├─ server/Util/           # RadioTowerGreybox.luau (рантайм-генерация Workspace.RadioTowerStage)
│  ├─ client/Controllers/
│  └─ packages/
├─ assets/                   # сейчас только audio/ и 3 PNG (маски)
├─ docs/                     # GDD.md, SPRINT_PLAN.md, ASSET_BUDGET.md, ...
└─ MAP_SPEC.md
```

3D-ассетов (`.fbx`/`.blend`/`.obj`/`.glb`) в проекте нет. Целевые пути для следующих задач (создать при необходимости):

```text
assets/map/blend/<asset>.blend        # Blender 5.3, metric, 1 BU = 1 m
assets/map/fbx/<asset>.fbx            # экспорт только выбранных mesh + *_col
assets/map/textures/<asset>_albedo.png
assets/map/textures/<asset>_normal.png
assets/map/textures/<asset>_orm.png
tools/blender/<script>.py             # bpy-генераторы
```

Экспорт: FBX (Binary), Selected Objects, Apply Transform/Scale, `-Y Forward / Z Up`, без камер и источников света, triangulate, Path Mode: Copy. Один FBX на ассет; коллайдеры — отдельные объекты в том же FBX.

## 2. Blender: сцена, единицы, объекты

`scene.unit_settings`: `system = METRIC`, `scale_length = 1.0`, `length_unit = METERS` (Blender 5.3.1, файл не сохранён).
Коллекции: `Scene Collection` → `Collection` (`Cube`, `Light`, `Camera`).

| Объект | Тип | Location (m) | Dimensions (m) | Origin | Poly / Tris | Проблема |
|---|---|---|---|---|---|---|
| `Cube` | MESH | 0, 0, 0 | 2 × 2 × 2 | центр объекта (0,0,0); Z от −1 до +1 | 6 polys / 12 tris, 8 verts | Origin в центре, нижняя грань на Z=−1, а не Z=0. Только дефолтный куб. |
| `Light` | LIGHT | 4.076, 1.006, 5.904 | — | — | — | Убрать перед экспортом. |
| `Camera` | CAMERA | 7.359, −6.926, 4.958 | — | — | — | Убрать перед экспортом. |

Проектная сцена/ассеты на момент разведки отсутствуют — таблицу выше использовать только как baseline.

## 3. Roblox Studio: Workspace и Lighting

Живой place: **The forest** (`placeId 72848134668443`, Edit-режим; не совпадает с The Station #66 из `GEMINI.md`). Это огромная свалка free-model паков: **52 490** descendants в Workspace (`2 259` Model, `16 390` Part, `3 916` MeshPart). StreamingEnabled / Technology прочитать не удалось.

| Элемент | Данные |
|---|---|
| `Workspace.Terrain` | bbox: позиция (0, 0, 0), размер **2044 × 252 × 2044** studs |
| `Workspace.SpawnLocation` | позиция **(2831.5, 56, 1557.5)**, размер 1×0×1, Anchored=true |
| `Workspace.RadioTowerStage` | **отсутствует в Edit**; создаётся в рантайме `src/server/Util/RadioTowerGreybox.luau` |
| Runtime Origin `RadioTowerStage` | default `CFrame.new(0, 6, 3000)`; мировые координаты = `Origin.CFrame * localPos` (локальные в studs) |
| `Workspace.ActiveMinigameProps` | отсутствует в Edit (создаётся рантаймом) |

### Ключевые кластеры Workspace (Edit)

| Кластер / объект | Позиция / bbox | Размер или кол-во | Примечание |
|---|---|---|---|
| Лесной лагерь у SpawnLocation | (~2700–3150, 50–115, 1380–1750) | — | `Abandoned Building` (2939.9, 65.6, 1623.9) 51.6×31.1×40.2; `CampingTent` (2862.4, 54.8, 1461.2) 13.4×9.7×18.1; `Felled Airplane` (3439.6, 72.9, 810) 84×47.6×165.4 |
| `Workspace["city/bank"]` | центр ~(3830, 75, 2420); X ≈ 3490–4150, Z ≈ 2100–2700 | 8 576 descendants | Абортаун-хаусы, `Builderman Statue` (3964.7, 68.3, 2415.2) 32.5×12.8×13.7 |
| `Workspace.Harbor` | центр ~(5150, 60, −1200); Z до ≈ −1700 | 7 100 descendants | `Arctic Dôme Base` (5063, 86.6, −870.5) 47×52.1×47; `Arctic Base` (5117.6, 68.2, −854.8) 52.6×22.5×39.2; контейнеры у (5135, 67.5, −1523.8) |
| `Workspace["all trees"]` | по всему лесу и городу | 1 374 descendants | ~400 MeshPart-деревьев |
| `Workspace["Forest Pack"]` | ~(135, 43, −337) и около | 781 descendants | |
| `Workspace.gunshopmini` | (252.4, 41.4, 306.3) | bbox 844.9×60.6×536.4 | старый болван-шоп |
| `Workspace["Texture Pack"]` | (617, 0.5, −424) | 180×1×189 | |
| `Diagnostic_Backdrop` / `Diagnostic_Viewmodel` / `TestStudioVM` | около (0, 5–50, 0) | — | тестовые объекты, не трогать |

### Блокаут RadioTower (локально от Origin, studs)

Зоны (`RadioTowerLayout.Zones`, центр / размер):

| Зона | Center (X,Y,Z) | Size (X,Y,Z) |
|---|---|---|
| Depot | 0, 15, 15 | 120, 130, 90 |
| Embankment | 0, 15, 157.5 | 160, 130, 195 |
| Tunnel | 0, 10, 322.5 | 28, 30, 135 |
| Clearing | −20, 15, 475 | 160, 130, 170 |
| Bridge | −47.5, 15, 640 | 85, 130, 160 |
| Dachas | 52.5, 15, 640 | 115, 130, 160 |
| Rubble | −25, 15, 762.5 | 130, 130, 85 |
| Climb | 0, 15, 860 | 140, 130, 110 |
| Tower | 0, 15, 972.5 | 140, 130, 115 |

Ось трассы: `+Z` от старта к башне, `+Y` вверх, `+X` влево. Башня: Center (0, 18, 965), PlateauCenter (0, 18, 960); рельсы M_00…M_09 идут от z=0 до z≈560, финишные точки F_00…F_05 до z≈915. Диапазон X ≈ −50…+74, Z ≈ 0…1000.

### Lighting

| Свойство | Значение |
|---|---|
| ClockTime / GeographicLatitude | 14.5 / 0 |
| Brightness / ExposureCompensation | 3 / 0 |
| Ambient / OutdoorAmbient | 0.27, 0.27, 0.27 |
| GlobalShadows / FogStart / FogEnd | true / 0 / 100000 |
| Atmosphere | Density 0.3, Offset 0.25, Color (0.78, 0.78, 0.78), Decay (0.42, 0.44, 0.49), Glare 0, Haze 0 |
| Bloom | Intensity 1, Size 24, Threshold 2 |
| SunRays | Intensity 0.01, Spread 0.1 |
| Sky | `Sky`; DepthOfFieldEffect присутствует |
| Technology | NOT READ (RobloxScript-only) |

## 4. Жёсткие правила для следующего 3D-генератора (`bpy`)

1. **Масштаб:** Blender `METRIC`, `scale_length=1.0`, `length_unit='METERS'`, `1 BU = 1 m`. В проекте явного масштаба нет — принять стандарт **1 stud = 0.28 m ⇒ 1 m = 3.571 studs** (персонаж 5.5–6 studs ≈ 1.54–1.68 m). Проверка: куб 2 m после импорта = 7.142 studs. FBX экспортировать с применённым scale=1, без unit-масштабирования.
2. **Origin:** в центр нижней грани: `world origin = (center X, center Y, bbox min Z)`, после применения `origin_set` опустить объект так, чтобы нижняя грань была на **Z = 0**; для экспорта `location = (0, 0, 0)`, `rotation = (0, 0, 0)`, `scale = (1, 1, 1)`. Запрещено оставлять origin в геометрическом центре или в произвольной точке.
3. **Ориентация:** модель «лицом» в Blender `−Y`, «вверх» `+Z`; после импорта в Roblox лицо = Front (`−Z`), верх = `+Y`. Проверять на тестовом кубе/стрелке.
4. **Полигонаж:** один Mesh — цель **≤ 10 000–12 000 tris**, жёсткий предел **15 000 tris**. LOD1 ≤ 50%, LOD2 ≤ 25% от LOD0. Только tris/quads после применения модификаторов; n-gons запрещены; normals пересчитаны наружу; UV в 0–1 без наложений; один материал на меш (максимум 2), текстуры 1K по умолчанию, максимум 2K.
5. **Коллайдеры:** отдельный объект с суффиксом **`_col`** (например `Map_Forest_Cabin_A_col`); простая низкополигональная геометрия (≤ 64 tris, hard max 100), без материалов/UV, origin в (0,0,0), не экспортировать коллайдер в рендер-коллекцию визуала; для многочастных объектов — по одному `_col` на логическую часть. Без коллайдера объект помечать `_decor` и не использовать как препятствие.
6. **Именование:** `Map_<Zone>_<Asset>_<Variant>[_lodN]` (PascalCase, без пробелов и кириллицы): `Map_Forest_Cabin_A`, `Map_Forest_Cabin_A_lod1`, `Map_Forest_Cabin_A_col`. Зоны: `Forest`, `City`, `Harbor`, `RadioTower`, `Spawn`.
7. **Экспорт:** `assets/map/fbx/<asset>.fbx`, Binary FBX, Selected Objects, Apply Scale/Transform, `-Y Forward / Z Up`, без Camera/Light/Empty, без Armature (для статики), `Path Mode: Copy`, модификаторы применены. Исходник — `assets/map/blend/<asset>.blend`.
8. **Запрещено:** менять существующие объекты Workspace/Lighting и файлы `src/`; добавлять объекты в `Workspace` из генератора; использовать `Location`/`Scale` вместо применения трансформаций; превышать лимит tris; оставлять тестовые Cube/Light/Camera в экспорте.

### Чек-лист приёмки ассета
- [ ] Units = metric/1.0, dimensions в метрах, origin в центре нижней грани, Z min = 0
- [ ] Rotation/Scale применены (0 / 1), Location = 0
- [ ] Tris ≤ 15 000 (цель ≤ 12 000), UV 0–1, материалы ≤ 2
- [ ] Имя по шаблону, `_col` отдельным объектом, `_lod1` при наличии
- [ ] FBX лежит в `assets/map/fbx/`, Blend — в `assets/map/blend/`, в экспорте нет камер/света
