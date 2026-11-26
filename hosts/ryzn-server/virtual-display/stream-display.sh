# Swap the Plasma session between the physical monitor(s) and the streaming
# output (an HDMI dummy plug), so games and captures land on it.
#
#   stream-display on [WxH@Hz]   virtual output only
#   stream-display off           every other connected output, virtual off
#   stream-display toggle        whichever of the two isn't active
#   stream-display status
#
# `on` without a mode takes the first of $MODES the output offers. The
# Moonlight client's mode is ignored: Sunshine scales to it when encoding.
# `off` pins $DESK_OUTPUT to $DESK_MODE and $DESK_SCALE: KWin otherwise
# restores whatever it last saved for that monitor.

virtual=$VIRTUAL_OUTPUT
desk=$DESK_OUTPUT

# Sunshine starts before Plasma, so its hooks inherit no WAYLAND_DISPLAY.
if [[ -z ${WAYLAND_DISPLAY:-} ]]; then
  for sock in "$XDG_RUNTIME_DIR"/wayland-[0-9]; do
    [[ -S $sock ]] && export WAYLAND_DISPLAY=${sock##*/} && break
  done
fi

state=$(kscreen-doctor -j)
others=$(jq -r --arg v "$virtual" '.outputs[] | select(.connected and .name != $v) | .name' <<<"$state")

# Mode id on output $1 for WxH@Hz $2 (refresh rounded), or nothing.
# kscreen-doctor exits 0 on a mode it rejects, so it is checked here.
mode_id() {
  [[ $2 =~ ^[0-9]+x[0-9]+@[0-9]+$ ]] || return 0
  local w=${2%%x*} rest=${2#*x}
  local h=${rest%@*} hz=${rest#*@}
  jq -r --arg v "$1" --argjson w "$w" --argjson h "$h" --argjson hz "$hz" '
    .outputs[] | select(.name == $v) | .modes[]
    | select(.size.width == $w and .size.height == $h and (.refreshRate | round) == $hz)
    | .id' <<<"$state" | head -n1
}

cmd=${1:-status}
if [[ $cmd == toggle ]]; then
  if jq -e --arg v "$virtual" '.outputs[] | select(.name == $v) | .enabled' <<<"$state" >/dev/null; then
    cmd=off
  else
    cmd=on
  fi
fi

case "$cmd" in
  on)
    read -ra modes <<<"$MODES"
    if [[ -n ${2:-} ]]; then
      modes=("$2" "${modes[@]}")
    fi
    id=
    for mode in "${modes[@]}"; do
      id=$(mode_id "$virtual" "$mode")
      [[ -n $id ]] && break
    done
    if [[ -z $id ]]; then
      echo "stream-display: $virtual offers none of: ${modes[*]}" >&2
      exit 1
    fi
    # Origin at 0,0: Sunshine maps absolute input (touch, pen, a VR laser)
    # from offset 0, but KWin keeps the slot it had beside the monitor.
    args=("output.$virtual.enable" "output.$virtual.mode.$id" "output.$virtual.priority.1"
      "output.$virtual.position.0,0")
    for o in $others; do args+=("output.$o.disable"); done
    kscreen-doctor "${args[@]}"
    ;;
  off)
    args=()
    for o in $others; do args+=("output.$o.enable"); done
    if grep -qxF "$desk" <<<"$others"; then
      id=$(mode_id "$desk" "$DESK_MODE")
      [[ -n $id ]] || echo "stream-display: $desk lacks $DESK_MODE, keeping its saved mode" >&2
      args+=(${id:+"output.$desk.mode.$id"} "output.$desk.scale.$DESK_SCALE"
        "output.$desk.priority.1" "output.$desk.position.0,0")
    fi
    args+=("output.$virtual.disable")
    kscreen-doctor "${args[@]}"
    ;;
  status)
    kscreen-doctor -o
    ;;
  *)
    echo "usage: stream-display on [WxH@Hz] | off | toggle | status" >&2
    exit 2
    ;;
esac
