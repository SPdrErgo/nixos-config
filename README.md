# NixOS 26.05 reference config

[![NixOS](https://img.shields.io/badge/NixOS-26.05-5277C3?logo=nixos&logoColor=white)](https://nixos.org)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

Flake для **NixOS 26.05**: **niri** (Wayland) + **noctalia**, home-manager, Zen Browser, Zed,
Catppuccin/starship, yazi/Thunar, udiskie. Десктопных окружений (KDE/GNOME) нет —
сессия одна, niri.

## Содержание

- [Структура](#структура)
- [Что внутри](#что-внутри)
- [Скрипты](#скрипты)
- [Установка одной командой (NixOS уже установлена)](#установка-одной-командой-nixos-уже-установлена)
- [Minimal ISO: установка одной командой](#minimal-iso-установка-одной-командой)
- [Dual boot с Windows (GRUB)](#dual-boot-с-windows-grub)
- [Установка с нуля (вручную, с ISO)](#установка-с-нуля-вручную-с-iso)
- [SSH](#ssh)
- [Горячие клавиши (niri)](#горячие-клавиши-niri)
- [Обои (noctalia)](#обои-noctalia)
- [Экран входа (ly)](#экран-входа-ly)
- [Обновление системы через git](#обновление-системы-через-git)
- [Бинарные кеши](#бинарные-кеши)
- [Темы](#темы)
- [Офисные пакеты](#офисные-пакеты)
- [WinApps (Windows-приложения)](#winapps-windows-приложения)
- [Офлайн-программы с флешки (`usb-install`)](#офлайн-программы-с-флешки-usb-install)
- [Среды разработки и Steam](#среды-разработки-и-steam)
- [Установка программ вручную](#установка-программ-вручную)
- [Flipper Zero: прошивка, приложения, базы](#flipper-zero-прошивка-приложения-базы)
- [Если при входе в niri просит пароль](#если-при-входе-в-niri-просит-пароль)
- [niri в виртуальной машине](#niri-в-виртуальной-машине)
- [Лицензия](#лицензия)

## Структура

```text
.
├── flake.nix                       # inputs, установщики, nixosConfigurations
├── flake.lock
├── configuration.nix               # система: boot, сеть, niri, pipewire, кеши, GC
├── home.nix                        # пользователь: shell, niri, noctalia, приложения
├── themes.nix                      # палитры тем
├── user.nix                        # имя пользователя по умолчанию
├── assets/
│   ├── wallpapers/                 # обои, которые попадают в git
│   └── wallpapers-local/           # локальные обои (gitignore)
├── modules/
│   ├── home-manager/
│   │   ├── wallpapers.nix          # линкует обои в ~/.config/wallpapers
│   │   └── features/               # flipper, network, usb-install, winapps, noctalia
│   ├── profiles/                   # dev, office, winapps, happ, ctf
│   └── nix-security-box/           # generic, windows, ldap
├── pkgs/                           # happ, zapret-gui
├── scripts/                        # rebuild, theme, caches, install, flipper…
├── docs/
│   └── dual-boot.md                # NixOS + Windows: разделы, ESP, GRUB, проблемы
└── README.md
```

Машино-специфичные файлы в git не попадают: `hardware-configuration.nix`,
`user-local.nix`, `theme-local.nix` и `assets/wallpapers-local/` перечислены в
`.gitignore`.

## Что внутри

| Путь | Назначение |
|---|---|
| `flake.nix` | inputs: nixpkgs 26.05, home-manager, niri-flake, noctalia (cachix), zen-browser; установщики `install` / `install-iso` |
| `configuration.nix` | система: boot, сеть, niri, pipewire, кеши, GC (SSH выключен) |
| `home.nix` | пользователь: zsh/starship/zoxide, niri, noctalia (бар, лаунчер, обои), терминалы, Zen, Zed, yazi/Thunar, udiskie, `nh` |
| `user.nix` | имя пользователя по умолчанию (установщик пишет `user-local.nix`, который этот файл перекрывает) |
| `themes.nix` | палитры тем (catppuccin mocha/latte, everforest, gruvbox, ascii) |
| `assets/wallpapers/` | обои, которые линкуются в `~/.config/wallpapers` |
| `assets/wallpapers-local/` | **не хранится в репозитории** — локальные обои, подхватываются при сборке |
| `modules/home-manager/wallpapers.nix` | объединяет `assets/wallpapers*` и линкует в `~/.config/wallpapers` |
| `modules/home-manager/features/desktop/noctalia.nix` | noctalia: обои, тема из обоев, бар/лаунчер |
| `modules/home-manager/features/usb-install.nix` | ставит `usb-install`, добавляет PATH для офлайн-программ |
| `modules/profiles/office.nix` | LibreOffice, OnlyOffice, шрифты и spellcheck |
| `modules/profiles/winapps.nix` | WinApps: Windows-программы через libvirt + FreeRDP |
| `modules/profiles/dev.nix` | среды разработки: Python, Rust, C/C++ |
| `scripts/usb-install.sh` | офлайн-установка программ с флешки |
| `scripts/pycharm-fetch.sh` | пингует зеркала и качает PyCharm с проверкой hash |
| `starship-catppuccin-powerline.toml` | пресет Starship |
| `hardware-configuration.nix` | **не хранится в репозитории** — генерируется на каждой машине (`nixos-generate-config`) |
| `user-local.nix` | **не хранится в репозитории** — машино-специфичное имя пользователя |
| `theme-local.nix` | **не хранится в репозитории** — выбранная тема (пишется `theme <name>`) |

Пользователь создаётся при установке: имя вводится в установщике и пишется в `user-local.nix`
(по умолчанию `nixos`), группы `wheel`/`networkmanager`, шелл zsh, пароль задаётся там же.
SSH по умолчанию **выключен**.

## Скрипты

Все скрипты лежат плоско в `scripts/`, потому что на них ссылаются абсолютные пути
алиасов (`/etc/nixos/scripts/…`). Логически они делятся на три группы:

| Группа | Скрипт | Назначение |
|---|---|---|
| система | `rebuild.sh` | пересборка через самый быстрый доступный кеш |
| система | `cached-build.sh` | сборка до первого `nixos-rebuild switch` |
| система | `nix-caches.sh` | список/пинг кешей, `--keys` печатает trust-ключи |
| система | `adopt-git.sh` | перевод уже установленной системы на git |
| система | `theme.sh` | выбор темы и пересборка |
| инструменты | `usb-install.sh` | офлайн-установка программ с флешки |
| инструменты | `pycharm-fetch.sh` | скачивание полного PyCharm с проверкой hash |
| Flipper | `flipper-info.sh` | определить прошивку/тег |
| Flipper | `flipper-setup.sh` | разложить `.fap`/базы на SD |
| Flipper | `flipper-aio-flash.sh` | прошить AIO-плату (ESP32) |

## Установка одной командой (NixOS уже установлена)

Если NixOS (в том числе minimal) уже стоит и есть сеть:

```bash
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:SPdrErgo/nixos-config#install
```

Установщик:

- требует, чтобы на машине уже был `/etc/nixos/hardware-configuration.nix`, и **сохраняет его**;
- бэкапит текущий `/etc/nixos` в `/etc/nixos.bak-<дата>`;
- **клонирует** репозиторий в `/etc/nixos` (это git-репозиторий, а не просто копия файлов);
- пишет `user-local.nix` с выбранным именем и отдаёт `/etc/nixos` пользователю, чтобы `git pull`
  работал без sudo;
- делает `nixos-rebuild switch` с уже проверенными бинарными кешами;
- создаёт `~/nixos-config` → `/etc/nixos`, чтобы работали алиасы `rebuild` / `update` / `upgrade`.

## Minimal ISO: установка одной командой

С флешки **NixOS minimal ISO 26.05**, загруженной **в UEFI** (ставится GRUB для UEFI);
поднимите сеть (обычно DHCP сам; иначе `nmtui`).

Два режима:

```bash
# 1) весь диск (всё сотрётся: GPT, ESP 512 MiB + btrfs)
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:SPdrErgo/nixos-config#install-iso -- /dev/vda

# 2) только один раздел (dual boot: Windows и остальные разделы не трогаются)
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:SPdrErgo/nixos-config#install-iso -- /dev/nvme0n1p5
```

Без аргумента установщик покажет `lsblk` и спросит цель. Тип цели определяется сам:
блочное устройство целиком (`TYPE=disk`) или раздел (`TYPE=part`).

Проверить план, ничего не меняя (ничего не монтирует/размонтирует, не спрашивает подтверждение):

```bash
sudo DRY_RUN=1 nix --extra-experimental-features 'nix-command flakes' \
  run github:SPdrErgo/nixos-config#install-iso -- /dev/nvme0n1p5
```

В режиме раздела выполняются только:

```
wipefs -a /dev/nvme0n1p5          # сигнатуры на выбранном разделе
mkfs.btrfs -f -L nixos /dev/nvme0n1p5
mount /dev/nvme0n1p5 /mnt          # + subvolumes @, @home, @nix
mount /dev/nvme0n1p1 /mnt/boot     # существующий ESP, без форматирования
```

`parted` и `mkfs.fat` в этом режиме **не вызываются вообще** — таблица разделов не меняется.

**Минимальная первая установка.** `install-iso` создаёт в `/mnt/etc/nixos` маркер
`install-minimal.nix`; пока он есть, `configuration.nix` держит профили (`dev`, `office`,
`winapps`, `happ`, `ctf`, `ctf.heavy`) и `nix-security-box` выключенными — ставится только
базовый набор (niri/noctalia/home). После успешного `nixos-install` маркер удаляется, поэтому
первый же `rebuild`/`update` докачивает полный набор из кеша. Если полный набор нужен сразу
при установке — удали `/mnt/etc/nixos/install-minimal.nix` перед `nixos-install`.

Скрипт спрашивает:

1. `Type YES to continue` — подтверждение (в режиме раздела показывается текущая разметка диска);
2. в режиме раздела — EFI-раздел (FAT32), который **не форматируется**; по умолчанию
   предлагается первый `vfat` на том же диске;
3. `Encrypt the root partition with LUKS? [y/N]` — шифрование корня (btrfs внутри LUKS2);
4. `Username` — имя пользователя;
5. `Root password` — пароль root (дважды);
6. `Password for <user>` — пароль пользователя (дважды).

Оба пароля применяются в конце установки через `chpasswd` (а не через интерактивный `passwd`
в chroot), поэтому они гарантированно попадают в `/etc/shadow` целевой системы.

Что делает:

- проверяет UEFI и что целевой диск/раздел не смонтирован (защита от затирания live-флешки);
- **режим диска:** новый GPT, ESP 512 MiB, btrfs с subvolumes `@`, `@home`, `@nix`;
- **режим раздела:** `wipefs` только на выбранном разделе, btrfs с теми же subvolumes,
  существующий ESP монтируется в `/boot` как есть (Windows/другие загрузчики остаются);
- `nixos-generate-config` + `nixos-install` с вашим flake;
- перед сборкой проверяет, какие бинарные кеши реально отвечают, и передаёт только их;
- после установки задаёт пароли root и пользователя и делает `/etc/nixos` git-чекаутом.

После установки: `reboot`, вынуть флешку. Требуется публичный репозиторий.

> В режиме диска он будет полностью стёрт. При LUKS пароль спрашивается при каждой загрузке (initrd).

## Dual boot с Windows (GRUB)

В `configuration.nix` включён **GRUB (UEFI)** с `useOSProber = true`, поэтому Windows
попадает в меню загрузки автоматически.

Подготовка:

1. В Windows выключить **Fast Startup**, а если включён **BitLocker** — приостановить его
   (или сохранить recovery key: смена загрузчика может его потребовать).
2. «Управление дисками» → сжать раздел Windows, оставив неразмеченное место.
3. Загрузиться с ISO **в UEFI** и создать там раздел (например `cfdisk`), либо указать
   существующий пустой раздел.

Установка в раздел:

```bash
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:SPdrErgo/nixos-config#install-iso -- /dev/nvme0n1p5
```

- ESP — обычно `/dev/nvme0n1p1` (Windows ESP); он **не форматируется**;
- если ESP меньше 300 MiB — будет предупреждение, а число поколений в меню ограничено
  (`boot.loader.grub.configurationLimit = 5`), чтобы не забить маленький ESP;
- после установки GRUB показывает и NixOS, и Windows.

Если Windows не появился в меню:

```bash
sudo os-prober
sudo nixos-rebuild switch --flake 'path:/etc/nixos#nixos'
```

Если обновление Windows вернуло свою загрузку первой — переставь NixOS первым в UEFI
(BIOS) или через `efibootmgr`.

> Изменение загрузчика может потребовать BitLocker recovery key. Сохрани его заранее.

Подробная пошаговая инструкция (подготовка Windows, создание раздела, ESP, проблемы,
удаление NixOS, ручная установка): [`docs/dual-boot.md`](docs/dual-boot.md).

## Установка с нуля (вручную, с ISO)

1. Загрузиться с NixOS ISO **26.05** в UEFI, подключить сеть.
2. Разметить диск и смонтировать в `/mnt` (например btrfs subvolumes `@`, `home`, `nix` + EFI в `/boot`).
   Если нужен LUKS: `cryptsetup luksFormat /dev/...`, `cryptsetup open ... cryptroot`, дальше
   работать с `/dev/mapper/cryptroot`.
3. Сгенерировать hardware-конфиг:

   ```bash
   nixos-generate-config --root /mnt
   ```

   LUKS-устройство `nixos-generate-config` определит сам и добавит
   `boot.initrd.luks.devices` в `hardware-configuration.nix`.

4. Наложить репозиторий **поверх** `/mnt/etc/nixos`, не затирая сгенерированный hardware-конфиг:

   ```bash
   git clone https://github.com/SPdrErgo/nixos-config /tmp/nixos-config
   cp -a /tmp/nixos-config/. /mnt/etc/nixos/
   ```

   В репозитории нет `hardware-configuration.nix`, поэтому сгенерированный файл останется на месте.

5. Установить:

   ```bash
   nixos-install --flake 'path:/mnt/etc/nixos#nixos'
   ```

6. Задать пароль пользователю (имя — из `/mnt/etc/nixos/user-local.nix`, по умолчанию `nixos`):

   ```bash
   nixos-enter --root /mnt -c 'passwd nixos'
   ```

7. Перезагрузка. Логин-менеджер `ly` запускает сессию **niri**.

## SSH

В этом снимке SSH **выключен**. Чтобы включить, сначала добавьте свой ключ и только потом включайте
сервис (одним rebuild, иначе потеряете доступ):

```nix
users.users.<username>.openssh.authorizedKeys.keys = [
  "ssh-ed25519 AAAA...ваш ключ..."
];
services.openssh = {
  enable = true;
  settings.PasswordAuthentication = false;
  settings.KbdInteractiveAuthentication = false;
  settings.PermitRootLogin = "no";
};
```

## Горячие клавиши (niri)

| Клавиши | Действие |
|---|---|
| `Super+Return` | терминал (`alacritty`) |
| `Super+D` | поиск/меню приложений от noctalia |
| `Super+E` | файловый менеджер (`yazi`) |
| `Super+Shift+B` | панель выбора обоев noctalia |
| `Super+Shift+W` | случайные обои (`noctalia msg wallpaper-random`) |
| `Super+Shift+T` | тёмная/светлая тема noctalia |
| `Super+X` | панель noctalia |
| `Ctrl+Alt+L` | заблокировать (`noctalia msg session lock`) |

## Обои (noctalia)

Обои **лежат в репозитории** (`assets/wallpapers`) и при сборке линкуются в
`~/.config/wallpapers` — ничего не скачивается, установка/пересборка остаются быстрыми.

Noctalia при старте сразу ставит дефолтные обои (`everforest_robin.png`), дальше:

- `Super+Shift+B` — панель выбора обоев;
- `Super+Shift+W` — случайные (`noctalia msg wallpaper-random`);
- `Super+Shift+T` — переключить тёмную/светлую тему;
- автоматическая смена обоев каждые 2 минуты (`wallpaper.automation`);
- палитра самого noctalia строится **из текущих обоев** (`theme.source = "wallpaper"`),
  поэтому смена обоев автоматически меняет цвета бара/панелей/лаунчера.

Поменять/добавить обои:

1. **В репозиторий** (попадёт в git, доступно на всех машинах):

   ```bash
   cp ~/Downloads/*.jpg /etc/nixos/assets/wallpapers/
   cd /etc/nixos && git add assets/wallpapers && \
     git commit -m "wallpapers" && rebuild
   ```

2. **Локально, без git** — положи файлы в `/etc/nixos/assets/wallpapers-local/`
   (папка в `.gitignore`, подхватывается при сборке):

   ```bash
   mkdir -p /etc/nixos/assets/wallpapers-local
   cp ~/Downloads/*.jpg /etc/nixos/assets/wallpapers-local/
   rebuild
   ```

Обе папки объединяются через `symlinkJoin` в `~/.config/wallpapers`, поэтому после `rebuild`
новые файлы сразу видны в панели `Super+Shift+B`, в `wallpaper-random` и в лаунчере
(провайдер `/wall`).

> Внешние банки обоев (например `makccr/wallpapers`, как в референсе) можно добавить
> `pkgs.fetchFromGitHub` в `modules/home-manager/wallpapers.nix`, но это сотни мегабайт
> и заметно медленнее при первой сборке — поэтому по умолчанию их нет.

## Экран входа (ly)

`services.displayManager.ly.settings` включает анимацию **Game of Life** на тёмно-зелёном фоне
(`bg`, `gameoflife_fg`, `border_fg`). Цвета задаются как `0xSSRRGGBB`, как в `res/config.ini` ly.
Если анимация не нужна — уберите блок `settings` из `configuration.nix`.

## Обновление системы через git

После установки `/etc/nixos` — это git-чекаут репозитория (симлинк `~/nixos-config` ведёт на него).
Машино-специфичные `hardware-configuration.nix` и `user-local.nix` добавлены в `.gitignore`,
поэтому `git pull` их не трогает, а пересборка идёт через `path:` (иначе flake не увидел бы
неотслеживаемые файлы).

```bash
cd ~/nixos-config
git pull --ff-only
sudo /etc/nixos/scripts/rebuild.sh
```

Алиасы (zsh):

```bash
rebuild   # sudo /etc/nixos/scripts/rebuild.sh
update    # git pull --ff-only && rebuild
upgrade   # nix flake update --flake /etc/nixos && rebuild
theme     # sudo /etc/nixos/scripts/theme.sh
clean     # sudo nh clean all
```

Свои правки:

```bash
cd ~/nixos-config
$EDITOR configuration.nix
rebuild
git add -A && git commit -m "..." && git push
```

### Перевести уже установленную систему на git

Если NixOS ставилась по старой инструкции (в `/etc/nixos` просто копия файлов, без `.git`), проще
всего просто запустить установщик — он сохранит `hardware-configuration.nix` и имя пользователя:

```bash
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:SPdrErgo/nixos-config#install
```

Либо сделать только git-миграцию, без полного переустановщика (скрипт сначала нужно получить,
в старой копии его ещё нет):

```bash
git clone https://github.com/SPdrErgo/nixos-config /tmp/nixos-config
sudo bash /tmp/nixos-config/scripts/adopt-git.sh
sudo nixos-rebuild switch --flake 'path:/etc/nixos#nixos'
```

Скрипт делает бэкап `/etc/nixos.bak-<дата>`, инициализирует git, забирает `main` с GitHub,
сохраняет `hardware-configuration.nix` и имя пользователя (в `user-local.nix`), выставляет владельца.

## Бинарные кеши

В `configuration.nix` прописаны (по приоритету):

- `https://mirror.yandex.ru/nixos` (основной в РФ)
- `https://cache.nixos.org`
- `https://niri.cachix.org`
- `https://noctalia.cachix.org`
- `https://winapps.cachix.org`
- `https://mirror.sjtu.edu.cn/nix-channels/store` (запасной)

Nix сам переходит к следующему кешу, если предыдущий недоступен. Установщики и
`scripts/rebuild.sh` дополнительно **пингуют кеши, сортируют их по задержке** и
передают Nix самый быстрый первым (с короткими таймаутами и fallback на следующий).
Ключи для `trusted-public-keys` печатает `scripts/nix-caches.sh --keys`.

```bash
./scripts/nix-caches.sh          # список доступных сейчас
./scripts/nix-caches.sh --all    # полный список
```

Это работает для **бинарных кешей** (substituters), откуда Nix берёт готовые пакеты.
Произвольные `fetchurl`-зеркала внутри пакетов Nix по-прежнему перебирает в порядке,
заданном пакетом: глобального пинга для них нет. Для таких source-only/unfree
случаев есть `pycharm-fetch` или локальный файл.

До первого `nixos-rebuild switch` (когда `/etc/nix/nix.conf` ещё не обновлён) можно собрать систему
заранее:

```bash
bash scripts/cached-build.sh
```

Если GitHub недоступен, установщик всё равно поставит систему из локального flake-снапшота и
предупредит; позже достаточно выполнить `git -C /etc/nixos fetch origin && git -C /etc/nixos reset --hard origin/main`.

## Темы

Все цвета лежат в `themes.nix`. Из них собираются:

- alacritty (фон/ANSI/курсор/выделение);
- рамки niri;
- экран входа `ly` (цвета + анимация).

Noctalia использует свою схему: `theme.source = "wallpaper"`, то есть палитра бара/панелей/
лаунчера строится из текущих обоев и меняется вместе с ними. Выбранная локальная тема хранится
в `theme-local.nix` (gitignore), по умолчанию — `catppuccin-mocha`.

```bash
theme                  # текущая тема + список доступных
theme everforest       # переключить и пересобрать
theme ascii            # чёрно-зелёный «фосфор» во всей системе
```

Доступно: `catppuccin-mocha`, `catppuccin-latte`, `everforest`, `gruvbox`, `ascii`.

Тема `ascii` — это чёрный фон и зелёный текст в духе старого терминала: в `ly` вместо
Game of Life включается ASCII-дождь (`animation = "matrix"`), `noctalia` перекрашивается в
чёрно-зелёную палитру, а `cmatrix` есть в системе (алиас `matrix`). Свою тему можно добавить,
скопировав блок в `themes.nix` — главное сохранить все ключи
(bg/fg/selection/…/accent/cursor/lyAnimation).

> `noctalia` при изменениях через GUI пишет их в `~/.config/noctalia/settings.toml`, а он
> загружается последним и перекрывает наш `config.toml`. Если после `theme <name>` цвета не
> поменялись — убери `theme`/`custom_palette` из `settings.toml` (или выбери палитру `Config`
> в настройках noctalia).

> Starship использует фиксированный пресет Catppuccin Powerline, он от темы не зависит.

## Офисные пакеты

`profiles.office.enable = true` ставит **LibreOffice** и **OnlyOffice**
(`onlyoffice-desktopeditors`), русские/английские словари переносов и орфографии, а также
шрифты Liberation/DejaVu/Noto и MS Core Fonts (Times New Roman, Arial,
Courier New и т. д.). OnlyOffice запускается из меню приложений.

## WinApps (Windows-приложения)

WinApps запускает Windows-программы (Microsoft Office, Adobe и т. д.) через
Windows VM в libvirt и FreeRDP — они открываются отдельными окнами Linux.

`profiles.winapps.enable = true` (`modules/profiles/winapps.nix`) добавляет:

- `winapps` и `winapps-launcher`;
- `libvirt`, `virt-manager`, `freerdp3`, `iproute2`, `libnotify`, `dialog`,
  `netcat-openbsd`;
- пользователя в группы `libvirtd` и `kvm`;
- кеш `winapps.cachix.org` в substituters.

После `rebuild`:

1. Создайте Windows VM в `virt-manager` (включите RDP; VM можно назвать `RDPWindows`).
2. При первом `rebuild` файл `~/.config/winapps/winapps.conf` создаётся
   автоматически из шаблона (если его ещё нет). Откройте и заполните
   `RDP_USER`/`RDP_PASS` и параметры VM:

   ```bash
   chmod 600 ~/.config/winapps/winapps.conf
   $EDITOR ~/.config/winapps/winapps.conf
   ```

   Если файла вдруг нет — скопируйте `~/.config/winapps/winapps.conf.example`.

3. Запустите установщик WinApps:

   ```bash
   winapps-setup --user
   # позже, после установки новых программ в Windows:
   winapps-setup --user --add-apps
   ```

4. `winapps windows` — полный RDP-стол, `winapps manual <exe>` — произвольная программа.

> WinApps требует Windows с включённым RDP (Pro/Enterprise; в Home — через
> RDP Wrapper). Для libvirt оставьте `RDP_IP=""` — адрес VM определится сам.

## Офлайн-программы с флешки (`usb-install`)

Ставит программы из заранее подготовленной флешки **без интернета**.

Подготовка (на машине с интернетом):

```bash
usb-install prepare /run/media/$USER/STICK nixpkgs#hello nixpkgs#htop nixpkgs#python3
```

Либо просто положите `*.AppImage`, `*.tar.gz`/`*.tar.xz`/`*.tar.zst` или обычный
исполняемый файл в `<STICK>/office/apps/`.

На офлайн-машине:

```bash
usb-install scan /run/media/$USER/STICK
usb-install install /run/media/$USER/STICK
```

Что делает `install`:

- импортирует замыкания из `<STICK>/office/cache` (`nix copy --from file://... --no-check-sigs`);
- Nix-пакеты добавляет в **отдельный** профиль
  `~/.local/state/nix/profiles/office` (`nix profile add --offline`), не трогая home-manager;
- portable-приложения копирует в `~/.local/share/office/apps`, ссылки кладёт в
  `~/.local/bin`, а `.desktop` — в `~/.local/share/applications`;
- `home.sessionPath` уже добавляет `~/.local/bin` и `office/bin` в PATH после `rebuild`.

Флешка должна быть смонтирована (например, через Thunar или `udisksctl mount`).

> Кеш на флешке не подписан. Используйте только флешки, которые подготовили сами.

## Среды разработки и Steam

Профиль `profiles.dev.enable = true` (`modules/profiles/dev.nix`) ставит:

- **Python**: `pip`, `virtualenv`, `ipython`, `pytest`, `uv`, `ruff`, `pyright`,
  PyCharm (`pycharm-oss` по умолчанию, полный — через `pycharm-fetch`);
- **Rust**: `rustc`, `cargo`, `clippy`, `rustfmt`, `rust-analyzer`, `cargo-watch`, `cargo-edit`;
- **C/C++**: `gcc`, `clang`, `clang-tools`, `cmake`, `ninja`, `make`, `pkg-config`,
  `gdb`, `valgrind`, `autoconf`, `automake`, `libtool`, `bear`, `ccache`.

Steam включён в `configuration.nix`:

```nix
hardware.graphics = {
  enable = true;
  enable32Bit = true;
};
programs.steam.enable = true;
```

`enable32Bit` нужен для Steam/Proton; первый `rebuild` подтянет 32-битные библиотеки.
Steam запускается через XWayland (в конфиге включён `xwayland-satellite`).

### PyCharm и зеркала

JetBrains отвечает **HTTP 451** на `download.jetbrains.com` из некоторых регионов
(export control). Поэтому по умолчанию ставится свободная сборка `pycharm-oss`
(`profiles.dev.pycharm = "oss"`), которой не нужен этот тарбол.

> `pycharm-oss` помечен в nixpkgs как insecure, поэтому он разрешён через
> `permittedInsecurePackages`. Если это неприемлемо — используйте `full` с
> локальным тарболом или `profiles.dev.pycharm = "none"`.

PyCharm ищет системный Python только в `/usr/bin` и `/usr/local/bin`, а не в
профилях NixOS. Поэтому `profiles.dev` создаёт симлинки
`/usr/local/bin/python{,3,3.13}` на `${pkgs.python3}`. После `rebuild`
перезапустите PyCharm — он увидит системный интерпретатор
`/usr/local/bin/python3` и не будет пытаться скачивать свой (ошибка
`Collection is empty`).

Если PyCharm уже успел сохранить сломанное состояние первого запуска:

```bash
rm -rf ~/.config/JetBrains/PyCharmCE2025.3 ~/.cache/JetBrains/PyCharmCE2025.3
```

(каталог может называться иначе для полного PyCharm).

Для полного PyCharm есть `pycharm-fetch`: он пингует зеркала, выбирает самый
быстрый ответ, качает и сверяет SHA-256 с хешем из nixpkgs.

```bash
pycharm-fetch
# или через прокси/VPN:
HTTPS_PROXY=http://127.0.0.1:8080 pycharm-fetch
# или свой тарбол, скачанный вручную:
pycharm-fetch --local ~/Downloads/pycharm-2026.2.4.tar.gz
```

Дополнительные зеркала:
```bash
PYCHARM_MIRRORS="https://my.mirror/pycharm-2026.2.4.tar.gz" pycharm-fetch
pycharm-fetch --url https://another.mirror/pycharm-2026.2.4.tar.gz
```

После успешной проверки включите полный PyCharm:
```nix
profiles.dev.pycharm = "full";
profiles.dev.pycharmSrc = /etc/nixos/pycharm-src.tar.gz;
```

и выполните `rebuild`. Файл `pycharm-src.tar.gz` добавлен в `.gitignore`.

## Установка программ вручную

Есть три способа.

**1. Запустить без установки** (быстро проверить):

```bash
nix run nixpkgs#qFlipper
nix shell nixpkgs#qFlipper      # временный shell с программой
```

**2. Императивно в свой профиль** (сразу, но не декларативно):

```bash
nix profile install nixpkgs#qFlipper
nix profile list
nix profile upgrade qFlipper     # обновить
nix profile remove qFlipper      # удалить
```

После этого бинарник обычно в `~/.nix-profile/bin`, `.desktop` — в
`~/.nix-profile/share/applications`. При следующем `rebuild` home-manager может
пересобрать профиль, поэтому для постоянной установки лучше способ 3.

**3. Декларативно** (рекомендуется):

```nix
# configuration.nix — для всех пользователей
environment.systemPackages = with pkgs; [
  qFlipper
];

# или home.nix — только для себя
home.packages = with pkgs; [
  qFlipper
];
```

Затем `rebuild`. Программа появится в `/run/current-system/sw/bin` и в меню.
Удаление — убрать строку и снова `rebuild`.

Поиск пакета:

```bash
nix search nixpkgs qflipper
nix search nixpkgs "flipper"
```

Если пакет несвободный, нужен `nixpkgs.config.allowUnfree = true` (в этом
конфиге уже включён). Офлайн-установка с флешки — `usb-install` (см. выше).
Python-пакеты ставьте в venv (`python3 -m venv .venv`), Rust — через `cargo`,
C/C++ — через системные пакеты/`nix shell`.

## Flipper Zero: прошивка, приложения, базы

Версия прошивки определяется автоматически из лога qFlipper
(`~/.local/share/qFlipper/*.txt`) или через `flipper-info` (USB-порт должен
быть свободен, qFlipper лучше закрыть). Приложения `.fap` ставятся **только**
из релиза, совпадающего с прошивкой, иначе будет несовместимый API.

```bash
flipper-info                 # XFW-0053, mntm-012, unlshd-095, ...
flipper-setup --detect       # только показать тег
flipper-setup --sd /run/media/$USER/FLIPPER_SD
```

`flipper-setup`:

- берёт `apps/`, `asset_packs/`, `dolphin/`, `apps_data/` из релиза, точно
  соответствующего прошивке;
- добавляет полную базу IR (`Lucaslhm/Flipper-IRDB`, ~9k файлов);
- добавляет Sub-GHz базу (`Full_Flipper_Database`, ~13k `.sub`);
- складывает ESP32-прошивку AIO-платы в `aio/`;
- без `--sd` собирает всё в `~/flipper-pack/<тег>`, откуда можно скопировать
  на SD вручную (или через файловый менеджер qFlipper).

Если карта не подключена к ПК, вставьте SD Flipper в картридер, смонтируйте
и повторите с `--sd`. Не путайте с другими SD-картами: скрипт проверяет
наличие `apps/` (или используйте `--force` для чистой карты).

Для поиска жучков/камер в наборе XFW-0053 есть:

- `apps/WiFi/esp32_wifi_marauder.fap` — WiFi/BLE Marauder через AIO ESP32;
- `apps/GPIO/camera_suite.fap`, `mayhem_camera.fap` — камеры/датчики;
- `apps/GPIO/nrf24scan.fap`, `nrf24sniff.fap`, `nrf24channelscanner.fap` —
  2.4 ГГц (NRF24);
- `apps/Sub-GHz/spectrum_analyzer.fap`, `subghz_bruteforcer.fap` — Sub-GHz;
- `apps/Infrared/ir_scope.fap`, `ir_remote.fap` — ИК.

### AIO Board V1.4

Плата 3-в-1: ESP32-S2 (WiFi), NRF24 (2.4 ГГц), CC1101 (Sub-GHz).
Прошивка платы ставится отдельно от Flipper:

1. Переключатель платы — в среднее положение.
2. Зажать `BT/BOOT`, подключить USB-C платы к ПК (зелёный LED).
3. `flipper-aio-flash --yes` (или `--list`, чтобы увидеть порт).
4. После прошивки: красный режим — NRF24, зелёный — WiFi/Marauder,
   синий — CC1101.

Прошивка платы — Marauder 0.13.8 (ESP32-S2), файлы уже лежат в
`~/flipper-pack/<тег>/aio`. Flipper-приложение Marauder — из того же
релиза прошивки, поэтому версии согласованы.

> Используйте только для своих устройств и в рамках закона о радиочастотах.
> Не включайте джаммеры и не перехватывайте чужие сигналы.

## Если при входе в niri просит пароль

Это polkit. Самый частый виновник — `udiskie`: он пытается примонтировать внутренний или
зашифрованный раздел, а udisks2 на это требует аутентификацию. В конфиге теперь:

- `services.udiskie.automount = false` — при входе ничего не монтируется само;
- правило polkit для группы `wheel` — ручное монтирование через udisks2/Thunar и разблокировка
  LUKS-разделов идут без пароля.

Посмотреть, кто именно просил пароль:

```bash
journalctl -b --no-pager -g 'polkit|Authentication' | tail -40
```

## niri в виртуальной машине

niri требует GPU с EGL/GBM и **не умеет software-рендеринг**. В QEMU нужен virtio-gpu с 3D:

- видео: `<model type='virtio' heads='1' primary='yes'><acceleration accel3d='yes'/></model>`
- SPICE: только через **unix socket** с `<gl enable='yes'/>`. QEMU 11 + spice 0.16 падает при
  `gl=on` через TCP (`invalid video codec` — отсутствует gstreamer-энкодер).
- virt-manager 5.1 не умеет SPICE over unix socket; консоль открывается через
  `spicy --uri spice+unix:///var/lib/libvirt/qemu/spice-nixos.sock` (нужен доступ к сокету,
  например группа `libvirt-qemu`).

Проверка в госте: должен существовать `/dev/dri/renderD128`.

## Лицензия

[MIT](LICENSE) — используйте, изменяйте и распространяйте свободно.
