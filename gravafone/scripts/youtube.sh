#!/bin/zsh
# Baixa só o áudio de um vídeo do YouTube e transcreve localmente (mlx-whisper),
# no mesmo fluxo do gravafone: áudio + .txt + .meta em <GRAVAFONE_PASTA>/YouTube/.
# Uso: youtube.sh "<url>" [idioma]   (idioma padrão: auto)
set -e
URL="$1"
[[ -z "$URL" ]] && { echo "uso: youtube.sh <url> [idioma]"; exit 1; }

BASE="${0:A:h:h}"
PY="$BASE/.venv/bin/python"
YTDLP="$BASE/.venv/bin/yt-dlp"
DEST="${GRAVAFONE_PASTA:-$HOME/Desktop/GRAVACOES}/YouTube"
mkdir -p "$DEST" "$BASE/.estado"
TMPF="$BASE/.estado/yt_ultimo_caminho"

DATA=$(date +%Y-%m-%d)
"$YTDLP" -q --no-playlist --no-warnings \
  -f "bestaudio[ext=m4a]/bestaudio" \
  --restrict-filenames --trim-filenames 80 \
  -o "$DEST/${DATA}-%(title)s.%(ext)s" \
  --print after_move:filepath \
  --print-to-file "%(title)s
%(channel)s
%(upload_date)s
%(duration_string)s
%(webpage_url)s" "$DEST/${DATA}-%(title)s.meta" \
  "$URL" > "$TMPF"

AUDIO=$(tail -1 "$TMPF")
echo "BAIXADO $AUDIO"
echo "--- metadados (título, canal, data, duração, url)"
cat "${AUDIO%.*}.meta"
echo "---"
"$PY" "$BASE/scripts/transcrever.py" "$AUDIO" --idioma "${2:-auto}"
