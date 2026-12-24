#!/usr/bin/env bash

CACHE="$HOME/.cache/waybar-weather"
URL="wttr.in/Moscow?format=%c%t"

# --max-time чтобы не висеть при плохой связи, -f чтобы не принимать HTTP-ошибки за ответ
out=$(curl -sf --max-time 5 "$URL")

# wttr.in иногда отдаёт мусор/сообщение об ошибке с кодом 200, поэтому проверяем, что ответ непустой и не похож на ошибку
if [ -n "$out" ] && [[ "$out" != *"Unknown location"* ]] && [[ "$out" != *"<html"* ]]; then
    echo "$out" > "$CACHE"
    echo "$out"
else
    if [ -f "$CACHE" ]; then
        echo "$(cat "$CACHE") NODATA"
    else
        echo "NODATA"
    fi
fi
