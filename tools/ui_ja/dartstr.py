"""Minimal Dart lexer: finds string literals (with spans), skipping comments. Handles raw, triple-quoted,
interpolation (${...} nesting with strings inside)."""
import re

FA = re.compile(r'[\u0600-\u06FF]')


def strings(src: str):
    """Yield (start, end) of every top-level string literal (end exclusive), including nested ones inside ${}."""
    out = []
    i, n = 0, len(src)

    def read_string(i):
        # src[i] is r or quote
        raw = False
        if src[i] == 'r':
            raw = True
            i += 1
        q = src[i]
        triple = src[i:i + 3] == q * 3
        j = i + (3 if triple else 1)
        while j < n:
            if triple and src[j:j + 3] == q * 3:
                return j + 3
            if not triple and src[j] == q:
                return j + 1
            if not triple and src[j] == '\n':
                return j  # broken
            if not raw and src[j] == '\\':
                j += 2
                continue
            if not raw and src[j:j + 2] == '${':
                j = read_code(j + 2, '}')
                continue
            j += 1
        return j

    def read_code(j, close):
        depth = 0
        while j < n:
            c = src[j]
            if src[j:j + 2] == '//':
                j = src.find('\n', j)
                if j < 0:
                    return n
                continue
            if src[j:j + 2] == '/*':
                k = src.find('*/', j + 2)
                j = n if k < 0 else k + 2
                continue
            if c in '\'"' or (c == 'r' and j + 1 < n and src[j + 1] in '\'"' and not (src[j - 1].isalnum() or src[j - 1] == '_')):
                e = read_string(j)
                out.append((j, e))
                j = e
                continue
            if c == '{':
                depth += 1
            elif c == '}':
                if depth == 0 and close == '}':
                    return j + 1
                depth -= 1
            j += 1
        return j

    read_code(0, None)
    return sorted(out)


def units(src: str):
    """Group adjacent literals (implicit concatenation) into units. Returns list of (start, end, [spans])."""
    ss = [s for s in strings(src)]
    # drop nested strings (inside another's span)
    top = []
    for s in ss:
        if top and s[0] < top[-1][1]:
            continue
        top.append(s)
    res = []
    for s in top:
        if res and re.fullmatch(r'\s*', src[res[-1][1]:s[0]]):
            res[-1] = (res[-1][0], s[1], res[-1][2] + [s])
        else:
            res.append((s[0], s[1], [s]))
    return res
