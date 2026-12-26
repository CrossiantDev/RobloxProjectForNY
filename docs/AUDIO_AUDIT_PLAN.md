# Аудит музыки и SFX — The Station #66

Полная ревизия `AudioConfig.luau`, `AudioController.luau`, всех вызовов `PlaySfx` / `SoundId` в `src/`, `assets/audio/` и логов плейтеста. Цель: заменить стоки и закрыть пробелы Реакторного блока №66, отгрузив всю музыку и длинные эмбиенты в Google Flow Music (`flowmusic.app`, **0 кредитов ElevenLabs**), а в ElevenLabs сгенерировать только 12 коротких SFX, чтобы оставить **>= 10 500 кредитов** на озвучку Дежурного.

---

## 1. Найденные баги звука (исправить при подключении аудио)

| # | Проблема | Где | Решение |
| --- | --- | --- | --- |
| 1 | Вызывается несуществующий ключ `ButtonClick` — клики мониторов Склада молчат | [WarehouseMonitors.luau](file:///c:/ROBLOXPROJECT/src/client/Util/WarehouseMonitors.luau#L935) (L935, L1026, L1077, L1079) | Сгенерировать и добавить `ButtonClick` в `AudioConfig.Sfx`. |
| 2 | `AmbReactorHum` играет **музыку Склада** (`124200270469498`) вместо гула реактора | [AudioConfig.luau](file:///c:/ROBLOXPROJECT/src/shared/Config/AudioConfig.luau#L261-L266) | Загрузить уже готовый локальный файл [amb_reactor_hum.ogg](file:///c:/ROBLOXPROJECT/assets/audio/sfx_pack/ogg/amb_reactor_hum.ogg) (98,8 КБ, 8 с loop) и прописать его ID. **0 кредитов.** |
| 3 | `AudioConfig.Music.RadioTower` использует старый сток Roblox `9044580478` — один трек на все 4 зоны Реактора | [AudioConfig.luau](file:///c:/ROBLOXPROJECT/src/shared/Config/AudioConfig.luau#L48-L53) | Заменить на 5 отдельных треков Flow Music (`ReactorHub`, `ReactorBoiler`, `ReactorCooling`, `ReactorSwitchgear`, `ReactorLift`) и переключать их по зоне. |
| 4 | В консоли Play-теста 3× ошибка `ContentId: rbxassetid://203785492 failed due to: Asset type does not match requested type` | Внутри инстанса плейса Studio (в `src/` этого ID нет) | Найти и удалить/заменить ссылку в Studio (передано в чек-лист QA Astra). |
| 5 | Подбор стержней охлаждения и предохранителей проигрывает кассовый звук магазина `ShopBuy` | [RadioTowerMinigameService.luau](file:///c:/ROBLOXPROJECT/src/server/Services/RadioTowerMinigameService.luau#L1593) (L1593, L1783) | Заменить на новый звук `ItemPickup`. |
| 6 | Загруженные/локальные звуки не используются | `ArchivistHiss` (`74711593219536`), `ReactorAlarm` (`96490773346227`), локальные `sfx_boiler_stalker.ogg`, `sfx_watcher_stalk.ogg`, `sfx_archivist_steps.ogg`, `sfx_beacon_walk.ogg`, `sfx_hoof_wood.ogg`, `music_elevator.ogg`, `music_radiotower_v2.ogg` | Подключить `ArchivistHiss` в `ArchiveMonsterService`, `ReactorAlarm` на табло Хаба и при `CoolingShock`/вайпе; прослушать `music_elevator.ogg` и `music_radiotower_v2.ogg` перед генерацией замены. |

---

## 2. Музыка (`AudioConfig.Music`)

### Оставить без изменений (6 кастомных треков)
| Ключ | SoundId | Статус |
| --- | --- | --- |
| `Lobby` | `rbxassetid://119905618569591` | Кастомный, оставить |
| `Warehouse` | `rbxassetid://124200270469498` | Кастомный, оставить |
| `Cabin` | `rbxassetid://139332710701596` | Кастомный, оставить |
| `Archive` | `rbxassetid://138001651207846` | Кастомный, оставить |
| `Chase` | `rbxassetid://97549415332187` | Кастомный, оставить |
| `Finale` | `rbxassetid://116076001115009` | Кастомный, оставить |

### Сгенерировать в Google Flow Music (`flowmusic.app`, 0 кредитов ElevenLabs)
После скачивания MP3 конвертировать в OGG (`ffmpeg`, ~48 kHz mono/stereo, loop-ready, `-16 LUFS`), загрузить через Open Cloud и подключить переключение в `AudioController.luau` + `RadioTowerMinigameController.luau` (вместо одного `RadioTower`).

| Новый ключ | Заменяет / назначение | Промпт для Flow Music (англ.) |
| --- | --- | --- |
| `ReactorHub` | Замена стока `9044580478` — безопасный Хаб и пульт с мониторами | `Minimalist warm-dark retro Soviet nuclear control room ambient loop, 50-60 seconds, seamless loop. Soft distant turbine hum, subtle fluorescent tube crackle, muted warm analog synth drone, uneasy calm before descent. No vocals, no drums, instrumental only.` |
| `ReactorBoiler` | Зона 1 — Котельная (−32 м, Backrooms Level 3) | `Tense industrial horror ambient loop for an abandoned underground boiler room, 55 seconds, seamless loop. Distant metallic clanks, low furnace rumble, occasional muffled steam pipe hiss, heavy oppressive dark synth drone. Preparatory dread, no vocals, no jump scares.` |
| `ReactorCooling` | Зона 2 — Бассейн охлаждения (−64 м, Subnautica талассофобия) | `Deep underwater thalassophobia dark ambient loop, 60 seconds, seamless loop. Crushing sub-bass abyss pressure, murky hydrophone silence, faint distant hull groans and rare echoing sonar pings in pitch-black water. Lonely terrifying void, no vocals, no melody.` |
| `ReactorSwitchgear` | Зона 3 — Электрощитовая (−96 м, максимум страха) | `Ultra-minimalist psychological horror ambient loop for a dark high-voltage Soviet substation, 60 seconds, seamless loop. Almost silent empty space, oppressive 50Hz electrical transformer drone, rare distant relay clicks and barely audible low metallic bowing. Unbearable tension, no drums, no vocals.` |
| `ReactorLift` | Спуск в лифтах (Doors-стиль, 12 с) — сначала послушать локальный `music_elevator.ogg` | `Eerie retro Soviet freight elevator descent music loop, 40 seconds, seamless loop. Slightly detuned warm vintage electric organ playing a simple nostalgic melody over heavy muffled cable rumble and rhythmic shaft hum. Liminal uncanny mood, no vocals.` |

*(Примечание: существующий локальный `assets/audio/music_radiotower_v2.ogg` на 1,09 МБ тоже стоит прослушать — если подойдёт для `ReactorHub`, можно сэкономить один прогон в Flow Music.)*

---

## 3. SFX (`AudioConfig.Sfx`, 48 записей + 4 звука кота)

### Оставить как есть
- **30 рабочих записей из ElevenLabs-пака `v347`** (`GlassCrunch`, `PaperRustle`, `LockerSlam`, `RotaryPhone`, `ValveTurn`, `LeverPull`, `PlankBreak`, `WindowCrawl`, `ArchivistListen`, `ArchivistHiss`, `LinekeeperGrowl`, `ReactorAlarm`, `AmbUnderwater`, `SonarPing`, `EelLunge`, `SteamVent`, `AmbZone3Hum50`, `BeaconHeadBuzz`, `BeaconPeek`, `BeaconStun`, `BeaconKill`, `FuseInsert`, `WaterSplash`, `AirGasp`, `ReactorPowerup`, `StepWatcher`, `StepHoofWood`, `StepArchivist`, `StepBoiler`, `StepBeacon`).
- **11 рабочих кастомных SFX:** `JumpscareScream` (`93093877629089`), `MonsterImpact` (`81230707337516`), `MonsterHit` (`105320373533455`), `EmpBlast` (`93664018931780`), `EmpCharge` (`112638971195468`), `FlashlightClick` (`110948579458469`), `ThermosDrink` (`85188102085028`), `RadarBeep` (`94964245942654`), `ShopError` (`99919419791856`), `Victory` (`93219962075549`), `Defeat` (`84053376380540`).
- **4 звука кота / `IMAGE_FRIEND`** в [CabinCatHazard.luau](file:///c:/ROBLOXPROJECT/src/server/Util/CabinCatHazard.luau#L12-L15): `76428885925190`, `71321544740784`, `117763222608488`, `137852775420972`.

### Загрузить с диска (0 кредитов ElevenLabs)
- `AmbReactorHum`: загрузить [amb_reactor_hum.ogg](file:///c:/ROBLOXPROJECT/assets/audio/sfx_pack/ogg/amb_reactor_hum.ogg) (8 с loop, −20 LUFS) вместо ошибочного ID музыки Склада.

### Сгенерировать в ElevenLabs SFX (12 коротких звуков)

#### A. Замена 6 старых стоковых ID Roblox
| Ключ | Старый ID | Длит. | LUFS | Промпт для ElevenLabs Sound Effects |
| --- | --- | ---: | ---: | --- |
| `MonsterGrowl` | `9113980319` | 2.5 с | −13 | `Low guttural distant horror creature growl echoing inside a cold industrial concrete corridor, wet breathy resonance, realistic cinematic foley, no music.` |
| `Heartbeat` | `6556968450` | 4.0 с (loop) | −16 | `Deep muffled anxious human heartbeat loop, close-up internal ear sound, slow steady double-thump for stealth horror game, seamless clean recording, no music.` |
| `FirecrackerBlast` | `18412266536` | 2.0 с | −11 | `Loud sharp indoor firecracker explosion followed by brief crisp crackle and short reverberant corridor tail, realistic sound effect.` |
| `ShopBuy` | `1319346243` | 1.5 с | −14 | `Vintage Soviet mechanical ticket kiosk clunk, heavy stamped paper coupon dispensing with a soft muted bell ding, tactile analog foley.` |
| `MetalDoorOpen` | `7309105153` | 2.5 с | −13 | `Heavy rusty industrial steel bulkhead door grinding and sliding open on tracks with deep metallic thud, eerie facility ambience.` |
| `StaticGlitch` | `9119592127` | 1.5 с | −15 | `Short analog CRT monitor static burst and harsh radio frequency interference crackle, vintage 1990s terminal glitch, dry clean SFX.` |

#### B. 6 недостающих звуков для пультов, лифтов и тактильных миниигр
| Ключ | Назначение | Длит. | LUFS | Промпт для ElevenLabs Sound Effects |
| --- | --- | ---: | ---: | --- |
| `ButtonClick` | Чинит молчунские клики `WarehouseMonitors.luau` + кнопки пульта Реактора | 0.8 с | −14 | `Crisp chunky vintage Soviet bakelite control panel push button click, heavy spring latch clack, clean close-up studio foley.` |
| `ItemPickup` | Подбор стержней и предохранителей вместо `ShopBuy` | 1.2 с | −14 | `Heavy metallic glass fuse cartridge grabbed off a steel rack, solid tactile clink and leather glove rustle, close-up game foley.` |
| `LiftArriveChime` | Прибытие лифта вместо `RadarBeep` (`ElevatorController.luau`) | 1.8 с | −13 | `Old Soviet freight elevator arrival mechanical bell ding followed by heavy steel brake clunk, muffled reverb.` |
| `LiftRideLoop` | Фоновый спуск лифта (кабина, тросы) | 6.0 с (loop) | −18 | `Old heavy industrial freight elevator descending steadily, deep electric motor hum, rhythmic guide rail rumble and subtle cable creak, seamless loop.` |
| `TurbineSyncLock` | Успешная синхронизация 50 Гц в Электрощитовой | 2.0 с | −13 | `Industrial 50Hz electrical hum locking smoothly into harmonic pitch followed by a heavy satisfying relay snap, retro Soviet substation foley.` |
| `BreakerSnap` | Переключение рубильников `BreakerSurge` | 1.5 с | −12 | `Massive vintage high-voltage knife switch slammed shut, heavy mechanical clank with a brief sharp crackling electrical arc spark.` |

---

## 4. Бюджет кредитов ElevenLabs

| Статья | Кол-во | Расход кредитов (ориентир) |
| --- | ---: | ---: |
| Музыка и эмбиенты (Google Flow Music) | 5 треков | **0** |
| Загрузка `amb_reactor_hum.ogg` с диска | 1 файл | **0** |
| Короткие SFX (ElevenLabs, вкл. запас на 1–2 перегенерации) | 12 звуков | **~1 400 – 2 400** |
| **Остаток на озвучку Дежурного** (при стартовом балансе ~13 000) | 46+ реплик P0+P1 + Босс | **~10 600 – 11 600** |

---

## 5. Что нужно для запуска генерации

1. **Google Flow Music (`flowmusic.app`):** открыть Chrome с флагом `--remote-debugging-port=9350` на авторизованной вкладке `flowmusic.app` (сейчас `http://127.0.0.1:9350` отвечает таймаутом).
2. **ElevenLabs API:** ключ из прошлой сессии вернул `HTTP 401 Unauthorized`, переменная окружения `ELEVENLABS_API_KEY` не задана. Нужен актуальный рабочий ключ.
3. **Порядок интеграции:** файлы `AudioConfig.luau`, `AudioController.luau` и `RadioTowerMinigameService.luau` править после завершения параллельного QA-прохода Astra по `v399`, чтобы не создавать конфликты.
