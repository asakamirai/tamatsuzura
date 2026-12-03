FROM ubuntu:22.04@sha256:b000e69a50ff940390233025e7a337fb8469b509e2334fa4d018ac30f3e18cdb

ARG DEV_UID=1000
ARG DEV_GID=1000
ARG STACK_VERSION=3.11.1
ARG STACK_SHA256_X86_64=1fda71e657cd8d355625cc66b61b352699279dfee2664c014a392163bd19a952
ARG STACK_SHA256_AARCH64=1617ae9976a5cd38ad4daec583b026b589eb45d5482afb045cd4ca8c8d0de6d0
ARG HLINT_VERSION=3.8
ARG HLINT_SHA256_X86_64=882363872064c70801858b4e9fa17468531fc30b91ed5b8d260eb48fc90b3e61
ARG GHC_WASM_FLAVOUR=9.12
ARG GHC_WASM_META_COMMIT=4c5d059d1c5a00240a818704406ff79c003cdab2
ARG GHC_WASM_META_BOOTSTRAP_SHA256=99adcc6980fc4d685319bfd2a218afa74f0624c611ff636ab79ca6b97edcbc97
ARG NODE_VERSION=20.20.2
ARG NODE_SHA256_X64=df770b2a6f130ed8627c9782c988fda9669fa23898329a61a871e32f965e007d
ARG NODE_SHA256_ARM64=73093db209e4e9e09dd7d15a47aeaab1b74833830df03efa5f942a1122c5fa71
ARG PNPM_VERSION=12.21.0
ARG PNPM_SHA256_X64=84c4773bcf4a217f4083cd7b2a91e4cee6103cf42426c1282ef37d308f55a410
ARG PNPM_SHA256_ARM64=6c5913a48c93b3a556b71c3bd9bf12c6bf9fbfbbbd2dcbd1d52a85c539751b9e

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

# Install base dependencies (including prerequisites for Stack, Haskell builds, and ghc-wasm-meta)
RUN apt-get update && apt-get install -y --no-install-recommends \
    autoconf \
    automake \
    build-essential \
    bzip2 \
    ca-certificates \
    curl \
    git \
    gnupg \
    jq \
    libffi-dev \
    libgmp-dev \
    libncurses-dev \
    libsqlite3-dev \
    netbase \
    patch \
    pkg-config \
    python3 \
    unzip \
    xz-utils \
    zlib1g-dev \
    zstd \
    && rm -rf /var/lib/apt/lists/*

# Install Haskell Stack from pinned official release tarball with SHA-256 verification
RUN ARCH="$(uname -m)" \
    && case "${ARCH}" in \
         x86_64)  STACK_ARCH="x86_64";  STACK_SHA256="${STACK_SHA256_X86_64}" ;; \
         aarch64) STACK_ARCH="aarch64"; STACK_SHA256="${STACK_SHA256_AARCH64}" ;; \
         *) echo "Unsupported architecture for Stack: ${ARCH}" >&2; exit 1 ;; \
       esac \
    && STACK_TARBALL="stack-${STACK_VERSION}-linux-${STACK_ARCH}.tar.gz" \
    && curl --proto '=https' --tlsv1.2 -fsSL "https://github.com/commercialhaskell/stack/releases/download/v${STACK_VERSION}/${STACK_TARBALL}" -o "/tmp/${STACK_TARBALL}" \
    && echo "${STACK_SHA256}  /tmp/${STACK_TARBALL}" | sha256sum -c - \
    && tar -xzf "/tmp/${STACK_TARBALL}" -C /tmp \
    && install -m 0755 "/tmp/stack-${STACK_VERSION}-linux-${STACK_ARCH}/stack" /usr/local/bin/stack \
    && rm -rf "/tmp/${STACK_TARBALL}" "/tmp/stack-${STACK_VERSION}-linux-${STACK_ARCH}" \
    && stack --version

# Install HLint with SHA-256 verification on x86_64 (fallback to distro package on other arches)
RUN ARCH="$(uname -m)" \
    && if [ "${ARCH}" = "x86_64" ]; then \
         HLINT_TARBALL="hlint-${HLINT_VERSION}-x86_64-linux.tar.gz" \
         && mkdir -p /opt/hlint \
         && curl --proto '=https' --tlsv1.2 -fsSL "https://github.com/ndmitchell/hlint/releases/download/v${HLINT_VERSION}/${HLINT_TARBALL}" -o "/tmp/${HLINT_TARBALL}" \
         && echo "${HLINT_SHA256_X86_64}  /tmp/${HLINT_TARBALL}" | sha256sum -c - \
         && tar -xzf "/tmp/${HLINT_TARBALL}" --strip-components=1 -C /opt/hlint \
         && rm -f "/tmp/${HLINT_TARBALL}" \
         && printf '#!/bin/sh\nexport hlint_datadir=/opt/hlint/data\nexec /opt/hlint/hlint "$@"\n' > /usr/local/bin/hlint \
         && chmod 0755 /opt/hlint/hlint /usr/local/bin/hlint; \
       else \
         apt-get update && apt-get install -y --no-install-recommends hlint \
         && rm -rf /var/lib/apt/lists/*; \
       fi \
    && hlint --version \
    && printf 'module Main where\nmain :: IO ()\nmain = putStrLn "ok"\n' | hlint -

# Install pinned Node.js LTS tarball and standalone pnpm release binary (both SHA-256 verified)
RUN ARCH="$(uname -m)" \
    && case "${ARCH}" in \
         x86_64)  NODE_ARCH="x64";   NODE_SHA256="${NODE_SHA256_X64}";   PNPM_SHA256="${PNPM_SHA256_X64}" ;; \
         aarch64) NODE_ARCH="arm64"; NODE_SHA256="${NODE_SHA256_ARM64}"; PNPM_SHA256="${PNPM_SHA256_ARM64}" ;; \
         *) echo "Unsupported architecture for Node.js/pnpm: ${ARCH}" >&2; exit 1 ;; \
       esac \
    && NODE_TARBALL="node-v${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz" \
    && curl --proto '=https' --tlsv1.2 -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/${NODE_TARBALL}" -o "/tmp/${NODE_TARBALL}" \
    && echo "${NODE_SHA256}  /tmp/${NODE_TARBALL}" | sha256sum -c - \
    && tar -xJf "/tmp/${NODE_TARBALL}" --strip-components=1 -C /usr/local \
    && rm -f "/tmp/${NODE_TARBALL}" \
    && PNPM_TARBALL="pnpm-linux-${NODE_ARCH}.tar.gz" \
    && mkdir -p /opt/pnpm \
    && curl --proto '=https' --tlsv1.2 -fsSL "https://github.com/pnpm/pnpm/releases/download/v${PNPM_VERSION}/${PNPM_TARBALL}" -o "/tmp/${PNPM_TARBALL}" \
    && echo "${PNPM_SHA256}  /tmp/${PNPM_TARBALL}" | sha256sum -c - \
    && tar -xzf "/tmp/${PNPM_TARBALL}" -C /opt/pnpm \
    && rm -f "/tmp/${PNPM_TARBALL}" \
    && ln -sf /opt/pnpm/pnpm /usr/local/bin/pnpm \
    && node --version \
    && pnpm --version

# Create non-root development user aligned with standard Linux UID/GID (configurable via DEV_UID/DEV_GID)
RUN groupadd --gid "${DEV_GID}" dev \
    && useradd --uid "${DEV_UID}" --gid "${DEV_GID}" --create-home --shell /bin/bash dev \
    && mkdir -p /workspace/src/client/web/node_modules /home/dev/.stack /home/dev/.ghc-wasm/.cabal /home/dev/.pnpm-store \
    && chown -R dev:dev /workspace /home/dev \
    && printf '#!/bin/sh\nset -eu\n. /home/dev/.ghc-wasm/env\nexec "$@"\n' > /usr/local/bin/ghc-wasm-exec \
    && chmod 0755 /usr/local/bin/ghc-wasm-exec

USER dev
ENV HOME=/home/dev
ENV STACK_ROOT=/home/dev/.stack
ENV npm_config_store_dir=/home/dev/.pnpm-store

# Install GHC WebAssembly backend from pinned ghc-wasm-meta commit with bootstrap.sh SHA-256 verification
RUN export FLAVOUR="${GHC_WASM_FLAVOUR}" \
    && curl --proto '=https' --tlsv1.2 -fsSL "https://gitlab.haskell.org/haskell-wasm/ghc-wasm-meta/-/raw/${GHC_WASM_META_COMMIT}/bootstrap.sh" -o /tmp/ghc-wasm-bootstrap.sh \
    && echo "${GHC_WASM_META_BOOTSTRAP_SHA256}  /tmp/ghc-wasm-bootstrap.sh" | sha256sum -c - \
    && sh /tmp/ghc-wasm-bootstrap.sh \
    && rm -f /tmp/ghc-wasm-bootstrap.sh \
    && ghc-wasm-exec wasm32-wasi-ghc --version \
    && ghc-wasm-exec wasm32-wasi-cabal --version \
    && ghc-wasm-exec wasm-opt --version \
    && ghc-wasm-exec wasm32-wasi-cabal update

WORKDIR /workspace

CMD ["/bin/bash"]
