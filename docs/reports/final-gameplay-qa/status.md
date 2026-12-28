# Финальный игровой QA 3+1 — сводный статус

**Дата:** 2026-12-28 · **Ветка:** `codex/station66-playtest` · **База:** `7785236` · **Плейс:** `101400960448860` (`universeId: 10778528190`)
**Целевой состав:** 3 активных игрока (Алиса, Лиза, Макс) + 1 администратор-наблюдатель (`IsSpectatorHost = true`).

## Сводная таблица прогонов (`StudioTestService:ExecuteMultiplayerTestAsync(4)`)

| Этап / сценарий | Клиенты | Прохождение | Смерть / спасение | Выход игрока | Мобильный HUD | Администратор | Статус |
|---|---:|---|---|---|---|---|---|
| **Склад №66 (`warehouse3plus1`)** | 3+1 | **PASS** (3 доставки, 2 зажима, 8 камер, 2 ротации) | STATIC (`WarehouseLives` 3 жизни, брич) | PASS (ранее в `warehouse` 4p) | STATIC | **PASS** (`IsSpectatorHost=true`, 0 дрейфа) | **PASS** |
| **Дом №66 (`cabin3plus1`)** | 3+1 | **PASS** (4 окна, дрова, печь, кот, радио `14.3 с`) | **PASS** (ревайв подтверждён) | STATIC (`syncActiveWindowsToPlayerCount`) | STATIC | **PASS** (`IsSpectatorHost=true`, 0 дрейфа) | **PASS** |
| **Архив №66 (`archive3plus1`)** | 3+1 | **PASS** (4/4 улики, шкафы, приманка, код `3405`) | **PASS** (ревайв + проверка LOS) | NOT TESTED | STATIC | **PASS** (`IsSpectatorHost=true`, 0 дрейфа) | **PASS** |
| **Реактор №66 (`reactor3plus1`)** | 3+1 | **PASS** (1 диспетчер + 2 полевых, 3 зоны) | **PASS** (ревайв в `Zone3_Switchgear`) | STATIC (возврат стержня) | STATIC | **PASS** (`IsSpectatorHost=true`, 0 дрейфа) | **PASS** |
| **Босс №66 + Истинный финал (`boss3plus1`)** | 3+1 | **PASS** (`fightOnly=92.3 с`, `fromFakeGift=94.3 с`, 3/3 подарка) | **PASS** (`downs=2`, `revives=3` подтверждены снятием `IsDowned`) | **PARTIAL** (`boss3plus1_leave`: бой продолжился после выхода, но тест вышел по `TIMEOUT` в Фазе 1) | PASS (ранее `iphone_7` 667×375) | **PASS** (`host healthy & observer throughout fight`, 0 дрейфа, без 4-го подарка) | **PASS** |
| **Сквозной прогон (`fullrun3plus1`)** | 3+1 | **PARTIAL** (Этапы 1→2→3→4 + `RadioTowerUnlocked` + вход в Финал и Фазу 1 Босса в одной сессии с `0 FAIL`, `TIMEOUT` на Фазе 1 Босса после `G_FINALE_NOW`) | PASS (внутри этапов) | NOT TESTED | STATIC | **PASS** на всех 4 переходах | **PARTIAL** |

## Следующий шаг
1. Допроверить причину задержки Фазы 1 Босса №66 при входе через `G_FINALE_NOW` в `fullrun3plus1` (довести единый непрерывный прогон до `4/4` и `3/3` на `TrueSummaryBoard`) и завершение `boss3plus1_leave` с 2 оставшимися игроками.
2. Переходить к записи/подключению озвучки Дежурного по [missing-cues.md](file:///c:/ROBLOXPROJECT/docs/reports/dialogue-readiness/missing-cues.md) и [playtest-observations.md](file:///c:/ROBLOXPROJECT/docs/reports/dialogue-readiness/playtest-observations.md) и живому тесту на реальных смартфонах.
