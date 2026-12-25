# Chuẩn hóa văn bản đã trích từ PDF để dò trích dẫn: bỏ dòng đầu trang Công báo, số trang, ghép dòng, gộp khoảng trắng.
# Dùng như module: norm(text) -> str ; hoặc python3 tools/laws/norm.py <file.txt> [mẫu bắt đầu] [số ký tự]
import re, sys
def norm(t):
    out = []; L = [l.strip() for l in t.split('\n')]; L = [l for l in L if l]
    for i, s in enumerate(L):
        mark = lambda x: x.startswith('=== trang') or x.startswith('CÔNG BÁO/Số')
        if mark(s): continue
        # số trang đứng ngay cạnh dòng đầu trang; số trong bảng thì giữ
        if re.fullmatch(r'\d{1,3}', s) and ((i > 0 and mark(L[i - 1])) or (i + 1 < len(L) and mark(L[i + 1]))): continue
        out.append(s)
    return re.sub(r'\s+', ' ', ' '.join(out))
if __name__ == '__main__':
    t = norm(open(sys.argv[1], encoding='utf-8').read())
    i = t.find(sys.argv[2]) if len(sys.argv) > 2 else 0
    n = int(sys.argv[3]) if len(sys.argv) > 3 else 3000
    print(t[i:i + n] if i >= 0 else 'KHÔNG THẤY')
