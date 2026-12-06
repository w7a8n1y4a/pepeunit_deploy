# Pepeunit Deploy

Развёртывание Pepeunit через `docker compose`. Репозиторий содержит шаблоны конфигурации, генератор и скрипт резервного копирования.

Полная инструкция по установке из исходников есть в документации. [Развёртывание Pepeunit](https://pepeunit.com/library/docs?doc=deployment/docker/deploy)

## Быстрый старт

Установите Docker, Compose, Python 3 и Git. Разместите исходники сервера, веб-клиента и развёртывания рядом.

```bash
git clone https://git.pepemoss.com/pepe/pepeunit/pepeunit_deploy.git
git clone https://git.pepemoss.com/pepe/pepeunit/pepeunit_server.git
git clone https://git.pepemoss.com/pepe/pepeunit/pepeunit.git
cd pepeunit_deploy
```

Создайте `.env.local` из `.env.local.example` для локального инстанса или `.env.global` из `.env.global.example` для публичного. Укажите адрес инстанса и брокера, задайте логины и пароли сервисов. Оставьте `<32-bit-key>` в `PU_SECRET_KEY` и `PU_ENCRYPT_KEY`, чтобы генератор создал ключи.

Создайте `compose.1.6.yml` по инструкции развёртывания. Для первой установки используйте новые тома PostgreSQL и ClickHouse. [Файл Compose](https://pepeunit.com/library/docs?doc=deployment/docker/deploy&anchor=файл-compose-для-16)

```bash
python3 make_env.py
export COMPOSE_FILE=docker-compose.yml:compose.1.6.yml
docker compose build backend frontend
docker compose up -d
```

Откройте `PU_DOMAIN` в браузере, зарегистрируйтесь и найдите UUID аккаунта. Подставьте его вместо `USER_UUID` в команде назначения владельца.

```bash
docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT uuid, login, role, create_datetime FROM users ORDER BY create_datetime DESC;"'
docker compose exec backend /app/bin/pepeunit set-owner USER_UUID
```

Пользователям нужен доступ к веб-клиенту, а устройствам к MQTT на порту `1883`. Для публичного инстанса настройте HTTPS. [Порты и прокси](https://pepeunit.com/library/docs?doc=deployment/docker/deploy&anchor=порты)

## Что в репозитории

Путь | Назначение
-- | --
`docker-compose.yml` | Базовая конфигурация стека
`.env.local.example`, `.env.global.example` | Образцы файла настроек
`.env.local`, `.env.global` | Настройки инстанса вне Git
`make_env.py` | Собирает `.env` и конфиги в `data/` из файла настроек
`backup.sh` | Резервные копии и восстановление
`data/` | Конфиги сервисов; `*.template` обрабатывает `make_env.py`
`backups/` | Готовые копии, создаётся автоматически

`.env` и конфиги в `data/` создаются заново при каждом запуске `make_env.py`, руками их не правят. Ключи `PU_SECRET_KEY` и `PU_ENCRYPT_KEY` при этом сохраняются, менять их нельзя: все токены и зашифрованные данные станут недействительны.

## Резервные копии

```bash
export COMPOSE_FILE=docker-compose.yml:compose.1.6.yml
bash backup.sh backup
bash backup.sh restore backups/ARCHIVE.tar
```

Архив в `backups/` содержит ключи и пароли инстанса. Восстановление **заменяет тома активной конфигурации Compose** и запускает Pepeunit заново.

## Обновление

Создайте бэкап, обновите исходники сервера, клиента и развёртывания и проверьте настройки по шаблонам. После сборки и запуска сервер применит SQL-миграции. [Бэкапы и обновление](https://pepeunit.com/library/docs?doc=deployment/docker/backup-update)

## Полезные команды

```bash
export COMPOSE_FILE=docker-compose.yml:compose.1.6.yml
docker compose ps
docker compose logs -f backend
docker compose down
curl -fsS http://127.0.0.1:5291/pepeunit/api/v1/instances/current
```

[Команды управления стеком](https://pepeunit.com/library/docs?doc=deployment/docker/commands)
