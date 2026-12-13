# v2 vs старый Linux-адаптер: измерения

Дата тестов: **13 декабря 2026**.

Сравнивались два проекта:

| | старый адаптер | этот репозиторий (v2) |
|---|---|---|
| репозиторий | `Sergeydigl3/zapret-discord-youtube-linux` | `DikiyChuvak/zapret-discord-youtube-linux-v2` |
| последний коммит | 2026-08-17 (`0.5.0`) | 2026-12-13 |
| движок | `nfqws` из `bol-van/zapret` **v72.9** | `nfqws2` из `bol-van/zapret2` **v1.0.8** |
| стратегии | Flowseal, коммит `ef19845a` (**2026-05-28**) | Flowseal **2.0.0** (**2026-12-03**) |
| формат стратегий | `winws.exe` + `--dpi-desync=...` | `winws2.exe` + Lua (`--lua-init`, `--lua-desync`, `--template`, `--import`, `--payload`) |
| лицензия | файла лицензии в репозитории нет | MIT **ИЛИ** Apache-2.0 + `NOTICE` |

## TL;DR для поста

1. Старый адаптер прибит к коммиту Flowseal от **28 мая 2026** и к движку
   `nfqws` v72.9. Windows-версия с тех пор ушла на **zapret2 2.0.0** (3 декабря 2026).
2. Старый движок **физически не понимает** ни одну из 24 современных стратегий:
   `0/24` (проверено `--dry-run`). Новый движок понимает `24/24`.
3. Старый встроенный парсер `.bat` на современных стратегиях падает с
   `ERROR: --wf-tcp or --wf-udp not found` — то есть даже установка «по README»
   (`download-deps -s main`) сегодня даёт нерабочий адаптер.
4. Новые стратегии используют Lua-десинк (`--lua-desync` — 496 раз), а старый
   движок о Lua не знает вообще.
5. У v2 шире окно NFQUEUE (`1-20` вместо `1-6`) и есть ответное направление для
   UDP; в старом iptables-бэкенде правило ответа вообще ломается с ошибкой
   `Can't use --out-interface with PREROUTING`.
6. Бонусом: v2 не убивает чужие процессы (`pkill -x nfqws2` вместо
   `pkill -f nfqws`) и не исполняет `conf.env` как shell-код.

## Стенд

* Linux x86_64, nftables 1.x, iptables 1.8.13.
* Старый движок: `zapret-v72.9.tar.gz` с GitHub Releases (`bol-van/zapret`).
* Новый движок: `zapret2-v1.0.8.tar.gz` (`bol-van/zapret2`), бинарник из репозитория.
* Старые стратегии: тарбол Flowseal по пину `ef19845a801e4e743f7bdfdbd58f9745c6adbd60`.
* Новые стратегии: `strategies/` из этого репозитория (Flowseal 2.0.0).
* Все прогоны — `--dry-run` (полный разбор аргументов без запуска демона),
  GameFilter выключен, YouTube WS = `ws-disorder`, пустые `*-user.txt` созданы.
* Живые запуски — на `lo`, queue 220–222, mark `0x40000000`.

## Тест 1. Совместимость движков со стратегиями

Метод: каждый `.bat` превращается в argv (склейка строк через `^`, подстановка
`%BIN%/%LISTS%/%LUA%/%YoutubeWS*%`, удаление `--wf-*`), затем один и тот же
argv скармливается обоим движкам в их собственных каталогах.

| набор стратегий | `nfqws` v72.9 | `nfqws2` v1.0.8 |
|---|---|---|
| старые (20 шт.) | **20 / 20 OK** | 0 / 20 |
| новые 2.0.0 (24 шт.) | **0 / 24** | **24 / 24 OK** |

Типичные ошибки:

```
nfqws  v72.9: unrecognized option: lua-init=@lua/wssize-compensate.lua
nfqws2 v1.0.8: unrecognized option: dpi-desync=fake
```

Вывод: движки несовместимы в обе стороны. Это не «настройка», это разные
поколения: старый `nfqws` не умеет Lua-десинк, `nfqws2` не умеет старые
`--dpi-desync-*`.

## Тест 2. Штатный парсер старого адаптера на стратегиях 2.0.0

Старый `src/lib/common.sh` ищет в `.bat` строки `--wf-tcp=` / `--wf-udp=`.
В 2.0.0 они называются `--wf-tcp-out=` / `--wf-udp-out=`:

```
$ parse_bat_file "strategies/general (ALT).bat"
ERROR: --wf-tcp or --wf-udp not found in .../general (ALT).bat
rc=1
```

Полный запуск старого адаптера с современными стратегиями:

```
$ ./service.sh run --config conf.env        # strategy=general.bat
Загрузка конфигурации из: conf.env
[..] Загружен бэкенд файрвола: nftables
[..] Очистка nftables завершена
[..] GameFilter выключен
ERROR: --wf-tcp or --wf-udp not found in .../zapret-latest/general.bat
run_rc=1
```

Ни nft-правил, ни процесса `nfqws` не появляется.

Важно: старый адаптер по умолчанию ставит **запиненный** коммит 2026-05-28 и с
ним работает. Но в его README прямо предлагается
`./service.sh download-deps -s main` — а `main` у Flowseal уже 2.0.0.
То есть документированный способ «поставить свежие стратегии» сегодня ломает
адаптер полностью.

## Тест 3. Что именно появилось в стратегиях 2.0.0

Подсчёт по всем `.bat`:

| конструкция | старые (20) | новые (24) |
|---|---|---|
| `--dpi-desync*` | 890 | 0 |
| `--lua-desync` | 0 | **496** |
| `--lua-init` | 0 | 77 |
| `--template` | 0 | 48 |
| `--import` | 0 | 170 |
| `--payload` | 0 | 283 |
| `--blob` | 0 | 10 |
| секций `--new` | 157 (в среднем 7) | **240 (в среднем 10)** |

Lua-действия, которых у старого движка нет в принципе:
`fake`, `multisplit`, `multidisorder`, `hostfakesplit`, `fakedsplit`,
`udplen`, `syndata`, `send`, `quic_upgrade`.

Все 24 новые стратегии содержат `%YoutubeWSProfile%` — блок для WebSocket
YouTube (`GooglevideoWS`), которого в старом адаптере нет. В v2 это настройка
`youtubews` (`disabled` / `ws-disorder` / `ws-disorder2` / `ws-fake`).

## Тест 4. Окно NFQUEUE и файрвол

Старый nftables-бэкенд (реальный дамп `nft list table inet zapretunix`):

```
chain post {
  oifname "lo" ... tcp dport { ... } ct original packets 1-6 queue ... to 220
  oifname "lo" ... udp dport { ... } ct original packets 1-6 queue ... to 220
}
chain pre {
  iifname "lo" ... tcp sport { ... } ct reply packets 1-3 queue ... to 220
}
```

Новый:

```
chain post {
  ... tcp ... ct original packets 1-20 ...
  ... udp ... ct original packets 1-5  ...
}
chain pre {
  ... tcp ... ct reply packets 1-10 ...
  ... udp ... ct reply packets 1-3  ...
}
```

Почему это критично: в 2.0.0 `repeats` доходит до **14**, и **все 24**
стратегии используют `repeats >= 8`. Пример из `general (ALT).bat`:

```
--lua-desync=fake:...:repeats=6
--lua-desync=fakedsplit:...:repeats=5
```

Это ~11 инжектируемых пакетов в одной секции, а старое окно — 6 пакетов.
Хвост десинка просто не обрабатывается.

В старом iptables-бэкенде правило ответа строится с `-o` внутри `PREROUTING`:

```
$ iptables -t mangle -A PREROUTING -o lo -p tcp -j RETURN
iptables v1.8.13 (nf_tables): Can't use --out-interface with PREROUTING
```

Правило не добавляется, ответное направление не фильтруется (и UDP-ответа там
нет вообще). В v2 используется `-i`, а UDP-ответ добавлен.

## Тест 5. Управление процессами

Старый `stop_nfqws` делает `pkill -f nfqws`, то есть убивает **любой** процесс,
в командной строке которого встречается `nfqws`:

```
$ bash -c 'exec -a "TextEditor nfqws-notes.txt" sleep 60' &
$ pkill -f nfqws
RESULT: victim was KILLED (unrelated process)
```

Именно поэтому старый `service.sh run` может убить собственный терминал,
редактор или другой скрипт. В v2 — `pkill -x nfqws2` / `pgrep -x nfqws2`,
совпадение строго по имени процесса:

```
$ bash -c 'exec -a "TextEditor nfqws2-notes.txt" sleep 30' &
$ pkill -x nfqws2
RESULT: decoy survived
```

## Тест 6. `conf.env`

Старый адаптер делает `source conf.env`, то есть конфиг — это исполняемый
shell-код:

```
$ cat conf.env
interface=$(touch /tmp/pwned)any
...
$ source conf.env
$ ls /tmp/pwned
/tmp/pwned            # создан
```

v2 читает конфиг построчно и подставляет только известные ключи:

```
$ load_config conf.env
interface=$(touch /tmp/pwned)any
$ ls /tmp/pwned
ls: cannot access '/tmp/pwned': No such file or directory
```

Побочный эффект того же `source`: имена стратегий с пробелами и скобками
(`general (ALT).bat`) в старом конфиге ломают запуск
(`синтаксическая ошибка рядом с неожиданным маркером «(»`). Поэтому старый
адаптер прогоняет `rename_bat.sh` и переименовывает файлы в
`general_alt.bat` — имена перестают совпадать с Windows-версией.
v2 хранит оригинальные имена и матчит их безопасно.

## Тест 7. Ресурсы

Замер движка сразу после старта, простой 2 секунды, одна и та же стратегия
`general (ALT)` / `general.bat`:

| | `nfqws` v72.9 | `nfqws2` v1.0.8 |
|---|---|---|
| старт | 31 мс | 43 мс |
| RSS | 460 КиБ | 912 КиБ |
| потоков | 1 | 1 |
| CPU в простое | 0 % | 0 % |

Полный старт v2 через `service.sh run` (файрвол + движок + ожидание очереди) —
около **1.2 с**. Цена нового движка — примерно **+0.5 МБ RAM** и +12 мс на
старт. Для машины с 4 ГБ это шум.

## Честные минусы v2

* Работает только на **Linux x86_64** (в комплекте бинарник `nfqws2` x86_64).
* Требует `sudo` для nftables/iptables и NFQUEUE — как и старая версия.
* Не умеет запускать старые `--dpi-desync` стратегии — это осознанно, они
  заменены современными.
* Потребляет на ~0.5 МБ больше памяти, чем старый движок.
* Если папка лежит в домашнем каталоге с правами `700`, v2 копирует стратегии
  в `/tmp/zapret-discord-youtube-v2-<uid>`: `nfqws2` сбрасывает capabilities и
  иначе не может их прочитать. Это автоматически, но объясняет лишний каталог
  в `/tmp`.

## Как повторить

```bash
# старый движок и старые стратегии
curl -fL -o zapret-v72.9.tar.gz \
  https://github.com/bol-van/zapret/releases/download/v72.9/zapret-v72.9.tar.gz
tar -xzf zapret-v72.9.tar.gz
# бинарник: zapret-v72.9/binaries/linux-x86_64/nfqws

# новые стратегии
git clone --depth 1 --branch 2.0.0 \
  https://github.com/Flowseal/zapret-discord-youtube flowseal-2.0.0

# матрица совместимости — см. скрипт из этого репозитория:
#   tools/compare_engines.py (приложен рядом с этим файлом)
```

## Итог

Старый адаптер — это нормальная обвязка вокруг **мёртвой ветки**: движок
`nfqws` v72.9 и стратегии от 28 мая 2026. Пока DPI не менялся, она работает.
Как только вы берёте актуальные стратегии Flowseal 2.0.0 — она не запускает
ни одну из них.

v2 — та же обвязка (меню, сервис, конфиг, ipset, ярлык, автотюн), но с
`nfqws2` и стратегиями 2.0.0 «из коробки»: 24/24 стратегии проходят разбор,
YouTube WS настраивается, окно NFQUEUE покрывает современные цепочки, а
`conf.env` и процессы обрабатываются безопасно.
