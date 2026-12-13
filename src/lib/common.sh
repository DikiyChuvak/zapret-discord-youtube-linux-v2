#!/usr/bin/env bash

# =============================================================================
# Общие функции для всех скриптов zapret-discord-youtube-linux-v2
# =============================================================================

# Guard: проверяем что файл не был уже загружен
[[ -n "${_COMMON_SH_LOADED:-}" ]] && return 0
_COMMON_SH_LOADED=1

# Подключаем константы
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"

# Флаг отладки (можно переопределить в скрипте)
DEBUG=${DEBUG:-false}

# -----------------------------------------------------------------------------
# Логирование
# -----------------------------------------------------------------------------

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1"
}

debug_log() {
    if $DEBUG; then
        echo "[DEBUG] $1" >&2
    fi
}

handle_error() {
    log "Ошибка: $1"
    exit 1
}

show_error() {
    echo -e "\e[31mОшибка: $1\e[0m"
    read -p "Нажмите Enter для продолжения..."
}

# -----------------------------------------------------------------------------
# Проверка зависимостей
# -----------------------------------------------------------------------------

check_dependencies() {
    export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

    # Проект поддерживает только Linux x86_64
    local os arch
    os=$(uname -s)
    arch=$(uname -m)
    if [[ "$os" != "$SUPPORTED_OS" ]]; then
        handle_error "Поддерживается только $SUPPORTED_OS (текущая ОС: $os)"
    fi
    if [[ "$arch" != "$SUPPORTED_ARCH" && "$arch" != "amd64" ]]; then
        handle_error "Поддерживается только $SUPPORTED_ARCH (текущая архитектура: $arch)"
    fi

    local deps=("grep" "sed")

    for dep in "${deps[@]}"; do
        if ! command -v "$dep" >/dev/null 2>&1; then
            handle_error "Не установлена утилита $dep"
        fi
    done

    # Проверяем наличие хотя бы одного бэкенда файрвола
    if ! command -v nft &>/dev/null && ! command -v iptables &>/dev/null; then
        handle_error "Не установлен nftables или iptables. Установите один из них."
    fi
}

# -----------------------------------------------------------------------------
# Работа с конфигурацией
# -----------------------------------------------------------------------------

# Проверка существования conf.env и обязательных полей
# Использование: if check_conf_file "$CONF_FILE"; then ...
check_conf_file() {
    local conf_file="${1:-$CONF_FILE}"

    if [[ ! -f "$conf_file" ]]; then
        return 1
    fi

    local required_fields=("interface" "gamefiltertcp" "gamefilterudp" "strategy")
    for field in "${required_fields[@]}"; do
        if ! grep -q "^${field}=[^[:space:]]" "$conf_file"; then
            return 1
        fi
    done

    # firewall_backend опционален — по умолчанию auto
    if ! grep -q "^firewall_backend=" "$conf_file"; then
        echo "firewall_backend=auto" >> "$conf_file"
    fi

    # youtubews опционален — по умолчанию как в Windows-версии
    if ! grep -q "^youtubews=" "$conf_file"; then
        echo "youtubews=$YOUTUBE_WS_DEFAULT" >> "$conf_file"
    fi

    return 0
}

# Загрузка конфигурации из файла.
# ВАЖНО: не используем `source`, потому что имена современных стратегий
# содержат пробелы и скобки: strategy=general (ALT).bat. Читаем KEY=VALUE
# построчно и присваиваем значения буквально.
load_config() {
    local conf_file="${1:-$CONF_FILE}"

    if [[ ! -f "$conf_file" ]]; then
        handle_error "Файл конфигурации $conf_file не найден"
    fi

    local line key value
    while IFS= read -r line || [[ -n "$line" ]]; do
        # Пропускаем пустые строки и комментарии
        [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
        if [[ "$line" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]]; then
            key="${BASH_REMATCH[1]}"
            value="${BASH_REMATCH[2]}"
            # Снимаем обрамляющие кавычки, если пользователь их поставил
            if [[ ${#value} -ge 2 && "${value:0:1}" == '"' && "${value: -1}" == '"' ]]; then
                value="${value:1:${#value}-2}"
            elif [[ ${#value} -ge 2 && "${value:0:1}" == "'" && "${value: -1}" == "'" ]]; then
                value="${value:1:${#value}-2}"
            fi
            case "$key" in
                interface|gamefiltertcp|gamefilterudp|strategy|youtubews|firewall_backend)
                    printf -v "$key" '%s' "$value"
                    ;;
            esac
        fi
    done < "$conf_file"

    if [[ -z "${interface:-}" ]] || [[ -z "${gamefiltertcp:-}" ]] || [[ -z "${gamefilterudp:-}" ]] || [[ -z "${strategy:-}" ]]; then
        handle_error "Отсутствуют обязательные параметры в конфигурационном файле"
    fi

    # По умолчанию автоопределение бэкенда
    FIREWALL_BACKEND="${firewall_backend:-auto}"
    # YouTube WS: disabled | ws-disorder | ws-disorder2 | ws-fake
    YOUTUBE_WS_MODE="${youtubews:-$YOUTUBE_WS_DEFAULT}"
}

# -----------------------------------------------------------------------------
# Управление nfqws2
# -----------------------------------------------------------------------------

check_nfqws_status() {
    if pgrep -x nfqws2 >/dev/null || pgrep -x nfqws >/dev/null; then
        echo "Демоны nfqws2 запущены."
    else
        echo "Демоны nfqws2 не запущены."
    fi
}

# Остановка всех процессов nfqws/nfqws2
stop_nfqws() {
    elevate pkill -x nfqws2 2>/dev/null || true
    elevate pkill -x nfqws 2>/dev/null || true
}

# -----------------------------------------------------------------------------
# Работа со стратегиями
# -----------------------------------------------------------------------------

# Создание пользовательских списков (их подключают современные стратегии)
ensure_strategies_user_lists() {
    local lists_dir="$REPO_DIR/lists"
    [[ -d "$lists_dir" ]] || return 0

    local f
    for f in ipset-exclude-user.txt list-general-user.txt list-exclude-user.txt; do
        if [[ ! -f "$lists_dir/$f" ]]; then
            : > "$lists_dir/$f"
        fi
        chmod 644 "$lists_dir/$f" 2>/dev/null || true
    done
}

# Проверка и создание конфига (helper для install_service и desktop)
ensure_config_exists() {
    if ! check_conf_file; then
        read -p "Конфигурация отсутствует или неполная. Создать конфигурацию сейчас? (y/n): " answer
        if [[ $answer =~ ^[Yy]$ ]]; then
            create_conf_file
        else
            echo "Операция отменена."
            read -p "Нажмите Enter для продолжения..."
            return 0
        fi
        # Перепроверяем конфигурацию
        if ! check_conf_file; then
            show_error "Файл конфигурации всё ещё некорректен. Операция отменена."
            return 0
        fi
    fi
    return 0
}

# Получение списка доступных стратегий (имена файлов)
# Требует: REPO_DIR, CUSTOM_STRATEGIES_DIR
get_strategies() {
    {
        # Кастомные стратегии
        if [ -d "$CUSTOM_STRATEGIES_DIR" ]; then
            local f
            for f in "$CUSTOM_STRATEGIES_DIR"/*.bat; do
                [[ -f "$f" ]] && basename "$f"
            done
        fi
        # Стратегии из репозитория (современные general*.bat / discord*.bat)
        if [ -d "$REPO_DIR" ]; then
            local f
            for f in "$REPO_DIR"/general*.bat "$REPO_DIR"/discord*.bat; do
                [[ -f "$f" ]] && basename "$f"
            done
        fi
    } | sort -u
}

# Вывод списка стратегий
show_strategies() {
    echo "Доступные стратегии:"
    echo
    get_strategies
}

# Валидация и нормализация названия стратегии.
# Имена современных стратегий содержат пробелы и скобки, поэтому сравниваем
# строки буквально (без regex).
# Возвращает 0 и выводит нормализованное имя, или 1 при ошибке
normalize_strategy() {
    local s="$1"
    local base="${s%.bat}"
    local candidates=("$s" "$base" "${base}.bat" "general_${base}" "general_${base}.bat")

    local strategies_list=()
    mapfile -t strategies_list < <(get_strategies)

    local item cand
    # 1. Точное совпадение
    for cand in "${candidates[@]}"; do
        for item in "${strategies_list[@]}"; do
            if [[ "$item" == "$cand" ]]; then
                echo "$item"
                return 0
            fi
        done
    done

    # 2. Регистронезависимое совпадение
    local cand_lc item_lc
    for cand in "${candidates[@]}"; do
        cand_lc="${cand,,}"
        for item in "${strategies_list[@]}"; do
            item_lc="${item,,}"
            if [[ "$item_lc" == "$cand_lc" ]]; then
                echo "$item"
                return 0
            fi
        done
    done

    # 3. "Слаг"-совпадение: ALT -> general (ALT).bat, "fake tls auto" ->
    #    general (FAKE TLS AUTO).bat и т.п. (как в старом адаптере с
    #    переименованием general_alt.bat).
    local slug_cand
    slug_cand=$(_strategy_slug "$base")
    if [[ -n "$slug_cand" ]]; then
        for item in "${strategies_list[@]}"; do
            if [[ "$(_strategy_slug "${item%.bat}")" == "$slug_cand" ]]; then
                echo "$item"
                return 0
            fi
        done
    fi

    return 1
}

# Приводит имя стратегии к "слагу" для нестрогого поиска:
# "general (FAKE TLS AUTO).bat" -> "faketlsauto"
_strategy_slug() {
    local s="${1,,}"
    s="${s%.bat}"
    s="${s#general}"
    s="${s//[^a-z0-9]/}"
    echo "$s"
}

# Интерактивный выбор стратегии
# Записывает результат в переменную $selected_strategy
select_strategy_interactive() {
    local strategies_list
    mapfile -t strategies_list < <(get_strategies)

    if [ ${#strategies_list[@]} -eq 0 ]; then
        handle_error "Не найдены файлы стратегий .bat"
    fi

    echo "Доступные стратегии:"
    select selected_strategy in "${strategies_list[@]}"; do
        if [ -n "$selected_strategy" ]; then
            log "Выбрана стратегия: $selected_strategy"
            return 0
        fi
        show_error "Неверный выбор. Попробуйте еще раз."
done
}

# Получение полного пути к файлу стратегии
# Возвращает путь к файлу или пустую строку если не найден
get_strategy_path() {
    local strategy="$1"

    if [ -f "$CUSTOM_STRATEGIES_DIR/$strategy" ]; then
        echo "$CUSTOM_STRATEGIES_DIR/$strategy"
    elif [ -f "$REPO_DIR/$strategy" ]; then
        echo "$REPO_DIR/$strategy"
    else
        echo ""
    fi
}

# -----------------------------------------------------------------------------
# YouTube WS (современная фича Windows-версии)
# -----------------------------------------------------------------------------

# Глобальные параметры YouTube WS (аналог %YoutubeWSOptions%)
youtube_ws_options() {
    case "${1:-$YOUTUBE_WS_DEFAULT}" in
        disabled|"")
            echo ""
            ;;
        *)
            echo '--ipcache-hostname=1 --lua-init=@"%LUA%wssize-compensate.lua" --lua-init=@"%LUA%wssize-retry.lua"'
            ;;
    esac
}

# Профиль YouTube WS (аналог %YoutubeWSProfile%)
youtube_ws_profile() {
    local mode="${1:-$YOUTUBE_WS_DEFAULT}"
    local actions extra=""

    case "$mode" in
        disabled|"")
            echo ""
            return 0
            ;;
        ws-disorder)
            actions="--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero"
            ;;
        ws-disorder2)
            actions="--lua-desync=multidisorder:pos=1,sld+2,midsld+2,endhost-3:ip_id=zero"
            ;;
        ws-fake)
            actions="--lua-desync=fake:blob=gz:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5 --lua-desync=multidisorder:pos=1,midsld:ip_id=zero"
            extra="--blob=gz:0x00000000 "
            ;;
        *)
            echo ""
            return 0
            ;;
    esac

    echo "${extra}--name=GooglevideoWS --filter-tcp=443 --hostlist-domains=googlevideo.com --payload=all --in-range=-s1 --lua-desync=wssize_first_retry --lua-desync=wssize_compensate --in-range=x --lua-desync=wssize:wsize=1:scale=1 --payload=tls_client_hello ${actions} --new"
}

# -----------------------------------------------------------------------------
# Парсинг .bat файлов стратегий (современный формат winws2 / zapret2)
# -----------------------------------------------------------------------------

# Разбивает строку на аргументы, соблюдая двойные кавычки.
# Результат — глобальный массив PARSED_ARGS.
split_bat_args() {
    local s="$1"
    PARSED_ARGS=()
    local cur="" instr=0 c i n=${#s}

    for ((i=0; i<n; i++)); do
        c="${s:i:1}"
        if [[ "$c" == '"' ]]; then
            instr=$((1 - instr))
        elif [[ ( "$c" == ' ' || "$c" == $'\t' || "$c" == $'\n' ) && $instr -eq 0 ]]; then
            if [[ -n "$cur" ]]; then
                PARSED_ARGS+=("$cur")
                cur=""
            fi
        else
            cur+="$c"
        fi
    done

    [[ -n "$cur" ]] && PARSED_ARGS+=("$cur")
}

# Парсинг параметров из bat файла современного формата.
# Устанавливает глобальные переменные: tcp_ports, udp_ports, nfqws_params[]
# Требует: USE_GAME_FILTER, USE_GAME_FILTER_TCP, USE_GAME_FILTER_UDP,
#          GAME_FILTER_PORTS, GAME_FILTER_OFF_PORTS, YOUTUBE_WS_MODE
parse_bat_file() {
    local file="$1"
    debug_log "Parsing .bat file: $file"

    if [[ ! -f "$file" ]]; then
        echo "ERROR: strategy file not found: $file" >&2
        return 1
    fi

    local content
    content=$(tr -d '\r' < "$file")

    if [[ "$content" != *winws2.exe* ]]; then
        if [[ "$content" == *winws.exe* ]]; then
            echo "ERROR: '$file' использует устаревший winws (zapret 1.x)." >&2
            echo "       Эта версия работает только со стратегиями winws2 (zapret2)." >&2
        else
            echo "ERROR: в '$file' не найдена команда winws2.exe." >&2
        fi
        return 1
    fi

    # Оставляем только аргументы после winws2.exe
    content="${content#*winws2.exe}"
    # Убираем закрывающую кавычку пути к exe и ведущие пробелы
    content="${content#\"}"
    # Склеиваем строки (Windows ^-переносы и обычные переводы строк)
    content="${content//$'\n'/ }"
    content="${content//$'\r'/ }"

    # Подставляем переменные Windows-стратегий.
    # YouTube WS подставляем первым — его значение может содержать %LUA%.
    local yws_opts yws_prof
    yws_opts=$(youtube_ws_options "$YOUTUBE_WS_MODE")
    yws_prof=$(youtube_ws_profile "$YOUTUBE_WS_MODE")
    content="${content//%YoutubeWSOptions%/$yws_opts}"
    content="${content//%YoutubeWSProfile%/$yws_prof}"

    content="${content//%LUA%/lua/}"
    content="${content//%BIN%/bin/}"
    content="${content//%LISTS%/lists/}"

    # GameFilter
    if [ "$USE_GAME_FILTER" = true ]; then
        content="${content//%GameFilterTCP%/$GAME_FILTER_PORTS}"
        content="${content//%GameFilterUDP%/$GAME_FILTER_PORTS}"
        content="${content//%GameFilter%/$GAME_FILTER_PORTS}"
    else
        # Если фильтр выключен — аккуратно убираем его из списков портов
        content="${content//,%GameFilter%/}"
        content="${content//%GameFilter%,/}"
        content="${content//,%GameFilterTCP%/}"
        content="${content//%GameFilterTCP%,/}"
        content="${content//,%GameFilterUDP%/}"
        content="${content//%GameFilterUDP%,/}"
        # Одиночные вхождения (профили GameFilter) превращаем в неиспользуемый порт
        content="${content//%GameFilterTCP%/$GAME_FILTER_OFF_PORTS}"
        content="${content//%GameFilterUDP%/$GAME_FILTER_OFF_PORTS}"
        content="${content//%GameFilter%/$GAME_FILTER_OFF_PORTS}"
    fi

    # Windows-переносы вида "^\n" уже склеены; оставшиеся "^" — просто разделители
    content="${content//^/ }"

    split_bat_args "$content"

    tcp_ports=""
    udp_ports=""
    nfqws_params=()

    local tok
    for tok in "${PARSED_ARGS[@]}"; do
        case "$tok" in
            # WinDivert-фильтры — на Linux не нужны, из них берём только порты
            --wf-tcp-out=*) tcp_ports="${tok#*=}" ;;
            --wf-udp-out=*) udp_ports="${tok#*=}" ;;
            --wf-tcp=*)     tcp_ports="${tok#*=}" ;;
            --wf-udp=*)     udp_ports="${tok#*=}" ;;
            --wf-*)         : ;;
            *)
                nfqws_params+=("$tok")
                ;;
        esac
    done

    if [[ -z "$tcp_ports" && -z "$udp_ports" ]]; then
        echo "ERROR: в '$file' не найдены --wf-tcp-out/--wf-udp-out" >&2
        return 1
    fi

    debug_log "TCP ports: $tcp_ports"
    debug_log "UDP ports: $udp_ports"
    debug_log "nfqws2 params: ${nfqws_params[*]}"
    return 0
}

# -----------------------------------------------------------------------------
# Запуск nfqws2
# -----------------------------------------------------------------------------

# nfqws2 после старта сбрасывает все capabilities, кроме CAP_NET_ADMIN и
# CAP_NET_RAW (см. dropcaps() в zapret2). Поэтому даже root без
# CAP_DAC_OVERRIDE не может читать файлы, если какой-то родительский каталог
# закрыт для остальных (например, домашний каталог с правами 700). В таком
# случае готовим копию стратегий в /tmp и запускаем nfqws2 оттуда.
_ancestors_other_exec() {
    local p
    p=$(realpath -m "$1") || return 1
    while [[ "$p" != "/" ]]; do
        local mode
        mode=$(stat -c '%a' "$p" 2>/dev/null) || return 1
        (( (8#$mode & 1) != 0 )) || return 1
        p=$(dirname "$p")
    done
    return 0
}

_repo_other_readable() {
    [[ -z "$(find "$REPO_DIR" -type f ! -perm -004 -print -quit 2>/dev/null)" ]]
}

# Возвращает каталог, из которого нужно запускать nfqws2.
prepare_nfqws_runtime_dir() {
    if _ancestors_other_exec "$REPO_DIR" && _repo_other_readable; then
        echo "$REPO_DIR"
        return 0
    fi

    local uid
    uid=$(id -u)
    local run_dir="${TMPDIR:-/tmp}/zapret-discord-youtube-v2-$uid"

    debug_log "Стратегии недоступны после сброса capabilities, копирую в $run_dir"

    if ! rm -rf "$run_dir" 2>/dev/null; then
        elevate rm -rf "$run_dir" 2>/dev/null || true
    fi
    if ! mkdir -p "$run_dir" 2>/dev/null; then
        elevate mkdir -p "$run_dir" || handle_error "Не удалось создать $run_dir"
    fi

    if ! cp -a "$REPO_DIR/." "$run_dir/" 2>/dev/null; then
        elevate cp -a "$REPO_DIR/." "$run_dir/" || handle_error "Не удалось скопировать стратегии в $run_dir"
    fi
    if ! chmod -R a+rX "$run_dir" 2>/dev/null; then
        elevate chmod -R a+rX "$run_dir" 2>/dev/null || true
    fi

    echo "$run_dir"
}

# Запуск процесса nfqws2
# Требует: NFQWS_PATH, REPO_DIR, NFT_MARK, NFT_QUEUE_NUM, nfqws_params[]
start_nfqws() {
    log "Запуск процесса nfqws2..."
    stop_nfqws

    local run_dir
    run_dir=$(prepare_nfqws_runtime_dir) || handle_error "Не удалось подготовить каталог стратегий"
    cd "$run_dir" || handle_error "Не удалось перейти в директорию $run_dir"

    local full_params=(
        "$NFQWS_PATH"
        --daemon
        --fwmark="$NFT_MARK"
        --qnum="$NFT_QUEUE_NUM"
    )

    local params
    for params in "${nfqws_params[@]}"; do
        full_params+=("$params")
    done

    debug_log "Запуск NFQWS2 с параметрами: ${full_params[*]}"
    elevate "${full_params[@]}" ||
        handle_error "Ошибка при запуске nfqws2"
}

# -----------------------------------------------------------------------------
# Проверка стратегии через nfqws2 --dry-run (не требует root)
# -----------------------------------------------------------------------------

validate_strategy_file() {
    local file="$1"
    local saved_dir="$PWD"

    # Переменные для parse_bat_file
    USE_GAME_FILTER=false
    USE_GAME_FILTER_TCP=false
    USE_GAME_FILTER_UDP=false

    if ! parse_bat_file "$file"; then
        return 1
    fi

    cd "$REPO_DIR" || return 1
    local rc=0
    "$NFQWS_PATH" --dry-run --fwmark="$NFT_MARK" --qnum="$NFT_QUEUE_NUM" \
        "${nfqws_params[@]}" >/tmp/zapret-v2-validate.log 2>&1 || rc=$?
    cd "$saved_dir" || true

    if [[ $rc -ne 0 ]]; then
        cat /tmp/zapret-v2-validate.log >&2
        return 1
    fi
    return 0
}

# -----------------------------------------------------------------------------
# Основная функция запуска zapret
# -----------------------------------------------------------------------------

# Запуск zapret с указанной конфигурацией
# Использует глобальные переменные из conf.env: interface, gamefiltertcp, gamefilterudp, strategy, youtubews
# Требует: REPO_DIR, NFQWS_PATH
run_zapret() {
    # Остановка предыдущего экземпляра
    stop_nfqws
    firewall_clear
    sleep 1

    # Установка USE_GAME_FILTER
    if [ "$gamefiltertcp" == "true" ] && [ "$gamefilterudp" == "true" ]; then
        USE_GAME_FILTER=true
        USE_GAME_FILTER_TCP=true
        USE_GAME_FILTER_UDP=true
        log "GameFilterTCP и GameFilterUDP включен"
    elif [ "$gamefiltertcp" == "true" ]; then
        USE_GAME_FILTER=true
        USE_GAME_FILTER_TCP=true
        USE_GAME_FILTER_UDP=false
        log "GameFilterTCP включен"
    elif [ "$gamefilterudp" == "true" ]; then
        USE_GAME_FILTER=true
        USE_GAME_FILTER_TCP=false
        USE_GAME_FILTER_UDP=true
        log "GameFilterUDP включен"
    else
        USE_GAME_FILTER=false
        USE_GAME_FILTER_TCP=false
        USE_GAME_FILTER_UDP=false
        log "GameFilter выключен"
    fi

    YOUTUBE_WS_MODE="${youtubews:-$YOUTUBE_WS_DEFAULT}"
    log "YouTube WS: $YOUTUBE_WS_MODE"

    # Нормализуем имя стратегии (ALT2 -> general (ALT2).bat и т.п.)
    local normalized
    if normalized=$(normalize_strategy "$strategy"); then
        strategy="$normalized"
    fi

    # Получаем путь к стратегии
    local strategy_path
    strategy_path=$(get_strategy_path "$strategy")
    if [ -z "$strategy_path" ]; then
        handle_error "Указанный .bat файл стратегии $strategy не найден"
    fi

    # Парсим стратегию
    parse_bat_file "$strategy_path" || handle_error "Не удалось разобрать стратегию $strategy"

    # Настройка файрвола
    local backend
    backend=$(detect_firewall_backend) || handle_error "Не удалось определить бэкенд файрвола"
    log "Настройка $backend..."
    firewall_setup "$tcp_ports" "$udp_ports" "$interface" ||
        handle_error "Ошибка при настройке $backend"

    # Запуск nfqws2
    start_nfqws
    log "Настройка успешно завершена"
}
