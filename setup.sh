#!/usr/bin/env bash
#
# setup.sh — Tek seferlik kurulum.
#   • Bağımlılıkları (ffmpeg, whisper-cpp) kontrol eder, eksikse brew ile kurmayı önerir.
#   • Varsayılan modeli (large-v3, ~1.1 GB) ~/.cache/transcribe/models/ içine indirir.
#   • Betikleri çalıştırılabilir yapar ve `transcribe` komutunu PATH'e ekler.

set -euo pipefail

MODELS_DIR="${TRANSCRIBE_MODELS_DIR:-$HOME/.cache/transcribe/models}"
HF_BASE="https://huggingface.co/ggerganov/whisper.cpp/resolve/main"
DEFAULT_MODEL_FILE="ggml-large-v3-q5_0.bin"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="/opt/homebrew/bin"

info() { printf '\033[36m›\033[0m %s\n' "$*"; }
ok()   { printf '\033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '\033[33m!\033[0m %s\n' "$*"; }

echo "=== Toplantı Transkript Aracı — Kurulum ==="

# ---------------------------------------------------------------------------
# 1) Bağımlılıklar
# ---------------------------------------------------------------------------
need_brew_pkgs=()
command -v ffmpeg  >/dev/null 2>&1 || need_brew_pkgs+=("ffmpeg")
if ! command -v whisper-cli >/dev/null 2>&1 && [[ ! -x /opt/homebrew/opt/whisper-cpp/bin/whisper-cli ]]; then
  need_brew_pkgs+=("whisper-cpp")
fi

if [[ ${#need_brew_pkgs[@]} -gt 0 ]]; then
  if command -v brew >/dev/null 2>&1; then
    info "Eksik bağımlılıklar kuruluyor: ${need_brew_pkgs[*]}"
    brew install "${need_brew_pkgs[@]}"
  else
    warn "Homebrew bulunamadı. Önce Homebrew kurun (https://brew.sh), ardından:"
    warn "    brew install ${need_brew_pkgs[*]}"
    exit 1
  fi
fi
ok "ffmpeg ve whisper-cli hazır"

PY="$(command -v python3.12 || command -v python3 || true)"
[[ -n "$PY" ]] || { warn "python3 bulunamadı (macOS'ta genelde kuruludur)."; exit 1; }
ok "python: $PY ($("$PY" --version 2>&1))"

# ---------------------------------------------------------------------------
# 2) Varsayılan model
# ---------------------------------------------------------------------------
mkdir -p "$MODELS_DIR"
MODEL_PATH="$MODELS_DIR/$DEFAULT_MODEL_FILE"
if [[ -f "$MODEL_PATH" ]]; then
  ok "Model zaten var: $MODEL_PATH ($(du -h "$MODEL_PATH" | cut -f1))"
else
  info "Varsayılan model indiriliyor (large-v3, ~1.1 GB) — tek seferlik…"
  curl -L --fail --progress-bar -o "$MODEL_PATH.part" "$HF_BASE/$DEFAULT_MODEL_FILE?download=true"
  mv "$MODEL_PATH.part" "$MODEL_PATH"
  ok "Model indirildi: $MODEL_PATH"
fi

# ---------------------------------------------------------------------------
# 3) Çalıştırılabilir yap + PATH'e ekle
# ---------------------------------------------------------------------------
chmod +x "$SCRIPT_DIR/transcribe.sh" "$SCRIPT_DIR/format_minutes.py"
ok "Betikler çalıştırılabilir yapıldı"

LINK="$BIN_DIR/transcribe"
if [[ -d "$BIN_DIR" && -w "$BIN_DIR" ]]; then
  ln -sf "$SCRIPT_DIR/transcribe.sh" "$LINK"
  ok "Komut kuruldu: artık her yerden 'transcribe' yazabilirsiniz"
else
  warn "$BIN_DIR yazılabilir değil. Şu satırı ~/.zshrc dosyanıza ekleyin:"
  printf '\n    alias transcribe="%s/transcribe.sh"\n\n' "$SCRIPT_DIR"
fi

echo
ok "Kurulum tamam!"
echo "Kullanım:  transcribe \"toplanti.mov\"      (veya:  ./transcribe.sh \"toplanti.mov\")"
