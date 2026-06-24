#!/usr/bin/env bash
#
# transcribe.sh — Toplantı video/ses kayıtlarını Türkçe, dakika dakika transkripte çevirir.
#
#   Akış:  video.mov ──ffmpeg──▶ 16kHz mono WAV ──whisper-cli (Metal)──▶ json/srt/vtt/txt
#                                                          └─ format_minutes.py ─▶ dakika dakika .md/.txt
#
#   Kullanım:
#       ./transcribe.sh "Ekran Kaydı.mov"
#       ./transcribe.sh --fast toplanti.mp4
#       ./transcribe.sh --model medium --vad kayit.m4a
#
#   Tüm işlem yereldir; ses hiçbir yere yüklenmez.

set -euo pipefail

# ---------------------------------------------------------------------------
# Varsayılanlar
# ---------------------------------------------------------------------------
MODELS_DIR="${TRANSCRIBE_MODELS_DIR:-$HOME/.cache/transcribe/models}"
HF_BASE="https://huggingface.co/ggerganov/whisper.cpp/resolve/main"
MODEL_NAME="large-v3"     # büyük = en iyi Türkçe doğruluk
LANG="tr"
BEAM=5
USE_VAD=0
KEEP_WAV=0
OUTDIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---------------------------------------------------------------------------
# Yardımcılar
# ---------------------------------------------------------------------------
err()  { printf '\033[31mHata:\033[0m %s\n' "$*" >&2; }
info() { printf '\033[36m›\033[0m %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

usage() {
  cat >&2 <<'EOF'
transcribe — toplantı kaydını Türkçe, dakika dakika transkripte çevirir

KULLANIM:
    transcribe [SEÇENEKLER] <video-veya-ses-dosyası>

SEÇENEKLER:
    --model <ad>    Model: large-v3 (varsayılan), medium, small, base, tiny,
                    large-v3-turbo
    --fast          Hızlı taslak (medium modeli kullanır)
    --lang <kod>    Dil kodu (varsayılan: tr). Otomatik için: auto
    --vad           Sessizlikleri ele (halüsinasyonu azaltır; VAD modelini indirir)
    --outdir <dizin> Çıktı dizini (varsayılan: girdi dosyasının yanı)
    --keep-wav      Geçici 16kHz WAV dosyasını silme
    -h, --help      Bu yardımı göster

ÇIKTILAR (girdiyle aynı isimde):
    <ad>.dakika.md    ← dakika dakika Markdown (asıl çıktı)
    <ad>.dakika.txt   ← dakika dakika düz metin
    <ad>.srt / .vtt   ← altyazı (videoyla senkron)
    <ad>.txt / .json  ← düz transkript / ham veri

ÖRNEK:
    transcribe "Ekran Kaydı 2026-06-24 10.07.35.mov"
EOF
}

# ---------------------------------------------------------------------------
# Argümanları ayrıştır
# ---------------------------------------------------------------------------
INPUT=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --model)   MODEL_NAME="${2:?--model bir değer ister}"; shift 2 ;;
    --fast)    MODEL_NAME="medium"; shift ;;
    --lang)    LANG="${2:?--lang bir değer ister}"; shift 2 ;;
    --vad)     USE_VAD=1; shift ;;
    --outdir)  OUTDIR="${2:?--outdir bir değer ister}"; shift 2 ;;
    --keep-wav) KEEP_WAV=1; shift ;;
    -h|--help) usage; exit 0 ;;
    --) shift; break ;;
    -*) die "Bilinmeyen seçenek: $1 (yardım için -h)" ;;
    *)  if [[ -z "$INPUT" ]]; then INPUT="$1"; shift; else die "Birden fazla girdi: '$INPUT' ve '$1'"; fi ;;
  esac
done
[[ $# -gt 0 && -z "$INPUT" ]] && INPUT="$1"

[[ -z "$INPUT" ]] && { usage; exit 1; }
[[ -f "$INPUT" ]] || die "Dosya bulunamadı: $INPUT"

# ---------------------------------------------------------------------------
# Bağımlılıklar
# ---------------------------------------------------------------------------
WHISPER="${WHISPER_CLI:-}"
if [[ -z "$WHISPER" ]]; then
  if [[ -x /opt/homebrew/opt/whisper-cpp/bin/whisper-cli ]]; then
    WHISPER=/opt/homebrew/opt/whisper-cpp/bin/whisper-cli
  else
    WHISPER="$(command -v whisper-cli || true)"
  fi
fi
[[ -n "$WHISPER" && -x "$WHISPER" ]] || die "whisper-cli bulunamadı. Önce ./setup.sh çalıştırın (veya: brew install whisper-cpp)."
command -v ffmpeg  >/dev/null 2>&1 || die "ffmpeg bulunamadı. Kurmak için: brew install ffmpeg"
command -v ffprobe >/dev/null 2>&1 || die "ffprobe bulunamadı. Kurmak için: brew install ffmpeg"
PY="$(command -v python3.12 || command -v python3 || true)"
[[ -n "$PY" ]] || die "python3 bulunamadı."

# ---------------------------------------------------------------------------
# Model adını dosya adına çevir + gerekirse indir
# ---------------------------------------------------------------------------
model_filename() {
  case "$1" in
    large-v3)        echo "ggml-large-v3-q5_0.bin" ;;
    large-v3-turbo)  echo "ggml-large-v3-turbo-q5_0.bin" ;;
    medium)          echo "ggml-medium-q5_0.bin" ;;
    small)           echo "ggml-small.bin" ;;
    base)            echo "ggml-base.bin" ;;
    tiny)            echo "ggml-tiny.bin" ;;
    *)               echo "" ;;
  esac
}

if [[ -n "${TRANSCRIBE_MODEL:-}" ]]; then
  MODEL_PATH="$TRANSCRIBE_MODEL"          # tam yol verilmişse onu kullan
  [[ -f "$MODEL_PATH" ]] || die "TRANSCRIBE_MODEL bulunamadı: $MODEL_PATH"
else
  MODEL_FILE="$(model_filename "$MODEL_NAME")"
  [[ -n "$MODEL_FILE" ]] || die "Bilinmeyen model: $MODEL_NAME (large-v3|large-v3-turbo|medium|small|base|tiny)"
  MODEL_PATH="$MODELS_DIR/$MODEL_FILE"
  if [[ ! -f "$MODEL_PATH" ]]; then
    info "Model indiriliyor ($MODEL_NAME): $MODEL_FILE — tek seferlik"
    mkdir -p "$MODELS_DIR"
    curl -L --fail --progress-bar -o "$MODEL_PATH.part" "$HF_BASE/$MODEL_FILE?download=true" \
      || { rm -f "$MODEL_PATH.part"; die "Model indirilemedi: $MODEL_FILE"; }
    mv "$MODEL_PATH.part" "$MODEL_PATH"
  fi
fi

# VAD modeli (isteğe bağlı, en iyi çaba)
VAD_ARGS=()
if [[ "$USE_VAD" == "1" ]]; then
  VAD_FILE="ggml-silero-v5.1.2.bin"
  VAD_PATH="$MODELS_DIR/$VAD_FILE"
  if [[ ! -f "$VAD_PATH" ]]; then
    info "VAD modeli indiriliyor: $VAD_FILE"
    mkdir -p "$MODELS_DIR"
    curl -L --fail -s -o "$VAD_PATH.part" "$HF_BASE/$VAD_FILE?download=true" \
      && mv "$VAD_PATH.part" "$VAD_PATH" \
      || { rm -f "$VAD_PATH.part"; err "VAD modeli indirilemedi — VAD'sız devam ediliyor."; USE_VAD=0; }
  fi
  [[ "$USE_VAD" == "1" ]] && VAD_ARGS=(--vad --vad-model "$VAD_PATH")
fi

# ---------------------------------------------------------------------------
# Yollar
# ---------------------------------------------------------------------------
IN_DIR="$(cd "$(dirname "$INPUT")" && pwd)"
IN_BASE="$(basename "$INPUT")"
STEM="${IN_BASE%.*}"
[[ -z "$OUTDIR" ]] && OUTDIR="$IN_DIR"
mkdir -p "$OUTDIR"
BASE="$OUTDIR/$STEM"

WAV="$(mktemp -t transcribe.XXXXXX).wav"
cleanup() { [[ "$KEEP_WAV" == "1" ]] || rm -f "$WAV"; }
trap cleanup EXIT

# ---------------------------------------------------------------------------
# 1) Ses akışı var mı?
# ---------------------------------------------------------------------------
ffprobe -v error -select_streams a:0 -show_entries stream=codec_name -of csv=p=0 "$INPUT" >/dev/null 2>&1 \
  || die "Girdide ses akışı yok: $INPUT"

# ---------------------------------------------------------------------------
# 2) Ses çıkar (16 kHz mono PCM). Video çözülmez (-vn) → hızlı.
# ---------------------------------------------------------------------------
info "Ses çıkarılıyor (16 kHz mono)…"
ffmpeg -hide_banner -loglevel error -y -i "$INPUT" -vn -ac 1 -ar 16000 -c:a pcm_s16le "$WAV"

# ---------------------------------------------------------------------------
# 3) Transkripsiyon
# ---------------------------------------------------------------------------
info "Transkript ($MODEL_NAME, dil=$LANG) — bu birkaç dakika sürebilir…"
"$WHISPER" \
  -m "$MODEL_PATH" \
  -f "$WAV" \
  -l "$LANG" \
  -bs "$BEAM" -bo "$BEAM" \
  -pp \
  ${VAD_ARGS[@]+"${VAD_ARGS[@]}"} \
  -oj -osrt -ovtt -otxt \
  -of "$BASE"

# ---------------------------------------------------------------------------
# 4) Dakika dakika biçimlendirme
# ---------------------------------------------------------------------------
info "Dakika dakika biçimlendiriliyor…"
"$PY" "$SCRIPT_DIR/format_minutes.py" \
  --json "$BASE.json" \
  --out-md "$BASE.dakika.md" \
  --out-txt "$BASE.dakika.txt" \
  --title "$STEM"

printf '\n\033[32m✓ Bitti.\033[0m Çıktılar:\n'
printf '  • %s\n' "$BASE.dakika.md" "$BASE.dakika.txt" "$BASE.srt" "$BASE.vtt" "$BASE.txt" "$BASE.json"
