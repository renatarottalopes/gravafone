---
name: gravafone
description: Grava o que a pessoa ouve E fala no fone de ouvido (som do computador + microfone, misturados num .m4a), transcreve localmente com Whisper e escreve a ata da reunião. Para sozinho após 3 minutos sem som e avisa com notificação. Usa a captura nativa do macOS (ScreenCaptureKit), sem BlackHole. Use quando pedirem "gravar", "grava a reunião", "começa a gravar", "parar de gravar", "está gravando?", "transcrever", "faz a ata", ou mandarem um link do YouTube para transcrever ou resumir.
---

# gravafone: gravar, transcrever e fazer a ata

Grava ao mesmo tempo:
- **o som do computador** (reunião, vídeo, aula), qualquer que seja o aparelho de saída, e
- **a voz da pessoa** pela entrada padrão do Mac (a mesma das chamadas). Para preferir um microfone específico quando estiver conectado: `GRAVAFONE_MIC=<trecho do nome>` (ex. `AirPods`).

As duas fontes viram um único `.m4a` em `~/Desktop/GRAVACOES/` (troque com `GRAVAFONE_PASTA=/outro/caminho`). A gravação roda em segundo plano até pedirem para parar **ou até 3 minutos sem som** (`GRAVAFONE_SILENCIO=600` para 10 min). Silêncio é quando nem a pessoa fala nem o computador toca nada.

Script único: `~/.claude/skills/gravafone/scripts/gravafone.sh`

**Regra que não se pula:** depois de iniciar, espere uns 40 s e leia `grep NIVEL ~/.claude/skills/gravafone/.estado/log | tail -3`. Se o `mic` ficar perto de -60 dB enquanto o `sistema` tem som, avise NA HORA que a voz da pessoa não está entrando. Se as duas fontes estiverem perto de -66 dB, a call talvez ainda não tenha começado: confira de novo em 60 s. O gravador também mostra a notificação de alerta do microfone aos 2 e aos 10 min.

## Gravar

| Pedido | Comando | O que responder |
|---|---|---|
| "gravar", "começa a gravar" | `gravafone.sh iniciar` (ou `iniciar <nome-curto>`) | Caminho do arquivo, qual microfone entrou e que para sozinho após 3 min sem som |
| "parar de gravar" | `gravafone.sh parar` | Arquivo, duração e tamanho |
| "está gravando?" | `gravafone.sh status` | Estado atual |

Rode com o Bash normal: o script já se desacopla com `nohup`. Parar pode levar alguns segundos em gravação longa, porque a mistura das fontes acontece no final.

## Transcrever (local, nada sai do Mac)

O Claude não ouve áudio: para resumir ou fazer ata, primeiro transcreva.

- Gravação curta (até ~40 min): `cd ~/.claude/skills/gravafone && .venv/bin/python scripts/transcrever.py <arquivo.m4a>` direto.
- Gravação longa: rode o mesmo comando em background (leva cerca de 1/5 da duração do áudio) ou use `gravafone.sh transcrever [arquivo]` e confira com `gravafone.sh status-transcricao`.
- Idioma: português por padrão. Conversa em outra língua ou misturada: `--idioma auto` (ou `en`, `es`...).
- Motor: `mlx-whisper` com `mlx-community/whisper-large-v3-turbo`, em `.venv`. Na primeira vez baixa o modelo (~1,5 GB) para `~/.cache/huggingface`.
- Saída: `.txt` com o mesmo nome do áudio, uma linha por trecho com `[hh:mm:ss]`.

## Ata

O ciclo padrão é **gravar, transcrever e fazer a ata**.

1. Agrupe a transcrição por minuto (`scripts/agrupar_por_minuto.sh <arquivo.txt> > /tmp/x.min.txt`, fica ~3x mais curta) e leia **inteira**, em partes se for longa. Nunca invente o que não está na transcrição.
2. Renomeie o áudio e o `.txt` para `AAAA-MM-DD-<Tema>` e mova para a subpasta do assunto (pergunte se não souber; antes de criar pasta nova, veja se já existe uma parecida).
3. Salve `ATA_<AAAA-MM-DD>_<Tema>.md` ao lado do `.txt`, neste modelo:

```markdown
# Ata: <tema>

**Data:** DD/MM/AAAA, HHhMM às cerca de HHhMM · **Contexto:** <trabalho / pessoal>
**Participantes:** <nome (papel)>, ...

> Fonte: transcrição automática local (Whisper), ao lado desta ata. <observações: começou no meio, quem falou foi deduzido pelo contexto etc.>

---

## Em uma frase
<a reunião inteira em 2 a 4 frases, com as decisões em negrito>

---

## 1. <bloco de assunto>
- ...

## 2. <bloco de assunto>
- ...

---

## O que é comigo
- [ ] <tarefa da pessoa que gravou>

## Próximos passos
1. <ação>. *<dono, prazo>*
```

4. Regras da ata:
   - Marque com **(?)** nomes e termos duvidosos (o Whisper erra nomes próprios).
   - **Nunca** registre senhas, tokens ou dados de cartão ditos na reunião.
   - Deixe de fora conversa pessoal, fofoca e o que alguém disse ser sigiloso.
   - Ignore as frases que o Whisper inventa no silêncio ("E aí", "Obrigado" repetidos no fim).
   - Se a pessoa der um foco ("bem detalhada sobre os pontos da Ana"), aprofunde esse ponto numa seção própria.
5. Ata pronta: mande o `.m4a` para a **Lixeira** com `/usr/bin/trash` (nunca `rm`) e avise. Ficam a ata e o `.txt`. Se a pessoa preferir guardar o áudio, ela diz.

## Vídeo do YouTube

1. `scripts/youtube.sh "<url>"` em background: baixa só o áudio para `GRAVACOES/YouTube/`, grava um `.meta` (título, canal, data, duração, link) e transcreve com idioma automático.
2. Ata `ATA_<AAAA-MM-DD>_YT_<tema>.md` na mesma pasta: título, canal, link · Em uma frase · Ideias principais com o minuto (`[12:40]`) · Referências citadas · O que aproveitar · Pontos fracos. A ata sai no idioma da pessoa, mesmo que o vídeo seja em outro.
3. Mande o `.m4a` para a Lixeira.

## Saídas do script

- `GRAVANDO -> <arquivo> | microfone: <nome> | para após Ns de silêncio`: começou.
- `JA_GRAVANDO <arquivo>`: já havia uma gravação rodando. Não inicie outra.
- `SEM_PERMISSAO`: o macOS bloqueou. Quem libera é a pessoa, nunca o Claude: abra `open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"` e peça para ativar o app que roda o Claude Code em "Gravação de Tela e Áudio do Sistema" (microfone: `?Privacy_Microphone`).
- `SALVO <arquivo> | <duração> | <tamanho>`: parou bem.
- `PARADO` + `PAROU_POR_SILENCIO ...`: terminou sozinho por silêncio (o Mac mostrou uma notificação).
- `VAZIO` ou `FALHOU`: mostre o log `~/.claude/skills/gravafone/.estado/log`.

## Troca de microfone no meio da gravação

A cada 5 s o gravador confere qual microfone deveria estar em uso. Se o fone conectar ou desconectar, se o microfone ficar 15 s mudo ou se a captura cair, ele reabre a captura **sem parar a gravação** (buraco de ~1 s), registra `TROCA_MIC` no log e mostra a notificação "Gravação continua". Desiste só depois de 5 tentativas seguidas e salva o que gravou.

## Calibragem e limites

- O log registra a cada 5 s o pico de cada fonte: `NIVEL mic -20 dB | sistema -11 dB | sem som há 0s`. Conta como som: microfone acima de -42 dB, sistema acima de -50 dB. Ajuste com `GRAVAFONE_LIMIAR_MIC` / `GRAVAFONE_LIMIAR_SISTEMA`.
- Se o Mac dormir, a gravação pausa. Em reunião longa, mantenha o Mac acordado.
- Fone Bluetooth com microfone ativo cai para qualidade de chamada (som abafado).
- Se o binário `gravador` sumir, o script recompila sozinho a partir de `gravador.swift`.
- Grave só com o consentimento de quem participa da conversa.
