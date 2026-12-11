# Shows the first difference of each failed `assert_eq` in moon test output.
import sys, re, json
for line in open(sys.argv[1]):
    m = re.search(r'test (.*?) failed: .*?FAILED: `(".*")\s*!=\s*(".*")`', line)
    if not m: continue
    try:
        a, b = json.loads(m.group(2)), json.loads(m.group(3))
    except Exception:
        print(m.group(1), 'unparsable'); continue
    i = next((k for k in range(min(len(a), len(b))) if a[k] != b[k]), min(len(a), len(b)))
    w = int(sys.argv[2]) if len(sys.argv) > 2 else 90
    print(m.group(1)[:60]); print('  got :', a[max(0,i-w):i+w]); print('  want:', b[max(0,i-w):i+w])
