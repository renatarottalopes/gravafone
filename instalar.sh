#!/bin/zsh
# Instala o gravafone como skill do Claude Code em ~/.claude/skills/gravafone.
# Requisitos: Mac com Apple Silicon (M1 ou mais novo), macOS 13+, Xcode Command Line Tools.
set -e
ORIGEM="${0:A:h}/gravafone"
DESTINO="$HOME/.claude/skills/gravafone"

echo "== 1/5 Conferindo o Mac"
[[ "$(uname -s)" == "Darwin" ]] || { echo "Só funciona no macOS."; exit 1; }
[[ "$(uname -m)" == "arm64" ]] || { echo "A transcrição (mlx-whisper) precisa de Mac com Apple Silicon (M1 ou mais novo)."; exit 1; }
if ! command -v swiftc >/dev/null; then
  echo "Falta o compilador Swift. Rode: xcode-select --install  e depois rode este instalador de novo."; exit 1
fi

echo "== 2/5 Copiando para $DESTINO"
if [[ -d "$DESTINO" ]]; then
  echo "Já existe uma instalação em $DESTINO. Renomeando para gravafone.antigo-$(date +%Y%m%d%H%M%S)"
  mv "$DESTINO" "$DESTINO.antigo-$(date +%Y%m%d%H%M%S)"
fi
mkdir -p "$(dirname "$DESTINO")"
cp -R "$ORIGEM" "$DESTINO"
chmod +x "$DESTINO"/scripts/*.sh

echo "== 3/5 Compilando o gravador (ScreenCaptureKit)"
if ! swiftc -O "$DESTINO/scripts/gravador.swift" -o "$DESTINO/scripts/gravador" 2>"$DESTINO/.compilacao.log"; then
  cat "$DESTINO/.compilacao.log"
  if grep -q "license" "$DESTINO/.compilacao.log"; then
    echo "\nFalta aceitar a licença do Xcode. Rode no Terminal:  sudo xcodebuild -license accept  e depois rode este instalador de novo."
  else
    echo "\nNão consegui compilar o gravador. Confira se o Xcode Command Line Tools está instalado (xcode-select --install)."
  fi
  exit 1
fi
rm -f "$DESTINO/.compilacao.log"

echo "== 4/5 Criando o ambiente Python da transcrição"
if command -v uv >/dev/null; then
  uv venv --python 3.12 "$DESTINO/.venv"
  uv pip install --python "$DESTINO/.venv/bin/python" mlx-whisper numpy yt-dlp
else
  PY=""
  for c in python3.12 python3.13 python3.11 python3; do command -v $c >/dev/null && { PY=$c; break; }; done
  [[ -n "$PY" ]] || { echo "Falta Python 3.11+. Instale o uv (https://docs.astral.sh/uv/) ou o Python e rode de novo."; exit 1; }
  "$PY" -m venv "$DESTINO/.venv"
  "$DESTINO/.venv/bin/pip" install -q --upgrade pip
  "$DESTINO/.venv/bin/pip" install -q mlx-whisper numpy yt-dlp
fi

echo "== 5/5 Pronto"
cat <<'FIM'

Instalado. Próximos passos:
  1. Na primeira gravação o macOS vai pedir permissão de "Gravação de Tela e Áudio do Sistema"
     e de "Microfone" para o app que roda o Claude Code (Terminal, iTerm ou o app Claude).
     Autorize em Ajustes do Sistema > Privacidade e Segurança, e feche e abra o app de novo.
  2. A primeira transcrição baixa o modelo Whisper (cerca de 1,5 GB) uma única vez.
  3. No Claude Code, diga "gravar" para começar e "parar de gravar, transcrever e ata" no fim.

Teste rápido pelo terminal:
  ~/.claude/skills/gravafone/scripts/gravafone.sh iniciar teste
  ~/.claude/skills/gravafone/scripts/gravafone.sh parar
FIM
