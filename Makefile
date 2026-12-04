# Pinned llama.cpp base images (override with `make LLAMA_IMAGE_GPU=... up`)
LLAMA_IMAGE_CPU ?= ghcr.io/ggml-org/llama.cpp:server-b12973
LLAMA_IMAGE_GPU ?= ghcr.io/ggml-org/llama.cpp:server-cuda-b12973

# ---------------------------- Docker management ----------------------------
up:
	@if [ ! -f .env ]; then \
		echo "Error: .env not found. Run 'make copy_env' first." >&2; \
		exit 1; \
	fi
	@if ! grep -qE '^SEARXNG_SECRET=.+' .env; then \
		SECRET=$$(openssl rand -hex 32 2>/dev/null || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n'); \
		if grep -qE '^SEARXNG_SECRET=' .env; then \
			sed -i.bak "s|^SEARXNG_SECRET=.*|SEARXNG_SECRET=$$SECRET|" .env && rm -f .env.bak; \
		else \
			printf '\nSEARXNG_SECRET=%s\n' "$$SECRET" >> .env; \
		fi; \
		echo "Generated SEARXNG_SECRET in .env"; \
	fi
	@MODEL=$$(grep '^MODEL_NAME=' .env | head -1 | cut -d'=' -f2 | sed 's/^["'\''"]//;s/["'\''"]$$//'); \
	if [ ! -f "models/$$MODEL.gguf" ]; then \
		echo "Warning: models/$$MODEL.gguf not found — run 'make download_qwen' before starting." >&2; \
	fi
	@docker image inspect lechatonfat-mcp-browser > /dev/null 2>&1 || { \
		echo "MCP browser image not found — building..."; \
		docker build -t lechatonfat-mcp-browser mcps/browser; \
	}
	@docker image inspect lechatonfat-searxng-mcp > /dev/null 2>&1 || { \
		echo "MCP SearXNG image not found — building..."; \
		docker build --network=host -t lechatonfat-searxng-mcp mcps/searxng; \
	}
	@FORCE_CPU=$$(grep '^FORCE_CPU=' .env | head -1 | cut -d'=' -f2); \
	if [ "$$FORCE_CPU" = "on" ] || ! (command -v nvidia-smi > /dev/null 2>&1 && docker info 2>/dev/null | grep -q "nvidia"); then \
		echo "CPU runtime"; \
		LLAMA_IMAGE=$(LLAMA_IMAGE_CPU) docker compose -f docker-compose.yml build; \
		LLAMA_IMAGE=$(LLAMA_IMAGE_CPU) docker compose -f docker-compose.yml up -d; \
	else \
		echo "GPU detected - using NVIDIA runtime"; \
		LLAMA_IMAGE=$(LLAMA_IMAGE_GPU) docker compose -f docker-compose.yml -f docker-compose.override.yml build; \
		LLAMA_IMAGE=$(LLAMA_IMAGE_GPU) docker compose -f docker-compose.yml -f docker-compose.override.yml up -d; \
	fi

down:
	docker compose down

# ---------------------------- Deployment validation ----------------------------
validate:
	@if [ ! -f .env ]; then echo "Error: .env file not found" >&2; exit 1; fi
	@PORT=$$(grep '^PORT_EXTERNAL=' .env | head -1 | cut -d'=' -f2 | sed 's/^["'\''"]//;s/["'\''"]$$//'); \
	curl "http://localhost:$${PORT:-8001}/health"

# ---------------------------- Hardware validation ----------------------------
check_docker:
	@if command -v docker > /dev/null 2>&1; then \
		echo "✓ Docker is installed"; \
	else \
		echo "✗ Docker is NOT installed"; \
	fi
	@if docker compose version > /dev/null 2>&1; then \
		echo "✓ Docker Compose is installed"; \
	else \
		echo "✗ Docker Compose is NOT installed"; \
	fi

check_gpu:
	@echo "Checking GPU setup..."
	@if command -v nvidia-smi > /dev/null 2>&1; then \
		echo "✓ NVIDIA driver is installed"; \
		nvidia-smi --query-gpu=name,driver_version --format=csv,noheader | head -1; \
	else \
		echo "✗ NVIDIA driver not found"; \
	fi
	@if docker info 2>/dev/null | grep -q "nvidia"; then \
		echo "✓ NVIDIA runtime is configured in Docker"; \
	else \
		echo "✗ NVIDIA runtime not configured in Docker"; \
		echo ""; \
		echo "To install NVIDIA Container Toolkit:"; \
		echo "  Visit: https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/install-guide.html"; \
		echo "  Or run: curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg"; \
		echo "         curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list"; \
		echo "         sudo apt-get update && sudo apt-get install -y nvidia-container-toolkit"; \
		echo "         sudo nvidia-ctk runtime configure --runtime=docker && sudo systemctl restart docker"; \
	fi

smoke_test:
	@if [ ! -f .env ]; then echo "Error: .env file not found" >&2; exit 1; fi
	@MODEL=$$(grep '^MODEL_NAME_ALIAS=' .env | head -1 | cut -d'=' -f2 | sed 's/^["'\''"]//;s/["'\''"]$$//'); \
	if [ -z "$$MODEL" ]; then \
		MODEL=$$(grep '^MODEL_NAME=' .env | head -1 | cut -d'=' -f2 | sed 's/^["'\''"]//;s/["'\''"]$$//'); \
	fi; \
	PORT=$$(grep '^PORT_EXTERNAL=' .env | head -1 | cut -d'=' -f2 | sed 's/^["'\''"]//;s/["'\''"]$$//'); \
	PORT=$${PORT:-8001}; \
	echo "Using model: $$MODEL on port $$PORT"; \
	curl -s "http://localhost:$$PORT/v1/chat/completions" \
	-H "Content-Type: application/json" \
	-d '{"model":"'"$$MODEL"'", "messages":[{"role":"user","content":"Write hello world in Python"}]}'

# ---------------------------- MCP server images ----------------------------
build-mcp-browser:
	docker build -t lechatonfat-mcp-browser mcps/browser

build-searxng-mcp:
	docker build --network=host -t lechatonfat-searxng-mcp mcps/searxng

build-mcp: build-mcp-browser build-searxng-mcp

# ---------------------------- Config generation ----------------------------
generate_opencode_config:
	bash generate_opencode_config.sh

copy_env:
	@if [ -f .env ]; then \
		echo ".env already exists — leaving it untouched."; \
	else \
		cp templates/.env.template .env; \
		SECRET=$$(openssl rand -hex 32 2>/dev/null || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n'); \
		sed -i.bak "s|^SEARXNG_SECRET=.*|SEARXNG_SECRET=$$SECRET|" .env; \
		rm -f .env.bak; \
		echo "Created .env with a generated SEARXNG_SECRET."; \
	fi

# ---------------------------- Installing third-party tools ----------------------------
install_opencode:
	curl -fsSL https://opencode.ai/install | bash

install_huggingface_cli:
	curl -LsSf https://hf.co/cli/install.sh | bash

# ---------------------------- Default model download ---------------------------------
download_qwen:
	@if [ ! -f .env ]; then echo "Error: .env not found. Run 'make copy_env' first." >&2; exit 1; fi
	@MODEL=$$(grep '^MODEL_NAME=' .env | head -1 | cut -d'=' -f2 | sed 's/^["'\''"]//;s/["'\''"]$$//'); \
	REPO=$$(grep '^HF_REPO=' .env | head -1 | cut -d'=' -f2 | sed 's/^["'\''"]//;s/["'\''"]$$//'); \
	SUBDIR=$$(grep '^HF_SUBDIR=' .env | head -1 | cut -d'=' -f2 | sed 's/^["'\''"]//;s/["'\''"]$$//'); \
	if [ -z "$$MODEL" ] || [ -z "$$REPO" ]; then \
		echo "Error: MODEL_NAME and HF_REPO must be set in .env" >&2; exit 1; \
	fi; \
	echo "Downloading $$MODEL from $$REPO..."; \
	mkdir -p models; \
	COUNT=$$(echo "$$MODEL" | sed -n 's/.*-[0-9]\{5\}-of-\([0-9]\{5\}\)$$/\1/p'); \
	if [ -n "$$COUNT" ]; then \
		COUNT_NUM=$$(echo "$$COUNT" | sed 's/^0*//'); \
		[ -n "$$COUNT_NUM" ] || COUNT_NUM=0; \
		PREFIX=$$(echo "$$MODEL" | sed 's/-[0-9]\{5\}-of-[0-9]\{5\}$$//'); \
		FIRST=$$(printf '%s-00001-of-%s.gguf' "$$PREFIX" "$$COUNT"); \
		PRESENT=$$(ls models/$${PREFIX}-*-of-$${COUNT}.gguf 2>/dev/null | wc -l); \
		if [ -f "models/$$FIRST" ] && [ "$$PRESENT" -eq "$$COUNT_NUM" ]; then \
			echo "Model already exists at models/$$FIRST (all $$COUNT_NUM shards present)"; \
		else \
			for i in $$(seq 1 "$$COUNT_NUM"); do \
				SHARD=$$(printf '%s-%05d-of-%05d.gguf' "$$PREFIX" "$$i" "$$COUNT_NUM"); \
				REMOTE="hf://$$REPO"; \
				if [ -n "$$SUBDIR" ]; then REMOTE="$$REMOTE/$$SUBDIR"; fi; \
				echo "  fetching $$SHARD"; \
				hf download "$$REMOTE/$$SHARD" -o models; \
			done; \
			echo "Download complete: models/$$FIRST (and remaining shards)"; \
		fi; \
	else \
		if [ -f "models/$$MODEL.gguf" ]; then \
			echo "Model already exists at models/$$MODEL.gguf"; \
		else \
			REMOTE="hf://$$REPO"; \
			if [ -n "$$SUBDIR" ]; then REMOTE="$$REMOTE/$$SUBDIR"; fi; \
			hf download "$$REMOTE/$$MODEL.gguf" -o models; \
			echo "Download complete: models/$$MODEL.gguf"; \
		fi; \
	fi
