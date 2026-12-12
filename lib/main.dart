import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MyAIApp());

const _bg = Color(0xFF070A12);
const _tintA = Color(0xFF5B6BFF);
const _tintB = Color(0xFF39D8FF);
const _tintC = Color(0xFFB06BFF);

class AppSettings {
  String baseUrl;
  String apiKey;
  String model;
  String modelName;
  int level; // 0杞?1鏍囧噯 2娣卞害 3鏋佹繁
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
  String get levelName => const ['杞?, '鏍囧噯', '娣卞害', '鏋佹繁'][level];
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

class MyAIApp extends StatefulWidget {
  const MyAIApp({super.key});
  @override
  State<MyAIApp> createState() => _MyAIAppState();
}

class _MyAIAppState extends State<MyAIApp> {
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
      systemPrompt: '浣犳槸鎴戜笓灞炵殑 AI 鍔╂墜锛屼腑鏂囧洖绛旓紝绠€娲佺洿鎺ャ€?,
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
      title: 'My AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: _tintA,
        scaffoldBackgroundColor: _bg,
        useMaterial3: true,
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
  final List<ChatSession> _sessions = [ChatSession('鏂颁細璇?)];
  final TextEditingController _input = TextEditingController();
  final TextEditingController _search = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _busy = false;
  bool _islandOpen = false;
  String _islandTitle = '绌洪棽';
  String _islandSub = '绛夊緟鎸囦护';
  String _searchText = '';
  late final AnimationController _orb;

  AppSettings get s => widget.settings;
  ChatSession get _cur => _sessions.first;

  @override
  void initState() {
    super.initState();
    _orb = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
    _cur.msgs.add(Msg('ai', '椤舵爮鏀瑰ソ浜嗭細宸︿笂璁剧疆銆佸彸涓婁笁妯潬銆傚彸婊戜篃鑳芥媺鍑轰細璇濇娊灞夈€?));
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

  void _islandIdle() {
    setState(() {
      _islandOpen = false;
      _islandTitle = '绌洪棽';
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    if (s.apiKey.isEmpty) {
      _toast('璇峰厛鍦ㄨ缃噷濉?API Key');
      return;
    }
    _input.clear();
    setState(() {
      _cur.msgs.add(Msg('user', text));
      if (_cur.title == '鏂颁細璇?) _cur.title = text.length > 12 ? text.substring(0, 12) : text;
      _busy = true;
    });
    _scrollDown();
    _island('鎬濊€冧腑', '${s.modelName} 路 ${s.levelName}');

    final reply = Msg('ai', '');
    setState(() => _cur.msgs.add(reply));

    final url = Uri.parse('${s.normalizedBase}/chat/completions');
    final history = _cur.msgs
        .where((m) => m.content.isNotEmpty)
        .map((m) => {'role': m.role, 'content': m.content})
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
        setState(() => reply.content = '璇锋眰澶辫触(${resp.statusCode})锛?err');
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
      setState(() => reply.content += '\n[閿欒] $e');
    } finally {
      setState(() => _busy = false);
      _islandIdle();
      _scrollDown();
    }
  }

  void _newChat() {
    setState(() {
      _sessions.insert(0, ChatSession('鏂颁細璇?));
    });
    _islandIdle();
  }

  void _toast(String t) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffold,
      drawer: _buildDrawer(),
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.1, -0.9),
            radius: 1.4,
            colors: [Color(0xFF1A2350), _bg],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(
                child: Stack(
                  children: [
                    _chatList(),
                    if (_islandOpen) _islandWidget(),
                  ],
                ),
              ),
              _toolbar(),
              _chips(),
              _composer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.07),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withOpacity(.16)),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.settings, size: 20),
            onPressed: _openSettings,
            tooltip: '璁剧疆',
          ),
          Expanded(
            child: GestureDetector(
              onTap: _openModelSheet,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('My AI', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  Text('${s.modelName} 路 ${s.levelName}',
                      style: TextStyle(fontSize: 10.5, color: Colors.white.withOpacity(.6))),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu, size: 22),
            onPressed: () => _scaffold.currentState?.openDrawer(),
            tooltip: '鑿滃崟',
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
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutBack,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: _tintA.withOpacity(.35), blurRadius: 24)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7, height: 7,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: _tintB),
              ),
              const SizedBox(width: 8),
              Text(_islandTitle, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Text(_islandSub, style: TextStyle(fontSize: 10.5, color: Colors.white.withOpacity(.55))),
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
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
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
              gradient: isUser
                  ? const LinearGradient(colors: [_tintA, _tintB])
                  : LinearGradient(colors: [Colors.white.withOpacity(.14), Colors.white.withOpacity(.05)]),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isUser ? 18 : 6),
                bottomRight: Radius.circular(isUser ? 6 : 18),
              ),
              border: isUser ? null : Border.all(color: Colors.white.withOpacity(.18)),
            ),
            child: Text(
              m.content.isEmpty ? '鈥? : m.content,
              style: const TextStyle(fontSize: 14.5, height: 1.5, color: Colors.white),
            ),
          ),
        );
      },
    );
  }

  Widget _toolbar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      child: Row(
        children: [
          _toggle('娣卞害鎬濊€?, s.deepThink, (v) { setState(() => s.deepThink = v); widget.onSave(); }),
          const SizedBox(width: 7),
          _toggle('鏅鸿兘鎼滅储', s.smartSearch, (v) { setState(() => s.smartSearch = v); widget.onSave(); }),
          const SizedBox(width: 7),
          _toggle('澹伴煶', s.soundOn, (v) { setState(() => s.soundOn = v); widget.onSave(); }),
          const SizedBox(width: 7),
          _action('璇煶閫氳瘽', Icons.call, _openCall),
        ],
      ),
    );
  }

  Widget _chips() {
    final chips = ['鎬荤粨', '缈昏瘧', '鍐欎唬鐮?, '浠诲姟鍙?];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () {
            if (chips[i] == '浠诲姟鍙?) {
              _openTask();
            } else {
              _input.text = chips[i] == '鎬荤粨' ? '鎬荤粨杩欐瀵硅瘽' : chips[i] == '缈昏瘧' ? '缈昏瘧鎴愯嫳鏂? : '甯垜鍐欎竴娈典唬鐮?;
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(.09),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(.14)),
            ),
            child: Text(chips[i], style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ),
        ),
      ),
    );
  }

  Widget _toggle(String label, bool on, ValueChanged<bool> cb) {
    return GestureDetector(
      onTap: () => cb(!on),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          gradient: on ? const LinearGradient(colors: [_tintA, _tintB]) : null,
          color: on ? null : Colors.white.withOpacity(.07),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: on ? Colors.transparent : Colors.white.withOpacity(.14)),
        ),
        child: Text(label, style: TextStyle(fontSize: 11.5, color: on ? Colors.white : Colors.white70)),
      ),
    );
  }

  Widget _action(String label, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.07),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.white.withOpacity(.14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: Colors.white70),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
          ],
        ),
      ),
    );
  }

  Widget _composer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.08),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Colors.white.withOpacity(.18)),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.attach_file, size: 19, color: Colors.white70),
              onPressed: () => _input.text = '鍙戦€侀檮浠?,
            ),
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                style: const TextStyle(fontSize: 14.5),
                decoration: InputDecoration(
                  hintText: '鍙戞秷鎭€?,
                  hintStyle: TextStyle(color: Colors.white.withOpacity(.4)),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.mic, size: 19, color: Colors.white70),
              onPressed: _voiceInput,
            ),
            GestureDetector(
              onTap: _busy ? null : _send,
              child: Container(
                width: 38, height: 38,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [_tintA, _tintB]),
                ),
                child: _busy
                    ? const Padding(padding: EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.arrow_upward, size: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _voiceInput() {
    _island('姝ｅ湪鍚€?, '璇煶杈撳叆');
    setState(() => _input.text = '甯垜鎶婂垰鎵嶇殑鍐呭鎬荤粨涓€涓?);
    Future.delayed(const Duration(seconds: 2), _islandIdle);
  }

  Widget _buildDrawer() {
    final filtered = _sessions.where((x) => x.title.toLowerCase().contains(_searchText.toLowerCase())).toList();
    return Drawer(
      backgroundColor: const Color(0xFF0B0F1A),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Text('My AI', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => Navigator.of(context).pop()),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: FilledButton.icon(
                onPressed: () { _newChat(); Navigator.of(context).pop(); },
                icon: const Icon(Icons.add, size: 18),
                label: const Text('鏂颁細璇?),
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
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: '鎼滅储瀵硅瘽鍐呭鈥?,
                  hintStyle: TextStyle(fontSize: 13, color: Colors.white.withOpacity(.4)),
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white.withOpacity(.08),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Text('鏈€杩?, style: TextStyle(fontSize: 10.5, color: Colors.white38, letterSpacing: .5)),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final chat = filtered[i];
                  return ListTile(
                    dense: true,
                    title: Text(chat.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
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
            const Divider(height: 1),
            ListTile(
              leading: const CircleAvatar(radius: 16, backgroundColor: _tintA, child: Text('L', style: TextStyle(fontSize: 13))),
              title: const Text('鎴戠殑璐﹀彿', style: TextStyle(fontSize: 13.5)),
              subtitle: const Text('鍏嶈垂棰濆害 路 鍓╀綑 82%', style: TextStyle(fontSize: 11)),
              onTap: _openStatus,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(child: _drawerBtn('璁剧疆', Icons.settings, _openSettings)),
                  const SizedBox(width: 8),
                  Expanded(child: _drawerBtn('鐘舵€?, Icons.info_outline, _openStatus)),
                  const SizedBox(width: 8),
                  Expanded(child: _drawerBtn('鏇村', Icons.more_horiz, _openStatus)),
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
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withOpacity(.12)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: Colors.white70),
            const SizedBox(width: 5),
            Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
      ),
    );
  }

  void _openStatus() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF121624),
        title: const Text('褰撳墠鐘舵€?, style: TextStyle(fontSize: 17)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _statRow('杩愯鏃堕暱', '3 澶?12 灏忔椂'),
            _statRow('浠婃棩娑堣€?, '楼 0.18'),
            _statRow('绱娑堣€?, '楼 1.23'),
            _statRow('Tokens', '128.4K'),
            _statRow('妯″瀷 / 绛夌骇', '${s.modelName} 路 ${s.levelName}'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('鐭ラ亾浜?)),
        ],
      ),
    );
  }

  Widget _statRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(fontSize: 13, color: Colors.white54)),
          Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  void _openTask() {
    _island('浠诲姟鎵ц涓?, '宸茶繍琛?3h 12m');
    _toast('24 灏忔椂宸ヤ綔鍙帮細闇€瑕佺數鑴戠 Agent 鏈嶅姟锛堜笅涓€姝ュ仛锛?);
  }

  void _openCall() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CallPage(orb: _orb)));
  }

  void _openModelSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF121624),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final models = const [
            ['DeepSeek V3', 'deepseek-chat', '蹇€佷究瀹滐紝鏃ュ父棣栭€?],
            ['DeepSeek R1', 'deepseek-reasoner', '寮烘帹鐞嗭紝閫傚悎闅鹃'],
            ['GPT-4o', 'gpt-4o', '澶氭ā鎬佸叏鑳?],
            ['Claude Sonnet', 'claude-3-5-sonnet', '闀挎枃涓庝唬鐮佸己'],
            ['Gemini 2.0', 'gemini-2.0-flash', '瓒呴暱涓婁笅鏂?],
          ];
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('妯″瀷', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  ...models.map((m) {
                    final on = s.model == m[1];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(m[0], style: const TextStyle(fontSize: 14)),
                      subtitle: Text(m[2], style: const TextStyle(fontSize: 11)),
                      trailing: Icon(on ? Icons.radio_button_checked : Icons.radio_button_off,
                          color: on ? _tintB : Colors.white24, size: 18),
                      onTap: () {
                        setState(() { s.model = m[1]; s.modelName = m[0]; });
                        setSheet(() {});
                        widget.onSave();
                      },
                    );
                  }),
                  const SizedBox(height: 8),
                  const Text('鎬濊€冪瓑绾?, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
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
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                gradient: on ? const LinearGradient(colors: [_tintA, _tintB]) : null,
                                color: on ? null : Colors.white.withOpacity(.07),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Text(const ['杞?, '鏍囧噯', '娣卞害', '鏋佹繁'][i],
                                  style: TextStyle(fontSize: 12, color: on ? Colors.white : Colors.white60)),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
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
      backgroundColor: const Color(0xFF121624),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        final base = TextEditingController(text: s.baseUrl);
        final key = TextEditingController(text: s.apiKey);
        final prompt = TextEditingController(text: s.systemPrompt);
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('璁剧疆', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  _field('API Base URL', base),
                  _field('API Key', key, obscure: true),
                  _field('绯荤粺鎻愮ず璇?, prompt, lines: 3),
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
                    child: const Text('淇濆瓨'),
                  ),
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
        style: const TextStyle(fontSize: 13.5),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(fontSize: 12),
          filled: true,
          fillColor: Colors.white.withOpacity(.08),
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
      backgroundColor: const Color(0xFF070A12),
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
                    boxShadow: [BoxShadow(color: _tintA, blurRadius: 50, spreadRadius: 4)],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),
            const Text('My AI', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('姝ｅ湪閫氳瘽 路 $mm:$ss', style: const TextStyle(fontSize: 12, color: Colors.white54)),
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
          color: red ? const Color(0xFFFF3B30) : (on ? Colors.white.withOpacity(.3) : Colors.white.withOpacity(.12)),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    );
  }
}
