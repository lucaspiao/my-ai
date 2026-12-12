import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const LumenApp());

const _bg = Color(0xFFF2F4F8);
const _card = Colors.white;
const _ink = Color(0xFF0B1220);
const _muted = Color(0xFF7A8296);
const _line = Color(0xFFE6EAF2);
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
  Msg(this.role, this.content);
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
  ['Nemotron 3.5 Super', 'nemotron-3.5-super-vl-free', '免费 · 多模态'],
  ['Nemotron 3.5 Lightning', 'nemotron-3.5-lightning-free', '免费 · 极快'],
  ['HY4 Flash', 'hy4-flash-free', '免费'],
  ['SubQ Savant 1.4', 'subq-savant-1.4-free', '免费'],
  ['Flint 1.1', 'flint-v1.1-free', '免费'],
];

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
      return const MaterialApp(home: Scaffold(backgroundColor: _bg, body: Center(child: CircularProgressIndicator())));
    }
    return MaterialApp(
      title: 'Lumen',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        colorSchemeSeed: _tintA,
        scaffoldBackgroundColor: _bg,
        useMaterial3: true,
        fontFamilyFallback: const ['PingFang SC', 'Microsoft YaHei UI'],
        appBarTheme: const AppBarTheme(
          backgroundColor: _bg,
          elevation: 0,
          foregroundColor: _ink,
          systemOverlayStyle: SystemUiOverlayStyle.dark,
        ),
      ),
      home: ChatPage(settings: _s, onSave: _save),
    );
  }
}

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
  bool _busy = false;
  bool _islandOpen = false;
  String _islandTitle = '空闲';
  String _islandSub = '等待指令';
  String _searchText = '';
  List<String> _fetched = [];
  late final AnimationController _orb;

  AppSettings get s => widget.settings;
  ChatSession get _cur => _sessions.first;

  @override
  void initState() {
    super.initState();
    _orb = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
    _cur.msgs.add(Msg('ai', '你好，我是 Lumen。可以聊、可以查、也可以让我去干活。'));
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
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  void _island(String title, String sub) {
    setState(() {
      _islandTitle = title;
      _islandSub = sub;
      _islandOpen = true;
    });
  }

  void _islandIdle() => setState(() => _islandOpen = false);

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    if (s.apiKey.isEmpty) {
      _toast('请先在设置里填 API Key');
      return;
    }
    _input.clear();
    setState(() {
      _cur.msgs.add(Msg('user', text));
      if (_cur.title == '新会话') _cur.title = text.length > 12 ? text.substring(0, 12) : text;
      _busy = true;
    });
    _scrollDown();
    _island('思考中', '${s.modelName} · ${s.levelName}');

    final reply = Msg('ai', '');
    setState(() => _cur.msgs.add(reply));

    final url = Uri.parse('${s.normalizedBase}/chat/completions');
    final history = _cur.msgs
        .where((m) => m.content.isNotEmpty)
        .map((m) => {'role': m.role == 'ai' ? 'assistant' : m.role, 'content': m.content})
        .toList();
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
      backgroundColor: _bg,
      drawer: _buildDrawer(),
      body: SafeArea(
        child: Column(
          children: [
            _topBar(),
            Expanded(child: Stack(children: [_chatList(), if (_islandOpen) _islandWidget()])),
            _toolbar(),
            _composer(),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _line),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(.05), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.settings_outlined, size: 21, color: _ink),
            onPressed: _openSettings,
            tooltip: '设置',
          ),
          Expanded(
            child: GestureDetector(
              onTap: _openModelSheet,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Lumen', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink, letterSpacing: .3)),
                  Text('${s.modelName} · ${s.levelName}',
                      style: const TextStyle(fontSize: 10.5, color: _muted)),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu_rounded, size: 23, color: _ink),
            onPressed: () => _scaffold.currentState?.openDrawer(),
            tooltip: '菜单',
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
            boxShadow: [BoxShadow(color: _tintA.withOpacity(.28), blurRadius: 22)],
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
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      itemCount: msgs.length,
      itemBuilder: (_, i) {
        final m = msgs[i];
        final isUser = m.role == 'user';
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
            decoration: BoxDecoration(
              gradient: isUser ? const LinearGradient(colors: [_tintA, _tintB]) : null,
              color: isUser ? null : _card,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isUser ? 18 : 6),
                bottomRight: Radius.circular(isUser ? 6 : 18),
              ),
              border: isUser ? null : Border.all(color: _line),
              boxShadow: isUser ? null : [BoxShadow(color: Colors.black.withOpacity(.04), blurRadius: 12, offset: const Offset(0, 4))],
            ),
            child: Text(
              m.content.isEmpty ? '...' : m.content,
              style: TextStyle(fontSize: 14.5, height: 1.5, color: isUser ? Colors.white : _ink),
            ),
          ),
        );
      },
    );
  }

  Widget _toolbar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Row(
        children: [
          Expanded(child: _toggle('深度思考', s.deepThink, (v) { setState(() => s.deepThink = v); widget.onSave(); })),
          const SizedBox(width: 8),
          Expanded(child: _toggle('智能搜索', s.smartSearch, (v) { setState(() => s.smartSearch = v); widget.onSave(); })),
          const SizedBox(width: 8),
          Expanded(child: _toggle('声音', s.soundOn, (v) { setState(() => s.soundOn = v); widget.onSave(); })),
          const SizedBox(width: 8),
          Expanded(child: _action('语音通话', Icons.call_outlined, _openCall)),
        ],
      ),
    );
  }

  Widget _toggle(String label, bool on, ValueChanged<bool> cb) {
    return GestureDetector(
      onTap: () => cb(!on),
      child: Container(
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: on ? const LinearGradient(colors: [_tintA, _tintB]) : null,
          color: on ? null : _card,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: on ? Colors.transparent : _line),
        ),
        child: Text(label,
            maxLines: 1,
            style: TextStyle(fontSize: 11.5, color: on ? Colors.white : _muted, fontWeight: FontWeight.w500)),
      ),
    );
  }

  Widget _action(String label, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: _line),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: _tintA),
            const SizedBox(width: 4),
            Text(label, maxLines: 1, style: const TextStyle(fontSize: 11.5, color: _muted)),
          ],
        ),
      ),
    );
  }

  Widget _composer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _line),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(.05), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.attach_file, size: 19, color: _muted),
              onPressed: () => _input.text = '发送附件',
            ),
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                style: const TextStyle(fontSize: 14.5, color: _ink),
                decoration: const InputDecoration(
                  hintText: '发消息...',
                  hintStyle: TextStyle(color: _muted),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onSubmitted: (_) => _send(),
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
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [_tintA, _tintB])),
                child: _busy
                    ? const Padding(padding: EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.arrow_upward, size: 18, color: Colors.white),
              ),
            ),
          ],
        ),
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
      backgroundColor: _card,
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
              child: FilledButton.icon(
                onPressed: () { _newChat(); Navigator.of(context).pop(); },
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新会话'),
                style: FilledButton.styleFrom(
                  backgroundColor: _tintA,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: TextField(
                controller: _search,
                onChanged: (v) => setState(() => _searchText = v),
                style: const TextStyle(fontSize: 13, color: _ink),
                decoration: InputDecoration(
                  hintText: '搜索对话内容...',
                  hintStyle: const TextStyle(fontSize: 13, color: _muted),
                  prefixIcon: const Icon(Icons.search, size: 18, color: _muted),
                  isDense: true,
                  filled: true,
                  fillColor: _bg,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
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
            const Divider(height: 1, color: _line),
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
    );
  }

  Widget _drawerBtn(String label, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(11), border: Border.all(color: _line)),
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
      builder: (_) => AlertDialog(
        backgroundColor: _card,
        title: const Text('当前状态', style: TextStyle(fontSize: 17, color: _ink)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _statRow('运行时长', '3 天 12 小时'),
            _statRow('今日消耗', '¥ 0.18'),
            _statRow('累计消耗', '¥ 1.23'),
            _statRow('Tokens', '128.4K'),
            _statRow('模型 / 等级', '${s.modelName} · ${s.levelName}'),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('知道了'))],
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
          final ids = data.map((e) => e['id'].toString()).toList();
          setState(() => _fetched = ids);
          setSheet(() {});
          return;
        }
      }
      _toast('获取失败：HTTP ${r.statusCode}');
    } catch (e) {
      _toast('获取失败：$e');
    }
  }

  void _openCall() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CallPage(orb: _orb)));
  }

  void _openModelSheet() {
    _fetched = [];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final custom = TextEditingController(text: s.model);
          final rows = _fetched.isEmpty
              ? _freeModels
              : _fetched.map((id) => [id, id, '来自服务器']).toList();
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .82),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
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
                    const SizedBox(height: 4),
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
                    const Text('手动填写模型 ID', style: TextStyle(fontSize: 12, color: _muted)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: custom,
                      style: const TextStyle(fontSize: 13, color: _ink),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: _bg,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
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
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  gradient: on ? const LinearGradient(colors: [_tintA, _tintB]) : null,
                                  color: on ? null : _bg,
                                  borderRadius: BorderRadius.circular(11),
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
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        final base = TextEditingController(text: s.baseUrl);
        final key = TextEditingController(text: s.apiKey);
        final prompt = TextEditingController(text: s.systemPrompt);
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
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
                  const Text('提示：连 free DSH 中转时，Base URL 填 http://电脑IP:18898，Key 填 forwardLanKey。',
                      style: TextStyle(fontSize: 11.5, color: _muted, height: 1.5)),
                ],
              ),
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
          fillColor: _bg,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        ),
      ),
    );
  }
}

class CallPage extends StatefulWidget {
  final AnimationController orb;
  const CallPage({super.key, required this.orb});
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  int _sec = 0;
  Timer? _timer;
  bool _mute = false;
  bool _speaker = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _sec++));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mm = (_sec ~/ 60).toString().padLeft(2, '0');
    final ss = (_sec % 60).toString().padLeft(2, '0');
    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F8),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedBuilder(
              animation: widget.orb,
              builder: (_, __) => Transform.rotate(
                angle: widget.orb.value * 2 * math.pi,
                child: Container(
                  width: 110, height: 110,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(colors: [_tintA, _tintB, _tintC, _tintA]),
                    boxShadow: [BoxShadow(color: Color(0x665B6BFF), blurRadius: 44, spreadRadius: 2)],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),
            const Text('Lumen', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 6),
            Text('正在通话 · $mm:$ss', style: const TextStyle(fontSize: 12, color: _muted)),
            const SizedBox(height: 26),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _roundBtn(Icons.mic, _mute, () => setState(() => _mute = !_mute)),
                const SizedBox(width: 20),
                _roundBtn(Icons.call_end, false, () => Navigator.of(context).pop(), red: true),
                const SizedBox(width: 20),
                _roundBtn(Icons.volume_up, _speaker, () => setState(() => _speaker = !_speaker)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _roundBtn(IconData icon, bool on, VoidCallback onTap, {bool red = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 56, height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: red ? const Color(0xFFFF3B30) : (on ? const Color(0xFFB9C2FF) : Colors.white),
          border: Border.all(color: const Color(0xFFE6EAF2)),
        ),
        child: Icon(icon, color: red ? Colors.white : _ink, size: 22),
      ),
    );
  }
}
