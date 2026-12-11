"""Show where two marp HTML outputs differ, split at tag boundaries."""
import difflib, re, sys
def toks(p):
    s = open(p, encoding="utf-8").read()
    s = re.sub(r"data-marpit-scope-[A-Za-z0-9]+", "data-marpit-scope-KEY", s)
    s = re.sub(r"(@keyframes [A-Za-z0-9_-]+?-)[A-Za-z0-9]{8}\b", r"\1KEY", s)
    # separate <style>/<script> bodies on ; and } for readable diffs
    out = []
    for part in re.split(r"(<[^>]*>)", s):
        if not part: continue
        if part.startswith("<"): out.append(part)
        else: out.extend(x for x in re.split(r"(?<=[;}])", part) if x)
    return out
a, b = toks(sys.argv[1]), toks(sys.argv[2])
limit = int(sys.argv[3]) if len(sys.argv) > 3 else 40
n = 0
for line in difflib.unified_diff(a, b, "ref", "mbt", n=1, lineterm=""):
    print(line[:300]); n += 1
    if n > limit: print("..."); break
