# Root на камере Ivideon 131-S (MEARI MINI-9T) с нуля — через SD-карту, без UART
##### Да, это слоп (рабочий), не нравится - не читайте.


## Что за камера

У меня это Ivideon 131-S — перелицованная **MEARI MINI-9T**.

| Параметр | Значение |
|---|---|
| Плата | `M9T_T21_V10`, сенсор `cv2003tmipi` |
| CPU | Ingenic XBurst (MIPS32r1), платформа «Pike» / `isvp` (`system type: Pike`) |
| Ядро | `Linux Meari 3.10.14__isvp_pike_1.0__ #1 PREEMPT` |
| RAM | ~40 МБ (`MemTotal: 40368 kB`) + 16 МБ swap |
| Прошивка | `/opt/pps/app/…`, стартовые скрипты `/opt/pps/app/init/S*`, агент `idip-cam-agent` |
| Флеш (MTD) | `uboot` 256K · `enc` 32K · `sys` 2560K · `app` 3264K · `resource` 1536K · `cfg` 424K · `setup` 120K |

Основная начинка — `/opt/pps/app/appfiles/app/idip-cam-agent` (агент MEARI/ivideon),
настройки — `/home/cfg/idip.config` (MessagePack: wifi, микрофон, потоки,
motion_detector, osd…).

## Идея

В прошивке есть штатный «отладочный» хук. При загрузке `/opt/pps/app/init/S60ppsapp`
(его запускает `rcS`, который выполняет все `/opt/pps/app/init/S*`) делает:

```sh
envfile="/mnt/mmc01/idip_debug.env"

if [ -f "${envfile}" ]; then
    source "${envfile}"
fi

if [ "${IDIP_TELNET_ENABLE:-0}" -gt 0 ]; then
    run_telnetd &        # ${BIN_BASE}/telnetd -debug 23 -L rootlogin
fi
```

То есть **прошивка сама при загрузке читает и исполняет shell-скрипт с SD-карты**
(`/mnt/mmc01/idip_debug.env`). Значит, положив туда свой скрипт, мы можем выполнить
на камере что угодно — без UART, без паяльника, без модификации прошивки.

SD смонтирована как `vfat` **noexec**, поэтому бинарники кладём в `/tmp` и запускаем оттуда.

## Что нужно (SD-минимум)

Папка `sd-minimum/` — содержимое кладётся в **корень** SD-карты (FAT32):

```
idip_debug.env          # наш скрипт (поднимает telnetd и профиль)
tools/
  profile               # профиль шелла: PATH, clear, neofetch, алиасы
  bin/
    busybox             # статический busybox (MIPS) — весь набор команд
    meari-fetch         # «neofetch» для камеры
    safe-reboot.sh / safe-poweroff.sh
```

Минимально для рута хватает `idip_debug.env` + `tools/bin/busybox` (+ профиль).

### `idip_debug.env` (что он делает)

```sh
IDIP_TELNET_ENABLE=1
# busybox -> /tmp/busybox (SD noexec), applets -> /tmp/bb
# BusyBox telnetd на 2323 (multi-session) с -l /opt/pps/app/binfiles/bin/rootlogin
# cp /mnt/mmc01/tools/profile /etc/profile
```

## Пошагово

1. Отформатировать SD-карту в **FAT32**.
2. Скопировать в корень содержимое `sd-minimum/` (файлы `idip_debug.env`, папку `tools/`).
3. Вставить SD в камеру, включить камеру.
4. Подождать ~20–30 секунд (загрузка + старт агента и telnetd).
5. Узнать IP камеры (роутер / приложение Ivideon / mDNS) — например `192.168.0.106`.
6. Подключиться:

   ```sh
   telnet 192.168.0.106 2323     # BusyBox telnetd (основной, multi-session)
   telnet 192.168.0.106 23       # вендорный telnetd (fallback)
   ```

   Логин не спрашивается: `telnetd` запущен с `-l /opt/pps/app/binfiles/bin/rootlogin` →
   **сразу root shell, uid=0**.

Готово: `root@Meari:~#`.

## Как выглядит root

- Приглашение вида `root@Meari:#`, `id` → `uid=0(root) gid=0(root)`.
- `busybox` (1.8 МБ, статический MIPS) с апплетами: `ls`, `cat`, `vi`, `grep`, `find`,
  `nc`, `wget`, `base64`, `tftp`, `tar`, `gzip`, `dd`, `ps`, `kill`, …
- `neofetch` / `fetch` / `meari` — `tools/bin/meari-fetch`: красивая сводка о камере
  (модель, CPU, память, сеть, прошивка) с цветным значком.
- Алиасы: `clear`, `ll`, `la`, `l`, `less`, `whoami`.
- Файловая система: `/opt/pps/app/appfiles/app/idip-cam-agent`, `/opt/pps/app/init/*`,
  `/home/cfg/idip.config`, `/mnt/mmc01` (SD), `/tmp` (tmpfs, RAM).
- Полезные вещи «под рукой»:

  | Что | Как |
  |---|---|
  | Конфиг камеры | `/home/cfg/idip.config` (msgpack) |
  | Процессы | `ps w` (агент — `idip-cam-agent`, PID в `/tmp/ppsapp.pid`) |
  | Перезагрузка/выключение | `safe-reboot`, `safe-poweroff` |

## Что ещё можно

- Кросс-компилировать свои статические бинарники под MIPS (`mipsel-linux-musl-gcc`)
  и запускать их из `/tmp` (SD noexec).
- Свои скрипты класть в `/tmp/bb` (добавляются в `PATH` профилем) или автозапуск
  через `idip_debug.env`.
- Забирать файлы с камеры по TCP: на камере `busybox nc <host> <port> < file`.
- Читать/менять `/home/cfg/idip.config`, смотреть логи и системные файлы.

## Важно и безопасно

- **В NAND ничего не пишется.** Всё живёт на SD и в `/tmp`. Вынул карту → камера
  грузится как обычная.
- Не трогать разделы `uboot`/`enc`/`sys`/`app` — это прошивка (и `enc` — ключи).
- Не убивать `idip-cam-agent` — он рулит камерой/потоком/сетью.
- После перезагрузки `/tmp` чистится, но `idip_debug.env` с SD всё поднимет заново
  (telnet, busybox, профиль).
- SD `noexec`: бинарники копируются в `/tmp` и запускаются оттуда (`chmod 755`).

---

## [Опционально] Звук — как взаимодействовать

Это уже надстройка, для рута она не нужна. Если надо, камера умеет говорить
(динамик), менять громкость и писать микрофон.

Всё делается двумя вспомогательными бинарниками (статический MIPS, лежат на SD в
`/mnt/mmc01/tools/bin/`), которые встраиваются в живой процесс агента и вызывают
его функции — без остановки и перезапуска `idip-cam-agent`.

### Громкость — `p2tvol`

Диапазон 0–100. Копируем в `/tmp` (SD noexec) и вызываем:

```sh
/tmp/p2tvol get auto
# MediaSpeakerGetVolume returned 1 (success), volume=50 via tid=290
/tmp/p2tvol set 30 auto
# MediaSpeakerSetVolume(30) returned 1 (success) via tid=290
```

(`auto` — сам находит подходящий поток агента.)

### Проиграть звук в динамик — `p2tplay`

Формат — **raw PCM: 8000 Гц, signed 16-bit LE, моно** (16 000 байт = 1 секунда).
На хосте из любого файла это делается так:

```sh
ffmpeg -y -i sound.mp3 -ar 8000 -ac 1 -f s16le sound.pcm
```

Залить на камеру и проиграть:

```sh
/tmp/p2tplay auto /tmp/sound.pcm
# PlayBuffer returned 1 (success)
```

Длинные звуки — частями по ≤64 КБ с паузой между кусками (длина паузы ≈ время
звучания куска + 0.25 с): `PlayBuffer` ограничен по размеру буфера.

### Запись микрофона

Микрофон обрабатывает DSP агента (AEC/шумодав), готового PCM в памяти нет.
Штатный путь — включить запись архива через объект агента `ArchiveRecorder`:

```
ArchiveRecorder::GetInstance() → SetEnabled(true) → SetAudioEnabled(true) → Start()
```

На SD в `/mnt/mmc01/sdrec/ivarchive-0/mp4rec/<дата>/` начинают появляться mp4
(H.264 + **AAC 16 кГц моно**). Остановить: `Stop()`, `SetEnabled(false)`.
Забрать файл на компе — по TCP: на камере `busybox nc <ip хоста> <порт> < file.mp4`,
затем `ffmpeg -i file.mp4 -vn -acodec pcm_s16le out.wav`.

Для непрерывного потока запись перезапускают короткими сегментами (`stop` → `start`
каждые ~2 с): хост забирает готовые сегменты, распознаёт и удаляет их с SD.
Все эти вызовы (`SetEnabled`, `Start`, `Stop`, `PlayBuffer`, `MediaSpeakerSetVolume`)
делаются инжектом в живой агент через ptrace — `p2tplay`/`p2tvol` и есть такие
инжекторы.
