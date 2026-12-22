# Caelestia Shell — Niri port

Порт [caelestia-dots/shell](https://github.com/caelestia-dots/shell) (Quickshell) для композитора [Niri](https://github.com/YaLTeR/niri).

Оригинальный shell жёстко завязан на `Quickshell.Hyprland` (воркспейсы, окна, монитор, клавиатура, dispatch). В этой версии зависимость заменена на shim-сервис `services/Hypr.qml`, который получает данные из `niri msg -j ...` и event-stream Niri, сохраняя (в основном) тот же API для остального QML-кода.

## Что работает

- Бар, виджеты, дашборд/лаунчер/сессия/OSD/notifications (UI Caelestia)
- Воркспейсы Niri (список, активный, занятые, переключение кликом)
- Активное окно / список окон и геометрия окон (через Niri IPC)
- Раскладка клавиатуры (чтение/переключение через Niri IPC)
- Автозакрытие панелей при потере фокуса (аналог `HyprlandFocusGrab`)
- IPC shell (`qs ipc ...`) для биндов
- Lock/idle/notifications/audio/brightness/network (не завязаны на Hyprland)
- Сессия **Niri (Caelestia)** в меню display manager (`session/niri-caelestia.desktop`)

## Где лежат конфиги

Конфиги Caelestia общие для Hyprland и Niri (берутся из `Caelestia.Config` / `caelestia-cli`):

| Файл | Назначение |
| --- | --- |
| `~/.config/caelestia/shell.json` | основной конфиг shell (бар, appearance, dashboard, launcher, lock и т.д.) |
| `~/.config/caelestia/monitors/<output>/shell.json` | переопределения для конкретного монитора (например `eDP-1`, `HDMI-A-4`) |
| `~/.config/caelestia/cli.json` | конфиг `caelestia-cli` (команды, бинды, темы) |
| `~/.config/caelestia/templates/` | пользовательские шаблоны |
| `~/.local/state/caelestia/theme/` | состояние темы/цветовой схемы |
| `~/.config/quickshell/caelestia-niri` | симлинк на `shell/` этого репозитория (конфиг Quickshell) |
| `~/.config/niri/config.kdl` | конфиг Niri; для этой сессии используется `niri/config.kdl` из репозитория |

При системной установке `session/niri-caelestia.desktop` копируется в `/usr/share/wayland-sessions/`, а при пользовательской — в `~/.local/share/wayland-sessions/`.

## Автозакрытие панелей (аналог HyprlandFocusGrab)

Niri не реализует протокол `hyprland_focus_grab_v1`, поэтому `HyprlandFocusGrab` заменён на `components/misc/NiriFocusGrab.qml`:

- `services/Hypr.qml` слушает `niri msg -j event-stream` и испускает сигнал `focusMovedAway` при `WindowFocusChanged`, `WorkspaceActivated` (с `focused: true`), `OverviewOpenedOrClosed` (при открытии overview) и смене `is_focused` в `WindowsChanged`;
- `NiriFocusGrab.qml` ловит этот сигнал и вызывает `cleared()`, закрывая launcher/dashboard/session/sidebar и detach-поповеры;
- клик по пустому рабочему столу обрабатывается в `modules/drawers/Interactions.qml` и также закрывает активную панель;
- ESC работает как в оригинале.

### `bin/niri-ipc`

`$NIRI_SOCKET` в сессии может оставаться устаревшим после перезапуска Niri (например при входе в новую сессию в том же логин-менеджере). Хелпер `bin/niri-ipc` ищет живой сокет в `$XDG_RUNTIME_DIR` и запускает `niri` с корректным `NIRI_SOCKET`. Все вызовы Niri из shell идут через него.

## Ограничения / отличия от Hyprland-версии

- Нет Hyprland special workspaces (клик по активному воркспейсу открывает Niri overview как fallback)
- Нет Hyprland window rules/blur/gaps/game-mode применения (game mode — no-op)
- Геометрия окон берётся из `layout` Niri IPC (`tile_pos_in_workspace_view`, `window_size`), но для плавающих окон и точного screen-space позиционирования может отличаться от Hyprland
- Для полноты функционала нужны установленные зависимости оригинального Caelestia shell (Quickshell, caelestia qml plugin, caelestia-cli и т.д.)

## Запуск

Из этой директории:

```bash
qs -p /home/red-dell/Users/Nathan/programming/caelestia-niri/shell
```

Или сделать конфигом quickshell:

```bash
mkdir -p ~/.config/quickshell
ln -sfn /home/red-dell/Users/Nathan/programming/caelestia-niri/shell ~/.config/quickshell/caelestia-niri
qs -c caelestia-niri
```

## Интеграция с Niri

Пример фрагмента для `~/.config/niri/config.kdl` (замени noctalia на caelestia-niri):

```kdl
spawn-at-startup "qs" "-c" "caelestia-niri"

binds {
    Mod+D { spawn "qs" "-c" "caelestia-niri" "ipc" "call" "drawers" "toggle" "launcher"; }
    Mod+S { spawn "qs" "-c" "caelestia-niri" "ipc" "call" "drawers" "toggle" "dashboard"; }
    Mod+A { spawn "qs" "-c" "caelestia-niri" "ipc" "call" "drawers" "toggle" "sidebar"; }
    Mod+X { spawn "qs" "-c" "caelestia-niri" "ipc" "call" "drawers" "toggle" "utilities"; }
    Mod+Shift+E { spawn "qs" "-c" "caelestia-niri" "ipc" "call" "drawers" "toggle" "session"; }

    // Скриншот (area picker caelestia)
    Print { spawn "qs" "-c" "caelestia-niri" "ipc" "call" "picker" "open"; }
}
```

> Названия IPC-таргетов/функций см. в `daemons/Shortcuts.qml` и других `IpcHandler` блоках.

## Что менялось (ключевое)

- `services/Hypr.qml` — переписан с Hyprland backend на Niri backend (`niri msg -j event-stream` + snapshot-команды), добавлен сигнал `focusMovedAway`, геометрия из `layout`
- `bin/niri-ipc` — хелпер поиска живого сокета Niri; все вызовы `niri` в shell используют его
- `components/misc/NiriFocusGrab.qml` — аналог `HyprlandFocusGrab` на событиях Niri IPC
- `modules/drawers/ContentWindow.qml`, `modules/drawers/Interactions.qml`, `modules/bar/popouts/Wrapper.qml` — подключение `NiriFocusGrab` и закрытие по клику вне панели
- Убраны прямые импорты `Quickshell.Hyprland` из затронутых модулей
- Типы `HyprlandMonitor/HyprlandToplevel/HyprlandWorkspace` заменены на `var` в портированных файлах
- `daemons/IdleMonitors.qml` — dpms off/on маппится на `niri msg action power-off-monitors/power-on-monitors`
- `modules/bar/popouts/kblayout/KbLayoutModel.qml` — чтение/переключение раскладки через Niri IPC
- `daemons/GameMode.qml` — no-op на Niri
- `niri/config.kdl`, `session/niri-caelestia-session`, `session/niri-caelestia.desktop` — сессия **Niri (Caelestia)**

## Быстрая проверка

```bash
# проверить, что niri доступен (через хелпер живого сокета)
./bin/niri-ipc msg -j outputs

# запустить shell
qs -p /home/red-dell/Users/Nathan/programming/caelestia-niri/shell
```
