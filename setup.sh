#!/usr/bin/env bash
set -euo pipefail

scope="${INPUT_SCOPE:-env}"
case "$scope" in
  env | system | none) ;;
  *)
    echo "::error::Invalid scope '$scope': expected env, system or none"
    exit 1
    ;;
esac

if [[ "$(uname -s)" != Linux ]]; then
  echo "::error::setup-eatmydata only supports Linux runners"
  exit 1
fi

if ! command -v apt-get >/dev/null; then
  echo "::error::setup-eatmydata needs apt-get (Debian or Ubuntu)"
  exit 1
fi

sudo=()
if [[ $EUID -ne 0 ]]; then
  if ! command -v sudo >/dev/null; then
    echo "::error::Not running as root and sudo is not available"
    exit 1
  fi
  sudo=(sudo)
fi

if ! command -v eatmydata >/dev/null; then
  apt_install=("${sudo[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends eatmydata)
  # apt-get update is slow and hosted runners usually have usable package lists already.
  if ! "${apt_install[@]}"; then
    "${sudo[@]}" apt-get update -qq
    "${apt_install[@]}"
  fi
fi

library="$(dpkg -L libeatmydata1 | grep -m1 -E '/libeatmydata\.so(\.1)?$')"
if ! LD_PRELOAD="$library" grep -q libeatmydata /proc/self/maps; then
  echo "::error::$library could not be preloaded"
  exit 1
fi

case "$scope" in
  env)
    if [[ ":${LD_PRELOAD:-}:" != *":$library:"* ]]; then
      echo "LD_PRELOAD=${library}${LD_PRELOAD:+:$LD_PRELOAD}" >>"$GITHUB_ENV"
    fi
    ;;
  system)
    if ! grep -qxF "$library" /etc/ld.so.preload 2>/dev/null; then
      echo "$library" | "${sudo[@]}" tee -a /etc/ld.so.preload >/dev/null
    fi
    if [[ "${RUNNER_ENVIRONMENT:-}" != github-hosted ]]; then
      echo "::warning::scope=system leaves $library in /etc/ld.so.preload after the job finishes"
    fi
    ;;
  none) ;;
esac

echo "library=$library" >>"$GITHUB_OUTPUT"
echo "eatmydata enabled (scope=$scope, library=$library)"
