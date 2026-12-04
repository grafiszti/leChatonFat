# LLM Server Container
# Pinned so the llama.cpp flags used by run.sh stay compatible across rebuilds.
# Override with --build-arg LLAMA_IMAGE=... (make up selects CPU/GPU automatically).
ARG LLAMA_IMAGE=ghcr.io/ggml-org/llama.cpp:server-cuda-b12973
FROM ${LLAMA_IMAGE}

# Copy and setup run.sh for validation and startup
COPY run.sh /app/run.sh
RUN chmod +x /app/run.sh

COPY templates/qwen_chat_template.jinja /app/qwen_chat_template.jinja

# Set working directory so run.sh's model path validation works correctly
WORKDIR /app

# Expose the server port
EXPOSE 8080

# Validate model and start the server on boot
ENTRYPOINT ["/app/run.sh"]
