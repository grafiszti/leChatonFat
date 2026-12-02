# LeChatonFat - LLM Development Environment

![img](img.png)

A Docker-based setup for running llama.cpp server with GPU acceleration, SearXNG web search, and MCP tool servers — optimized for use as a local LLM provider for the Opencode coding assistant.

## Features
- **GPU Acceleration**: Multi-GPU layer splitting with automatic or manual tensor split
- **Docker Compose**: Easy setup and management with auto-detection (GPU/CPU)
- **Memory-fit Offload**: `--fit` auto-adjusts offload, split, and context to available VRAM
- **Configurable Inference**: Sampling parameters, penalties, reasoning mode, and more via `.env`
- **Jinja Chat Template**: Bundled chat template for improved model formatting
- **Auto-generated Config**: Generate `opencode.json` from `.env` via script
- **SearXNG Integration**: Self-hosted privacy-focused web search service
- **MCP Servers**: Browser automation and SearXNG MCP tools for Opencode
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

| Variable           | Default                           | Description                                     |
|--------------------|-----------------------------------|-------------------------------------------------|
| `MODEL_NAME`       | `Qwen3.6-35B-A3B-UD-Q4_K_XL`      | GGUF model filename (without `.gguf` extension) |
| `MODEL_NAME_ALIAS` | `qwen3.6-35b`                     | Alias exposed by the server and used in opencode.json |
| `HF_REPO`          | `unsloth/Qwen3.6-35B-A3B-UD-GGUF` | Hugging Face repository for model download      |
| `CTX_SIZE`         | `98304`                           | Context window size in tokens                   |
| `FLASH_ATTN`       | `on`                              | Enable flash attention                          |
| `THREADS`          | `5`                               | CPU threads for inference                       |
| `BATCH_SIZE`       | `256`                             | Prompt processing batch size                    |
| `CACHE_TYPE_K`     | `q4_0`                            | KV cache type for K tensor                      |
| `CACHE_TYPE_V`     | `q4_0`                            | KV cache type for V tensor                      |
| `NO_MMAP`          | `false`                           | Disable memory-mapped loading (`--load-mode none`) |
| `PARALLEL`         | `1`                               | Context parallelism                             |
| `CACHE_RAM`        | `4096`                            | KV cache memory budget in MiB                   |

### GPU Offload
| Variable       | Default   | Description                                                        |
|----------------|-----------|--------------------------------------------------------------------|
| `GPU_LAYERS`   | `auto`    | Layers to offload: `auto` (fit decides), `all`, or a number        |
| `SPLIT_MODE`   | `layer`   | How to split across GPUs: `layer`, `row`, `tensor`, `none`         |
| `TENSOR_SPLIT` | *(empty)* | Manual per-GPU proportions, e.g. `42,58`; empty = automatic by available device memory |
| `MAIN_GPU`     | *(empty)* | GPU index for `none`/`row` modes (empty = default `0`)             |

### Memory Fit
| Variable      | Default | Description                                                    |
|---------------|---------|----------------------------------------------------------------|
| `FIT`         | `on`    | Auto-adjust unset offload/context args to fit device memory    |
| `FIT_TARGET`  | `256`   | Target free-memory margin per device in MiB                    |
| `FIT_CTX`     | `98304` | Minimum context size the fit pass may choose                   |
| `UBATCH_SIZE` | `256`   | Physical batch size for prompt processing                      |
| `POLL_BATCH`  | `0`     | Poll batch size                                                |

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
| Variable           | Default | Description                   |
|--------------------|---------|-------------------------------|
| `TEMP`             | `0.6`   | Sampling temperature          |
| `TOP_P`            | `0.95`  | Top-p nucleus sampling        |
| `TOP_K`            | `20`    | Top-k sampling                |
| `MIN_P`            | `0.0`   | Minimum probability threshold |
| `PRESENCE_PENALTY` | `0.0`   | Presence penalty              |
| `REPEAT_PENALTY`   | `1.0`   | Repetition penalty            |

### Features
| Variable        | Default                         | Description                                                          |
|-----------------|---------------------------------|----------------------------------------------------------------------|
| `REASONING`     | `on`                            | Enable reasoning mode (`--reasoning on`)                             |
| `CHAT_TEMPLATE` | `/app/qwen_chat_template.jinja` | Path to Jinja chat template file (empty = model's built-in template) |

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

Run `make generate_opencode_config` to generate `opencode.json` from `templates/opencode.json.template` using values from `.env`. This updates the provider URL, model name, model alias, and MCP configurations automatically.

The generated config includes MCP tool integration:
- **fetch**: Web fetching via the `mcp/fetch` Docker image
- **searxng-search**: Self-hosted web search via SearXNG
- **browser**: Browser automation via a custom MCP server

## Makefile Commands

| Command                         | Description                                    |
|---------------------------------|------------------------------------------------|
| `make up`                       | Build and start (auto-detects GPU/CPU)         |
| `make down`                     | Stop and remove the container                  |
| `make validate`                 | Check if the server is healthy                 |
| `make install_opencode`         | Install Opencode CLI                           |
| `make check_gpu`                | Verify GPU and NVIDIA runtime setup            |
| `make check_docker`             | Verify Docker and Docker Compose               |
| `make smoke_test`               | Run a sample chat completion request           |
| `make generate_opencode_config` | Generate `opencode.json` from `.env`           |
| `make copy_env`                 | Copy `templates/.env.template` to `.env`       |
| `make download_qwen`            | Download the default Qwen model to `./models/` |
| `make install_huggingface_cli`  | Install Hugging Face CLI                       |
| `make build-mcp-browser`        | Build the MCP browser server image             |
| `make build-searxng-mcp`        | Build the MCP SearXNG server image             |
| `make build-mcp`                | Build all MCP server images                    |

## Docker Compose Services

The project runs two services via Docker Compose:

- **llama**: The llama.cpp LLM server (main inference)
- **searxng**: Self-hosted SearXNG web search engine (`http://localhost:8081`)

The `llama` service builds from a pinned llama.cpp base image:
`server-cuda-b12921` on NVIDIA hosts and `server-b12921` on CPU-only hosts.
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

### Out of Memory
If you encounter OOM errors:
- Use a smaller model
- Reduce `THREADS` or `CTX_SIZE`
- Set `FORCE_CPU=on` to disable GPU offloading
- Reduce `CACHE_RAM` or use a higher cache type (`q4_0` → `f16`)

## Data Persistence
Model data is stored in `./models/` (bind-mounted), KV cache is stored in the `llama_cache` Docker volume, and SearXNG data in the `searxng_data` volume — all persist across container restarts.

## License

This project is licensed under the [MIT License](LICENSE).

Copyright (c) 2026 Retro Crest Mateusz Choiński

Note: Any tools, models, or third-party software used in this project are subject to their own respective licenses.
