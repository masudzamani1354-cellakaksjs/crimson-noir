#!/usr/bin/env python3
"""One-off generator (2026-12-31): new law entries + sources for the «قوانین» / 法律ガイド packs.
Writes data/laws/src/18_more_jp.yaml, data/laws/src/19_more_ir.yaml, appends new sources to data/laws/sources.yaml
(e-Gov law ids and current revision ids read from the e-Gov API v2 at run time) and adds new topics to
data/laws/categories.yaml. Facts were read in the cited statutes on the day (e-Gov / qavanin.ir / MOFA / embassy)."""
import json, re, sys, urllib.parse, urllib.request, yaml, pathlib

ROOT = pathlib.Path(__file__).resolve().parents[3]
DATA = ROOT / 'data/laws'
TODAY = '2026-12-31'

# ── new sources ────────────────────────────────────────────────────────────────────────────────────────
EGOV_NEW = {  # id: (law title on e-Gov, fa title, ja title)
 'egov_bunkazai': ('文化財保護法', 'قانون حفاظت از میراث فرهنگی ژاپن (文化財保護法)', '文化財保護法'),
 'egov_choju': ('鳥獣の保護及び管理並びに狩猟の適正化に関する法律', 'قانون حفاظت از پرندگان و جانوران وحشی و شکار (鳥獣保護管理法)', '鳥獣保護管理法'),
 'egov_gyogyo': ('漁業法', 'قانون ماهیگیری ژاپن (漁業法)', '漁業法'),
 'egov_senkyo': ('公職選挙法', 'قانون انتخابات ژاپن (公職選挙法)', '公職選挙法'),
 'egov_maiso': ('墓地、埋葬等に関する法律', 'قانون گورستان و خاکسپاری (墓地埋葬法)', '墓地、埋葬等に関する法律'),
 'egov_shaken': ('道路運送車両法', 'قانون وسایل نقلیه‌ی جاده‌ای (道路運送車両法؛ معاینه‌ی فنی)', '道路運送車両法'),
 'egov_meitei_law': ('酒に酔つて公衆に迷惑をかける行為の防止等に関する法律', 'قانون جلوگیری از مزاحمت افراد مست در جامعه', '酒に酔つて公衆に迷惑をかける行為の防止等に関する法律'),
 'egov_jitensha': ('自転車の安全利用の促進及び自転車等の駐車対策の総合的推進に関する法律', 'قانون استفاده‌ی امن از دوچرخه و پارک دوچرخه (自転車法)', '自転車法'),
 'egov_ticket': ('特定興行入場券の不正転売の禁止等による興行入場券の適正な流通の確保に関する法律', 'قانون منع فروش غیرمجاز بلیت (チケット不正転売禁止法)', 'チケット不正転売禁止法'),
 'egov_deai': ('インターネット異性紹介事業を利用して児童を誘引する行為の規制等に関する法律', 'قانون سایت‌های آشنایی اینترنتی (出会い系サイト規制法)', '出会い系サイト規制法'),
 'egov_meiwaku_mail': ('特定電子メールの送信の適正化等に関する法律', 'قانون ایمیل تبلیغاتی (特定電子メール法)', '特定電子メール法'),
 'egov_shohisha_keiyaku': ('消費者契約法', 'قانون قرارداد مصرف‌کننده (消費者契約法)', '消費者契約法'),
 'egov_pl': ('製造物責任法', 'قانون مسئولیت تولیدکننده (製造物責任法)', '製造物責任法'),
 'egov_sozoku': ('相続税法', 'قانون مالیات بر ارث و هدیه (相続税法)', '相続税法'),
 'egov_sotokusoti': ('租税特別措置法', 'قانون اقدامات ویژه‌ی مالیاتی (租税特別措置法)', '租税特別措置法'),
 'egov_jidoteate': ('児童手当法', 'قانون کمک‌هزینه‌ی کودک (児童手当法)', '児童手当法'),
 'egov_gyakutai': ('児童虐待の防止等に関する法律', 'قانون پیشگیری از کودک‌آزاری (児童虐待防止法)', '児童虐待の防止等に関する法律'),
 'egov_yobosesshu': ('予防接種法', 'قانون واکسیناسیون (予防接種法)', '予防接種法'),
 'egov_zoki': ('臓器の移植に関する法律', 'قانون پیوند عضو (臓器移植法)', '臓器の移植に関する法律'),
 'egov_shunohozon': ('絶滅のおそれのある野生動植物の種の保存に関する法律', 'قانون حفاظت از گونه‌های در خطر انقراض (種の保存法)', '種の保存法'),
 'egov_tekiou': ('気候変動適応法', 'قانون سازگاری با تغییر اقلیم (気候変動適応法؛ هشدار گرمازدگی)', '気候変動適応法'),
 'egov_ikukyu': ('育児休業、介護休業等育児又は家族介護を行う労働者の福祉に関する法律', 'قانون مرخصی نگهداری کودک و مراقبت از خانواده (育児・介護休業法)', '育児・介護休業法'),
 'egov_anei': ('労働安全衛生法', 'قانون ایمنی و بهداشت کار (労働安全衛生法)', '労働安全衛生法'),
 'egov_rodokumiai': ('労働組合法', 'قانون سندیکاهای کارگری (労働組合法)', '労働組合法'),
 'egov_paato': ('短時間労働者及び有期雇用労働者の雇用管理の改善等に関する法律', 'قانون کارگران پاره‌وقت و قراردادی (パートタイム・有期雇用労働法)', 'パートタイム・有期雇用労働法'),
 'egov_kappu': ('割賦販売法', 'قانون فروش قسطی و کارت اعتباری (割賦販売法)', '割賦販売法'),
}
QAV_NEW = {  # id: (ids, articles, fa title, ja title, url host)
 'qav_road': ('18340327761809453667', ['163', '164', '169', '171', '172', '220'], 'آیین‌نامه‌ی راهنمایی و رانندگی (۱۳۸۴)', '道路交通規則（2005年）'),
 'qav_sabt': ('15795123947496296009', ['12', '15'], 'قانون ثبت احوال (۱۳۵۵)', '身分登録法（1976年）'),
 'qav_unemp': ('1010273200061683763', ['1', '6', '7'], 'قانون بیمه‌ی بیکاری (۱۳۶۹)', '失業保険法（1990年）'),
 'qav_copyright': ('9522486759498343498', ['12', '23'], 'قانون حمایت حقوق مؤلفان و مصنفان و هنرمندان (۱۳۴۸)', '著作者・芸術家の権利保護法（1970年）'),
 'qav_ecommerce': ('15700719202226051269', ['33', '37', '38', '58', '59'], 'قانون تجارت الکترونیکی (۱۳۸۲)', '電子商取引法（2004年）'),
 'qav_socialsec': ('15217005284570186428', ['60', '65'], 'قانون تأمین اجتماعی (۱۳۵۴)', '社会保障法（1975年）'),
}
PAGE_NEW = {
 'embjp_ir_anzen': ('https://www.ir.emb-japan.go.jp/files/100539246.pdf', 'سفارت ژاپن در ایران: راهنمای ایمنی و پیشگیری از جرم (۲۰۲۳)', '在イラン日本国大使館「防犯及び安全対策の手引き」（2023年7月）', '在イラン日本国大使館'),
}


def egov(title):
    u = 'https://laws.e-gov.go.jp/api/2/laws?' + urllib.parse.urlencode({'law_title': title})
    d = json.load(urllib.request.urlopen(urllib.request.Request(u, headers={'Accept': 'application/json'}), timeout=60))
    for l in d.get('laws', []):
        if l['revision_info']['law_title'] == title:
            return l['law_info']['law_id'], l['revision_info']['law_revision_id']
    raise SystemExit(f'e-Gov: {title} not found')


def new_sources():
    out = {}
    for sid, (title, fa, ja) in EGOV_NEW.items():
        lid, rev = egov(title)
        out[sid] = {'kind': 'egov', 'law_id': lid, 'revision': rev, 'url': f'https://laws.e-gov.go.jp/law/{lid}',
                    'title': {'fa': fa, 'ja': ja}, 'publisher': 'e-Gov 法令検索 (デジタル庁)', 'official': True, 'checked': TODAY}
    for sid, (ids, arts, fa, ja) in QAV_NEW.items():
        out[sid] = {'kind': 'qavanin', 'ids': ids, 'articles': arts, 'url': f'https://qavanin.ir/Law/TreeText/?IDS={ids}',
                    'title': {'fa': fa, 'ja': ja}, 'publisher': 'سامانه ملی قوانین و مقررات', 'official': True, 'checked': TODAY}
    for sid, (url, fa, ja, pub) in PAGE_NEW.items():
        out[sid] = {'kind': 'page', 'url': url, 'title': {'fa': fa, 'ja': ja}, 'publisher': pub, 'official': True, 'checked': TODAY}
    return out


# ── new topics per category ───────────────────────────────────────────────────────────────────────────
NEW_TOPICS = {
 'residence': ['naturalization', 'deportation'],
 'police': ['self_defense', 'trespass', 'false_report', 'begging', 'forgery', 'bribery', 'kidnapping', 'abandonment', 'drunk_public'],
 'work': ['overtime_pay', 'weekly_rest', 'night_work', 'child_labour', 'maternity_leave', 'childcare_leave', 'wage_payment', 'written_conditions', 'health_checkup', 'labour_union', 'part_time_equal'],
 'driving': ['hit_and_run', 'pedestrian_crossing', 'car_inspection', 'bicycle_registration'],
 'online': ['ticket_resale', 'dating_sites', 'spam_email'],
 'consumer': ['consumer_contract', 'product_liability'],
 'tax': ['inheritance_tax', 'gift_tax', 'furusato_nozei', 'year_end_adjustment'],
 'family': ['inheritance', 'wills', 'name_after_marriage', 'child_allowance', 'corporal_punishment', 'adoption', 'death_registration', 'cremation_burial'],
 'emergency': ['heatstroke_alert', 'evacuation_levels', 'high_medical_costs', 'vaccination', 'organ_donation'],
 'weapons': ['swords', 'crossbow'],
 'customs': ['wildlife_cites'],
 'public': ['cultural_property', 'hunting', 'animal_cruelty', 'voting_rights'],
}


from work_laws_helpers import J, I  # noqa: E402,F401
from work_laws_jp import JP  # noqa: E402
from work_laws_ir import IR  # noqa: E402


def main():
    src = new_sources()
    text = (DATA / 'sources.yaml').read_text(encoding='utf-8')
    have = set(re.findall(r'^([a-z0-9_]+):', text, re.M))
    add = {k: v for k, v in src.items() if k not in have}
    if add:
        text = text.rstrip('\n') + '\n# ── 2026-12-31: sources for the entries in src/18_more_jp.yaml and src/19_more_ir.yaml\n' + \
            yaml.safe_dump(add, allow_unicode=True, sort_keys=False, width=1000, default_flow_style=None)
        (DATA / 'sources.yaml').write_text(text, encoding='utf-8')
    cats = yaml.safe_load((DATA / 'categories.yaml').read_text(encoding='utf-8'))
    ctext = (DATA / 'categories.yaml').read_text(encoding='utf-8')
    for c in cats:
        extra = [t for t in NEW_TOPICS.get(c['id'], []) if t not in c['topics']]
        if extra:
            old = 'topics: [' + ', '.join(c['topics']) + ']'
            assert old in ctext, (c['id'], old)
            ctext = ctext.replace(old, 'topics: [' + ', '.join(c['topics'] + extra) + ']')
    (DATA / 'categories.yaml').write_text(ctext, encoding='utf-8')
    for name, area, entries in (('18_more_jp.yaml', 'more Japan entries (v3, 2026-12-31)', JP), ('19_more_ir.yaml', 'more Iran entries (v3, 2026-12-31)', IR)):
        doc = {'area': area, 'entries': entries}
        (DATA / 'src' / name).write_text(yaml.safe_dump(doc, allow_unicode=True, sort_keys=False, width=1000), encoding='utf-8')
        print(name, len(entries))


if __name__ == '__main__':
    main()
