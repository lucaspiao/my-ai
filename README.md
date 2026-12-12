# My AI —— 属于你自己的 AI（iPhone 版）

一个最小的、可扩展的「自己的 AI」项目：

- `lib/` + `pubspec.yaml`：Flutter iPhone App（聊天界面，可自定义 API / 模型 / 人格）
- `.github/workflows/build-ipa.yml`：云端 macOS 自动打出 **unsigned .ipa**
- `server/relay.py`：你的 API **中转站**（OpenAI 兼容 + 本地缓存，减少 token 消耗）

---

## 一、拿到 .ipa（Windows 也能做）

1. 新建一个 **GitHub 仓库**（公开/私有都行），把 `my-ai/` 整个目录推进去。
2. 仓库 → **Actions** → 选 `Build iOS IPA` → **Run workflow**。
3. 等几分钟，构建完成后在运行记录底部下载 **`MyAI-unsigned-ipa`** 压缩包，里面是 `MyAI-unsigned.ipa`。

> 关键：`.ipa` 必须在 macOS 上编译，这里用 GitHub 的免费 macOS 构建机代劳。

## 二、装到 iPhone（自己签名，免费）

1. 电脑装 **Sideloadly**（Windows 版）：https://sideloadly.io
2. iPhone 连电脑，Sideloadly 里选：
   - IPA：上面下载的 `MyAI-unsigned.ipa`
   - Apple ID：你的 Apple ID（普通账号即可）
3. 点 Start，输入 Apple ID 密码，等它签完装好。
4. iPhone 设置 → 通用 → VPN与设备管理 → 信任你的开发者证书。
5. 打开 App。

> 注意：免费签名的 App **7 天过期**，过期后重签一次即可（Sideloadly 一键重装）。

## 三、配置你的 AI

App 首页 → 右上角设置：

| 项 | 填什么 |
|---|---|
| API Base URL | 官方：`https://api.deepseek.com`；或你自己的中转站：`http://电脑IP:8787` |
| API Key | 你的 key |
| 模型名 | 例如 `deepseek-chat` |
| 系统提示词 | 你的人格设定，决定它「是谁」 |

## 四、启动中转站（可省 token）

```bat
cd server
:: 编辑 run.bat 里的 UPSTREAM_KEY
run.bat
```

- App 里 Base URL 填 `http://<电脑IP>:8787`（手机和电脑同一 Wi-Fi）。
- 它会把**完全相同的非流式请求**缓存下来，重复提问直接返回，不重复计费。
- 想要更省，可在 `relay.py` 里加 prompt 压缩/裁剪逻辑。

## 五、关于「像 Manus 一样 24 小时干活 + 控制屏幕」

这部分**不能放在手机 App 里**（iOS 沙盒不允许控制别的 App 屏幕）。正确形态：

```
iPhone App(遥控器)  ──>  你的电脑/服务器(Agent 服务)  ──>  屏幕/鼠标/终端 执行任务
```

- 第一阶段（本仓库）：App = 聊天客户端。
- 第二阶段：在 `server/` 加一个 **Agent 循环**（截屏 → 模型决策 → pyautogui 点击/输入），让「你自己的一台电脑」7×24 执行任务，App 只负责下发指令和看进度。

## 六、常见问题

- **打不出 ipa？** 确认 Actions 用的是 `macos-14` runner，Flutter 版本 3.24.5。
- **安装时提示签名失败？** 换一根数据线/重新信任设备，或先用 Sideloadly 自带的「安装 AltStore」流程。
- **App 里请求失败？** 确认 Base URL 末尾没有 `/chat/completions`，且手机能访问该地址。
