#!/usr/bin/env bash
# Shared environment for the Hy4.1 SM89 entrypoints. Source this file, do not execute it.

# User-level build tools (protoc, nasm, ninja, liburing) installed without root.
export PATH="$HOME/.local/bin${PATH:+:$PATH}"
export PKG_CONFIG_PATH="$HOME/.local/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export LD_LIBRARY_PATH="$HOME/.local/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LIBRARY_PATH="$HOME/.local/lib${LIBRARY_PATH:+:$LIBRARY_PATH}"
export CPATH="$HOME/.local/include${CPATH:+:$CPATH}"
export CUDA_HOME="${CUDA_HOME:-/usr/local/cuda}"

if [[ -z ${RUSTUP_TOOLCHAIN:-} ]] && command -v rustup >/dev/null 2>&1 &&
   rustup toolchain list 2>/dev/null | grep -q '^1\.94\.1'; then
    export RUSTUP_TOOLCHAIN=1.94.1
fi

# Use the dedicated conda environment prepared for this framework when it exists.
if [[ -z ${SM89_PYTHON:-} ]]; then
    for candidate in "${HYFLARE_PYTHON:-}" "$HOME/miniconda3/envs/hyflare/bin/python" \
                     "$HOME/anaconda3/envs/hyflare/bin/python" "/opt/conda/envs/hyflare/bin/python"; do
        if [[ -n "$candidate" && -x "$candidate" ]]; then
            SM89_PYTHON=$candidate
            break
        fi
    done
fi
if [[ -z ${SM89_PYTHON:-} && ${CONDA_DEFAULT_ENV:-} == hyflare && -x "${CONDA_PREFIX:-}/bin/python" ]]; then
    SM89_PYTHON="$CONDA_PREFIX/bin/python"
fi
export SM89_PYTHON
