// Culture → Cooking. Persian side «آشپزی ژاپنی» (Japanese sweets and dishes explained in Persian, RTL) and Japanese
// side 「イラン料理《りょうり》」 (Iranian sweets and dishes explained in plain Japanese with furigana, LTR). Two separate
// screens and packs; neither shows the other side's text and neither has a switch. Each recipe: names in both
// languages + reading, a real photo (Wikimedia Commons, author + licence shown; a recipe without a confirmed photo
// shows a plain tile), background, ingredients with a servings scaler, steps with timers (step mode), tips,
// substitutes for ingredients that are hard to find in Iran / Japan, alcohol / pork / allergen labels, sources,
// read-aloud, favourites, «جدید / 新» badge and «از هوش مصنوعی بپرس / AIに聞く» (also for a dish not in the list).
import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../core/mode/app_side.dart';
import '../../core/off_main.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../assistant/assistant_logic.dart' show AssistantContext;
import '../assistant/assistant_screen.dart' show AskAiButton, openAssistant;
import '../learn/learn_pack.dart';
import '../learn/learn_widgets.dart';
import 'cooking_logic.dart';

/// Persian side: Japanese cooking explained in Persian.
class CookingScreen extends StatelessWidget {
  const CookingScreen({super.key});
  @override
  Widget build(BuildContext context) => const _Cooking(ja: false);
}

/// Japanese side: Iranian cooking explained in Japanese with furigana.
class CookingScreenJa extends StatelessWidget {
  const CookingScreenJa({super.key});
  @override
  Widget build(BuildContext context) => const Directionality(textDirection: TextDirection.ltr, child: _Cooking(ja: true));
}

TextStyle _ja(double size, {FontWeight weight = FontWeight.w500, Color? color}) => JaText.style(size: size, weight: weight, color: color).copyWith(height: 1.55);

/// Body text in the reader's language: RubyLabel on the Japanese side, BidiText on the Persian side.
Widget _t(String s, bool ja, {double size = 14, FontWeight weight = FontWeight.w500, Color? color, int? maxLines}) => ja
    ? RubyLabel(rubyJoin(s), style: _ja(size, weight: weight, color: color ?? CN.text), maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis)
    : BidiText(s, style: TextStyle(fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.6), maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis);

class _Cooking extends StatelessWidget {
  const _Cooking({required this.ja});
  final bool ja;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: ja ? RubyLabel('イラン料理', style: _ja(18, weight: FontWeight.w700)) : const Text('آشپزی ژاپنی')),
        body: PackBuilder(
          revision: LearnPacks.revision,
          load: () => LearnPacks.load(ja ? 'cooking_ja' : 'cooking_fa'),
          builder: (context, pack) => CookingList(pack: pack, ja: ja),
        ),
      );
}

class CookingList extends StatefulWidget {
  const CookingList({super.key, required this.pack, required this.ja, this.now});
  final Map<String, dynamic> pack;
  final bool ja;
  final DateTime? now;
  @override
  State<CookingList> createState() => _CookingListState();
}

class _CookingListState extends State<CookingList> {
  late List<Map<String, dynamic>> _all = cookingEntries(widget.pack, now: widget.now);
  late List<Map<String, dynamic>> _shown = _all;
  CookingFilter _f = const CookingFilter();
  final _latest = LatestOnly();
  Timer? _debounce;
  late final ValueNotifier<Set<String>> _favs = CookingFavs.of(widget.ja);

  @override
  void initState() {
    super.initState();
    _favs.addListener(_onFavs);
  }

  @override
  void didUpdateWidget(CookingList old) {
    super.didUpdateWidget(old);
    if (!identical(old.pack, widget.pack)) {
      _all = cookingEntries(widget.pack, now: widget.now);
      _apply(_f);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _favs.removeListener(_onFavs);
    super.dispose();
  }

  void _onFavs() {
    if (_f.favOnly) _apply(_f.copyWith(favs: _favs.value));
    if (mounted) setState(() {});
  }

  /// Filtering runs off the UI thread; a slow result for an old keystroke never replaces a newer one.
  Future<void> _apply(CookingFilter f) async {
    final ticket = _latest.next();
    setState(() => _f = f);
    final all = _all;
    final out = await OffMain.run(() => filterCooking(all, f), debugName: 'cn-cooking-filter');
    if (mounted && _latest.isCurrent(ticket)) setState(() => _shown = out);
  }

  void _onQuery(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () => _apply(_f.copyWith(query: v)));
  }

  @override
  Widget build(BuildContext context) {
    final ja = widget.ja;
    final items = _shown;
    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon, Key? key}) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
          child: FilterChip(
            key: key,
            avatar: icon == null ? null : Icon(icon, size: 16, color: on ? CN.onPrimary : CN.accent),
            label: ja ? RubyLabel(label, style: _ja(13)) : Text(label, style: const TextStyle(fontSize: 13)),
            selected: on,
            onSelected: (_) => tap(),
          ),
        );
    final sweets = _all.where((e) => e['cat'] == 'sweet').length, dishes = _all.length - sweets;
    return ListView.builder(
      key: const Key('cooking-list'),
      padding: cnPagePadding(context, top: 10),
      itemCount: items.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: CN.card(glow: CN.primary),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _t(ja ? 'イランのお菓子《かし》と料理' : 'شیرینی‌ها و غذاهای ژاپنی', ja, size: 18, weight: FontWeight.w800),
                const SizedBox(height: 6),
                _t(
                  ja
                      ? 'お菓子《かし》$sweets品・料理$dishes品。分量、手順とタイマー、おいしく作るこつ、日本で手に入りにくい材料の代わりも書いてあります。'
                      : '${faDigits(sweets)} شیرینی و ${faDigits(dishes)} غذا، با مقدار دقیق مواد، مرحله‌به‌مرحله با زمان، نکته‌های خوشمزه‌تر شدن و جایگزین موادی که در ایران پیدا نمی‌شود.',
                  ja,
                  size: 13.5,
                  color: CN.textDim,
                ),
              ]),
            ).stagger(0),
            const SizedBox(height: 10),
            LearnSearch(onChanged: _onQuery, hint: ja ? 'さがす：キャバーブ、サフラン、kabab…' : 'جستجو: موچی، رامن، تمپورا، mochi…'),
            SingleChildScrollView(
              key: const Key('cooking-cats'),
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                // «همه / すべて» = no filter at all (category, favourites, diet, difficulty, time); the search text stays.
                chip(ja ? 'すべて' : 'همه', !_f.copyWith(query: '').any, () => _apply(CookingFilter(query: _f.query)), key: const Key('cooking-cat-all')),
                chip(ja ? 'お菓子《かし》' : 'شیرینی', _f.cat == 'sweet', () => _apply(_f.copyWith(cat: _f.cat == 'sweet' ? null : 'sweet')), icon: Icons.cake_rounded, key: const Key('cooking-cat-sweet')),
                chip(ja ? '料理' : 'غذا', _f.cat == 'dish', () => _apply(_f.copyWith(cat: _f.cat == 'dish' ? null : 'dish')), icon: Icons.ramen_dining_rounded, key: const Key('cooking-cat-dish')),
                chip(ja ? 'お気に入り' : 'نشان‌شده‌ها', _f.favOnly, () => _apply(_f.copyWith(favOnly: !_f.favOnly, favs: _favs.value)), icon: Icons.favorite_rounded, key: const Key('cooking-fav-only')),
              ]),
            ),
            SingleChildScrollView(
              key: const Key('cooking-filters'),
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                chip(ja ? '肉・魚なし' : 'گیاهی', _f.veg, () => _apply(_f.copyWith(veg: !_f.veg)), icon: Icons.eco_rounded, key: const Key('cooking-veg')),
                chip(ja ? '豚肉《ぶたにく》なし' : 'بدون گوشت خوک', _f.noPork, () => _apply(_f.copyWith(noPork: !_f.noPork)), icon: Icons.block_rounded, key: const Key('cooking-nopork')),
                chip(ja ? 'お酒なし' : 'بدون الکل', _f.noAlcohol, () => _apply(_f.copyWith(noAlcohol: !_f.noAlcohol)), icon: Icons.no_drinks_rounded, key: const Key('cooking-noalc')),
                for (final d in [1, 2, 3])
                  chip(_diffLabel(d, ja), _f.difficulty == d, () => _apply(_f.copyWith(difficulty: _f.difficulty == d ? null : d)), icon: Icons.signal_cellular_alt_rounded, key: Key('cooking-diff-$d')),
                for (final m in [30, 60])
                  chip(ja ? '$m分以内' : 'تا ${faDigits(m)} دقیقه', _f.maxMinutes == m, () => _apply(_f.copyWith(maxMinutes: _f.maxMinutes == m ? null : m)), icon: Icons.timer_outlined, key: Key('cooking-time-$m')),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 8),
              child: Text(ja ? '${items.length}品' : '${faDigits(items.length)} مورد', style: TextStyle(fontSize: 12, color: CN.textDim)),
            ),
          ]);
        }
        if (i == items.length + 1) {
          // A dish that is not in the list: the AI assistant answers it (recipe, substitutes) in the reader's language.
          final q = _f.query.trim();
          return Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: CN.card(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _t(
                  ja ? 'さがしている料理がない？　AIに作り方や材料の代わりを聞けます。' : 'غذایی که می‌خواهی در فهرست نیست؟ دستور پخت و جایگزین مواد را از هوش مصنوعی بپرس.',
                  ja,
                  size: 13.5,
                  color: CN.textDim,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AskAiButton(
                    key: const Key('cooking-ask-ai-missing'),
                    item: AssistantContext(
                      kind: 'recipe',
                      title: q.isEmpty ? (ja ? 'イラン料理' : 'آشپزی ژاپنی') : q,
                      text: ja ? 'イラン料理の作り方を教えてください（日本で手に入る材料で）。' : 'دستور پخت این غذای ژاپنی را با موادی که در ایران پیدا می‌شود بگو.',
                    ),
                  ),
                ),
              ]),
            ),
          );
        }
        return RecipeTile(entry: items[i - 1], ja: ja, fav: _favs.value.contains(items[i - 1]['id'])).stagger(i - 1);
      },
    );
  }
}

String _diffLabel(int d, bool ja) => ja ? const ['', 'かんたん', 'ふつう', 'むずかしい'][d] : const ['', 'آسان', 'متوسط', 'سخت'][d];

class RecipeTile extends StatelessWidget {
  const RecipeTile({super.key, required this.entry, required this.ja, this.fav = false});
  final Map<String, dynamic> entry;
  final bool ja, fav;
  @override
  Widget build(BuildContext context) {
    final e = entry;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PressableCard(
        key: Key('recipe-${e['id']}'),
        onTap: () => openRecipe(context, e, ja),
        padding: const EdgeInsets.all(10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Hero(tag: 'cook-photo-${e['id']}', child: ClipRRect(borderRadius: BorderRadius.circular(12), child: CookingThumb(entry: e, width: 92, height: 69))),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              // a narrow card (small phone, large text) gives the dated «جدید / 新» badge its own line under the
              // name instead of squeezing the name into a column a few characters wide
              final narrow = c.maxWidth < 240;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _RecipeName(entry: e, ja: ja, compact: true)),
                if (fav) Icon(Icons.favorite_rounded, size: 16, color: CN.primary),
                if (!narrow) NewBadge(item: e, ja: ja),
              ]),
              if (narrow) Padding(padding: const EdgeInsets.only(top: 4), child: NewBadge(item: e, ja: ja)),
              const SizedBox(height: 4),
              _t(e['about'] as String? ?? '', ja, size: 12.5, color: CN.textDim, maxLines: 2),
              const SizedBox(height: 4),
              _MetaRow(entry: e, ja: ja),
            ]);
            }),
          ),
        ]),
      ),
    );
  }
}

void openRecipe(BuildContext context, Map<String, dynamic> e, bool ja) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ja ? Directionality(textDirection: TextDirection.ltr, child: RecipeScreen(entry: e, ja: true)) : RecipeScreen(entry: e, ja: false),
    ));

/// Fa side: Persian name big, Japanese name with furigana + romaji under it. Ja side: Japanese name, Persian script
/// + Finglish under it.
class _RecipeName extends StatelessWidget {
  const _RecipeName({required this.entry, required this.ja, this.compact = false});
  final Map<String, dynamic> entry;
  final bool ja, compact;
  @override
  Widget build(BuildContext context) {
    final e = entry;
    final big = compact ? 15.5 : 22.0, small = compact ? 12.0 : 14.5;
    if (ja) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        RubyLabel(rubyJoin(e['name_ja'] as String? ?? ''), style: _ja(big, weight: FontWeight.w800, color: CN.text)),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
          Directionality(textDirection: TextDirection.rtl, child: Text(e['name_fa'] as String? ?? '', style: TextStyle(fontFamily: CN.faFont, fontSize: small + 1, color: CN.accentText, fontWeight: FontWeight.w700))),
          Text(e['finglish'] as String? ?? '', style: TextStyle(fontSize: small, color: CN.textDim, fontStyle: FontStyle.italic)),
        ]),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      BidiText(e['name_fa'] as String? ?? '', style: TextStyle(fontSize: big, fontWeight: FontWeight.w800, color: CN.text)),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 8, children: [
          RubyLabel(rubyJoin(e['name_ja'] as String? ?? ''), style: _ja(small + 2, weight: FontWeight.w700, color: CN.accentText)),
          Text(e['romaji'] as String? ?? '', style: TextStyle(fontSize: small, color: CN.textDim, fontStyle: FontStyle.italic)),
        ]),
      ),
    ]);
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.entry, required this.ja});
  final Map<String, dynamic> entry;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    final e = entry;
    final tags = <Widget>[
      TagChip(minutesText((e['minutes'] as num?)?.toInt() ?? 0, ja), icon: Icons.timer_outlined),
      TagChip(_diffLabel((e['difficulty'] as num?)?.toInt() ?? 1, ja), icon: Icons.signal_cellular_alt_rounded),
      if (e['veg'] == true) TagChip(ja ? '肉・魚なし' : 'گیاهی', color: CN.success, icon: Icons.eco_rounded),
      if (e['pork'] == true) TagChip(ja ? '豚肉《ぶたにく》' : 'گوشت خوک', color: CN.error, icon: Icons.warning_amber_rounded),
      if (e['alcohol'] == true) TagChip(ja ? 'お酒' : 'الکل', color: CN.warning, icon: Icons.local_bar_rounded),
    ];
    return Wrap(spacing: 6, runSpacing: 4, children: [
      for (final t in tags)
        if (ja && t is TagChip && t.text.contains('《')) _RubyTag(text: t.text, color: t.color, icon: t.icon) else t,
    ]);
  }
}

class _RubyTag extends StatelessWidget {
  const _RubyTag({required this.text, this.color, this.icon});
  final String text;
  final Color? color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = color ?? CN.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withValues(alpha: 0.45))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: c), const SizedBox(width: 3)],
        RubyLabel(rubyJoin(text), style: _ja(11.5, weight: FontWeight.w700, color: CN.text)),
      ]),
    );
  }
}

// ───────────────────────────── photos ─────────────────────────────

/// The bundled, compressed thumbnail (assets/cooking/{id}.webp), or a plain tile when the recipe has no confirmed photo.
class CookingThumb extends StatelessWidget {
  const CookingThumb({super.key, required this.entry, required this.width, required this.height});
  final Map<String, dynamic> entry;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    final ph = entry['photo'] as Map?;
    final plain = Container(
      width: width,
      height: height,
      color: CN.surfaceHigh,
      alignment: Alignment.center,
      child: Icon(entry['cat'] == 'sweet' ? Icons.cake_rounded : Icons.ramen_dining_rounded, color: CN.textFaint, size: height * 0.42),
    );
    if (ph == null) return plain;
    // decode at the size it is shown (a 92×69 tile never holds a full-size bitmap in memory)
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final cw = width.isFinite ? (width * dpr).round() : null;
    return Image.asset(ph['thumb'] as String, width: width, height: height, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: cw, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => plain);
  }
}

/// Full photo: the thumbnail at once, then the larger Commons image (cached on disk after the first download).
class CookingPhoto extends StatefulWidget {
  const CookingPhoto({super.key, required this.entry, this.height = 230});
  final Map<String, dynamic> entry;
  final double height;
  static Future<Directory> Function() cacheDir = () async => Directory(p.join((await getApplicationSupportDirectory()).path, 'cooking_photos'));
  static bool download = !Platform.environment.containsKey('FLUTTER_TEST');
  @override
  State<CookingPhoto> createState() => _CookingPhotoState();
}

class _CookingPhotoState extends State<CookingPhoto> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ph = widget.entry['photo'] as Map?;
    final url = ph?['full'] as String?;
    if (url == null || !CookingPhoto.download) return;
    try {
      final dir = await CookingPhoto.cacheDir();
      final f = File(p.join(dir.path, '${(widget.entry['id'] as String).replaceAll('.', '_')}.jpg'));
      if (!f.existsSync()) {
        dir.createSync(recursive: true);
        final tmp = File('${f.path}.part');
        await Dio(BaseOptions(connectTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 20), headers: {'User-Agent': 'CrimsonNoir/1.0'})).download(url, tmp.path);
        await tmp.rename(f.path);
      }
      if (mounted) setState(() => _file = f);
    } catch (_) {
      // offline or blocked: the bundled thumbnail stays
    }
  }

  @override
  Widget build(BuildContext context) {
    final thumb = LayoutBuilder(builder: (context, c) => CookingThumb(entry: widget.entry, width: c.maxWidth, height: widget.height));
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: _file == null
          ? thumb
          : LayoutBuilder(builder: (context, c) {
              final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
              return Image.file(_file!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  cacheWidth: c.maxWidth.isFinite ? (c.maxWidth * dpr).round() : null,
                  frameBuilder: (context, child, frame, sync) => sync || frame != null ? child : thumb,
                  errorBuilder: (_, _, _) => thumb);
            }),
    );
  }
}

class _Attribution extends StatelessWidget {
  const _Attribution({required this.photo, required this.ja});
  final Map photo;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    final line = '${ja ? '写真' : 'عکس'}: ${photo['author']} · ${photo['license']} · Wikimedia Commons';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        Icon(Icons.photo_camera_outlined, size: 14, color: CN.textFaint),
        const SizedBox(width: 4),
        Expanded(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Text(line, key: const Key('photo-attribution'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: CN.textDim)),
          ),
        ),
        CopyButton(text: '${photo['page']}', label: ja ? 'リンク' : 'پیوند', compact: true),
      ]),
    );
  }
}

// ───────────────────────────── detail ─────────────────────────────

class RecipeScreen extends StatefulWidget {
  const RecipeScreen({super.key, required this.entry, required this.ja});
  final Map<String, dynamic> entry;
  final bool ja;
  @override
  State<RecipeScreen> createState() => _RecipeScreenState();
}

class _RecipeScreenState extends State<RecipeScreen> {
  late int _serves = (widget.entry['serves'] as num?)?.toInt() ?? 2;
  late final ValueNotifier<Set<String>> _favs = CookingFavs.of(widget.ja);

  @override
  Widget build(BuildContext context) {
    final e = widget.entry, ja = widget.ja;
    final base = (e['serves'] as num?)?.toInt() ?? 2;
    final ph = e['photo'] as Map?;
    Widget h(String fa, String jaText, IconData icon) => Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Row(children: [
            Icon(icon, size: 19, color: CN.accent),
            const SizedBox(width: 6),
            Expanded(child: _t(ja ? jaText : fa, ja, size: 16, weight: FontWeight.w900, color: CN.accentText)),
          ]),
        );
    final steps = maps(e['steps']);
    final speakAll = [rubyBase(e['about'] as String? ?? ''), for (final s in steps) rubyBase(s['t'] as String? ?? '')].join('\n');
    return Scaffold(
      appBar: AppBar(
        title: ja ? RubyLabel(rubyJoin(e['name_ja'] as String? ?? ''), style: _ja(17, weight: FontWeight.w700)) : BidiText(e['name_fa'] as String? ?? ''),
        actions: [
          ValueListenableBuilder<Set<String>>(
            valueListenable: _favs,
            builder: (context, favs, _) {
              final on = favs.contains(e['id']);
              return IconButton(
                key: const Key('recipe-fav'),
                tooltip: ja ? 'お気に入り' : 'نشان کردن',
                icon: Icon(on ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: on ? CN.primary : null),
                onPressed: () => CookingFavs.toggle(ja, e['id'] as String),
              );
            },
          ),
        ],
      ),
      body: ListView(
        key: const Key('recipe-detail'),
        padding: cnPagePadding(context, top: 8),
        children: [
          Hero(tag: 'cook-photo-${e['id']}', child: ClipRRect(borderRadius: BorderRadius.circular(18), child: CookingPhoto(entry: e))),
          if (ph != null)
            _Attribution(photo: ph, ja: ja)
          else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _t(ja ? 'この料理の、たしかに同じ料理だと確認できた自由に使える写真は見つかりませんでした。' : 'برای این غذا عکس آزاد و مطمئنی که دقیقاً همین غذا را نشان دهد پیدا نشد؛ عکس نامطمئن نگذاشتیم.', ja, size: 11.5, color: CN.textDim),
            ),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _RecipeName(entry: e, ja: ja)),
            NewBadge(item: e, ja: ja),
          ]),
          const SizedBox(height: 8),
          _MetaRow(entry: e, ja: ja),
          const SizedBox(height: 10),
          _t(e['about'] as String? ?? '', ja, size: 14.5),
          if ((e['allergens'] as List?)?.isNotEmpty == true) ...[
            const SizedBox(height: 10),
            _NoteBox(
              icon: Icons.health_and_safety_outlined,
              color: CN.warning,
              text: '${ja ? 'アレルギー：' : 'حساسیت‌زا: '}${[for (final a in (e['allergens'] as List? ?? const [])) allergenLabel(a as String, ja)].join(ja ? '、' : '، ')}',
              ja: ja,
            ),
          ],
          if (e['halal_note'] != null) _NoteBox(icon: Icons.no_food_outlined, color: CN.error, text: e['halal_note'] as String, ja: ja),
          if (e['alcohol_note'] != null) _NoteBox(icon: Icons.no_drinks_rounded, color: CN.warning, text: e['alcohol_note'] as String, ja: ja),
          h('مواد لازم', '材料', Icons.shopping_basket_outlined),
          Row(children: [
            _t(ja ? '$_serves人分' : 'برای ${faDigits(_serves)} نفر', ja, size: 14, weight: FontWeight.w700),
            const Spacer(),
            IconButton(key: const Key('serves-minus'), onPressed: _serves > 1 ? () => setState(() => _serves--) : null, icon: const Icon(Icons.remove_circle_outline_rounded)),
            IconButton(key: const Key('serves-plus'), onPressed: _serves < 40 ? () => setState(() => _serves++) : null, icon: const Icon(Icons.add_circle_outline_rounded)),
          ]),
          if (_serves != base)
            _t(ja ? '元のレシピは$base人分。分量を自動で計算しています。' : 'دستور اصلی برای ${faDigits(base)} نفر است؛ مقدارها خودکار حساب شده‌اند.', ja, size: 11.5, color: CN.textDim),
          for (final ing in maps(e['ingredients']))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 118, child: Text(amountText(ing, base, _serves, ja), key: Key('amount-${ing['n'].hashCode}'), style: (ja ? _ja(13.5, weight: FontWeight.w800, color: CN.accentText) : TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: CN.accentText)))),
                Expanded(child: _t('${ing['n']}${ing['note'] != null ? (ja ? '（${ing['note']}）' : ' (${ing['note']})') : ''}', ja, size: 13.5)),
              ]),
            ),
          h('طرز تهیه', '作り方', Icons.format_list_numbered_rounded),
          // Wrap, not Row: the long Persian label and the read-aloud button do not fit side by side on a phone
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton.icon(
              key: const Key('step-mode'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ja ? Directionality(textDirection: TextDirection.ltr, child: StepModeScreen(entry: e, ja: true)) : StepModeScreen(entry: e, ja: false),
              )),
              icon: const Icon(Icons.play_arrow_rounded),
              label: ja ? RubyLabel('一つずつ表示（タイマーつき）', style: _ja(13.5, weight: FontWeight.w700, color: CN.onPrimary)) : const Text('مرحله‌به‌مرحله با زمان‌سنج'),
            ),
            SpeakButton(key: const Key('recipe-speak'), request: () => SpeakRequest(speakAll, lang: ja ? 'ja' : 'fa', freeOnly: true)),
          ]),
          for (var k = 0; k < steps.length; k++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(radius: 12, backgroundColor: CN.primary.withValues(alpha: 0.18), child: Text(ja ? '${k + 1}' : faDigits(k + 1), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: CN.primaryText))),
                const SizedBox(width: 10),
                Expanded(child: _t(steps[k]['t'] as String? ?? '', ja, size: 14)),
                if (steps[k]['min'] != null) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: TagChip(minutesText((steps[k]['min'] as num).toInt(), ja), icon: Icons.timer_outlined)),
              ]),
            ),
          if ((e['tips'] as List?)?.isNotEmpty == true) ...[
            h('نکته‌ها و اشتباه‌های رایج', 'おいしく作るこつ・よくある失敗', Icons.tips_and_updates_outlined),
            for (final t in (e['tips'] as List)) _Bullet(text: t as String, ja: ja, icon: Icons.check_circle_outline_rounded),
          ],
          if (maps(e['subs']).isNotEmpty) ...[
            h('جایگزین موادی که در ایران پیدا نمی‌شود', '日本で手に入りにくい材料の代わり', Icons.swap_horiz_rounded),
            for (final s in maps(e['subs']))
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: CN.card(),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _t(s['item'] as String? ?? '', ja, size: 13.5, weight: FontWeight.w800, color: CN.accentText),
                  const SizedBox(height: 4),
                  _t(s['use'] as String? ?? '', ja, size: 13.5),
                ]),
              ),
          ],
          const SizedBox(height: 14),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AskAiButton(item: AssistantContext(kind: 'recipe', title: ja ? rubyBase(e['name_ja'] as String? ?? '') : '${e['name_fa']} (${rubyBase(e['name_ja'] as String? ?? '')})', text: rubyBase(e['about'] as String? ?? ''))),
          ),
          SourcesCard(sources: maps(e['sources']), ja: ja),
        ],
      ),
    );
  }
}

class _NoteBox extends StatelessWidget {
  const _NoteBox({required this.icon, required this.color, required this.text, required this.ja});
  final IconData icon;
  final Color color;
  final String text;
  final bool ja;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: 0.4))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: _t(text, ja, size: 13)),
        ]),
      );
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text, required this.ja, required this.icon});
  final String text;
  final bool ja;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 3), child: Icon(icon, size: 16, color: CN.success)),
          const SizedBox(width: 8),
          Expanded(child: _t(text, ja, size: 13.5)),
        ]),
      );
}

// ───────────────────────────── step mode ─────────────────────────────

/// One step per page, big text, a countdown for steps with a time, read-aloud, next / back.
class StepModeScreen extends StatefulWidget {
  const StepModeScreen({super.key, required this.entry, required this.ja});
  final Map<String, dynamic> entry;
  final bool ja;
  @override
  State<StepModeScreen> createState() => _StepModeScreenState();
}

class _StepModeScreenState extends State<StepModeScreen> {
  int _i = 0;
  Timer? _timer;
  int _left = 0; // seconds
  bool _running = false;

  List<Map<String, dynamic>> get _steps => maps(widget.entry['steps']);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _go(int i) {
    _timer?.cancel();
    setState(() {
      _i = i;
      _running = false;
      _left = ((_steps[i]['min'] as num?)?.toInt() ?? 0) * 60;
    });
  }

  void _toggleTimer() {
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
      return;
    }
    if (_left <= 0) _left = ((_steps[_i]['min'] as num?)?.toInt() ?? 0) * 60;
    setState(() => _running = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {
        _left--;
        if (_left <= 0) {
          _left = 0;
          _running = false;
          t.cancel();
          VoiceService.I.speak(SpeakRequest(widget.ja ? '時間です' : 'زمانش رسید', lang: widget.ja ? 'ja' : 'fa', freeOnly: true)).catchError((_) {});
        }
      });
    });
  }

  @override
  void initState() {
    super.initState();
    _left = ((_steps.isEmpty ? null : _steps[0]['min'] as num?)?.toInt() ?? 0) * 60;
  }

  @override
  Widget build(BuildContext context) {
    final ja = widget.ja, s = _steps;
    final step = s[_i];
    final mins = (step['min'] as num?)?.toInt() ?? 0;
    String clock(int sec) {
      final t = '${(sec ~/ 60).toString().padLeft(2, '0')}:${(sec % 60).toString().padLeft(2, '0')}';
      return ja ? t : faDigitsAlways(t);
    }

    return Scaffold(
      appBar: AppBar(title: Text(ja ? '手順 ${_i + 1} / ${s.length}' : 'مرحله‌ی ${faDigits(_i + 1)} از ${faDigits(s.length)}')),
      body: Padding(
        padding: cnPagePadding(context, top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CNProgress(value: (_i + 1) / s.length, minHeight: 5, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 18),
          Expanded(child: SingleChildScrollView(child: _t(step['t'] as String? ?? '', ja, size: 22, weight: FontWeight.w600))),
          if (mins > 0)
            Container(
              key: const Key('step-timer'),
              padding: const EdgeInsets.all(14),
              decoration: CN.card(glow: _running ? CN.primary : null),
              child: Row(children: [
                Icon(Icons.timer_rounded, color: CN.accent),
                const SizedBox(width: 10),
                // a 120-minute soak reads 120:00: scale down instead of pushing the button off a narrow phone
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(clock(_left), key: const Key('timer-clock'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: _left == 0 && !_running ? CN.success : CN.text, fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const Key('timer-toggle'),
                  onPressed: _toggleTimer,
                  icon: Icon(_running ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  label: Text(_running ? (ja ? '一時停止' : 'توقف') : (ja ? 'スタート' : 'شروع')),
                ),
              ]),
            ),
          const SizedBox(height: 12),
          Row(children: [
            OutlinedButton.icon(key: const Key('step-prev'), onPressed: _i > 0 ? () => _go(_i - 1) : null, icon: Icon(backChevron), label: Text(ja ? '前へ' : 'قبلی')),
            const Spacer(),
            SpeakButton(request: () => SpeakRequest(rubyBase(step['t'] as String? ?? ''), lang: ja ? 'ja' : 'fa', freeOnly: true)),
            const Spacer(),
            FilledButton.icon(
              key: const Key('step-next'),
              onPressed: _i < s.length - 1 ? () => _go(_i + 1) : () => Navigator.of(context).maybePop(),
              icon: Icon(_i < s.length - 1 ? forwardChevron : Icons.check_rounded),
              iconAlignment: IconAlignment.end,
              label: Text(_i < s.length - 1 ? (ja ? '次へ' : 'بعدی') : (ja ? 'できあがり' : 'تمام')),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// The «آشپزی ژاپنی / イラン料理» tile at the top of the culture screen.
class CookingTile extends StatelessWidget {
  const CookingTile({super.key, required this.ja});
  final bool ja;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: LearnTile(
          key: const Key('cooking-tile'),
          glyph: ja ? '食' : '料',
          jaTitle: ja,
          title: ja ? 'イラン料理' : 'آشپزی ژاپنی',
          subtitle: ja ? 'おかしと料理100品以上：分量・作り方・材料の代わり・写真' : 'بیش از ۱۰۰ شیرینی و غذای ژاپنی: مواد، طرز تهیه، جایگزین مواد، عکس',
          badge: NewBadge(item: const {'_new': true, 'updated': '2026-12-29'}, ja: ja),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ja ? const CookingScreenJa() : const CookingScreen())),
        ),
      );
}

/// Opens the assistant about cooking (used by deep links from elsewhere).
void askAiAboutCooking(BuildContext context, String dish, bool ja) => openAssistant(context, AssistantContext(kind: 'recipe', title: dish));
