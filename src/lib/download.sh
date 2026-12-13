#!/usr/bin/env bash

# =============================================================================
# Функции для скачивания зависимостей (nfqws2 из zapret2, стратегии)
# =============================================================================

# Guard: проверяем что файл не был уже загружен
[[ -n "${_DOWNLOAD_SH_LOADED:-}" ]] && return 0
_DOWNLOAD_SH_LOADED=1

# Подключаем зависимости
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# -----------------------------------------------------------------------------
# Проверка утилит, нужных только для скачивания/обновления
# -----------------------------------------------------------------------------

check_download_tools() {
    local dep
    for dep in git curl tar; do
        if ! command -v "$dep" >/dev/null 2>&1; then
            handle_error "Для download-deps требуется утилита $dep"
        fi
    done
}

# -----------------------------------------------------------------------------
# Скачивание nfqws2 бинарника из bol-van/zapret2
# -----------------------------------------------------------------------------

# Определение платформы для скачивания бинарника.
# Поддерживается только Linux x86_64.
detect_platform_dir() {
    local os arch

    os=$(uname -s)
    arch=$(uname -m)

    if [[ "$os" != "$SUPPORTED_OS" ]]; then
        handle_error "Поддерживается только $SUPPORTED_OS (текущая ОС: $os)"
    fi

    case "$arch" in
        x86_64|amd64)
            echo "linux-x86_64"
            ;;
        *)
            handle_error "Поддерживается только $SUPPORTED_ARCH (текущая архитектура: $arch)"
            ;;
    esac
}

# Получение версии zapret2 из GitHub
resolve_zapret_version() {
    local version="${1:-latest}"

    if [[ "$version" != "latest" ]]; then
        echo "$version"
        return
    fi

    local tag
    tag=$(curl -fsSL "https://api.github.com/repos/${ZAPRET_REPO}/releases/latest" \
        | grep -oP '"tag_name":\s*"\K(.*?)(?=")' || true)

    [[ -z "$tag" ]] && handle_error "Не удалось определить последний релиз zapret2"
    echo "$tag"
}

# Скачивание релиза zapret2
download_zapret_release() {
    local tag="$1"
    local archive="zapret2-${tag}.tar.gz"
    local url="https://github.com/${ZAPRET_REPO}/releases/download/${tag}/${archive}"
    local tmp="/tmp/${archive}"

    rm -f "$tmp" 2>/dev/null || elevate rm -f "$tmp" 2>/dev/null || true

    log "Скачивание zapret2: $url" >&2
    curl -fL "$url" -o "$tmp" || handle_error "Ошибка при скачивании zapret2"
    echo "$tmp"
}

# Извлечение бинарника nfqws2 из архива
extract_nfqws_binary() {
    local archive="$1"
    local platform_dir="$2"
    local out_dir="$3"
    local binary_name="$NFQWS_BINARY"
    local tmpdir
    tmpdir=$(mktemp -d)

    log "Извлечение архива zapret2..." >&2
    tar -xzf "$archive" -C "$tmpdir" || handle_error "Ошибка при извлечении архива"

    local bin_path
    bin_path=$(find "$tmpdir" -type f -path "*binaries/${platform_dir}/${binary_name}" | head -n1 || true)

    if [[ -z "$bin_path" ]]; then
        # Резервный поиск по имени бинарника
        bin_path=$(find "$tmpdir" -type f -name "$binary_name" | grep "binaries/" | head -n1 || true)
    fi

    [[ -z "$bin_path" ]] && handle_error "Бинарник ${binary_name} не найден для платформы ${platform_dir}"

    cp "$bin_path" "${out_dir}/${binary_name}"
    chmod +x "${out_dir}/${binary_name}"

    log "Бинарник сохранён: ${out_dir}/${binary_name}" >&2
    rm -rf "$tmpdir" "$archive"
}

# Главная функция скачивания nfqws2
# Требует: BASE_DIR или NFQWS_PATH
download_nfqws() {
    local version="${1:-latest}"
    local out_dir="${BASE_DIR:-$(dirname "$NFQWS_PATH")}"

    log "Скачивание nfqws2 (версия: $version)..." >&2

    local platform tag archive

    platform=$(detect_platform_dir) || return 1
    log "Определена платформа: $platform" >&2

    tag=$(resolve_zapret_version "$version") || return 1
    if [[ -z "$tag" ]]; then
        show_error "Не удалось определить версию zapret2"
        return 1
    fi
    log "Используется версия релиза: $tag" >&2

    archive=$(download_zapret_release "$tag") || return 1
    if [[ ! -f "$archive" ]]; then
        show_error "Архив zapret2 не был скачан"
        return 1
    fi
    extract_nfqws_binary "$archive" "$platform" "$out_dir" || return 1

    if [[ ! -f "$out_dir/$NFQWS_BINARY" ]]; then
        show_error "Бинарник $NFQWS_BINARY не был создан"
        return 1
    fi

    log "Бинарник $NFQWS_BINARY успешно загружен" >&2
    return 0
}

# -----------------------------------------------------------------------------
# Обновление стратегий из Windows-репозитория Flowseal
# -----------------------------------------------------------------------------

# Скачивает современные стратегии (bat + lists + lua + bin blobs) в REPO_DIR.
# Пользовательские списки сохраняются.
update_strategies_from_repo() {
    local version="${1:-$MAIN_REPO_REV}"
    local tmpdir
    tmpdir=$(mktemp -d)
    local clone_dir="$tmpdir/repo"

    log "Клонирование стратегий Flowseal (версия: $version)..."

    if [[ "$version" =~ ^[0-9a-f]{40}$ ]]; then
        git clone "$REPO_URL" "$clone_dir" || {
            rm -rf "$tmpdir"
            handle_error "Ошибка при клонировании репозитория стратегий"
        }
        git -C "$clone_dir" checkout "$version" || {
            rm -rf "$tmpdir"
            handle_error "Ошибка при переключении на коммит '$version'"
        }
    else
        git clone --branch "$version" --depth 1 "$REPO_URL" "$clone_dir" || {
            rm -rf "$tmpdir"
            handle_error "Ошибка при клонировании репозитория стратегий"
        }
    fi

    mkdir -p "$REPO_DIR" "$REPO_DIR/lists" "$REPO_DIR/lua" "$REPO_DIR/bin"

    # Сохраняем пользовательские списки
    local keep_dir="$tmpdir/keep"
    mkdir -p "$keep_dir"
    local f
    for f in ipset-exclude-user.txt list-general-user.txt list-exclude-user.txt; do
        [[ -f "$REPO_DIR/lists/$f" ]] && cp "$REPO_DIR/lists/$f" "$keep_dir/$f"
    done

    # .bat стратегии (кроме service.bat)
    find "$clone_dir" -maxdepth 1 -type f -name "*.bat" ! -name "service.bat" \
        -exec cp -f {} "$REPO_DIR/" \;

    # Списки, Lua и blob-файлы
    [[ -d "$clone_dir/lists" ]] && cp -f "$clone_dir/lists/"* "$REPO_DIR/lists/" 2>/dev/null || true
    [[ -d "$clone_dir/lua" ]]   && cp -f "$clone_dir/lua/"*   "$REPO_DIR/lua/"   2>/dev/null || true
    if [[ -d "$clone_dir/bin" ]]; then
        find "$clone_dir/bin" -maxdepth 1 -type f -name "*.bin" \
            -exec cp -f {} "$REPO_DIR/bin/" \;
    fi

    # Восстанавливаем пользовательские списки
    for f in ipset-exclude-user.txt list-general-user.txt list-exclude-user.txt; do
        if [[ -f "$keep_dir/$f" ]]; then
            cp -f "$keep_dir/$f" "$REPO_DIR/lists/$f"
        fi
    done

    ensure_strategies_user_lists
    rm -rf "$tmpdir"
    log "Стратегии обновлены."
}

# -----------------------------------------------------------------------------
# Получение списка версий из GitHub
# -----------------------------------------------------------------------------

# Получение списка git тегов из удалённого репозитория
get_git_tags() {
    local repo_url="$1"

    git ls-remote --tags --sort=-v:refname "$repo_url" 2>/dev/null | \
        grep -v '\^{}' | \
        awk '{print $2}' | \
        sed 's|refs/tags/||' || echo ""
}

# -----------------------------------------------------------------------------
# Интерактивный выбор версий
# -----------------------------------------------------------------------------

# Интерактивный выбор версии nfqws2
# Записывает результат в переменную $selected_zapret_version
select_zapret_version_interactive() {
    clear
    echo "Выберите версию zapret2 (nfqws2):"
    echo ""
    echo "1) $ZAPRET_RECOMMENDED_VERSION (Рекомендованная, протестированная)"
    echo "2) latest (Последняя доступная версия)"
    echo "3) Ввести версию вручную"
    echo "4) Выбрать из доступных версий"
    echo "5) Пропустить (использовать текущий бинарник)"
    echo ""

    read -p "Ваш выбор [1-5]: " choice

    case $choice in
        1) selected_zapret_version="$ZAPRET_RECOMMENDED_VERSION" ;;
        2) selected_zapret_version="latest" ;;
        3)
            read -p "Введите версию (тег): " selected_zapret_version
            if [[ -z "$selected_zapret_version" ]]; then
                show_error "Версия не может быть пустой!"
                select_zapret_version_interactive
            fi
            ;;
        4)
            echo "Загрузка списка версий..."
            local tags
            tags=$(get_git_tags "https://github.com/${ZAPRET_REPO}")

            if [[ -z "$tags" ]]; then
                show_error "Теги не найдены в репозитории"
                return 0
            fi

            local tag_array=()
            while IFS= read -r line; do
                tag_array+=("$line")
            done <<< "$tags"

            if [[ ${#tag_array[@]} -eq 0 ]]; then
                show_error "Теги не найдены в репозитории"
                return 0
            fi

            local final_array=()
            final_array+=("$ZAPRET_RECOMMENDED_VERSION (рекомендованная)")

            local tag
            for tag in "${tag_array[@]}"; do
                if [[ "$tag" != "$ZAPRET_RECOMMENDED_VERSION" ]]; then
                    final_array+=("$tag")
                fi
            done

            echo ""
            echo "Доступные версии (рекомендованная первая, остальные от новых к старым):"
            select tag in "${final_array[@]}"; do
                if [[ -n "$tag" ]]; then
                    selected_zapret_version="${tag% (рекомендованная)}"
                    echo "Выбрана версия: $selected_zapret_version"
                    break
                fi
                show_error "Неверный выбор. Попробуйте еще раз."
            done
            ;;
        5)
            echo -e "Пропуск загрузки nfqws2\n"
            selected_zapret_version=""
            return 0
            ;;
        *)
            show_error "Такого варианта нет"
            select_zapret_version_interactive
            ;;
    esac
}

# Интерактивный выбор версии стратегий
# Записывает результат в переменную $selected_strat_version
select_strategy_version_interactive() {
    clear
    echo "Выберите версию стратегий Flowseal:"
    echo ""
    echo "1) Оставить текущие (встроенные современные стратегии)"
    echo "2) $MAIN_REPO_REV (2.0.0, рекомендованная)"
    echo "3) Ввести хеш/тег вручную"
    echo "4) Выбрать из доступных тегов"
    echo ""

    read -p "Ваш выбор [1-4]: " choice

    case $choice in
        1)
            selected_strat_version=""
            ;;
        2)
            selected_strat_version="$MAIN_REPO_REV"
            ;;
        3)
            read -p "Введите хеш коммита или тег: " selected_strat_version
            if [[ -z "$selected_strat_version" ]]; then
                show_error "Версия не может быть пустой!"
                select_strategy_version_interactive
            fi
            ;;
        4)
            echo "Загрузка списка тегов..."
            local tags
            tags=$(get_git_tags "$REPO_URL")

            if [[ -z "$tags" ]]; then
                show_error "Теги не найдены в репозитории"
                select_strategy_version_interactive
                return 0
            fi

            local tag_array=()
            while IFS= read -r line; do
                tag_array+=("$line")
            done <<< "$tags"

            if [[ ${#tag_array[@]} -eq 0 ]]; then
                show_error "Теги не найдены в репозитории"
                select_strategy_version_interactive
                return 0
            fi

            echo ""
            echo "Доступные теги (от новых к старым):"
            local tag
            select tag in "${tag_array[@]}"; do
                if [[ -n "$tag" ]]; then
                    selected_strat_version="$tag"
                    echo "Выбран тег: $tag"
                    break
                fi
                show_error "Неверный выбор. Попробуйте еще раз."
            done
            ;;
        *)
            show_error "Такого варианта нет"
            select_strategy_version_interactive
            ;;
    esac
}
