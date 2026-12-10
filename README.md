# gravafone: grave a reunião, transcreva no seu Mac e receba a ata pronta

Uma skill para o **Claude Code** que faz três coisas em sequência:

1. **Grava** o que você ouve e o que você fala: o som do computador (Teams, Meet, Zoom, vídeo) e o seu microfone, misturados num só arquivo `.m4a`. Não precisa de BlackHole nem de configurar áudio: usa a captura nativa do macOS.
2. **Transcreve localmente** com o Whisper (modelo large-v3-turbo, rodando no chip Apple Silicon). O áudio **não sai do seu Mac** para transcrever.
3. **Escreve a ata** em Markdown: resumo em uma frase, blocos por assunto, suas tarefas e próximos passos com dono e prazo. Depois manda o áudio para a Lixeira e guarda só a ata e a transcrição.

Também transcreve e resume **vídeos do YouTube** a partir do link.

---

## Requisitos

| Item | Por quê |
|---|---|
| Mac com **Apple Silicon** (M1, M2, M3, M4...) | A transcrição usa o MLX, que só roda nesses chips |
| **macOS 13** ou mais novo | Captura de áudio do sistema (ScreenCaptureKit) |
| **Claude Code** instalado | É ele quem conduz o fluxo e escreve a ata |
| **Xcode Command Line Tools** (`xcode-select --install`) | Compila o gravador |
| **Python 3.11+** ou o **uv** | Ambiente da transcrição |
| ~2 GB livres | Modelo do Whisper (~1,5 GB, baixado uma vez) |

## Instalação

1. Baixe o projeto, clonando o repositório ou pelo botão **Code > Download ZIP**:

   ```bash
   git clone https://github.com/renatarottalopes/gravafone.git
   ```

2. No Terminal, rode o instalador:

   ```bash
   zsh gravafone/instalar.sh
   ```

   O instalador copia a skill para `~/.claude/skills/gravafone`, compila o gravador e instala o mlx-whisper, o numpy e o yt-dlp num ambiente isolado. Se já existir uma instalação, ela é renomeada, não apagada.

3. **Permissões do macOS:** na primeira gravação o Mac vai pedir acesso a **Gravação de Tela e Áudio do Sistema** e ao **Microfone** para o app onde o Claude Code roda (Terminal, iTerm ou o app Claude). Autorize em *Ajustes do Sistema > Privacidade e Segurança* e reabra o app.

## Como usar (dentro do Claude Code)

| Você diz | O que acontece |
|---|---|
| **"gravar"** | Começa a gravar. Depois de ~40 s o Claude confere se a sua voz e a call estão chegando. |
| **"está gravando?"** | Mostra o estado |
| **"parar de gravar, transcrever e ata"** | Para, transcreve, organiza os arquivos, escreve a ata e manda o áudio para a Lixeira |
| **"faz a ata focando em X"** | A ata aprofunda o ponto pedido |
| **"transcreve e resume este vídeo: <link do YouTube>"** | Baixa só o áudio, transcreve e faz a ata do vídeo |

Se ninguém falar e o computador não tocar nada por **3 minutos**, a gravação para sozinha e o Mac mostra uma notificação. Assim, esquecer de parar não deixa a gravação rodando a noite inteira.

## Onde ficam os arquivos

- Gravações, transcrições e atas: `~/Desktop/GRAVACOES/` (o Claude cria subpastas por assunto).
- Nomes: `AAAA-MM-DD-Tema.txt` (transcrição) e `ATA_AAAA-MM-DD_Tema.md` (ata).

## Ajustes opcionais

Defina antes de iniciar, por exemplo no `~/.zshrc`:

| Variável | Padrão | Para quê |
|---|---|---|
| `GRAVAFONE_PASTA` | `~/Desktop/GRAVACOES` | Salvar em outra pasta (ex. uma pasta do Google Drive) |
| `GRAVAFONE_MIC` | vazio (entrada padrão do Mac) | Preferir um microfone quando ele estiver conectado, ex. `AirPods` |
| `GRAVAFONE_SILENCIO` | `180` | Segundos sem som até parar sozinho |
| `GRAVAFONE_LIMIAR_MIC` / `GRAVAFONE_LIMIAR_SISTEMA` | `-42` / `-50` | Sensibilidade do que conta como "tem som", em dB |

Se `GRAVAFONE_PASTA` apontar para uma pasta sincronizada (Google Drive, iCloud, Dropbox), o áudio e a ata sobem para a nuvem. A transcrição continua sendo feita no Mac.

## Conteúdo do pacote

```
gravafone-pacote/
  LEIA-ME.md               este arquivo
  instalar.sh              instalador
  gravafone/
    SKILL.md               instruções que o Claude segue (gravar, transcrever, modelo de ata)
    scripts/
      gravafone.sh         iniciar | parar | status | transcrever | status-transcricao
      gravador.swift       gravador nativo (som do sistema + microfone, parada por silêncio, troca de microfone)
      transcrever.py       transcrição local com mlx-whisper
      agrupar_por_minuto.sh  encurta a transcrição para leitura
      youtube.sh           baixa o áudio de um vídeo e transcreve
```

## Problemas comuns

| Sintoma | O que fazer |
|---|---|
| `SEM_PERMISSAO` | Ative o app do Claude Code em Gravação de Tela e Áudio do Sistema e reabra o app |
| A ata não tem a sua voz | O microfone errado entrou. Veja o nome na mensagem "GRAVANDO" e use `GRAVAFONE_MIC` |
| Áudio da call abafado | É o fone Bluetooth em modo chamada. Um fone com fio ou USB resolve |
| Gravação parou no meio | O Mac dormiu, ou passaram 3 min sem som. Aumente `GRAVAFONE_SILENCIO` |
| Nomes errados na ata | O Whisper erra nomes próprios. A ata marca os duvidosos com (?) |
| `yt-dlp` falha | Atualize: `~/.claude/skills/gravafone/.venv/bin/pip install -U yt-dlp` |

## Boas práticas

- **Avise os participantes** e grave só com o consentimento deles.
- Não grave reuniões sob NDA ou com dados sensíveis se a política da empresa não permitir.
- A ata é feita pelo Claude a partir da transcrição. Revise antes de compartilhar.

## Licença e autoria

Criado por **Renata Rotta Lopes**. Distribuído sob a [PolyForm Noncommercial 1.0.0](LICENSE):

- **Permitido:** usar, estudar e adaptar para fins pessoais, de estudo, pesquisa ou em organizações sem fins lucrativos, mantendo este aviso de autoria.
- **Não permitido sem autorização:** uso comercial, como vender, incluir em produto ou serviço pago, ou usar dentro de empresa com fins lucrativos.

Para uso comercial, fale comigo pelo GitHub.
