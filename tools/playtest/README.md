# Локальные проверки «Станции №66»

В каталоге лежат сценарии для Roblox Studio. Они не включены в `default.project.json`. Временные серверный и клиентский скрипты используют настоящий игровой код и параметры StudioTestService. Они перемещают персонажей к объектам, поэтому время прохождения по этим тестам оценивать нельзя.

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

Обморожение и подмена занятого рычага. В начале два клиента, ещё два подключаются во время раунда. Тест проверяет помощь за стеной и без стены, паузу, иммунитет, самоотогрев, выход последнего стоящего участника и возврат в вестибюль.

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(2, {game="Station66-QA", mode="frost", players=2, timeout=110}))
```

Склад. Четыре клиента проверяют права ролей, карту, два пульта расшифровки, срок действия кода, зажимы, доставку и смену ролей. Затем выходят носитель груза, диспетчер и последний координатор. Оставшийся бегун должен закончить раунд. Монстр временно оглушается, чтобы изолировать проверку ролей от погони.

```lua
local tests = game:GetService("StudioTestService")
print(tests:ExecuteMultiplayerTestAsync(4, {game="Station66-QA", mode="warehouse", players=4, timeout=165}))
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
