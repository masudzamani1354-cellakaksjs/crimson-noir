// The Academy's single door to the app's EXISTING AI (POST /v1/assistant, the same Gemini text cascade and limits as
// the AI tab; no second AI): one place that builds the request for each role —
//   partner  «کار واقعی / 本番《ほんばん》»: plays the other person in a short real-life task, with the lesson's lines
//   student  «به هوش مصنوعی یاد بده / AIに教《おし》える»: plays a curious learner the user explains something to
// Each role keeps its own short history in memory (never mixed into the AI tab's chat). Every answer is shown with
// the «پاسخ هوش مصنوعی — ممکن است اشتباه باشد» / 「AIの回答（まちがいの可能性あり）」 label. Offline / quota /
// errors come back as [AcademyAiError] so the screens can fall back to the lesson's own material honestly.
// Tests and screenshots set [apiOverride] (never the network, never real Gemini).
import '../../../core/api/api_client.dart';
import '../../../core/api/api_errors.dart';
import '../../../core/mode/app_side.dart';
import '../../../core/services.dart';

class AcademyAiError implements Exception {
  AcademyAiError(this.kind, {this.resetAt});

  /// offline | quota | error
  final String kind;
  final DateTime? resetAt;
}

class AiTurn {
  const AiTurn(this.user, this.text);
  final bool user;
  final String text;
}

class AcademyAi {
  AcademyAi._();

  /// Tests / screenshots: a fake API.
  static AssistantApi? apiOverride;

  /// Tests: whether the device is online.
  static bool Function()? onlineOverride;

  static AssistantApi? get _api {
    if (apiOverride != null) return apiOverride;
    if (!AppServices.isReady) return null;
    final a = AppServices.I.api;
    return a is AssistantApi ? a as AssistantApi : null;
  }

  static bool get online {
    if (onlineOverride != null) return onlineOverride!();
    if (!AppServices.isReady) return true;
    return AppServices.I.connectivity.deviceOnline;
  }

  /// Sends one turn. [role] decides the instruction placed in front of the learner's words; [lines] are the lesson
  /// lines the AI must stay with. Returns the AI's reply text.
  static Future<String> ask(AppSide side, {required String role, required String message, required List<AiTurn> history, required String title, required List<String> lines, String goal = ''}) async {
    if (!online) throw AcademyAiError('offline');
    final api = _api;
    if (api == null) throw AcademyAiError('offline');
    final body = buildBody(side, role: role, message: message, history: history, title: title, lines: lines, goal: goal);
    try {
      final j = await api.assistant(body);
      final reply = (j['reply'] as String? ?? '').trim();
      if (reply.isEmpty) throw AcademyAiError('error');
      return reply;
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.offline || e.kind == ApiErrorKind.serverUnreachable) throw AcademyAiError('offline');
      if (e.resetAt != null || e.httpStatus == 429) throw AcademyAiError('quota', resetAt: e.resetAt);
      throw AcademyAiError('error');
    }
  }

  /// The request (pure; unit-tested). The instruction is written in the learner's language so the AI explains in it.
  static Map<String, dynamic> buildBody(AppSide side, {required String role, required String message, required List<AiTurn> history, required String title, required List<String> lines, String goal = ''}) {
    final ja = side == AppSide.ja; // Japanese speaker learning Persian
    final target = ja ? 'ペルシア語' : 'ژاپنی';
    final instr = switch (role) {
      'partner' => ja
          ? '【本番練習】あなたはこの場面《ばめん》の相手役《あいてやく》です（目標：$goal）。$target（テヘランの話し言葉でもよい）で、短く1〜2文で返事してください。下のレッスンの文と同じくらいやさしい言葉だけを使ってください。返事のあとに、日本語で一行だけ、わたしの文が自然かどうかと、もっと自然な言い方を書いてください。'
          : '[تمرین کار واقعی] تو نقش طرف مقابل را در این موقعیت بازی می‌کنی (هدف: $goal). به $target کوتاه، یک یا دو جمله جواب بده و فقط واژه‌هایی به سادگیِ جمله‌های درسِ پایین به کار ببر. بعد از جواب، یک خط به فارسی بنویس که جمله‌ی من طبیعی بود یا نه و حالت طبیعی‌ترش چیست.',
      _ => ja
          ? '【AIに教える】あなたは$targetを習いはじめた生徒です。わたしが先生として下のことを説明します。わからないところを一つだけ質問し、わたしの説明にまちがいがあればやさしく指摘してください。日本語で短く答えてください。'
          : '[به هوش مصنوعی یاد بده] تو شاگردی هستی که تازه $target یاد می‌گیرد. من معلمم و موضوع پایین را توضیح می‌دهم. فقط یک سؤال درباره‌ی جایی که روشن نیست بپرس و اگر توضیحم غلطی داشت، مهربان بگو. کوتاه و به فارسی جواب بده.',
    };
    final ctx = [if (goal.isNotEmpty) goal, ...lines.take(12)].join('\n');
    return {
      'message': '$instr\n\n$message',
      'side': ja ? 'ja' : 'fa',
      if (history.isNotEmpty) 'history': [for (final t in history.length > 10 ? history.sublist(history.length - 10) : history) {'role': t.user ? 'user' : 'ai', 'text': t.text.length > 600 ? t.text.substring(0, 600) : t.text}],
      'context': {'kind': 'other', 'title': title, if (ctx.isNotEmpty) 'text': ctx},
    };
  }
}
