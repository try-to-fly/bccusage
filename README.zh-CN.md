# bccusage

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Language: Blood](https://img.shields.io/badge/Language-Blood%200.0.22%2B-orange.svg)](https://github.com/anomalyco/blood)

[English](README.md) | **简体中文**

纯 [Blood](https://github.com/anomalyco/blood) 语言编写的本地多 Agent Token 用量与费用统计工具。无外部运行时依赖，无 `unsafe` 代码块，编译后为单个原生二进制。

当前支持 **Antigravity**（纯 Blood `bsqlite` 直读 live WAL 模式 SQLite + 手写 Protobuf 解码）与 **Claude Code**（流式 JSONL 解析与去重）。

## 核心特性

- **零外部运行时依赖**：不需要 Node.js、Python 或外部 `sqlite3`，全部源码零 `unsafe`。
- **热缓存 158x–960x 提速**：在 `11.2 GB` 真实本地日志下，今日 `29.0 ms`、4 天 `63.1 ms`、7 天 `73.8 ms`、30 天全量 `176.2 ms`。
- **轻量场景同样反超**：单查 Claude Code（24 个 JSONL / `290.6 MB`）热缓存中位数 **`9.4 ms`**，比原生 `ccusage claude`（`36.9 ms`）快 **`3.93x`**。
- **增量 `bsqlite` 缓存 + 孤儿清理**：仅存文件指纹 `(path, mtime_ns, size, wal_mtime_ns, wal_size)` 与 Token 聚合行，不存费用；自动过滤并清理磁盘已删除的历史数据库残留。
- **精确对账口径**：与 `ccusage 20.1.4` 在已完结 7 天窗口（`4.50B` Token）内逐日 Token 差值为 `0`、模型集合 `100%` 一致，透明标记估算价与未计价模型。
- **紧凑定价缓存按需加载**：将 LiteLLM `6.61 MB` JSON 转为 `490.9 KB` 皮美元整数 TSV（`litellm_prices_compact.tsv`），每次运行只解析本次实际出现的模型单价。

## 性能基准

测试环境：**Apple M3（8 核）**，macOS，本地真实数据集包含 `2,885` 个 Antigravity SQLite `.db` 库及 `-wal`（约 `11.2 GB`）和 `24` 个 Claude Code `.jsonl`（`290.6 MB`），`index.db` 体积 `52.6 MB`。所有运行均加 `--offline` 并校验总 Token 完全一致、零错误。

### 多时间窗口热缓存延迟

稳态热缓存测试期间系统负载 `loadavg` 为 `(3.51, 6.13, 8.47)`，`bccusage` 取 5 轮实测中位数。

| 场景 | `bccusage` 中位数 | 范围（Min–Max） | 原生 `ccusage 20.1.4` | 加速比 |
| :--- | :---: | :---: | :---: | :---: |
| 今日 `1d`（`202` 库） | **`29.0 ms`** | `27.8–91.5 ms` | `27,835.2 ms`（1 轮） | **~960x** |
| 历史 `4d`（`624` 库） | **`63.1 ms`** | `62.4–79.3 ms` | `27,998.2 ms`（3 轮） | **444x** |
| 历史 `7d`（`909` 库） | **`73.8 ms`** | `73.4–83.4 ms` | `28,448.2 ms`（1 轮） | **385x** |
| 历史 `30d`（`2,885` 库全量） | **`176.2 ms`** | `165.5–181.2 ms` | `27,922.6 ms`（1 轮） | **158x** |
| 单查 Claude Code `4d`（`24` JSONL） | **`9.4 ms`** | `8.2–10.1 ms` | `36.9 ms`（5 轮） | **3.93x** |

### 无缓存冷扫描对比（`--no-cache`）

即使关闭 `bsqlite` 增量会话缓存，`bccusage` 仍显著快于 Python mtime 剪枝包装脚本（`usage_report.py`）和未剪枝的原生 `ccusage`。

| 场景（`--offline`） | `bccusage --no-cache` 中位数 | `usage_report.py`（剪枝 `ccusage`） | 原生 `ccusage`（全量） | 对比原生加速比 |
| :--- | :---: | :---: | :---: | :---: |
| 历史 `4d`（剪枝 `622` 库） | **`339.5 ms`**（`290.7–972.2 ms`） | `905.5 ms`（`831.2–1,124.1 ms`） | `27,998.2 ms` | **82.5x** |
| 历史 `7d`（剪枝 `908` 库） | **`647.7 ms`**（`530.1–930.1 ms`） | `2,458.4 ms`（`1,359.7–3,812.4 ms`） | `28,448.2 ms` | **43.9x** |
| 历史 `30d`（全量 `2,884` 库） | **`8,596.2 ms`**（`8,315.1–9,120.3 ms`） | `28,697.3 ms`（`28,685.6–28,771.8 ms`） | `27,922.6 ms` | **3.25x** |

> 全部固定窗口各轮次均与 `ccusage` 精确到个位零差值：`4d` 约 `3.14B`、`7d` 约 `4.50B`、`30d` 约 `19.2B`（Antigravity + Claude），Claude `4d` 约 `83.8M`。

### 性能优化前后对比

同一 `11.2 GB` 数据集上完成缓存索引优化与紧凑定价缓存后的实测提升。

| 热缓存场景（`--offline`） | 优化前 | 优化后 | 提升幅度 |
| :--- | :---: | :---: | :---: |
| 今日 `1d`（`202` 库） | `1,569.4 ms` | **`29.0 ms`** | **快 54.1x** |
| 历史 `4d`（`624` 库） | `413.1 ms` | **`63.1 ms`** | **快 6.55x** |
| 历史 `7d`（`909` 库） | `1,343.4 ms` | **`73.8 ms`** | **快 18.2x** |
| 历史 `30d`（`2,885` 库） | `1,903.3 ms` | **`176.2 ms`** | **快 10.8x** |
| 单查 Claude Code `4d`（`24` JSONL） | `112.3 ms` | **`9.4 ms`** | **快 11.9x** |

### 为什么快

1. **纯 Blood `bsqlite` + 调优索引缓存**：每次运行只打开一次 `~/.cache/bccusage/index.db`，启用 `open_rw_trusted`、WAL 模式、`synchronous = NORMAL` 与 `(agent, local_date)` 复合索引，避免单日或单 Agent 查询触发全表扫描。
2. **`mtime` + 活跃 `-wal` 剪枝**：跳过主库与非空 WAL 均早于目标窗口（提前 1 天缓冲）的历史 SQLite 文件。
3. **手写纯 Blood Protobuf 解码**：直接解析 Antigravity `gen_metadata` 与 `steps.metadata` 二进制字段，无子进程开销。
4. **皮美元整数紧凑定价缓存**：首次解析 LiteLLM `6,613.3 KB` JSON 后落盘 `490.9 KB` TSV（精度 `1e-12 USD/token`，无浮点截断），后续仅反序列化本次报表出现的模型键。

## 与 `ccusage 20.1.4` 对账结果

已完结 7 天窗口（约 `4.50B` Token；具体日期与个人美元账单已脱敏）逐日对账。

| Agent / 周期 | Token 差值 | 模型集合 | 费用相对差值 |
| :--- | :---: | :---: | :---: |
| `claude`（3 个活跃日） | `0` | 完全一致 | `0.00%` |
| `antigravity` Day 1 | `0` | 完全一致 | `0.00%` |
| `antigravity` Day 2 | `0` | 完全一致 | `+0.02%` |
| `antigravity` Day 3 | `0` | 完全一致 | `0.00%` |
| `antigravity` Day 4 | `0` | 完全一致 | `0.00%` |
| `antigravity` Day 5 | `0` | 完全一致 | `0.00%` |
| `antigravity` Day 6 | `0` | 完全一致 | `+0.33%` |
| `antigravity` Day 7 | `0` | 完全一致 | `+0.11%` |

差异说明。
- Day 2（`+0.02%`）、Day 6（归属差约 `+0.03%`）、Day 7（`+0.11%`）的微小差值源于 `steps.metadata` 中明确记录的 `model_enum = 1532`（`gemini-4-neon`）；`bccusage` 按显式枚举解析，`ccusage` 在 step-only 回退时沿用上一条 `gen_metadata` 的 `gemini-4-helium`。
- Day 6 的 `gemini-helium-tiered-xhigh`（约 `+0.30%`）与 `gemini-4-hydrogen-tiered-high` 遵循同一套 `-tiered-` 回退规则，命中 LiteLLM 官方条目 `gemini/gemini-helium`（标记为 `estimatedPricing`）。
- `--offline` 模式下 `bccusage` 仍使用内置静态兜底表为 `claude-opus-5-6` 计价，`ccusage --offline` 则将其归为未计价（`$0.00`）。
- `opencode`、`dsh` 等其余 Agent 暂未内置。

## 安装与构建

### 预编译二进制

预编译二进制发布在 [GitHub Releases](https://github.com/try-to-fly/bccusage/releases)，并附带 `SHA256SUMS.txt` 校验文件。

| 平台 | 构建目标 | 状态 |
| :--- | :--- | :---: |
| macOS（Apple Silicon） | `macos-arm64` | 正式支持 |
| Linux（`x86_64`，glibc 2.27+） | `linux-x86_64` | 正式支持 |
| Linux（`arm64`，glibc 2.27+） | `linux-arm64` | 正式支持 |
| Windows（`x86_64`） | `windows-x86_64` | 实验性 |

#### 一键安装（macOS / Linux）

默认安装到 `~/.local/bin/bccusage`（支持 `--version`、`--dir` 或 `BCCUSAGE_VERSION`、`BCCUSAGE_INSTALL_DIR` 覆盖）：

```sh
curl -fsSL https://raw.githubusercontent.com/try-to-fly/bccusage/main/scripts/install.sh | sh
```

#### 一键安装（Windows PowerShell，实验性）

默认安装到 `%LOCALAPPDATA%\bccusage\bin\bccusage.exe` 并自动加入用户级 `PATH`：

```powershell
irm https://raw.githubusercontent.com/try-to-fly/bccusage/main/scripts/install.ps1 | iex
```

#### 手动下载与校验

从 [GitHub Releases](https://github.com/try-to-fly/bccusage/releases) 下载对应平台的压缩包与 `SHA256SUMS.txt`，校验通过后解压使用：

```sh
# Linux
grep "bccusage-v0.1.0-linux-x86_64.tar.gz" SHA256SUMS.txt | sha256sum -c -
tar -xzf bccusage-v0.1.0-linux-x86_64.tar.gz

# macOS
grep "bccusage-v0.1.0-macos-arm64.tar.gz" SHA256SUMS.txt | shasum -a 256 -c -
tar -xzf bccusage-v0.1.0-macos-arm64.tar.gz
```

### 从源码构建

需要 [Blood](https://github.com/anomalyco/blood) `0.0.22` 或更高版本（默认安装在 `~/.blood/bin/blood`）。

```sh
git clone https://github.com/try-to-fly/bccusage.git
cd bccusage

blood pkg fetch
blood check
blood test
blood build bccusage.main -o ~/.local/bin/bccusage --release
```

## 用法

```sh
bccusage [daily|weekly|monthly|session] [选项]
```

常用示例。

```sh
# 本周日报（周一起算），含上周同期与上周全周环比
bccusage daily --range week --compare --format markdown

# 今日终端表格速览
bccusage daily --range today

# 最近 30 天周报或月报
bccusage weekly --range 30d
bccusage monthly --range 30d

# 本周高消耗会话 Top 8
bccusage session --range week --top 8

# 指定日期并输出 JSON
bccusage daily --since 2026-12-21 --until 2026-12-24 --format json
```

### 主要选项

| 选项 | 说明 |
| :--- | :--- |
| `--range <预设>` | `today`、`yesterday`、`week`、`last-week`、`7d`、`30d`、`month`（默认 `week`） |
| `--since <日期>` / `--until <日期>` | 支持 `YYYY-MM-DD` 或 `YYYYMMDD` |
| `--compare` | 对比上一周期；未完结的周或月同时给出上期全周期参考 |
| `--agent <列表>` | `auto`、`all` 或逗号分隔名称（当前支持 `antigravity`、`claude`） |
| `--by-agent` / `--breakdown` | 在 `table` 模式展开按 Agent 或按模型分布 |
| `--top <N>` | `session` 模式显示前 N 条会话（默认 `10`） |
| `--format <格式>` | `table`、`markdown`、`json`（默认 `table`） |
| `--no-cache` | 跳过 `~/.cache/bccusage/index.db` 增量会话缓存 |
| `--no-prune` | 禁用按文件 `mtime` 与非空 `-wal` 的剪枝 |
| `--offline` / `--fresh-pricing` | 控制是否联网拉取 LiteLLM 定价 JSON（默认 24 小时 TTL 缓存） |
| `--no-color` | 关闭终端 ANSI 颜色 |

## 架构与数据口径

- **Antigravity**：扫描 `~/.gemini/antigravity*` 与 `~/.config/antigravity` 下的 `conversations/*.db`（支持 `ANTIGRAVITY_DATA_DIR` 和 live WAL 32 KB 页）。以 `.db` 文件名为 `sessionId`，解码 `gen_metadata` 并补充仅出现在 `steps.metadata` 的记录，跨库按 `response_id` 去重。
- **Claude Code**：流式扫描 `~/.claude/projects` 与 `~/.config/claude/projects`（支持 `CLAUDE_CONFIG_DIR`）下的 `*.jsonl`。跳过 `isApiErrorMessage: true` 行，按 `(message.id, requestId)` 去重并拆分 5 分钟与 1 小时缓存写入。
- **增量缓存**：`~/.cache/bccusage/index.db`（`bsqlite` WAL 模式 + `(agent, local_date)` 复合索引，`open_rw_trusted`），读取时仅返回当前磁盘候选集内的记录并自动清理孤儿路径。
- **定价引擎**：支持通过 `http.Client.Live` 拉取 LiteLLM 定价 JSON（含 `alias_of` 与 200k 长上下文阶梯），落盘紧凑皮美元 TSV 缓存，未收录模型标记缺定价。
- **沙箱检测**：目标日志目录均不可读时向 stderr 输出 `SANDBOX_BLOCKED:` 并以退出码 `2` 退出。

### 扩展新 Agent

1. 在 [model.blood](model.blood) 的 `AgentKind` 注册新枚举值。
2. 新建加载器文件实现文件发现与 `parse_*_batch_parallel` 输出 `CachedAgg`。
3. 接入 [main.blood](main.blood) 的加载与缓存分支即可复用全部聚合、定价与报表渲染逻辑。

## 开源协议

[MIT](LICENSE) © 2026 try-to-fly

## 致谢

- 灵感与对账基准来自 [ccusage](https://github.com/ryoppippi/ccusage)
- 基于 [Blood](https://github.com/anomalyco/blood)（`bsqlite` 与 `http`）构建
