# Pins the toolchain this project's baselines and gates were generated with
# (see VERSIONS.md), for local reproducibility off the development machine.
#
# gcc-15, clang-21, and python3.13 are not Ubuntu 24.04's default packages
# (24.04 ships gcc-13/gcc-14, clang-18, python3.12), so they are pulled from
# the ubuntu-toolchain-r PPA, apt.llvm.org, and the deadsnakes PPA
# respectively (the standard, widely-used mechanisms for installing a
# specific upstream version on a stable Ubuntu base). This pins the *major*
# version (15 / 21 / 3.13); VERSIONS.md's exact micro-version strings
# (15.2.0-16ubuntu1, 1:21.1.8-6ubuntu1) were recorded on a point-in-time
# snapshot of a newer Ubuntu release and are not reproducible from a stable
# public base image — if that distinction matters, build on that exact
# release's base image instead and drop the PPA/LLVM-repo steps below.
#
# Build:  docker build -t lean-c-semantics .
# Run:    docker run --rm -it lean-c-semantics bash
#         (inside: lake build && lake test && bash scripts/translation_validate.sh)

FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
ENV PATH="/root/.elan/bin:${PATH}"

RUN apt-get update && apt-get install -y --no-install-recommends \
      software-properties-common gnupg wget curl ca-certificates git \
    && add-apt-repository -y ppa:deadsnakes/ppa \
    && add-apt-repository -y ppa:ubuntu-toolchain-r/test \
    && apt-get update && apt-get install -y --no-install-recommends \
      python3.13 python3.13-venv python3-pip gcc-15 g++-15 \
    && update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-15 100 \
    && update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-15 100 \
    && wget -O /tmp/llvm.sh https://apt.llvm.org/llvm.sh \
    && chmod +x /tmp/llvm.sh && /tmp/llvm.sh 21 \
    && update-alternatives --install /usr/bin/clang clang /usr/bin/clang-21 100 \
    && update-alternatives --install /usr/bin/clang++ clang++ /usr/bin/clang++-21 100 \
    && rm -rf /var/lib/apt/lists/* /tmp/llvm.sh

# elan + the exact Lean toolchain pinned in lean-toolchain (leanprover/lean4:v4.33.1)
RUN curl -sSf https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh \
      | sh -s -- -y --default-toolchain none

WORKDIR /repo
COPY . .
RUN elan toolchain install "$(cat lean-toolchain | sed 's#.*:##')" \
    && elan default "$(cat lean-toolchain | sed 's#.*:##')"

RUN python3.13 -m pip install --break-system-packages -r requirements.txt

RUN lake build

CMD ["bash"]
