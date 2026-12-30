// Server-sent events for POST /v1/assistant with "stream": true (server 1.7.7+). Pure Dart (no Flutter, no Dio) so
// it is easy to test: [SseDecoder] turns text chunks — split anywhere, even inside a line — into events.
//   event: delta  data: {"t": "<next piece of the answer>"}
//   event: done   data: {…the whole answer, as the JSON endpoint returns it…}
//   event: error  data: {"error": {…}}
import 'dart:convert';

/// One event of the AI answer stream.
class AssistantStreamEvent {
  const AssistantStreamEvent.delta(this.text)
      : type = 'delta',
        data = const {};
  const AssistantStreamEvent.done(this.data)
      : type = 'done',
        text = '';
  const AssistantStreamEvent.error(this.data)
      : type = 'error',
        text = '';

  /// 'delta' | 'done' | 'error'
  final String type;

  /// delta: the new piece of answer text.
  final String text;

  /// done: the full answer body; error: the error body.
  final Map<String, dynamic> data;

  bool get isDelta => type == 'delta';
  bool get isDone => type == 'done';
  bool get isError => type == 'error';
  @override
  String toString() => isDelta ? 'delta($text)' : '$type($data)';
}

/// Incremental SSE parser. Feed text with [add]; call [close] at the end for an event without a final blank line.
class SseDecoder {
  final StringBuffer _line = StringBuffer();
  String _event = 'message';
  final List<String> _data = [];

  List<AssistantStreamEvent> add(String chunk) {
    final out = <AssistantStreamEvent>[];
    for (var i = 0; i < chunk.length; i++) {
      final c = chunk[i];
      if (c == '\n') {
        _endLine(out);
      } else if (c != '\r') {
        _line.write(c);
      }
    }
    return out;
  }

  List<AssistantStreamEvent> close() {
    final out = <AssistantStreamEvent>[];
    if (_line.isNotEmpty) _endLine(out);
    _dispatch(out);
    return out;
  }

  void _endLine(List<AssistantStreamEvent> out) {
    final l = _line.toString();
    _line.clear();
    if (l.isEmpty) {
      _dispatch(out);
      return;
    }
    if (l.startsWith(':')) return; // comment / keep-alive
    final k = l.indexOf(':');
    final field = k < 0 ? l : l.substring(0, k);
    var value = k < 0 ? '' : l.substring(k + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'event') _event = value;
    if (field == 'data') _data.add(value);
  }

  void _dispatch(List<AssistantStreamEvent> out) {
    if (_data.isEmpty) {
      _event = 'message';
      return;
    }
    final raw = _data.join('\n');
    final ev = _event;
    _data.clear();
    _event = 'message';
    Object? j;
    try {
      j = jsonDecode(raw);
    } catch (_) {
      return; // a broken event is skipped (the done event carries the whole answer anyway)
    }
    if (j is! Map) return;
    final m = j.cast<String, dynamic>();
    switch (ev) {
      case 'delta':
        final t = m['t'];
        if (t is String && t.isNotEmpty) out.add(AssistantStreamEvent.delta(t));
      case 'done':
        out.add(AssistantStreamEvent.done(m));
      case 'error':
        out.add(AssistantStreamEvent.error(m));
    }
  }
}

/// Text that is safe to draw while an answer streams: an unclosed reading (漢字《かな… without 》) is cut at 《 so
/// the ruby widget never shows half a reading; the done event replaces it with the full text.
String streamingDisplayText(String raw) {
  final open = raw.lastIndexOf('《');
  if (open >= 0 && raw.indexOf('》', open) < 0) return raw.substring(0, open);
  return raw;
}
