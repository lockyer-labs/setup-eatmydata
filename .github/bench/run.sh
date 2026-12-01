#!/usr/bin/env bash
# Usage: run.sh prepare
#        run.sh run <output-dir>
#
# `prepare` does all network access up front so `run` only measures local work.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="${RUNNER_TEMP:-/tmp}/eatmydata-bench"
runs="${BENCH_RUNS:-5}"
apt_packages=(texlive-latex-base)
git_repo=https://github.com/curl/curl.git
apt_get=(sudo env DEBIAN_FRONTEND=noninteractive apt-get -y -qq -o Dpkg::Use-Pty=0)

prepare() {
  mkdir -p "$work/npm"

  sudo apt-get update -qq
  "${apt_get[@]}" install --download-only "${apt_packages[@]}"
  "${apt_get[@]}" purge --autoremove "${apt_packages[@]}"

  git clone --bare --quiet "$git_repo" "$work/git-mirror.git"

  cp "$here/package.json" "$work/npm/package.json"
  npm install --prefix "$work/npm" --no-audit --no-fund --silent
}

bench() {
  local out=$1 id=$2 name=$3 prepare=$4 command=$5
  if ! hyperfine --style basic --runs "$runs" --warmup 1 \
    --command-name "$name" --prepare "$prepare" \
    --export-json "$out/$id.json" "$command"; then
    echo "::warning::Benchmark '$name' failed"
  fi
}

run() {
  local out=$1 initdb
  mkdir -p "$out"
  printf '{"os": "%s", "mode": "%s"}\n' "${BENCH_OS:-local}" "${BENCH_MODE:-unknown}" >"$out/meta.json"

  bench "$out" fsync-files "write 1000 small files with fsync" \
    "rm -rf $work/files" \
    "python3 $here/workloads.py files $work/files"

  bench "$out" sqlite "sqlite: 1000 autocommit inserts" \
    "rm -f $work/bench.db" \
    "python3 $here/workloads.py sqlite $work/bench.db"

  bench "$out" git-clone "git clone curl/curl from a local mirror" \
    "rm -rf $work/git-clone" \
    "git clone --quiet --no-local $work/git-mirror.git $work/git-clone"

  bench "$out" npm-ci "npm ci from a warm cache" \
    "rm -rf $work/npm/node_modules" \
    "npm ci --prefix $work/npm --prefer-offline --no-audit --no-fund --silent"

  initdb="$(compgen -G '/usr/lib/postgresql/*/bin/initdb' | sort -V | tail -n1 || true)"
  if [[ -n $initdb ]]; then
    bench "$out" initdb "postgres initdb" \
      "rm -rf $work/pgdata" \
      "$initdb --pgdata $work/pgdata --auth trust --username bench"
  fi

  bench "$out" apt-install "sudo apt-get install ${apt_packages[*]}" \
    "${apt_get[*]} purge --autoremove ${apt_packages[*]}" \
    "${apt_get[*]} install --no-download ${apt_packages[*]}"
}

case "${1:-}" in
  prepare) prepare ;;
  run) run "${2:?usage: run.sh run <output-dir>}" ;;
  *)
    echo "usage: run.sh prepare | run.sh run <output-dir>" >&2
    exit 64
    ;;
esac
