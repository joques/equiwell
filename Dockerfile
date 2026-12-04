# ==============================================================================
# EquiWell Enterprise Backend - Multi-Stage Production Dockerfile
# Target: Linux x86_64 (Debian Bookworm Slim + PostgreSQL libpq5)
# ==============================================================================

# Stage 1: Native Zig 0.17 Builder
FROM debian:bookworm-slim AS builder

RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    xz-utils \
    ca-certificates \
    libpq-dev \
    && rm -rf /var/lib/apt/lists/*

# Install Zig 0.17.0
RUN curl -L https://ziglang.org/download/0.17.0/zig-x86_64-linux-0.17.0.tar.xz | tar -xJ -C /opt && \
    ln -s /opt/zig-x86_64-linux-0.17.0/zig /usr/local/bin/zig

WORKDIR /build
COPY . .

# Compile release-safe binary for Linux
RUN zig build -Doptimize=ReleaseSafe

# Stage 2: Minimal Hardened Production Runtime
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    libpq5 \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -r -s /bin/false equiwell

WORKDIR /app
COPY --from=builder /build/zig-out/bin/Equiwell_02 /app/Equiwell_02
COPY database/schema.sql /app/database/schema.sql

USER equiwell

ENV HOST="0.0.0.0"
ENV PORT="8080"
ENV ENVIRONMENT="production"

EXPOSE 8080

ENTRYPOINT ["/app/Equiwell_02"]
