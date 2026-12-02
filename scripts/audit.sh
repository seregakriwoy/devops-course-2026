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

echo "Пройдено: $PASS, не пройдено: $FAIL"  
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

echo
echo "[4] Веб-сервер"

CERT_MIN_SECONDS="${CERT_MIN_SECONDS:-2592000}"

check_nginx_active() {
    systemctl is-active --quiet nginx
}

check_nginx_config() {
    sudo nginx -t
}

check_nginx_certificate() {
    openssl x509 \
        -in /etc/ssl/certs/devops.crt \
        -noout \
        -checkend "$CERT_MIN_SECONDS"
}

check_nginx_permissions() {
    local writable
    local key_mode

    writable="$(find /var/www/devops-site -perm -o+w)" \
        || return 1

    key_mode="$(sudo stat -c '%a' \
        /etc/ssl/private/devops.key)" || return 1

    [[ -z "$writable" && "$key_mode" == "600" ]]
}

check "Служба nginx активна" check_nginx_active
check "Конфигурация nginx корректна" check_nginx_config
check "Сертификат действителен ещё минимум 30 дней" check_nginx_certificate
check "Права файлов сайта и ключа корректны" check_nginx_permissions