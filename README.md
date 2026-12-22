# Caelestia Shell — Niri port

Порт [caelestia-dots/shell](https://github.com/caelestia-dots/shell) (Quickshell) для композитора [Niri](https://github.com/YaLTeR/niri).

Оригинальный shell жёстко завязан на `Quickshell.Hyprland` (воркспейсы, окна, монитор, клавиатура, dispatch). В этой версии зависимость заменена на shim-сервис `services/Hypr.qml`, который получает данные из `niri msg -j ...` и event-stream Niri, сохраняя (в основном) тот же API для остального QML-кода.

## Что работает

- Бар, виджеты, дашборд/лаунчер/сессия/OSD/notifications (UI Caelestia)
- Воркспейсы Niri (список, активный, занятые, переключение кликом)
- Активное окно / список окон (через Niri IPC)
- Раскладка клавиатуры (чтение/переключение через `niri msg keyboard-layouts` / `switch-layout`)
- IPC shell (`qs ipc ...`) для биндов
- Lock/idle/notifications/audio/brightness/network (не завязаны на Hyprland)

## Ограничения / отличия от Hyprland-версии

- Нет Hyprland special workspaces (клик по активному воркспейсу открывает Niri overview как fallback)
- Нет Hyprland window rules/blur/gaps/game-mode применения (game mode — no-op)
- Геометрия окон (позиция/размер) из Niri IPC не берётся, поэтому preview/area-picker "snap to window" ограничены
- HyprlandFocusGrab заменён на no-op (закрытие по ESC работает; клик-вне может вести себя иначе)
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

- `services/Hypr.qml` — переписан с Hyprland backend на Niri backend (`niri msg -j event-stream` + snapshot-команды)
- Убраны прямые импорты `Quickshell.Hyprland` из затронутых модулей
- Типы `HyprlandMonitor/HyprlandToplevel/HyprlandWorkspace` заменены на `var` в портированных файлах
- `HyprlandFocusGrab` заменён заглушкой
- `daemons/IdleMonitors.qml` — dpms off/on маппится на `niri msg action power-off-monitors/power-on-monitors`
- `modules/bar/popouts/kblayout/KbLayoutModel.qml` — переключение раскладки через Niri
- `daemons/GameMode.qml` — no-op на Niri

## Быстрая проверка

```bash
# проверить, что niri доступен
niri msg -j outputs

# запустить shell
qs -p /home/red-dell/Users/Nathan/programming/caelestia-niri/shell
```
