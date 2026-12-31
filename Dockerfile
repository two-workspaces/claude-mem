# claude-mem server for Railway: upstream's docker/claude-mem/Dockerfile, built
# from a pinned release tag, minus the Claude Code CLI (the server's claude
# provider calls the Messages API directly) and with a first-boot key setup.
# upgrade: github thedotmack/claude-mem
ARG CLAUDE_MEM_VERSION=v15.18.3

# upgrade: skip
FROM node:20-bookworm
ARG CLAUDE_MEM_VERSION

RUN apt-get update \
 && apt-get install -y --no-install-recommends git curl ca-certificates unzip \
 && rm -rf /var/lib/apt/lists/*

# The server runs on Bun. Upstream's image for this release has 1.3.12, but every Bun before
# 1.4.4 has a memory corruption in its Brotli decoder (CVE-2026-111497), and the server
# decompresses a request body before it checks the API key. Upstream moved to 1.4.4 in v18.
# Node only installs the packages below; it doesn't serve requests.
ARG BUN_VERSION=1.4.4
ENV BUN_INSTALL=/usr/local/bun PATH=/usr/local/bun/bin:$PATH
RUN curl -fsSL https://bun.sh/install | bash -s "bun-v${BUN_VERSION}" && chmod -R a+rX /usr/local/bun \
 && bun -e 'const [a, b, c] = Bun.version.split(".").map(Number); \
      if (a * 1e6 + b * 1e3 + c < 1004004) throw new Error("Bun " + Bun.version + " is older than 1.4.4")'

RUN git clone --depth 1 --branch "${CLAUDE_MEM_VERSION}" https://github.com/thedotmack/claude-mem /tmp/src \
 && mv /tmp/src/plugin /opt/claude-mem && rm -rf /tmp/src \
 && chown -R node:node /opt/claude-mem

USER node
# Same as upstream: skip onnxruntime's CUDA provider, bake the default embedding model.
# The SQL grammar is held at the version in upstream's bun.lock: npm ignores that lockfile, and
# 0.3.12+ builds itself with a tree-sitter CLI that needs glibc 2.39 (bookworm has 2.36).
RUN cd /opt/claude-mem \
 && npm pkg set 'dependencies.@derekstride/tree-sitter-sql=0.3.11' \
 && ONNXRUNTIME_NODE_INSTALL_CUDA=skip npm install --omit=dev --legacy-peer-deps \
 && npm cache clean --force \
 && node -e "import('@huggingface/transformers').then(t => t.pipeline('feature-extraction', 'Xenova/all-MiniLM-L6-v2', { dtype: 'fp32' }))"

USER root
RUN mkdir -p /home/node/.claude-mem /data/claude-mem && chown -R node:node /home/node/.claude-mem /data/claude-mem
COPY --chown=node:node railway-setup.mjs /opt/railway-setup.mjs
COPY --chmod=755 railway-entrypoint.sh /usr/local/bin/railway-entrypoint

USER node
WORKDIR /home/node
ENV CLAUDE_MEM_DOCKER=1 \
    CLAUDE_MEM_RUNTIME=server-beta \
    CLAUDE_MEM_QUEUE_ENGINE=bullmq \
    CLAUDE_MEM_REDIS_MODE=docker \
    CLAUDE_MEM_AUTH_MODE=api-key \
    CLAUDE_MEM_CHROMA_ENABLED=false \
    CLAUDE_MEM_AUTO_UPDATE=false \
    CLAUDE_MEM_HOST=0.0.0.0 \
    CLAUDE_MEM_SERVER_HOST=0.0.0.0 \
    CLAUDE_MEM_WORKER_HOST=0.0.0.0 \
    CLAUDE_MEM_DATA_DIR=/data/claude-mem

ENTRYPOINT ["/usr/local/bin/railway-entrypoint"]
