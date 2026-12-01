# setup-eatmydata

A GitHub Action that installs [eatmydata](https://www.flamingspork.com/projects/libeatmydata/)
and enables it for the rest of the job. eatmydata turns `fsync()`, `fdatasync()`, `sync()`
and friends into no-ops, which speeds up anything that insists on durable writes: `dpkg`/`apt-get`,
databases started for tests, `git`, and so on.

CI runners are thrown away after the job, so durability buys nothing there.

## Usage

```yaml
steps:
  - uses: daniellockyer/setup-eatmydata@main
  - run: sudo apt-get install -y texlive-latex-base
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

## Development

```sh
mise install
actionlint
shellcheck setup.sh .github/bench/run.sh .github/test/check.sh
```
