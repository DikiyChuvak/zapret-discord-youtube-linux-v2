# Свои стратегии

Сюда можно положить собственные `.bat`-файлы стратегий (современный формат
`winws2` / zapret2, как в `strategies/`). Они появятся в списке стратегий
(`./service.sh strategy list`) и их можно выбрать в конфигурации.

Требования к файлу:

* используется `winws2.exe` и опции `--lua-init` / `--lua-desync` и т.д.;
* есть `--wf-tcp-out=...` и/или `--wf-udp-out=...` — из них берутся порты
  для nftables/iptables;
* можно использовать переменные `%BIN%`, `%LISTS%`, `%LUA%`,
  `%GameFilterTCP%`, `%GameFilterUDP%`, `%YoutubeWSOptions%`,
  `%YoutubeWSProfile%` — они подставляются автоматически.

Проще всего скопировать один из файлов `strategies/general*.bat` под новым
именем и изменить нужные профили.

Пример минимальной стратегии (`my_strategy.bat`):

```bat
@echo off
chcp 65001 > nul

cd /d "%~dp0"
set "BIN=%~dp0bin\"
set "LISTS=%~dp0lists\"
set "LUA=%~dp0lua\"
cd /d %BIN%

start "zapret: %~n0" /min "%BIN%winws2.exe" --wf-tcp-out=80,443,%GameFilterTCP% --wf-udp-out=443,%GameFilterUDP% %YoutubeWSOptions% ^
--lua-init=@"%LUA%blobs.lua" ^
--lua-init=@"%LUA%zapret-lib.lua" ^
--lua-init=@"%LUA%zapret-antidpi.lua" ^
--template=i ^
--ipset-exclude="%LISTS%ipset-exclude.txt" --ipset-exclude="%LISTS%ipset-exclude-user.txt" ^
--new ^
--template=h ^
--hostlist-exclude="%LISTS%list-exclude.txt" --hostlist-exclude="%LISTS%list-exclude-user.txt" ^
--import=i ^
--new ^
%YoutubeWSProfile% ^
--name="Youtube" ^
--filter-tcp=443 ^
--hostlist="%LISTS%list-google.txt" ^
--payload=tls_client_hello ^
--lua-desync=fake:blob=tls_google:tcp_ts=-600000:repeats=6
```

Проверить файл без запуска и без root:

```bash
./service.sh strategy validate my_strategy
```
