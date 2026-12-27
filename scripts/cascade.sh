#!/usr/bin/env bash
# Cascading floats: with @cs_cascade set, each new float or picker spawns offset (and optionally shrunk)
# from the floats already shown in its window. Sourced by helpers.sh.

cascade_on() {
  [ -n "$(get_tmux_option @cs_cascade '')" ]
}

# cascade_geometry <window> [base-geo]
# The <base-geo> new-pane geometry, default FLOAT_GEO, resolved against <window> then shrunk
# by @cs_cascade_shrink_* cells and offset by @cs_cascade_offset_* cells per float shown, in
# absolute cells. <base-geo> comes back unchanged when @cs_cascade is unset or no float is shown.
cascade_geometry() {
  local base="${2:-$FLOAT_GEO}" d
  # grep -c fails on no match: no float shown
  d="$(cascade_on && tmux list-panes -t "$1" -F '#{pane_floating_flag}' 2>/dev/null | grep -cx 1)" || {
    printf '%s' "$base"
    return
  }
  tmux display-message -p -t "$1" '#{window_width} #{window_height}' |
    awk -v geo="$base" -v d="$d" \
      -v ox="$(get_tmux_option @cs_cascade_offset_x 2)" \
      -v oy="$(get_tmux_option @cs_cascade_offset_y 1)" \
      -v sx="$(get_tmux_option @cs_cascade_shrink_x 0)" \
      -v sy="$(get_tmux_option @cs_cascade_shrink_y 0)" '
      {
        split(geo, g, " ")
        w = g[2]; h = g[4]; x = g[6]; y = g[8]
        if (w ~ /%$/) { sub(/%$/, "", w); w = $1 * w / 100 }
        if (h ~ /%$/) { sub(/%$/, "", h); h = $2 * h / 100 }
        if (x ~ /%$/) { sub(/%$/, "", x); x = $1 * x / 100 }
        if (y ~ /%$/) { sub(/%$/, "", y); y = $2 * y / 100 }
        w -= d * sx; h -= d * sy; x += d * ox; y += d * oy
        if (w < 20) w = 20; if (w > $1) w = $1
        if (h < 10) h = 10; if (h > $2) h = $2
        if (x > $1 - w) x = $1 - w; if (x < 0) x = 0
        if (y > $2 - h) y = $2 - h; if (y < 0) y = 0
        printf "-x %d -y %d -X %d -Y %d", w, h, x, y
      }'
}
