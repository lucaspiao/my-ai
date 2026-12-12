import SwiftUI
import AVFoundation
import Speech

final class VoiceEngine: NSObject, ObservableObject {
    @Published var status = "准备中…"
    @Published var heard = ""
    @Published var reply = ""
    @Published var running = false

    var onFinal: ((String) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let engine = AVAudioEngine()
    private let synth = AVSpeechSynthesizer()
    private var muted = false
    private var tapInstalled = false

    func requestAuth() {
        SFSpeechRecognizer.requestAuthorization { st in
            DispatchQueue.main.async {
                guard st == .authorized else { self.status = "未授权语音识别"; return }
                AVAudioSession.sharedInstance().requestRecordPermission { ok in
                    DispatchQueue.main.async {
                        guard ok else { self.status = "未授权麦克风"; return }
                        self.startListening()
                    }
                }
            }
        }
    }

    func startListening() {
        guard !muted else { return }
        stopListening()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            request = req

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buf, _ in
                req.append(buf)
            }
            tapInstalled = true
            engine.prepare()
            try engine.start()

            status = "在听…"
            task = recognizer?.recognitionTask(with: req) { [weak self] result, error in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    DispatchQueue.main.async { self.heard = text }
                    if result.isFinal {
                        self.stopListening()
                        DispatchQueue.main.async { self.onFinal?(text) }
                    }
                }
                if error != nil {
                    self.stopListening()
                }
            }
        } catch {
            status = "麦克风启动失败：\(error.localizedDescription)"
        }
    }

    func stopListening() {
        engine.stop()
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }

    func speak(_ text: String, completion: @escaping () -> Void) {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        u.rate = 0.5
        synth.speak(u)
        let delay = max(1.4, Double(text.count) * 0.17)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            completion()
        }
    }

    func stopSpeak() { synth.stopSpeaking(at: .immediate) }

    func setMuted(_ value: Bool) {
        muted = value
        if value {
            stopListening()
            status = "已静音"
        } else {
            startListening()
        }
    }
}

struct CallView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss

    @StateObject private var voice = VoiceEngine()
    @State private var sec = 0
    @State private var timer: Timer?
    @State private var speaker = true
    @State private var spin = false

    var body: some View {
        ZStack {
            LumenBackground()

            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(AngularGradient(colors: [Color(hex: 0x5B6BFF), Color(hex: 0x39D8FF), Color(hex: 0xB06BFF), Color(hex: 0x5B6BFF)], center: .center))
                        .frame(width: 112, height: 112)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .animation(.linear(duration: 6).repeatForever(autoreverses: false), value: spin)
                        .shadow(color: Color(hex: 0x5B6BFF).opacity(0.45), radius: 36)
                }

                Text("Lumen").font(.system(size: 21, weight: .bold)).foregroundStyle(Color(hex: 0x0A1220))
                    .padding(.top, 22)
                Text(String(format: "%02d:%02d", sec / 60, sec % 60) + " · " + voice.status)
                    .font(.system(size: 12)).foregroundStyle(Color(hex: 0x6E7891))
                    .padding(.top, 4)

                VStack(spacing: 8) {
                    if !voice.heard.isEmpty {
                        Text("你：\(voice.heard)").font(.system(size: 13)).foregroundStyle(Color(hex: 0x6E7891))
                            .multilineTextAlignment(.center)
                    }
                    if !voice.reply.isEmpty {
                        Text("Lumen：\(voice.reply)").font(.system(size: 14)).foregroundStyle(Color(hex: 0x0A1220))
                            .multilineTextAlignment(.center).lineLimit(4)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 18)

                Spacer()

                HStack(spacing: 18) {
                    roundButton(icon: "mic.slash", active: false) {
                        voice.setMuted(true)
                    }
                    roundButton(icon: "phone.down.fill", active: false, red: true) {
                        voice.stopListening()
                        voice.stopSpeak()
                        dismiss()
                    }
                    roundButton(icon: speaker ? "speaker.wave.3.fill" : "speaker.slash.fill", active: speaker) {
                        speaker.toggle()
                        if !speaker { voice.stopSpeak() }
                    }
                }
                .padding(.bottom, 44)
            }
        }
        .onAppear {
            spin = true
            voice.onFinal = { text in
                guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
                    voice.startListening()
                    return
                }
                Task { await ask(text) }
            }
            voice.requestAuth()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                sec += 1
            }
        }
        .onDisappear {
            timer?.invalidate()
            voice.stopListening()
            voice.stopSpeak()
        }
    }

    private func ask(_ text: String) async {
        voice.status = "思考中…"
        let reply = await m.chatOnce(text)
        voice.reply = reply
        voice.status = speaker ? "正在说…" : "（已静音）"
        if speaker {
            voice.speak(reply) {
                voice.startListening()
            }
        } else {
            voice.startListening()
        }
    }

    private func roundButton(icon: String, active: Bool, red: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundStyle(red ? .white : Color(hex: 0x0A1220))
                .frame(width: 58, height: 58)
                .background {
                    if red {
                        Circle().fill(Color(hex: 0xFF3B30))
                    } else {
                        Circle().fill(Color.white.opacity(active ? 0.95 : 0.62))
                    }
                }
                .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
                .shadow(color: .black.opacity(0.1), radius: 14, y: 7)
        }
        .buttonStyle(.plain)
    }
}
