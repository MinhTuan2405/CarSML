# Usage: python3 tools/laws/find.py <regex> <text file>... : in số trang và dòng khớp (bỏ khoảng trắng khi so nếu thêm --nospace)
import re, sys
args = [a for a in sys.argv[1:] if a != '--nospace']; ns = '--nospace' in sys.argv
rx = re.compile(args[0])
for f in args[1:]:
    page = 0
    for line in open(f, encoding='utf-8'):
        m = re.match(r'=== trang (\d+)', line)
        if m: page = int(m.group(1)); continue
        s = re.sub(r'\s+', '', line) if ns else line
        if rx.search(s): print(f"{f.split('__')[-1][:40]} tr.{page}: {line.strip()[:170]}")
