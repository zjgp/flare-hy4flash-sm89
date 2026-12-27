# Hy4.1-Flash · 4 / 8 × RTX 4080 SUPER 32 GiB · SM89

本仓库提供 **Hy4.1-Flash** 在 4 张或 8 张 **RTX 4080 SUPER 32 GiB** 上的 SM89 部署：

- **TP4 MXFP4**：4 卡，路由专家使用 MXFP4，Engram 使用 FP8 并驻留主机 RAM。
- **TP8 FP8**：8 卡，路由专家使用 FP8（K64 分组），Engram 保持 BF16 并使用磁盘模式。

两种方案共用同一套安装、权重转换、补丁、签名校验和 OpenAI 兼容服务。完整的环境变量、工作区管理、API Key、并发验收和排障说明见 **[sm89-hy4-flash/README.md](sm89-hy4-flash/README.md)**。

## 方案对比

| 项目 | TP4 MXFP4 | TP8 FP8 |
| --- | --- | --- |
| 显卡 | 4 张 RTX 4080 SUPER 32 GiB | 8 张 RTX 4080 SUPER 32 GiB |
| 路由专家 | MXFP4（每 32 元素一组 E8M0 尺度） | FP8（K64 分组，每 64 元素一个 F32 尺度） |
| Engram | FP8 E4M3 + E8M0，驻留主机 RAM | BF16，磁盘模式，16 GiB 行缓存 |
| 其余权重 | 除专家/Engram 外保持源精度，导出启用在线 MXFP8 | 除专家外保持源精度；Engram 为 BF16 |
| 文本并发 / prefill 分块 | 8 路 / 8192 | 8 路 / 8192 |
| 服务端 DFly2.1 草稿数 | 4（核心固定 width=5） | 2（默认，可在已导出宽度内调整） |
| 安装/构建入口 | [setup-tp4.sh](sm89-hy4-flash/setup-tp4.sh) | [setup-tp8.sh](sm89-hy4-flash/setup-tp8.sh) |
| 启动入口 | [server-tp4.sh](sm89-hy4-flash/server-tp4.sh) | [server-tp8.sh](sm89-hy4-flash/server-tp8.sh) |

> 模式名称写作 **TP8 FP8**；脚本参数 `--k64-tp8` 和配方标记 `hy41-tp8-k64-8192` 中的 `k64` 表示 FP8 专家按 64 元素分组，不是另一种权重精度。

模型名统一为 `Hy4-Flash`，默认监听 `127.0.0.1:8075`。TP4 和 TP8 使用重叠的 GPU 集合并共用默认端口，**不能同时运行**；两种模式必须使用彼此独立的工作区。

## 硬件与系统要求

- 4 张或 8 张 RTX 4080 SUPER 32 GiB（SM89），导出前 GPU 需空闲；普通 24 GiB 显卡不适用。
- Linux x86-64，NVIDIA 驱动、完整 CUDA Toolkit、Python 3.12、Rust 1.94.1。
- 构建工具：`git`、`cmake`、`ninja`、`nasm`、`pkg-config`、`protoc`、`liburing`。
- 首次从 BF16 构建需要约 411 GiB 源权重，工作区还会保存转换检查点和核心；建议预留约 1.2 TiB 存储和至少 256 GiB 主机内存。
- TP4 使用主机 RAM 保存 FP8 Engram；TP8 的 BF16 Engram 默认使用磁盘模式。工作区文件系统必须支持硬链接。
- 仓库必须保留 `.git` 目录；工作区必须放在仓库之外，并在构建和启动时保持相同的 GPU 顺序。
- 如需指定 Python 3.12 环境，可使用 `SM89_PYTHON=/path/to/python3.12`；未指定时脚本会尝试自动发现或建立私有环境。

## 安装

```bash
git clone https://github.com/zjgp/flare-hy4flash-sm89.git
cd flare-hy4flash-sm89
```

按实际机器设置 `CUDA_VISIBLE_DEVICES`。下面使用前 4 张或前 8 张 GPU 作为示例，其他卡序请自行调整。

TP4 MXFP4（4 卡）：

```bash
export CUDA_VISIBLE_DEVICES=0,1,2,3
bash sm89-hy4-flash/setup-tp4.sh /path/to/tp4-workspace
```

TP8 FP8（8 卡）：

```bash
export CUDA_VISIBLE_DEVICES=0,1,2,3,4,5,6,7
bash sm89-hy4-flash/setup-tp8.sh /path/to/tp8-workspace
```

已有官方 BF16 快照时，在命令末尾附加权重目录可跳过下载：

```bash
export CUDA_VISIBLE_DEVICES=0,1,2,3
bash sm89-hy4-flash/setup-tp4.sh /path/to/tp4-workspace /path/to/Hy4.1-flash-BF16
```

`setup-*` 会自动准备依赖和运行时、转换权重、导出、优化并本地签名核心。首次构建可能耗时较长；省略 BF16 路径时，脚本会自动下载固定 ModelScope 修订到 `<WORK_DIR>.bf16`。已有核心的工作区再次运行 `setup-*` 只做校验，不会重新导出；更换模式或配方时请使用新的工作区。

## 运行

```bash
# TP4 MXFP4（4 卡）
bash sm89-hy4-flash/server-tp4.sh /path/to/tp4-workspace

# TP8 FP8（8 卡）
bash sm89-hy4-flash/server-tp8.sh /path/to/tp8-workspace
```

服务默认只监听 `127.0.0.1:8075`，在前台运行，按 `Ctrl+C` 停止。需要局域网访问或修改端口时：

```bash
FLARE_HOST=0.0.0.0 FLARE_PORT=8075 \
  bash sm89-hy4-flash/server-tp4.sh /path/to/tp4-workspace
```

默认 KV 容量由 `HY4_KV_CACHE_LIMIT=memory` 根据可用显存自动规划；也可以设置固定 token 上限：

```bash
HY4_KV_CACHE_LIMIT=524288 \
  bash sm89-hy4-flash/server-tp4.sh /path/to/tp4-workspace
```

TP4 MXFP4 默认草稿数为 4（核心固定 width=5，只能运行 4 枚）；TP8 FP8 默认 2，可在已导出宽度内通过 `HY4_MTP_DRAFT_TOKENS` 调整。修改端口后，客户端和压测脚本也要使用相同的 `FLARE_PORT`。

## API Key 与调用

工作区中存在 `api-key` 时，服务自动启用 Bearer 鉴权；不存在时默认不鉴权。建议在首次启动前创建：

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

`bench_tp4.py` 需要安装好 `PIL` 等依赖，并会自动读取工作区的 `api-key`。更多参数和完整检查方法见 [sm89-hy4-flash/README.md](sm89-hy4-flash/README.md#验证与压测)。

## 注意事项

- 仓库只包含代码和脚本；权重、转换检查点、核心、引擎和 API Key 需要按文档在本机构建，不会从仓库中获取。
- 首次构建前确认 GPU 空闲、端口未被占用，并准备足够的存储和主机内存。
- TP4 和 TP8 切换前先停止当前服务，确认 `8075` 端口和 GPU 已释放。
- 不要把工作区、签名私钥、`api-key` 或其他密钥文件提交到 Git 仓库。
- 上下文容量和吞吐取决于显存、配置、负载与草稿接受率；实际值以服务启动后的 `/v1/models` 和 `/metrics` 为准。

## 相关文档

- [SM89 统一部署手册](sm89-hy4-flash/README.md)
- [TP4 配方与验收](sm89-hy4-flash/docs/HY41_TP4.md)
- [TP2 配方指南](sm89-hy4-flash/docs/HY41_TP2.md)
- [四卡主机准备](QUICKSTART.md)
- [Hy4-Flash 配方说明](README.hy4.md)
- [上游 Hyperflare 说明](README.upstream.md)
- [许可证](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)

本仓库是 [bluewowo/flare-hy4flash-sm89](https://github.com/bluewowo/flare-hy4flash-sm89) 的 fork，权重由用户按对应模型许可获取。
