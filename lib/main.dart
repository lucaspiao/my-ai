import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MyAIApp());

class AppSettings {
  String baseUrl;
  String apiKey;
  String model;
  String systemPrompt;

  AppSettings({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    required this.systemPrompt,
  });

  String get normalizedBase => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
}

class MyAIApp extends StatefulWidget {
  const MyAIApp({super.key});

  @override
  State<MyAIApp> createState() => _MyAIAppState();
}

class _MyAIAppState extends State<MyAIApp> {
  AppSettings _s = AppSettings(
    baseUrl: 'https://api.deepseek.com',
    apiKey: '',
    model: 'deepseek-chat',
    systemPrompt: '你是我专属的 AI 助手，中文回答，简洁直接。',
  );
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _s = AppSettings(
        baseUrl: p.getString('baseUrl') ?? _s.baseUrl,
        apiKey: p.getString('apiKey') ?? '',
        model: p.getString('model') ?? _s.model,
        systemPrompt: p.getString('systemPrompt') ?? _s.systemPrompt,
      );
      _loaded = true;
    });
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('baseUrl', _s.baseUrl);
    await p.setString('apiKey', _s.apiKey);
    await p.setString('model', _s.model);
    await p.setString('systemPrompt', _s.systemPrompt);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const MaterialApp(home: Scaffold(body: Center(child: CircularProgressIndicator())));
    }
    return MaterialApp(
      title: 'My AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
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

class _ChatPageState extends State<ChatPage> {
  final List<_Msg> _msgs = [];
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _busy = false;
  String _status = '';

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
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

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    if (widget.settings.apiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先在设置里填写 API Key')));
      return;
    }
    _input.clear();
    setState(() {
      _msgs.add(_Msg(role: 'user', content: text));
      _busy = true;
      _status = '思考中…';
    });
    _scrollDown();

    final reply = _Msg(role: 'assistant', content: '');
    setState(() => _msgs.add(reply));

    final url = Uri.parse('${widget.settings.normalizedBase}/chat/completions');
    final history = _msgs
        .where((m) => m.content.isNotEmpty || m.role == 'user')
        .map((m) => {'role': m.role, 'content': m.content})
        .toList();

    final body = {
      'model': widget.settings.model,
      'stream': true,
      'messages': [
        {'role': 'system', 'content': widget.settings.systemPrompt},
        ...history,
      ],
    };

    try {
      final client = http.Client();
      final req = http.Request('POST', url)
        ..headers = {
          'Authorization': 'Bearer ${widget.settings.apiKey}',
          'Content-Type': 'application/json',
        }
        ..body = jsonEncode(body);
      final resp = await client.send(req).timeout(const Duration(seconds: 120));

      if (resp.statusCode != 200) {
        final err = await resp.stream.bytesToString();
        setState(() {
          reply.content = '请求失败(${resp.statusCode})：$err';
          _busy = false;
          _status = '';
        });
        return;
      }

      await for (final line in resp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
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
                    setState(() {
                      reply.content += piece;
                      _status = '';
                    });
                    _scrollDown();
                  }
                }
              }
            }
          }
        } catch (_) {
          // 忽略无法解析的行
        }
      }
    } catch (e) {
      setState(() => reply.content = (reply.content.isEmpty ? '' : reply.content) + '\n[错误] $e');
    } finally {
      setState(() {
        _busy = false;
        _status = '';
      });
      _scrollDown();
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SettingsPage(settings: widget.settings, onSave: widget.onSave),
    ));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('My AI · ${widget.settings.model}', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(onPressed: _openSettings, icon: const Icon(Icons.settings)),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _msgs.isEmpty
                ? const Center(child: Text('和你的 AI 聊点什么…', style: TextStyle(color: Colors.grey)))
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: _msgs.length,
                    itemBuilder: (_, i) => _bubble(_msgs[i]),
                  ),
          ),
          if (_busy && _status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(_status, style: const TextStyle(color: Colors.grey, fontSize: 12)),
            ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Colors.grey.shade300)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: '输入消息…',
                        border: OutlineInputBorder(borderSide: BorderSide.none),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _busy ? null : _send,
                    child: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('发送'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(_Msg m) {
    final isUser = m.role == 'user';
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        decoration: BoxDecoration(
          color: isUser ? Colors.indigo.shade500 : Colors.grey.shade200,
          borderRadius: BorderRadius.circular(14),
        ),
        child: SelectableText(
          m.content.isEmpty ? '…' : m.content,
          style: TextStyle(color: isUser ? Colors.white : Colors.black87, fontSize: 15),
        ),
      ),
    );
  }
}

class _Msg {
  final String role;
  String content;
  _Msg({required this.role, required this.content});
}

class SettingsPage extends StatefulWidget {
  final AppSettings settings;
  final Future<void> Function() onSave;

  const SettingsPage({super.key, required this.settings, required this.onSave});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _base;
  late final TextEditingController _key;
  late final TextEditingController _model;
  late final TextEditingController _prompt;

  @override
  void initState() {
    super.initState();
    _base = TextEditingController(text: widget.settings.baseUrl);
    _key = TextEditingController(text: widget.settings.apiKey);
    _model = TextEditingController(text: widget.settings.model);
    _prompt = TextEditingController(text: widget.settings.systemPrompt);
  }

  @override
  void dispose() {
    _base.dispose();
    _key.dispose();
    _model.dispose();
    _prompt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('API Base URL（填你的中转站或官方地址，不带 /chat/completions）'),
          const SizedBox(height: 6),
          TextField(controller: _base, decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'https://api.deepseek.com')),
          const SizedBox(height: 14),
          const Text('API Key'),
          const SizedBox(height: 6),
          TextField(controller: _key, obscureText: true, decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'sk-...')),
          const SizedBox(height: 14),
          const Text('模型名'),
          const SizedBox(height: 6),
          TextField(controller: _model, decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'deepseek-chat')),
          const SizedBox(height: 14),
          const Text('系统提示词（你的人格设定）'),
          const SizedBox(height: 6),
          TextField(controller: _prompt, minLines: 3, maxLines: 8, decoration: const InputDecoration(border: OutlineInputBorder())),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: () async {
              widget.settings.baseUrl = _base.text;
              widget.settings.apiKey = _key.text;
              widget.settings.model = _model.text;
              widget.settings.systemPrompt = _prompt.text;
              await widget.onSave();
              if (!mounted) return;
              Navigator.of(context).pop();
            },
            child: const Text('保存'),
          ),
          const SizedBox(height: 10),
          const Text(
            '提示：如果 Base URL 填的是你自己电脑上的服务，请把手机和电脑连同一 Wi-Fi，并填 http://电脑IP:端口。iOS 对 http 有限制，建议用 https 或走隧道。',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
