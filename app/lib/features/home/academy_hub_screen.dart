import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';

/// Entry to the writing academy (the academy screens themselves live in features/academy).
class AcademyHubScreen extends StatelessWidget {
  const AcademyHubScreen({super.key});

  static const _items = [
    ('hiragana', 'あ', 'آکادمی هیراگانا', '۴۶ حرف پایه + صداداری‌ها؛ ترتیب خطوط متحرک'),
    ('katakana', 'ア', 'آکادمی کاتاکانا', 'برای واژه‌های خارجی و صداها'),
    ('kanji', '漢', 'آکادمی کانجی', 'معنی فارسی، خوانش‌ها، اجزا و سطح آزمون JLPT'),
    ('practice', '筆', 'تمرین نگارش', 'با انگشت بنویسید و خطاهای ترتیب و جهت را ببینید'),
    ('/grammar', '文', 'گرامر ژاپنی', 'JLPT N5 تا N1: توضیح، مثال صوتی، سه لحن، تمرین و آزمونک'),
    ('/my-sentence', '私', 'جمله‌ی خودم', 'جمله‌ات را بنویس؛ تکه‌به‌تکه بشنو، بخوان، بنویس'),
    ('/dialogues', '話', 'دیالوگ‌ها', 'گفتگوهای صوتی با همه‌ی سن‌ها و یک بخش تخیلی'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('آکادمی نگارش'), actions: const [NetIndicator(compact: true)]),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          for (var i = 0; i < _items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: PressableCard(
                onTap: () => _items[i].$1.startsWith('/') ? context.push(_items[i].$1) : context.go('/academy/${_items[i].$1}'),
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: CN.crimson.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: CN.crimson.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        _items[i].$2,
                        style: JaText.style(size: 40, weight: FontWeight.w700, color: CN.crimson),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_items[i].$3, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(_items[i].$4, style: TextStyle(fontSize: 12.5, color: CN.pearlDim)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_left_rounded, color: CN.pearlDim),
                  ],
                ),
              ).stagger(i),
            ),
          const SizedBox(height: 4),
          const GoldNote(text: 'داده‌های ترتیب خطوط از KanjiVG است و بدون اینترنت کار می‌کند.').stagger(5),
        ],
      ),
    );
  }
}
