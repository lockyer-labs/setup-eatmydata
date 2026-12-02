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
apt_get=(sudo env DEBIAN_FRONTEND=noninteractive apt-get -y -qq -o Dpkg::Use-Pty=0)
mysqld=/usr/sbin/mysqld
mysql=(mysql --no-defaults --socket="$work/mysql.sock" --user=root)

pg_bin() {
  local initdb
  initdb="$(compgen -G '/usr/lib/postgresql/*/bin/initdb' | sort -V | tail -n1 || true)"
  [[ -n $initdb ]] && dirname "$initdb"
}

prepare() {
  mkdir -p "$work"

  sudo apt-get update -qq
  "${apt_get[@]}" install --download-only "${apt_packages[@]}"
  "${apt_get[@]}" purge --autoremove "${apt_packages[@]}"

  for i in $(seq 200); do
    echo "CREATE TABLE t$i (id bigserial PRIMARY KEY, name text NOT NULL, created_at timestamptz DEFAULT now());"
    echo "CREATE INDEX ON t$i (name);"
  done >"$work/migrations.sql"

  for i in $(seq 1000); do
    echo "INSERT INTO t (value) VALUES ('$i');"
  done >"$work/inserts.sql"

  if [[ -x $mysqld ]]; then
    # Ubuntu's AppArmor profile only lets mysqld use /var/lib/mysql.
    if [[ -f /etc/apparmor.d/usr.sbin.mysqld ]]; then
      sudo apparmor_parser -R /etc/apparmor.d/usr.sbin.mysqld || true
    fi
    "$mysqld" --no-defaults --initialize-insecure --datadir="$work/mysql-data"
  fi
}

bench() {
  local out=$1 id=$2 name=$3 prepare=$4 command=$5
  if ! hyperfine --style basic --runs "$runs" --warmup 1 \
    --command-name "$name" --prepare "$prepare" \
    --export-json "$out/$id.json" "$command"; then
    echo "::warning::Benchmark '$name' failed"
  fi
}

# Servers are started in run rather than prepare, so they pick up the current eatmydata mode.
start_postgres() {
  local bin=$1
  rm -rf "$work/pg-server"
  mkdir -p "$work/pg-socket"
  "$bin/initdb" --pgdata "$work/pg-server" --auth trust --username bench >/dev/null
  "$bin/pg_ctl" --pgdata "$work/pg-server" --log "$work/postgres.log" --wait \
    -o "-c listen_addresses= -c unix_socket_directories=$work/pg-socket" start
  export PGHOST="$work/pg-socket" PGUSER=bench PGDATABASE=postgres
}

stop_postgres() {
  "$1/pg_ctl" --pgdata "$work/pg-server" --mode fast --wait stop || true
}

start_mysql() {
  "$mysqld" --no-defaults --datadir="$work/mysql-data" --socket="$work/mysql.sock" \
    --pid-file="$work/mysql.pid" --log-error="$work/mysql.err" \
    --skip-networking --mysqlx=OFF &
  for _ in $(seq 60); do
    if mysqladmin --no-defaults --socket="$work/mysql.sock" --user=root ping >/dev/null 2>&1; then
      "${mysql[@]}" -e 'CREATE DATABASE IF NOT EXISTS bench'
      return 0
    fi
    sleep 1
  done
  echo "::error::mysqld did not start"
  cat "$work/mysql.err" >&2
  return 1
}

stop_mysql() {
  mysqladmin --no-defaults --socket="$work/mysql.sock" --user=root shutdown || true
  wait
}

run() {
  local out=$1 pgbin
  mkdir -p "$out"
  printf '{"os": "%s", "mode": "%s"}\n' "${BENCH_OS:-local}" "${BENCH_MODE:-unknown}" >"$out/meta.json"

  bench "$out" fsync-files "write 1000 small files with fsync" \
    "rm -rf $work/files" \
    "python3 $here/workloads.py files $work/files"

  bench "$out" sqlite "sqlite: 1000 autocommit inserts" \
    "rm -f $work/bench.db" \
    "python3 $here/workloads.py sqlite $work/bench.db"

  pgbin="$(pg_bin || true)"
  if [[ -n $pgbin ]]; then
    bench "$out" initdb "postgres initdb" \
      "rm -rf $work/pgdata" \
      "$pgbin/initdb --pgdata $work/pgdata --auth trust --username bench"

    start_postgres "$pgbin"
    "$pgbin/pgbench" --initialize --quiet postgres

    bench "$out" pgbench "postgres: pgbench, 1000 transactions" \
      "true" \
      "$pgbin/pgbench --no-vacuum --client 1 --transactions 1000 postgres"

    bench "$out" createdb "postgres: create and drop 20 databases" \
      "true" \
      "for i in \$(seq 20); do $pgbin/createdb tmp\$i && $pgbin/dropdb tmp\$i; done"

    bench "$out" migrations "postgres: 200 CREATE TABLE + CREATE INDEX migrations" \
      "$pgbin/dropdb --if-exists migrate && $pgbin/createdb migrate" \
      "$pgbin/psql --quiet --no-psqlrc --set ON_ERROR_STOP=1 --dbname migrate --file $work/migrations.sql"

    stop_postgres "$pgbin"
  fi

  if [[ -d $work/mysql-data ]]; then
    start_mysql
    bench "$out" mysql "mysql: 1000 autocommit inserts" \
      "${mysql[*]} bench -e 'DROP TABLE IF EXISTS t; CREATE TABLE t (id INT AUTO_INCREMENT PRIMARY KEY, value TEXT)'" \
      "${mysql[*]} bench <$work/inserts.sql"
    stop_mysql
  fi

  # Hosted runner images pass --force-unsafe-io to dpkg; undo that to see what other machines get.
  bench "$out" apt-install "sudo apt-get install ${apt_packages[*]} (dpkg fsync on)" \
    "${apt_get[*]} purge --autoremove ${apt_packages[*]}" \
    "${apt_get[*]} -o Dpkg::Options::=--no-force-unsafe-io install --no-download ${apt_packages[*]}"
}

case "${1:-}" in
  prepare) prepare ;;
  run) run "${2:?usage: run.sh run <output-dir>}" ;;
  *)
    echo "usage: run.sh prepare | run.sh run <output-dir>" >&2
    exit 64
    ;;
esac
