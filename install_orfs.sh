#!/usr/bin/env bash
# Install OpenROAD-flow-scripts on a fresh Ubuntu pod (RunPod or otherwise).
#
# Designed for: runpod/pytorch:2.4.0-py3.11-cuda12.4.1-devel-ubuntu22.04
# (same image as Tier-1 sweeps; we ignore the GPU and use CPU only)
#
# Idempotent: rerunning skips already-completed steps.
# Expected wall: ~30-90 min depending on parallelism and cache state.
#
# Usage:
#   bash install_orfs.sh                # use defaults
#   ORFS_DIR=/workspace/ORFS bash install_orfs.sh

set -euo pipefail

ORFS_DIR="${ORFS_DIR:-/workspace/OpenROAD-flow-scripts}"
ORFS_REPO="${ORFS_REPO:-https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts}"
ORFS_BRANCH="${ORFS_BRANCH:-master}"
ORFS_DEPTH="${ORFS_DEPTH:-1}"

log() { printf '[orfs-install] %s\n' "$*"; }

# 1. Sanity-check OS
if ! grep -qi ubuntu /etc/os-release 2>/dev/null; then
    log "WARNING: not running on Ubuntu — install steps assume Ubuntu apt"
fi

# 2. Minimal system packages needed before ORFS's own setup.sh runs.
# ORFS setup.sh (DependencyInstaller) handles the long list; we only need
# git + sudo + curl up front so it can clone + chmod + run things.
log "step 1/5: apt update + minimal system deps (rest handled by ORFS setup.sh)"
apt-get update -qq
apt-get install -qq -y --no-install-recommends \
    sudo git curl wget ca-certificates make build-essential cmake \
    > /dev/null

# 3. Clone ORFS
if [[ ! -d "$ORFS_DIR/.git" ]]; then
    log "step 2/5: cloning ORFS to $ORFS_DIR (depth=$ORFS_DEPTH branch=$ORFS_BRANCH)"
    git clone --depth="$ORFS_DEPTH" --branch="$ORFS_BRANCH" "$ORFS_REPO" "$ORFS_DIR"
else
    log "step 2/5: ORFS clone already at $ORFS_DIR — skipping clone"
fi

cd "$ORFS_DIR"
# Initialize submodules (OpenROAD, KLayout, yosys) — heavy clone (~3-5 GB)
if [[ ! -f "$ORFS_DIR/tools/OpenROAD/.git" ]]; then
    log "step 3/5: initializing submodules (this is heavy: ~5GB)"
    git submodule update --init --recursive --depth=1
else
    log "step 3/5: submodules already initialized — skipping"
fi

# 4. Install ORFS dependencies. Their setup.sh expects SUDO_USER (the
# original non-root user before sudo). We're already root in the container,
# so call DependencyInstaller.sh directly with the flags setup.sh would use.
log "step 4/5: running ORFS DependencyInstaller.sh -base + -common"
if [[ ! -d "$ORFS_DIR/dependencies/bin" ]]; then
    cd "$ORFS_DIR"
    bash "$ORFS_DIR/etc/DependencyInstaller.sh" -base
    bash "$ORFS_DIR/etc/DependencyInstaller.sh" -common -prefix="$ORFS_DIR/dependencies"
else
    log "DependencyInstaller artifacts present — skipping"
fi

# 5. Build OpenROAD + yosys via the official build_openroad.sh script.
log "step 5/5: building OpenROAD via build_openroad.sh -t $(nproc)"
if [[ ! -x "$ORFS_DIR/tools/install/OpenROAD/bin/openroad" ]]; then
    cd "$ORFS_DIR"
    bash "$ORFS_DIR/build_openroad.sh" --local --threads "$(nproc)" --no_init \
        2>&1 | tee "$ORFS_DIR/build.log" || {
        log "ERROR: build_openroad.sh failed; see $ORFS_DIR/build.log"
        exit 2
    }
else
    log "OpenROAD binary already present — skipping build"
fi

# 6. Smoke-test
log "smoke-test: building gcd_nangate45 to verify ORFS works"
cd "$ORFS_DIR/flow"
if ! make DESIGN_CONFIG=designs/nangate45/gcd/config.mk 2>&1 | tail -20 | grep -q "finish"; then
    log "smoke-test gcd_nangate45 FAILED or incomplete — manual inspection needed"
    log "log tail above; check $ORFS_DIR/flow/logs/nangate45/gcd/"
    # Don't exit fatally — partial install may still be useful
fi

log "ORFS install COMPLETE at $ORFS_DIR"
log "next steps:"
log "  export ORFS_DIR=$ORFS_DIR"
log "  cd /workspace/challenge"
log "  python scripts/evaluate_with_orfs.py --benchmark mempool_tile_ng45 --no-docker --orfs-root \"\$ORFS_DIR\""
