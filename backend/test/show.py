import json,sys
d=json.load(open(sys.argv[1]))
for c in d.get("cases",[]):
    o=c["output"]
    print("=====",c["id"],c["status"],"calls",c["upstream_calls"])
    if c["status"]!=200: print(json.dumps(o,ensure_ascii=False)[:600]); continue
    print("SRC:",o["source_text"])
    print("NAT:",o["translation_natural"])
    if o.get("translation_literal"): print("LIT:",o["translation_literal"])
    for ch in o["chunks"]:
        for n in ch["notes"]: print("  note[%s] %s: %s"%(n["type"],n["span"],n["note_fa"]))
    for u in o["uncertainty"]: print("  UNC",json.dumps(u,ensure_ascii=False))
    print("  QA",json.dumps(o["qa"],ensure_ascii=False), o["providers_used"], "chunks",len(o["chunks"]), "events", o.get("router_events"))
for k in ("analyze","dict"):
    if k in d: print("=====",k); print(json.dumps(d[k],ensure_ascii=False,indent=1)[:6000])
