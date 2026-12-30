"""Entry builders for work_laws_gen.py."""


def J(topic, sev, sources, refs, fa_title, fa_summary, body, example, term, ja_title, ja_summary):
    """A Japan entry (shown on the Persian-speaker side)."""
    e = {'id': f'jp.{topic}', 'topic': topic, 'country': 'jp', 'severity': sev, 'sources': sources, 'refs': refs,
         'fa': {'title': fa_title, 'summary': fa_summary, 'body': body, 'example': example},
         'ja': {'title': ja_title, 'summary': ja_summary}}
    if term:
        e['fa']['terms'] = [{'t': term[0], 'e': term[1]}]
    return e


def I(topic, sev, sources, refs, ja_title, ja_summary, body, example, fa_title, fa_summary, status=None):
    """An Iran entry (shown on the Japanese-speaker side)."""
    e = {'id': f'ir.{topic}', 'topic': topic, 'country': 'ir', 'severity': sev, 'sources': sources, 'refs': refs,
         'ja': {'title': ja_title, 'summary': ja_summary, 'body': body, 'example': example},
         'fa': {'title': fa_title, 'summary': fa_summary}}
    if status:
        e['status'] = status
    return e


