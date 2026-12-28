import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// The recognizer is shared, but a dismissed dialog never receives the next
/// user's transcript. No partial or final recognizer event executes a command.
class VoiceDialog extends StatefulWidget {
  const VoiceDialog({super.key, this.playing = false});
  final bool playing;
  static Future<String?> ask(BuildContext context, {bool playing = false}) =>
      showDialog<String>(
        context: context,
        builder: (_) => VoiceDialog(playing: playing),
      );
  @override
  State<VoiceDialog> createState() => _VoiceDialogState();
}

class _VoiceDialogState extends State<VoiceDialog> {
  static final _speech = SpeechToText();
  static _VoiceDialogState? _owner;
  final _text = TextEditingController();
  bool _listening = false;
  bool _pending = false;
  String _message = '点麦克风说话，或直接输入。系统语音识别可能联网。';
  int _epoch = 0;

  void _status(String text) {
    if (!mounted || _owner != this) return;
    setState(() {
      _listening = false;
      _message = text;
    });
  }

  Future<void> _listen() async {
    if (_pending) return;
    if (_listening) {
      try {
        await _speech.stop();
        _status('请核对文字后再确认。');
      } catch (_) {
        _status('语音服务不可用，可以直接输入。');
      }
      return;
    }
    _owner = this;
    final id = ++_epoch;
    setState(() {
      _pending = true;
      _message = '正在准备语音识别…';
    });
    try {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening')
            _owner?._status('请核对文字后再确认。');
        },
        onError: (_) => _owner?._status('无法识别，请检查麦克风与语音服务，或改用文字。'),
      );
      if (!mounted || id != _epoch) return;
      if (!ok) {
        _status('语音服务或麦克风权限不可用，可以直接输入。');
        return;
      }
      final locales = await _speech.locales();
      final zh = locales
          .where((l) => l.localeId.toLowerCase().startsWith('zh'))
          .firstOrNull;
      if (!mounted || id != _epoch) return;
      setState(() {
        _listening = true;
        _message = '正在听… 说完可编辑文字';
      });
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: zh?.localeId ?? 'zh_CN',
          listenFor: const Duration(seconds: 15),
          cancelOnError: true,
        ),
        onResult: (result) {
          if (!mounted || id != _epoch || _owner != this) return;
          _text.value = TextEditingValue(
            text: result.recognizedWords,
            selection: TextSelection.collapsed(
              offset: result.recognizedWords.length,
            ),
          );
          if (result.finalResult) _status('请核对文字后再确认。');
        },
      );
    } catch (_) {
      _status('语音服务不可用，可以直接输入。');
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  void _cancelListening() {
    _epoch++;
    if (_owner == this) {
      _owner = null;
      unawaited(_speech.cancel().catchError((_) {}));
    }
  }

  @override
  void dispose() {
    _cancelListening();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.playing ? '语音控制' : '松果助手'),
    scrollable: true,
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.playing ? '暂停、继续、下一台、节目单' : '试试“找海岸来信”，再说“电视剧那个”“第二集”“第二个”。',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            onChanged: (_) {
              if (_owner != this) return;
              _status('请核对文字后再确认。');
              _cancelListening();
            },
            decoration: const InputDecoration(
              labelText: '识别文字或指令',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Text(_message),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      OutlinedButton.icon(
        autofocus: true,
        onPressed: _pending ? null : _listen,
        icon: Icon(_listening ? Icons.stop : Icons.mic),
        label: Text(_listening ? '停止录音' : '开始说话'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text.trim()),
        child: const Text('确认指令'),
      ),
    ],
  );
}
