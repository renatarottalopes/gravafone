#!/bin/zsh
# gravafone: grava o que você ouve e fala no fone, via ScreenCaptureKit.
# Grava som do sistema + microfone; para sozinho após SILENCIO segundos sem som.
# Uso: gravafone.sh iniciar [nome] | parar | status | transcrever [arquivo] | status-transcricao
# Variáveis opcionais:
#   GRAVAFONE_PASTA     onde salvar (padrão ~/Desktop/GRAVACOES)
#   GRAVAFONE_SILENCIO  segundos sem som até parar sozinho (padrão 180)
#   GRAVAFONE_MIC       trecho do nome do microfone preferido (ex. AirPods); vazio = entrada padrão
DIR="${0:A:h}"
BASE="${0:A:h:h}"
BIN="$DIR/gravador"
PASTA="${GRAVAFONE_PASTA:-$HOME/Desktop/GRAVACOES}"
ESTADO="$BASE/.estado"
PIDF="$ESTADO/pid"
ARQF="$ESTADO/arquivo"
LOG="$ESTADO/log"
mkdir -p "$ESTADO" "$PASTA"

rodando() { [[ -f "$PIDF" ]] && kill -0 "$(cat "$PIDF")" 2>/dev/null; }

duracao() { afinfo "$1" 2>/dev/null | awk '/estimated duration/ {s=int($3); printf "%dh%02dmin%02ds", s/3600, (s%3600)/60, s%60}'; }

case "$1" in
  iniciar)
    if rodando; then
      echo "JA_GRAVANDO $(cat "$ARQF")"; exit 0
    fi
    [[ -x "$BIN" ]] || swiftc -O "$DIR/gravador.swift" -o "$BIN" 2>/dev/null
    nome="${2:+$2-}gravacao-$(date +%Y-%m-%d_%H-%M-%S).m4a"
    arq="$PASTA/$nome"
    nohup "$BIN" "$arq" "${GRAVAFONE_SILENCIO:-180}" > "$LOG" 2>&1 &
    echo $! > "$PIDF"; echo "$arq" > "$ARQF"
    disown
    for i in {1..10}; do
      grep -q "GRAVANDO\|ERRO" "$LOG" 2>/dev/null && break
      /bin/sleep 0.5
    done
    if grep -q "GRAVANDO" "$LOG"; then
      grep "GRAVANDO" "$LOG"
    else
      rm -f "$PIDF"
      if grep -q "3801\|TCC" "$LOG"; then
        echo "SEM_PERMISSAO"
      else
        echo "FALHOU"; cat "$LOG"
      fi
      exit 1
    fi
    ;;
  parar)
    if ! rodando; then echo "NADA_GRAVANDO"; exit 0; fi
    pid=$(cat "$PIDF"); arq=$(cat "$ARQF")
    kill -INT "$pid"
    for i in {1..600}; do kill -0 "$pid" 2>/dev/null || break; /bin/sleep 0.5; done
    rm -f "$PIDF"
    if [[ -s "$arq" ]]; then
      echo "SALVO $arq | $(duracao "$arq") | $(du -h "$arq" | cut -f1)"
    else
      echo "VAZIO $arq"; exit 1
    fi
    ;;
  status)
    if rodando; then
      arq=$(cat "$ARQF"); echo "GRAVANDO $arq | $(du -h "${arq%.m4a}.bruto.m4a" 2>/dev/null | cut -f1) até agora"
    else
      echo "PARADO"
      if [[ -f "$ARQF" ]] && grep -q "SILENCIO" "$LOG" 2>/dev/null; then
        arq=$(cat "$ARQF")
        echo "PAROU_POR_SILENCIO $arq | $(duracao "$arq") | $(du -h "$arq" 2>/dev/null | cut -f1)"
      fi
    fi
    ;;
  transcrever)
    arq="${2:-$(cat "$ARQF" 2>/dev/null)}"
    [[ -f "$arq" ]] || { echo "SEM_ARQUIVO $arq"; exit 1; }
    if rodando && [[ "$arq" == "$(cat "$ARQF")" ]]; then echo "AINDA_GRAVANDO $arq"; exit 1; fi
    TLOG="$ESTADO/transcricao.log"
    nohup "$BASE/.venv/bin/python" "$DIR/transcrever.py" "$arq" ${GRAVAFONE_IDIOMA:+--idioma $GRAVAFONE_IDIOMA} > "$TLOG" 2>&1 &
    echo $! > "$ESTADO/pid_transcricao"; disown
    echo "TRANSCREVENDO $arq | duração $(duracao "$arq")"
    ;;
  status-transcricao)
    TLOG="$ESTADO/transcricao.log"
    if [[ -f "$ESTADO/pid_transcricao" ]] && kill -0 "$(cat "$ESTADO/pid_transcricao")" 2>/dev/null; then
      echo "EM_ANDAMENTO"
    elif grep -q "TRANSCRITO" "$TLOG" 2>/dev/null; then
      grep "TRANSCRITO" "$TLOG"
    else
      echo "FALHOU"; tail -5 "$TLOG" 2>/dev/null
    fi
    ;;
  *) echo "uso: gravafone.sh iniciar [nome] | parar | status | transcrever [arquivo] | status-transcricao"; exit 2 ;;
esac
