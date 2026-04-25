#!/usr/bin/env bash
# =============================================================================
# setup-local-llm.sh
# One-shot installer: llama.cpp + interactive model selector
# Supports: Ubuntu/Debian · zsh & bash · NVIDIA GPU or CPU fallback
# =============================================================================
set -euo pipefail

# ── Colours ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()    { echo -e "${CYAN}[INFO]${RESET}  $*"; }
ok()      { echo -e "${GREEN}[OK]${RESET}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
error()   { echo -e "${RED}[ERROR]${RESET} $*" >&2; }
section() { echo -e "\n${BOLD}━━━  $*  ━━━${RESET}"; }
ask()     { echo -e "${YELLOW}[?]${RESET} $*"; }

# ── Paths ─────────────────────────────────────────────────────────────────────
# Everything lives under ~/.local/share/local-llm — no project-specific paths.
# Override by setting LOCAL_LLM_DIR before running the script.
LOCAL_LLM_DIR="${LOCAL_LLM_DIR:-$HOME/.local/share/local-llm}"

LLAMA_DIR="$LOCAL_LLM_DIR/llama.cpp"
BUILD_DIR="$LLAMA_DIR/build"
BIN_DIR="$BUILD_DIR/bin"
MODELS_DIR="$LOCAL_LLM_DIR/models"
VENV_DIR="$LOCAL_LLM_DIR/venv"
CONTINUE_DIR="$HOME/.continue"

# ── Runtime state ─────────────────────────────────────────────────────────────
USE_CUDA=false
VRAM_MB=0
SELECTED_MODELS=()

# =============================================================================
# MODEL CATALOGUE
# Format: "KEY|DISPLAY_LABEL|HF_REPO|HF_GLOB|LOCAL_SUBDIR|FILENAME|MIN_VRAM_MB|NGL"
#   NGL = recommended GPU layers. 99 = full offload. 0 = CPU only.
# =============================================================================
declare -a MODEL_CATALOGUE=(
    "qwen3b|Qwen2.5-Coder 3B  (Q4_K_M ~2.0 GB) - best for 4 GB VRAM|bartowski/Qwen2.5-Coder-3B-Instruct-GGUF|*Q4_K_M.gguf|qwen2.5-coder-3b|Qwen2.5-Coder-3B-Instruct-Q4_K_M.gguf|2000|99"
    "qwen7b|Qwen2.5-Coder 7B  (Q4_K_M ~4.7 GB) - needs 6 GB VRAM|bartowski/Qwen2.5-Coder-7B-Instruct-GGUF|*Q4_K_M.gguf|qwen2.5-coder-7b|Qwen2.5-Coder-7B-Instruct-Q4_K_M.gguf|5000|99"
    "qwen14b|Qwen2.5-Coder 14B (Q4_K_M ~9.0 GB) - needs 10 GB VRAM|bartowski/Qwen2.5-Coder-14B-Instruct-GGUF|*Q4_K_M.gguf|qwen2.5-coder-14b|Qwen2.5-Coder-14B-Instruct-Q4_K_M.gguf|9500|99"
    "deepseek7b|DeepSeek-Coder 6.7B (Q4_K_M ~4.1 GB) - needs 5 GB VRAM|TheBloke/deepseek-coder-6.7B-instruct-GGUF|*Q4_K_M.gguf|deepseek|deepseek-coder-6.7b-instruct.Q4_K_M.gguf|4500|20"
    "deepseek33b|DeepSeek-Coder 33B  (Q4_K_M ~19 GB)  - needs 20 GB VRAM|TheBloke/deepseek-coder-33B-instruct-GGUF|*Q4_K_M.gguf|deepseek-33b|deepseek-coder-33b-instruct.Q4_K_M.gguf|20000|60"
    "llama8b|Llama 3.1 8B      (Q4_K_M ~4.9 GB) - needs 6 GB VRAM|bartowski/Meta-Llama-3.1-8B-Instruct-GGUF|*Q4_K_M.gguf|llama3-8b|Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf|5500|99"
    "llama70b|Llama 3.1 70B     (Q4_K_M ~40 GB)  - needs 40 GB VRAM|bartowski/Meta-Llama-3.1-70B-Instruct-GGUF|*Q4_K_M.gguf|llama3-70b|Meta-Llama-3.1-70B-Instruct-Q4_K_M.gguf|42000|80"
    "phi3mini|Phi-3 Mini 3.8B   (Q4_K_M ~2.4 GB) - best for 4 GB VRAM|bartowski/Phi-3-mini-4k-instruct-GGUF|*Q4_K_M.gguf|phi3-mini|Phi-3-mini-4k-instruct-Q4_K_M.gguf|2500|99"
    "phi4|Phi-4 14B           (Q4_K_M ~9.1 GB) - needs 10 GB VRAM|bartowski/phi-4-GGUF|*Q4_K_M.gguf|phi4|phi-4-Q4_K_M.gguf|9500|99"
)

model_key()      { echo "${1}" | cut -d'|' -f1; }
model_label()    { echo "${1}" | cut -d'|' -f2; }
model_repo()     { echo "${1}" | cut -d'|' -f3; }
model_glob()     { echo "${1}" | cut -d'|' -f4; }
model_subdir()   { echo "${1}" | cut -d'|' -f5; }
model_filename() { echo "${1}" | cut -d'|' -f6; }
model_min_vram() { echo "${1}" | cut -d'|' -f7; }
model_ngl()      { echo "${1}" | cut -d'|' -f8; }

# =============================================================================
# STEP 1 — System dependencies
# =============================================================================
section "STEP 1 - System dependencies"

PACKAGES=(git cmake build-essential wget bc jq curl python3 python3-pip python3-venv)

info "Updating apt..."
sudo apt-get update -qq

MISSING=()
for pkg in "${PACKAGES[@]}"; do
    dpkg -s "$pkg" &>/dev/null || MISSING+=("$pkg")
done

if [[ ${#MISSING[@]} -gt 0 ]]; then
    info "Installing: ${MISSING[*]}"
    sudo apt-get install -y "${MISSING[@]}"
else
    ok "All system packages already installed."
fi

# =============================================================================
# STEP 2 — NVIDIA / CUDA check (interactive)
# =============================================================================
section "STEP 2 - GPU / CUDA detection"

if command -v nvidia-smi &>/dev/null && nvidia-smi &>/dev/null; then
    GPU_NAME=$(nvidia-smi --query-gpu=name --format=csv,noheader | head -1)
    VRAM_MB=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits | head -1 | tr -d ' ')
    ok "NVIDIA GPU detected: ${GPU_NAME} (${VRAM_MB} MiB VRAM)"
    USE_CUDA=true
else
    warn "No NVIDIA GPU detected (nvidia-smi not found or failed)."
    ask "Would you like to:"
    echo "  1) Install nvidia-cuda-toolkit and try again"
    echo "  2) Continue with CPU-only build (slower, no GPU offload)"
    echo "  3) Abort"
    read -rp "Choice [1/2/3]: " GPU_CHOICE

    case "$GPU_CHOICE" in
        1)
            info "Installing nvidia-cuda-toolkit..."
            sudo apt-get install -y nvidia-cuda-toolkit
            if nvidia-smi &>/dev/null; then
                GPU_NAME=$(nvidia-smi --query-gpu=name --format=csv,noheader | head -1)
                VRAM_MB=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits | head -1 | tr -d ' ')
                ok "GPU now detected: $GPU_NAME (${VRAM_MB} MiB VRAM)"
                USE_CUDA=true
            else
                warn "nvidia-smi still not working. You may need to reboot first."
                ask "Continue with CPU-only build for now? [y/N]"
                read -rp "" CONT
                [[ "$CONT" =~ ^[Yy]$ ]] || { error "Aborted."; exit 1; }
                USE_CUDA=false
                VRAM_MB=0
            fi
            ;;
        2) info "Continuing CPU-only."; USE_CUDA=false; VRAM_MB=0 ;;
        *) error "Aborted."; exit 1 ;;
    esac
fi

# =============================================================================
# STEP 3 — Interactive model selector
# =============================================================================
section "STEP 3 - Model selection"

echo ""
if $USE_CUDA; then
    info "Detected VRAM: ${VRAM_MB} MiB"
    info "Models that fit in your VRAM are marked [FITS], others [TOO LARGE]"
else
    info "CPU-only mode — all models will run on CPU (performance varies by size)"
fi
echo ""

printf " %-4s %-58s %s\n" "#" "Model" "Status"
echo   " ─────────────────────────────────────────────────────────────────────"

IDX=1
declare -a MENU_INDEX=()
for ENTRY in "${MODEL_CATALOGUE[@]}"; do
    MIN=$(model_min_vram "$ENTRY")
    LABEL=$(model_label "$ENTRY")
    if $USE_CUDA && [[ "$VRAM_MB" -ge "$MIN" ]]; then
        FIT="${GREEN}[FITS]${RESET}"
    elif ! $USE_CUDA; then
        FIT="${YELLOW}[CPU]${RESET}"
    else
        FIT="${RED}[TOO LARGE]${RESET}"
    fi
    printf " %-4s %-58s" "$IDX)" "$LABEL"
    echo -e "$FIT"
    MENU_INDEX+=("$ENTRY")
    (( IDX++ ))
done

echo ""
info "Enter the numbers of the models you want to install, separated by spaces."
info "Example:  1 4   or   1 2 4"
warn "You can select [TOO LARGE] models — they will partially offload to CPU."
ask  "Your selection: "
read -rp "" USER_SELECTION

for NUM in $USER_SELECTION; do
    if [[ "$NUM" =~ ^[0-9]+$ ]] && (( NUM >= 1 && NUM <= ${#MENU_INDEX[@]} )); then
        SELECTED_MODELS+=("${MENU_INDEX[$((NUM-1))]}")
    else
        warn "Ignoring invalid selection: $NUM"
    fi
done

if [[ ${#SELECTED_MODELS[@]} -eq 0 ]]; then
    error "No valid models selected. Aborting."
    exit 1
fi

echo ""
info "You selected:"
for M in "${SELECTED_MODELS[@]}"; do
    echo "    - $(model_label "$M")"
done
echo ""

# =============================================================================
# STEP 4 — Clone / update llama.cpp
# =============================================================================
section "STEP 4 - llama.cpp source"

mkdir -p "$LOCAL_LLM_DIR"

if [[ -d "$LLAMA_DIR/.git" ]]; then
    info "llama.cpp already cloned — pulling latest..."
    git -C "$LLAMA_DIR" pull --ff-only || warn "Git pull failed (local changes?). Skipping update."
else
    info "Cloning llama.cpp into $LLAMA_DIR ..."
    git clone https://github.com/ggerganov/llama.cpp.git "$LLAMA_DIR"
fi
ok "llama.cpp source ready."

# =============================================================================
# STEP 5 — Build llama.cpp
# =============================================================================
section "STEP 5 - Build llama.cpp"

if [[ -f "$BIN_DIR/llama-cli" ]]; then
    ask "llama-cli binary already exists. Rebuild? [y/N]"
    read -rp "" REBUILD
else
    REBUILD="y"
fi

if [[ "$REBUILD" =~ ^[Yy]$ ]]; then
    rm -rf "$BUILD_DIR"
    if $USE_CUDA; then
        info "Building with CUDA GPU support..."
        cmake -B "$BUILD_DIR" -S "$LLAMA_DIR" -DGGML_CUDA=ON
    else
        info "Building CPU-only..."
        cmake -B "$BUILD_DIR" -S "$LLAMA_DIR"
    fi
    cmake --build "$BUILD_DIR" -j"$(nproc)"
    ok "Build complete."
else
    ok "Skipping rebuild."
fi

for BIN in llama-cli llama-server; do
    if [[ ! -f "$BIN_DIR/$BIN" ]]; then
        error "Expected binary not found: $BIN_DIR/$BIN"
        error "Build may have failed — check output above."
        exit 1
    fi
done
ok "Binaries verified: llama-cli, llama-server"

# =============================================================================
# STEP 6 — Hugging Face CLI + model downloads
# =============================================================================
section "STEP 6 - Hugging Face CLI setup"

if [[ ! -d "$VENV_DIR" ]]; then
    python3 -m venv "$VENV_DIR"
fi
# shellcheck disable=SC1091
source "$VENV_DIR/bin/activate"
pip install -q --upgrade pip huggingface_hub

if ! hf whoami &>/dev/null 2>&1; then
    info "You need to authenticate with Hugging Face to download models."
    hf auth login
fi
ok "Hugging Face CLI authenticated."

for ENTRY in "${SELECTED_MODELS[@]}"; do
    REPO=$(model_repo "$ENTRY")
    GLOB=$(model_glob "$ENTRY")
    SUBDIR=$(model_subdir "$ENTRY")
    FILENAME=$(model_filename "$ENTRY")
    LABEL=$(model_label "$ENTRY")
    DEST_DIR="$MODELS_DIR/$SUBDIR"
    DEST_FILE="$DEST_DIR/$FILENAME"

    section "Downloading: $LABEL"
    mkdir -p "$DEST_DIR"

    if [[ -f "$DEST_FILE" ]]; then
        ok "Already downloaded — skipping."
        continue
    fi

    hf download "$REPO" \
        --local-dir "$DEST_DIR" \
        --include "$GLOB"

    # Normalise filename so aliases always resolve
    RAW=$(find "$DEST_DIR" -name "*.gguf" | head -1)
    if [[ -n "$RAW" && "$RAW" != "$DEST_FILE" ]]; then
        mv "$RAW" "$DEST_FILE"
    fi
    ok "Downloaded: $FILENAME"
done

deactivate

# =============================================================================
# STEP 7 — Shell config (zsh + bash)
# =============================================================================
section "STEP 7 - Shell configuration"

MARKER="# local-llm setup (added by setup-local-llm.sh)"

ALIAS_BLOCK="
$MARKER
export LLAMA_BIN=\"$BIN_DIR\"
export LLAMA_MODELS=\"$MODELS_DIR\"
export PATH=\"\$LLAMA_BIN:\$PATH\"

"

PORT=8080
for ENTRY in "${SELECTED_MODELS[@]}"; do
    KEY=$(model_key "$ENTRY")
    SUBDIR=$(model_subdir "$ENTRY")
    FILENAME=$(model_filename "$ENTRY")
    NGL=$(model_ngl "$ENTRY")
    CTX=4096
    [[ "$NGL" -le 20 ]] && CTX=2048

    ALIAS_BLOCK+="alias ${KEY}=\"llama-cli -m \$LLAMA_MODELS/${SUBDIR}/${FILENAME} -ngl ${NGL} -c ${CTX} --temp 0.1 -p\"
alias ${KEY}-server=\"llama-server -m \$LLAMA_MODELS/${SUBDIR}/${FILENAME} -ngl ${NGL} -c ${CTX} --host 0.0.0.0 --port ${PORT}\"
"
    (( PORT++ ))
done
ALIAS_BLOCK+="# end local-llm setup"

add_to_shell_rc() {
    local RC="$1"
    [[ -f "$RC" ]] || return
    if grep -qF "$MARKER" "$RC"; then
        ok "Aliases already present in $RC — skipping."
    else
        info "Adding llama.cpp config to $RC"
        printf '%s\n' "$ALIAS_BLOCK" >> "$RC"
        ok "Added to $RC"
    fi
}

add_to_shell_rc "$HOME/.zshrc"
add_to_shell_rc "$HOME/.bashrc"

# =============================================================================
# STEP 8 — VS Code Continue config
# =============================================================================
section "STEP 8 - VS Code Continue extension config"

mkdir -p "$CONTINUE_DIR"
CONTINUE_CFG="$CONTINUE_DIR/config.yaml"
PORT=8080

YAML_MODELS=""
FIRST_KEY=""
FIRST_LABEL=""
FIRST_PORT=""

for ENTRY in "${SELECTED_MODELS[@]}"; do
    KEY=$(model_key "$ENTRY")
    LABEL=$(model_label "$ENTRY")
    SHORT_LABEL="${LABEL%% (*}"

    YAML_MODELS+="  - name: \"${SHORT_LABEL} (Local)\"
    provider: openai
    model: ${KEY}
    apiBase: http://localhost:${PORT}/v1
    apiKey: dummy

"
    if [[ -z "$FIRST_KEY" ]]; then
        FIRST_KEY="$KEY"
        FIRST_LABEL="$SHORT_LABEL"
        FIRST_PORT="$PORT"
    fi
    (( PORT++ ))
done

OVERWRITE_CFG=true
if [[ -f "$CONTINUE_CFG" ]]; then
    ask "Continue config already exists at $CONTINUE_CFG. Overwrite? [y/N]"
    read -rp "" OW
    [[ "$OW" =~ ^[Yy]$ ]] || OVERWRITE_CFG=false
fi

if $OVERWRITE_CFG; then
    cat > "$CONTINUE_CFG" <<YAML
name: Local Agent
version: 1.0.0
schema: v1

models:
${YAML_MODELS}
tabAutocompleteModel:
  name: "${FIRST_LABEL} (Local)"
  provider: openai
  model: ${FIRST_KEY}
  apiBase: http://localhost:${FIRST_PORT}/v1
  apiKey: dummy
YAML
    ok "Continue config written to $CONTINUE_CFG"
else
    info "Skipped Continue config."
fi

# =============================================================================
# STEP 9 — Smoke test (first selected model)
# =============================================================================
section "STEP 9 - Smoke test"

FIRST_ENTRY="${SELECTED_MODELS[0]}"
SMOKE_MODEL="$MODELS_DIR/$(model_subdir "$FIRST_ENTRY")/$(model_filename "$FIRST_ENTRY")"
SMOKE_NGL=$(model_ngl "$FIRST_ENTRY")
SMOKE_KEY=$(model_key "$FIRST_ENTRY")

export LLAMA_BIN="$BIN_DIR"
export PATH="$LLAMA_BIN:$PATH"

info "Testing $(model_label "$FIRST_ENTRY") — 20 token inference..."
if "$BIN_DIR/llama-cli" \
    -m "$SMOKE_MODEL" \
    -ngl "$SMOKE_NGL" \
    -c 512 \
    --temp 0.1 \
    -p "Write a Python hello world" \
    --n-predict 20 \
    --log-disable \
    2>/dev/null | grep -qi "print\|hello\|world"; then
    ok "Smoke test passed — model is generating output correctly."
else
    warn "Smoke test output pattern not matched."
    warn "Model may still work — check manually with: ${SMOKE_KEY} \"hello\""
fi

# =============================================================================
# DONE
# =============================================================================
section "Setup complete"

echo ""
echo -e "${GREEN}${BOLD}Everything is installed and ready!${RESET}"
echo ""
echo -e "Reload your shell config:"
echo -e "  ${CYAN}source ~/.zshrc${RESET}  or  ${CYAN}source ~/.bashrc${RESET}"
echo ""
echo -e "Your installed model aliases:"
PORT=8080
for ENTRY in "${SELECTED_MODELS[@]}"; do
    KEY=$(model_key "$ENTRY")
    echo -e "  ${CYAN}${KEY}${RESET} \"your prompt\"   — run inline"
    echo -e "  ${CYAN}${KEY}-server${RESET}             — start OpenAI-compatible server on port ${PORT}"
    (( PORT++ ))
done
echo ""
echo -e "VS Code Continue config : ${CYAN}$CONTINUE_CFG${RESET}"
echo -e "Models stored at        : ${CYAN}$MODELS_DIR${RESET}"
echo -e "llama.cpp binaries      : ${CYAN}$BIN_DIR${RESET}"
echo ""
echo -e "To change the install location, set LOCAL_LLM_DIR before running:"
echo -e "  ${CYAN}LOCAL_LLM_DIR=~/my-llms ./setup-local-llm.sh${RESET}"
echo ""
echo -e "To add more models later, re-run this script — existing downloads are skipped automatically."
echo ""