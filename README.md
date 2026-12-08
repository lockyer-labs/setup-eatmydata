# setup-eatmydata

A GitHub Action that installs [eatmydata](https://www.flamingspork.com/projects/libeatmydata/)
and enables it for the rest of the job. eatmydata turns `fsync()`, `fdatasync()`, `sync()`
and friends into no-ops, which speeds up anything that insists on durable writes, such as
SQLite or Postgres databases used by tests. See [Benchmarks](#benchmarks) for how much.

CI runners are thrown away after the job, so durability buys nothing there.

## Usage

```yaml
steps:
  - uses: lockyer-labs/setup-eatmydata@v0.1.0
  ...
```

### Inputs

| Input   | Default | Description |
| ------- | ------- | ----------- |
| `scope` | `env`   | `env`, `system` or `none`. See below. |

- **`env`** sets `LD_PRELOAD` through `$GITHUB_ENV`, so every later step in the job uses eatmydata.
  `sudo` always strips `LD_PRELOAD`, so `sudo apt-get` is not affected. Use `sudo eatmydata apt-get`
  or `scope: system` for that.
- **`system`** writes the library to `/etc/ld.so.preload`, so every new process on the machine uses it,
  including `sudo`, `apt-get` and services you start later. On self-hosted runners this outlives the
  job, so remove the line from `/etc/ld.so.preload` afterwards.
- **`none`** only installs it. Prefix commands with `eatmydata` yourself.

### Outputs

| Output    | Description |
| --------- | ----------- |
| `library` | Absolute path to `libeatmydata.so` |

### Limitations

- Linux runners with `apt-get` only (Debian and Ubuntu, including `container:` jobs).
- Docker containers started with `docker run` and services that were already running when the
  action ran do not pick it up.

## Benchmarks

The [Benchmark workflow](.github/workflows/benchmark.yml) runs the same fsync-heavy workloads with
eatmydata off, with `scope: env` and with `scope: system`, then writes a comparison table to the
run summary. Run it manually from the Actions tab to choose the number of timed runs.

All three modes run one after another on the same runner VM, because disk speed varies a lot
between VMs. Each number is the mean wall-clock time of 5 runs after 1 warmup run.
These are from [this run](https://github.com/lockyer-labs/setup-eatmydata/actions/runs/46786987237)
on GitHub-hosted runners, in December 2026.

### `ubuntu-24.04` (x64)

| Workload | Off | `scope: env` | `scope: system` |
| --- | ---: | ---: | ---: |
| SQLite: 1000 autocommit inserts | 0.29 s | 0.04 s (7.6×) | 0.04 s (7.5×) |
| Write 1000 small files with fsync | 0.20 s | 0.03 s (6.7×) | 0.03 s (6.6×) |
| MySQL: 1000 autocommit inserts | 0.31 s | 0.10 s (3.2×) | 0.10 s (3.1×) |
| Postgres: 200 `CREATE TABLE` + `CREATE INDEX` migrations | 0.30 s | 0.15 s (2.0×) | 0.16 s (1.9×) |
| Postgres: `pgbench`, 5000 transactions | 1.33 s | 0.92 s (1.4×) | 1.10 s (1.2×) |
| Postgres: create and drop 20 databases | 0.46 s | 0.39 s (1.2×) | 0.39 s (1.2×) |

### `ubuntu-24.04-arm`

| Workload | Off | `scope: env` | `scope: system` |
| --- | ---: | ---: | ---: |
| SQLite: 1000 autocommit inserts | 0.57 s | 0.06 s (9.6×) | 0.06 s (9.7×) |
| Write 1000 small files with fsync | 0.31 s | 0.04 s (8.2×) | 0.04 s (8.1×) |
| MySQL: 1000 autocommit inserts | 0.54 s | 0.19 s (2.9×) | 0.18 s (2.9×) |
| Postgres: 200 `CREATE TABLE` + `CREATE INDEX` migrations | 0.50 s | 0.27 s (1.9×) | 0.27 s (1.9×) |
| Postgres: `pgbench`, 5000 transactions | 2.34 s | 1.70 s (1.4×) | 1.71 s (1.4×) |
| Postgres: create and drop 20 databases | 0.99 s | 0.54 s (1.8×) | 0.55 s (1.8×) |

Postgres and MySQL are started by a step after the action runs, the way a test suite would start
them, not as `services:` containers, which do not pick up eatmydata.

The gains are largest for workloads that fsync after every small write, like databases running in
tests. Workloads that rarely fsync, such as `npm ci` and `git clone`, showed no gain and are not
benchmarked. Neither is `apt-get`: hosted runner images already configure dpkg with
`--force-unsafe-io`, which skips the same fsync calls, and package installs are dominated by
decompression and maintainer scripts anyway.

## Development

```sh
mise install
actionlint
shellcheck setup.sh .github/bench/run.sh .github/test/check.sh
```

## License

[MIT](LICENSE)
