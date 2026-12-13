#!/usr/bin/env bash

# =============================================================================
# CLI: Управление стратегиями
# =============================================================================

# Справка для strategy
show_strategy_usage() {
    echo "Usage: $(basename "$0") strategy <command>"
    echo
    echo "Commands:"
    echo "    list              List available strategies"
    echo "    validate [NAME]   Check strategy/stategies with nfqws2 --dry-run"
    echo
    echo "Examples:"
    echo "    $(basename "$0") strategy list"
    echo "    $(basename "$0") strategy validate"
    echo "    $(basename "$0") strategy validate 'general (ALT)'"
}

# Текущий режим YouTube WS из conf.env (если есть)
_strategy_conf_youtubews() {
    local mode=""
    if [[ -f "$CONF_FILE" ]]; then
        mode=$(grep '^youtubews=' "$CONF_FILE" | tail -n1 | cut -d= -f2-)
    fi
    echo "${mode:-$YOUTUBE_WS_DEFAULT}"
}

# Проверка одной или всех стратегий
validate_strategies() {
    local name="${1:-}"
    local failed=0
    local list=()

    if [[ -n "$name" ]]; then
        local normalized
        if ! normalized=$(normalize_strategy "$name"); then
            echo "Стратегия не найдена: $name"
            show_strategies
            return 1
        fi
        list=("$normalized")
    else
        mapfile -t list < <(get_strategies)
    fi

    export YOUTUBE_WS_MODE
    YOUTUBE_WS_MODE="$(_strategy_conf_youtubews)"

    local s path
    for s in "${list[@]}"; do
        path=$(get_strategy_path "$s")
        if [[ -z "$path" ]]; then
            echo "[SKIP] $s (файл не найден)"
            continue
        fi
        if validate_strategy_file "$path"; then
            echo "[ OK ] $s"
        else
            echo "[FAIL] $s"
            failed=$((failed + 1))
        fi
    done

    if [[ $failed -gt 0 ]]; then
        echo ""
        echo "Стратегий с ошибками: $failed"
        return 1
    fi
    return 0
}

# Обработчик команды strategy
handle_strategy_command() {
    case "${1:-}" in
        list)
            show_strategies
            ;;
        validate)
            shift
            validate_strategies "${1:-}"
            ;;
        -h|--help|"")
            show_strategy_usage
            ;;
        *)
            echo "Unknown strategy command: $1"
            show_strategy_usage
            exit 1
            ;;
    esac
}
