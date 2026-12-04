# Pins the toolchain this project's baselines and gates were generated with
# (see VERSIONS.md), for local reproducibility off the development machine.
#
# Ubuntu 26.04 LTS is the release the baselines were made on: its glibc
# (2.43, the version bench/baseline/oracle-env.json records and the library
# models follow) and its own archive's gcc-15 and clang-21 at the exact
# versions VERSIONS.md records. An older release's glibc answers two scanf
# cases differently (VERSIONS.md). An install step that fails because the
# archive moved past these versions is the signal to revisit this file and
# VERSIONS.md together.
#
# Python: 26.04's archive has 3.14 only, so the pinned 3.13.13 is installed
# by uv, itself pinned, into a virtual environment first on PATH.
#
# Build:  docker build -t lean-c-semantics .
# Run:    docker run --rm -it --cap-add=SYS_PTRACE lean-c-semantics bash
#         (inside: lake build && lake test && bash scripts/translation_validate.sh;
#         SYS_PTRACE for the address sanitizer's leak checker)

FROM ubuntu:26.04

ENV DEBIAN_FRONTEND=noninteractive
ENV PATH="/opt/py/bin:/root/.elan/bin:${PATH}"

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl git libc6-dev \
      gcc-15=15.2.0-16ubuntu1 g++-15=15.2.0-16ubuntu1 \
      clang-21=1:21.1.8-6ubuntu1 libclang-rt-21-dev=1:21.1.8-6ubuntu1 \
    && update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-15 100 \
    && update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-15 100 \
    && update-alternatives --install /usr/bin/clang clang /usr/bin/clang-21 100 \
    && update-alternatives --install /usr/bin/clang++ clang++ /usr/bin/clang++-21 100 \
    && rm -rf /var/lib/apt/lists/*

RUN curl -LsSf https://astral.sh/uv/0.13.7/install.sh | env UV_INSTALL_DIR=/usr/local/bin sh \
    && uv venv --seed --python 3.13.13 /opt/py

# elan + the exact Lean toolchain pinned in lean-toolchain (leanprover/lean4:v4.35.0)
RUN curl -sSf https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh \
      | sh -s -- -y --default-toolchain none

WORKDIR /repo
COPY . .
RUN elan toolchain install "$(cat lean-toolchain | sed 's#.*:##')" \
    && elan default "$(cat lean-toolchain | sed 's#.*:##')"

RUN pip install -r requirements.txt

RUN lake build

CMD ["bash"]
