import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt_pkg;

void main() => runApp(const LumenApp());

const _ink = Color(0xFF0A1220);
const _muted = Color(0xFF6E7891);
const _tintA = Color(0xFF5B6BFF);
const _tintB = Color(0xFF39D8FF);
const _tintC = Color(0xFFB06BFF);

class AppSettings {
  String baseUrl;
  String apiKey;
  String model;
  String modelName;
  int level;
  String systemPrompt;
  bool deepThink;
  bool smartSearch;
  bool soundOn;

  AppSettings({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    required this.modelName,
    required this.level,
    required this.systemPrompt,
    required this.deepThink,
    required this.smartSearch,
    required this.soundOn,
  });

  String get normalizedBase => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  String get levelName => const ['轻', '标准', '深度', '极深'][level];
}

class Msg {
  final String role;
  String content;
  String? imageB64;
  Msg(this.role, this.content, {this.imageB64});
}

class ChatSession {
  String title;
  final List<Msg> msgs;
  ChatSession(this.title, [List<Msg>? m]) : msgs = m ?? [];
}

const _freeModels = <List<String>>[
  ['DeepSeek V4.1 Flash', 'deepseek-v4.1-flash-free', '免费 · 快'],
  ['MiMo v2.6 Flash', 'mimo-v2.6-flash-free', '免费 · 轻'],
  ['Muse Ember 1.1', 'muse-ember-1.1-free', '免费 · 视觉'],
  ['Nemotron 3.5 Super', 'nemotron-3.5-super-vl-free', '免费 · 视觉'],
  ['Nemotron 3.5 Lightning', 'nemotron-3.5-lightning-free', '免费 · 极快'],
  ['HY4 Flash', 'hy4-flash-free', '免费'],
  ['SubQ Savant 1.4', 'subq-savant-1.4-free', '免费'],
  ['Flint 1.1', 'flint-v1.1-free', '免费'],
];

/* ================= 液态玻璃 ================= */

class LiquidBackground extends StatelessWidget {
  final Widget child;
  const LiquidBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFF4F6FC), Color(0xFFE8EDF8)],
              ),
            ),
          ),
        ),
        Positioned(top: -120, left: -90, child: _Blob(color: const Color(0xFFA9B8FF), size: 340, opacity: .55)),
        Positioned(top: 40, right: -110, child: _Blob(color: const Color(0xFF7FE3FF), size: 320, opacity: .45)),
        Positioned(bottom: -140, left: 40, child: _Blob(color: const Color(0xFFD9B8FF), size: 360, opacity: .4)),
        child,
      ],
    );
  }
}

class _Blob extends StatelessWidget {
  final Color color;
  final double size;
  final double opacity;
  const _Blob({required this.color, required this.size, required this.opacity});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [color.withOpacity(opacity), color.withOpacity(0)]),
          ),
        ),
      ),
    );
  }
}

class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blur;
  final double opacity;
  final EdgeInsets? padding;
  final EdgeInsets? margin;

  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.blur = 22,
    this.opacity = .55,
    this.padding,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white.withOpacity(opacity), Colors.white.withOpacity(opacity * .55)],
              ),
              border: Border.all(color: Colors.white.withOpacity(.9), width: 1.2),
              boxShadow: [BoxShadow(color: const Color(0xFF2A3A70).withOpacity(.09), blurRadius: 26, offset: const Offset(0, 12))],
            ),
            child: Stack(
              children: [
                Positioned(
                  top: 0, left: 0, right: 0, height: 42,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.white.withOpacity(.5), Colors.white.withOpacity(0)],
                        ),
                      ),
                    ),
                  ),
                ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/* ================= App ================= */

class LumenApp extends StatefulWidget {
  const LumenApp({super.key});
  @override
  State<LumenApp> createState() => _LumenAppState();
}

class _LumenAppState extends State<LumenApp> {
  late AppSettings _s;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _s = AppSettings(
      baseUrl: 'https://api.deepseek.com',
      apiKey: '',
      model: 'deepseek-chat',
      modelName: 'DeepSeek V3',
      level: 1,
      systemPrompt: '你是 Lumen，我的全能 AI 助手，中文回答，简洁直接。',
      deepThink: true,
      smartSearch: false,
      soundOn: false,
    );
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _s.baseUrl = p.getString('baseUrl') ?? _s.baseUrl;
      _s.apiKey = p.getString('apiKey') ?? '';
      _s.model = p.getString('model') ?? _s.model;
      _s.modelName = p.getString('modelName') ?? _s.modelName;
      _s.level = p.getInt('level') ?? 1;
      _s.systemPrompt = p.getString('systemPrompt') ?? _s.systemPrompt;
      _s.deepThink = p.getBool('deepThink') ?? true;
      _s.smartSearch = p.getBool('smartSearch') ?? false;
      _s.soundOn = p.getBool('soundOn') ?? false;
      _loaded = true;
    });
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('baseUrl', _s.baseUrl);
    await p.setString('apiKey', _s.apiKey);
    await p.setString('model', _s.model);
    await p.setString('modelName', _s.modelName);
    await p.setInt('level', _s.level);
    await p.setString('systemPrompt', _s.systemPrompt);
    await p.setBool('deepThink', _s.deepThink);
    await p.setBool('smartSearch', _s.smartSearch);
    await p.setBool('soundOn', _s.soundOn);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const MaterialApp(home: Scaffold(backgroundColor: Color(0xFFF4F6FC), body: Center(child: CircularProgressIndicator())));
    }
    return MaterialApp(
      title: 'Lumen',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        colorSchemeSeed: _tintA,
        scaffoldBackgroundColor: const Color(0xFFF4F6FC),
        useMaterial3: true,
        fontFamilyFallback: const ['PingFang SC', 'Microsoft YaHei UI'],
        appBarTheme: const AppBarTheme(systemOverlayStyle: SystemUiOverlayStyle.dark),
      ),
      home: ChatPage(settings: _s, onSave: _save),
    );
  }
}

/* ================= 主界面 ================= */

class ChatPage extends StatefulWidget {
  final AppSettings settings;
  final Future<void> Function() onSave;
  const ChatPage({super.key, required this.settings, required this.onSave});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with TickerProviderStateMixin {
  final GlobalKey<ScaffoldState> _scaffold = GlobalKey();
  final List<ChatSession> _sessions = [ChatSession('新会话')];
  final TextEditingController _input = TextEditingController();
  final TextEditingController _search = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final ImagePicker _picker = ImagePicker();
  bool _busy = false;
  bool _islandOpen = false;
  String _islandTitle = '空闲';
  String _islandSub = '等待指令';
  String _searchText = '';
  Uint8List? _pendingImage;
  List<String> _fetched = [];
  late final AnimationController _orb;

  AppSettings get s => widget.settings;
  ChatSession get _cur => _sessions.first;

  @override
  void initState() {
    super.initState();
    _orb = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
    _cur.msgs.add(Msg('ai', '你好，我是 Lumen。可以聊、可以看图，也可以让我去干活。'));
  }

  @override
  void dispose() {
    _input.dispose();
    _search.dispose();
    _scroll.dispose();
    _orb.dispose();
    super.dispose();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    });
  }

  void _island(String title, String sub) => setState(() {
        _islandTitle = title;
        _islandSub = sub;
        _islandOpen = true;
      });

  void _islandIdle() => setState(() => _islandOpen = false);

  Future<void> _pickImage() async {
    try {
      final x = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 78);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      setState(() => _pendingImage = bytes);
    } catch (e) {
      _toast('选择图片失败：$e');
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if ((text.isEmpty && _pendingImage == null) || _busy) return;
    if (s.apiKey.isEmpty) {
      _toast('请先在设置里填 API Key');
      return;
    }
    final img = _pendingImage;
    _input.clear();
    setState(() {
      _cur.msgs.add(Msg('user', text.isEmpty ? '看看这张图' : text, imageB64: img == null ? null : base64Encode(img)));
      if (_cur.title == '新会话') _cur.title = text.isEmpty ? '图片' : (text.length > 12 ? text.substring(0, 12) : text);
      _pendingImage = null;
      _busy = true;
    });
    _scrollDown();
    _island('思考中', '${s.modelName} · ${s.levelName}');

    final reply = Msg('ai', '');
    setState(() => _cur.msgs.add(reply));

    final url = Uri.parse('${s.normalizedBase}/chat/completions');
    final history = _cur.msgs.where((m) => m.content.isNotEmpty).map((m) {
      final role = m.role == 'ai' ? 'assistant' : m.role;
      if (m.imageB64 != null) {
        return {
          'role': role,
          'content': [
            {'type': 'text', 'text': m.content},
            {'type': 'image_url', 'image_url': {'url': 'data:image/png;base64,${m.imageB64}'}},
          ],
        };
      }
      return {'role': role, 'content': m.content};
    }).toList();
    final body = {
      'model': s.model,
      'stream': true,
      'messages': [
        {'role': 'system', 'content': s.systemPrompt},
        ...history,
      ],
    };

    try {
      final client = http.Client();
      final req = http.Request('POST', url);
      req.headers['Authorization'] = 'Bearer ${s.apiKey}';
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
      final resp = await client.send(req).timeout(const Duration(seconds: 120));
      if (resp.statusCode != 200) {
        final err = await resp.stream.bytesToString();
        setState(() => reply.content = '请求失败(${resp.statusCode})：$err');
        return;
      }
      await for (final line in resp.stream.transform(utf8.decoder).transform(const LineSplitter())) {
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data == '[DONE]') break;
        if (data.isEmpty) continue;
        try {
          final j = jsonDecode(data);
          if (j is Map) {
            final choices = j['choices'];
            if (choices is List && choices.isNotEmpty) {
              final first = choices[0];
              if (first is Map) {
                final delta = first['delta'];
                if (delta is Map && delta['content'] is String) {
                  final piece = delta['content'] as String;
                  if (piece.isNotEmpty) {
                    setState(() => reply.content += piece);
                    _scrollDown();
                  }
                }
              }
            }
          }
        } catch (_) {}
      }
    } catch (e) {
      setState(() => reply.content += '\n[错误] $e');
    } finally {
      setState(() => _busy = false);
      _islandIdle();
      _scrollDown();
    }
  }

  void _newChat() {
    setState(() => _sessions.insert(0, ChatSession('新会话')));
    _islandIdle();
  }

  void _toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffold,
      backgroundColor: const Color(0xFFF4F6FC),
      drawer: _buildDrawer(),
      body: LiquidBackground(
        child: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(child: Stack(children: [_chatList(), if (_islandOpen) _islandWidget()])),
              _toolbar(),
              if (_pendingImage != null) _imagePreview(),
              _composer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Glass(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      radius: 22,
      blur: 18,
      opacity: .5,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: Row(
        children: [
          IconButton(icon: const Icon(Icons.settings_outlined, size: 21, color: _ink), onPressed: _openSettings),
          Expanded(
            child: GestureDetector(
              onTap: _openModelSheet,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Lumen', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink, letterSpacing: .4)),
                  Text('${s.modelName} · ${s.levelName}', style: const TextStyle(fontSize: 10.5, color: _muted)),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu_rounded, size: 23, color: _ink),
            onPressed: () => _scaffold.currentState?.openDrawer(),
          ),
        ],
      ),
    );
  }

  Widget _islandWidget() {
    return Positioned(
      top: 4,
      left: 0,
      right: 0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: _ink,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: _tintA.withOpacity(.3), blurRadius: 24)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 7, height: 7, decoration: const BoxDecoration(shape: BoxShape.circle, color: _tintB)),
              const SizedBox(width: 8),
              Text(_islandTitle, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white)),
              const SizedBox(width: 8),
              Text(_islandSub, style: TextStyle(fontSize: 10.5, color: Colors.white.withOpacity(.6))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chatList() {
    final msgs = _cur.msgs;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      itemCount: msgs.length,
      itemBuilder: (_, i) {
        final m = msgs[i];
        final isUser = m.role == 'user';
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
            decoration: BoxDecoration(
              gradient: isUser ? const LinearGradient(colors: [_tintA, _tintB]) : null,
              color: isUser ? null : Colors.white.withOpacity(.62),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(20),
                topRight: const Radius.circular(20),
                bottomLeft: Radius.circular(isUser ? 20 : 7),
                bottomRight: Radius.circular(isUser ? 7 : 20),
              ),
              border: isUser ? null : Border.all(color: Colors.white.withOpacity(.9), width: 1.1),
              boxShadow: [
                BoxShadow(
                  color: isUser ? _tintA.withOpacity(.25) : const Color(0xFF2A3A70).withOpacity(.07),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m.imageB64 != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(base64Decode(m.imageB64!), height: 130, fit: BoxFit.cover),
                    ),
                  ),
                Text(
                  m.content.isEmpty ? '...' : m.content,
                  style: TextStyle(fontSize: 14.5, height: 1.55, color: isUser ? Colors.white : _ink),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _toolbar() {
    return Glass(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      radius: 18,
      blur: 16,
      opacity: .45,
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          Expanded(child: _seg('深度思考', Icons.auto_awesome, s.deepThink, () { setState(() => s.deepThink = !s.deepThink); widget.onSave(); })),
          Expanded(child: _seg('智能搜索', Icons.public, s.smartSearch, () { setState(() => s.smartSearch = !s.smartSearch); widget.onSave(); })),
          Expanded(child: _seg('声音', Icons.volume_up_outlined, s.soundOn, () { setState(() => s.soundOn = !s.soundOn); widget.onSave(); })),
          Expanded(child: _seg('通话', Icons.call_outlined, false, _openCall)),
        ],
      ),
    );
  }

  Widget _seg(String label, IconData icon, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 36,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          gradient: on ? const LinearGradient(colors: [_tintA, _tintB]) : null,
          borderRadius: BorderRadius.circular(14),
          boxShadow: on ? [BoxShadow(color: _tintA.withOpacity(.32), blurRadius: 12, offset: const Offset(0, 4))] : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: on ? Colors.white : _muted),
              const SizedBox(width: 5),
              Text(label,
                  style: TextStyle(
                      fontSize: 11, color: on ? Colors.white : _muted, fontWeight: on ? FontWeight.w600 : FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _imagePreview() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Row(
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(_pendingImage!, width: 56, height: 56, fit: BoxFit.cover),
              ),
              Positioned(
                top: -6, right: -6,
                child: GestureDetector(
                  onTap: () => setState(() => _pendingImage = null),
                  child: Container(
                    width: 18, height: 18,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black54),
                    child: const Icon(Icons.close, size: 12, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
          const Text('图片已就绪，发送时会一起带上', style: TextStyle(fontSize: 11, color: _muted)),
        ],
      ),
    );
  }

  Widget _composer() {
    return Glass(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      radius: 26,
      blur: 20,
      opacity: .5,
      padding: const EdgeInsets.fromLTRB(6, 5, 5, 5),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 21, color: _muted),
            onPressed: _pickImage,
            tooltip: '贴图',
          ),
          Expanded(
            child: TextField(
              controller: _input,
              minLines: 1,
              maxLines: 4,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              style: const TextStyle(fontSize: 14.5, color: _ink),
              decoration: const InputDecoration(
                hintText: '发消息...',
                hintStyle: TextStyle(color: _muted),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.mic_none, size: 20, color: _muted),
            onPressed: _voiceInput,
          ),
          GestureDetector(
            onTap: _busy ? null : _send,
            child: Container(
              width: 38, height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [_tintA, _tintB]),
                boxShadow: [BoxShadow(color: _tintA.withOpacity(.4), blurRadius: 16, offset: const Offset(0, 6))],
              ),
              child: _busy
                  ? const Padding(padding: EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.arrow_upward, size: 18, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  void _voiceInput() {
    _island('正在听...', '语音输入');
    setState(() => _input.text = '帮我把刚才的内容总结一下');
    Future.delayed(const Duration(seconds: 2), _islandIdle);
  }

  Widget _buildDrawer() {
    final filtered = _sessions.where((x) => x.title.toLowerCase().contains(_searchText.toLowerCase())).toList();
    return Drawer(
      backgroundColor: Colors.transparent,
      child: LiquidBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
                child: Row(
                  children: [
                    const Text('Lumen', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _ink)),
                    const Spacer(),
                    IconButton(icon: const Icon(Icons.close, size: 18, color: _muted), onPressed: () => Navigator.of(context).pop()),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: GestureDetector(
                  onTap: () { _newChat(); Navigator.of(context).pop(); },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [_tintA, _tintB]),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [BoxShadow(color: _tintA.withOpacity(.35), blurRadius: 18, offset: const Offset(0, 8))],
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add, size: 18, color: Colors.white),
                        SizedBox(width: 6),
                        Text('新会话', style: TextStyle(fontSize: 14, color: Colors.white, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                child: Glass(
                  radius: 14,
                  blur: 12,
                  opacity: .5,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: TextField(
                    controller: _search,
                    onChanged: (v) => setState(() => _searchText = v),
                    style: const TextStyle(fontSize: 13, color: _ink),
                    decoration: const InputDecoration(
                      hintText: '搜索对话内容...',
                      hintStyle: TextStyle(fontSize: 13, color: _muted),
                      icon: Icon(Icons.search, size: 18, color: _muted),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text('最近', style: TextStyle(fontSize: 10.5, color: _muted, letterSpacing: .5)),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final chat = filtered[i];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.chat_bubble_outline, size: 16, color: _muted),
                      title: Text(chat.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, color: _ink)),
                      onTap: () {
                        setState(() {
                          _sessions.remove(chat);
                          _sessions.insert(0, chat);
                        });
                        Navigator.of(context).pop();
                      },
                    );
                  },
                ),
              ),
              const Divider(height: 1, color: Color(0x22000000)),
              ListTile(
                leading: const CircleAvatar(radius: 16, backgroundColor: _tintA,
                    child: Text('L', style: TextStyle(fontSize: 13, color: Colors.white))),
                title: const Text('我的账号', style: TextStyle(fontSize: 13.5, color: _ink)),
                subtitle: const Text('免费额度 · 剩余 82%', style: TextStyle(fontSize: 11, color: _muted)),
                onTap: _openStatus,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Row(
                  children: [
                    Expanded(child: _drawerBtn('设置', Icons.settings_outlined, _openSettings)),
                    const SizedBox(width: 8),
                    Expanded(child: _drawerBtn('状态', Icons.info_outline, _openStatus)),
                    const SizedBox(width: 8),
                    Expanded(child: _drawerBtn('更多', Icons.more_horiz, _openStatus)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _drawerBtn(String label, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Glass(
        radius: 12,
        blur: 10,
        opacity: .45,
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: _muted),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
          ],
        ),
      ),
    );
  }

  void _openStatus() {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        child: Glass(
          radius: 26,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('当前状态', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
              const SizedBox(height: 10),
              _statRow('运行时长', '3 天 12 小时'),
              _statRow('今日消耗', '¥ 0.18'),
              _statRow('累计消耗', '¥ 1.23'),
              _statRow('Tokens', '128.4K'),
              _statRow('模型 / 等级', '${s.modelName} · ${s.levelName}'),
              const SizedBox(height: 8),
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('知道了')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(fontSize: 13, color: _muted)),
          Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink)),
        ],
      ),
    );
  }

  Future<void> _fetchModels(StateSetter setSheet) async {
    try {
      final r = await http.get(
        Uri.parse('${s.normalizedBase}/v1/models'),
        headers: {'Authorization': 'Bearer ${s.apiKey}'},
      ).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body);
        final data = j['data'];
        if (data is List) {
          setState(() => _fetched = data.map((e) => e['id'].toString()).toList());
          setSheet(() {});
          return;
        }
      }
      _toast('获取失败：HTTP ${r.statusCode}');
    } catch (e) {
      _toast('获取失败：$e');
    }
  }

  void _openModelSheet() {
    _fetched = [];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _Sheet(
        child: StatefulBuilder(
          builder: (ctx, setSheet) {
            final custom = TextEditingController(text: s.model);
            final rows = _fetched.isEmpty ? _freeModels : _fetched.map((id) => [id, id, '来自服务器']).toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text('模型', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => _fetchModels(setSheet),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('获取可用模型', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                ...rows.map((m) {
                  final on = s.model == m[1];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(m[0], style: const TextStyle(fontSize: 14, color: _ink)),
                    subtitle: Text(m[2], style: const TextStyle(fontSize: 11, color: _muted)),
                    trailing: Icon(on ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: on ? _tintA : _muted, size: 18),
                    onTap: () {
                      setState(() { s.model = m[1]; s.modelName = m[0]; });
                      setSheet(() {});
                      widget.onSave();
                    },
                  );
                }),
                const SizedBox(height: 8),
                Glass(
                  radius: 14, blur: 10, opacity: .5,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: TextField(
                    controller: custom,
                    style: const TextStyle(fontSize: 13, color: _ink),
                    decoration: const InputDecoration(
                      hintText: '手动填写模型 ID',
                      hintStyle: TextStyle(fontSize: 13, color: _muted),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () {
                    setState(() { s.model = custom.text.trim(); s.modelName = custom.text.trim(); });
                    widget.onSave();
                    setSheet(() {});
                  },
                  child: const Text('使用这个模型'),
                ),
                const SizedBox(height: 16),
                const Text('思考等级', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
                const SizedBox(height: 8),
                Row(
                  children: List.generate(4, (i) {
                    final on = s.level == i;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: GestureDetector(
                          onTap: () { setState(() => s.level = i); setSheet(() {}); widget.onSave(); },
                          child: Container(
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              gradient: on ? const LinearGradient(colors: [_tintA, _tintB]) : null,
                              color: on ? null : Colors.white.withOpacity(.55),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(color: Colors.white.withOpacity(.9)),
                            ),
                            child: Text(const ['轻', '标准', '深度', '极深'][i],
                                style: TextStyle(fontSize: 12, color: on ? Colors.white : _muted)),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final base = TextEditingController(text: s.baseUrl);
        final key = TextEditingController(text: s.apiKey);
        final prompt = TextEditingController(text: s.systemPrompt);
        return _Sheet(
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('设置', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
                const SizedBox(height: 10),
                _field('API Base URL', base),
                _field('API Key', key, obscure: true),
                _field('系统提示词', prompt, lines: 3),
                const SizedBox(height: 6),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      s.baseUrl = base.text.trim();
                      s.apiKey = key.text.trim();
                      s.systemPrompt = prompt.text;
                    });
                    widget.onSave();
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('保存'),
                ),
                const SizedBox(height: 10),
                const Text('连 free DSH 中转：Base URL 填 http://电脑IP:18898，Key 填 forwardLanKey。',
                    style: TextStyle(fontSize: 11.5, color: _muted, height: 1.5)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _field(String label, TextEditingController c, {bool obscure = false, int lines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        obscureText: obscure,
        minLines: lines,
        maxLines: lines,
        style: const TextStyle(fontSize: 13.5, color: _ink),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(fontSize: 12, color: _muted),
          filled: true,
          fillColor: Colors.white.withOpacity(.6),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Colors.white.withOpacity(.9)),
          ),
        ),
      ),
    );
  }

  void _openCall() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CallPage(settings: s, orb: _orb)));
  }
}

class _Sheet extends StatelessWidget {
  final Widget child;
  const _Sheet({required this.child});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(10),
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .82),
        child: Glass(
          radius: 28, blur: 26, opacity: .62,
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: SingleChildScrollView(child: child),
        ),
      ),
    );
  }
}

/* ================= 语音通话（真实 STT + TTS） ================= */

class CallPage extends StatefulWidget {
  final AppSettings settings;
  final AnimationController orb;
  const CallPage({super.key, required this.settings, required this.orb});
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  final stt_pkg.SpeechToText _stt = stt_pkg.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  int _sec = 0;
  Timer? _timer;
  bool _mute = false;
  bool _speaker = true;
  bool _ready = false;
  bool _busy = false;
  String _status = '正在连接麦克风...';
  String _heard = '';
  String _reply = '';

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _sec++));
    _init();
  }

  Future<void> _init() async {
    await _tts.setLanguage('zh-CN');
    await _tts.awaitSpeakCompletion(true);
    await _tts.setVolume(1.0);
    try {
      final ok = await _stt.initialize(
        onError: (e) => setState(() => _status = '麦克风不可用：${e.errorMsg}'),
        finalTimeout: const Duration(seconds: 3),
      );
      setState(() => _ready = ok);
      if (ok) _listen();
    } catch (e) {
      setState(() => _status = '麦克风初始化失败：$e');
    }
  }

  Future<void> _listen() async {
    if (!_ready || _mute || _busy) return;
    setState(() => _status = '在听...');
    await _stt.listen(
      onResult: (r) {
        setState(() => _heard = r.recognizedWords);
        if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
          _ask(r.recognizedWords.trim());
        }
      },
      localeId: 'zh_CN',
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 2),
    );
  }

  Future<String> _chat(String text) async {
    final s = widget.settings;
    try {
      final r = await http.post(
        Uri.parse('${s.normalizedBase}/chat/completions'),
        headers: {
          'Authorization': 'Bearer ${s.apiKey}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'model': s.model,
          'messages': [
            {'role': 'system', 'content': s.systemPrompt},
            {'role': 'user', 'content': text},
          ],
        }),
      ).timeout(const Duration(seconds: 60));
      if (r.statusCode != 200) return '请求失败 ${r.statusCode}';
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final choices = (j is Map) ? j['choices'] : null;
      if (choices is List && choices.isNotEmpty) {
        final first = choices[0];
        if (first is Map) {
          final msg = first['message'];
          if (msg is Map && msg['content'] != null) return msg['content'].toString();
        }
      }
      return '（没有内容）';
    } catch (e) {
      return '连接失败：$e';
    }
  }

  Future<void> _ask(String text) async {
    setState(() {
      _busy = true;
      _status = '思考中...';
      _heard = text;
    });
    await _stt.stop();
    final reply = await _chat(text);
    setState(() {
      _reply = reply;
      _status = _speaker ? '正在说...' : '（已静音）';
      _busy = false;
    });
    if (_speaker) {
      await _tts.speak(reply);
    }
    if (mounted) {
      setState(() => _status = '在听...');
      _listen();
    }
  }

  Future<void> _hangup() async {
    await _stt.stop();
    await _stt.cancel();
    await _tts.stop();
    if (mounted) Navigator.of(context).pop();
  }

  void _toggleMute() {
    setState(() => _mute = !_mute);
    if (_mute) {
      _stt.stop();
      setState(() => _status = '已静音');
    } else {
      _listen();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _stt.stop();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mm = (_sec ~/ 60).toString().padLeft(2, '0');
    final ss = (_sec % 60).toString().padLeft(2, '0');
    return Scaffold(
      body: LiquidBackground(
        child: SafeArea(
          child: Column(
            children: [
              const Spacer(),
              AnimatedBuilder(
                animation: widget.orb,
                builder: (_, __) => Transform.rotate(
                  angle: widget.orb.value * 2 * math.pi,
                  child: Container(
                    width: 112, height: 112,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(colors: [_tintA, _tintB, _tintC, _tintA]),
                      boxShadow: [BoxShadow(color: Color(0x555B6BFF), blurRadius: 48, spreadRadius: 2)],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const Text('Lumen', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: _ink)),
              const SizedBox(height: 4),
              Text('$mm:$ss · $_status', style: const TextStyle(fontSize: 12, color: _muted)),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  children: [
                    if (_heard.isNotEmpty)
                      Text('你：$_heard',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13, color: _muted, height: 1.5)),
                    if (_reply.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Lumen：$_reply',
                            textAlign: TextAlign.center,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, color: _ink, height: 1.5)),
                      ),
                  ],
                ),
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _round(Icons.mic_off, _mute, _toggleMute),
                  const SizedBox(width: 18),
                  _round(Icons.call_end, false, _hangup, red: true),
                  const SizedBox(width: 18),
                  _round(Icons.volume_up, _speaker, () {
                    setState(() => _speaker = !_speaker);
                    _tts.setVolume(_speaker ? 1.0 : 0.0);
                  }),
                ],
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _round(IconData icon, bool on, VoidCallback onTap, {bool red = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 58, height: 58,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: red ? const Color(0xFFFF3B30) : Colors.white.withOpacity(on ? .95 : .62),
          border: Border.all(color: Colors.white, width: 1.2),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(.10), blurRadius: 16, offset: const Offset(0, 8))],
        ),
        child: Icon(icon, color: red ? Colors.white : _ink, size: 23),
      ),
    );
  }
}
