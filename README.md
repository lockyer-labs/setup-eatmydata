# setup-eatmydata

A GitHub Action that installs [eatmydata](https://www.flamingspork.com/projects/libeatmydata/)
and enables it for the rest of the job. eatmydata turns `fsync()`, `fdatasync()`, `sync()`
and friends into no-ops, which speeds up anything that insists on durable writes, such as
SQLite or Postgres databases used by tests. See [Benchmarks](#benchmarks) for how much.

CI runners are thrown away after the job, so durability buys nothing there.

## Usage

```yaml
steps:
  - uses: daniellockyer/setup-eatmydata@main
  - run: npm test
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
These are from [this run](https://github.com/daniellockyer/setup-eatmydata/actions/runs/46606902394)
on GitHub-hosted runners, in December 2026.

### `ubuntu-24.04` (x64)

| Workload | Off | `scope: env` | `scope: system` |
| --- | ---: | ---: | ---: |
| SQLite: 1000 autocommit inserts | 1.05 s | 0.09 s (11.9×) | 0.09 s (11.7×) |
| Write 1000 small files with fsync | 0.76 s | 0.05 s (15.0×) | 0.05 s (14.0×) |
| Postgres `initdb` | 0.56 s | 0.39 s (1.4×) | 0.41 s (1.3×) |
| `git clone` curl/curl from a local mirror | 9.25 s | 8.46 s (1.1×) | 8.64 s (1.1×) |
| `npm ci` from a warm cache | 1.81 s | 1.79 s (1.0×) | 1.79 s (1.0×) |
| `sudo apt-get install texlive-latex-base` | 20.75 s | 20.62 s (1.0×) | 20.48 s (1.0×) |

### `ubuntu-24.04-arm`

| Workload | Off | `scope: env` | `scope: system` |
| --- | ---: | ---: | ---: |
| SQLite: 1000 autocommit inserts | 1.60 s | 0.06 s (25.7×) | 0.06 s (25.9×) |
| Write 1000 small files with fsync | 0.67 s | 0.04 s (16.2×) | 0.04 s (16.2×) |
| Postgres `initdb` | 0.52 s | 0.42 s (1.2×) | 0.41 s (1.3×) |
| `git clone` curl/curl from a local mirror | 9.77 s | 9.16 s (1.1×) | 9.09 s (1.1×) |
| `npm ci` from a warm cache | 2.11 s | 2.15 s (1.0×) | 2.10 s (1.0×) |
| `sudo apt-get install texlive-latex-base` | 31.22 s | 31.13 s (1.0×) | 30.42 s (1.0×) |

The gains are large for workloads that fsync after every small write, like databases running in
tests, and small for everything else. `apt-get` gets nothing on hosted runners, because the runner
images already configure dpkg with `--force-unsafe-io`, which skips the same fsync calls.

## Development

```sh
mise install
actionlint
shellcheck setup.sh .github/bench/run.sh .github/test/check.sh
```
