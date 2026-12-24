
#!/usr/bin/env bash
# Workday — Hyprland 0.57.2 + Lua config

set -u

# ---- настройки ----
TG_WIDTH=480
TG_CMD="Telegram"
DC_CMD="discord"
BR_CMD="chromium"
ST_CMD="steam"

DC_CLASS="^(discord|vesktop)$"
TG_CLASS="telegram|ayugram"
BR_CLASS="^chromium"
ST_CLASS="^steam$"

# ---- защита от нескольких экземпляров ----
LOCK="${XDG_RUNTIME_DIR:-/tmp}/workday.lock"

exec 9>"$LOCK"

if ! flock 9; then
    echo "Не удалось получить блокировку"
    exit 1
fi

# ---- поиск окна ----
find_win() {
    hyprctl clients -j | jq -r \
        --arg c "$1" \
        --arg t "${2:-.}" '
        [
            .[] |
            select(
                ((.class // "") | test($c; "i")) and
                ((.title // "") | test($t)) and
                ((.title // "") | test("Updater") | not)
            )
        ][0].address // empty
    '
}

# ---- запуск приложения ----
launch() {
    local class="$1"
    local cmd="$2"
    local title="${3:-.}"

    [[ -n "$(find_win "$class" "$title")" ]] && return 0

    uwsm app -- "$cmd" >/dev/null 2>&1 9>&- &
}

# ---- ожидание окна ----
wait_win() {
    local a

    for _ in $(seq 180); do
        a=$(find_win "$1" "${2:-.}")

        if [[ -n "$a" ]]; then
            echo "$a"
            return 0
        fi

        sleep 0.5
    done

    echo "Timeout: окно $1 не найдено" >&2
    return 1
}

# ---- Hyprland dispatch ----
dsp() {
    hyprctl dispatch "$1" >/dev/null
}

# ---- перемещение окна ----
to_ws() {
    local address="$1"
    local workspace="$2"

    [[ -z "$address" ]] && return 1

    dsp "hl.dsp.window.move({ workspace = \"$workspace\", follow = false, window = \"address:$address\" })"
}

# ---- координата окна ----
win_x() {
    hyprctl clients -j | jq -r \
        --arg a "$1" \
        '.[] | select(.address == $a) | .at[0] // empty'
}

# ---- временные правила ----
rules_off() {
    hyprctl eval '
        for _, r in ipairs(HRZ_RULES or {}) do
            r:set_enabled(false)
        end
    ' >/dev/null 2>&1
}

trap rules_off EXIT

# ---- создание правил ----
hyprctl eval '
HRZ_RULES = HRZ_RULES or {
    hl.window_rule({
        match = { class = "^(discord|vesktop)$" },
        workspace = "6 silent"
    }),

    hl.window_rule({
        match = { class = ".*([Tt]elegram|[Aa]yu[Gg]ram).*" },
        workspace = "6 silent"
    }),

    hl.window_rule({
        match = { class = "^chromium.*" },
        workspace = "7 silent"
    }),

    hl.window_rule({
        match = { class = "^steam$" },
        workspace = "2 silent"
    }),
}

for _, r in ipairs(HRZ_RULES) do
    r:set_enabled(true)
end
'

# ---- запуск приложений ----
launch "$DC_CLASS" "$DC_CMD"
launch "$TG_CLASS" "$TG_CMD"
launch "$BR_CLASS" "$BR_CMD"
launch "$ST_CLASS" "$ST_CMD" '^Steam$'

# ---- Chromium ----
(
    a=$(wait_win "$BR_CLASS") &&
    to_ws "$a" 7
) &
br_job=$!

# ---- Steam ----
(
    a=$(wait_win "$ST_CLASS" '^Steam$') &&
    to_ws "$a" 2
) &
st_job=$!

# ---- Discord ----
dc=$(wait_win "$DC_CLASS") && {
    sleep 2
    dc=$(find_win "$DC_CLASS")
    [[ -n "$dc" ]] && to_ws "$dc" 6
}

# ---- Telegram ----
tg=$(wait_win "$TG_CLASS") &&
    to_ws "$tg" 6

# ---- раскладка Telegram + Discord ----
if [[ -n "${dc:-}" && -n "${tg:-}" ]]; then
    sleep 0.5

    dc_x=$(win_x "$dc")
    tg_x=$(win_x "$tg")

    if [[ -n "$dc_x" && -n "$tg_x" ]]; then
        if (( tg_x < dc_x )); then
            dsp "hl.dsp.window.move({ direction = \"r\", window = \"address:$tg\" })"
        fi
    fi

    sleep 0.3

    dsp "hl.dsp.window.resize({ x = $TG_WIDTH, y = 1040, window = \"address:$tg\" })"
fi

# ---- ожидание фоновых задач ----
wait "$br_job"
wait "$st_job"

# ---- финальный фокус ----
dsp 'hl.dsp.focus({ workspace = "2" })'
dsp 'hl.dsp.focus({ workspace = "6" })'

exit 0
