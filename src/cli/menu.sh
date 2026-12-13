#!/usr/bin/env bash

# =============================================================================
# CLI: Главное меню и справка
# =============================================================================

# Главная справка
show_usage() {
    echo "Usage: $(basename "$0") <command> [options]"
    echo
    echo "Commands:"
    echo "    service        Manage the system service"
    echo "    config         Manage configuration"
    echo "    strategy       Manage strategies"
    echo "    download-deps  Download/update nfqws2 (zapret2) and strategies"
    echo "    desktop        Manage desktop shortcut"
    echo "    run            Run interactively (without installing service)"
    echo "    setup-permissions  Setup NOPASSWD for nft/iptables/nfqws2"
    echo
    echo "Internal commands:"
    echo "    daemon         Run zapret daemon (called by service)"
    echo "    kill           Stop nfqws2 and clear nftables"
    echo
    echo "Run '$(basename "$0") <command> --help' for command-specific help."
    echo
    echo "Examples:"
    echo "    $(basename "$0") service install"
    echo "    $(basename "$0") config set 'general (ALT)'"
    echo "    $(basename "$0") strategy list"
    echo "    $(basename "$0") download-deps"
    echo "    $(basename "$0") desktop install"
    echo "    $(basename "$0") run -s 'general (ALT)'"
}

# Получение текущего режима YouTube WS из conf.env
get_youtubews_mode() {
    local mode=""
    if [[ -f "$CONF_FILE" ]]; then
        mode=$(grep '^youtubews=' "$CONF_FILE" | tail -n1 | cut -d= -f2-)
    fi
    echo "${mode:-нет конфигурации}"
}

# Переключение режима YouTube WS
change_youtubews_mode() {
    echo ""
    echo "Текущий режим YouTube WS: $(get_youtubews_mode)"
    echo ""
    echo "1) ws-disorder  (по умолчанию, как в Windows)"
    echo "2) ws-disorder2"
    echo "3) ws-fake"
    echo "4) disabled"
    echo "0) Назад"
    read -p "Выберите режим: " choice

    local mode
    case "$choice" in
        1) mode="ws-disorder" ;;
        2) mode="ws-disorder2" ;;
        3) mode="ws-fake" ;;
        4) mode="disabled" ;;
        0) return 0 ;;
        *) show_error "Неверный выбор"; return 0 ;;
    esac

    if [[ ! -f "$CONF_FILE" ]]; then
        show_error "Сначала создайте конфигурацию (пункт 3)"
        return 0
    fi

    # Обновляем только строку youtubews
    if grep -q '^youtubews=' "$CONF_FILE"; then
        sed -i "s|^youtubews=.*|youtubews=$mode|" "$CONF_FILE"
    else
        echo "youtubews=$mode" >> "$CONF_FILE"
    fi
    echo "YouTube WS: $mode"

    _load_init_backend >/dev/null 2>&1 || true
    local svc_status=0
    check_service_status >/dev/null 2>&1 || svc_status=$?
    if [ $svc_status -eq 2 ]; then
        read -p "Сервис активен. Перезапустить сервис? (Y/n): " answer
        if [[ ${answer:-Y} =~ ^[Yy]$ ]]; then
            restart_service
        fi
    fi
    read -p "Нажмите Enter для продолжения..."
}

# Основное меню управления
show_menu() {
    clear
    echo "░▒▓████████▓▒░░▒▓██████▓▒░░▒▓███████▓▒░░▒▓███████▓▒░░▒▓████████▓▒░▒▓████████▓▒░ "
    echo "       ░▒▓█▓▒░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░         ░▒▓█▓▒░     "
    echo "     ░▒▓██▓▒░░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░         ░▒▓█▓▒░     "
    echo "   ░▒▓██▓▒░  ░▒▓████████▓▒░▒▓███████▓▒░░▒▓███████▓▒░░▒▓██████▓▒░    ░▒▓█▓▒░     "
    echo " ░▒▓██▓▒░    ░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░      ░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░         ░▒▓█▓▒░     "
    echo "░▒▓█▓▒░      ░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░      ░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░         ░▒▓█▓▒░     "
    echo "░▒▓████████▓▒░▒▓█▓▒░░▒▓█▓▒░▒▓█▓▒░      ░▒▓█▓▒░░▒▓█▓▒░▒▓████████▓▒░  ░▒▓█▓▒░     "
    echo "=============================================================================="
    echo " Linux v2 (zapret2 / nfqws2)"
    echo "=============================================================================="
    echo "1) Запустить (без установки сервиса)"
    echo "2) Управление сервисом"
    echo "3) Изменить конфигурацию"
    echo "4) Управление зависимостями"
    echo "5) Управление ярлыком на рабочем столе"
    echo "6) Настроить работу без пароля"
    echo "7) Сменить режим ipset [Текущий - $(get_mode_ipset)]"
    echo "8) YouTube WS [Текущий - $(get_youtubews_mode)]"
    echo "0) Выход"
    echo "=============================================================================="
    echo ""
    read -p "Выберите действие: " choice
     case $choice in
    1) run_zapret_command || show_error "Не удалось запустить zapret" ;;
    2) show_service_menu ;;
    3) create_conf_file || show_error "Не удалось создать конфигурацию"
       read -p "Нажмите Enter для продолжения..." ;;
    4) show_dependencies_menu ;;
    5) show_desktop_menu ;;
    6) setup_permissions || show_error "Не удалось настроить разрешения" ;;
    7) change_mode_ipset "$(get_mode_ipset)" || show_error "Не удалось сменить режим ipset" ;;
    8) change_youtubews_mode ;;
    0) exit 0 ;;
    *) show_error "Неверный выбор" ;;
    esac
}

# Запуск интерактивного меню
run_interactive() {
    while true; do
        show_menu
    done
    echo ""
    read -p "Нажмите Enter для выхода..."
}
