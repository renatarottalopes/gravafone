import Foundation
import ScreenCaptureKit
import AVFoundation
import CoreAudio

// gravador: grava som do sistema + microfone de entrada padrão do Mac, mistura em um .m4a
// e para sozinho após N segundos sem som em nenhuma das duas fontes.
// Uso: gravador <saida.m4a> [segundos_de_silencio=180]

// Acima destes níveis conta como "tem som". Ajustáveis por variável de ambiente.
let LIMIAR_SISTEMA_DB = Float(ProcessInfo.processInfo.environment["GRAVAFONE_LIMIAR_SISTEMA"] ?? "") ?? -50
let LIMIAR_MIC_DB = Float(ProcessInfo.processInfo.environment["GRAVAFONE_LIMIAR_MIC"] ?? "") ?? -42

func log(_ s: String) { print(s); fflush(stdout) }

/// Microfone da gravação: se GRAVAFONE_MIC tiver um trecho de nome (ex. "AirPods", "USB") e esse microfone estiver conectado, usa ele;
/// senão, a entrada padrão do Mac, que é o que as chamadas usam.
/// Sem GRAVAFONE_MIC (padrão), usa só a entrada padrão do Mac.
func escolherMicrofone() -> AVCaptureDevice? {
    let alvo = ProcessInfo.processInfo.environment["GRAVAFONE_MIC"] ?? ""
    if !alvo.isEmpty {
        let mics = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
                                                    mediaType: .audio, position: .unspecified).devices
        if let m = mics.first(where: { $0.localizedName.localizedCaseInsensitiveContains(alvo) }) { return m }
    }
    return AVCaptureDevice.default(for: .audio)
}

func notificar(_ titulo: String, _ texto: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "display notification \"\(texto)\" with title \"\(titulo)\" sound name \"Funk\""]
    try? p.run()
    p.waitUntilExit()
}

/// Nível em dBFS do buffer (RMS).
func nivelDB(_ sb: CMSampleBuffer) -> Float {
    guard let fmt = CMSampleBufferGetFormatDescription(sb),
          let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee,
          let block = CMSampleBufferGetDataBuffer(sb) else { return -120 }
    var len = 0
    var ptr: UnsafeMutablePointer<Int8>?
    guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &len, dataPointerOut: &ptr) == noErr,
          let p = ptr, len > 0 else { return -120 }
    var soma: Double = 0
    var n = 0
    if asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0 && asbd.mBitsPerChannel == 32 {
        n = len / 4
        p.withMemoryRebound(to: Float.self, capacity: n) { f in
            for i in 0..<n { soma += Double(f[i] * f[i]) }
        }
    } else if asbd.mBitsPerChannel == 16 {
        n = len / 2
        p.withMemoryRebound(to: Int16.self, capacity: n) { s in
            for i in 0..<n { let v = Double(s[i]) / 32768; soma += v * v }
        }
    } else { return -120 }
    guard n > 0 else { return -120 }
    let rms = sqrt(soma / Double(n))
    return rms > 0 ? Float(20 * log10(rms)) : -120
}

final class Gravador: NSObject, SCStreamOutput, SCStreamDelegate {
    let saida: URL
    let bruto: URL
    let limiteSilencio: TimeInterval
    var writer: AVAssetWriter!
    var inSistema: AVAssetWriterInput!
    var inMic: AVAssetWriterInput!
    // Cada falha do escritor abre um segmento novo; no fim, os segmentos são juntados na mistura.
    // (29/10/2026: o escritor falhou no meio da reunião e todo o resto se perdeu.)
    var segmentos: [(url: URL, writer: AVAssetWriter, inicio: CMTime)] = []
    var bufferTeste: CMSampleBuffer?
    var falhaTesteFeita = false
    var stream: SCStream!
    var inicio: CMTime?
    var ultimoSom = Date()
    // Último instante (no relógio do arquivo) em que houve som; usado para cortar o silêncio final.
    var ultimoSomPTS: CMTime?
    var ultimoPTS: CMTime?
    var parando = false
    var timer: DispatchSourceTimer?
    var picoMic: Float = -120
    var picoSistema: Float = -120
    // Para o alerta de microfone mudo: pico do mic e segundos com som de reunião desde o início.
    var picoMicTotal: Float = -120
    var segundosComSistema = 0
    var segundosGravando = 0
    var nomeMic = "padrão"
    // Troca de microfone no meio da gravação (09/11/2026): ao conectar ou desconectar o fone,
    // a captura é reaberta com o microfone certo, sem parar a gravação.
    var filtro: SCContentFilter!
    var cfg: SCStreamConfiguration!
    var idMic: String?
    var trocando = false
    var ultimoBufferMic = Date()
    var falhasSeguidas = 0
    let fila = DispatchQueue(label: "escrita")

    init(saida: URL, limiteSilencio: TimeInterval) {
        self.saida = saida
        self.bruto = saida.deletingPathExtension().appendingPathExtension("bruto.m4a")
        self.limiteSilencio = limiteSilencio
    }

    func novaEntrada() -> AVAssetWriterInput {
        let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192000,
        ])
        i.expectsMediaDataInRealTime = true
        return i
    }

    /// Abre um arquivo bruto novo (2 faixas) começando em pts. Fragmentos de 10 s mantêm o arquivo
    /// legível até o último fragmento mesmo se o escritor falhar ou o processo morrer.
    func novoSegmento(_ pts: CMTime) {
        let url = segmentos.isEmpty ? bruto
            : saida.deletingPathExtension().appendingPathExtension("bruto\(segmentos.count + 1).m4a")
        try? FileManager.default.removeItem(at: url)
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .m4a) else { log("ERRO ao criar \(url.lastPathComponent)"); return }
        w.movieFragmentInterval = CMTime(seconds: 10, preferredTimescale: 600)
        let s = novaEntrada(), m = novaEntrada()
        w.add(s); w.add(m)
        w.startWriting()
        w.startSession(atSourceTime: pts)
        writer = w; inSistema = s; inMic = m
        segmentos.append((url, w, pts))
    }

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw NSError(domain: "gravador", code: 1) }
        filtro = SCContentFilter(display: display, excludingWindows: [])
        cfg = SCStreamConfiguration()
        cfg.capturesAudio = true
        cfg.excludesCurrentProcessAudio = true
        cfg.sampleRate = 48000
        cfg.channelCount = 2
        cfg.width = 2
        cfg.height = 2
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        cfg.captureMicrophone = true
        let mic = escolherMicrofone()
        if let mic { cfg.microphoneCaptureDeviceID = mic.uniqueID; nomeMic = mic.localizedName; idMic = mic.uniqueID }

        try? FileManager.default.removeItem(at: bruto)

        try await abrirCaptura()
        log("GRAVANDO -> \(saida.path) | microfone: \(mic?.localizedName ?? "padrão") | para após \(Int(limiteSilencio))s de silêncio")

        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 5, repeating: 5)
        t.setEventHandler { [weak self] in
            guard let self, !self.parando else { return }
            let parado = Date().timeIntervalSince(self.ultimoSom)
            log(String(format: "NIVEL mic %.0f dB | sistema %.0f dB | sem som há %.0fs", self.picoMic, self.picoSistema, parado))
            self.segundosGravando += 5
            self.picoMicTotal = max(self.picoMicTotal, self.picoMic)
            if self.picoSistema > LIMIAR_SISTEMA_DB { self.segundosComSistema += 5 }
            // Aos 2 e aos 10 minutos: reunião com som e microfone sem nenhum sinal de voz = microfone errado ou mudo.
            if (self.segundosGravando == 120 || self.segundosGravando == 600),
               self.segundosComSistema >= 30, self.picoMicTotal < -60 {
                log(String(format: "ALERTA_MIC microfone %@ sem voz (pico %.0f dB)", self.nomeMic, self.picoMicTotal))
                notificar("Gravação: seu microfone não está entrando",
                          "\(self.nomeMic) sem voz. Confira o mudo ou a entrada de som do Mac.")
            }
            self.picoMic = -120
            self.picoSistema = -120
            self.conferirMicrofone()
            if parado >= self.limiteSilencio {
                log("SILENCIO \(Int(self.limiteSilencio))s, parando")
                Task {
                    await self.stop()
                    let min = Int(self.limiteSilencio / 60)
                    notificar("Gravação salva", "Parou após \(min) min sem som. Arquivo em GRAVACOES.")
                    exit(0)
                }
            }
        }
        t.resume()
        timer = t
    }

    /// Cria a captura (sistema + microfone) com a configuração atual e começa a receber áudio.
    func abrirCaptura() async throws {
        let s = SCStream(filter: filtro, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: fila)
        try s.addStreamOutput(self, type: .microphone, sampleHandlerQueue: fila)
        try await s.startCapture()
        stream = s
        ultimoBufferMic = Date()
    }

    /// Fecha a captura atual e abre outra com o microfone pedido. Os arquivos continuam os mesmos;
    /// se o escritor não aceitar o formato novo do microfone, a lógica de segmentos abre um arquivo novo.
    func reabrirCaptura(motivo: String, mic: AVCaptureDevice?) async {
        if trocando || parando { return }
        trocando = true
        defer { trocando = false }
        let antes = nomeMic
        if let mic { cfg.microphoneCaptureDeviceID = mic.uniqueID; nomeMic = mic.localizedName; idMic = mic.uniqueID }
        else { cfg.microphoneCaptureDeviceID = nil; nomeMic = "padrão"; idMic = nil }
        try? await stream.stopCapture()
        for tentativa in 1...5 {
            if parando { return }
            do {
                try await abrirCaptura()
                falhasSeguidas = 0
                log("TROCA_MIC \(antes) -> \(nomeMic) (\(motivo))")
                if antes != nomeMic { notificar("Gravação continua", "Microfone agora: \(nomeMic)") }
                return
            } catch {
                log("ERRO ao reabrir captura (tentativa \(tentativa)): \(error.localizedDescription)")
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        log("ERRO captura não voltou após 5 tentativas, salvando o que foi gravado")
        await stop()
        notificar("Gravação parou", "O microfone mudou e a captura não voltou. Arquivo salvo em GRAVACOES.")
        exit(2)
    }

    /// A cada 5 s: se o microfone preferido mudou (fone conectou ou saiu) ou se o microfone parou de
    /// mandar áudio, reabre a captura com o microfone certo.
    func conferirMicrofone() {
        if trocando || parando { return }
        // Só para teste: GRAVAFONE_TESTE_TROCA=N força ir para o microfone do Mac após N s.
        if let n = Int(ProcessInfo.processInfo.environment["GRAVAFONE_TESTE_TROCA"] ?? ""), segundosGravando == n {
            let mics = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
                                                        mediaType: .audio, position: .unspecified).devices
            let mac = mics.first(where: { $0.localizedName.localizedCaseInsensitiveContains("MacBook") })
            Task { await reabrirCaptura(motivo: "teste", mic: mac) }
            return
        }
        if ProcessInfo.processInfo.environment["GRAVAFONE_TESTE_TROCA"] != nil, segundosGravando < 60 { return }
        let desejado = escolherMicrofone()
        if desejado?.uniqueID != idMic {
            Task { await reabrirCaptura(motivo: "microfone preferido mudou", mic: desejado) }
        } else if Date().timeIntervalSince(ultimoBufferMic) > 15 {
            Task { await reabrirCaptura(motivo: "microfone sem áudio há 15 s", mic: desejado) }
        }
    }

    func stream(_ s: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sb.isValid, !parando, type == .audio || type == .microphone else { return }
        if type == .microphone { ultimoBufferMic = Date() }
        let pts = sb.presentationTimeStamp
        if inicio == nil { inicio = pts }
        if writer == nil || writer.status != .writing {
            if let w = writer {
                log("ERRO_ESCRITA segmento \(segmentos.count): \(w.error?.localizedDescription ?? "desconhecido") | abrindo segmento novo")
            }
            novoSegmento(pts)
        }
        guard let inicio, pts >= inicio else { return }
        let limiar = type == .microphone ? LIMIAR_MIC_DB : LIMIAR_SISTEMA_DB
        let db = nivelDB(sb)
        if type == .microphone { picoMic = max(picoMic, db) } else { picoSistema = max(picoSistema, db) }
        if db > limiar { ultimoSom = Date(); ultimoSomPTS = pts }
        ultimoPTS = pts
        let entrada = type == .microphone ? inMic! : inSistema!
        if entrada.isReadyForMoreMediaData { entrada.append(sb) }
        // Só para teste: GRAVAFONE_TESTE_FALHA=N derruba o escritor após N s, para conferir que a gravação continua.
        if let n = Double(ProcessInfo.processInfo.environment["GRAVAFONE_TESTE_FALHA"] ?? ""), type == .audio {
            if bufferTeste == nil { bufferTeste = sb }
            if !falhaTesteFeita, CMTimeGetSeconds(CMTimeSubtract(pts, inicio)) > n, let velho = bufferTeste {
                falhaTesteFeita = true
                _ = velho
                writer.cancelWriting()
                log("TESTE falha forçada, status do escritor: \(writer.status.rawValue)")
            }
        }
    }

    /// A captura caiu (ex.: o fone desconectou). Em vez de encerrar, reabre com o microfone disponível.
    func stream(_ s: SCStream, didStopWithError error: Error) {
        log("ERRO captura caiu: \(error.localizedDescription) | reabrindo")
        guard s === stream, !parando else { return }
        falhasSeguidas += 1
        if falhasSeguidas > 5 { Task { await self.stop(); exit(2) }; return }
        Task { await self.reabrirCaptura(motivo: "captura caiu", mic: escolherMicrofone()) }
    }

    /// Para a captura, fecha os arquivos brutos (2 faixas cada) e exporta a mistura de todos os segmentos.
    func stop() async {
        if parando { return }
        parando = true
        try? await stream.stopCapture()
        await withCheckedContinuation { c in fila.async { c.resume() } }
        guard let inicio, !segmentos.isEmpty else { log("VAZIO"); return }
        for seg in segmentos where seg.writer.status == .writing {
            seg.writer.inputs.forEach { $0.markAsFinished() }
            await seg.writer.finishWriting()
        }
        for (i, seg) in segmentos.enumerated() where seg.writer.status != .completed {
            log("AVISO segmento \(i + 1) não fechou (\(seg.writer.error?.localizedDescription ?? "?")); uso o que os fragmentos salvaram")
        }
        let brutos = segmentos.map(\.url)

        // Junta os segmentos numa composição, cada um na sua posição no tempo, e exporta a mistura.
        let comp = AVMutableComposition()
        var legiveis: [URL] = []
        for seg in segmentos {
            let asset = AVURLAsset(url: seg.url)
            guard let faixas = try? await asset.loadTracks(withMediaType: .audio),
                  let dur = try? await asset.load(.duration), dur > .zero else {
                log("AVISO \(seg.url.lastPathComponent) ilegível, fica guardado ao lado"); continue
            }
            legiveis.append(seg.url)
            let em = CMTimeSubtract(seg.inicio, inicio)
            for f in faixas {
                let alvo = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                try? alvo?.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: f, at: em)
            }
        }
        try? FileManager.default.removeItem(at: saida)
        func guardarBrutos(_ motivo: String) {
            if brutos.count == 1 { try? FileManager.default.moveItem(at: brutos[0], to: saida) }
            log("SALVO -> \(saida.path) (sem mistura: \(motivo); brutos: \(brutos.map(\.lastPathComponent).joined(separator: ", ")))")
        }
        guard comp.duration > .zero,
              let exp = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetAppleM4A) else {
            guardarBrutos("nada legível"); return
        }
        // Corta o silêncio do final: o arquivo termina 5 s depois do último som.
        if let fimSom = ultimoSomPTS {
            let corte = CMTimeAdd(CMTimeSubtract(fimSom, inicio), CMTime(seconds: 5, preferredTimescale: 600))
            let total = comp.duration
            if CMTimeCompare(corte, total) < 0, CMTimeGetSeconds(total) - CMTimeGetSeconds(corte) > 10 {
                exp.timeRange = CMTimeRange(start: .zero, duration: corte)
                log(String(format: "CORTE silêncio final: %.0fs removidos", CMTimeGetSeconds(total) - CMTimeGetSeconds(corte)))
            }
        }
        do {
            try await exp.export(to: saida, as: .m4a)
            legiveis.forEach { try? FileManager.default.removeItem(at: $0) }
            log("SALVO -> \(saida.path)" + (segmentos.count > 1 ? " (\(segmentos.count) segmentos juntados)" : ""))
        } catch {
            guardarBrutos(error.localizedDescription)
        }
    }
}

let args = CommandLine.arguments
let path = args.count > 1 ? args[1] : "gravacao.m4a"
let limite = args.count > 2 ? TimeInterval(args[2]) ?? 180 : 180
let g = Gravador(saida: URL(fileURLWithPath: path), limiteSilencio: limite)

signal(SIGINT, SIG_IGN)
signal(SIGTERM, SIG_IGN)
var sources: [DispatchSourceSignal] = []
for sig in [SIGINT, SIGTERM] {
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { Task { await g.stop(); exit(0) } }
    src.resume()
    sources.append(src)
}

Task {
    do { try await g.start() } catch {
        log("ERRO ao iniciar: \(error)")
        exit(1)
    }
}
dispatchMain()
