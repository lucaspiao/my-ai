import SwiftUI
import UIKit

// MARK: - 手机自动化（WebDriverAgent 桥接）

struct AutomationSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss

    @AppStorage("bridgeBase") private var bridge: String = "http://192.168.18.133:8766"
    @AppStorage("bridgeOn") private var bridgeOn: Bool = true

    @State private var goal = ""
    @State private var online = false
    @State private var checking = false
    @State private var shot: UIImage?
    @State private var loadingShot = false
    @State private var taskId: String?
    @State private var taskStatus = ""
    @State private var steps: [String] = []
    @State private var polling = false
    @State private var note = "未连接"

    var body: some View {
        NavigationStack {
            ZStack {
                LumenBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        statusCard
                        screenCard
                        goalCard
                        if !steps.isEmpty { logCard }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("手机自动化")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task { await check() }
        }
    }

    // MARK: 状态

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(online ? Color(hex: 0x28C76F) : Color(hex: 0xFF5A5A))
                    .frame(width: 8, height: 8)
                Text(online ? "电脑桥接在线" : "电脑桥接离线")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x0A1220))
                Spacer()
                if checking { ProgressView().scaleEffect(0.7) }
            }
            TextField("http://192.168.18.133:8766", text: $bridge)
                .font(.system(size: 11.5, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            HStack(spacing: 8) {
                smallBtn("测试连接", "bolt.horizontal") { Task { await check() } }
                smallBtn("返回主屏", "house") { Task { await post("/home") ; await refresh() } }
                smallBtn("刷新截图", "arrow.clockwise") { Task { await refresh() } }
            }
            Text(note).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E7891))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 20)
    }

    // MARK: 实时屏幕

    private var screenCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("实时屏幕").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(hex: 0x0A1220))
                Spacer()
                if loadingShot { ProgressView().scaleEffect(0.6) }
            }
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.06))
                    if let img = shot {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onEnded { v in
                                        Task { await tapOnScreen(v.location, in: geo.size, img: img) }
                                    }
                            )
                    } else {
                        Text("点「刷新截图」").font(.system(size: 11)).foregroundStyle(Color(hex: 0x6E7891))
                    }
                }
            }
            .frame(height: 400)
            HStack(spacing: 8) {
                smallBtn("上滑", "chevron.up") { Task { await gesture(up: true) } }
                smallBtn("下滑", "chevron.down") { Task { await gesture(up: false) } }
                smallBtn("返回", "chevron.left") { Task { await post("/press", ["key": "home"]); await refresh() } }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 20)
    }

    // MARK: 目标

    private var goalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("让 Lumen 操作手机").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(hex: 0x0A1220))
            TextField("例如：打开设置把亮度调到最低", text: $goal, axis: .vertical)
                .lineLimit(1...3)
                .font(.system(size: 13))
                .padding(10)
                .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack(spacing: 8) {
                Button {
                    Task { await startTask() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.system(size: 10))
                        Text(busyTask ? (taskStatus.isEmpty ? "执行中…" : taskStatus) : "开始执行")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(Color(hex: 0x5B6BFF), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busyTask || goal.isEmpty)

                Button {
                    Task { await stopTask() }
                } label: {
                    Text("停止").font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xFF5A5A))
                        .frame(width: 64, height: 40)
                        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 20)
    }

    private var busyTask: Bool { polling }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("执行记录").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(hex: 0x0A1220))
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                Text("\(i + 1). \(s)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: 0x33405C))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 20)
    }

    private func smallBtn(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11))
                Text(title).font(.system(size: 11.5))
            }
            .foregroundStyle(Color(hex: 0x33405C))
            .frame(maxWidth: .infinity).frame(height: 34)
            .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 网络

    private var base: String {
        var b = bridge.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    private func req(_ path: String, _ method: String = "GET", _ body: [String: Any]? = nil,
                     timeout: TimeInterval = 25) async throws -> (Data, Int) {
        guard let url = URL(string: base + path) else { throw URLError(.badURL) }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = timeout
        if let body = body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (d, resp) = try await URLSession.shared.data(for: r)
        return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func check() async {
        checking = true
        defer { checking = false }
        do {
            let (d, code) = try await req("/health", timeout: 6)
            let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            let wda = (j?["wda"] as? Bool) ?? false
            online = code == 200
            note = wda ? "WDA 已就绪 · 可以操作手机" : (online ? "桥接在线，但 WDA 未启动（插上数据线并运行 start_wda.bat）" : "连不上电脑，检查同一 WiFi 与防火墙")
            if online { await refresh() }
        } catch {
            online = false
            note = "连不上电脑：\(error.localizedDescription)"
        }
    }

    private func post(_ path: String, _ body: [String: Any] = [:]) async {
        do { _ = try await req(path, "POST", body) } catch { note = error.localizedDescription }
    }

    private func refresh() async {
        guard online else { return }
        loadingShot = true
        defer { loadingShot = false }
        do {
            let (d, code) = try await req("/shot", timeout: 20)
            if code == 200, let img = UIImage(data: d) { shot = img }
        } catch { note = "截图失败：\(error.localizedDescription)" }
    }

    private func tapOnScreen(_ p: CGPoint, in size: CGSize, img: UIImage) {
        let iw = img.size.width, ih = img.size.height
        guard iw > 0, ih > 0, size.width > 0, size.height > 0 else { return }
        let scale = min(size.width / iw, size.height / ih)
        let dw = iw * scale, dh = ih * scale
        let ox = (size.width - dw) / 2, oy = (size.height - dh) / 2
        let ix = (p.x - ox) / scale, iy = (p.y - oy) / scale
        guard ix >= 0, iy >= 0, ix <= iw, iy <= ih else { return }
        // 截图是设备像素，WDA 点位是逻辑点，按截图宽度推断倍率
        let sc = shotScale(iw)
        let px = Int(ix / sc), py = Int(iy / sc)
        Task {
            await post("/tap", ["x": px, "y": py])
            try? await Task.sleep(nanoseconds: 600_000_000)
            await refresh()
        }
    }

    private func shotScale(_ w: CGFloat) -> CGFloat {
        // iPhone 截图通常 3x（Pro/Max 1290、Plus 1284），SE/mini 2x（750/1125）
        if w >= 1170 { return 3 }
        if w >= 1000 { return 2.5 }
        return 2
    }

    private func gesture(up: Bool) async {
        guard let img = shot else { await refresh(); return }
        let sc = shotScale(img.size.width)
        let lw = Double(img.size.width) / Double(sc)
        let lh = Double(img.size.height) / Double(sc)
        let cx = Int(lw / 2)
        let yTop = Int(lh * 0.28)
        let yBottom = Int(lh * 0.72)
        var body: [String: Any] = ["duration": 0.3]
        body["x1"] = cx
        body["x2"] = cx
        body["y1"] = up ? yBottom : yTop
        body["y2"] = up ? yTop : yBottom
        await post("/swipe", body)
        try? await Task.sleep(nanoseconds: 700_000_000)
        await refresh()
    }

    // MARK: 任务

    private func startTask() async {
        if !online { await check() }
        guard online else { taskStatus = "电脑桥接离线"; return }
        taskId = nil
        steps = []
        taskStatus = "提交中…"
        do {
            let (d, code) = try await req("/task", "POST", ["goal": goal, "max_steps": 12])
            guard code == 200,
                  let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let id = j["id"] as? String else {
                taskStatus = "提交失败"; return
            }
            taskId = id
            taskStatus = "执行中…"
            polling = true
            await pollTask(id)
            polling = false
        } catch {
            taskStatus = "错误：\(error.localizedDescription)"
            polling = false
        }
    }

    private func pollTask(_ id: String) async {
        for _ in 0..<60 {
            do {
                let (d, _) = try await req("/task/" + id, timeout: 15)
                if let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                    let st = (j["status"] as? String) ?? ""
                    let raw = (j["steps"] as? [[String: Any]]) ?? []
                    steps = raw.map { s in
                        let a = (s["action"] as? String) ?? "?"
                        let t = (s["thought"] as? String) ?? ""
                        return "\(a) \(t.prefix(48))"
                    }
                    taskStatus = st == "done" ? "已完成" : (st == "error" ? "出错" : "执行中…(\(raw.count))")
                    if st == "done" || st == "error" || st == "max_steps" {
                        await refresh()
                        return
                    }
                }
            } catch { /* 继续轮询 */ }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }

    private func stopTask() async {
        polling = false
        taskStatus = "已停止"
        await refresh()
    }
}
