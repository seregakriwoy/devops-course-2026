# Конфигурация виртуальной машины devops-vm

## 1. Параметры машины
* **Объём памяти:** 2048 МБ
* **Количество ядер:** 2
* **Объём диска:** 25 ГБ (динамически расширяемый)

## 2. Сетевые интерфейсы
* **Адаптер 1 (NAT):** Полученный адрес: `10.0.2.15`. Назначение: доступ в интернет, обновление пакетов.
* **Адаптер 2 (Host-only):** Полученный адрес: `192.168.56.101`. Назначение: прямой доступ с хостовой системы (управление, доступ к веб-серверу в лабе №6).

## 3. Правило проброса портов
* **Порт хостовой системы:** 2222
* **Порт гостевой системы:** 2222

## 4. Учётные записи
* **student:** входит в группу `sudo`, аутентификация по паролю (используется для первичной настройки).
* **devops:** входит в группу `sudo`, аутентификация по SSH-ключу (`~/.ssh/devops_vm` на хосте).

## 5. Служба SSH
* **Порт:** 2222
* **Расположение файла конфигурации:** `/etc/ssh/sshd_config.d/99-hardening.conf`
* **Изменённые директивы и их значения:**
  * `Port 2222` (изменен стандартный порт)
  * `PermitRootLogin no` (запрещен вход под root)
  * `PasswordAuthentication no` (отключен вход по паролю)
  * `PubkeyAuthentication yes` (разрешен вход по ключам)
  * `MaxAuthTries 3` (ограничено число попыток)
  * `AllowUsers devops` (разрешен вход только пользователю devops)

## 6. Правила межсетевого экрана (UFW)
* **Политика по умолчанию:** `deny incoming`, `allow outgoing`
* **Перечень правил:**
  * `2222/tcp` LIMIT (SSH rate-limited)
  * `80/tcp` ALLOW (HTTP)
  * `443/tcp` ALLOW (HTTPS)

## 7. Снимки состояния
1. `01-clean-install` — создан после установки ОС и обновления пакетов.
2. `02-keys-configured` — создан после настройки SSH-ключей и файла `config` на хосте.
3. `03-ssh-hardened` — создан после ужесточения конфигурации SSH.

## 8. Веб-сервер

### Установка

Используемый пакет: nginx.

```bash
sudo apt update
sudo apt install -y nginx rsync
```

### Конфигурация

- Основная конфигурация: `/etc/nginx/nginx.conf`.
- Конфигурация ресурса: `/etc/nginx/sites-available/devops-site`.
- Активная конфигурация: `/etc/nginx/sites-enabled/devops-site`.
- Доменное имя: `devops.local`.
- Порт HTTP: 80.
- Порт HTTPS: 443.
- HTTP перенаправляется на HTTPS с кодом 301.
- Поддерживаемые протоколы: TLSv1.2 и TLSv1.3.
- Стандартный ресурс Nginx отключён.

### Каталог ресурса

```bash
sudo mkdir -p /var/www/devops-site
sudo chown -R devops:devops /var/www/devops-site
sudo find /var/www/devops-site -type d -exec chmod 755 {} \;
sudo find /var/www/devops-site -type f -exec chmod 644 {} \;
```

Владелец: devops.

Группа: devops.

Права каталогов: 755.

Права файлов: 644.

### Формирование TLS-сертификата

```bash
sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout /etc/ssl/private/devops.key \
  -out /etc/ssl/certs/devops.crt \
  -subj "/CN=devops.local" \
  -addext "subjectAltName=DNS:devops.local"
```

Срок действия сертификата: 365 дней.

Сертификат: `/etc/ssl/certs/devops.crt`.

Закрытый ключ: `/etc/ssl/private/devops.key`.

```bash
sudo chown root:root /etc/ssl/private/devops.key
sudo chmod 600 /etc/ssl/private/devops.key
sudo chmod 644 /etc/ssl/certs/devops.crt
```

### Конфигурация ресурса Nginx

Файл `/etc/nginx/sites-available/devops-site`:

```nginx
server {
    listen 80;
    listen [::]:80;
    server_name devops.local;

    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    listen [::]:443 ssl;
    server_name devops.local;

    ssl_certificate /etc/ssl/certs/devops.crt;
    ssl_certificate_key /etc/ssl/private/devops.key;
    ssl_protocols TLSv1.2 TLSv1.3;

    root /var/www/devops-site;
    index index.html;

    location / {
        try_files $uri $uri/ =404;
    }

    error_page 404 /404.html;

    access_log /var/log/nginx/devops-site.access.log;
    error_log /var/log/nginx/devops-site.error.log;
}
```

### Активация ресурса

```bash
sudo ln -s /etc/nginx/sites-available/devops-site \
/etc/nginx/sites-enabled/devops-site

sudo rm -f /etc/nginx/sites-enabled/default

sudo nginx -t
sudo systemctl enable nginx
sudo systemctl reload nginx
```

### Доставка содержимого

Доставка содержимого выполняется с хостовой системы посредством сценария:

```bash
bash scripts/deploy.sh
```

### Проверка работоспособности

```bash
systemctl is-active nginx
sudo nginx -t
```

Проверка с хостовой системы:

```bash
curl --cacert ~/devops.crt -I https://devops.local
```

## 10. Ansible

Управляющий узел — WSL, проект — `ansible/`. Управляемый узел — Ubuntu 26.04 pr11, 192.168.56.101:22.
Для inventory/bootstrap.ini заранее установите открытый ключ devops_vm.pub пользователю student.
После настройки используйте inventory/prod.ini, пользователя devops и ключ ~/.ssh/devops_vm.
Роль base устанавливает зависимости и Docker CE, ssh настраивает ключи, sudo и UFW,
nginx проксирует HTTP с порта 80, app запускает контейнер и проверяет /health.
Образ `ghcr.io/seregakriwoy/devops-ci-app-pr10:75b7c6958a4603e0286f65f96edf045e9b3aa551`. Публикация 127.0.0.1:5000 → 5000/tcp.
Проверка с управляющего узла — `curl -fsS http://192.168.56.101/health`.

```bash
source ~/.pr11-26-state/ansible13/bin/activate
cd ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook -i inventory/bootstrap.ini site.yml --ask-become-pass
ansible-playbook site.yml
ansible-playbook verify.yml
```
