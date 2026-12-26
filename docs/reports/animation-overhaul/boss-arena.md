# Дежурный и арена · 27.12.2026

Основание: `e55f0d4` + незакоммиченные правки этапа 9, сведённые оркестратором. Проверено статически и загрузкой модулей в Studio Edit; Play-прогон не выполнен.

## Сервер и геометрия

- `WallBlade66`: рабочая точка `Motion.BladeMount(source, TelegraphSeconds)` на `Y=-45.5`, урон `Motion.InBlade` с высотой, предупреждение получает тот же `Forward/Radius/ArcHalfAngleDeg/WorkingPosition`.
- `FloorHammer66`: центр удара и предупреждение используют `Motion.Hammer(source, target)` (вылет `Reach=4.89877`), импульс и урон — от фактического центра бойка.
- `CeilingTurret66`: `Motion.Optic/OpticRay` сверены с GLB (frame 96: origin `(-0.97659,-5.29530,-0.73591)`, direction `(-0.58408,-0.68200,-0.44014)`); проверка укрытий на `SweepEnd=3.2`, клипу передан полный `ClipDuration=4.0`, `StartedAt/PauseBase`.
- `ClawGrabThrow`: `Carry.Begin`, движение корня жертвы по `Claw.GetPath` или fallback на интервале `Grab=0.85…Throw=1.5`, затем `Carry.Release` и импульс; отмена возвращает позицию и снимает удержание.
- `SectorSurge`: урон по `Motion.SurgeFrame + InSurge` (кольцевой сектор), синхронизирован с пылоном.
- Падение команды: `startTeamFall/runTeamFall` ведут персонажей через `Carry` и `Motion.Fall` по слотам шахты; событие `PlayersFalling` отправляется в начале движения.
- `Abort`: освобождает `Carry`, сбрасывает экран в `Smug`, отменяет `FinaleService.CancelTrueCelebration()` и игнорирует выход из фазы `Finale`.
- `Boss66Controller`: добавлены `KfsActionStartedAt/KfsPauseBase`, время жизни клонов по `ClipDuration`, синхронный луч оптики на 1.0–3.2 с, секторное предупреждение WallBlade, кольцевой сектор Surge, центр молота, сброс CRT/дублей `Boss66ScreenCarrier` при `Aborted`.

## Проверки

- `stylua --check src/shared src/server src/client` — PASS.
- `selene src/` — 0 errors, 0 warnings, 0 parse errors.
- `git diff --check -- src` — PASS.
- Studio Edit `require`: `Boss66Service`, `Boss66Controller`, `FinaleService`, `Boss66Motion`, `Boss66Carry`, `Boss66Claw` — OK.
- НЕ ПРОВЕРЕНО: Play-бой, все три фазы, отмена и повторный запуск, визуальный сектор/луч, кооператив, телефон, 30/60 FPS.
