#!/usr/bin/env bash
# Checks which processes have libeatmydata mapped, given the scope the action ran with.
set -euo pipefail

: "${SCOPE:?}" "${LIBRARY:?}"
failed=0

expect() {
  local want=$1 label=$2 got=no
  shift 2
  if "$@" grep -q libeatmydata /proc/self/maps; then
    got=yes
  fi
  if [[ $got == "$want" ]]; then
    echo "ok: $label preloaded=$got"
  else
    echo "::error::$label: expected preloaded=$want, got $got"
    failed=1
  fi
}

if [[ ! -f $LIBRARY ]]; then
  echo "::error::library output '$LIBRARY' does not exist"
  exit 1
fi

can_sudo=false
if [[ $EUID -ne 0 ]] && command -v sudo >/dev/null; then
  can_sudo=true
fi

case "$SCOPE" in
  env)
    expect yes "plain process"
    # sudo always strips LD_PRELOAD, which is why scope=system exists.
    if $can_sudo; then expect no "sudo process" sudo; fi
    ;;
  system)
    expect yes "plain process"
    if $can_sudo; then expect yes "sudo process" sudo; fi
    ;;
  none)
    expect no "plain process"
    expect yes "eatmydata-prefixed process" eatmydata
    ;;
  *)
    echo "::error::unknown SCOPE '$SCOPE'"
    exit 1
    ;;
esac

exit "$failed"
