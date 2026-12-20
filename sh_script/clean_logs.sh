#!/bin/bash

set -euo pipefail

chat_id="-"   # ID чата в Telegram
bot_token=""  # Токен бота
server_name=$(hostname)
days_to_keep=14

truncate_files=(
  "/var/log/nginx/access.log"
  "/var/log/nginx/error.log"
  "/var/log/php/exceptions.log"
  "/var/log/mysqld.log"
  "/var/log/mysql/error.log"
  "/var/www/project/storage/logs/laravel.log"
)

clean_dirs=(
  "/var/log/nginx"
  "/var/www/project/storage/logs"
  "/tmp"
)

send_telegram() {
    local message="$1"
    if [ -z "$bot_token" ] || [ "$chat_id" = "-" ]; then
        return 0
    fi

    curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{\"chat_id\":\"$chat_id\",\"text\":\"$message\",\"parse_mode\":\"Markdown\"}" \
        "https://api.telegram.org/bot$bot_token/sendMessage" >/dev/null
}

clean_logs() {
    local used_before used_after freed_kb freed_mb free_left
    local truncated_count=0
    local deleted_count=0

    used_before=$(df -Pk / | awk 'NR==2 {print $3}')

    for file in "${truncate_files[@]}"; do
        if [ -f "$file" ] && [ -s "$file" ]; then
            : > "$file"
            ((truncated_count++)) || true
        fi
    done

    for dir in "${clean_dirs[@]}"; do
        if [ -d "$dir" ]; then
            count=$(find "$dir" -maxdepth 2 -type f \( -name "*.log" -o -name "*.gz" -o -name "*.old" \) -mtime +"$days_to_keep" | wc -l)
            if [ "$count" -gt 0 ]; then
                find "$dir" -maxdepth 2 -type f \( -name "*.log" -o -name "*.gz" -o -name "*.old" \) -mtime +"$days_to_keep" -delete
                deleted_count=$((deleted_count + count))
            fi
        fi
    done

    used_after=$(df -Pk / | awk 'NR==2 {print $3}')
    freed_kb=$((used_before - used_after))

    if [ "$freed_kb" -lt 0 ]; then
        freed_kb=0
    fi

    freed_mb=$(awk "BEGIN {printf \"%.2f\", $freed_kb / 1024}")
    free_left=$(df -Ph / | awk 'NR==2 {print $4 " (" $5 ")"}')

    message="*Очистка логов завершена*
Сервер: \`$server_name\`
Обнулено файлов: \`$truncated_count\`
Удалено старых: \`$deleted_count\`
Освобождено: \`${freed_mb} MB\`
Свободно на /: \`$free_left\`"

    send_telegram "$message"
}

if [ "$(id -u)" -ne 0 ]; then
    echo "Ошибка: скрипт необходимо запускать от root"
    exit 1
fi

clean_logs
