# Hy4.1-Flash SM89 统一部署（TP4 MXFP4 / TP8 K64）

本仓库是 [bluewowo/flare-hy4flash-sm89](https://github.com/bluewowo/flare-hy4flash-sm89) 的 fork，在保留上游 TP2/TP4 配方的基础上，增加了 4 卡 **TP4 MXFP4** 与 8 卡 **TP8 K64**（K64 FP8 路由专家 + BF16 Engram）的统一部署入口。

完整的环境变量、工作区管理、API Key、并发验收和排障说明见 **[sm89-hy4-flash/README.md](sm89-hy4-flash/README.md)**。

## 模式概览

| 模式 | 显卡 | 路由专家 | Engram | 安装/构建入口 | 启动入口 |
| --- | --- | --- | --- | --- | --- |
| TP4 MXFP4 | 4 张 SM89 32 GiB 级 | MXFP4 | FP8 + E8M0，主机 RAM | [setup-tp4.sh](sm89-hy4-flash/setup-tp4.sh) | [server-tp4.sh](sm89-hy4-flash/server-tp4.sh) |
| TP8 K64 | 8 张 SM89 32 GiB 级 | K64 FP8 | BF16，磁盘模式 | [setup-tp8.sh](sm89-hy4-flash/setup-tp8.sh) | [server-tp8.sh](sm89-hy4-flash/server-tp8.sh) |

模型名统一为 `Hy4-Flash`，默认监听 `127.0.0.1:8075`。TP4 和 TP8 使用重叠的 GPU 集合并共用默认端口，**不能同时运行**；两种模式必须使用彼此独立的工作区。

## 环境要求

- Linux x86-64，NVIDIA 驱动、完整 CUDA Toolkit、Python 3.12、Rust 1.94.1。
- 构建工具：`git`、`cmake`、`ninja`、`nasm`、`pkg-config`、`protoc`、`liburing`。
- 导出前 GPU 需空闲；普通 24 GiB 显卡不适用。
- 首次从 BF16 构建需要约 411 GiB 源权重，工作区还会保存转换检查点和核心；建议预留约 1.2 TiB 存储和至少 256 GiB 主机内存。工作区文件系统必须支持硬链接。
- 仓库必须保留 `.git` 目录；工作区必须放在仓库之外。
- 如需指定 Python 3.12 环境，可使用 `SM89_PYTHON=/path/to/python3.12`；未指定时脚本会尝试自动发现或建立私有环境。

## 安装

```bash
git clone https://github.com/zjgp/flare-hy4flash-sm89.git
cd flare-hy4flash-sm89
```

按实际机器设置 `CUDA_VISIBLE_DEVICES`，选择 8 张卡安装 TP8 K64：

```bash
CUDA_VISIBLE_DEVICES=0,1,2,3,4,5,6,7 \
  bash sm89-hy4-flash/setup-tp8.sh /path/to/tp8-workspace
```

选择 4 张卡安装 TP4 MXFP4：

```bash
CUDA_VISIBLE_DEVICES=0,1,2,3 \
  bash sm89-hy4-flash/setup-tp4.sh /path/to/tp4-workspace
```

已有官方 BF16 权重时，在命令末尾附加权重目录可跳过下载：

```bash
CUDA_VISIBLE_DEVICES=0,1,2,3 \
  bash sm89-hy4-flash/setup-tp4.sh /path/to/tp4-workspace /path/to/Hy4.1-flash-BF16
```

`setup-*` 会自动准备依赖和运行时、转换权重、导出并本地签名核心。首次构建可能耗时较长；省略 BF16 路径时会自动下载固定 ModelScope 修订到 `<WORK_DIR>.bf16`。已有核心的工作区再次运行 `setup-*` 只做校验，不会重新导出。更换模式或配方时请使用新的工作区。

## 运行

```bash
# TP4 MXFP4（4 卡）
bash sm89-hy4-flash/server-tp4.sh /path/to/tp4-workspace

# TP8 K64（8 卡）
bash sm89-hy4-flash/server-tp8.sh /path/to/tp8-workspace
```

服务默认只监听 `127.0.0.1:8075`，在前台运行，按 `Ctrl+C` 停止。需要局域网访问或修改端口时：

```bash
FLARE_HOST=0.0.0.0 FLARE_PORT=8075 \
  bash sm89-hy4-flash/server-tp4.sh /path/to/tp4-workspace
```

默认 KV 上下文由 `HY4_KV_CACHE_LIMIT=memory` 根据可用显存自动规划；也可设置固定 token 上限：

```bash
HY4_KV_CACHE_LIMIT=524288 \
  bash sm89-hy4-flash/server-tp4.sh /path/to/tp4-workspace
```

TP4 MXFP4 默认草稿数为 4，TP8 K64 为 2，可用 `HY4_MTP_DRAFT_TOKENS` 在核心允许的范围内调整。修改端口后，客户端和压测脚本也要使用相同的 `FLARE_PORT`。

## API Key 与调用

工作区中存在 `api-key` 时服务自动启用 Bearer 鉴权；不存在时默认不鉴权。建议在首次启动前创建：

```bash
W=/path/to/tp4-workspace
printf '%s\n' '请替换为你的密钥' > "$W/api-key"
chmod 600 "$W/api-key"
```

启用鉴权后：

```bash
KEY=$(cat "$W/api-key")

curl --noproxy '*' http://127.0.0.1:8075/v1/models \
  -H "Authorization: Bearer $KEY"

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

应返回 `42`。注意 `/health` 和 `/metrics` 不要求鉴权，不要直接暴露到不可信网络。

## 验证

服务未启动时可做只读签名和部署规格检查：

```bash
TP4_WORK=/path/to/tp4-workspace
TP8_WORK=/path/to/tp8-workspace

source sm89-hy4-flash/scripts/hy41-env.sh
bash sm89-hy4-flash/hy41.sh --mxfp4 check "$TP4_WORK"
bash sm89-hy4-flash/hy41.sh --k64-tp8 check "$TP8_WORK"
```

服务启动后，可在另一个终端做功能、并发、视觉和工具调用检查：

```bash
PYTHON=${SM89_PYTHON:-python3}

WORK_DIR="$TP4_WORK" FLARE_PORT=8075 "$PYTHON" \
  sm89-hy4-flash/scripts/bench_tp4.py 4 8192

WORK_DIR="$TP8_WORK" FLARE_PORT=8075 "$PYTHON" \
  sm89-hy4-flash/scripts/bench_tp4.py 8 8192
```

更多参数和完整检查方法见 [sm89-hy4-flash/README.md](sm89-hy4-flash/README.md#验证与压测)。

## 上游原有配方

以下内容来自上游项目，仍然适用于本仓库保留的 TP2/TP4 与 Hy4 配方。

## 选择部署指南

**Hy4.1-Flash** · [腾讯 Hy4.1 BF16 权重](https://modelscope.cn/models/Tencent-Hunyuan/Hy4.1-flash)

- **[Hy4.1 双卡指南 · TP2 MXFP4](sm89-hy4-flash/docs/HY41_TP2.md)** — 2 × 48 GB，C 版八路、Short 八路或四路。
- **[Hy4.1 四卡指南 · TP4 FP8](QUICKSTART.md)** — 4 × 48 GB，8 路文本并发，推荐 4096 分块。

**Hy4-Flash** · [腾讯 Hy4 FP8 权重](https://huggingface.co/tencent/Hy4-flash-FP8)

- [Hy4 双卡指南 · TP2 MXFP4](sm89-hy4-flash/docs/PART1_TP2_MXFP4.md) — 2 × 48 GB，4 路文本并发。
- [Hy4 四卡指南 · TP4 FP8](QUICKSTART.hy4.md) — 4 × 48 GB，8 路文本并发。

所有配方的 API 模型名均为 `Hy4-Flash`，默认监听 `127.0.0.1:8075`。各自使用独立工作目录、签名密钥、核心和引擎。Hy4.1 各配方可以共用一份官方 BF16 快照。多卡引擎为每个 rank 单独分配 Engram 就绪标记，修复多卡退出时的跨 CUDA 上下文等待问题。已有 Hy4.1 核心时，按卡数选择[双卡引擎升级](sm89-hy4-flash/docs/HY41_TP2.md#仅升级双卡引擎)或[四卡引擎升级](QUICKSTART.md#仅升级运行时)。

## Hy4.1 双卡快速启动

先按[Hy4.1 双卡指南](sm89-hy4-flash/docs/HY41_TP2.md)准备依赖、双向 P2P 和本地存储。下面部署侧重共享窗口的 C 版八路，每块预填充至多 2048 token，DFly2.1 固定两枚草稿。双卡参考机的八路共享窗口为 380,416 token。若更看重中短提示和大图的首字延迟，可选 [Short 八路](sm89-hy4-flash/hy41-tp2-short.sh)（354,816 token）。并发需求较低时可选[原四路入口](sm89-hy4-flash/hy41-tp2.sh)，分块 4096，参考窗口 389,888 token。

```bash
git clone https://github.com/zjgp/flare-hy4flash-sm89.git
cd flare-hy4flash-sm89
export CUDA_VISIBLE_DEVICES=0,1
bash sm89-hy4-flash/hy41-tp2-c.sh up "$HOME/hy41-tp2-c"
```

已有源权重时，在命令末尾加上 BF16 目录路径。首次构建完成后，用 `bash sm89-hy4-flash/hy41-tp2-c.sh serve "$HOME/hy41-tp2-c"` 重启。验收用同一入口的 `check` 和 `bench`，八路应看到 `C=8 active_peak=8`。切换配方时用独立工作目录重新构建，可复用 BF16 源目录，旧工作目录可保留供回退。

## Hy4.1 四卡快速启动

推荐 [4096 分块优化版](sm89-hy4-flash/hy41-tp4-tuned.sh)。四卡实测共享窗口 **610,560 token**，比 8192 分块多 108,800。两档都支持八路文本和一路图像编码。每次预填充处理的 token 数决定分块大小，八个请求共享同一个 KV 池。

如需沿用 [8192 版](sm89-hy4-flash/hy41.sh)，将下文四卡命令中的 `hy41-tp4-tuned.sh` 改为 `hy41.sh`，工作目录改为 `$HOME/hy41-tp4`。两个版本各自导出，不能直接切换同一工作目录。

需要 Linux x86-64、完整 CUDA Toolkit、Python 3.12、Rust、四卡双向 CUDA P2P 和支持硬链接的本地 SSD。**普通 24 GB 显卡不适用。** 全部放在本机时建议预留 1.2 TiB 存储和至少 256 GiB 主机内存。先完成[四卡主机准备](QUICKSTART.md#准备主机)。[四卡配方与验收](sm89-hy4-flash/docs/HY41_TP4.md)列出了各阶段的检查项。

```bash
git clone https://github.com/zjgp/flare-hy4flash-sm89.git
cd flare-hy4flash-sm89
export CUDA_VISIBLE_DEVICES=0,1,2,3
bash sm89-hy4-flash/hy41-tp4-tuned.sh up "$HOME/hy41-tp4-tuned"
```

已有完整的官方 BF16 快照时，用以下命令替换最后一行。每个用户自动生成自己的发布者和签名密钥，无需下载作者的私钥、预制核心或 GitHub 令牌。

```bash
bash sm89-hy4-flash/hy41-tp4-tuned.sh up "$HOME/hy41-tp4-tuned" /models/Hy4.1-flash
```

首次运行包含约 410 GiB 下载、CPU 转换和四卡编译。请保留 `.git`，将工作目录放在仓库外。重启只需执行 `bash sm89-hy4-flash/hy41-tp4-tuned.sh serve "$HOME/hy41-tp4-tuned"`。首次构建和重启保持相同的显卡顺序。

## Hy4.1 四卡性能实测

### 4096 优化版

4 × RTX 4090 48 GB，固定两枚 DFly2.1 草稿。冷输入 600,458 token，首字 55.693 秒，折合 10,781.5 tok/s。长文检索与随后的短问均通过。以下为不同问题、每路生成 512 token 的整批吞吐，含首字等待。

| 同时在跑的请求数 | 1 | 2 | 4 | 6 | 8 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 合计 tok/s | 180.1 | 289.7 | 418.5 | 531.1 | 579.9、618.3 |

八路测了两次，其余各一次。吞吐受负载、草稿接受率和硬件影响。[实现、适用范围与验证方法](sm89-hy4-flash/docs/HY41_TP4.md#4096-优化版)

### 8192 原版

以下为一台四卡 48 GB RTX 4090 主机的 Hy4.1 实测。采用 **8192 分块、DFly2.1 固定两枚草稿、八路文本并发、一路图像编码**。使用 FP8 E4M3 路由专家与 K128 FP32 尺度。主机内存承载 Engram 和前缀缓存，活跃 KV 留在显存中。

| 冷输入 | 首 token 等待 | 有效预填充 |
| ---: | ---: | ---: |
| 33,305 | 2.525 秒 | 13,189 tok/s |
| 66,555 | 5.041 秒 | 13,203 tok/s |
| 133,058 | 10.080 秒 | **13,200 tok/s** |
| 220,456 | 17.383 秒 | 12,683 tok/s |
| 493,808 | 43.454 秒 | 11,364 tok/s |

| 生成负载 | 合计吞吐 | 首 token 等待中位数 |
| --- | ---: | ---: |
| 单路 | 173.9 tok/s | 48.9 ms |
| 四路 | 419.0 tok/s | 69.8 ms |
| 八路 | **601.9 tok/s** | 54.4 ms |

预填充按未命中输入数除以首 token 等待时间计算，每个长度一次。生成使用不同问题，`no_think`、温度 0、每路 512 token，计入首 token 等待。八路数值是合计吞吐。实测可用 **501,760 token 共享 KV**，输入和输出都占用空间。不同卡的可用显存、互联和负载会影响结果。[测量方法和边界](sm89-hy4-flash/docs/HY41_TP4.md#性能与边界)

## 上游配方调用与验收

在同一台机器另开终端。默认仅监听 `127.0.0.1:8075`。

```bash
curl -fsS http://127.0.0.1:8075/v1/models
curl -fsS http://127.0.0.1:8075/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"Hy4-Flash","messages":[{"role":"user","content":"只回复整数，47+36等于多少？"}],"chat_template_kwargs":{"reasoning_effort":"no_think"},"temperature":0,"max_tokens":48}'
```

应返回 `83`。四卡用户在仓库根目录运行以下验收命令，确认 `C=8 active_peak=8`、红蓝单图、工具参数和长文检索通过。在空闲服务上运行，避免干扰已有会话。

```bash
bash sm89-hy4-flash/hy41-tp4-tuned.sh check "$HOME/hy41-tp4-tuned"
bash sm89-hy4-flash/hy41-tp4-tuned.sh bench "$HOME/hy41-tp4-tuned"
```

工具调用时，如果模型把函数参数写进普通正文，可启用 [Hy4.1 工具格式提示](sm89-hy4-flash/docs/HY41_TP4.md#工具格式提示)。按请求启用，无需重建核心。

## Hy4-Flash 双卡及四卡

Hy4 的两种配方均从 [腾讯官方 Hy4 FP8](https://huggingface.co/tencent/Hy4-flash-FP8) 获取原始权重。分别选择一个入口执行。它们默认占用同一端口，不能直接同时启动。

```bash
# Hy4 TP2，双卡 MXFP4
CUDA_VISIBLE_DEVICES=0,1 bash sm89-hy4-flash/tp2.sh up "$HOME/hy4-tp2"
```

```bash
# Hy4 TP4，四卡 FP8
CUDA_VISIBLE_DEVICES=0,1,2,3 bash sm89-hy4-flash/tp4.sh up "$HOME/hy4-tp4"
```

[Hy4 四卡配方](sm89-hy4-flash/docs/PART2_TP4_FP8.md) · [Hy4 双卡配方](sm89-hy4-flash/docs/PART1_TP2_MXFP4.md) · [Hy4 实测与调用示例](README.hy4.md) · [SM89 算子](sm89-hy4-flash/docs/SM89_ARCHITECTURE_AND_TUNING.md)

本仓库基于 [Hyperflare](README.upstream.md) 独立适配 SM89，提供源码和构建脚本。权重由用户按对应模型许可获取。[LICENSE](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)
