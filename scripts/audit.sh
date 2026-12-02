#!/usr/bin/env bash
set -uo pipefail

PASS=0; FAIL=0

check() {
    local desc="$1" expected="$2" actual="$3"

    if [[ "$actual" == "$expected" ]]; then
        echo " [OK]  $desc"
        ((PASS++))
    else
        echo " [FAIL] $desc (ожидалось: '$expected', получено: '$actual')"
        ((FAIL++))
    fi
}

echo "Аудит конфигурации: $(hostname -f), $(date '+%Y-%m-%d %H:%M')"

echo "[1] Служба SSH"

check "Вход от имени root запрещён" "no" \
    "$(sudo sshd -T | awk '/^permitrootlogin/{print $2}')"

check "Парольная аутентификация отключена" "no" \
    "$(sudo sshd -T | awk '/^passwordauthentication/{print $2}')"

SSH_PORT=$(sudo sshd -T | awk '/^port/{print $2}')

if [[ -n "$SSH_PORT" && "$SSH_PORT" != "22" ]]; then
    echo " [OK]  Порт SSH изменен с 22 на $SSH_PORT"
    ((PASS++))
else
    echo " [FAIL] Порт SSH не изменен или не определён"
    ((FAIL++))
fi

check "MaxAuthTries равно 3" "3" \
    "$(sudo sshd -T | awk '/^maxauthtries/{print $2}')"


echo "[2] Межсетевой экран"

check "Межсетевой экран активен" "active" \
    "$(sudo ufw status | awk '/^Status:/{print $2}')"

UFW_DEFAULT=$(sudo ufw status verbose | grep Default | awk '{print $2}')

check "Политика по умолчанию для входящих - deny" \
    "deny" "$UFW_DEFAULT"


echo "[3] Учётные записи"

awk -F: ' $3>=1000 && $3<65534 {printf " %s (uid=%s)\n",$1,$3}' /etc/passwd


echo "[4] Веб-сервер"

# Проверка 1. Активность службы Nginx
check "Служба nginx активна" "active" \
    "$(systemctl is-active nginx)"

# Проверка 2. Корректность конфигурации Nginx
sudo nginx -t > /dev/null 2>&1
NGINX_CONFIG_RESULT=$?

check "Конфигурация nginx корректна" "0" \
    "$NGINX_CONFIG_RESULT"

# Проверка 3. Срок действия сертификата
CERT_MIN_SECONDS="${CERT_MIN_SECONDS:-2592000}"

openssl x509 \
    -in /etc/ssl/certs/devops.crt \
    -noout \
    -checkend "$CERT_MIN_SECONDS" > /dev/null 2>&1

CERT_RESULT=$?

check "Срок действия сертификата соответствует порогу" "0" \
    "$CERT_RESULT"

# Проверка 4. Права файлов сайта и закрытого ключа
WRITABLE=$(find /var/www/devops-site -perm -o+w)
FIND_RESULT=$?

KEY_MODE=$(sudo stat -c '%a' /etc/ssl/private/devops.key)
STAT_RESULT=$?

if [[ "$FIND_RESULT" == "0" && "$STAT_RESULT" == "0" \
    && -z "$WRITABLE" && "$KEY_MODE" == "600" ]]; then
    PERMISSIONS_RESULT=0
else
    PERMISSIONS_RESULT=1
fi

check "Права файлов сайта и ключа корректны" "0" \
    "$PERMISSIONS_RESULT"


# Итоговые результаты
echo
echo "Пройдено: $PASS, не пройдено: $FAIL"

[[ $FAIL -eq 0 ]] && exit 0 || exit 1