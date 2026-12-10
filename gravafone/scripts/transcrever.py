"""Transcreve uma gravação do /gravafone localmente (mlx-whisper, nada sai do Mac).

Uso: .venv/bin/python transcrever.py <audio.m4a> [--inicio SEG] [--duracao SEG]
Gera <audio>.txt ao lado do áudio, com marcação de tempo por trecho.
"""
import argparse
import os
import subprocess
import sys
import tempfile
import time
import wave

import numpy as np
import mlx_whisper

MODELO = "mlx-community/whisper-large-v3-turbo"


def carregar(caminho: str, inicio: float, duracao: float | None) -> np.ndarray:
    """Converte para WAV 16 kHz mono com o afconvert nativo e lê como float32."""
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, "a.wav")
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", caminho, wav],
                       check=True, capture_output=True)
        with wave.open(wav) as w:
            w.setpos(min(int(inicio * 16000), w.getnframes()))
            n = w.getnframes() - w.tell() if duracao is None else int(duracao * 16000)
            dados = w.readframes(n)
    return np.frombuffer(dados, dtype=np.int16).astype(np.float32) / 32768.0


def hms(s: float) -> str:
    s = int(s)
    return f"{s // 3600:02d}:{s % 3600 // 60:02d}:{s % 60:02d}"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("audio")
    ap.add_argument("--inicio", type=float, default=0)
    ap.add_argument("--duracao", type=float)
    ap.add_argument("--idioma", default="pt", help="pt (padrão), en... ou auto (detecta)")
    a = ap.parse_args()
    idioma = None if a.idioma == "auto" else a.idioma

    t0 = time.time()
    audio = carregar(a.audio, a.inicio, a.duracao)
    print(f"AUDIO {hms(len(audio) / 16000)}", flush=True)
    r = mlx_whisper.transcribe(audio, path_or_hf_repo=MODELO, language=idioma,
                               condition_on_previous_text=False)
    saida = os.path.splitext(a.audio)[0] + ".txt"
    with open(saida, "w", encoding="utf-8") as f:
        for seg in r["segments"]:
            texto = seg["text"].strip()
            if texto:
                f.write(f"[{hms(seg['start'] + a.inicio)}] {texto}\n")
    print(f"TRANSCRITO -> {saida} | {len(r['segments'])} trechos | {time.time() - t0:.0f}s", flush=True)


if __name__ == "__main__":
    sys.exit(main())
