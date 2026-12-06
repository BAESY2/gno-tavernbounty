FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates git && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL https://github.com/gnolang/gno/releases/download/v1.8.1/gno_linux_amd64 -o /usr/local/bin/gno && \
    curl -fsSL https://github.com/gnolang/gno/releases/download/v1.8.1/gnokey_linux_amd64 -o /usr/local/bin/gnokey && \
    chmod +x /usr/local/bin/gno /usr/local/bin/gnokey
RUN git clone --depth 1 --branch v1.8.1 --filter=blob:none --sparse https://github.com/gnolang/gno.git /gno && \
    git -C /gno sparse-checkout set gnovm/stdlibs gnovm/tests/stdlibs examples
ENV GNOROOT=/gno
WORKDIR /realm
