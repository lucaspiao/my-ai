import SwiftUI
import Foundation
import UIKit
import AVFoundation

/// 静音音频保活：让 App 切到后台后仍能继续收完回复（侧载 App 可用，上架会被拒，但我们不上架）
final class KeepAlive {
    static let shared = KeepAlive()
    private var player: AVAudioPlayer?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try s.setActive(true)
            player = try AVAudioPlayer(data: Self.silentWAV())
            player?.numberOfLoops = -1
            player?.volume = 0
            player?.play()
        } catch {
            started = false
        }
    }

    private static func silentWAV() -> Data {
        let sampleRate = 8000
        let samples = 1600                 // 0.2 秒
        let dataSize = samples             // 8-bit mono
        var d = Data()
        func le32(_ v: Int) { var x = UInt32(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func le16(_ v: Int) { var x = UInt16(v).littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); le32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); le32(16); le16(1); le16(1)
        le32(sampleRate); le32(sampleRate); le16(1); le16(8)
        d.append(contentsOf: Array("data".utf8)); le32(dataSize)
        d.append(Data(repeating: 128, count: dataSize))   // 8-bit 静音中值 128
        return d
    }
}

@main
struct LumenApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ChatView()
                .environmentObject(model)
                .preferredColorScheme(.light)
        }
    }
}

struct ChatMessage: Identifiable, Equatable, Codable {
    var id = UUID()
    var role: String        // "user" / "assistant"
    var text: String
    var image: Data?
}

struct ChatSession: Identifiable, Codable {
    var id = UUID()
    var title: String
    var messages: [ChatMessage] = []
}

@MainActor
final class AppModel: ObservableObject {
    @Published var baseUrl: String { didSet { store() } }
    @Published var apiKey: String { didSet { store() } }
    @Published var model: String { didSet { store() } }
    @Published var modelName: String { didSet { store() } }
    @Published var level: Int { didSet { store() } }
    @Published var systemPrompt: String { didSet { store() } }
    @Published var deepThink: Bool { didSet { store() } }
    @Published var smartSearch: Bool { didSet { store() } }
    @Published var soundOn: Bool { didSet { store() } }

    // 本机不可用时自动切换的云端配置
    @Published var autoFallback: Bool { didSet { store() } }
    @Published var fallbackBase: String { didSet { store() } }
    @Published var fallbackKey: String { didSet { store() } }
    @Published var fallbackModel: String { didSet { store() } }
    @Published var fallbackName: String { didSet { store() } }

    @Published var sessions: [ChatSession] = [ChatSession(title: "新会话")]
    @Published var busy = false
    @Published var islandOpen = false
    @Published var islandTitle = "空闲"
    @Published var islandSub = "等待指令"

    let levelNames = ["轻", "标准", "深度", "极深"]
    private let sessionsURL: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("lumen_sessions.json")

    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    /// 申请后台执行时间，避免 App 切到后台后请求被系统掐断
    func beginBackground() {
        endBackground()
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "lumen.reply") { [weak self] in
            self?.endBackground()
        }
    }

    func endBackground() {
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }
    var levelName: String { levelNames[max(0, min(level, 3))] }

    init() {
        let d = UserDefaults.standard
        baseUrl = d.string(forKey: "baseUrl") ?? "https://ai.chatboxai.app/v1"
        apiKey = d.string(forKey: "apiKey") ?? ""
        model = d.string(forKey: "model") ?? "deepseek-v4-flash-vision"
        modelName = d.string(forKey: "modelName") ?? "DeepSeek V4 Flash（直连）"
        level = (d.object(forKey: "level") as? Int) ?? 1
        systemPrompt = d.string(forKey: "systemPrompt") ?? "你是 Lumen，我的全能 AI 助手。中文回答，简洁直接，不废话。"
        deepThink = (d.object(forKey: "deepThink") as? Bool) ?? true
        smartSearch = (d.object(forKey: "smartSearch") as? Bool) ?? false
        soundOn = (d.object(forKey: "soundOn") as? Bool) ?? false
        autoFallback = (d.object(forKey: "autoFallback") as? Bool) ?? true
        fallbackBase = d.string(forKey: "fallbackBase") ?? "https://api.deepseek.com"
        fallbackKey = d.string(forKey: "fallbackKey") ?? ""
        fallbackModel = d.string(forKey: "fallbackModel") ?? "deepseek-chat"
        fallbackName = d.string(forKey: "fallbackName") ?? "DeepSeek V3"

        sessions = loadSessions()
        KeepAlive.shared.start()
    }

    private func loadSessions() -> [ChatSession] {
        guard let data = try? Data(contentsOf: sessionsURL),
              let list = try? JSONDecoder().decode([ChatSession].self, from: data),
              !list.isEmpty else {
            return [ChatSession(title: "新会话")]
        }
        return list
    }

    func saveSessions() {
        if let data = try? JSONEncoder().encode(sessions) {
            try? data.write(to: sessionsURL, options: .atomic)
        }
    }

    private func store() {
        let d = UserDefaults.standard
        d.set(baseUrl, forKey: "baseUrl")
        d.set(apiKey, forKey: "apiKey")
        d.set(model, forKey: "model")
        d.set(modelName, forKey: "modelName")
        d.set(level, forKey: "level")
        d.set(systemPrompt, forKey: "systemPrompt")
        d.set(deepThink, forKey: "deepThink")
        d.set(smartSearch, forKey: "smartSearch")
        d.set(soundOn, forKey: "soundOn")
        d.set(autoFallback, forKey: "autoFallback")
        d.set(fallbackBase, forKey: "fallbackBase")
        d.set(fallbackKey, forKey: "fallbackKey")
        d.set(fallbackModel, forKey: "fallbackModel")
        d.set(fallbackName, forKey: "fallbackName")
    }

    var active: ChatSession {
        get { sessions[0] }
        set { sessions[0] = newValue }
    }

    var trimmedBase: String {
        var b = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    func island(_ title: String, _ sub: String) {
        islandTitle = title
        islandSub = sub
        islandOpen = true
    }

    func islandIdle() {
        islandOpen = false
        islandTitle = "空闲"
    }

    func newChat() {
        guard !busy else { return }
        sessions.insert(ChatSession(title: "新会话"), at: 0)
        islandIdle()
        saveSessions()
    }

    func select(_ session: ChatSession) {
        guard !busy else { return }
        guard let i = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        let s = sessions.remove(at: i)
        sessions.insert(s, at: 0)
        saveSessions()
    }

    func send(_ text: String, image: Data?) async {
        guard !busy else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let userText = body.isEmpty ? "看看这张图" : body

        active.messages.append(ChatMessage(role: "user", text: userText, image: image))
        if active.title == "新会话" {
            active.title = userText.count > 12 ? String(userText.prefix(12)) : userText
        }
        active.messages.append(ChatMessage(role: "assistant", text: ""))
        let replyIndex = active.messages.count - 1
        busy = true
        beginBackground()
        island("思考中", "\(modelName) · \(levelName)")
        Island.shared.start(status: "思考中", detail: "\(modelName) · \(levelName)",
                            progress: 0.15, step: "已发送", eta: "预计 10 秒")

        defer {
            busy = false
            islandIdle()
            Island.shared.end()
            saveSessions()
            endBackground()
        }

        var msgs: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for m in active.messages where !(m.text.isEmpty && m.image == nil) {
            let role = m.role == "assistant" ? "assistant" : "user"
            if let img = m.image {
                msgs.append([
                    "role": role,
                    "content": [
                        ["type": "text", "text": m.text],
                        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(img.base64EncodedString())"]],
                    ],
                ])
            } else {
                msgs.append(["role": role, "content": m.text])
            }
        }

        var configs: [(String, String, String, String)] = []
        let hasPrimary = !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
        let hasFallback = autoFallback && !fallbackKey.trimmingCharacters(in: .whitespaces).isEmpty

        var primaryAlive = hasPrimary
        if hasPrimary && hasFallback && isLocalBase(trimmedBase) {
            // 本机地址：2 秒探活，电脑关机时直接走云端，避免等 3 分钟超时
            primaryAlive = await probe(base: trimmedBase, key: apiKey)
            if !primaryAlive {
                island("本机离线", "已切云端")
                Island.shared.update(status: "本机离线", detail: fallbackName,
                                     progress: 0.25, step: "切换云端", eta: "预计 10 秒")
            }
        }

        if primaryAlive {
            configs.append((trimmedBase, apiKey, model, modelName))
        }
        if hasFallback {
            configs.append((fallbackBase, fallbackKey, fallbackModel, fallbackName))
        }
        if configs.isEmpty {
            if replyIndex < active.messages.count {
                active.messages[replyIndex].text = "请先在设置里填 API Key，或配置一个云端备用。"
            }
            return
        }

        var lastError: Error?
        for (idx, cfg) in configs.enumerated() {
            if idx > 0 {
                if replyIndex < active.messages.count {
                    active.messages[replyIndex].text = "（本机不可用，已切换云端…）\n"
                }
                island("已切云端", cfg.3)
                Island.shared.update(status: "已切云端", detail: cfg.3,
                                     progress: 0.3, step: "云端重试", eta: "预计 10 秒")
            }
            do {
                try await streamReply(base: cfg.0, key: cfg.1, model: cfg.2,
                                      modelName: cfg.3, msgs: msgs, replyIndex: replyIndex)
                return
            } catch {
                lastError = error
            }
        }
        setError(replyIndex, lastError ?? URLError(.unknown))
    }

    private func setError(_ replyIndex: Int, _ error: Error) {
        let ns = error as NSError
        if ns.domain == "LumenHTTP" {
            if replyIndex < active.messages.count {
                let cur = active.messages[replyIndex].text
                active.messages[replyIndex].text = cur.isEmpty ? "[错误] \(ns.localizedDescription)" : cur + "\n[错误] \(ns.localizedDescription)"
            }
            return
        }
        let hint: String
        switch ns.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
            hint = "网络连接失败：确认手机和电脑在同一个 Wi-Fi，或云端 Base URL 是否正确。"
        case NSURLErrorTimedOut:
            hint = "请求超时：模型可能被限流，换一个模型或稍后再试。"
        case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
            hint = "连不上服务器：检查 Base URL、端口和网络。"
        default:
            hint = error.localizedDescription
        }
        if replyIndex < active.messages.count {
            let cur = active.messages[replyIndex].text
            active.messages[replyIndex].text = cur.isEmpty ? "[错误] \(hint)" : cur + "\n[错误] \(hint)"
        }
    }

    private func streamReply(base: String, key: String, model: String, modelName: String,
                             msgs: [[String: Any]], replyIndex: Int) async throws {
        guard let url = URL(string: base + "/chat/completions") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 180
        req.setValue("Bearer \(key.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = ["model": model, "stream": true, "messages": msgs]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            var err = ""
            for try await line in bytes.lines { err += line }
            throw NSError(domain: "LumenHTTP", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "请求失败(\(http.statusCode))：\(err.prefix(400))"])
        }
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let chunk = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if chunk == "[DONE]" { break }
            guard let cd = chunk.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: cd) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let delta = first["delta"] as? [String: Any],
                  let piece = delta["content"] as? String,
                  !piece.isEmpty else { continue }
            if replyIndex < active.messages.count {
                if active.messages[replyIndex].text.isEmpty {
                    Island.shared.update(status: "回答中", detail: modelName,
                                         progress: 0.6, step: "接收回答", eta: "即将完成")
                }
                active.messages[replyIndex].text += piece
            }
        }
        if replyIndex < active.messages.count, active.messages[replyIndex].text.isEmpty {
            active.messages[replyIndex].text = "（模型没有返回内容，换一个模型或稍后再试）"
        }
    }

    func chatOnce(_ text: String) async -> String {
        var order: [(String, String, String)] = []
        let hasPrimary = !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
        let hasFallback = autoFallback && !fallbackKey.trimmingCharacters(in: .whitespaces).isEmpty
        var primaryAlive = hasPrimary
        if hasPrimary && hasFallback && isLocalBase(trimmedBase) {
            primaryAlive = await probe(base: trimmedBase, key: apiKey)
        }
        if primaryAlive { order.append((trimmedBase, apiKey, model)) }
        if hasFallback { order.append((fallbackBase, fallbackKey, fallbackModel)) }
        for cfg in order {
            if let r = await chatOnceWith(base: cfg.0, key: cfg.1, model: cfg.2, text: text) { return r }
        }
        return "连接失败：本机和云端都不可用"
    }

    private func chatOnceWith(base: String, key: String, model: String, text: String) async -> String? {
        guard let url = URL(string: base + "/chat/completions") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text],
            ],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        req.httpBody = data
        do {
            let (respData, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { return nil }
            if let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
               let choices = obj["choices"] as? [[String: Any]],
               let first = choices.first,
               let msg = first["message"] as? [String: Any],
               let content = msg["content"] as? String {
                return content
            }
            return nil
        } catch {
            return nil
        }
    }

    private func isLocalBase(_ s: String) -> Bool {
        let b = s.lowercased()
        return b.contains("127.0.0.1") || b.contains("localhost") || b.contains("192.168.")
            || b.contains("10.") || b.contains("172.16.") || b.contains("172.17.")
    }

    private func probe(base: String, key: String) async -> Bool {
        guard let url = URL(string: base + "/v1/models") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 2.5
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    let freeModels: [(String, String, String)] = [
        ("DeepSeek V4.1 Flash", "deepseek-v4.1-flash-free", "免费 · 快"),
        ("MiMo v2.6 Flash", "mimo-v2.6-flash-free", "免费 · 轻"),
        ("Muse Ember 1.1", "muse-ember-1.1-free", "免费 · 视觉"),
        ("Nemotron 3.5 Super", "nemotron-3.5-super-vl-free", "免费 · 视觉"),
        ("Nemotron 3.5 Lightning", "nemotron-3.5-lightning-free", "免费 · 极快"),
        ("HY4 Flash", "hy4-flash-free", "免费"),
        ("SubQ Savant 1.4", "subq-savant-1.4-free", "免费"),
        ("Flint 1.1", "flint-v1.1-free", "免费"),
    ]

    func fetchModels() async -> [String] {
        guard let url = URL(string: trimmedBase + "/v1/models") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = obj["data"] as? [[String: Any]] else { return [] }
            return list.compactMap { $0["id"] as? String }
        } catch {
            return []
        }
    }
}
