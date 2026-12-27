# Hy4.1-Flash SM89 统一部署手册（TP4 MXFP4 / TP8 FP8）

本目录把两种 SM89 部署合并到同一套代码中：同一套依赖构建、配方补丁、BF16 转换器、签名校验和 OpenAI 兼容服务，只是张量并行度和路由专家精度不同。

| 项目 | TP4 | TP8 |
| --- | --- | --- |
| 构建/安装入口 | [setup-tp4.sh](setup-tp4.sh) | [setup-tp8.sh](setup-tp8.sh) |
| 启动入口 | [server-tp4.sh](server-tp4.sh) | [server-tp8.sh](server-tp8.sh) |
| 默认物理 GPU（脚本配置） | `5,6,7,8` | `0,1,2,3,5,6,7,8` |
| 路由专家 | MXFP4（每 32 元素一组，E8M0 尺度） | FP8（K64 分组，E4M3 + 每 64 元素一个 F32 尺度） |
| Engram | FP8 E4M3 + E8M0，驻留主机 RAM | BF16，磁盘模式，16 GiB 行缓存 |
| 其余权重 | 除专家/Engram 外保持源精度（BF16），导出启用在线 MXFP8 | 除专家外保持源精度（BF16，少量 F32）；Engram 为 BF16 |
| 配方标记 | `hy41-tp4-mxfp4-8192` | `hy41-tp8-k64-8192` |
| 文本并发 / prefill 分块 | 8 路 / 8192 | 8 路 / 8192 |
| 上下文容量 | 由显存、并发和缓存配置决定，启动后查看 `/v1/models` | 同左 |
| 服务端 DFly2.1 草稿数 | 4 | 2 |
| API 模型名 / 默认端口 | `Hy4-Flash` / `8075` | `Hy4-Flash` / `8075` |

默认 GPU 映射来自脚本配置，适用于参考测试机型的卡序。其他显卡布局请用 `CUDA_VISIBLE_DEVICES` 指定 4 张或 8 张逻辑 GPU，并在构建和启动时保持同一套顺序。

工作区必须按模式分开。两个工作区各自保存本地签名密钥、转换检查点、核心、引擎和 API Key。

## 环境要求

- Linux x86-64，NVIDIA 驱动、完整 CUDA Toolkit、Python 3.12、Rust 1.94.1（`scripts/hy41-env.sh` 会在已安装时自动选择）。
- 构建工具：`git`、`cmake`、`ninja`、`nasm`、`pkg-config`、`protoc`、`liburing`。
- 显卡：SM89。TP4 需要 4 张、TP8 需要 8 张 32 GiB 级显卡，导出前 GPU 需空闲。
- 首次从 BF16 构建需要较大的本地存储和主机内存；源权重约 411 GiB，工作区还会保存转换检查点和核心。工作区文件系统必须支持硬链接。
- TP8 的 Engram 默认走磁盘模式，不需要把 BF16 Engram 常驻内存；TP4 使用主机 RAM 保存 FP8 Engram。
- 必须从保留 `.git` 的 Git checkout 使用，不能放在另一个 Git 仓库里面；首次构建会用 `git archive HEAD` 提取运行时源码。工作区必须放在仓库之外。

需要 Python 3.12。脚本会优先使用 `SM89_PYTHON` 指向的解释器，否则尝试发现已准备好的 Python 环境；也可以在命令前显式指定：

```bash
export SM89_PYTHON=/path/to/python3.12
```

如果找不到合适的环境，构建脚本会在 `WORK_DIR` 下创建私有 venv 并安装固定版本依赖。首次安装依赖需要访问 PyPI、PyTorch wheel 源、GitHub 和 Rust 依赖源。

## 获取代码

```bash
git clone https://github.com/zjgp/flare-hy4flash-sm89.git
cd flare-hy4flash-sm89
```

## 工作区的验证与启动

以下用占位路径表示工作区；已有工作区只需把变量替换为本机路径。`setup-*` 在已有核心时不会重新转换或导出，只检查工作区标记、补丁状态、签名和运行配置：

```bash
cd /path/to/flare-hy4flash-sm89

TP4_WORK=/path/to/tp4-workspace
TP8_WORK=/path/to/tp8-workspace
BF16_DIR=/path/to/Hy4.1-flash-BF16

# 仅验证签名和部署规格，不启动服务
bash sm89-hy4-flash/setup-tp4.sh "$TP4_WORK" "$BF16_DIR"
bash sm89-hy4-flash/setup-tp8.sh "$TP8_WORK" "$BF16_DIR"

# 启动 TP4（4 卡）
bash sm89-hy4-flash/server-tp4.sh "$TP4_WORK"

# 或启动 TP8（8 卡）
bash sm89-hy4-flash/server-tp8.sh "$TP8_WORK"
```

`setup-*` 和 `server-*` 会自动加载 `scripts/hy41-env.sh`。直接调用 `hy41.sh` 时请先执行 `source sm89-hy4-flash/scripts/hy41-env.sh`，以便使用自动发现的 Python 环境。

服务默认只监听 `127.0.0.1:8075`。需要局域网访问时显式设置监听地址：

```bash
FLARE_HOST=0.0.0.0 bash sm89-hy4-flash/server-tp8.sh "$TP8_WORK"
```

访问地址为 `http://<server-ip>:8075/v1`，其中 `<server-ip>` 可用 `hostname -I` 查询。修改端口用 `FLARE_PORT`，例如 `FLARE_PORT=8076`。

常用环境变量：

| 变量 | 默认 | 作用 |
| --- | --- | --- |
| `CUDA_VISIBLE_DEVICES` | 未设置时使用脚本默认 GPU 映射 | 指定本模式使用的逻辑 GPU，构建和启动保持一致 |
| `FLARE_HOST` | `127.0.0.1` | HTTP 监听地址；局域网访问设为 `0.0.0.0` |
| `FLARE_PORT` | `8075` | HTTP 端口 |
| `FLARE_API_KEY_FILE` | 工作区 `api-key`（存在时） | 服务端/客户端覆盖 API Key 文件 |
| `PREFIX_CACHE_MEMORY` | `64G` | 主机前缀缓存预算 |
| `HY4_KV_CACHE_LIMIT` | `memory` | 共享 KV 容量；默认 `memory`（按可用显存自动规划），也可设置固定 token 数（如 `524288`） |
| `HY4_MTP_DRAFT_TOKENS` | TP4 MXFP4 为 `4`；TP8 FP8 为 `2` | 服务端 DFly2.1 草稿数；TP8 FP8 可在已导出 width 1–5 内调整，TP4 MXFP4 当前核心固定为 width=5，只能运行 4 枚 |
| `HY4_EMBEDDING_STORAGE` | TP8 为 `disk` | TP8 Engram 存储位置；TP4 固定走 RAM |
| `HY4_EMBEDDING_CACHE` / `HY4_EMBEDDING_WORKERS` | `16G` / `4` | TP8 磁盘 Engram 的行缓存和 worker 数 |
| `SM89_PYTHON` | 自动发现可用的 Python 3.12 | 构建/运行使用的 Python 解释器 |

服务在前台运行，按 `Ctrl+C` 可优雅停止。后台运行时保存 PID 与日志：

```bash
W=/path/to/tp8-workspace
mkdir -p "$W/logs"
FLARE_HOST=0.0.0.0 setsid nohup bash sm89-hy4-flash/server-tp8.sh "$W" \
  >> "$W/logs/server.log" 2>&1 < /dev/null &
echo $! > "$W/logs/server.pid"

# 停止
kill -TERM "$(cat "$W/logs/server.pid")"
```

按脚本默认 GPU 映射，TP4 和 TP8 使用的 GPU 集合有重叠，并且都监听 `8075`，因此**不能同时运行**。切换模式前先停止现有服务并确认端口释放。

## 从零构建

首次使用请为新模式准备一个独立的空工作区，不能与另一种模式或旧配方共用。下面的 GPU 列表按实际机器设置：

```bash
cd /path/to/flare-hy4flash-sm89
BF16_DIR=/path/to/Hy4.1-flash-BF16

# TP8：8 卡 FP8
CUDA_VISIBLE_DEVICES=0,1,2,3,4,5,6,7 \
bash sm89-hy4-flash/setup-tp8.sh /path/to/new-tp8-workspace "$BF16_DIR"

# TP4：4 卡 MXFP4
CUDA_VISIBLE_DEVICES=0,1,2,3 \
bash sm89-hy4-flash/setup-tp4.sh /path/to/new-tp4-workspace "$BF16_DIR"
```

`setup-*` 会自动完成：

1. 准备或复用固定版本的运行时、原生导出器、模型配方和 FlashInfer。
2. 从 BF16 源做转换：TP4 生成 MXFP4 专家和 FP8 Engram；TP8 生成 FP8 专家和 BF16 Engram。
3. 导出、优化并本地签名核心。
4. 校验签名、rank 数量、并发规格和验证宽度。

省略最后一个 BF16 目录参数时，脚本会自动下载固定 ModelScope 修订到 `<WORK_DIR>.bf16`。已有完整快照时传入本地目录，避免重复下载。首次构建的导出和内核调优可能需要较长时间，期间以日志和缓存文件增长为准。

工作区目录会自动创建为 `0700`，必须归当前用户所有。`tensor-parallel` 文件记录配方；用错模式的脚本会拒绝继续：

| 模式 | `tensor-parallel` 内容 |
| --- | --- |
| TP4 MXFP4 | `hy41-tp4-mxfp4-8192` |
| TP8 FP8 | `hy41-tp8-k64-8192` |

> 模式名称写作 **TP8 FP8**；脚本参数 `--k64-tp8` 和配方标记 `hy41-tp8-k64-8192` 中的 `k64` 表示 FP8 专家按 64 元素分组，不是另一种权重精度。已有工作区无需改名或重建。

已有核心的工作区可直接使用；需要重新转换或更换配方时请新建工作区，不要手工修改签名、清单或配方标记。

## API Key 与接口

工作区内存在 `api-key` 时，服务端自动传入 `--api-key-file`。OpenAI 兼容接口使用 Bearer 头：

```bash
W=/path/to/tp8-workspace
KEY=$(cat "$W/api-key")

# 模型信息
curl --noproxy '*' http://127.0.0.1:8075/v1/models \
  -H "Authorization: Bearer $KEY"

# 对话
curl --noproxy '*' http://127.0.0.1:8075/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $KEY" \
  -d '{
    "model": "Hy4-Flash",
    "messages": [{"role": "user", "content": "只回复数字：17+25"}],
    "max_tokens": 64,
    "temperature": 0,
    "chat_template_kwargs": {"reasoning_effort": "no_think"}
  }'
```

- `base_url`：`http://127.0.0.1:8075/v1`（局域网用实际主机 IP）。
- 不带 Key 或 Key 错误时，模型和对话接口返回 `401`。
- Anthropic 风格的 `/v1/messages` 还可使用 `x-api-key`；OpenAI 兼容接口不接受只带 `x-api-key`。
- `/health` 和 `/metrics` 不要求鉴权；不要把这两个接口直接暴露到不可信网络。
- 用 `FLARE_API_KEY_FILE=/path/to/key` 可以覆盖工作区密钥文件。
- 仓库内的验收客户端会自动读取 `$WORK_DIR/api-key`；独立运行时也可用 `FLARE_API_KEY` 或 `FLARE_API_KEY_FILE`。若 `FLARE_API_KEY_FILE` 显式指定但文件不可读，客户端会直接报错。

新工作区默认没有 `api-key`，此时服务不会启用鉴权。建议在首次启动前创建：只写入一行密钥，并限制权限：

```bash
printf '%s\n' '请替换为你的密钥' > "$W/api-key"
chmod 600 "$W/api-key"
```

工作区目录和 `api-key` 文件权限分别保持为 `0700` 和 `0600`。不要把私钥、API Key 或工作区内容提交到 Git 仓库。

## 验证与压测

服务启动并空闲时，在另一个终端执行：

```bash
TP4_WORK=/path/to/tp4-workspace
TP8_WORK=/path/to/tp8-workspace

source sm89-hy4-flash/scripts/hy41-env.sh
PYTHON=${SM89_PYTHON:-python3}

# 签名/部署规格检查
bash sm89-hy4-flash/hy41.sh --mxfp4 check "$TP4_WORK"
bash sm89-hy4-flash/hy41.sh --k64-tp8 check "$TP8_WORK"

# 快速功能与并发检查（TP4）
WORK_DIR="$TP4_WORK" FLARE_PORT=8075 "$PYTHON" \
  sm89-hy4-flash/scripts/bench_tp4.py 4 8192

# 快速功能与并发检查（TP8）
WORK_DIR="$TP8_WORK" FLARE_PORT=8075 "$PYTHON" \
  sm89-hy4-flash/scripts/bench_tp4.py 8 8192

# 包含长文检索的完整检查（由 hy41.sh 设置 TP4_BENCH_LONG=1）
bash sm89-hy4-flash/hy41.sh --k64-tp8 bench "$TP8_WORK"
```

`bench_tp4.py` 检查高难度算术、C=1/C=4/C=8 并发活跃槽位、红蓝图片和工具调用参数。完整 `bench` 还会运行长文核对码检索；长文本和高并发测试期间不要让其他客户端占用服务。

`hy41.sh` 还保留以下高级动作：

| 动作 | 用途 |
| --- | --- |
| `check` | 校验本地签名和核心规格 |
| `audit` | 额外列出核心里的计算图信息 |
| `bench` | 完整功能、并发和长文检索检查 |
| `mixed` | 8 个槽位动态补位测试 |
| `long` | 按当前共享容量执行长上下文检索 |

## 模式选择建议

- **优先模型精度**：选 TP8 FP8。8 卡 FP8 路由专家权重重建余弦相似度抽样约 `0.99968`，Engram 保持 BF16，适合对数值精度更敏感的场景；代价是更多显卡和较低吞吐。
- **更少显卡**：选 TP4 MXFP4。4 卡即可运行，路由专家是 MXFP4；代价是专家精度较低。TP4 的 Engram 使用主机 RAM。
- 两种模式的主体 KV cache 布局都来自模型配方：12 层稀疏索引注意力的分页 KV 是 FP8（656 B/记录，含 FP32 tile scale 和 BF16 RoPE），索引器 key 也是 FP8；30 层滑动窗口本地状态是 BF16。默认未启用 `--lossless-kv-compression`。
- 推测解码使用 Hy4.1 自带的 5 层 **DFly2.1** 草稿模型。核心契约里的 `speculative_proposal_source = mtp` 和导出参数 `--mtp-only` 是运行时对“学习式草稿提案”的通用命名，不是另一套独立的 MTP 草稿模型；DFly2.1 内部还会使用 checkpoint 的 `mtp_fusion` 权重。两个核心每个 rank 都包含 25 张 `speculative{batch}x{width}` 图（batch 1/2/4/6/8 × width 1–5），没有 `-no-mtp` 回退图。
- 当前默认关闭自适应验证：TP8 FP8 服务使用 `--mtp-draft-tokens 2`，TP4 MXFP4 使用 `--mtp-draft-tokens 4`。计算图和导出参数一致，但两个核心的固定宽度设置不同：TP8 FP8 核心没有固定验证宽度，可用 `HY4_MTP_DRAFT_TOKENS` 在 2–4 之间调整；TP4 MXFP4 核心导出时带了 `speculative_fixed_width=5`，服务端只能运行 4 枚草稿，尝试改成 2 或 3 会被运行时拒绝（需要重新导出不带固定宽度的核心才能调整）。
- 草稿数并不是越多越快：每多一枚草稿都会增加每轮目标验证行数，更深草稿的接受率通常更低。参考测试中，TP8 FP8 的 3 枚草稿比 2 枚慢约 6%–10%，所以默认保持 2。
- 这里的 TP4 默认配方是 **MXFP4**（`--mxfp4`）。`hy41.sh` 无模式参数时仍会进入旧的 TP4 K128 配方，不要把两者混用。

## 与旧入口和旧文档的关系

新入口是对现有共享驱动的薄封装，原有脚本仍然保留：

| 脚本 | 用途 |
| --- | --- |
| [setup-tp4.sh](setup-tp4.sh) | TP4 MXFP4 构建/验证（推荐） |
| [server-tp4.sh](server-tp4.sh) | TP4 MXFP4 启动（推荐） |
| [setup-tp8.sh](setup-tp8.sh) | TP8 FP8 构建/验证（推荐） |
| [server-tp8.sh](server-tp8.sh) | TP8 FP8 启动（推荐） |
| [hy41.sh](hy41.sh) | 两种模式和调试动作的共享驱动 |
| [setup.sh](setup.sh) / [serverun.sh](serverun.sh) | 兼容旧用法的带模式参数入口 |
| [hy41-tp8.sh](hy41-tp8.sh) | 更早的多模式兼容入口（加 `--tp8` 时为 TP8 MXFP4） |
| [hy41-tp2.sh](hy41-tp2.sh) | Hy4.1 TP2 MXFP4 四槽原版（兼容；见 [docs/HY41_TP2.md](docs/HY41_TP2.md)） |
| [hy41-tp2-short.sh](hy41-tp2-short.sh) | Hy4.1 TP2 MXFP4 八槽 Short 版；中短提示和大图首字延迟更低 |
| [hy41-tp2-c.sh](hy41-tp2-c.sh) | Hy4.1 TP2 MXFP4 八槽 C 版；预填充分块 2048，共享窗口更大 |
| [hy41-tp4-tuned.sh](hy41-tp4-tuned.sh) | Hy4.1 TP4 K128 4096 分块优化版；独立工作区 |
| [tp4.sh](tp4.sh) / [tp2.sh](tp2.sh) | Hy4（Tencent FP8）旧配方入口，不用于本手册的 Hy4.1 模式 |
| [scripts/setup_tp4.sh](scripts/setup_tp4.sh) | 底层依赖/环境构建脚本；不是用户入口 `setup-tp4.sh` |
| [scripts/serve_tp4_fp8.sh](scripts/serve_tp4_fp8.sh) / [scripts/serve_tp8_fp8.sh](scripts/serve_tp8_fp8.sh) | 底层 Flare 启动脚本 |
| [scripts/hy41_client.py](scripts/hy41_client.py) | 压测客户端共享的 API Key 读取逻辑 |

模式参数对应关系：

- `hy41.sh --mxfp4 ...`：TP4 MXFP4（`setup-tp4.sh` / `server-tp4.sh` 使用）
- `hy41.sh --k64-tp8 ...`：TP8 FP8（`setup-tp8.sh` / `server-tp8.sh` 使用）
- `hy41.sh --tp8 ...`：TP8 MXFP4（兼容）
- `hy41.sh --tp2 ...`：TP2 MXFP4 四槽原版
- `hy41.sh --tp2-short ...`：TP2 MXFP4 八槽 Short 版
- `hy41.sh --tp2-c ...`：TP2 MXFP4 八槽 C 版
- `hy41.sh --tp4-tuned ...`：TP4 K128 4096 分块优化版
- `hy41.sh ...`：旧 TP4 K128（兼容）
- `hy41-tp2.sh`：TP2 MXFP4（兼容；见 [docs/HY41_TP2.md](docs/HY41_TP2.md)）

旧版 Hy4.1 TP2/TP4 文档仍可参考通用构建和排障说明：[HY41_TP4.md](docs/HY41_TP4.md)、[HY41_TP2.md](docs/HY41_TP2.md)。它们描述的部分 TP4 配置与本手册的 TP4 MXFP4 不同，以本文和脚本参数为准。

## 注意事项

- 启动或重启前先确认服务空闲（`flare_active_requests` 为 0），避免中断长上下文请求。
- 按脚本默认 GPU 映射，两个模式的 GPU 集合有重叠且共用 `8075` 端口，不能同时运行。
- 代码、补丁或配方有更新时，优先准备新的工作区重新构建，不要覆盖已有签名核心；已有核心可用 `setup-*.sh` 做只读校验。
- 存储性能会影响冷启动加载时间，显存容量会影响最终可用的 KV 容量；以启动后 `/v1/models` 和 `/metrics` 的实际值为准。

## 相关文件

- 共享驱动：[hy41.sh](hy41.sh)
- 构建/转换：[scripts/setup_tp4.sh](scripts/setup_tp4.sh)、[hy41/convert.py](hy41/convert.py)、[hy41/deploy.py](hy41/deploy.py)
- 配方补丁：[hy41/hy41-k128-sync.patch](hy41/hy41-k128-sync.patch)、[hy41/hy41-tp8.patch](hy41/hy41-tp8.patch)、[hy41/hy41-k64-tp8.patch](hy41/hy41-k64-tp8.patch)
- 底层导出器补丁：[patches/hyperflare-exporter-bf16-engram.patch](patches/hyperflare-exporter-bf16-engram.patch)
- 测试：在安装好 `pytest` 的环境中执行 `cd sm89-hy4-flash && python -m pytest -q`
