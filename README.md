# 🧠 [local-slm] local-llm-setup

> One-script setup for running local LLMs on your Linux machine using **llama.cpp**.  
> Supports NVIDIA GPU acceleration, interactive model selection based on your VRAM, and VS Code Continue integration out of the box.

---

## ✨ What this does

- Installs all system dependencies (cmake, build tools, Python venv)
- Detects your NVIDIA GPU and VRAM automatically
- Lets you **pick models interactively** — only showing what fits your hardware
- Builds llama.cpp from source with CUDA support (or CPU-only fallback)
- Downloads models from Hugging Face (skips already-downloaded ones)
- Adds shell aliases to both `.zshrc` and `.bashrc`
- Configures the **VS Code Continue extension** for local AI code completion
- Runs a smoke test to confirm everything works

---

## 📋 Prerequisites

| Requirement | Notes |
|---|---|
| Ubuntu 22.04 / 24.04 (or compatible Debian) | Other distros may need minor adjustments |
| NVIDIA GPU (optional) | 4 GB+ VRAM recommended. CPU-only works but is slow |
| NVIDIA drivers installed | The script detects them — see Troubleshooting if missing |
| Internet access | Required for apt packages, GitHub clone, and HF model downloads |
| Hugging Face account | Free at [huggingface.co](https://huggingface.co) — needed to download models |

**Disk space needed per model:**

| Model | Size |
|---|---|
| Qwen2.5-Coder 3B | ~2.0 GB |
| Qwen2.5-Coder 7B | ~4.7 GB |
| Qwen2.5-Coder 14B | ~9.0 GB |
| DeepSeek-Coder 6.7B | ~4.1 GB |
| DeepSeek-Coder 33B | ~19 GB |
| Llama 3.1 8B | ~4.9 GB |
| Llama 3.1 70B | ~40 GB |
| Phi-3 Mini 3.8B | ~2.4 GB |
| Phi-4 14B | ~9.1 GB |

---

## 🚀 Usage

### 1. Clone the repo

```bash
git clone https://github.com/YOUR_USERNAME/local-llm-setup.git
cd local-llm-setup
```

### 2. Run the setup script

```bash
chmod +x setup-local-llm.sh
./setup-local-llm.sh
```

### 3. Reload your shell

```bash
source ~/.zshrc    # zsh
source ~/.bashrc   # bash
```

### 4. Start using your models

Run a model inline:
```bash
qwen3b "Write a Python function to reverse a string"
deepseek7b "Explain the difference between TCP and UDP"
```

Start an OpenAI-compatible local server:
```bash
qwen3b-server       # starts on port 8080
deepseek7b-server   # starts on port 8081
```

Test the server with curl:
```bash
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen3b",
    "messages": [{"role": "user", "content": "Hello!"}],
    "max_tokens": 100
  }'
```

---

## 🖥️ Step-by-step walkthrough

The script runs 9 steps — here is what happens at each one:

**Step 1 — System dependencies**  
Checks which apt packages are missing and installs only those. Packages: `git cmake build-essential wget bc jq curl python3 python3-pip python3-venv`.

**Step 2 — GPU/CUDA detection**  
Runs `nvidia-smi` to detect your GPU and read VRAM. If not found, you are asked interactively: install CUDA toolkit, continue CPU-only, or abort.

**Step 3 — Model selection**  
Displays a numbered menu of all available models. Models that fit in your detected VRAM are marked `[FITS]`. You enter the numbers of the models you want (e.g. `1 4`). You can select models marked `[TOO LARGE]` — they will partially offload to CPU.

**Step 4 — Clone llama.cpp**  
Clones `https://github.com/ggerganov/llama.cpp` into `~/github/learning/llm-stress-test/llama.cpp`. If already cloned, pulls the latest changes.

**Step 5 — Build llama.cpp**  
Compiles with `-DGGML_CUDA=ON` if GPU is available, or plain CPU otherwise. Asks before rebuilding if binaries already exist. Uses all CPU cores (`nproc`).

**Step 6 — Download models**  
Creates a Python venv, installs `huggingface_hub`, authenticates via `hf auth login` if needed, then downloads each selected model using `hf download`. Already-present files are skipped automatically.

**Step 7 — Shell aliases**  
Appends `export` and `alias` blocks to both `~/.zshrc` and `~/.bashrc`. Idempotent — re-running the script will not duplicate entries.

**Step 8 — VS Code Continue config**  
Writes `~/.continue/config.yaml` with all selected models registered as OpenAI-compatible providers. The first model is set as the tab autocomplete model.

**Step 9 — Smoke test**  
Runs a 20-token inference on the first selected model and checks the output for recognisable content. Warns (not fails) if the pattern is not matched.

---

## 🤖 Available models

| # | Model | VRAM needed | Best for |
|---|---|---|---|
| 1 | Qwen2.5-Coder 3B | 2 GB | ≤4 GB VRAM, fast coding assistant |
| 2 | Qwen2.5-Coder 7B | 5 GB | 6–8 GB VRAM, better reasoning |
| 3 | Qwen2.5-Coder 14B | 9.5 GB | 10–12 GB VRAM, strong code quality |
| 4 | DeepSeek-Coder 6.7B | 4.5 GB | ≥5 GB VRAM, good general coding |
| 5 | DeepSeek-Coder 33B | 20 GB | 20+ GB VRAM, professional-grade |
| 6 | Llama 3.1 8B | 5.5 GB | ≥6 GB VRAM, general purpose |
| 7 | Llama 3.1 70B | 42 GB | 40+ GB VRAM, flagship quality |
| 8 | Phi-3 Mini 3.8B | 2.5 GB | ≤4 GB VRAM, very efficient |
| 9 | Phi-4 14B | 9.5 GB | 10+ GB VRAM, strong reasoning |

All models use the **Q4_K_M** quantization — the best balance of size, speed, and quality for most hardware.

---

## ➕ How to add more models

The entire model catalogue lives in a single `declare -a MODEL_CATALOGUE` block near the top of `setup-local-llm.sh`. Each line follows this format:

```
"KEY|DISPLAY_LABEL|HF_REPO|HF_GLOB|LOCAL_SUBDIR|FILENAME|MIN_VRAM_MB|NGL"
```

**Example — adding CodeGemma 7B:**

```bash
"codegemma7b|CodeGemma 7B (Q4_K_M ~4.8 GB) - needs 6 GB VRAM|bartowski/codegemma-7b-it-GGUF|*Q4_K_M.gguf|codegemma-7b|codegemma-7b-it-Q4_K_M.gguf|5500|99"
```

Field reference:

| Field | Example | Notes |
|---|---|---|
| KEY | `codegemma7b` | Used for shell alias name and Continue model id |
| DISPLAY_LABEL | `CodeGemma 7B (Q4_K_M ~4.8 GB) - needs 6 GB VRAM` | Shown in the selection menu |
| HF_REPO | `bartowski/codegemma-7b-it-GGUF` | Hugging Face repo path |
| HF_GLOB | `*Q4_K_M.gguf` | File pattern passed to `hf download --include` |
| LOCAL_SUBDIR | `codegemma-7b` | Folder under `models/` |
| FILENAME | `codegemma-7b-it-Q4_K_M.gguf` | Normalised filename used by aliases |
| MIN_VRAM_MB | `5500` | Model shown as `[FITS]` above this threshold |
| NGL | `99` | GPU layers. Use `99` for full offload, lower for partial |

After editing, re-run the script — only newly selected models will be downloaded.

---

## 🔧 Troubleshooting

**`nvidia-smi` not found after driver install**  
Reboot the machine and re-run the script. The kernel module needs a fresh boot to load.

```bash
sudo reboot
./setup-local-llm.sh
```

**Build fails with CUDA errors**  
Make sure your NVIDIA driver version is compatible with `nvidia-cuda-toolkit`. Check versions:
```bash
nvidia-smi          # shows driver version
nvcc --version      # shows CUDA version
```

If there is a mismatch, install the toolkit version matching your driver from [developer.nvidia.com/cuda-downloads](https://developer.nvidia.com/cuda-downloads).

**`hf` command not found**  
The script installs `huggingface_hub` into a venv. If you call `hf` outside the script, activate the venv first:
```bash
source ~/github/learning/llm-stress-test/venv/bin/activate
hf whoami
```

**Aliases not available after running the script**  
You need to reload your shell config:
```bash
source ~/.zshrc    # zsh
source ~/.bashrc   # bash
```

**Model generates garbage or stops immediately**  
The smoke test is a soft check. Try running manually with more tokens:
```bash
qwen3b "Write a Python hello world" --n-predict 100
```

If it still fails, the GGUF file may be partially downloaded. Delete it and re-run:
```bash
rm ~/github/learning/llm-stress-test/llama.cpp/models/qwen2.5-coder-3b/*.gguf
./setup-local-llm.sh
```

**VS Code Continue not picking up local models**  
Make sure the server is running before opening VS Code:
```bash
qwen3b-server    # keep this terminal open
```
Then in VS Code, open the Continue panel and select your local model from the dropdown.

**Out of VRAM during inference**  
Reduce the number of GPU layers. Edit the alias in `~/.zshrc` / `~/.bashrc` and lower `-ngl`:
```bash
# Change -ngl 99 to -ngl 10 to offload fewer layers
alias qwen7b="llama-cli -m ... -ngl 10 ..."
```

---

## 🗺️ Roadmap

- [ ] Support for ROCm (AMD GPU) build flag
- [ ] `--update` flag to pull latest llama.cpp and rebuild without re-downloading models
- [ ] `--remove MODEL_KEY` flag to delete a model and clean up its aliases
- [ ] Automatic quantization selection based on available disk space
- [ ] Support for multi-GPU setups (`CUDA_VISIBLE_DEVICES`)
- [ ] Optional Ollama mode as an alternative backend
- [ ] Docker Compose variant for containerised deployments
- [ ] GitHub Actions workflow to test the script on a clean Ubuntu runner

---

## 🤝 Contributing

Contributions are welcome! Here is how to get started:

1. Fork the repo and create a branch: `git checkout -b feat/my-improvement`
2. Make your changes to `setup-local-llm.sh`
3. Test on a clean Ubuntu 22.04 or 24.04 machine (VM or fresh install)
4. Verify both GPU and CPU paths work, and that re-runs are idempotent (no duplicates, no re-downloads)
5. Open a pull request with a clear description of what changed and why

**Good first contributions:**
- Adding a new model to `MODEL_CATALOGUE`
- Adding a new troubleshooting entry based on an issue you hit
- Testing on a different GPU (RTX 3000/4000 series, Quadro, etc.) and reporting results

Please keep changes focused and avoid breaking the single-file design of the script.

---

## 📄 License

MIT — do whatever you want with it.

---

## 🙏 Credits

- [llama.cpp](https://github.com/ggerganov/llama.cpp) by Georgi Gerganov
- [bartowski](https://huggingface.co/bartowski) for high-quality GGUF quantizations
- [TheBloke](https://huggingface.co/TheBloke) for DeepSeek GGUF builds
- [Continue](https://continue.dev) for the VS Code AI extension