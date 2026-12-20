# Pepeunit Deploy

Развёртывание Pepeunit через `docker compose`. Репозиторий содержит шаблоны конфигурации, генератор и скрипт резервного копирования.

В документации описаны [развёртывание через Docker](https://pepeunit.com/library/docs?doc=deployment/docker/deploy) и [запуск Backend из консоли](https://pepeunit.com/library/docs?doc=deployment/dependencies/backend&anchor=запуск-из-консоли).

## Быстрый старт

Установите Docker, Compose и Git. Для генератора нужны Bash 4.3 или новее, стандартные утилиты Linux, в том числе `sha256sum` из coreutils и `flock` из util-linux.

```bash
git clone https://git.pepemoss.com/pepe/pepeunit/pepeunit_deploy.git
cd pepeunit_deploy
```

Создайте `.env.local` из `.env.local.example` для локального инстанса или `.env.global` из `.env.global.example` для публичного. Укажите адрес инстанса и брокера, задайте логины и пароли сервисов. Оставьте `<32-bit-key>` в `PU_SECRET_KEY` и `PU_ENCRYPT_KEY`, чтобы генератор создал ключи.

Compose запускает образы, указанные в `docker-compose.yml`. Для первой установки используйте новые тома PostgreSQL и ClickHouse.

```bash
bash make_env.sh
docker compose up -d
```

Чтобы проверить настройки перед генерацией, выполните `bash make_env.sh --dry-run`.

Откройте `PU_DOMAIN` в браузере и зарегистрируйтесь. Swagger доступен по `/docs` на том же домене.

Чтобы назначить зарегистрированный аккаунт владельцем инстанса, выполните команды из каталога `pepeunit_deploy` с доступом к Docker. Найдите UUID по логину и подставьте его вместо `USER_UUID`.

```bash
docker compose exec -T postgres sh -c 'psql -X -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT uuid, login, role, status FROM users ORDER BY create_datetime DESC;"'
docker compose exec -T backend /app/bin/pepeunit set-owner USER_UUID
```

Серверный бинарник назначает `Owner` активному аккаунту. При смене владельца прежний получает роль `User`.

Пользователям нужен доступ к веб-клиенту, а устройствам к MQTT на порту `1883`. Для публичного инстанса настройте HTTPS. [Порты и прокси](https://pepeunit.com/library/docs?doc=deployment/docker/deploy&anchor=порты)

## Что в репозитории

Путь | Назначение
-- | --
`docker-compose.yml` | Базовая конфигурация стека
`.env.local.example`, `.env.global.example` | Образцы файла настроек
`.env.local`, `.env.global` | Настройки инстанса вне Git
`make_env.sh` | Собирает `.env` и конфиги в `data/` из файла настроек
`backup.sh` | Резервные копии и восстановление
`data/` | Конфигурации сервисов и шаблоны для `make_env.sh`
`backups/` | Готовые копии, создаётся автоматически

`make_env.sh` обновляет `.env` и конфигурации в `data/` из файла настроек. Генератор сохраняет существующие ключи `PU_SECRET_KEY` и `PU_ENCRYPT_KEY`. Они нужны для проверки ранее выданных токенов и чтения зашифрованных данных.

## Резервные копии

```bash
bash backup.sh backup
bash backup.sh restore backups/ARCHIVE.tar
```

Архив в `backups/` содержит ключи и пароли инстанса. Восстановление **заменяет тома активной конфигурации Compose** и запускает Pepeunit заново.


## Полезные команды

```bash
docker compose ps
docker compose logs -f backend
docker compose down
```

[Команды управления стеком](https://pepeunit.com/library/docs?doc=deployment/docker/commands)
