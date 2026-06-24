# Toplantı Transkript Aracı

Toplantı **ekran kayıtlarını** (video/ses) **Türkçe metne** çeviren, **dakika dakika**
zaman damgalı transkript üreten bir terminal aracı. Tamamen **yerel** çalışır — sesiniz
hiçbir yere yüklenmez.

Çekirdek: [`ffmpeg`](https://ffmpeg.org) (ses çıkarma) + [`whisper.cpp`](https://github.com/ggerganov/whisper.cpp)
(Apple Silicon'da Metal hızlandırmalı konuşma tanıma) + küçük bir Python biçimlendirici.

---

## Gereksinimler

- macOS (Apple Silicon önerilir — Metal hızlandırması)
- [Homebrew](https://brew.sh), `ffmpeg`, `whisper-cpp` — `setup.sh` eksikse kurar
- Python 3.9+ (macOS'ta hazır gelir; ek paket/venv gerekmez)

## Kurulum

```bash
cd "BeCode Studio/transkript-app"
./setup.sh
```

`setup.sh`: bağımlılıkları kontrol eder, varsayılan modeli (large-v3, ~1.1 GB, tek seferlik)
indirir ve `transcribe` komutunu PATH'e ekler.

## Kullanım

```bash
transcribe "Ekran Kaydı 2026-06-24 10.07.35.mov"
```

veya komut PATH'e eklenmediyse:

```bash
./transcribe.sh "Ekran Kaydı 2026-06-24 10.07.35.mov"
```

### Seçenekler

| Seçenek | Açıklama |
|---|---|
| `--model <ad>` | `large-v3` (varsayılan), `medium`, `small`, `base`, `tiny`, `large-v3-turbo` |
| `--fast` | Hızlı taslak (`medium` modeli) |
| `--lang <kod>` | Dil (varsayılan `tr`; otomatik algılama için `auto`) |
| `--vad` | Sessizlikleri ele — uzun duraklamalı kayıtlarda halüsinasyonu azaltır |
| `--outdir <dizin>` | Çıktı dizini (varsayılan: girdinin yanı) |
| `--keep-wav` | Geçici WAV'ı silme |
| `-h, --help` | Yardım |

## Çıktılar

Girdiyle aynı adda, yanına yazılır:

| Dosya | İçerik |
|---|---|
| `<ad>.dakika.md` | **Dakika dakika Markdown** — asıl çıktı (`## [MM:SS]` başlıkları) |
| `<ad>.dakika.txt` | Dakika dakika düz metin (e-posta/Notion için) |
| `<ad>.srt`, `<ad>.vtt` | Altyazı — orijinal videoyla senkron oynar |
| `<ad>.txt` | Kesintisiz düz transkript |
| `<ad>.json` | Segment + zaman verisi (ham) |

Örnek `*.dakika.md`:

```markdown
# Ekran Kaydı 2026-06-24 10.07.35

## [00:00]
Merhaba arkadaşlar, bugünkü toplantımıza başlıyoruz...

## [01:00]
Geçen haftaki aksiyon maddelerini gözden geçirelim...
```

## Model / hız rehberi (Apple M-serisi, ~14 dk klip için kabaca)

| Model | Hız | Kalite | Boyut |
|---|---|---|---|
| `large-v3` (varsayılan) | ~2.5–5 dk | Türkçe için en iyi | ~1.1 GB |
| `medium` (`--fast`) | ~1.5–2 dk | İyi | ~0.5 GB |
| `small` / `base` / `tiny` | daha hızlı | düşer | daha küçük |

İlk kez kullanılan her model tek seferlik indirilir; `~/.cache/transcribe/models/` altında saklanır.

## Nasıl çalışır?

1. `ffmpeg` videodan sadece sesi alır → 16 kHz mono WAV (video çözülmez, hızlıdır).
2. `whisper-cli` Türkçe transkript üretir → `.json/.srt/.vtt/.txt`.
3. `format_minutes.py` JSON'daki segmentleri başlangıç dakikalarına göre gruplayıp
   `## [MM:SS]` bloklarına böler → `.dakika.md` / `.dakika.txt`.

## Gizlilik

Tüm işlem bilgisayarınızda yerel olarak yapılır. Ses veya transkript hiçbir sunucuya
gönderilmez. (Modeller bir kez Hugging Face'ten indirilir; çözümleme tamamen çevrimdışıdır.)

## Sorun giderme

- **"whisper-cli bulunamadı"** → `./setup.sh` (ya da `brew install whisper-cpp`).
- **"Girdide ses akışı yok"** → dosyada ses kanalı yok; doğru dosyayı verdiğinizden emin olun.
- **Son dakikalarda anlamsız/tekrar eden metin** → `--vad` ekleyin (uzun sessizliklerde yardımcı olur).
- **Türkçe karakterler bozuk görünüyor** → dosyaları UTF-8 destekleyen bir editörde açın (çıktılar UTF-8'dir).
- **Yavaş** → `--fast` (medium) deneyin; ilk çalıştırmadaki gecikme model indirmesidir.

## İleride (isteğe bağlı)

- **Konuşmacı ayrımı** ("kim ne dedi"): `whisperx` + `pyannote` ile eklenebilir
  (ek Python kurulumu + tek seferlik HuggingFace token gerekir).
- **Otomatik özet / aksiyon maddeleri**: transkript bir LLM'e verilerek üretilebilir.

Mevcut sürüm bilinçli olarak sade tutulmuştur: sadece dakika dakika transkript.
