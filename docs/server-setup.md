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

## 9. Контейнеризация

### 9.1. Установка Docker Engine

Docker Engine установлен из официального репозитория Docker для Ubuntu:

https://download.docker.com/linux/ubuntu

Инструкция по установке:

https://docs.docker.com/engine/install/ubuntu/

Установленные пакеты:

- docker-ce;
- docker-ce-cli;
- containerd.io;
- docker-buildx-plugin;
- docker-compose-plugin.

Версия Docker Engine: 29.10.1.

Версия Docker Compose: 5.8.1.

Служба Docker включена в автозагрузку:

```bash
sudo systemctl enable --now docker
```

### 9.2. Права пользователей

Для запуска контейнеров без sudo пользователь devops добавлен в группу docker:

```bash
sudo usermod -aG docker devops
```

После добавления необходимо открыть новую SSH-сессию.

Участники группы docker: docker:x:983:devops.
### 9.3. Расположение проекта

Каталог проекта на сервере: `/home/devops/app/`.

Исходные файлы хранятся в каталоге `app/` репозитория devops-course-2026.

Состав проекта:

- `app.py` — приложение Flask;
- `requirements.txt` — зависимости Python;
- `Dockerfile` — описание образа приложения;
- `.dockerignore` — исключения из контекста сборки;
- `docker-compose.yml` — конфигурация сервисов;
- `.env.example` — шаблон переменных окружения;
- `.env` — переменные окружения и пароль PostgreSQL.

Доставка файлов выполняется с хостовой системы:

```bash
rsync -avz --delete --exclude=.env \
--chmod=D755,F644 app/ devops:app/
```

### 9.4. Переменные окружения

Файл `/home/devops/app/.env` создаётся непосредственно на сервере:

```bash
cd ~/app
cp .env.example .env
chmod 600 .env
sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 16)/" .env
```

Владелец файла — devops. Права доступа — 600.

Переменные окружения:

- POSTGRES_DB=app
- POSTGRES_USER=app
- POSTGRES_PASSWORD — случайный пароль;
- DB_HOST=db

Файл `.env` исключён из Git и контекста сборки Docker. Пароль не публикуется в документации.

### 9.5. Запуск приложения

```bash
cd ~/app
docker compose up -d --build
```

Используемые образы:

- python:3.12-slim — базовый образ приложения;
- devops-app:1.0 — образ приложения;
- postgres:16-alpine — образ СУБД.

Сервисы Docker Compose:

- app — Flask-приложение под управлением Gunicorn;
- db — PostgreSQL.

Сеть проекта: backend (app_backend).

Порт приложения публикуется только на локальном интерфейсе:

```yaml
ports:
  - "127.0.0.1:5000:5000"
```

Порт PostgreSQL 5432 не публикуется на хосте.

Именованный том: db_data (app_db_data).

Путь подключения тома внутри контейнера: `/var/lib/postgresql/data`.

Команда docker compose down сохраняет том. Команда docker compose down -v удаляет том вместе с данными.

### 9.6. Обратный прокси-сервер

Конфигурация Nginx расположена в `/etc/nginx/sites-available/devops-site`.

В блок HTTPS добавлена следующая конфигурация:

```nginx
location /app/ {
    proxy_pass http://127.0.0.1:5000/;
    proxy_set_header Host              $host;
    proxy_set_header X-Real-IP         $remote_addr;
    proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

Применение конфигурации:

```bash
sudo nginx -t && sudo systemctl reload nginx
```

Приложение доступно по адресу `https://devops.local/app/`.

Проверка работоспособности приложения доступна по адресу `https://devops.local/app/health`.

Статический ресурс по адресу `https://devops.local/` сохранён.

### 9.7. Проверка работоспособности

На сервере:

```bash
cd ~/app
docker compose ps
docker compose exec app id
docker compose exec app getent hosts db
sudo ss -tlnp
```

На хостовой системе:

```bash
curl --cacert ~/devops.crt https://devops.local/app/
curl --cacert ~/devops.crt https://devops.local/app/health
curl --cacert ~/devops.crt -I https://devops.local/
```