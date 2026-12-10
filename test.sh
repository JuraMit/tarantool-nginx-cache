#!/usr/bin/env bash
# Тестер на curl. Запуск: ./test.sh  или  ./test.sh full
BASE="${BASE:-http://localhost:8083}"
OK=0; BAD=0

# выводит строку "код|X-Cache|Age" для запроса
probe() { curl -s -o /dev/null -D - "$@" | tr -d '\r' | awk -F': ' '
    /^HTTP/{code=$2?$2:$1; split($0,a," "); c=a[2]}
    tolower($1)=="x-cache"{x=$2}
    tolower($1)=="age"{age=$2}
    END{print c "|" x "|" age}'; }
expect() { if [ "$2" == "$3" ]; then echo "  ok   - $1"; OK=$((OK+1)); else echo "  FAIL - $1: ждали [$2], получили [$3]"; BAD=$((BAD+1)); fi; }

echo "1) Первый и второй запрос /id"
R1=$(probe "$BASE/id"); R2=$(probe "$BASE/id")
expect "первый ответ MISS" "200|MISS|0" "$R1"
expect "второй ответ HIT"  "HIT" "$(echo "$R2" | cut -d'|' -f2)"

echo "2) Содержимое ответа не меняется, пока работает кеш"
T1=$(curl -s "$BASE/json"); T2=$(curl -s "$BASE/json")
expect "тело /json одинаковое" "$T1" "$T2"
DIRECT=$(curl -s http://localhost:8086/json)
expect "прямой запрос к origin даёт другое тело" "different" "$([ "$T1" != "$DIRECT" ] && echo different || echo same)"

echo "3) Заголовок Age растёт"
sleep 3
AGE=$(probe "$BASE/id" | cut -d'|' -f3)
expect "Age >= 3" "yes" "$([ "${AGE:-0}" -ge 3 ] && echo yes || echo no)"

echo "4) Разные query = разные записи"
curl -s "$BASE/id?a=1" >/dev/null
expect "/id?a=1 первый раз MISS" "MISS" "$(probe "$BASE/id?a=2" | cut -d'|' -f2)"

echo "5) 404 и POST не кешируются"
expect "404 BYPASS" "404|BYPASS|" "$(probe "$BASE/nothing")"
expect "POST отклонён (405)" "405|BYPASS|" "$(probe -X POST "$BASE/id")"

echo "6) origin выключен, кеш работает"
docker compose stop origin >/dev/null 2>&1
expect "/id HIT при выключенном origin" "HIT" "$(probe "$BASE/id" | cut -d'|' -f2)"
expect "новый путь даёт 502" "502" "$(probe "$BASE/json?new=1" | cut -d'|' -f1)"
docker compose start origin >/dev/null 2>&1; sleep 2

if [ "$1" == "full" ]; then
    echo "7) Истечение через 5 минут (ждём 305 сек)"
    sleep 305
    expect "/id после TTL снова MISS" "MISS" "$(probe "$BASE/id" | cut -d'|' -f2)"
fi

echo "------------------------"
echo "Успешно: $OK, ошибок: $BAD"
[ "$BAD" -eq 0 ]
