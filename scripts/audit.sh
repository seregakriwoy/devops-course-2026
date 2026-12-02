#!/usr/bin/env bash
set -uo pipefail

PASS=0; FAIL=0

check() { 
    local desc="$1" expected="$2" actual="$3"  
    if [[ "$actual" == "$expected" ]]; then  
        echo " [OK]  $desc"; ((PASS++))  
    else  
        echo " [FAIL] $desc (ожидалось: '$expected', получено: '$actual')";  
        ((FAIL++))  
    fi  
}

echo "Аудит конфигурации: $(hostname -f), $(date '+%Y-%m-%d %H:%M')"

echo "[1] Служба SSH" 
check "Вход от имени root запрещён" "no" "$(sudo sshd -T | awk '/^permitrootlogin/{print $2}')" 
check "Парольная аутентификация отключена" "no" "$(sudo sshd -T | awk '/^passwordauthentication/{print $2}')" 

# TODO 1: проверьте, что значение параметра port отлично от 22
SSH_PORT=$(sudo sshd -T | awk '/^port/{print $2}')
if [[ "$SSH_PORT" != "22" ]]; then
    echo " [OK]  Порт SSH изменен с 22 на $SSH_PORT"; ((PASS++))
else
    echo " [FAIL] Порт SSH не изменен (остался 22)"; ((FAIL++))
fi

# TODO 2: проверьте, что значение параметра maxauthtries равно 3
check "MaxAuthTries равно 3" "3" "$(sudo sshd -T | awk '/^maxauthtries/{print $2}')"

echo "[2] Межсетевой экран"
check "Межсетевой экран активен" "active" "$(sudo ufw status | awk '/^Status:/{print $2}')" 

# TODO 3: проверьте, что политика по умолчанию для входящего трафика равна deny
# источник данных: sudo ufw status verbose | grep Default
UFW_DEFAULT=$(sudo ufw status verbose | grep Default | awk '{print $2}')
check "Политика по умолчанию для входящих - deny" "deny" "$UFW_DEFAULT"

echo "[3] Учётные записи" 
awk -F: ' $3>=1000 && $3<65534 {printf " %s (uid=%s)\n",$1,$3}' /etc/passwd

echo "[5] Контейнеризация"

# Проверка 1. Служба Docker
check "Служба docker активна" "active" \
    "$(systemctl is-active docker)"

# Проверка 2. Состояние PostgreSQL
DB_HEALTH=$(docker inspect \
    -f '{{.State.Health.Status}}' app-db-1 2>/dev/null)

check "Контейнер СУБД находится в состоянии healthy" \
    "healthy" "$DB_HEALTH"

# Проверка 3. Отсутствие публичных портов
SOCKETS=$(ss -tln)
SS_RESULT=$?

PUBLIC_PORTS=$(printf '%s\n' "$SOCKETS" | awk '
    $4 ~ /:(5000|5432)$/ &&
    $4 !~ /^127\.0\.0\.1:(5000|5432)$/ {
        print $4
    }
')

if [[ "$SS_RESULT" == "0" && -z "$PUBLIC_PORTS" ]]; then
    PORTS_RESULT=0
else
    PORTS_RESULT=1
fi

check "Порты 5000 и 5432 не опубликованы на внешних адресах" \
    "0" "$PORTS_RESULT"

# Проверка 4. Права файла .env
ENV_MODE=$(stat -c '%a' "$HOME/app/.env" 2>/dev/null)

check "Права файла .env равны 600" \
    "600" "$ENV_MODE"

echo "Пройдено: $PASS, не пройдено: $FAIL"  
[[ $FAIL -eq 0 ]] && exit 0 || exit 1