# NanoArch Linux

Лёгкий live-дистрибутив на базе Arch Linux с рабочим столом **LXQt** для запуска
с USB-флешки. Сессия автоматически сохраняется между перезагрузками, а в простое
флешка не используется вообще: изменения живут в RAM (tmpfs), а раздел с
сохранённой сессией монтируется только на время сохранения.

- Ядро/база: Arch Linux x86_64, `archiso` 92, загрузка **BIOS (syslinux)** и **UEFI (GRUB)**.
- Рабочий стол: LXQt (X11, Openbox), тёмная тема, терминал `kitty`, `fastfetch`
  с ASCII-логотипом NanoArch, разрешение 1920x1080, логотип NanoArch на кнопке
  меню «Пуск»; вход и автологин через SDDM (X11).
- Пользователь: `nano`, пароль: `nanoarch` (sudo работает без пароля).
- Брендинг: NanoArch, логотип и ASCII-арт в `/etc/motd`, GRUB-тема и splash syslinux.

## Скриншоты

| Рабочий стол (QEMU, 1920×1080) | Меню загрузки GRUB (UEFI) |
|---|---|
| ![Рабочий стол NanoArch](docs/screenshots/desktop.png) | ![Меню загрузки NanoArch](docs/screenshots/boot-menu.png) |

## Быстрый старт

### 1. Сборка ISO

Готовый образ можно скачать в [GitHub Releases](https://github.com/Kliar-creator/NanoArch/releases/latest)
(файлы `nanoarch-*.iso` и `.sha256`), или собрать самостоятельно.

Для сборки нужны права root (mkarchiso использует chroot и loop-устройства) и
пакеты хоста `archiso squashfs-tools libisoburn mtools dosfstools grub`:

```bash
sudo pacman -S --needed archiso squashfs-tools libisoburn mtools dosfstools grub
sudo ./build.sh
```

Результат: `out/nanoarch-<версия>.iso`, симлинк `out/nanoarch.iso` и файл
контрольной суммы `.sha256`. Рабочий каталог `work/` удаляется после сборки.

### 2. Запись на USB-флешку

**Все данные на флешке уничтожаются.** Для загрузки и автоматического
сохранения сессии используйте один из скриптов ниже — для Linux или Windows.

#### Linux: `make-usb.sh`

Скрипт пишет гибридный ISO (BIOS + UEFI) на устройство и создаёт в оставшемся
пространстве третий GPT-раздел **`NANOARCH_DATA`** (ext4) для автоматического
сохранения сессии между перезагрузками.

```bash
sudo ./make-usb.sh /dev/sdX            # реальная флешка (проверьте букву!)
sudo ./make-usb.sh --yes /dev/sdX      # без вопроса-подтверждения
sudo ./make-usb.sh --iso nanoarch-2026.12.23-x86_64.iso /dev/sdX
sudo ./make-usb.sh --image out/usb.img --size 4G   # образ диска для QEMU
```

Минимум после ISO должно остаться 256 МиБ свободного места; рекомендуется
флешка от 4 ГБ. Раздел `NANOARCH_DATA` не прописывается в `/etc/fstab` — система
сама находит его по имени GPT-раздела и метке ext4. Требуются `gptfdisk`,
`e2fsprogs`, `util-linux`, `coreutils` и Linux (root).

#### Windows: `make-usb.ps1`

Аналог `make-usb.sh` для Windows: создаёт такую же загрузочную флешку
(BIOS + UEFI) с разделом **`NANOARCH_DATA`** для сохранения сессии. Запуск в
PowerShell **от имени администратора**:

```powershell
powershell -ExecutionPolicy Bypass -File .\make-usb.ps1
powershell -ExecutionPolicy Bypass -File .\make-usb.ps1 -DiskNumber 2 -IsoPath .\nanoarch-2026.12.23-x86_64.iso
powershell -ExecutionPolicy Bypass -File .\make-usb.ps1 -DiskNumber 2 -Yes
```

- Без `-DiskNumber` показывает таблицу дисков (`Get-Disk`) и просит ввести
  номер флешки; системный/загрузочный диск выбрать нельзя.
- Без `-Yes` требует ввести `YES` для подтверждения уничтожения данных.
- Если рядом с ISO лежит `.sha256`, проверяет контрольную сумму.
- Пишет гибридный ISO (BIOS + UEFI) и создаёт чистую GPT и гибридный MBR с
  тремя разделами: ISO9660, EFI и `NANOARCH_DATA`. Раздел данных при этом
  форматируется в **exFAT** с меткой тома `NANOARCH_D` (ограничение exFAT —
  не более 11 символов); GPT-имя раздела — всегда `NANOARCH_DATA`.
- При первом сохранении NanoArch сам создаёт внутри exFAT-раздела
  ext4-образ `nanoarch-data.ext4` (~85% свободного места) и дальше сохраняет
  сессию в него через loop-устройство.

Нужны Windows 10/11 и PowerShell с правами администратора; сторонние утилиты
не требуются (используются встроенные `diskpart`, API томов и .NET). Скрипт
ищет `nanoarch-*.iso` рядом с собой или в текущем каталоге; путь можно задать
через `-IsoPath`. После записи безопасно извлеките флешку через значок в трее.

После записи любым из способов выберите в меню загрузчика
**NanoArch Linux (persistent)** — при наличии `NANOARCH_DATA` сессия будет
восстанавливаться и сохраняться; без него система автоматически перейдёт в
режим **RAM only**.

### 3. Загрузка

В меню загрузчика два пункта:

1. **NanoArch Linux (persistent)** — восстановить сохранённую сессию из
   `NANOARCH_DATA` и автоматически сохранять изменения (по умолчанию).
2. **NanoArch Linux (RAM only)** — ничего не восстанавливать и ничего не
   сохранять; сессия полностью исчезает после перезагрузки.

В GRUB подписи сокращены до этих двух строк; в меню syslinux —
`NanoArch Linux (persistent session)` и `NanoArch Linux (RAM only)`. Пункты
`Reboot`/`Shut down` в меню загрузчика перезагружают/выключают машину напрямую,
минуя ОС, поэтому сохранение при этом не выполняется; штатное выключение или
перезагрузка из LXQt запускает `nanoarch-shutdown-save.service` и сохраняет
сессию.

Если раздела `NANOARCH_DATA` нет или его не удалось смонтировать, система
автоматически продолжает работу в режиме RAM-only и не пытается ничего сохранять.
На время загрузки раздел данных монтируется только для чтения.

## Как работает сохранение сессии

- Корневая файловая система — squashfs (только чтение) + overlayfs.
- Верхний слой overlay (`upperdir`) находится в tmpfs (`cow_spacesize=50%` от RAM),
  поэтому во время работы все изменения, запуск программ и логи идут в оперативную
  память и не трогают флешку.
- initramfs-хук `nanoarch_persist` (ставится в `HOOKS` после `archiso` и
  `archiso_loop_mnt`) оборачивает `mount_handler` archiso: после монтирования
  overlay он находит раздел `NANOARCH_DATA` (по GPT-имени, затем по метке
  файловой системы) и монтирует его только для чтения. Поддерживаются два
  формата: **ext4 прямо на разделе** (`make-usb.sh` для Linux) и **exFAT с
  ext4-образом `nanoarch-data.ext4`**, подключаемым через loop-устройство
  (`make-usb.ps1` для Windows). Из `nanoarch/upperdir` (или
  `nanoarch/upperdir.old`, если основной снапшот отсутствует) сессия
  восстанавливается в tmpfs через `rsync -aHAX --numeric-ids --delete`, после
  чего образ и раздел сразу размонтируются.
- tmpfs-каталог cowspace из initramfs не переживает `switch_root`, поэтому хук
  bind-монтирует его в `/mnt/nanoarch-cowspace` нового корня. В рантайме
  `upperdir` и служебные маркеры доступны как
  `/mnt/nanoarch-cowspace/nanoarch/`.
- Сохранение выполняет `/usr/local/bin/nanoarch-save`:
  - таймер `nanoarch-save.timer` запускает сервис через 2 минуты после загрузки и
    затем каждые 5 минут (`AccuracySec=30s`);
  - `nanoarch-shutdown-save.service` вызывает `nanoarch-save --shutdown` при
    штатном выключении/перезагрузке (до `umount.target`);
  - вручную: `sudo nanoarch-save` (есть также `--force` для сохранения без
    проверки изменений и `--quiet`).
- Перед сохранением проверяется, были ли изменения с прошлого сохранения
  (сканирование tmpfs по mtime/ctime относительно маркера `sentinel`; удаление
  файла меняет mtime родительского каталога и тоже обнаруживается). Если изменений
  нет, раздел данных вообще не монтируется.
- На время сохранения раздел монтируется `rw,noatime`; для exFAT
  дополнительно подключается файл-образ `nanoarch-data.ext4` внутри него, а для
  ext4 используется `commit=600`. Снимок пишется инкрементально
  (`rsync --link-dest`) в `upperdir.new`, затем `sync` и атомарная
  ротация: `upperdir.new` → `upperdir`, старый `upperdir` → `upperdir.old`
  (используется как запасной при следующей загрузке, если питание пропало в
  момент ротации). После этого образ и раздел сразу размонтируются.
- На exFAT-разделе (созданном `make-usb.ps1`) при первом сохранении
  автоматически создаётся ext4-образ `nanoarch-data.ext4` размером около 85%
  свободного места (не меньше 128 МиБ); на ext4-разделе (`make-usb.sh`) образ
  не нужен.
- Параллельные запуски (таймер, выключение, ручной запуск) сериализуются через
  `flock` на `/run/nanoarch-save.lock`.

### Что сохраняется

Сохраняется всё, что попадает в `upperdir` overlay: изменения в `/etc`,
`/home/nano`, `/usr`, установленные пакеты (если позволяет место в tmpfs) и т.п.

**Не сохраняется** (специально вынесено в RAM для экономии ресурса флешки):

- `/tmp` — tmpfs 50% RAM;
- `/var/tmp` — tmpfs 10% RAM;
- `/home/nano/.cache` — tmpfs 25% RAM (кэш приложений, браузеров и т.п.);
- `/var/cache/pacman/pkg` — tmpfs 25% RAM (скачанные архивы пакетов; сами
  установленные пакеты сохраняются, а их загрузочный кэш — нет);
- журнал systemd (`Storage=volatile`, до 32 МиБ в RAM, хранятся только
  предупреждения и ошибки);
- `/run`, содержимое `/mnt/nanoarch-cowspace` (это и есть tmpfs-слой overlay).

### Снижение износа флешки

- В простое раздел данных не смонтирован: **ноль обращений** к нему.
- Копирование squashfs-образа в RAM отключено (`copytoram=n`): образ
  (~900 МиБ) не дублируется в памяти, а читается с USB по мере обращения и
  кешируется страничным кешем ядра. Это экономит около 900 МиБ RAM; в простое
  чтений с флешки нет, запись идёт только в tmpfs и на носитель не попадает.
- `noatime` для раздела данных и tmpfs, `commit=600` для ext4 данных.
- Сжатие squashfs: `xz -Xbcj x86 -b 1M -Xdict-size 1M` (меньше размер — меньше
  чтений при загрузке).
- zram-swap (`zram-generator`: `min(ram/2, 4096)` МиБ, `zstd`, приоритет 100) —
  своп в сжатой памяти, без раздела подкачки на флешке.
- `sysctl`: `vm.dirty_writeback_centisecs=3000`, `vm.dirty_expire_centisecs=6000`,
  `vm.dirty_ratio=15`, `vm.dirty_background_ratio=5`, `vm.swappiness=30`,
  `vm.vfs_cache_pressure=50`.
- Сессионный слой и журнал находятся в RAM, поэтому фоновые записи не доходят
  до носителя.

### Потребление памяти и логи

Цель — не более 700 МБ занятой памяти в простое (при свежей загрузке без
запущенных пользователем программ). Фактически на свежей загрузке LXQt в
QEMU занимает около **530 МБ** (`free -m`: used; available ~3.4 ГБ из 4 ГБ),
журнал за загрузку — несколько десятков строк вместо тысяч.

- `copytoram=n` в параметрах ядра (`profiledef.sh`): squashfs не копируется
  в RAM (экономия ~900 МиБ). Overlay-слой сессии (`cow_spacesize=50%`)
  занимает только фактически изменённые данные.
- Отключены ненужные службы: `systemd-homed`, `systemd-nsresourced`,
  `systemd-userdbd`, `systemd-networkd` (сеть обеспечивает NetworkManager) и
  `NetworkManager-wait-online`. Они замаскированы в `customize_airootfs.sh`.
- Меньше логов: journald хранит только `warning` и выше (`MaxLevelStore=warning`,
  лимит 32 МиБ, `Storage=volatile`), systemd — `LogLevel=warning`
  (`/etc/systemd/system.conf.d/10-nanoarch.conf`), NetworkManager —
  `level=WARN` (`/etc/NetworkManager/conf.d/10-nanoarch-logging.conf`).
  Журнал не пишется на флешку.

## Репозитории и установка пакетов

В образе включены официальные репозитории Arch Linux **core**, **extra** и
**multilib** (`/etc/pacman.conf`), а в `/etc/pacman.d/mirrorlist` раскомментированы
HTTPS-зеркала (pacman-хук `uncomment-mirrors.hook` срабатывает при сборке).
Кольцо ключей pacman создаётся при каждой загрузке в RAM службой
`pacman-init.service` (tmpfs на `/etc/pacman.d/gnupg`), поэтому образ не тянет с
собой устаревший keyring.

Установка пакетов в live-сессии:

```bash
sudo pacman -Sy                 # обновить базы репозиториев
sudo pacman -S имя_пакета       # установить
```

Установленные пакеты попадают в overlay-слой (tmpfs) и сохраняются на
`NANOARCH_DATA` при ручном сохранении, по таймеру или при штатном выключении.
Чтобы изменения не потерялись, после установки можно сразу выполнить
`sudo nanoarch-save`. Для смены зеркал отредактируйте
`/etc/pacman.d/mirrorlist` (изменение тоже сохранится в сессии).

Сетевые подключения настраиваются через **NetworkManager** (`nmtui` / апплет
в трее): проводное соединение поднимается автоматически по DHCP, Wi-Fi —
после выбора сети.

## Настройки рабочего стола по умолчанию

Все настройки лежат в `/etc/skel` профиля и при сборке копируются в `/home/nano`
(пользователь `nano`). Их можно менять и в live-сессии — изменения сохраняются
вместе с остальной сессией.

- **Терминал по умолчанию — kitty.** Пакет `kitty` установлен в образ; в
  `/etc/xdg/lxqt-qtxdg.conf` и `~/.config/lxqt-qtxdg.conf` указано
  `TerminalEmulator=kitty.desktop`, а в pcmanfm-qt (`settings.conf`) —
  `Terminal=kitty`. Конфиг kitty: `~/.config/kitty/kitty.conf` (чёрный фон
  `#000000`, светлый текст, синий акцент, шрифт DejaVu Sans Mono 11, окно
  1200x720).
- **Чёрная тема.** В `~/.config/lxqt/lxqt.conf` выбраны `theme=dark`,
  `icon_theme=breeze-dark` и тёмная палитра Qt (`[Palette]`: тёмно-серые окна,
  почти чёрные поля ввода, синий акцент). Для Openbox подготовлена тема
  `NanoArch-Black` (`/usr/share/themes/NanoArch-Black/openbox-3/themerc`),
  подключаемая через `~/.config/openbox/rc.xml`. Панель, меню, уведомления и
  окна оформлены в тёмных тонах.
- **Fastfetch с логотипом NanoArch.** Установлен пакет `fastfetch`, конфиг
  `~/.config/fastfetch/config.jsonc` (и системный `/etc/fastfetch/config.jsonc`)
  использует `logo.type=file` с файлом
  `/usr/share/nanoarch/ascii-art-fastfetch.txt` — это предоставленный
  ASCII-арт NanoArch с обрезанными пустыми полями, чтобы логотип аккуратно
  помещался в терминале рядом с информацией о системе. В файле расставлены
  цветовые метки fastfetch (`$1`/`$2`), а в конфиге заданы цвета
  `#4da6ff` (голубой) и `#e6e6e6` (светлый): голубыми выделены кольцо вокруг
  буквы A и надпись «Arch», остальная часть логотипа остаётся светлой.
- **Разрешение 1920x1080.** LXQt autostart
  `/etc/xdg/autostart/nanoarch-display.desktop` запускает
  `/usr/local/bin/nanoarch-display`: скрипт находит первый подключённый выход
  RandR, переключает его в режим 1920x1080 (и делает основным), а если такого
  режима нет — добавляет CVT-моделайн 1920x1080@60 через `xrandr`/`cvt`.
  Работает и в QEMU (`-vga std`), и на реальном железе.

## Тестирование в QEMU

```bash
./test-qemu.sh uefi                 # ISO через CD-ROM, OVMF (UEFI)
./test-qemu.sh bios                 # ISO через CD-ROM, SeaBIOS
./test-qemu.sh uefi --usb out/usb.img   # загрузка образа флешки (UEFI)
./test-qemu.sh uefi --usb out/usb.img --headless --timeout 60 --shot out/uefi.png
```

Для UEFI нужен `edk2-ovmf`, для скриншотов — `socat` (желательно) и `ffmpeg`
(иначе сохраняется `.ppm`). Для ускорения используется `/dev/kvm`, если доступен.

## Проверка персистентности вручную

1. Создайте образ флешки: `sudo ./make-usb.sh --image out/usb.img --size 4G`.
2. Загрузите его в QEMU (`sudo` не нужен, если образ доступен на чтение/запись
   пользователю; для записи разделов из гостя — доступ на запись к файлу).
3. Войдите в LXQt (автологин под `nano`), создайте файл в `/home/nano`, например
   `echo test > /home/nano/persist-test.txt`, выполните `sudo nanoarch-save` или
   дождитесь таймера/штатно выключитесь.
4. Перезагрузите тот же образ: файл должен восстановиться.
5. Для проверки RAM-only выберите второй пункт меню — файл не восстановится и
   изменения не сохранятся.

## Пароли и безопасность

- Пользователь `nano`: пароль `nanoarch`, sudo без пароля (`/etc/sudoers.d/10-nano`).
- `root` заблокирован (`passwd -l root`).
- SDDM настроен на автологин пользователя `nano` в сессию LXQt (`Relogin=true`).
- Это **live-образ для личного использования**: он не шифрует данные, не имеет
  установщика и не предназначен для недоверенных компьютеров. Пароль по умолчанию
  и автологин при необходимости поменяйте в `profile/airootfs/etc/`.

## Брендинг и лицензии

- GRUB-тема использует кнопки/рамки/шрифты из темы **Breeze** для GRUB
  (`grub2-theme-breeze`), лицензия **CC BY-SA 3.0**; текст лицензии лежит в
  `profile/grub/nanoarch/LICENSE-Breeze`. Тема адаптирована под брендинг NanoArch
  (свой фон и раскладка, `theme.txt`).
- SDDM-тема `nanoarch` написана с нуля на `QtQuick` и не использует QML-модули
  KDE Plasma / Breeze / Kirigami (проверяется `qmllint`).

## Состав и ограничения

- Только x86_64, загрузка BIOS + UEFI.
- X11 (LXQt + Openbox + SDDM/X11); Wayland-сессия LXQt не включена.
- Включён сокращённый набор firmware: `linux-firmware-intel`, `-realtek`,
  `-atheros`, `-mediatek`, `-broadcom`, `-amdgpu`, а также `intel-ucode` и
  `amd-ucode`. Проприетарные драйверы NVIDIA и остальные firmware-пакеты не
  включены, чтобы уменьшить размер ISO. При необходимости добавьте пакеты в
  `profile/packages.x86_64` (например, `linux-firmware-nvidia`,
  `linux-firmware-marvell`, `nvidia-open-dkms` и т.п.) или удалите лишние
  firmware-пакеты для уменьшения образа.
- Размер `NANOARCH_DATA` ограничен свободным местом после ISO на флешке
  (минимум 256 МиБ; рекомендуется флешка от 4 ГБ). В Windows-варианте
  доступный объём занимает exFAT-раздел, а сессия хранится в ext4-образе
  `nanoarch-data.ext4` внутри него.
- При жёстком обрыве питания теряются изменения с момента последнего сохранения
  (до 5 минут + изменения во время сохранения) — для штатного завершения есть
  сервис сохранения при выключении. Предыдущий снапшот `upperdir.old` служит
  запасным на случай сбоя во время ротации.
- `make-usb.sh` требует Linux (root) и пакеты `gptfdisk`, `e2fsprogs`,
  `util-linux`, `coreutils`; `make-usb.ps1` требует Windows 10/11 и PowerShell
  от имени администратора.

## Структура проекта

```
.
├── README.md                 # основная документация (синхронизируется в образ)
├── LICENSE                   # GPL-3.0
├── .gitignore                # out/, work/ и другие артефакты сборки
├── .github/workflows/ci.yml  # CI: синтаксис скриптов и синхронность README
├── build.sh                  # сборка ISO (root)
├── make-usb.sh               # запись ISO на USB + раздел NANOARCH_DATA (Linux, root)
├── make-usb.ps1              # то же для Windows (PowerShell, администратор)
├── test-qemu.sh              # запуск/скриншот QEMU (UEFI/BIOS, ISO/USB-образ)
├── docs/screenshots/         # скриншоты для README
├── assets/
│   ├── make-images.py        # генератор брендинг-ассетов
│   ├── logo-original.png     # исходный логотип
│   ├── ascii-art.txt         # ASCII-арт для /etc/motd
│   └── generated/            # сгенерированные PNG/SVG
└── profile/                  # профиль archiso
    ├── profiledef.sh
    ├── packages.x86_64
    ├── pacman.conf
    ├── grub/                 # UEFI GRUB: grub.cfg + тема nanoarch/
    ├── syslinux/             # BIOS syslinux: конфиги и splash.png
    └── airootfs/             # корень live-системы
        ├── etc/initcpio/{hooks,install}/nanoarch_persist
        ├── usr/local/bin/nanoarch-save
        ├── usr/local/bin/nanoarch-display   # разрешение 1920x1080 (LXQt autostart)
        ├── etc/systemd/system/nanoarch-*.{service,timer}
        ├── etc/skel/         # конфиги LXQt/kitty/fastfetch/Openbox для nano
        ├── usr/share/themes/NanoArch-Black/  # тёмная тема Openbox
        ├── usr/share/doc/nanoarch/README.md # копия README для образа
        └── root/customize_airootfs.sh
```

## Разработка и публикация

- Исходники профиля и скриптов — в git; результат сборки (`out/`, `work/`)
  в репозиторий не попадает (см. `.gitignore`). `build.sh` перед сборкой
  автоматически обновляет копию `README.md` внутри образа.
- CI (`.github/workflows/ci.yml`) проверяет синтаксис shell/Python,
  PowerShell-скрипта (если установлен `pwsh`) и синхронность `README.md` с
  копией в профиле.
- Для релиза соберите ISO (`sudo ./build.sh`) и приложите
  `out/nanoarch-<версия>.iso` и `.sha256` к **GitHub Releases**; USB-образ
  (`out/nanoarch-usb.img`) для публикации не нужен — его собирает пользователь
  командой `make-usb.sh` (Linux) или `make-usb.ps1` (Windows).
- Требования к сборке: Arch Linux (или Arch-контейнер) с пакетами
  `archiso squashfs-tools libisoburn mtools dosfstools grub`; для
  `assets/make-images.py` — `rsvg-convert` и `ffmpeg`.

## Лицензия

Код и файлы проекта распространяются под лицензией **GNU General Public License v3.0**
(GPL-3.0) — см. [LICENSE](LICENSE).
Сторонние материалы: тема GRUB использует ресурсы Breeze для GRUB под
**CC BY-SA 3.0** (`profile/grub/nanoarch/LICENSE-Breeze`); шрифт Hack
распространяется под его собственной лицензией.
