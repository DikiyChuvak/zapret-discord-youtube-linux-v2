#!/usr/bin/env bash

# =============================================================================
# CLI: Загрузка зависимостей
# =============================================================================

# Справка для download-deps
show_download_deps_usage() {
    echo "Usage: $(basename "$0") download-deps [options]"
    echo
    echo "Download/update nfqws2 (zapret2) and Flowseal strategies."
    echo
    echo "Options:"
    echo "    -d, --default               Use recommended versions (non-interactive)"
    echo "    -z, --zapret-version VER    zapret2 version (e.g., v1.0.8, latest)"
    echo "    -s, --strat-version VER     Strategy version (commit hash or tag)"
    echo "    -h, --help                  Show this help"
    echo
    echo "Note: modern strategies are already bundled under strategies/."
    echo "      -s updates them from Flowseal/zapret-discord-youtube."
    echo
    echo "Examples:"
    echo "    $(basename "$0") download-deps                    # Interactive mode"
    echo "    $(basename "$0") download-deps --default          # Recommended nfqws2"
    echo "    $(basename "$0") download-deps -z v1.0.8 -s 2.0.0 # Specific versions"
}

# Подменю управления зависимостями
show_dependencies_menu() {
    clear
    echo ""
    echo "=== Управление зависимостями ==="
    echo "1. Скачать nfqws2 (интерактивный выбор версии)"
    echo "2. Скачать рекомендованные версии"
    echo "3. Обновить стратегии из Flowseal"
    echo "4. Показать список стратегий"
    echo "0. Назад"
    read -p "Выберите действие: " choice
    case $choice in
    1)
        handle_download_deps_command || show_error "Не удалось загрузить зависимости"
        read -p "Нажмите Enter для продолжения..."
        ;;
    2)
        handle_download_deps_command --default || show_error "Не удалось загрузить зависимости"
        read -p "Нажмите Enter для продолжения..."
        ;;
    3)
        update_strategies_from_repo "$MAIN_REPO_REV" || show_error "Не удалось обновить стратегии"
        read -p "Нажмите Enter для продолжения..."
        ;;
    4)
        show_strategies
        read -p "Нажмите Enter для продолжения..."
        ;;
    0) return ;;
    *)
        show_error "Неверный выбор"
        show_dependencies_menu
        ;;
    esac
}

# Обработчик команды download-deps
handle_download_deps_command() {
    local zapret_version=""
    local strat_version=""
    local interactive=true
    local use_defaults=false

    # Парсинг аргументов
    while [[ $# -gt 0 ]]; do
        case $1 in
            -z|--zapret-version)
                zapret_version="$2"
                interactive=false
                shift 2
                ;;
            -s|--strat-version)
                strat_version="$2"
                interactive=false
                shift 2
                ;;
            -d|--default)
                use_defaults=true
                interactive=false
                shift
                ;;
            -h|--help)
                show_download_deps_usage
                return 0
                ;;
            *)
                echo "Unknown option: $1"
                show_download_deps_usage
                return 1
                ;;
        esac
    done

    # Режим с флагом --default
    if [[ "$use_defaults" == true ]]; then
        echo "Загрузка зависимостей (рекомендованные версии)"
        echo ""
        zapret_version="$ZAPRET_RECOMMENDED_VERSION"
        strat_version=""
    elif [[ "$interactive" == true ]]; then
        echo "Загрузка зависимостей (nfqws2 + стратегии)"
        echo ""

        select_zapret_version_interactive
        zapret_version="$selected_zapret_version"

        echo ""

        select_strategy_version_interactive
        strat_version="$selected_strat_version"
    fi

    # Проверяем утилиты (нужны для скачивания/обновления)
    check_download_tools

    # Если выбрана версия nfqws2
    if [[ -n "$zapret_version" ]]; then
        echo ""
        echo "Загрузка nfqws2 (version: $zapret_version)..."
        download_nfqws "$zapret_version"
    else
        echo ""
        echo "Пропуск загрузки nfqws2"
    fi

    # Если выбрана версия стратегий
    if [[ -n "$strat_version" ]]; then
        echo ""
        echo "Загрузка стратегий (version: $strat_version)..."
        update_strategies_from_repo "$strat_version"
    else
        echo ""
        echo "Стратегии используются встроенные (современные winws2)."
    fi

    ensure_strategies_user_lists

    echo ""
    echo "Готово."
    return 0
}
