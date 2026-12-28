# Отчёт QA: Непрерывный сквозной прогон 3+1 (`fullrun3plus1`)

**Дата:** 2026-12-28 · **Инструмент:** `StudioTestService:ExecuteMultiplayerTestAsync(4)` (`mode="fullrun3plus1"`, `timeout=380`), лог `0.751.0.7511605_20261228T100302Z_Studio_25CAE_last.log`.
**Состав:** 1 Host-наблюдатель (`IsSpectatorHost = true`) + 3 активных игрока (Алиса, Лиза, Макс).

## Хронология единой сессии

| Отметка времени | Этап / проверка | Результат |
|---:|---|---|
| `28.5 с` | Подключение 4 клиентов, `SYS_START`, назначение ролей `Alisa/Liza/Max` | **PASS** |
| `105.7 с` | **Этап 1: Склад №66** (3 доставки, 2 зажима, ротации, `CompletedStage_1=true`) | **PASS** |
| `106.9 с` | Межэтапная проверка `after_wh`: `ActiveRound=nil`, Host observer clean, Player2/3/4 `OK ws=16.0 anch=false cam=Custom down=false` | **PASS** |
| `156.2 с` | **Этап 2: Дом №66** (`CompletedStage_2=true`) | **PASS** |
| `157.4 с` | Межэтапная проверка `after_cabin`: `ActiveRound=nil`, Host observer clean, Player2/3/4 `OK` | **PASS** |
| `176.1 с` | **Этап 3: Архив №66** (4/4 улики, выход, `ArchiveCompleted=true`) | **PASS** |
| `177.1 с` | Ввод 4-значного `RadioTowerCode` у `Start_RadioTower` → `RadioTowerUnlocked=true` | **PASS** |
| `178.3 с` | Межэтапная проверка `after_archive`: `ActiveRound=nil`, Host observer clean, Player2/3/4 `OK` | **PASS** |
| `240.9 с` | **Этап 4: Реактор №66** (1 диспетчер + 2 полевых, `Zone2_Boiler` → `Zone1_Cooling` → `Zone3_Switchgear`, `CompletedStage_3=true`) | **PASS** |
| `242.1 с` | Межэтапная проверка `after_reactor`: `ActiveRound=nil`, Host observer clean, Player2/3/4 `OK` | **PASS** |
| `244.5 с` | `G_FINALE_NOW` → `FinaleActive=true` → `FireFakeGift` → вход в `Boss66Phase=1` | **PASS** |
| `386.7 с` | Фаза 1 Босса №66 → `TIMEOUT` (Фаза 2 не достигнута за 142 с; Luau-ошибок `0` на сервере и всех 4 клиентах) | **TIMEOUT** |

## Итог
- **Статус `fullrun3plus1`:** **PARTIAL**.
- Все 4 основных этапа и все 4 межэтапных перехода (с полным контролем `ActiveRound`, управления, камер, отсутствия остаточных кабинетов и статуса Host-наблюдателя) пройдены подряд в **одной** сессии с **`0 FAIL`**.
- Изолированный прогон `boss3plus1` (с исправленными замерами `fightOnly=92.3 с` / `fromFakeGift=94.3 с`, подтверждением снятия `IsDowned` и непрерывным контролем здоровья/статуса Host) прошёл **DONE (0 FAIL)** до `TrueFinaleRoom` и `3/3` подарков без Host (доска показала `3/4` из-за изолированного старта без Архива; логика подсчёта `4/4` в `FinaleService.luau:247-255` подтверждена).
- Непрерывный переход `G_FINALE_NOW → Boss66Phase=1 → 4/4 & 3/3` в одной сессии требует отдельной отладки взаимодействия `G_FINALE_NOW` / `bWalkHold` в Фазе 1.
