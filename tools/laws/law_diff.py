# So từng điều của Luật 36/2024/QH15 bản gốc (Công báo 977-980) với Văn bản hợp nhất 55/VBHN-VPQH.
# Usage: python3 tools/laws/law_diff.py   (chạy fetch.py trước)
import re, os, difflib
from sources import WORK
T = str(WORK / 'text')
def load(*names):
    return '\n'.join(open(os.path.join(T, n), encoding='utf-8').read() for n in names)
def clean(t, vbhn):
    out = []
    for page in re.split(r'\n=== trang \d+\n', t):
        lines = page.split('\n')
        # bỏ dòng đầu trang Công báo và số trang
        lines = [l for l in lines if not re.match(r'\s*(\d+\s*)?CÔNG BÁO/Số', l) and not re.fullmatch(r'\s*\d{1,3}\s*', l)
                 and not re.match(r'(Ký bởi|Cơ quan|Ngày ký|Người ký|Email|Thời gian ký):', l)]
        if vbhn:  # chú thích cuối trang bắt đầu bằng "<số> Khoản/Điểm/Cụm từ/Luật ..." sau một dòng trống
            for i, l in enumerate(lines):
                if re.match(r'\d{1,2} (Khoản|Điểm|Cụm từ|Luật|Điều|Đoạn|Tên|Chương|Mục) ', l) and (i == 0 or not lines[i-1].strip()):
                    lines = lines[:i]; break
        out += lines
    return '\n'.join(out)
def articles(t):
    parts = re.split(r'\n(?=Điều \d+\. )', t); d = {}
    for p in parts:
        m = re.match(r'Điều (\d+)\. ', p)
        if m and int(m.group(1)) not in d: d[int(m.group(1))] = p
    return d
def norm(s, vbhn):
    s = re.sub(r'\s+', ' ', s)
    if vbhn: s = re.sub(r'(?<=[^\W\d_]|[\)”"])\d{1,2}(?=[ ,.;:)])', '', s)  # số chú thích dính sau chữ
    if vbhn: s = re.sub(r'(?<=\d\.)\d{1,2} ', ' ', s); s = re.sub(r'(?<=\d[a-z]\.)\d{1,2} ', ' ', s)
    return re.sub(r'\s+', ' ', s).strip()
a = articles(clean(load('luat36__36-2024-qh15.txt', 'luat36__36-2024-qh15_tiep.txt'), False))
b = articles(clean(load('vbhn55__55-VBHN-VPQH_congbao_193.txt'), True))
print('điều bản gốc', len(a), 'điều bản hợp nhất', len(b))
for n in sorted(set(a) | set(b)):
    x, y = norm(a.get(n, ''), False), norm(b.get(n, ''), True)
    if x == y: continue
    sm = difflib.SequenceMatcher(None, x, y, autojunk=False)
    ch = [(x[i1:i2], y[j1:j2]) for op, i1, i2, j1, j2 in sm.get_opcodes() if op != 'equal']
    print(f'\nĐiều {n}: {len(ch)} chỗ khác')
    for o, w in ch[:12]: print('   gốc:', repr(o[:160]), '-> hợp nhất:', repr(w[:160]))
