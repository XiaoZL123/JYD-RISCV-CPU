#!/usr/bin/env bash
# =============================================================================
# JYD RISC-V Competition Toolchain Provisioner (Inside WSL2 Ubuntu 24.04)
# All packages live inside D:\gctools\FPGA\riscv_env\ubuntu\ext4.vhdx
# =============================================================================
set -euo pipefail

echo "============================================================================"
echo "  [1/5] Configuring Ubuntu 24.04 Default User & Fast Mirror (Tsinghua TUNA)"
echo "============================================================================"

# Ensure a clean non-root default sudo user exists so daily `wsl` never prompts OOBE
DEFAULT_USER=""
if id -nu 1000 >/dev/null 2>&1; then
    DEFAULT_USER="$(id -nu 1000)"
else
    DEFAULT_USER="riscv"
    useradd -m -s /bin/bash -G sudo "${DEFAULT_USER}"
fi
echo "${DEFAULT_USER} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/${DEFAULT_USER}"
chmod 0440 "/etc/sudoers.d/${DEFAULT_USER}"

if [ ! -f /etc/wsl.conf ] || ! grep -q "^\[user\]" /etc/wsl.conf; then
    cat >> /etc/wsl.conf <<EOF

[user]
default=${DEFAULT_USER}
EOF
fi

# Switch Ubuntu 24.04 DEB822 sources to Tsinghua TUNA mirror for fast download in China
if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    cp -n /etc/apt/sources.list.d/ubuntu.sources /etc/apt/sources.list.d/ubuntu.sources.bak || true
    sed -i 's|http://archive.ubuntu.com/ubuntu|https://mirrors.tuna.tsinghua.edu.cn/ubuntu|g' /etc/apt/sources.list.d/ubuntu.sources
    sed -i 's|http://security.ubuntu.com/ubuntu|https://mirrors.tuna.tsinghua.edu.cn/ubuntu|g' /etc/apt/sources.list.d/ubuntu.sources
fi

echo "============================================================================"
echo "  [2/5] Installing Verilator, Build Essentials & Base RISC-V Tools via APT"
echo "============================================================================"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y \
    build-essential \
    make \
    cmake \
    ninja-build \
    autoconf \
    automake \
    autotools-dev \
    pkg-config \
    git \
    curl \
    wget \
    ca-certificates \
    xz-utils \
    bc \
    bison \
    flex \
    gawk \
    texinfo \
    gperf \
    libtool \
    patchutils \
    zlib1g-dev \
    libexpat-dev \
    libmpc-dev \
    libmpfr-dev \
    libgmp-dev \
    libglib2.0-dev \
    libboost-regex-dev \
    libboost-system-dev \
    device-tree-compiler \
    python3 \
    python3-pip \
    python3-venv \
    verilator \
    gcc-riscv64-unknown-elf \
    binutils-riscv64-unknown-elf \
    picolibc-riscv64-unknown-elf \
    gdb-multiarch

# Detect local Clash proxy on 127.0.0.1:7897 (if running on Windows with mirrored networking)
if curl -s --connect-timeout 2 -x http://127.0.0.1:7897 https://github.com >/dev/null 2>&1; then
    export http_proxy="http://127.0.0.1:7897"
    export https_proxy="http://127.0.0.1:7897"
    echo "[INFO] Using local proxy 127.0.0.1:7897 for GitHub downloads."
fi

mkdir -p /opt/riscv /mnt/d/gctools/FPGA/riscv_env/downloads

echo "============================================================================"
echo "  [3/5] Installing Full 32-bit Multilib RISC-V GCC (xPack riscv-none-elf-gcc)"
echo "        (Supports rv32i/ilp32, rv32im/ilp32, rv32imf_zicsr/ilp32f)"
echo "============================================================================"
if [ ! -x /opt/riscv/xpack-gcc/bin/riscv-none-elf-gcc ]; then
    XPACK_URL="$(curl -fsSL https://api.github.com/repos/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/latest \
        | grep -oE 'https://[^"]+linux-x64\.tar\.gz' | head -n 1 || true)"
    if [ -n "${XPACK_URL}" ]; then
        TAR_NAME="$(basename "${XPACK_URL}")"
        TAR_PATH="/mnt/d/gctools/FPGA/riscv_env/downloads/${TAR_NAME}"
        if [ ! -f "${TAR_PATH}" ]; then
            echo "[INFO] Downloading ${TAR_NAME} to D:\gctools\FPGA\riscv_env\downloads ..."
            curl -fL --retry 3 -o "${TAR_PATH}.part" "${XPACK_URL}"
            mv "${TAR_PATH}.part" "${TAR_PATH}"
        fi
        rm -rf /opt/riscv/xpack-gcc-tmp
        mkdir -p /opt/riscv/xpack-gcc-tmp
        tar -xzf "${TAR_PATH}" -C /opt/riscv/xpack-gcc-tmp --strip-components=1
        rm -rf /opt/riscv/xpack-gcc
        mv /opt/riscv/xpack-gcc-tmp /opt/riscv/xpack-gcc

        # Create riscv32-unknown-elf-* symlinks for Makefile compatibility
        for tool in /opt/riscv/xpack-gcc/bin/riscv-none-elf-*; do
            base="$(basename "${tool}")"
            suffix="${base#riscv-none-elf-}"
            ln -sf "${tool}" "/opt/riscv/xpack-gcc/bin/riscv32-unknown-elf-${suffix}"
        done
        echo "[OK] Installed xPack multilib RISC-V GCC into /opt/riscv/xpack-gcc"
    else
        echo "[WARN] Could not query GitHub for xPack GCC; APT riscv64-unknown-elf-gcc is still ready."
    fi
else
    echo "[OK] xPack RISC-V GCC already installed."
fi

echo "============================================================================"
echo "  [4/5] Building & Installing Spike (riscv-isa-sim) for DiffTest"
echo "============================================================================"
if [ ! -x /opt/riscv/spike/bin/spike ]; then
    export GIT_TERMINAL_PROMPT=0
    git config --system --add safe.directory '*' || true
    SPIKE_SRC="/var/tmp/riscv-isa-sim"
    rm -rf "${SPIKE_SRC}"
    if git clone --recurse-submodules --depth=1 https://github.com/riscv-software-src/riscv-isa-sim.git "${SPIKE_SRC}"; then
        echo "[INFO] Cloned Spike with submodules from GitHub."
    elif git clone --depth=400 https://gitee.com/mirrors/riscv-isa-sim.git "${SPIKE_SRC}"; then
        echo "[INFO] Cloned Spike from Gitee mirror (checking out self-contained softfloat revision)..."
        git -C "${SPIKE_SRC}" checkout 1975100~1
    fi
    if [ -d "${SPIKE_SRC}" ]; then
        mkdir -p "${SPIKE_SRC}/build"
        pushd "${SPIKE_SRC}/build" >/dev/null
        ../configure --prefix=/opt/riscv/spike --enable-commitlog
        make -j"$(nproc)"
        make install
        popd >/dev/null
        rm -rf "${SPIKE_SRC}"
        echo "[OK] Installed Spike to /opt/riscv/spike/bin/spike"
    else
        echo "[WARN] Could not clone Spike right now; re-run script anytime to retry."
    fi
else
    echo "[OK] Spike already installed."
fi

# Export PATH & LD_LIBRARY_PATH globally for all interactive and non-interactive shells
cat > /etc/profile.d/riscv_env.sh <<'EOF'
export RISCV_XPACK="/opt/riscv/xpack-gcc"
export RISCV_SPIKE="/opt/riscv/spike"
export PATH="/opt/riscv/xpack-gcc/bin:/opt/riscv/spike/bin:${PATH}"
export LD_LIBRARY_PATH="/opt/riscv/spike/lib:${LD_LIBRARY_PATH:-}"
EOF
chmod +x /etc/profile.d/riscv_env.sh

if ! grep -q "/etc/profile.d/riscv_env.sh" /etc/bash.bashrc; then
    echo '[ -f /etc/profile.d/riscv_env.sh ] && source /etc/profile.d/riscv_env.sh' >> /etc/bash.bashrc
fi

source /etc/profile.d/riscv_env.sh

echo "============================================================================"
echo "  [5/5] Toolchain Self-Check Summary"
echo "============================================================================"
echo -n "  Verilator       : " && verilator --version
echo -n "  APT RISC-V GCC  : " && riscv64-unknown-elf-gcc --version | head -n 1
if command -v riscv-none-elf-gcc >/dev/null 2>&1; then
    echo -n "  xPack Multilib  : " && riscv-none-elf-gcc --version | head -n 1
fi
if command -v spike >/dev/null 2>&1; then
    echo    "  Spike Simulator : /opt/riscv/spike/bin/spike (READY)"
else
    echo    "  Spike Simulator : PENDING (re-run script if GitHub network was offline)"
fi
echo "============================================================================"
