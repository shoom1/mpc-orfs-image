# mpc-orfs:v2 — RunPod-compatible image with ORFS pre-installed.
#
# Derived from runpod/pytorch so the upstream entrypoint (which reads
# $PUBLIC_KEY, populates ~/.ssh/authorized_keys, and starts sshd) is
# inherited unchanged. The previous mpc-orfs image (built on a non-RunPod
# base) failed with "SSH never accepted connections" because that
# entrypoint chain was missing.
#
# Build (from mpc_analysis/experiments/19-tier2-prep/orfs/ so the
# parent install_orfs.sh is in the build context):
#   cd mpc_analysis/experiments/19-tier2-prep/orfs
#   docker buildx build --platform linux/amd64 \
#     -f docker-image/Dockerfile \
#     -t ghcr.io/shoom1/mpc-orfs:v2 \
#     -t ghcr.io/shoom1/mpc-orfs:latest \
#     --push .
#
# On Apple Silicon (M-series) buildx emulates x86_64; the OpenROAD build
# under emulation can take ~3-4h. Alternative: build on a RunPod
# CPU node (~50min native) and push from there.
#
# Verify after build:
#   docker run --rm --platform linux/amd64 ghcr.io/shoom1/mpc-orfs:v2 \
#     /workspace/OpenROAD-flow-scripts/tools/install/OpenROAD/bin/openroad -version

FROM runpod/pytorch:2.4.0-py3.11-cuda12.4.1-devel-ubuntu22.04

# --- ORFS install ---
# install_orfs.sh handles: apt deps, ORFS clone, submodules, DependencyInstaller,
# build_openroad.sh, and a gcd smoke test. ~30-90min depending on host CPU.
COPY install_orfs.sh /tmp/install_orfs.sh
RUN chmod +x /tmp/install_orfs.sh \
    && ORFS_DIR=/workspace/OpenROAD-flow-scripts bash /tmp/install_orfs.sh \
    && rm -f /tmp/install_orfs.sh \
    && rm -rf /workspace/OpenROAD-flow-scripts/build.log

# Add openroad to PATH so the snap-runner's `which openroad` succeeds
# instead of falling through to a fresh install_orfs.sh inside the pod.
ENV PATH="/workspace/OpenROAD-flow-scripts/tools/install/OpenROAD/bin:${PATH}"
ENV ORFS_DIR="/workspace/OpenROAD-flow-scripts"

# --- Python deps used by evaluate_with_orfs.py and the placer ---
# Pin numpy to 1.26.4 (same pin as the Tier-1 Dockerfile to keep DREAMPlace
# happy if anyone ever runs both flows in the same container).
RUN pip install --no-cache-dir --quiet \
        'numpy==1.26.4' scipy matplotlib pandas absl-py \
        protobuf shapely networkx tqdm

# --- Final tools the snap-runner expects ---
RUN apt-get update -qq \
    && apt-get install -y -qq --no-install-recommends rsync \
    && rm -rf /var/lib/apt/lists/*

# DO NOT override ENTRYPOINT/CMD — inherit from runpod/pytorch so SSH
# key injection and sshd startup continue to work.
