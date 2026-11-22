---
name: mobile-first-ui
description: >-
  Стандарты сенсорного управления и мобильного UI для The Station #66: ProximityPrompt,
  ContextActionService, TopbarPlus, Lucide, Scale-вёрстка под ScreenInsets, мягкое освещение
  и проверка через rbx-device-simulator-lua и rbx-network-simulator.
---

# Mobile-First UI и управление (The Station #66)

## 1. Интеракция в мире (`ProximityPrompt`)
- Для дверей, киоска, записок, угля, коробок, щитков и подъёма упавших друзей используй `ProximityPrompt`.
- Базовые настройки для смартфонов:
  - `HoldDuration`: `0` для мгновенных действий (взять коробку, прочитать записку, открыть магазин) и `2.5–3` для подъёма игрока или запуска опасного объекта.
  - `MaxActivationDistance`: `8–10` studs, чтобы на маленьком экране не приходилось упираться вплотную.
  - `RequiresLineOfSight = false` для мелких объектов за стойкой киоска или в густой темноте, если это не ломает физику стен.
  - `ClickablePrompt = true` (позволяет тапать прямо по подсказке на экране).

## 2. Активные кнопки (`ContextActionService`)
Собственные способности игрока привязываются через `ContextActionService`:
```luau
ContextActionService:BindAction("ToggleFlashlight", onFlashlight, true, Enum.KeyCode.F)
ContextActionService:SetTitle("ToggleFlashlight", "Свет")
ContextActionService:SetPosition("ToggleFlashlight", UDim2.fromScale(0.68, 0.56))
```
- Всегда передавай `true` вторым аргументом (`createTouchButton = true`).
- Никогда не ставь кнопки в левую зону (джойстик) и в правый нижний угол (прыжок). Размещай их выше и левее кнопки прыжка, с достаточным зазором между центрами.
- При разборе `UserInputState` обрабатывай строго `Enum.UserInputState.Begin`, чтобы действие не срабатывало дважды при отпускании пальца.

## 3. Верхняя панель и иконки (`TopbarPlus` + `Lucide`)
- Для верхних кнопок (Журнал записок, Текущая цель, Звук/Рация) используй `ReplicatedStorage.Packages.TopbarPlus`.
- Для иконок магазина, талонов, рации и символов посылок используй `ReplicatedStorage.Packages.Lucide`:
```luau
local Lucide = require(ReplicatedStorage.Packages.Lucide)
local asset = Lucide.GetAsset("flashlight", 48)
imageLabel.Image = asset.Url
imageLabel.ImageRectSize = asset.ImageRectSize
imageLabel.ImageRectOffset = asset.ImageRectOffset
```

## 4. Вёрстка `StarterGui` под вырезы экрана
- Каждый `ScreenGui` имеет `ResetOnSpawn = false`, `ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets`, `ZIndexBehavior = Enum.ZIndexBehavior.Sibling`.
- Контейнеры позиционируются только через `Scale` (`UDim2.fromScale`), квадратные элементы получают `UIAspectRatioConstraint`, тексты с `TextScaled = true` — `UITextSizeConstraint`.
- Карточки товаров в магазине и кнопки миниигры «Щиток» делай крупными (от 12% ширины/высоты экрана) с высоким контрастом текста.

## 5. Мобильное освещение и камера
- Избегай чёрных теней в стиле ПК-хорроров: на экране смартфона при средней яркости ничего не видно. Держи мягкий `Atmosphere`, читаемый контур стен и локальный `SpotLight` фонарика без резких пересветов.
- Ограничивай число `PointLight` с `Shadows = true` (не больше 2–3 на сцену).
- Камера от 3-го лица: `CameraMinZoomDistance = 4`, `CameraMaxZoomDistance = 10`.

## 6. Проверка через встроенные навыки Roblox MCP
При правках интерфейса и сетевых сцен подгружай через `get_roblox_skill`:
- `rbx-device-simulator-lua` — переключение разрешения под iPhone и Android, контроль вёрстки через `screen_capture`.
- `rbx-network-simulator` — прогон с пресетами `4G/LTE` и `3G`, проверка отклика кнопок магазина и `ProximityPrompt` при высокой задержке.
