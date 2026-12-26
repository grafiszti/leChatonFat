# LeChatonFat - LLM Development Environment

![img](img.png)

A Docker-based setup for running llama.cpp server with GPU acceleration, SearXNG web search, and MCP tool servers — optimized for use as a local LLM provider for the Opencode coding assistant.

## Features
- **GPU Acceleration**: Multi-GPU layer splitting with automatic or manual tensor split
- **Docker Compose**: Easy setup and management with auto-detection (GPU/CPU)
- **Memory-fit Offload**: `--fit` auto-adjusts offload, split, and context to available VRAM
- **Configurable Inference**: Sampling parameters, penalties, reasoning mode, and more via `.env`
- **Jinja Chat Template**: Uses Qwen4's built-in template by default; a bundled Qwen3.x template is available for older models
- **Auto-generated Config**: Generate `opencode.json` from `.env` via script
- **SearXNG Integration**: Self-hosted privacy-focused web search service
- **MCP Servers**: Fetch, SearXNG search, and browser automation tools exposed over the LAN for Opencode
- **Simple Management**: Makefile commands for common tasks

## Prerequisites
- Docker and Docker Compose installed
- NVIDIA GPU with drivers installed (optional, falls back to CPU)
- NVIDIA Container Toolkit (for GPU support)

## Quick Start

```bash
# Copy environment template (generates a SearXNG secret)
make copy_env

# Download the default model (first run only; skip if already in ./models)
make download_qwen

# Build and start the container (auto-detects GPU/CPU)
make up

# Validate the server is running
make validate
```

## Configuration

### Model
Use `make copy_env` to create `.env` file with all settings to configure:

| Variable              | Default                                   | Description                                                                                    |
|-----------------------|-------------------------------------------|------------------------------------------------------------------------------------------------|
| `MODEL_NAME`          | `Qwen4-35B-A3B-UD-Q3_K_XL-00001-of-00002` | GGUF model filename (without `.gguf` extension)                                                |
| `MODEL_NAME_ALIAS`    | `qwen4-35b`                               | Alias exposed by the server and used in opencode.json                                          |
| `HF_REPO`             | `unsloth/Qwen4-35B-A3B-GGUF`              | Hugging Face repository for model download                                                     |
| `HF_SUBDIR`           | `UD-Q3_K_XL`                              | Subfolder inside `HF_REPO` holding this quant                                                  |
| `CTX_SIZE`            | `98304`                                   | Context window size in tokens;                                                                 |
| `MODEL_OUTPUT_TOKENS` | `16384`                                   | Output budget declared to opencode; must be below `CTX_SIZE`                                   |
| `FLASH_ATTN`          | `on`                                      | Enable flash attention                                                                         |
| `THREADS`             | `5`                                       | CPU threads for inference                                                                      |
| `BATCH_SIZE`          | `256`                                     | Prompt processing batch size                                                                   |
| `CACHE_TYPE_K`        | `q4_0`                                    | KV cache type for K tensor                                                                     |
| `CACHE_TYPE_V`        | `q4_0`                                    | KV cache type for V tensor                                                                     |
| `NO_MMAP`             | `false`                                   | Disable memory-mapped loading (`--load-mode none`). Keep `false` for Qwen4 (Engram needs mmap) |
| `PARALLEL`            | `1`                                       | Context parallelism                                                                            |
| `CACHE_RAM`           | `4096`                                    | KV cache memory budget in MiB                                                                  |

### Compaction and tool output

These values are rendered into `opencode.json` by
`make generate_opencode_config`. They keep OpenCode from filling the context
to llama.cpp's hard limit and repeatedly compacting.

| Variable                            | Default | Description                                                             |
|-------------------------------------|---------|-------------------------------------------------------------------------|
| `COMPACTION_AUTO`                   | `true`  | Enable automatic compaction                                             |
| `COMPACTION_PRUNE`                  | `true`  | Prune old tool output before compaction                                 |
| `COMPACTION_RESERVED`               | `16384` | Tokens kept free; compaction starts at `CTX_SIZE - COMPACTION_RESERVED` |
| `COMPACTION_PRESERVE_RECENT_TOKENS` | `16000` | Recent history kept verbatim after compaction                           |
| `COMPACTION_TAIL_TURNS`             | `15`    | Maximum recent user turns retained; `0` uses the token budget only      |
| `TOOL_OUTPUT_MAX_LINES`             | `200`   | Maximum lines stored from one tool result                               |
| `TOOL_OUTPUT_MAX_BYTES`             | `8192`  | Maximum bytes stored from one tool result                               |

See [docs/context_and_compaction.md](docs/context_and_compaction.md) for the
context-size ladder and the OpenSpec session pattern.

### Split GGUF models

The default Qwen4 Q3_K_XL quant ships as two shards. Set `MODEL_NAME` to the
**first shard** name without the `.gguf` extension
(`...-00001-of-00002`). `run.sh` passes that file to `llama-server`, which
loads the remaining shards automatically from the same directory, and checks
that every shard is present before starting. All shards must live directly in
`./models/`.

`make download_qwen` understands both split and single-file models. For split
models it reads `HF_SUBDIR` and downloads each shard from
`hf://<HF_REPO>/<HF_SUBDIR>/`. The Q3_K_XL files are mirrored on the Hub under
`UD-Q3_K_XL/`.

### GPU Offload
| Variable       | Default   | Description                                                                            |
|----------------|-----------|----------------------------------------------------------------------------------------|
| `GPU_LAYERS`   | `auto`    | Layers to offload: `auto` (fit decides), `all`, or a number                            |
| `SPLIT_MODE`   | `layer`   | How to split across GPUs: `layer`, `row`, `tensor`, `none`                             |
| `TENSOR_SPLIT` | *(empty)* | Manual per-GPU proportions, e.g. `42,58`; empty = automatic by available device memory |
| `MAIN_GPU`     | *(empty)* | GPU index for `none`/`row` modes (empty = default `0`)                                 |

### Memory Fit
| Variable           | Default   | Description                                                    |
|--------------------|-----------|----------------------------------------------------------------|
| `FIT`              | `on`      | Auto-adjust unset offload/context args to fit device memory    |
| `FIT_TARGET`       | `512`     | Target free-memory margin per device in MiB                    |
| `FIT_CTX`          | `98304`   | Minimum context size the fit pass may choose                   |
| `UBATCH_SIZE`      | `256`     | Physical batch size for prompt processing                      |
| `POLL_BATCH`       | `0`       | Poll batch size                                                |
| `LLAMA_EXTRA_ARGS` | *(empty)* | Extra llama.cpp flags for tuning experiments (space-separated) |

### Multi-GPU splitting

The default is `SPLIT_MODE=layer` with an empty `TENSOR_SPLIT`. In layer mode
llama.cpp splits the model automatically in proportion to the free memory of
each GPU, which is the safest default for mixed or asymmetric cards. For an
8 GB + 11 GB pair this naturally lands close to 42/58.

Setting `TENSOR_SPLIT` (for example `42,58`) forces a fixed proportion. Be
aware that an explicit `TENSOR_SPLIT` or a non-`auto` `GPU_LAYERS` disables the
corresponding `--fit` adjustment: llama.cpp logs "failed to fit params to free
device memory" and keeps the values you set. Leave both at their defaults
unless you have measured a better split for your hardware.

`MAIN_GPU` only matters for `SPLIT_MODE=none` and `row`; in the default
`layer` mode the KV cache follows the layers across the GPUs.

`tensor` mode is experimental, requires an unquantized KV cache
(`CACHE_TYPE_K=f16`, `CACHE_TYPE_V=f16`) and does not support `--fit`, so set
`FIT=off` when using it. `row` is deprecated; prefer `layer`.

### Sampling & Penalties

The defaults below are Qwen4's **thinking mode**, recommended for coding and
agent tasks. For non-thinking mode Qwen recommends `TEMP=0.7`,
`TOP_P=0.80`, `PRESENCE_PENALTY=1.5` (and `REASONING=off`).

| Variable           | Default | Description                   |
|--------------------|---------|-------------------------------|
| `TEMP`             | `1.0`   | Sampling temperature          |
| `TOP_P`            | `0.95`  | Top-p nucleus sampling        |
| `TOP_K`            | `20`    | Top-k sampling                |
| `MIN_P`            | `0.0`   | Minimum probability threshold |
| `PRESENCE_PENALTY` | `0.0`   | Presence penalty              |
| `REPEAT_PENALTY`   | `1.0`   | Repetition penalty            |

### Qwen4 runtime tuning

| Variable           | Default     | Description                                                            |
|--------------------|-------------|------------------------------------------------------------------------|
| `JINJA`            | `on`        | Enable `--jinja` (required for Qwen4's built-in tool-calling template) |
| `LAZY_MODE`        | `on`        | `--lazy-mode`; keeps Engram rows on disk and reads them on demand      |
| `TENSOR_OVERRIDE`  | *(empty)*   | Optional `-ot pattern=type`; leave empty so `--fit` can run            |
| `SPEC_TYPE`        | `draft-mtp` | `--spec-type`; MTP speculative decoding (embedded in Unsloth quants)   |
| `SPEC_DRAFT_N_MAX` | `2`         | `--spec-draft-n-max`; tokens drafted per step                          |

The Qwen4 architecture already marks the 20B Engram (`per_layer_token_embd`) as
lazy, so `LAZY_MODE=on` + mmap streams it from disk without an `-ot` override.
Any `TENSOR_OVERRIDE` makes llama.cpp abort its memory-fit pass; `run.sh` then
disables `--fit`, so only set it if you also set `FIT=off` and tune
`GPU_LAYERS`/`TENSOR_SPLIT` yourself.

Qwen4 requires a recent llama.cpp build (support landed in b12969). The repo
pins `server[-cuda]-b12973`.

### Features
| Variable        | Default                         |   | Description                                                          |
|-----------------|---------------------------------|:--|----------------------------------------------------------------------|
| `REASONING`     | `on`                            |   | Enable reasoning mode (`--reasoning on`)                             |
| `CHAT_TEMPLATE` | *(empty)*                       |   | Path to a custom Jinja template (empty = model's built-in template)  |

### Server
| Variable           | Default   | Description                    |
|--------------------|-----------|--------------------------------|
| `HOST`             | `0.0.0.0` | Bind address                   |
| `PORT_INTERNAL`    | `8080`    | Port inside Docker container   |
| `PORT_EXTERNAL`    | `8001`    | Port exposed to host           |
| `FORCE_CPU`        | `off`     | Force CPU runtime (on/off)     |
| `SEARXNG_SECRET`   | *(empty)* | Secret key for SearXNG         |

Adjust these in `.env` after copying from the template.

### Auto-generated opencode.json

Run `make generate_opencode_config` to generate `opencode.json` from `templates/opencode.json.template` using 
values from `.env`. This updates the provider URL, model name, model alias, context/output limits, compaction 
guardrails, tool-output caps, and MCP configurations automatically.

The generated model entry declares `limit.context` from `CTX_SIZE` and
`limit.output` from `MODEL_OUTPUT_TOKENS`. This is required: for a model that
openCode does not know from models.dev, the context limit defaults to `0`, which
disables automatic compaction. Without an accurate limit openCode keeps sending
the full history and llama.cpp's window fills up, so requests stall instead of
being compacted.

The generated config also sets `compaction.reserved`, `compaction.prune`,
`compaction.preserve_recent_tokens`, `compaction.tail_turns`, and
`tool_output` caps. OpenCode starts compaction near
`CTX_SIZE - COMPACTION_RESERVED`, not at the model's hard limit, which is what
prevents the repeated compaction loop. See
[docs/context_and_compaction.md](docs/context_and_compaction.md) for the
context-size ladder, recall test, and OpenSpec session pattern.

The generated config points Opencode at the MCP servers over the local network (streamable HTTP, no stdio):

| Server           | URL                        | Implementation                                  |
|------------------|----------------------------|-------------------------------------------------|
| `fetch`          | `http://MCP_HOST:8083/mcp` | `mcp-server-fetch` bridged by `mcp-proxy`       |
| `searxng-search` | `http://MCP_HOST:8082/mcp` | Custom Node MCP server querying SearXNG         |
| `browser`        | `http://MCP_HOST:8084/mcp` | Playwright MCP server (Chromium)                |

`MCP_HOST` in `.env` defaults to `localhost`; set it to this machine's LAN IP
(e.g. `192.168.0.101`) and re-run `make generate_opencode_config` to let other
computers on the network use the same stack. The fetch proxy only accepts
requests whose `Host` header matches `localhost` or `MCP_HOST` (other hosts get
HTTP 421).

> **Security note:** the MCP endpoints (ports 8082–8084) and the llama.cpp API
> (port 8001) have **no authentication**. Anyone who can reach the machine on
> the LAN can run browser automation and fetch arbitrary URLs. Only expose this
> stack on trusted networks, or restrict access with a firewall
> (e.g. `sudo ufw allow from 192.168.0.0/24 to any port 8082:8084`).

### MCP server variables
| Variable           | Default     | Description                                                 |
|--------------------|-------------|-------------------------------------------------------------|
| `MCP_HOST`         | `localhost` | Host clients use to reach the stack (LAN IP for remote use) |
| `MCP_FETCH_PORT`   | `8083`      | Host port for the fetch MCP proxy                           |
| `MCP_SEARXNG_PORT` | `8082`      | Host port for the SearXNG MCP server                        |
| `MCP_BROWSER_PORT` | `8084`      | Host port for the Playwright MCP server                     |

## Makefile Commands

| Command                         | Description                                                             |
|---------------------------------|-------------------------------------------------------------------------|
| `make up`                       | Build and start (auto-detects GPU/CPU)                                  |
| `make down`                     | Stop and remove the container                                           |
| `make validate`                 | Check if the server is healthy                                          |
| `make install_opencode`         | Install Opencode CLI                                                    |
| `make check_gpu`                | Verify GPU and NVIDIA runtime setup                                     |
| `make check_docker`             | Verify Docker and Docker Compose                                        |
| `make smoke_test`               | Run a sample chat completion request                                    |
| `make context_recall`           | Run a long-context recall check (`ARGS="--tokens 96000"`)               |
| `make generate_opencode_config` | Generate `opencode.json` from `.env`                                    |
| `make copy_env`                 | Copy `templates/.env.template` to `.env`                                |
| `make download_qwen`            | Download the default Qwen4 shards (or single-file model) to `./models/` |
| `make install_huggingface_cli`  | Install Hugging Face CLI                                                |
| `make build-mcp-browser`        | Build the MCP browser server image                                      |
| `make build-searxng-mcp`        | Build the MCP SearXNG server image                                      |
| `make build-mcp-fetch`          | Build the MCP fetch proxy image                                         |
| `make build-mcp`                | Build all MCP server images                                             |
| `make mcp_validate`             | Check that all MCP endpoints respond on localhost                       |

## Docker Compose Services

The project runs five services via Docker Compose:

- **llama**: The llama.cpp LLM server (main inference)
- **searxng**: Self-hosted SearXNG web search engine (`http://localhost:8081`)
- **searxng-mcp**: SearXNG MCP server, streamable HTTP on port `8082`
- **mcp-fetch**: `mcp-server-fetch` bridged to streamable HTTP by `mcp-proxy`, port `8083`
- **mcp-browser**: Playwright MCP server (Chromium), streamable HTTP on port `8084`

The `llama` service builds from a pinned llama.cpp base image:
`server-cuda-b12973` on NVIDIA hosts and `server-b12973` on CPU-only hosts.
Override them with `make LLAMA_IMAGE_GPU=... up` or
`make LLAMA_IMAGE_CPU=... up` if you need a different build.

Both services include persistent data volumes. The SearXNG container mounts
`templates/searxng/settings.yml`, which enables the JSON API required by the
`searxng-search` MCP server and disables the rate limiter for local use. Set a
non-empty `SEARXNG_SECRET` in `.env` (`make copy_env` and `make up` generate one
automatically when it is empty).

## Troubleshooting

### GPU Not Detected
If GPU acceleration isn't working:

1. Verify NVIDIA drivers are installed:
   ```bash
   nvidia-smi
   ```

2. Check NVIDIA Container Toolkit installation:
   ```bash
   make check_gpu
   ```

3. Restart Docker after installing the toolkit:
   ```bash
   sudo systemctl restart docker
   ```

4. The `make up` command auto-detects GPU availability; if neither `nvidia-smi` nor the NVIDIA Docker runtime is found, it falls back to CPU mode.

### Port Already in Use
If the external port is already in use, modify `PORT_EXTERNAL` in `.env`:

```bash
PORT_EXTERNAL=8002
```

### MCP Endpoint Not Responding
If Opencode on another computer cannot reach the MCP servers:

1. Check the containers are running: `docker ps` (expect `searxng-mcp`, `mcp-fetch`, `mcp-browser`)
2. Run `make mcp_validate` on the server to test all endpoints locally
3. Make sure `MCP_HOST` in `.env` is the server's LAN IP (not `localhost`) and re-run `make generate_opencode_config`
4. Allow the ports through the firewall: `sudo ufw allow from 192.168.0.0/24 to any port 8082:8084`
5. If the fetch endpoint returns HTTP 421, the request `Host` header is not whitelisted — fix `MCP_HOST` and restart with `docker compose up -d mcp-fetch`

### Repeated compaction / context overflow
If a session compacts repeatedly or requests exceed the context:

1. Confirm `CTX_SIZE` and `FIT_CTX` match and that the llama container was recreated after changing them.
2. Confirm `opencode.json` has `compaction.reserved` set; `auto: true` alone is not enough.
3. Keep `COMPACTION_PRUNE=true` and lower `COMPACTION_PRESERVE_RECENT_TOKENS` if the window still fills.
4. Cap tool output with `TOOL_OUTPUT_MAX_LINES` and `TOOL_OUTPUT_MAX_BYTES`.
5. Use one OpenSpec change per session/worktree. Start apply, verify, and archive in fresh sessions.
6. Run `make context_recall ARGS="--tokens 96000"` to check long-context recall.

### Out of Memory
If you encounter OOM errors:
- Use a smaller model
- Reduce `THREADS`, `CTX_SIZE`, or `UBATCH_SIZE`
- Set `FORCE_CPU=on` to disable GPU offloading
- Keep `CACHE_TYPE_K`/`CACHE_TYPE_V` at `q4_0` for long contexts; `q8_0` and
  `f16` use more VRAM
- Increase CPU expert offload with `LLAMA_EXTRA_ARGS="--n-cpu-moe N"` (see
  [docs/tuning_experiments.md](docs/tuning_experiments.md))
- For Qwen4: keep `TENSOR_OVERRIDE` empty (it disables `--fit`), raise
  `FIT_TARGET` (e.g. `2048`), or temporarily set `SPEC_TYPE=` to drop MTP

## Data Persistence
Model data is stored in `./models/` (bind-mounted), KV cache is stored in the `llama_cache` Docker volume, and SearXNG data in the `searxng_data` volume — all persist across container restarts.

## License

This project is licensed under the [MIT License](LICENSE).

Copyright (c) 2026 Retro Crest Mateusz Choiński

Note: Any tools, models, or third-party software used in this project are subject to their own respective licenses.
