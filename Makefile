# Pinned llama.cpp base images (override with `make LLAMA_IMAGE_GPU=... up`)
LLAMA_IMAGE_CPU ?= ghcr.io/ggml-org/llama.cpp:server-b12973
LLAMA_IMAGE_GPU ?= ghcr.io/ggml-org/llama.cpp:server-cuda-b12973

.PHONY: up down validate mcp_validate check_docker check_gpu smoke_test \
	build-mcp-browser build-searxng-mcp build-mcp-fetch build-mcp \
	generate_opencode_config copy_env install_opencode install_huggingface_cli \
	download_qwen context_recall

# ---------------------------- Docker management ----------------------------
up:
	@LLAMA_IMAGE_CPU="$(LLAMA_IMAGE_CPU)" LLAMA_IMAGE_GPU="$(LLAMA_IMAGE_GPU)" bash scripts/up.sh

down:
	docker compose down

# ---------------------------- Deployment validation ----------------------------
validate:
	@bash scripts/validate.sh

mcp_validate:
	@bash scripts/mcp_validate.sh

# ---------------------------- Hardware validation ----------------------------
check_docker:
	@bash scripts/check_docker.sh

check_gpu:
	@bash scripts/check_gpu.sh

smoke_test:
	@bash scripts/smoke_test.sh

context_recall:
	@python3 scripts/context_recall_test.py $(ARGS)

# ---------------------------- MCP server images ----------------------------
build-mcp-browser:
	docker build -t lechatonfat-mcp-browser mcps/browser

build-searxng-mcp:
	docker build --network=host -t lechatonfat-searxng-mcp mcps/searxng

build-mcp-fetch:
	docker build -t lechatonfat-mcp-fetch mcps/fetch

build-mcp: build-mcp-browser build-searxng-mcp build-mcp-fetch

# ---------------------------- Config generation ----------------------------
generate_opencode_config:
	@bash scripts/generate_opencode_config.sh

copy_env:
	@bash scripts/copy_env.sh

# ---------------------------- Installing third-party tools ----------------------------
install_opencode:
	curl -fsSL https://opencode.ai/install | bash

install_huggingface_cli:
	curl -LsSf https://hf.co/cli/install.sh | bash

# ---------------------------- Default model download ---------------------------------
download_qwen:
	@bash scripts/download_qwen.sh
