import re
def classify(src, a):
    lines = src[:a].split('\n')
    cur = len(lines) - 1
    def hdr(indent):
        for i in range(cur, -1, -1):
            l = lines[i] if i < cur else lines[i]
            s = l.rstrip()
            if not s.strip() or s.strip().startswith(('//', '@', '}', ')', ']')):
                continue
            ind = len(s) - len(s.lstrip())
            if ind == indent:
                return s, i
        return '', -1
    top, ti = hdr(0)
    if re.match(r'^(const|final|var|late)\b', top) or (re.match(r'^[\w<>,?\s]+\s+\w+\s*=', top) and '(' not in top.split('=')[0]):
        return 'STATIC:' + top[:60]
    if re.match(r'^(abstract\s+|sealed\s+|final\s+)?(class|enum|extension|mixin)\b', top):
        if top.lstrip().startswith('enum'):
            # enum value args vs methods: if a line at indent 2 header is a method, it's code
            m, mi = hdr(2)
            if mi > ti and re.match(r'^\s{2}(static\s+)?(const|final|late|var)\b', m):
                return 'STATIC:' + m.strip()[:60]
            if mi > ti and ('(' in m and (m.rstrip().endswith('{') or '=>' in m)) and not re.match(r'^\s{2}[a-z]\w*\(', m):
                return 'CODE'
            return 'STATIC:enum ' + m.strip()[:50]
        m, mi = hdr(2)
        if mi > ti and re.match(r'^\s{2}(static\s+)?(const|final|late|var)\b', m) and '=>' not in m.split('=')[0]:
            if re.search(r'\bget\b|\(', m.split('=')[0]):
                return 'CODE'
            return 'STATIC:' + m.strip()[:60]
    return 'CODE'
