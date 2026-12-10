# Tarantool response cache for nginx (v3)

Запуск: `docker compose up -d --build`

- http://localhost:8083 - вход через Tarantool-кеш (TTL 300 сек)
- http://localhost:8086 - origin (nginx) напрямую

Кешируются только GET-ответы 200. В ответе есть X-Cache, Age и Cache-Control.
Просроченные записи удаляются при следующем обращении.

Тесты: `./test.sh` или `./test.sh full`
