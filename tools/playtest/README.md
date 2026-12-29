# Локальные проверки «Станции №66»

Целевой прогон — три участника и администратор с пультом. В Studio на клиенте ведущего перед стартом выбрать «Наблюдаю». Для соло-тестов оставить «Играю». Вне Studio администратор автоматически наблюдает с момента входа, даже если он один.

В каталоге лежат сценарии для Roblox Studio. Они не включены в `default.project.json`. Временные серверный и клиентский скрипты используют настоящий игровой код и параметры StudioTestService. Они перемещают персонажей к объектам, поэтому время прохождения по этим тестам оценивать нельзя.

### Замер обычной смены

В новом Play до старта смены выполните [ShiftClock.luau](ShiftClock.luau) в Command Bar на **сервере**. Он только наблюдает за сменой: не двигает персонажей, не управляет раундами и не меняет баланс. Ведущий начинает с этапа 1. Проходите каждый этап без пропуска, покупайте доступы в киоске, после покупки кода гаража запускайте финал. Вывод `[ShiftClock]` показывает секунды от старта и время без пауз. Для получения всего журнала до остановки Play:

```luau
return workspace:GetAttribute("Station66QATimes")
```

Сопоставьте `enter` / `exit` с отметками о победе. Выход без соответствующей `CompletedStage_*` или `ArchiveCompleted` не означает успех. Время от `Access_GarageCode` до `FINALE` может зависеть от ведущего. Часы заканчивают измерение при входе в финал, не после подарков. Отдельно укажите состав команды, ветку пути, повторы, ускорения и пропуски: часы сами их не классифицируют.

## Проверка навигации

В Play на сервере запустите содержимое [WarehouseRouteCheck.luau](WarehouseRouteCheck.luau) в Command Bar. Скрипт читает реальные ворота и проверяет маршруты между всеми четырьмя секторами при 16 сочетаниях положения створок. Достижимость вычисляется независимо от выбора маршрута в игре. Ожидается 256 проверок, из них 92 без открытого пути. Карта и положение ворот не меняются.

## Кооператив

1. Откройте проект в режиме Edit и подключите Rojo из корня проекта. Убедитесь, что в `src/server` и `src/client` нет файлов StationTeamQA.
2. На время прогона скопируйте [серверный](StationTeamQA.server.luau) и [клиентский](StationTeamQA.client.luau) сценарии без переименования. Дождитесь синхронизации с Studio.
3. Выполните в Command Bar один вызов из примеров ниже. Studio откроет локальный сервер и отдельные окна клиентов. Вызов возвращает журнал с итогом `DONE`, `FAILED`, `ERROR` или `TIMEOUT`. Отдельные проверки видны в Output сервера по метке `[66QA]`.
4. Вернувшись в Edit, удалите обе временные копии, проверьте их исчезновение из Studio. Сохраняйте рабочую сцену только после этого. В репозитории остаются файлы из `tools/playtest`.

Команды для установки из корня проекта в PowerShell

```powershell
foreach ($kind in 'server', 'client') {
    $file = "StationTeamQA.$kind.luau"
    $dest = Join-Path "src/$kind" $file
    if (Test-Path -LiteralPath $dest) { throw "Файл уже существует $dest" }
    Copy-Item -LiteralPath (Join-Path 'tools/playtest' $file) -Destination $dest
}
```

Четыре лифта, три пассажира и ведущий. Тест запускает смену через пульт с доступом ко всем входам. Для каждого спуска проверяет состав кабины на всех экранах, выход через двери, начало раунда, позиции и роли, переключение камеры ведущего и очистку сцены.

При повторном спуске на склад один пассажир отключается. Оставшиеся двое должны стать бегуном и координатором. Тест сверяет фактическую цель камеры ведущего с выбранным игроком, затем переключает камеру на второго участника. В следующей поездке ведущий вызывает финал во время паузы.

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(4, {game="Station66-QA", mode="lifts", players=4, timeout=190}))
```

Спасение на ходу. После спуска в депо трое игроков едут на дрезине. Тест проверяет освобождение рычага, положение замёрзшего пассажира и помощь во время движения.

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(4, {game="Station66-QA", mode="cart", players=4, timeout=125}))
```

Роли в финале (Studio-режим с 4 играющими). Четыре клиента получают роли через пульт. Тест сверяет подписи на коробках, проверяет отказ при выборе чужой и открытие своей каждым участником.

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(4, {game="Station66-QA", mode="roles", players=4, timeout=140, bootTimeout=165}))
```

Роли в финале 3+1 (целевой состав: 3 активных игрока + ведущий-наблюдатель). Ведущий остаётся с `IsSpectatorHost = true` и не переносится с командой; проверяются ровно 3 персональных подарка (`Friend1..3`), отказ чужим и наблюдателю, доступ ведущего к пульту, сводка `3/3` на доске, отсутствие зависшего затемнения и свободное управление.

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(4, {game="Station66-QA", mode="roles3plus1", players=4, timeout=140, bootTimeout=165}))
```

Полный бой босса «Дежурный №66» в составе 3+1 (3 активных игрока + ведущий-наблюдатель). Штатный запуск через `FireFakeGift`, пешее прохождение Фаз 1–3 с реальными удержаниями узлов, реле, спасением союзников, Антивирусом, переходом в `TrueFinaleRoom` и открытием 3 подарков (`3/3` без Host).

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(4, {game="Station66-QA", mode="boss3plus1", players=4, timeout=155, bootTimeout=165}))
```

Обморожение и подмена занятого рычага. В начале два клиента, ещё два подключаются во время раунда. Тест проверяет помощь за стеной и без стены, паузу, иммунитет, самоотогрев, выход последнего стоящего участника и возврат в вестибюль.

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(2, {game="Station66-QA", mode="frost", players=2, timeout=165}))
```

Склад. Четыре клиента проверяют права ролей, карту, два пульта расшифровки, срок действия кода, зажимы, доставку и смену ролей. Затем выходят носитель груза, диспетчер и последний координатор. Оставшийся бегун должен закончить раунд. Монстр временно оглушается, чтобы изолировать проверку ролей от погони.

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(4, {game="Station66-QA", mode="warehouse", players=4, timeout=200}))
```

Удаление только неизменённых временных копий

```powershell
foreach ($kind in 'server', 'client') {
    $file = "StationTeamQA.$kind.luau"
    $dest = Join-Path "src/$kind" $file
    if (Test-Path -LiteralPath $dest) {
        $source = Join-Path 'tools/playtest' $file
        if ((Get-Content -Raw -LiteralPath $source) -cne (Get-Content -Raw -LiteralPath $dest)) {
            throw "Временная копия изменилась $dest"
        }
        Remove-Item -LiteralPath $dest
    }
}
```

### Неблокирующая генеральная репетиция (3+1, без лимитов MCP)

`FullRehearsalHelper.server.luau` работает только в Studio и ждёт явного включения:

1. Временно скопируйте `tools/playtest/FullRehearsalHelper.server.luau` в `src/server/`.
2. Запустите `Test -> Server & Clients` на 4 клиента (1 ведущий-наблюдатель + 3 игрока).
3. В Command Bar **сервера** выполните:
   `workspace:SetAttribute("RunContinuousRehearsal", true)`
4. Следите за прогрессом в `workspace:GetAttribute("RehearsalProgress")` или Output по метке `[FullRehearsal]`. Все таймеры и переходы идут естественно.
5. Для остановки выполните `workspace:SetAttribute("StopContinuousRehearsal", true)`.
6. После проверки удалите временную копию из `src/server/`.

Дополнительные режимы `StationTeamQA`:
- `pult_live_audit` — права пульта, отсутствие телепорта ведущего при переключении камер/FreeCam, репликация `CarryHeavy -> Idle -> FlashlightHold`, озвучка, пауза, воскрешение, `S1_C2`, финал.
- `rehearsal3plus1_cabin120` — честный раунд Дома на полные 120 секунд без сокращения времени и читов (`CompletedStage_2` сбрасывается перед стартом).
- `rehearsal3plus1_cabin120_1dead` — тот же честный раунд Дома с гибелью одного игрока на 55-й секунде.
