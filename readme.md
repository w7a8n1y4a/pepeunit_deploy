# Pepeunit Deploy

Развёртывание Pepeunit через `docker compose`. Репозиторий содержит шаблоны конфигурации, генератор и скрипт резервного копирования.

В документации описаны [развёртывание через Docker](https://pepeunit.com/library/docs?doc=deployment/docker/deploy) и [запуск Backend из консоли](https://pepeunit.com/library/docs?doc=deployment/dependencies/backend&anchor=запуск-из-консоли).

## Быстрый старт

Установите Docker, Compose, Python 3 и Git.

```bash
git clone https://git.pepemoss.com/pepe/pepeunit/pepeunit_deploy.git
cd pepeunit_deploy
```

Создайте `.env.local` из `.env.local.example` для локального инстанса или `.env.global` из `.env.global.example` для публичного. Укажите адрес инстанса и брокера, задайте логины и пароли сервисов. Оставьте `<32-bit-key>` в `PU_SECRET_KEY` и `PU_ENCRYPT_KEY`, чтобы генератор создал ключи.

Compose запускает образы, указанные в `docker-compose.yml`. Для первой установки используйте новые тома PostgreSQL и ClickHouse.

```bash
python3 make_env.py
docker compose up -d
```

Откройте `PU_DOMAIN` в браузере и зарегистрируйтесь. Swagger доступен по `/docs` на том же домене. [Регистрация и Owner](https://pepeunit.com/library/docs?doc=deployment/docker/deploy&anchor=регистрация-и-owner)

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
bash backup.sh backup
bash backup.sh restore backups/ARCHIVE.tar
```

Архив в `backups/` содержит ключи и пароли инстанса. Восстановление **заменяет тома активной конфигурации Compose** и запускает Pepeunit заново.

## Обновление

Создайте бэкап, обновите файлы развёртывания и проверьте настройки по шаблонам. [Бэкапы и обновление](https://pepeunit.com/library/docs?doc=deployment/docker/backup-update)

## Полезные команды

```bash
docker compose ps
docker compose logs -f backend
docker compose down
```

[Команды управления стеком](https://pepeunit.com/library/docs?doc=deployment/docker/commands)
