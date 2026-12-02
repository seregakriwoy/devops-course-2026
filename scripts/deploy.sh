#!/usr/bin/env bash
# Доставка статического ресурса на devops-vm
# Использование: scripts/deploy.sh [--dry-run]

set -euo pipefail

REMOTE="devops"
REMOTE_DIR="/var/www/devops-site"
SITE_URL="https://devops.local"
CA_CERT="${HOME}/devops.crt"

REPO_DIR="$(git rev-parse --show-toplevel)"
LOCAL_DIR="${REPO_DIR}/site/"

DRY_RUN=()

# 1. Разбор аргументов
if [[ $# -eq 1 && "$1" == "--dry-run" ]]; then
    DRY_RUN=(--dry-run)
elif [[ $# -ne 0 ]]; then
    echo "Использование: $0 [--dry-run]" >&2
    exit 1
fi

# 2. Проверка наличия index.html
if [[ ! -f "${LOCAL_DIR}index.html" ]]; then
    echo "Ошибка: отсутствует site/index.html" >&2
    exit 1
fi

# Проверка незакоммиченных изменений
if [[ -n "$(git -C "$REPO_DIR" status --porcelain)" ]]; then
    echo "Ошибка: имеются незафиксированные изменения" >&2
    exit 1
fi

# 3. Синхронизация файлов
if ! rsync -avz --delete --checksum \
    --chmod=D755,F644 \
    "${DRY_RUN[@]}" \
    -e "ssh -o BatchMode=yes -o ConnectTimeout=5" \
    "$LOCAL_DIR" "${REMOTE}:${REMOTE_DIR}/"; then

    echo "Ошибка синхронизации" >&2
    exit 1
fi

# 4. Завершение пробного запуска
if [[ ${#DRY_RUN[@]} -ne 0 ]]; then
    echo "Пробный запуск завершён"
    exit 0
fi

# 5. Проверка доступности сайта
if ! curl -fsS --cacert "$CA_CERT" \
    --connect-timeout 5 --max-time 10 \
    -o /dev/null "$SITE_URL"; then

    echo "Ошибка: сайт недоступен" >&2
    exit 1
fi

echo "Деплой успешно завершён"
echo "Коммит: $(git -C "$REPO_DIR" rev-parse --short HEAD)"

exit 0