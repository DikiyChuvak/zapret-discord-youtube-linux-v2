<div align="center">

# 🎧 Zapret Discord YouTube Linux **v2** 📺

### Linux-адаптер современных стратегий Flowseal на движке **zapret2** (`nfqws2`)

</div>

---

## Что это

Оригинальный [`Sergeydigl3/zapret-discord-youtube-linux`](https://github.com/Sergeydigl3/zapret-discord-youtube-linux)
использует старый `nfqws` из [`bol-van/zapret`](https://github.com/bol-van/zapret)
и старый формат стратегий (`winws.exe`, `--dpi-desync=...`).

Windows-версия [`Flowseal/zapret-discord-youtube`](https://github.com/Flowseal/zapret-discord-youtube)
давно перешла на **zapret2**: `winws2.exe` + Lua (`--lua-init`, `--lua-desync`,
`--template`, `--import`, `--payload`, `--blob`, YouTube WS и т.д.).

**Эта версия (v2)** — та же удобная Linux-обвязка (меню, сервис, конфиг,
ipset, ярлык, проверка прав), но:

* в качестве движка используется **`nfqws2`** из
  [`bol-van/zapret2`](https://github.com/bol-van/zapret2);
* напрямую используются **современные `.bat`-стратегии** Flowseal
  (`winws2`, Lua), включая `general (ALT)`, `FAKE TLS AUTO`, `SIMPLE FAKE`,
  `YouTube WS` и т.д.;
* стратегии, Lua-скрипты и blob-файлы (`bin/*.bin`) уже лежат в
  `strategies/` — папка работает «из коробки».

Другими словами: Linux-версия работает так же, как оригинал, но с
поддержкой современной Windows-версии zapret.

---

## Быстрый старт

```bash
cd zapret-discord-youtube-linux-v2

# 1. Обновить/скачать nfqws2 под вашу платформу
./service.sh download-deps --default

# 2. Запустить интерактивное меню
./service.sh
```

> ⚠️ Если раньше уже был установлен сервис старой Linux-версии,
> сначала удалите его из старой папки (`./service.sh service remove`):
> у v2 другое имя сервиса (`zapret_discord_youtube_v2`), и старый
> сервис продолжил бы работать параллельно.

В меню:

1. **Запустить** — разовый запуск стратегии (удобно для проверки);
2. **Управление сервисом** — установка/удаление автозагрузки;
3. **Изменить конфигурацию** — интерфейс, GameFilter, YouTube WS, стратегия,
   бэкенд файрвола;
4. **Управление зависимостями** — обновить `nfqws2` / стратегии;
5. **Ярлык** — добавить в меню приложений;
6. **Работа без пароля** — NOPASSWD для `nft`/`iptables`/`nfqws2`;
7. **Режим ipset** — `None (только домены)` / `Any (весь трафик)` / `Loaded`;
8. **YouTube WS** — `ws-disorder`, `ws-disorder2`, `ws-fake`, `disabled`.

> 💡 Для работы без запроса пароля: `./service.sh setup-permissions`
>
> 💡 Проверить все стратегии без запуска и без root:
> `./service.sh strategy validate`

---

## Требования

* Linux **x86_64** (другие ОС и архитектуры не поддерживаются);
* `nftables` (рекомендуется) **или** `iptables` + `ip6tables`;
* `bash`, `grep`, `sed`;
* `git`, `curl`, `tar` — только для `download-deps`;
* root/sudo для настройки файрвола и запуска `nfqws2`.

> В комплекте уже лежит бинарник `nfqws2` для **x86_64**.
>
> Если папка лежит внутри домашнего каталога с правами `700`, после сброса
> привилегий `nfqws2` не сможет читать стратегии. В этом случае скрипт
> автоматически копирует `strategies/` в `/tmp/zapret-discord-youtube-v2-<uid>`
> и запускает движок оттуда. На работу это не влияет.

---

## Основные команды

```bash
./service.sh                      # интерактивное меню
./service.sh run                  # разовый запуск (интерактивно)
./service.sh run -s 'general (ALT)' -i any -gt
./service.sh run --config conf.env

./service.sh service install      # установить и запустить сервис
./service.sh service status
./service.sh service restart
./service.sh service remove

./service.sh config show
./service.sh config edit
./service.sh config set 'general (ALT)' eth0 -gt -yw ws-disorder
./service.sh config set 'general (ALT)' eth0 -yw disabled -n

./service.sh strategy list
./service.sh strategy validate 'general (FAKE TLS AUTO)'

./service.sh download-deps --default
./service.sh download-deps -z v1.0.8
./service.sh download-deps -s 2.0.0   # обновить стратегии из Flowseal

./service.sh desktop install
./service.sh setup-permissions
./service.sh kill                 # остановить nfqws2 и очистить файрвол
```

---

## Конфигурация (`conf.env`)

```ini
interface=any
gamefiltertcp=false
gamefilterudp=false
strategy=general (ALT).bat
youtubews=ws-disorder
firewall_backend=auto
```

* `interface` — сетевой интерфейс (`any` — все).
* `gamefiltertcp` / `gamefilterudp` — включить GameFilter (порты 1024-65535).
* `strategy` — имя файла из `strategies/` или `custom-strategies/`.
* `youtubews` — `disabled`, `ws-disorder`, `ws-disorder2`, `ws-fake`
  (аналог настройки YouTube WS в Windows).
* `firewall_backend` — `auto`, `nftables`, `iptables`.

---

## Как это работает

1. Берётся `.bat`-стратегия из `strategies/` (современный `winws2`).
2. Из неё извлекаются порты `--wf-tcp-out` / `--wf-udp-out`.
3. Переменные Windows-стратегий подставляются:
   `%BIN%`, `%LISTS%`, `%LUA%`, `%GameFilterTCP%`, `%GameFilterUDP%`,
   `%YoutubeWSOptions%`, `%YoutubeWSProfile%`.
4. WinDivert-опции `--wf-*` убираются, остальные аргументы
   (`--lua-init`, `--lua-desync`, `--template`, `--hostlist`, `--ipset`, …)
   передаются в `nfqws2` **как есть**.
5. `nftables`/`iptables` отправляют первые пакеты нужных портов в NFQUEUE.
6. `nfqws2` выполняет Lua-десинхронизацию и помечает свои пакеты
   (`--fwmark=0x40000000`), чтобы не зациклиться.

Так современные стратегии Windows работают на Linux без ручного переписывания.

---

## Версии

В `src/lib/constants.sh`:

```bash
ZAPRET_REPO="bol-van/zapret2"
ZAPRET_RECOMMENDED_VERSION="v1.0.8"
REPO_URL="https://github.com/Flowseal/zapret-discord-youtube"
MAIN_REPO_REV="71c60a9db0858e2f37f1667f08b2bbac9ed7e752"  # 2.0.0
```

* `-z latest` — последний релиз `zapret2`;
* `-s <tag|commit>` — обновить стратегии из Flowseal;
* без флагов `download-deps` использует рекомендованные версии.

---

## Отличия от оригинального Linux-адаптера

| | Оригинал | v2 |
|---|---|---|
| Движок | `nfqws` (zapret 1.x) | **`nfqws2` (zapret2)** |
| Стратегии | старый `winws` (`--dpi-desync`) | **современный `winws2` (Lua)** |
| Lua | — | `blobs.lua`, `zapret-lib.lua`, `zapret-antidpi.lua`, … |
| YouTube WS | — | **есть** (`ws-disorder`, `ws-disorder2`, `ws-fake`) |
| Blob-файлы | — | `strategies/bin/*.bin` |
| Стратегии в комплекте | скачивались при старте | **уже в `strategies/`** |

Подробные замеры и воспроизводимые тесты (совместимость движков, парсер,
окно NFQUEUE, iptables, `conf.env`, потребление памяти) — в
[`COMPARISON.md`](./COMPARISON.md). Скрипт для повторения матрицы:
[`tools/compare_engines.py`](./tools/compare_engines.py).

---

## Лицензия

Проект распространяется под **двойной лицензией**:

* **MIT** — см. [`LICENSE-MIT`](./LICENSE-MIT);
* **Apache License 2.0** — см. [`LICENSE-APACHE`](./LICENSE-APACHE).

Вы можете использовать проект по любой из этих лицензий на свой выбор.
Сторонние компоненты (`zapret2`, стратегии Flowseal, Lua, blob-файлы)
распространяются под их собственными лицензиями — см. [`NOTICE`](./NOTICE).

---

## Благодарности

* [bol-van](https://github.com/bol-van) — [zapret](https://github.com/bol-van/zapret) / [zapret2](https://github.com/bol-van/zapret2);
* [Flowseal](https://github.com/Flowseal) — [zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube);
* [Sergeydigl3](https://github.com/Sergeydigl3) — оригинальный Linux-адаптер.
