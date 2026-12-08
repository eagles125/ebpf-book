FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
       ca-certificates \
       clang \
       curl \
       gcc \
       git \
       golang-go \
       iperf3 \
       iproute2 \
       libbpf-dev \
       libbpf1 \
       libcap2-bin \
       libelf-dev \
       libelf1 \
       llvm \
       make \
       pkg-config \
       tcpdump \
       zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work/ai/ebpf-book

# bpftool 必须由宿主机按 uname -r 提供并只读挂载；容器镜像不伪造内核工具版本。
