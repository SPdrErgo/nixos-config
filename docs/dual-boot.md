# Dual boot: NixOS + Windows (GRUB)

Пошаговая инструкция, как поставить NixOS **рядом с Windows**, не стирая диск.
Используется режим установки в существующий раздел: стирается только выбранный раздел,
EFI-раздел (ESP) переиспользуется, Windows остаётся на месте.

> [!WARNING]
> Любые манипуляции с разделами и загрузчиком могут привести к потере данных.
> Сделай бэкап важного. Если включён BitLocker — сохрани recovery key.

---

## Что получится

- Windows и её загрузчик не тронуты;
- NixOS живёт в отдельном btrfs-разделе;
- GRUB (UEFI) показывает в меню и NixOS, и Windows (через `os-prober`);
- EFI-раздел общий, но **не форматируется**.

---

## Требования

| Что | Значение |
|---|---|
| Прошивка | UEFI (не Legacy/CSM) |
| ESP | FAT32, желательно ≥ 300 MiB (обычно `/dev/nvme0n1p1`) |
| Свободное место | ≥ 30 GiB (лучше 60+) |
| ISO | NixOS minimal 26.05, записанный в UEFI-режиме |

Проверить ESP в Windows: `diskpart` → `list vol` (раздел FAT32, обычно 100–500 MiB).

---

## Шаг 1. Подготовка Windows

1. **Fast Startup** выключить:
   `Панель управления → Электропитание → Действия кнопок питания → Выключить быстрый запуск`.
2. **BitLocker**: если включён — приостановить (`manage-bde -protectors -disable C: -rebootcount 1`)
   или как минимум сохранить recovery key. Смена загрузчика может его запросить.
3. **Сжать раздел**:
   «Управление дисками» → правой кнопкой по диску C: → «Сжать том» → оставить неразмеченное место.
4. Перезагрузиться в Windows ещё раз и выключить полностью (`shutdown /s /t 0`), не «гибернация».

---

## Шаг 2. Создать раздел под NixOS

Загрузиться с ISO **в UEFI** (в boot-menu выбрать пункт с `UEFI:`), затем:

```bash
lsblk -o NAME,SIZE,FSTYPE,PARTTYPENAME
cfdisk /dev/nvme0n1
```

Создать из свободного места новый раздел (тип Linux filesystem), например `/dev/nvme0n1p5`.
Форматировать не нужно — установщик сделает btrfs сам.

> Не меняй существующие разделы: ESP (обычно `p1`) и Windows (`p3`/`p4`) должны остаться как есть.

---

## Шаг 3. Установка в раздел

```bash
sudo nix --extra-experimental-features 'nix-command flakes' \
  run github:SPdrErgo/nixos-config#install-iso -- /dev/nvme0n1p5
```

Установщик:

1. покажет разметку диска и попросит `YES`;
2. спросит EFI-раздел — укажи **Windows ESP** (по умолчанию предлагается первый `vfat`
   на этом диске), он **не будет форматироваться**;
3. спросит LUKS (можно `n`), имя пользователя и два пароля;
4. сотрёт **только** `/dev/nvme0n1p5` (`wipefs`), создаст btrfs + subvolumes `@`, `@home`, `@nix`;
5. смонтирует ESP в `/boot`, поставит систему и GRUB;
6. `os-prober` добавит Windows в меню GRUB.

Проверки, которые скрипт делает до стирания:

- ESP существует и имеет тип `vfat`;
- ESP ≠ корневой раздел;
- целевой раздел и диск не смонтированы (защита от затирания live-флешки);
- предупреждение, если ESP меньше 300 MiB;
- тип цели должен быть строго `disk` или `part`, иначе установка отказывается работать.

### Что именно выполняется

| Режим диска | Режим раздела |
|---|---|
| `wipefs -a /dev/nvme0n1` | `wipefs -a /dev/nvme0n1p5` |
| `parted ... mklabel gpt` | — (`parted` не запускается) |
| `parted ... mkpart ESP` | — |
| `parted ... mkpart root` | — |
| `mkfs.fat -F 32 <esp>` | — (ESP не форматируется) |
| `mkfs.btrfs -f <root>` | `mkfs.btrfs -f /dev/nvme0n1p5` |
| `mount <esp> /mnt/boot` | `mount <esp> /mnt/boot` (как есть) |

Предпросмотр без изменений (read-only: ничего не монтирует, не размонтирует
`/mnt` и не спрашивает пароли):

```bash
sudo DRY_RUN=1 nix --extra-experimental-features 'nix-command flakes' \
  run github:SPdrErgo/nixos-config#install-iso -- /dev/nvme0n1p5
```

---

## Шаг 4. Первая загрузка

```bash
reboot
```

Вынуть флешку. В меню GRUB:

- `NixOS` — обычная загрузка;
- `NixOS ( generation ... )` — предыдущие поколения;
- `Windows Boot Manager (...)` — Windows.

Если Windows в меню нет — см. «Проблемы».

---

## Как это устроено в конфиге

`configuration.nix`:

```nix
boot.loader.grub = {
  enable = true;
  device = "nodev";          # UEFI: установка в ESP, без MBR
  efiSupport = true;
  useOSProber = true;        # подхватывает Windows при каждой пересборке
  configurationLimit = 5;    # ограничить число поколений в меню
};
boot.loader.efi.canTouchEfiVariables = true;
```

- GRUB ставится в `EFI/nixos/`, запись `EFI/Microsoft/Boot/bootmgfw.efi` не трогается;
- `os-prober` запускается при каждой пересборке (`nixos-rebuild`, `update`);
- при LUKS пароль спрашивается в initrd уже после выбора NixOS в меню GRUB.

---

## ESP и место

Общий ESP с Windows часто всего 100 MiB. Чтобы он не забился:

- `configurationLimit = 5` ограничивает число пунктов в меню;
- старые поколения чистятся `nix.gc` (в конфиге — еженедельно, `--delete-older-than 14d`);
- принудительно: `clean` (алиас `nh clean all`) или `sudo nix-collect-garbage -d`.

Если ESP уже почти полон — в первую очередь почистить старые поколения.

---

## Проблемы и решения

| Симптом | Что делать |
|---|---|
| Windows нет в меню GRUB | `sudo os-prober` → `rebuild`; проверить, что ESP смонтирован в `/boot` |
| Windows обновление вернуло свою загрузку первой | переставить NixOS первым в UEFI/BIOS или `sudo efibootmgr -o ...` |
| GRUB не видит Windows из-за BitLocker | Windows Boot Manager всё равно на ESP; обновить `os-prober`, проверить `ls /boot/EFI/Microsoft` |
| BitLocker просит recovery key | ввести ключ из аккаунта Microsoft / сохранённый; при смене загрузчика это ожидаемо |
| «Not a block device» | указан не раздел, а, например, `/dev/nvme0n1p5` с опечаткой |
| «is not FAT32» | выбран не ESP; посмотреть `lsblk -o NAME,SIZE,FSTYPE` |
| Установка упала на загрузчике | проверить, что ISO загружен в UEFI (`[ -d /sys/firmware/efi ]`) и ESP смонтирован |
| Мало места на ESP | уменьшить `configurationLimit`, почистить поколения |

Логи установки GRUB при пересборке:

```bash
sudo nixos-rebuild switch --flake 'path:/etc/nixos#nixos' --show-trace
```

---

## Удалить NixOS и вернуть всё как было

1. Загрузиться в Windows.
2. `diskmgmt.msc` → удалить раздел с NixOS, расширить Windows при желании.
3. Удалить EFI-запись NixOS:
   ```powershell
   bcdedit /enum firmware
   # найти запись NixOS/GRUB и удалить:
   bcdedit /delete "{identifier}"
   ```
   или из-под Linux: `efibootmgr -b <N> -B`.
4. Удалить файлы `EFI/nixos` и `EFI/BOOT/grubx64.efi` с ESP (если ставились).

---

## Ручная установка (без установщика)

Если хочется всё руками, схема та же, что делает скрипт:

```bash
# 1. раздел под корень (например /dev/nvme0n1p5), ESP — /dev/nvme0n1p1
wipefs -a /dev/nvme0n1p5
mkfs.btrfs -f -L nixos /dev/nvme0n1p5

mount /dev/nvme0n1p5 /mnt
btrfs subvolume create /mnt/@ /mnt/@home /mnt/@nix
umount /mnt

opts="compress=zstd,noatime"
mount -o "$opts,subvol=@" /dev/nvme0n1p5 /mnt
mkdir -p /mnt/home /mnt/nix /mnt/boot
mount -o "$opts,subvol=@home" /dev/nvme0n1p5 /mnt/home
mount -o "$opts,subvol=@nix"  /dev/nvme0n1p5 /mnt/nix
mount /dev/nvme0n1p1 /mnt/boot        # существующий ESP, НЕ форматировать

# 2. конфиг
nixos-generate-config --root /mnt
git clone https://github.com/SPdrErgo/nixos-config /tmp/nixos-config
cp -a /tmp/nixos-config/. /mnt/etc/nixos/
printf '{ username = "%s"; }\n' "$USER" > /mnt/etc/nixos/user-local.nix

# 3. установка (path: обязателен)
nixos-install --flake 'path:/mnt/etc/nixos#nixos' --no-root-password --no-channel-copy

# 4. пароли (chpasswd читает stdin, tty не нужен)
printf 'root:%s\n%s:%s\n' "$ROOTPASS" "$USER" "$USERPASS" > /mnt/root/pw
chmod 600 /mnt/root/pw
nixos-enter --root /mnt -c 'chpasswd < /root/pw'
rm -f /mnt/root/pw
```

После — `umount -R /mnt`, `reboot`.

---

## Коротко

```bash
# в Windows: fast startup off, BitLocker off/save key, shrink C:
# с ISO (UEFI): создать раздел
... #install-iso -- /dev/nvme0n1p5
# ESP = существующий Windows ESP (не форматируется)
# после загрузки: Windows уже в меню GRUB
```
