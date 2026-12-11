# Normalizes a marp HTML output for comparison with the reference marp-cli:
# random scope keys and keyframe suffixes, KaTeX's hidden MathML branch, and
# MathJax SVG bodies (drawn by katex-parser's renderer, not MathJax) are
# masked.
import re, sys
s = open(sys.argv[1], encoding='utf-8').read()
s = re.sub(r'data-marpit-scope-[A-Za-z0-9]+', 'data-marpit-scope-KEY', s)
s = re.sub(r'(-)[A-Za-z0-9]{8}([ ,;){}"])', r'\1KEY\2', s)
s = re.sub(r'<span class="katex-mathml">.*?</math></span>', '[MathML]', s, flags=re.S)
s = re.sub(r'(<mjx-container[^>]*>)<svg style="([^"]*)"[^>]*>.*?</svg></mjx-container>',
           lambda m: m.group(1) + '[SVG ' + re.sub(r'[-0-9.]+ex', 'Nex', m.group(2)) + ']', s, flags=re.S)
sys.stdout.write(s)
