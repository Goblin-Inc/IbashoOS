<div align="center">

<img src="docs/assets/banner.svg" alt="居場所 · IbashoOS (Komorebi)" width="100%" />

<br />

**Спокойный дистрибутив на базе Arch Linux с системными утилитами на C11, безопасным дуалбутом рядом с Windows и единой средой Hyprland + QuickShell в японской эстетике ваби-саби.**

[![Release](https://img.shields.io/badge/release-v0.2.0--komorebi-a7c080?style=flat-square)](https://github.com/Goblin-Inc/IbashoOS/releases)
[![Base](https://img.shields.io/badge/base-Arch%20Linux%20(linux--lts)-dbbc7f?style=flat-square)](profiles/00-base.list)
[![Compositor](https://img.shields.io/badge/compositor-Hyprland%200.57%2B%20Lua-83c092?style=flat-square)](configs/hypr/hyprland.lua)
[![Shell](https://img.shields.io/badge/shell-QuickShell%20%2B%20Foot%20%2B%20Fish-d699b6?style=flat-square)](configs/quickshell/shell.qml)
[![Tools](https://img.shields.io/badge/tools-C11%20(%2DWerror)-e69875?style=flat-square)](tools/)
[![Tests](https://img.shields.io/badge/tests-90%20passing-a7c080?style=flat-square)](#3-запуск-автотестов)
[![License](https://img.shields.io/badge/license-MIT-8f998e?style=flat-square)](LICENSE)

[English](README.md) · **Русский** · [Скачать LiveCD ISO (Releases)](https://github.com/Goblin-Inc/IbashoOS/releases)

<br />

*居場所 (Ibasho) — «место, где чувствуешь себя дома».*  
*木漏れ日 (Komorebi) — «солнечный свет, пробивающийся сквозь листву».*

</div>

---

## Скриншоты

<p align="center">
  <img src="docs/screenshots/desktop-status.jpg" alt="IbashoOS Komorebi Desktop & ibasho-ctl" width="92%" />
  <br />
  <sub><b>Рабочий стол Komorebi Flow</b> — единая полупрозрачная верхняя панель QuickShell (воркспейсы иероглифами, нативный System Tray, Control Center) и <code>ibasho-ctl</code> поверх обоев Engawa.</sub>
</p>

<details>
<summary><b>Ещё скриншоты: детектор железа и интерактивный установщик с дуалбутом</b></summary>
<br />
<p align="center">
  <img src="docs/screenshots/hardware-probe.jpg" alt="ibasho-hw hardware probe" width="88%" />
  <br />
  <sub><code>ibasho-hw --scan</code> — детектор железа и планировщик драйверов на C11 (CPU, RAM/ZRAM, форм-фактор, архитектура GPU, профиль VRAM).</sub>
</p>
<br />
<p align="center">
  <img src="docs/screenshots/installer-wizard.jpg" alt="IbashoOS Interactive Installer" width="88%" />
  <br />
  <sub><code>ibasho-install</code> — удобный выбор дисков и разделов, режим входа, переключатель раскладки и выбор часового пояса.</sub>
</p>
</details>

---

## Почему IbashoOS?

IbashoOS объединяет **гибкость Arch Linux** и **надёжность «из коробки»** — без сломанных драйверов, затёртой Windows и разрозненных скриптов кастомизации.

- **Умный детектор железа на C11 (`ibasho-hw`):**
  - Автоматически определяет микрокод процессора (`intel-ucode` / `amd-ucode`), размер RAM/ZRAM, виртуальную машину (VirtualBox / VMware / QEMU / Hyper-V), форм-фактор (`laptop` / `desktop` с фильтрацией ИБП и беспроводной периферии) и точную PCI-архитектуру видеокарты.
  - **Защита Maxwell / Pascal:** в основном репозитории Arch пакеты `nvidia` / `nvidia-open` перестали поддерживать карты до Turing. На видеокартах вроде **NVIDIA GTX 960 (GM206)** `ibasho-hw` жёстко блокирует конфликтующие `nvidia-open` / `nvidia-utils` и предлагает либо **`nvidia-580xx-dkms` + `linux-lts`** (полные частоты и FPS в играх), либо чистый open-source стек **`mesa` + `vulkan-nouveau`**.
- **Единый рабочий стол «Flow» в эстетике ваби-саби (Hyprland 0.57+ Lua + QuickShell):**
  - Цельная полупрозрачная верхняя панель в палитре Everforest / Warm Cedar: воркспейсы иероглифами (`一 二 三 四 五`), нативный **System Tray**, прокручиваемый **App Launcher**, адаптированный под ноутбуки **Control Center** (Wi-Fi, Bluetooth, ползунки громкости и яркости, профили питания Eco/Balanced/Performance, авто-скрытие индикатора батареи на ПК), **меню питания** и нижняя плавающая **OSD-капсула**.
  - **Самовосстанавливающаяся панель:** QuickShell работает через `systemd --user` (`ibasho-shell.service`, `Restart=always`) — даже при сбое или перезапуске панель поднимается сама за секунду.
  - Из коробки настроены **Foot + Fish**, **Dolphin** (починенная тёмная тема Qt6, превью и ассоциации `kbuildsycoca6` «Открыть с помощью»), **Mako**, **Hyprlock** и **Hypridle** (нативное пробуждение DPMS в Hyprland 0.57+ Lua).
- **Безопасный дуалбут и откаты системы:**
  - `ext4` + `GRUB` (с включённым `os-prober`) + преднастроенный **Timeshift** и команда **`ibasho-ctl snap restore`** (по умолчанию сохраняет загрузчик UEFI/Windows через `--skip-grub`).
  - Установщик явно помечает разделы Windows (NTFS / BitLocker / MSR / WinRE) как **`[WINDOWS — PROTECTED]`**, проверяет точный размер корня (`>= 20 GiB` для Desktop / `>= 10 GiB` для Base) и в режиме read-only проверяет существующий Windows EFI-раздел на наличие минимум **`15 MiB` свободного места** *до* любых изменений на диске.
  - Опциональное автоподключение дополнительных дисков с данными/играми по `UUID` с флагами **`nofail,x-systemd.device-timeout=5s`** (NTFS через `ntfs3` или `ext4`).
- **Графический LiveCD полностью в оперативной памяти (`archiso`):**
  - Загружается по UEFI сразу в готовый рабочий стол Hyprland + QuickShell + обои Engawa с Firefox, Dolphin, звуком PipeWire, NetworkManager и интерактивным установщиком.
  - **Работает целиком из RAM:** после загрузки **флешку можно спокойно вынуть из ПК или ноутбука** — система со всей кастомизацией продолжит работать в оперативной памяти (в режиме LiveCD занимает **~4 GiB RAM**).

---

## Базовые утилиты на C11

Обе системные утилиты написаны на строгом переносимом **C11** (`-std=c11 -O2 -Wall -Wextra -Wpedantic -Werror`, ноль внешних зависимостей) и покрыты автотестами.

### `ibasho-hw` — детектор железа и планировщик драйверов
```bash
ibasho-hw --scan                   # Понятный отчёт по железу и плану драйверов
ibasho-hw --emit-env               # Переменные IBASHO_* для shell-скриптов
ibasho-hw --emit-json              # Структурированный JSON-отчёт
ibasho-hw --nvidia-mode legacy     # Maxwell/Pascal: nvidia-580xx-dkms + linux-lts
ibasho-hw --nvidia-mode open       # Чистый open-source: mesa + vulkan-nouveau
```

### `ibasho-ctl` — управление системой и безопасный откат
```bash
ibasho-ctl status                  # ОС, ядро, RAM/ZRAM, форм-фактор, стек GPU, UFW, сервисы
ibasho-ctl doctor                  # 8-пунктовый аудит здоровья и проверка Maxwell/Pascal
ibasho-ctl update [--dry-run]      # Авто-снапшот Timeshift -> pacman -Syu -> yay -Sua
ibasho-ctl snap list               # Список снапшотов Timeshift
ibasho-ctl snap create "заметка"   # Создать ручной снапшот Timeshift
ibasho-ctl snap restore [имя]      # Безопасный откат (fork/execvp, не ломает дуалбут-GRUB)
ibasho-ctl profile cozy-full       # Профиль Hyprland: cozy-full | cozy-lite | vm-safe
ibasho-ctl reload                  # Перезагрузить конфиг Hyprland и сервис QuickShell
ibasho-ctl wall                    # Переключить японские FullHD-обои (swaybg)
```

---

## Модульные профили ПО

| Профиль | Файл | Состав |
| :--- | :--- | :--- |
| **Base** | [`00-base.list`](profiles/00-base.list) | `linux-lts`, GRUB + `os-prober`, `ntfs-3g`, NetworkManager, PipeWire + WirePlumber + `rtkit`, UFW, `zram-generator`, Timeshift, Foot + Fish, шрифты CJK и Nerd |
| **Desktop** | [`10-hyprland.list`](profiles/10-hyprland.list) | Hyprland, QuickShell, `swaybg`, `mako`, `fuzzel`, `hyprlock`, `hypridle`, `greetd` + `tuigreet`, Dolphin + `kio-extras` + `archlinux-xdg-menu`, `qt6ct`, `upower`, `power-profiles-daemon`, Bluetooth |
| **Apps** | [`20-apps.list`](profiles/20-apps.list) + [AUR](profiles/20-apps.aur.list) | Firefox, Telegram, MPV, Ark, imv, Okular, **Vesktop** (AUR) |
| **Dev** | [`30-dev.list`](profiles/30-dev.list) + [AUR](profiles/30-dev.aur.list) | GCC, Clang, NASM, GDB, CMake, Ninja, Python, Node.js, Vim, Nano, **VS Code** и **Antigravity** (AUR) |
| **Gaming** | [`40-gaming.list`](profiles/40-gaming.list) + [AUR](profiles/40-gaming.aur.list) | Steam (`[multilib]`), `ttf-liberation`, PrismLauncher, Gamemode, MangoHud, Gamescope, Wine Staging, Lutris, **ProtonUp-Qt** (AUR) |

---

## Горячие клавиши по умолчанию

| Комбинация | Действие |
| :--- | :--- |
| `Super + Return` | Открыть терминал (`foot` + `fish`) |
| `Super + D` / `Super + Space` | Открыть App Launcher (QuickShell) |
| `Super + N` | Открыть Control Center (Wi-Fi, Bluetooth, звук, яркость, питание) |
| `Super + Escape` | Открыть меню питания (Lock / Logout / Reboot / Shutdown) |
| `Super + W` | Сменить японские обои (`swaybg`) |
| `Super + E` / `Super + B` | Файловый менеджер (`dolphin`) / Браузер (`firefox`) |
| `Super + Shift + S` / `Print` | Скриншот области / всего экрана → буфер обмена + `~/Pictures/Screenshots` |
| `Super + C` | История буфера обмена (`cliphist` + `fuzzel`) |
| `Super + L` | Заблокировать экран (`hyprlock`) |
| `Super + Q` / `V` / `F` | Закрыть окно / Плавающий режим / Полный экран |
| `Super + 1..0` | Переключить воркспейс (`一..五` + 6–10) |
| `Super + Shift + R` | Перезагрузить Hyprland и перезапустить QuickShell |
| `Alt + Shift` *(настраивается)* | Переключение раскладки (`EN` / `RU`) |
| `Свайп 3 пальцами` *(ноутбуки)* | Горизонтальное переключение воркспейсов |

---

## Системные требования и проверенное железо

### Требования
- **Архитектура и прошивка:** `x86_64` с загрузкой в режиме **UEFI** (Secure Boot отключён)
- **Оперативная память (RAM):**
  - **Режим LiveCD:** рекомендуется **8 GiB RAM** — образ полностью загружается в память и занимает **~4 GiB**, благодаря чему флешку можно безопасно вынуть сразу после запуска
  - **Установленная система:** от `4 GiB` (`8 GiB+` рекомендуется для комфортной работы с приложениями)
- **Место на диске:** от `20 GiB` для Desktop / Full (от `10 GiB` для Minimal Base)

### Проверенное железо и статус

| Устройство | Конфигурация | Статус |
| :--- | :--- | :--- |
| **Десктоп ПК** | Intel Core i5-6600K · NVIDIA GTX 960 (2 GB, Maxwell) · 16 GiB RAM | LiveCD UEFI проверен — плавный Hyprland, корректный детект Maxwell в `ibasho-hw` |
| **Ноутбук** | AMD Athlon Silver 7120U · Radeon 610M · 8 GiB DDR4 | LiveCD UEFI проверен — Wi-Fi, звук PipeWire, ноутбучный Control Center, плавная работа |
| **VirtualBox (UEFI)** | Виртуальная машина | LiveCD + полная чистая установка проверены целиком |
| **Дуалбут с Windows** | Режим 2 (рядом с Windows NTFS + EFI) | Проверен **16 loopback-тестами защиты дисков** (`[WINDOWS — PROTECTED]`, проверка места в EFI); живой тест на реальном железе рядом с Windows — следующий шаг |

---

## Установка и сборка ISO

### 1. Скачивание и запуск графического LiveCD
Скачай актуальный `ibasho-os-0.2.0-komorebi-x86_64.iso` и файл контрольной суммы со страницы [**GitHub Releases**](https://github.com/Goblin-Inc/IbashoOS/releases), проверь хеш и запиши образ на флешку (Ventoy, `dd` или Rufus в **DD-режиме**):

```bash
sha256sum -c ibasho-os-0.2.0-komorebi-x86_64.iso.sha256
```

Загрузись в режиме **UEFI**. После появления рабочего стола Komorebi вся живая сессия уже находится в RAM (флешку можно вытащить). Запусти **Install IbashoOS** из меню приложений или в терминале:

```bash
sudo ibasho-install
```

Интерактивный мастер пошагово проведёт через:
1. Определение железа и выбор стратегии драйверов для Maxwell/Pascal (если обнаружены)
2. Выбор профиля (`Full`, `Desktop` или `Minimal Base`) и опциональную установку AUR (`--with-aur` / `--no-aur`)
3. **Режим 1 (Чистая установка на диск)** или **Режим 2 (Безопасный дуалбут рядом с Windows)** с пометкой `[WINDOWS — PROTECTED]` и проверкой размера/EFI
4. Опциональное автомонтирование доп. дисков с данными (`UUID` + `nofail`)
5. Режим входа (`tuigreet` или автологин), переключение раскладки EN/RU, учётку и поиск часового пояса

### 2. Самостоятельная сборка LiveCD ISO
На любой машине с Arch Linux / IbashoOS (`x86_64`) и установленным `archiso`:

```bash
sudo pacman -S --needed archiso base-devel
git clone https://github.com/Goblin-Inc/IbashoOS.git
cd IbashoOS
sudo bash iso/build-iso.sh ./out
```

Готовый `.iso` и файл `.sha256` появятся в `./out/`.

### 3. Запуск автотестов
```bash
make -C tools/ibasho-hw test                      # 51 тест детектора железа, ноутбуков, ИБП и GPU
make -C tools/ibasho-ctl test                     # 23 теста CLI, профилей, перезагрузки и отката
sudo bash installer/tests/test_disk_guards.sh     # 16 loopback-тестов защиты Windows/EFI и размеров разделов
```

---

## Структура проекта

```text
ibasho-os/
├── tools/
│   ├── ibasho-hw/          # Детектор железа, форм-фактора и драйверов на C11 (51 тест)
│   └── ibasho-ctl/         # Управление системой, doctor, update, профили и откат на C11 (23 теста)
├── profiles/               # Модульные списки пакетов Arch + AUR (base, hyprland, apps, dev, gaming)
├── configs/
│   ├── hypr/               # Нативный конфиг Hyprland 0.57+ Lua, сессия, обои, hyprlock, hypridle
│   ├── quickshell/         # Панель Flow, System Tray, Launcher, Control Center, Power и OSD
│   ├── systemd-user/       # Сторожевой сервис автоподнятия ibasho-shell.service
│   ├── foot/ fish/ fastfetch/ fuzzel/ mako/ dolphin/ qt-gtk/ greetd/ system/
├── installer/
│   ├── lib/                # common.sh и disk.sh (парсер lsblk -P, защита Windows/EFI/размеров)
│   ├── ibasho-install-wizard.sh
│   ├── ibasho-install.sh
│   ├── chroot-setup.sh
│   ├── setup-desktop.sh
│   ├── install-aur.sh
│   └── tests/              # Набор loopback-тестов безопасности дисков (16 тестов)
├── iso/                    # Сборка графического LiveCD через archiso
├── scripts/                # Вспомогательные скрипты разработки под VirtualBox
└── docs/
    ├── assets/             # SVG-баннер в стиле японской бумаги васи
    └── screenshots/        # Скриншоты системы
```

---

## Лицензия

Распространяется по лицензии [MIT](LICENSE).
