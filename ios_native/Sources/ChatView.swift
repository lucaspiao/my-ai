import SwiftUI
import PhotosUI

enum SheetKind: String, Identifiable {
    case model, settings, status, automation
    var id: String { rawValue }
}

// MARK: - 背景

struct LumenBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xF4F6FC), Color(hex: 0xE6EBF8)],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(Color(hex: 0xA9B8FF).opacity(0.55)).frame(width: 340).blur(radius: 70).offset(x: -140, y: -300)
            Circle().fill(Color(hex: 0x7FE3FF).opacity(0.45)).frame(width: 320).blur(radius: 70).offset(x: 160, y: -200)
            Circle().fill(Color(hex: 0xD9B8FF).opacity(0.4)).frame(width: 360).blur(radius: 80).offset(x: -60, y: 320)
        }
        .ignoresSafeArea()
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - 原生玻璃

struct GlassBackground: ViewModifier {
    var radius: CGFloat = 24

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.75), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.06), radius: 16, y: 8)
        }
    }
}

extension View {
    func glass(radius: CGFloat = 24) -> some View {
        modifier(GlassBackground(radius: radius))
    }
}

// MARK: - 主界面

struct ChatView: View {
    @EnvironmentObject var m: AppModel

    @State private var input = ""
    @State private var showDrawer = false
    @State private var sheet: SheetKind?
    @State private var pickedImage: Data?
    @State private var photoItem: PhotosPickerItem?
    @State private var search = ""
    @State private var showCall = false

    var body: some View {
        ZStack(alignment: .leading) {
            LumenBackground()

            VStack(spacing: 6) {
                topBar
                messageList
                toolbar
                if pickedImage != nil { imagePreview }
                composer
            }

            if showDrawer {
                Color.black.opacity(0.18).ignoresSafeArea()
                    .onTapGesture { withAnimation(.easeOut(duration: 0.22)) { showDrawer = false } }
                drawer
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.easeOut(duration: 0.25), value: showDrawer)
        .sheet(item: $sheet) { kind in
            switch kind {
            case .model: ModelSheet().environmentObject(m).presentationDragIndicator(.visible)
            case .settings: SettingsSheet().environmentObject(m).presentationDragIndicator(.visible)
            case .status: StatusSheet().environmentObject(m).presentationDragIndicator(.visible)
            case .automation: AutomationSheet().environmentObject(m).presentationDragIndicator(.visible)
            }
        }
        .fullScreenCover(isPresented: $showCall) {
            CallView().environmentObject(m)
        }
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack(spacing: 6) {
            Button { sheet = .settings } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color(hex: 0x0A1220))
                    .frame(width: 40, height: 40)
            }

            Spacer()

            Button { sheet = .model } label: {
                VStack(spacing: 1) {
                    Text("Lumen").font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color(hex: 0x0A1220))
                    Text("\(m.modelName) · \(m.levelName)")
                        .font(.system(size: 10))
                        .foregroundStyle(Color(hex: 0x6E7891))
                }
            }

            Spacer()

            Button { withAnimation(.easeOut(duration: 0.25)) { showDrawer = true } } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color(hex: 0x0A1220))
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .glass(radius: 22)
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    // MARK: 消息

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(m.active.messages) { msg in
                        bubble(msg).id(msg.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .onChange(of: m.active.messages.last?.text) { _, _ in
                if let last = m.active.messages.last {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .overlay(alignment: .top) {
            if m.islandOpen { island }
        }
    }

    private var island: some View {
        HStack(spacing: 8) {
            Circle().fill(Color(hex: 0x39D8FF)).frame(width: 7, height: 7)
            Text(m.islandTitle).font(.system(size: 12.5, weight: .bold)).foregroundStyle(.white)
            Text(m.islandSub).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color(hex: 0x0A1220), in: Capsule())
        .shadow(color: Color(hex: 0x5B6BFF).opacity(0.3), radius: 20)
        .padding(.top, 6)
    }

    @ViewBuilder
    private func bubble(_ msg: ChatMessage) -> some View {
        let isUser = msg.role == "user"
        HStack {
            if isUser { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                if let data = msg.image, let ui = UIImage(data: data) {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFill()
                        .frame(maxHeight: 160)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Text(msg.text.isEmpty ? "…" : msg.text)
                    .font(.system(size: 14.5))
                    .foregroundStyle(isUser ? .white : Color(hex: 0x0A1220))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                if isUser {
                    LinearGradient(colors: [Color(hex: 0x5B6BFF), Color(hex: 0x39D8FF)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                } else {
                    Color.white.opacity(0.62)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .overlay {
                if !isUser {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 1)
                }
            }
            if !isUser { Spacer(minLength: 40) }
        }
    }

    // MARK: 工具栏

    private var toolbar: some View {
        HStack(spacing: 2) {
            seg("深度思考", "sparkles", m.deepThink) { m.deepThink.toggle() }
            seg("智能搜索", "globe", m.smartSearch) { m.smartSearch.toggle() }
            seg("声音", "speaker.wave.2", m.soundOn) { m.soundOn.toggle() }
            seg("通话", "phone", false) { showCall = true }
        }
        .padding(4)
        .glass(radius: 18)
        .padding(.horizontal, 12)
    }

    private func seg(_ title: String, _ icon: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 12, weight: .medium))
                Text(title).font(.system(size: 11, weight: on ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? .white : Color(hex: 0x6E7891))
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .background {
                if on {
                    LinearGradient(colors: [Color(hex: 0x5B6BFF), Color(hex: 0x39D8FF)],
                                   startPoint: .leading, endPoint: .trailing)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: 图片预览

    private var imagePreview: some View {
        HStack(spacing: 8) {
            if let data = pickedImage, let ui = UIImage(data: data) {
                Image(uiImage: ui).resizable().scaledToFill()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Button { pickedImage = nil } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(.white, .black.opacity(0.5))
                        }
                        .offset(x: 6, y: -6)
                    }
            }
            Text("图片已就绪，发送时会一起带上").font(.system(size: 11)).foregroundStyle(Color(hex: 0x6E7891))
            Spacer()
        }
        .padding(.horizontal, 18)
    }

    // MARK: 输入

    private var composer: some View {
        HStack(spacing: 4) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 19))
                    .foregroundStyle(Color(hex: 0x6E7891))
                    .frame(width: 38, height: 38)
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await MainActor.run { pickedImage = data }
                    }
                }
            }

            TextField("发消息…", text: $input, axis: .vertical)
                .lineLimit(1...4)
                .font(.system(size: 14.5))
                .foregroundStyle(Color(hex: 0x0A1220))
                .padding(.vertical, 8)

            Button { showCall = true } label: {
                Image(systemName: "mic").font(.system(size: 18))
                    .foregroundStyle(Color(hex: 0x6E7891))
                    .frame(width: 34, height: 38)
            }

            Button {
                send()
            } label: {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Color(hex: 0x5B6BFF), Color(hex: 0x39D8FF)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 38, height: 38)
                    if m.busy {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    }
                }
            }
            .disabled(m.busy)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .glass(radius: 24)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func send() {
        let text = input
        let img = pickedImage
        guard !(text.trimmingCharacters(in: .whitespaces).isEmpty && img == nil) else { return }
        input = ""
        pickedImage = nil
        photoItem = nil
        Task { await m.send(text, image: img) }
    }

    // MARK: 抽屉

    private var drawer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Lumen").font(.system(size: 20, weight: .bold)).foregroundStyle(Color(hex: 0x0A1220))
                Spacer()
                Button { withAnimation { showDrawer = false } } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x6E7891))
                }
            }
            .padding(.top, 8)

            Button {
                m.newChat()
                withAnimation { showDrawer = false }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("新会话")
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(LinearGradient(colors: [Color(hex: 0x5B6BFF), Color(hex: 0x39D8FF)],
                                           startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color(hex: 0x6E7891))
                TextField("搜索对话内容…", text: $search)
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.9)))

            Text("最近").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E7891))
                .padding(.top, 4)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(m.sessions.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }) { s in
                        Button {
                            m.select(s)
                            withAnimation { showDrawer = false }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "bubble.left").font(.system(size: 13))
                                    .foregroundStyle(Color(hex: 0x6E7891))
                                Text(s.title).font(.system(size: 13.5)).lineLimit(1)
                                    .foregroundStyle(Color(hex: 0x0A1220))
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            HStack(spacing: 8) {
                Circle().fill(Color(hex: 0x5B6BFF)).frame(width: 32, height: 32)
                    .overlay(Text("L").font(.system(size: 13, weight: .bold)).foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 1) {
                    Text("我的账号").font(.system(size: 13)).foregroundStyle(Color(hex: 0x0A1220))
                    Text("免费额度 · 剩余 82%").font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6E7891))
                }
                Spacer()
            }

            Button {
                withAnimation { showDrawer = false }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { sheet = .automation }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "hand.tap.fill").font(.system(size: 13))
                    Text("手机自动化").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text("Poki").font(.system(size: 10)).opacity(0.6)
                }
                .foregroundStyle(Color(hex: 0x33405C))
                .padding(.horizontal, 12).frame(height: 38)
                .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                drawerBtn("设置", "gearshape") { sheet = .settings }
                drawerBtn("状态", "info.circle") { sheet = .status }
                drawerBtn("更多", "ellipsis") { sheet = .status }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(width: 300)
        .frame(maxHeight: .infinity)
        .glass(radius: 28)
        .padding(.vertical, 8)
        .padding(.leading, 6)
        .gesture(
            DragGesture()
                .onEnded { value in
                    if value.translation.width < -40 {
                        withAnimation(.easeOut(duration: 0.22)) { showDrawer = false }
                    }
                }
        )
    }

    private func drawerBtn(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 12))
                Text(title).font(.system(size: 11.5))
            }
            .foregroundStyle(Color(hex: 0x6E7891))
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(Color.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 模型面板

struct ModelSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var fetched: [String] = []
    @State private var custom = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        Task { fetched = await m.fetchModels() }
                    } label: {
                        Label("获取可用模型", systemImage: "arrow.clockwise")
                    }
                }

                Section("模型") {
                    let rows: [(String, String, String)] = fetched.isEmpty
                        ? m.freeModels
                        : fetched.map { ($0, $0, "来自服务器") }
                    ForEach(rows, id: \.1) { row in
                        Button {
                            m.model = row.1
                            m.modelName = row.0
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.0).font(.system(size: 14)).foregroundStyle(.primary)
                                    Text(row.2).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if m.model == row.1 {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                                }
                            }
                        }
                    }
                }

                Section("手动填写") {
                    HStack {
                        TextField("模型 ID", text: $custom)
                        Button("使用") {
                            m.model = custom
                            m.modelName = custom
                        }
                    }
                }

                Section("思考等级") {
                    Picker("等级", selection: $m.level) {
                        ForEach(0..<4, id: \.self) { i in
                            Text(m.levelNames[i]).tag(i)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 设置

struct SettingsSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var testResult = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("⭐ Poki 同款直连（最快，电脑可关）") {
                        m.baseUrl = "https://ai.chatboxai.app/v1"
                        m.apiKey = ""
                        m.model = "deepseek-v4-flash-vision"
                        m.modelName = "DeepSeek V4 Flash（直连）"
                    }
                    Button("本机中转（电脑要开着，慢）") {
                        m.baseUrl = "http://192.168.18.133:18898"
                        m.model = "subq-savant-1.4-free"
                        m.modelName = "SubQ Savant 1.4"
                    }
                    Button("DeepSeek 官方（电脑可关）") {
                        m.baseUrl = "https://api.deepseek.com"
                        m.model = "deepseek-chat"
                        m.modelName = "DeepSeek V3"
                    }
                    Button("OpenRouter 免费模型（电脑可关）") {
                        m.baseUrl = "https://openrouter.ai/api/v1"
                        m.model = "deepseek/deepseek-r1:free"
                        m.modelName = "DeepSeek R1 (free)"
                    }
                    Button("Google Gemini 免费额度（电脑可关）") {
                        m.baseUrl = "https://generativelanguage.googleapis.com/v1beta/openai"
                        m.model = "gemini-2.0-flash"
                        m.modelName = "Gemini 2.0 Flash"
                    }
                } footer: {
                    Text("第一个和 Poki 里那个自定义 AI 是同一个线路，不需要电脑、不需要 Key（手机要开 VPN）。下面三个云端各需要自己的 Key。最后一个必须电脑开着。")
                }
                Section("连接") {
                    TextField("API Base URL", text: $m.baseUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API Key", text: $m.apiKey)
                }
                Section("连接自检") {
                    Button("测试连接") {
                        Task { await testConnection() }
                    }
                    if !testResult.isEmpty {
                        Text(testResult).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Toggle("本机失败时自动切云端", isOn: $m.autoFallback)
                    TextField("备用 Base URL", text: $m.fallbackBase)
                    SecureField("备用 Key", text: $m.fallbackKey)
                    TextField("备用模型 ID", text: $m.fallbackModel)
                } header: {
                    Text("云端备用")
                } footer: {
                    Text("电脑关机时，App 会自动改用这里的云端接口。建议填 DeepSeek 官方：https://api.deepseek.com + deepseek-chat。")
                }
                Section("人格") {
                    TextEditor(text: $m.systemPrompt)
                        .frame(minHeight: 90)
                }
                Section {
                    Text("free DSH 中转：Base URL 填 http://电脑IP:18898，Key 填 forwardLanKey。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func testConnection() async {
        guard let url = URL(string: m.trimmedBase + "/v1/models") else {
            testResult = "地址无效"
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("Bearer \(m.apiKey)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200 {
                let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                let n = (obj?["data"] as? [[String: Any]])?.count ?? 0
                testResult = "✅ 连接成功，服务器报告 \(n) 个模型"
            } else if code == 401 {
                testResult = "❌ 401：Key 不对"
            } else {
                testResult = "⚠️ 返回 HTTP \(code)"
            }
        } catch {
            testResult = "❌ 连接失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 状态

struct StatusSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("运行时长", value: "3 天 12 小时")
                LabeledContent("今日消耗", value: "¥ 0.18")
                LabeledContent("累计消耗", value: "¥ 1.23")
                LabeledContent("Tokens", value: "128.4K")
                LabeledContent("模型 / 等级", value: "\(m.modelName) · \(m.levelName)")
            }
            .navigationTitle("当前状态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
