# Сторонние библиотеки (The Station #66)

Пакеты вендорены локально 22 ноября 2026 года без использования Wally или Pesde для воспроизводимой сборки через Rojo.

| Библиотека | Версия / Ревизия | Репозиторий | Лицензия | Размещение в проекте |
| :--- | :--- | :--- | :--- | :--- |
| **Trove** | `1.8.0` (`main`) | `github.com/Sleitnick/RbxUtil` (`modules/trove`) | MIT | `src/packages/Trove.luau` |
| **Signal** | `main` | `github.com/Sleitnick/RbxUtil` (`modules/signal`) | MIT | `src/packages/Signal.luau` |
| **ProfileStore** | `main` | `github.com/MadStudioRoblox/ProfileStore` | MIT | `src/server_packages/ProfileStore.luau` |
| **ZonePlus** | `v3.2.0` (`3bb4bdb`) | `github.com/1ForeverHD/ZonePlus` | MIT | `src/packages/ZonePlus/` |
| **TopbarPlus** | `v3.5.0` (`664958f`) | `github.com/1ForeverHD/TopbarPlus` | MIT | `src/packages/TopbarPlus/` |
| **Lucide (lucide-roblox)** | `0.1.3` (Lucide `0.363.0`) | `github.com/latte-soft/lucide-roblox` | MIT / ISC | `src/packages/Lucide/` |

## Примечание по DialogueMaker
Пакет `DialogueMaker/client` не подключался: он требует пакетный менеджер `pesde`, зависимости `react` + `react-roblox` и распространяется под лицензией `GPL-3.0`. Вместо него проект использует лёгкую data-driven таблицу диалогов и записок в `src/shared/Config/DialogueConfig.luau`.
