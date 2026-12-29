"""Shared helpers for the course sources (tools/course/src). L(...) is one lesson as a plain dict; the build
(tools/course/build_course.py) renders and checks it."""


def L(**k):
    k.setdefault('x', [])
    k.setdefault('w', [])
    k.setdefault('s', [])
    k.setdefault('g', [])
    k.setdefault('err', [])
    k.setdefault('d', [])
    k.setdefault('sens', [])
    k.setdefault('age', 0)
    return k


def S(**k):
    """One sensitive item (spec «بدون سانسور»): w original, tr exact translation, lit literal meaning, imp implied
    meaning, lvl intensity 1 (mild) … 5 (very strong), reg register, use real usage, ex (sentence, translation),
    diff difference from similar words, cult cultural note, ok when it is fine / offensive, src source(s);
    slur=True → explained only, never used in an exercise."""
    k.setdefault('slur', False)
    return k
