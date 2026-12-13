#!/usr/bin/env bash

# =============================================================================
# Общие константы для zapret-discord-youtube-linux-v2
# =============================================================================
#
# Версия 2 адаптирована под современный движок zapret2 (bol-van/zapret2).
# Оригинальный Linux-адаптер использовал старый nfqws из bol-van/zapret и
# стратегии формата winws (--dpi-desync=...). Windows-версия Flowseal давно
# перешла на zapret2 (winws2 + Lua: --lua-init/--lua-desync/--template/...).
# Здесь Linux-обвязка работает с nfqws2 и теми же современными .bat-стратегиями.
# =============================================================================

# Guard: проверяем что файл не был уже загружен
[[ -n "${_CONSTANTS_SH_LOADED:-}" ]] && return 0
_CONSTANTS_SH_LOADED=1

# Имя сервиса (используется во всех init-backends)
SERVICE_NAME="zapret_discord_youtube_v2"

# Название для ярлыков/описаний
APP_NAME="Zapret Discord YouTube (Linux v2)"

# Выбор бэкенда файрвола: auto, nftables, iptables
FIREWALL_BACKEND="auto"

# nftables настройки
NFT_TABLE="inet zapretunix"
NFT_CHAIN="post"
NFT_CHAIN_PRE="pre"
NFT_QUEUE_NUM=220
NFT_MARK="0x40000000"
NFT_RULE_COMMENT="Added by zapret script"

# iptables настройки
IPT_CHAIN="zapret"
IPT_CHAIN_REPLY="reply"
IPT_TABLE="mangle"

# Ipset настройки
LOADED="Loaded (Ipset + Lists)"
ANY="Any (Весь траффик)"
NONE="None (Только Lists)"

# GameFilter
GAME_FILTER_PORTS="1024-65535"
GAME_FILTER_OFF_PORTS="12"

# YouTube WS (аналог одноимённой настройки Windows-версии)
# Возможные значения: disabled, ws-disorder, ws-disorder2, ws-fake
YOUTUBE_WS_DEFAULT="ws-disorder"

# Репозиторий со стратегиями (современная Windows-версия Flowseal)
REPO_URL="https://github.com/Flowseal/zapret-discord-youtube"
# 2.0.0 (zapret2 / winws2), коммит на момент объединения
MAIN_REPO_REV="71c60a9db0858e2f37f1667f08b2bbac9ed7e752"

# Репозиторий zapret2 (для nfqws2)
ZAPRET_REPO="bol-van/zapret2"
# Проверенная версия, совместимая со стратегиями 2.0.0
ZAPRET_RECOMMENDED_VERSION="v1.0.8"

# Имя бинарника десинхронизатора
NFQWS_BINARY="nfqws2"

# Поддерживаемая платформа
SUPPORTED_OS="Linux"
SUPPORTED_ARCH="x86_64"
