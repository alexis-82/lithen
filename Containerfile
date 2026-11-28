# Ambiente di build: Ubuntu 22.04 è la base usata dall'infrastruttura di Chromium.
FROM docker.io/library/ubuntu:22.04

ARG NODE_VERSION=26.13.1
ARG PNPM_VERSION=11.29.0

ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      build-essential ca-certificates curl file gnupg lsb-release locales \
      python3 python3-distutils python3-setuptools python-is-python3 rpm \
      software-properties-common time xz-utils \
 && add-apt-repository -y ppa:git-core/ppa \
 && apt-get update \
 && apt-get install -y --no-install-recommends git \
 && rm -rf /var/lib/apt/lists/*

# brave-core v1.100.60 richiede Node >=26.13.1 <27 e pnpm >=11.28.11.
RUN cd /tmp \
 && curl -fsSLO "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz" \
 && curl -fsSLO "https://nodejs.org/dist/v${NODE_VERSION}/SHASUMS256.txt" \
 && grep " node-v${NODE_VERSION}-linux-x64.tar.xz\$" SHASUMS256.txt | sha256sum -c - \
 && tar -xJf "node-v${NODE_VERSION}-linux-x64.tar.xz" -C /usr/local --strip-components=1 --no-same-owner \
 && rm -f "node-v${NODE_VERSION}-linux-x64.tar.xz" SHASUMS256.txt \
 && npm install -g "pnpm@${PNPM_VERSION}"
