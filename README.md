# bccusage

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Language: Blood](https://img.shields.io/badge/Language-Blood%200.0.22%2B-orange.svg)](https://github.com/anomalyco/blood)

**English** | [简体中文](README.zh-CN.md)

A fast, zero-dependency, single-binary token usage and cost tracker for local AI coding agents, written in pure [Blood](https://github.com/anomalyco/blood) with zero `unsafe` blocks.

Currently supports **Antigravity** (direct `bsqlite` reading of live WAL-mode SQLite databases + pure-Blood Protobuf decoding) and **Claude Code** (streaming JSONL parser with deduplication).

## Highlights

- **Single native binary, zero runtime dependencies** — no Node.js, Python, or external `sqlite3` required; no `unsafe` code anywhere in the codebase.
- **158x–960x faster warm queries vs `ccusage`** — `29.0 ms` for today, `63.1 ms` for 4 days, `73.8 ms` for 7 days, and `176.2 ms` for a full 30-day scan across `11.2 GB` of local SQLite logs.
- **3.93x faster even on lightweight Claude-only scans** — `9.4 ms` warm median vs `36.9 ms` for native `ccusage claude daily --offline`.
- **Incremental `bsqlite` session cache with orphan cleanup** — stores per-file fingerprints `(path, mtime_ns, size, wal_mtime_ns, wal_size)` and token aggregates (never costs), so pricing refreshes do not invalidate token caches.
- **Exact token reconciliation** — zero token drift across completed historical windows against `ccusage 20.1.4`, with transparent handling of unpriced and estimated models.
- **Compact on-demand pricing cache** — converts LiteLLM's `6.61 MB` JSON into a `490.9 KB` integer picodollar TSV (`litellm_prices_compact.tsv`) and parses only the models present in the current report.

## Performance Benchmarks

Measured on **Apple M3 (8-core)**, macOS, real local logs (`2,885` Antigravity SQLite `.db` files + WAL, ~`11.2 GB`; `24` Claude Code `.jsonl` files, `290.6 MB`; `bccusage` index cache `52.6 MB`). All runs executed with `--offline` and verified exact token counts with zero errors.

### Warm Cache Latency Across Windows

System load average during steady-state warm runs: `(3.51, 6.13, 8.47)`. `bccusage` values are medians of 5 runs.

| Scenario | `bccusage` Median | `bccusage` Range (Min–Max) | Native `ccusage 20.1.4` | Speedup |
| :--- | :---: | :---: | :---: | :---: |
| Today `1d` (`202` DBs) | **`29.0 ms`** | `27.8–91.5 ms` | `27,835.2 ms` (1 run) | **~960x** |
| History `4d` (`624` DBs) | **`63.1 ms`** | `62.4–79.3 ms` | `27,998.2 ms` (3 runs) | **444x** |
| History `7d` (`909` DBs) | **`73.8 ms`** | `73.4–83.4 ms` | `28,448.2 ms` (1 run) | **385x** |
| History `30d` (`2,885` DBs, full) | **`176.2 ms`** | `165.5–181.2 ms` | `27,922.6 ms` (1 run) | **158x** |
| Claude Code only `4d` (`24` JSONLs) | **`9.4 ms`** | `8.2–10.1 ms` | `36.9 ms` (5 runs) | **3.93x** |

### Cold Scan Comparison (No Token Cache)

Even without the `bsqlite` incremental cache, `bccusage` outperforms both a Python mtime-pruning wrapper (`usage_report.py`) and unpruned native `ccusage`:

| Scenario (`--offline`) | `bccusage --no-cache` Median | `usage_report.py` (pruned `ccusage`) | Native `ccusage` (unpruned) | Speedup vs Native |
| :--- | :---: | :---: | :---: | :---: |
| History `4d` (mtime-pruned, `622` DBs) | **`339.5 ms`** (`290.7–972.2 ms`) | `905.5 ms` (`831.2–1,124.1 ms`) | `27,998.2 ms` | **82.5x** |
| History `7d` (mtime-pruned, `908` DBs) | **`647.7 ms`** (`530.1–930.1 ms`) | `2,458.4 ms` (`1,359.7–3,812.4 ms`) | `28,448.2 ms` | **43.9x** |
| History `30d` (full, `2,884` DBs) | **`8,596.2 ms`** (`8,315.1–9,120.3 ms`) | `28,697.3 ms` (`28,685.6–28,771.8 ms`) | `27,922.6 ms` | **3.25x** |

> All fixed-window runs produced identical token counts matching `ccusage` exactly: `4d` (~`3.14B`), `7d` (~`4.50B`), `30d` (~`19.2B`, Antigravity + Claude), Claude `4d` (~`83.8M`).

### Why It Is Fast

1. **Direct `bsqlite` + tuned index cache** — opens `~/.cache/bccusage/index.db` once per run with `open_rw_trusted`, WAL mode, `synchronous = NORMAL`, and a composite `(agent, local_date)` index so single-day and Claude-only queries avoid full table scans.
2. **mtime + active WAL pruning** — skips historical Antigravity SQLite databases whose `.db` and non-empty `.db-wal` predate the query window (with a 1-day timezone buffer).
3. **Zero-allocation-overhead Protobuf decoder** — parses Antigravity `gen_metadata` and `steps.metadata` blobs directly in pure Blood without spawning subprocesses or third-party runtimes.
4. **Compact picodollar pricing cache** — converts LiteLLM's `6,613.3 KB` JSON once into a `490.9 KB` integer-scaled TSV (`1e-12 USD/token` resolution, zero float truncation) and parses only keys referenced by the current query.

## Optimization Impact (Before vs After)

Key speedups achieved during the optimization pass on the same `11.2 GB` dataset:

| Warm Query Scenario (`--offline`) | Before | After | Improvement |
| :--- | :---: | :---: | :---: |
| Today `1d` (`202` DBs) | `1,569.4 ms` | **`29.0 ms`** | **54.1x faster** |
| History `4d` (`624` DBs) | `413.1 ms` | **`63.1 ms`** | **6.55x faster** |
| History `7d` (`909` DBs) | `1,343.4 ms` | **`73.8 ms`** | **18.2x faster** |
| History `30d` (`2,885` DBs) | `1,903.3 ms` | **`176.2 ms`** | **10.8x faster** |
| Claude Code only `4d` (`24` JSONLs) | `112.3 ms` | **`9.4 ms`** | **11.9x faster** |

## Accuracy & Reconciliation vs `ccusage 20.1.4`

Reconciled across a completed 7-day window (~`4.50B` total tokens; exact dollar amounts and dates anonymized):

| Agent / Window Day | Token Diff | Model Set Match | Relative Cost Diff |
| :--- | :---: | :---: | :---: |
| `claude` (3 active days) | `0` | Exact | `0.00%` |
| `antigravity` Day 1 | `0` | Exact | `0.00%` |
| `antigravity` Day 2 | `0` | Exact | `+0.02%` |
| `antigravity` Day 3 | `0` | Exact | `0.00%` |
| `antigravity` Day 4 | `0` | Exact | `0.00%` |
| `antigravity` Day 5 | `0` | Exact | `0.00%` |
| `antigravity` Day 6 | `0` | Exact | `+0.33%` |
| `antigravity` Day 7 | `0` | Exact | `+0.11%` |

Notes on remaining cost differences:
- The small deltas on Day 2 (`+0.02%`), Day 6 (`+0.03%` from model attribution), and Day 7 (`+0.11%`) come from `steps.metadata` entries whose explicit protobuf `model_enum` is `1532` (`gemini-4-neon`). `bccusage` honors the explicit field, whereas `ccusage` inherits the previous `gen_metadata` model (`gemini-4-helium`) on step-only fallbacks.
- On Day 6, `gemini-helium-tiered-xhigh` (`+0.30%`) resolves via the standard `-tiered-` fallback against LiteLLM's official `gemini/gemini-helium` entry (flagged as `estimatedPricing`), matching how `gemini-4-hydrogen-tiered-high` resolves.
- In `--offline` mode, `bccusage` retains its static fallback price for `claude-opus-5-6`; `ccusage --offline` treats it as unpriced (`$0.00`).
- `opencode`, `dsh`, and other agents supported by `ccusage` are not yet built into `bccusage`.

## Installation & Build

### Pre-built Binaries

Pre-built binaries are published on [GitHub Releases](https://github.com/try-to-fly/bccusage/releases) with `SHA256SUMS.txt` verification.

| Platform | Target | Status |
| :--- | :--- | :---: |
| macOS (Apple Silicon) | `macos-arm64` | Supported |
| Linux (`x86_64`, glibc 2.27+) | `linux-x86_64` | Supported |
| Linux (`arm64`, glibc 2.27+) | `linux-arm64` | Supported |
| Windows (`x86_64`) | `windows-x86_64` | Experimental |

#### One-line Install (macOS / Linux)

Installs to `~/.local/bin/bccusage` by default (override via `--version`, `--dir`, `BCCUSAGE_VERSION`, or `BCCUSAGE_INSTALL_DIR`):

```sh
curl -fsSL https://raw.githubusercontent.com/try-to-fly/bccusage/main/scripts/install.sh | sh
```

#### One-line Install (Windows PowerShell, Experimental)

Installs to `%LOCALAPPDATA%\bccusage\bin\bccusage.exe` and adds it to your user `PATH`:

```powershell
irm https://raw.githubusercontent.com/try-to-fly/bccusage/main/scripts/install.ps1 | iex
```

#### Manual Download & Checksum Verification

Download the archive for your platform and `SHA256SUMS.txt` from [GitHub Releases](https://github.com/try-to-fly/bccusage/releases), then verify before extracting:

```sh
# Linux
grep "bccusage-v0.1.0-linux-x86_64.tar.gz" SHA256SUMS.txt | sha256sum -c -
tar -xzf bccusage-v0.1.0-linux-x86_64.tar.gz

# macOS
grep "bccusage-v0.1.0-macos-arm64.tar.gz" SHA256SUMS.txt | shasum -a 256 -c -
tar -xzf bccusage-v0.1.0-macos-arm64.tar.gz
```

### Build from Source

Requires [Blood](https://github.com/anomalyco/blood) `0.0.22` or later (installed by default at `~/.blood/bin/blood`).

```sh
git clone https://github.com/try-to-fly/bccusage.git
cd bccusage

blood pkg fetch
blood check
blood test
blood build bccusage.main -o ~/.local/bin/bccusage --release
```

## Usage

```sh
bccusage [daily|weekly|monthly|session] [options]
```

Common examples:

```sh
# This week's daily report (Monday start) with period-over-period comparison in Markdown
bccusage daily --range week --compare --format markdown

# Today's summary in terminal table format
bccusage daily --range today

# Last 30 days grouped by week or month
bccusage weekly --range 30d
bccusage monthly --range 30d

# Top 8 highest-token sessions this week
bccusage session --range week --top 8

# Custom date range with JSON output
bccusage daily --since 2026-12-21 --until 2026-12-24 --format json
```

### Options

| Option | Description |
| :--- | :--- |
| `--range <preset>` | `today`, `yesterday`, `week`, `last-week`, `7d`, `30d`, `month` (default: `week`) |
| `--since <date>` / `--until <date>` | Date filter (`YYYY-MM-DD` or `YYYYMMDD`) |
| `--compare` | Compare against the previous period (and full previous week/month when incomplete) |
| `--agent <list>` | `auto`, `all`, or comma-separated list (`antigravity`, `claude`) |
| `--by-agent` / `--breakdown` | Show per-agent or per-model breakdown in `table` output |
| `--top <N>` | Number of sessions shown in `session` mode (default: `10`) |
| `--format <fmt>` | `table`, `markdown`, or `json` (default: `table`) |
| `--no-cache` | Bypass `~/.cache/bccusage/index.db` incremental cache |
| `--no-prune` | Disable mtime and active WAL file pruning |
| `--offline` / `--fresh-pricing` | Control LiteLLM pricing fetch (default: 24-hour TTL cache) |
| `--no-color` | Disable ANSI colors in terminal output |

## Architecture & Data Semantics

- **Antigravity** — scans `~/.gemini/antigravity*` and `~/.config/antigravity` under `conversations/*.db` (or `ANTIGRAVITY_DATA_DIR`), supporting live WAL mode (32 KB pages). Uses `.db` filename as `sessionId`, decodes `gen_metadata` plus step-only `steps.metadata` records, and deduplicates across databases by `response_id`.
- **Claude Code** — streams `*.jsonl` under `~/.claude/projects` and `~/.config/claude/projects` (respects `CLAUDE_CONFIG_DIR`). Skips `isApiErrorMessage: true` lines, deduplicates on `(message.id, requestId)`, and tracks 5m vs 1h prompt cache writes.
- **Incremental Cache** — `~/.cache/bccusage/index.db` (`bsqlite`, WAL mode, `(agent, local_date)` index) stores file fingerprints and aggregated token rows only. Query reads filter against live candidate paths and automatically prune deleted orphan database paths.
- **Pricing Engine** — fetches LiteLLM `model_prices_and_context_window.json` via `http.Client.Live` (with `alias_of` resolution and 200k tiered pricing), persists a compact picodollar TSV cache (`litellm_prices_compact.tsv`), and falls back to a minimal built-in table for unlisted models.
- **Sandbox Detection** — when all target log directories return permission denied, writes `SANDBOX_BLOCKED:` to stderr and exits with code `2`.

### Adding a New Agent

1. Register a new variant in `AgentKind` inside [model.blood](model.blood).
2. Add a loader module implementing discovery and `parse_*_batch_parallel` returning `CachedAgg`.
3. Wire it into the load/cache branches in [main.blood](main.blood) to reuse aggregation, pricing, and rendering automatically.

## License

[MIT](LICENSE) © 2026 try-to-fly

## Acknowledgements

- Inspired by [ccusage](https://github.com/ryoppippi/ccusage)
- Built with [Blood](https://github.com/anomalyco/blood) (`bsqlite` and `http`)
