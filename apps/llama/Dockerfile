# Unsloth's prebuilt llama.cpp for RDNA4 (gfx1200/gfx1201). It bundles its own
# ROCm runtime, so the final image needs nothing beyond a glibc base.
FROM ubuntu:24.04 AS fetch
ARG LLAMA_RELEASE=b12966-mix-e49c75f
ARG LLAMA_SHA256=86f373d7a6dc199fdda8e39fe8e41202f12b339454331ba9e2e3339ee13df721
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl \
 && curl -fsSL -o /tmp/llama.tar.gz \
      "https://github.com/unslothai/llama.cpp/releases/download/${LLAMA_RELEASE}/app-${LLAMA_RELEASE}-linux-x64-rocm-gfx120X.tar.gz" \
 && echo "${LLAMA_SHA256}  /tmp/llama.tar.gz" | sha256sum -c - \
 && mkdir /tmp/x && tar -xzf /tmp/llama.tar.gz -C /tmp/x \
 && mv "$(dirname "$(find /tmp/x -type f -name llama-server | head -n1)")" /opt/llama

FROM ubuntu:24.04
COPY --from=fetch /opt/llama /opt/llama
ENTRYPOINT ["/opt/llama/llama-server"]
