# Dựng data/laws/vietnam/*.json từ toàn văn đã tải. Chạy fetch.py trước, xem README.md cạnh file này.
# Dùng (từ gốc repo): python3 tools/laws/build_laws.py [thư mục ra, mặc định data/laws/vietnam]
# Mọi trích dẫn (quote) được CẮT từ văn bản đã tải, không gõ tay: script dừng nếu không tìm thấy mốc.
# Mức phạt đọc từ câu đầu của khoản, điểm trừ đọc từ khoản 16 Điều 6; số gõ tay trong bảng dưới chỉ để so lại.
import json, re, sys, pathlib
from norm import norm
from sources import FILES, LAWS, WORK, text_file
OUT = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else LAWS
TODAY = '2026-12-25'

# ---------------------------------------------------------------- văn bản đã tải
LOG = json.loads((WORK / 'fetched.json').read_text(encoding='utf-8'))

def text_of(name):
    raw = text_file(name).read_text(encoding='utf-8')
    return norm(raw), raw.count('=== trang')

TXT, PAGES = {}, {}
for k, (f, has_text, url) in FILES.items():
    assert url in LOG, f'chưa tải {f}: chạy tools/laws/fetch.py'
    if has_text: TXT[k], PAGES[k] = text_of(f)
URL = {k: url for k, (f, has_text, url) in FILES.items()}

MISS = []
def cut(key, start, end=None, n=None):
    """Đoạn nguyên văn trong văn bản `key`, từ mốc `start` tới hết mốc `end`."""
    t = TXT[key]; i = t.find(start)
    if i < 0: MISS.append((key, 'start', start)); return ''
    if end is None: return t[i:i + len(start)].strip()
    j = t.find(end, i)
    if j < 0: MISS.append((key, 'end', start, end)); return ''
    return t[i:j + len(end)].strip()

# ---------------------------------------------------------------- Điều 6 Nghị định 168
LETTERS = 'a b c d đ e g h i k l m n o p q'.split()
def article(key, n, title):
    t = TXT[key]; i = t.find(f'Điều {n}. {title}'); assert i >= 0, (key, n)
    j = t.find(f'Điều {n + 1}. ', i + 10); return t[i:j if j > 0 else None]
D6 = article('n168a', 6, 'Xử phạt')
def clauses(a, last):
    out = {}; pos = 0; marks = []
    for k in range(1, last + 1):
        m = re.compile(r'(?<=[.:;”"]) %d\. ' % k).search(a, pos) or re.compile(r' %d\. ' % k).search(a, pos)
        assert m, k; marks.append((k, m.start() + 1)); pos = m.end()
    for (k, s), nxt in zip(marks, marks[1:] + [(None, len(a))]): out[k] = a[s:nxt[1]].strip()
    return out
K6 = clauses(D6, 16)
def points_of(text):
    out = {}; pos = 0
    for L in LETTERS:
        m = re.compile(r'(?<=[:;.]) %s\) ' % L).search(text, pos)
        if not m: break
        out[L] = m.start() + 1; pos = m.end()
    keys = list(out); res = {}
    for a, b in zip(keys, keys[1:] + [None]): res[a] = text[out[a]:out[b] if b else None].strip()
    return res
P6 = {k: points_of(v) for k, v in K6.items()}
def fine_of(k):
    m = re.match(r'%d\. Phạt tiền từ ([\d.]+) đồng đến ([\d.]+) đồng' % k, K6[k]); assert m, K6[k][:80]
    return int(m.group(1).replace('.', '')), int(m.group(2).replace('.', ''))
# khoản 16: điểm trừ
DEDUCT = {}
for L, txt in P6[16].items():
    m = re.search(r'quy định tại (.+?) Điều này bị trừ điểm giấy phép lái xe (\d+) điểm', txt); assert m, txt
    pts = int(m.group(2))
    acc = []
    for t in re.finditer(r'điểm ([a-zđ])\b|khoản (\d+)', m.group(1)):
        if t.group(1): acc.append(t.group(1))
        else:
            for x in (acc or ['*']): DEDUCT[(int(t.group(2)), x)] = (pts, L)
            acc = []
    assert not acc, txt
def deduct(k, p):
    return DEDUCT.get((k, p)) or DEDUCT.get((k, '*')) or (0, None)

U168 = URL['n168a']
ROWS = {'penalties': [], 'traffic_rules': [], 'speed_limits': [], 'following_distance': [], 'application_rules': []}

def row(file, **r):
    base = {'id': None, 'behaviour': '', 'document': '', 'article': '', 'clause': '', 'point': '', 'effective_from': None, 'effective_to': None,
            'vehicle': '', 'road': '', 'context': '', 'trigger': '', 'exceptions': '', 'evidence': '',
            'fine_min_vnd': None, 'fine_max_vnd': None, 'points': None, 'extra': '', 'description': '', 'quote': '', 'url': '',
            'checked_on': TODAY, 'status': 'da_doi_chieu', 'unverified': ''}
    extra_keys = [k for k in r if k not in base]
    base.update(r); out = {k: base[k] for k in list(base)[:21]}
    for k in extra_keys: out[k] = r[k]
    for k in ('checked_on', 'status', 'unverified'): out[k] = base[k]
    ROWS[file].append(out); return out

A238_19 = article('n238', 19, 'Bổ sung, thay thế')
def a238(n):
    m = re.search(r'(?<= )%d\. (.+?)(?= %d\. |$)' % (n, n + 1), A238_19); assert m, n
    return f'{n}. ' + m.group(1).strip()
AMEND = {  # (khoản, điểm) -> (khoản của Điều 19 NĐ 238, tóm tắt thay đổi)
 (2, 'a'): (2, 'Thêm hành vi "chuyển làn đường không bảo đảm khoảng cách an toàn với xe phía trước, xe phía sau, xe hai bên" vào điểm này; mức phạt giữ nguyên.'),
 (5, 'g'): (2, 'Thêm hành vi "chuyển làn đường không bảo đảm khoảng cách an toàn với xe phía trước, xe phía sau, xe hai bên" vào điểm này; mức phạt và điểm trừ giữ nguyên.'),
 (5, 'i'): (3, 'Thêm trường hợp "có quy định cấm của cấp có thẩm quyền đối với loại phương tiện đang điều khiển"; mức phạt và điểm trừ giữ nguyên.'),
 (7, 'c'): (4, 'Thêm "dải dừng xe khẩn cấp" bên cạnh "làn dừng xe khẩn cấp"; mức phạt và điểm trừ giữ nguyên.'),
}

def pen(k, p, behaviour, road, context, trigger, exceptions, evidence, description, fine, pts, part=None, extra='', params=None):
    """Một dòng mức phạt của Điều 6. `part` = (mốc đầu, mốc cuối) để chỉ trích một vế của điểm; không ghi thì trích cả điểm."""
    full = P6[k][p] if p else K6[k]; q = full
    if part:
        i = full.find(part[0]); assert i >= 0, (k, p, part); j = full.find(part[1], i); assert j >= 0, (k, p, part)
        q = full[i:j + len(part[1])]
    fmin, fmax = fine_of(k); assert (fmin, fmax) == fine, (k, p, fmin, fmax, fine)
    d, dl = deduct(k, p or '*'); assert d == pts, (k, p, d, pts)
    head = re.match(r'%d\. (Phạt tiền từ [\d.]+ đồng đến [\d.]+ đồng)' % k, K6[k]).group(1)
    code = '-' + {'đ': 'DD'}.get(p, p.upper()) if p else ''
    common = dict(behaviour=behaviour, document='nd-168-2024', article='Điều 6', clause=f'khoản {k}', point=(f'điểm {p}' if p else ''),
                  vehicle='o_to', road=road, context=context, trigger=trigger, exceptions=exceptions, evidence=evidence,
                  fine_min_vnd=fmin, fine_max_vnd=fmax, points=pts, extra=extra, description=description, quote=q, url=U168,
                  fine_quote=head, points_ref=(f'Điều 6 khoản 16 điểm {dl}' if dl else 'Khoản 16 Điều 6 không liệt kê điểm này: không trừ điểm'))
    if params: common['params'] = params
    if (k, p) in AMEND:
        n, what = AMEND[(k, p)]
        row('penalties', id=f'ND168-D6-K{k}{code}', effective_from='2025-01-01', effective_to='2026-08-14', **common)
        row('penalties', id=f'ND168-D6-K{k}{code}@2026-08-15', effective_from='2026-08-15', effective_to=None, **common,
            amendment={'document': 'nd-238-2026', 'article': f'Điều 19 khoản {n}', 'quote': a238(n), 'url': URL['n238'], 'effect': what})
    else:
        row('penalties', id=f'ND168-D6-K{k}{code}', effective_from='2025-01-01', effective_to=None, **common)

EV_POS = 'vị trí và hướng xe theo thời gian, loại đường và làn đang đi'
NOEX = 'Điểm này không ghi ngoại lệ'
PRIO = 'Xe ưu tiên đang đi làm nhiệm vụ theo quy định (ghi trong điểm này)'

# --- tốc độ
SP = 'Tốc độ xe lớn hơn tốc độ tối đa cho phép tại chỗ đó (biển P.127, hoặc mức mặc định của Thông tư 38/2024 khi không có biển)'
EVS = 'tốc độ xe, giới hạn đang áp dụng tại vị trí đó và căn cứ của giới hạn (biển hay mức mặc định), thời điểm, vị trí. Văn bản đã đọc không nêu sai số của thiết bị đo'
pen(3, 'a', 'qua_toc_do', 'moi_duong', SP, 'Vượt giới hạn từ 05 km/h đến dưới 10 km/h', NOEX, EVS, 'Chạy quá tốc độ quy định từ 05 km/h đến dưới 10 km/h.', (800000, 1000000), 0,
    params={'over_kmh_from': 5, 'from_inclusive': True, 'over_kmh_to': 10, 'to_inclusive': False})
pen(5, 'đ', 'qua_toc_do', 'moi_duong', SP, 'Vượt giới hạn từ 10 km/h đến 20 km/h', NOEX, EVS, 'Chạy quá tốc độ quy định từ 10 km/h đến 20 km/h.', (4000000, 6000000), 2,
    params={'over_kmh_from': 10, 'from_inclusive': True, 'over_kmh_to': 20, 'to_inclusive': True})
pen(6, 'a', 'qua_toc_do', 'moi_duong', SP, 'Vượt giới hạn trên 20 km/h đến 35 km/h', NOEX, EVS, 'Chạy quá tốc độ quy định trên 20 km/h đến 35 km/h.', (6000000, 8000000), 4,
    params={'over_kmh_from': 20, 'from_inclusive': False, 'over_kmh_to': 35, 'to_inclusive': True})
pen(7, 'a', 'qua_toc_do', 'moi_duong', SP, 'Vượt giới hạn trên 35 km/h', NOEX, EVS, 'Chạy quá tốc độ quy định trên 35 km/h.', (12000000, 14000000), 6,
    params={'over_kmh_from': 35, 'from_inclusive': False, 'over_kmh_to': None, 'to_inclusive': False})
pen(3, 'o', 'duoi_toc_do_toi_thieu', 'doan_co_toc_do_toi_thieu', 'Đoạn đường có quy định tốc độ tối thiểu cho phép (trên cao tốc: biển tốc độ tối thiểu)',
    'Tốc độ xe thấp hơn tốc độ tối thiểu của đoạn', NOEX, 'tốc độ xe, tốc độ tối thiểu của đoạn và biển quy định nó, thời điểm, vị trí; tình trạng dòng xe phía trước (văn bản không nói về trường hợp ùn tắc)',
    'Chạy dưới tốc độ tối thiểu trên đoạn đường có quy định tốc độ tối thiểu.', (800000, 1000000), 0)
pen(3, 'p', 'chay_cham_khong_ve_lan_phai', 'duong_nhieu_lan', 'Đường có nhiều làn cùng chiều, có xe khác đi cùng chiều',
    'Chạy chậm hơn các xe cùng chiều mà không đi về làn bên phải', 'Các xe khác đi cùng chiều chạy quá tốc độ quy định (ghi trong điểm này)',
    'tốc độ xe, tốc độ các xe cùng chiều, làn đang đi, giới hạn tốc độ', 'Chạy tốc độ thấp hơn các xe cùng chiều mà không về làn bên phải.', (800000, 1000000), 0)
# --- tín hiệu, biển, vạch
pen(9, 'b', 'den_tin_hieu', 'nut_co_den', 'Nơi có đèn tín hiệu giao thông', 'Không chấp hành hiệu lệnh của đèn (đèn đỏ là cấm đi; đèn vàng phải dừng trước vạch dừng, xem L36-D11-K4-B)', NOEX,
    'hướng đi và làn của xe, đèn điều khiển làn đó, vị trí vạch dừng, thời điểm xe qua vạch, trạng thái đèn lúc đó, đèn mũi tên nếu có, hiệu lệnh của người điều khiển giao thông nếu có',
    'Không chấp hành hiệu lệnh của đèn tín hiệu giao thông.', (18000000, 20000000), 4)
pen(1, 'a', 'bien_bao_vach_ke', 'moi_duong', 'Nơi có biển báo hiệu hoặc vạch kẻ đường', 'Không làm theo hiệu lệnh, chỉ dẫn của biển hoặc vạch, khi hành vi không thuộc các điểm được loại trừ',
    'Các hành vi đã có điểm riêng, liệt kê ngay trong điểm này', 'biển hoặc vạch có hiệu lực tại vị trí, ' + EV_POS,
    'Không chấp hành hiệu lệnh, chỉ dẫn của biển báo hiệu, vạch kẻ đường (mức chung, khi không có điểm riêng).', (400000, 600000), 0)
# --- làn, phần đường, chiều đi
pen(5, 'b', 'sai_lan_phan_duong', 'moi_duong', 'Đường có phần đường, làn đường quy định', 'Không đi bên phải theo chiều đi; đi không đúng phần đường hoặc làn đường quy định; đi qua dải phân cách cố định',
    'Hành vi ở điểm a khoản 4 (làn thu phí không dừng), ghi trong điểm này', EV_POS + ', làn hay phần đường mà xe được đi',
    'Không đi bên phải theo chiều đi; đi không đúng phần đường hoặc làn đường quy định; đi qua dải phân cách cố định.', (4000000, 6000000), 2)
pen(9, 'd', 'di_nguoc_chieu', 'duong_mot_chieu', 'Đường một chiều, hoặc đường có biển "Cấm đi ngược chiều"', 'Xe đi ngược chiều của đường',
    'Hành vi ở điểm đ khoản 11 (trên cao tốc) và xe ưu tiên đang làm nhiệm vụ khẩn cấp, ghi trong điểm này', EV_POS + ', chiều được đi của đoạn, biển P.102 nếu có',
    'Đi ngược chiều của đường một chiều, hoặc trên đường có biển "Cấm đi ngược chiều".', (18000000, 20000000), 4)
pen(11, 'đ', 'cao_toc_nguoc_chieu_lui_quay_dau', 'cao_toc', 'Trên đường cao tốc', 'Đi ngược chiều, lùi xe hoặc quay đầu xe', 'Xe ưu tiên đang đi làm nhiệm vụ khẩn cấp (ghi trong điểm này)',
    EV_POS + ', hướng mũi xe so với chiều đường, tốc độ có dấu (lùi)', 'Đi ngược chiều, lùi xe, quay đầu xe trên đường cao tốc.', (30000000, 40000000), 10)
pen(5, 'i', 'di_vao_duong_cam', 'moi_duong', 'Khu vực cấm, đường có biển cấm đi vào đối với loại xe đang lái', 'Xe đi vào khu vực hoặc đường đó',
    'Hành vi ở điểm d khoản 9, điểm đ khoản 11, công trình thủy lợi và xe ưu tiên đang làm nhiệm vụ khẩn cấp, ghi trong điểm này', EV_POS + ', biển cấm có hiệu lực tại lối vào',
    'Đi vào khu vực cấm, đường có biển cấm đi vào đối với loại xe đang lái.', (4000000, 6000000), 2)
pen(6, 'd', 'di_tren_via_he', 'duong_pho', 'Nơi có vỉa hè', 'Điều khiển xe đi trên vỉa hè', 'Đi qua vỉa hè để vào nhà, cơ quan (ghi trong điểm này)', EV_POS + ', ranh vỉa hè',
    'Điều khiển xe đi trên vỉa hè.', (6000000, 8000000), 4)
# --- chuyển làn, chuyển hướng
EVL = 'thời điểm bật và tắt xi nhan, thời điểm bánh xe qua vạch phân làn, số làn đã sang trong một lần, loại vạch tại chỗ đó'
pen(2, 'a', 'chuyen_lan', 'moi_duong_tru_cao_toc', 'Đường có nhiều làn cùng chiều (không phải cao tốc)', 'Chuyển làn không đúng nơi cho phép, hoặc không có tín hiệu báo trước, hoặc sang quá một làn liền kề trong một lần',
    'Hành vi ở điểm g khoản 5 (trên cao tốc), ghi trong điểm này', EVL, 'Chuyển làn không đúng nơi cho phép, không có tín hiệu báo trước, hoặc mỗi lần sang quá một làn liền kề.', (600000, 800000), 0)
pen(5, 'g', 'chuyen_lan', 'cao_toc', 'Trên đường cao tốc', 'Chuyển làn không đúng nơi cho phép, hoặc không có tín hiệu báo trước, hoặc sang quá một làn liền kề trong một lần', NOEX, EVL,
    'Trên cao tốc: chuyển làn không đúng nơi cho phép, không có tín hiệu báo trước, hoặc mỗi lần sang quá một làn liền kề.', (4000000, 6000000), 2)
pen(3, 'c', 'chuyen_huong_khong_tin_hieu', 'moi_duong', 'Khi rẽ trái, rẽ phải, quay đầu', 'Không quan sát, không bảo đảm khoảng cách với xe sau, không giảm tốc độ, không có tín hiệu báo hướng rẽ, hoặc có nhưng không giữ liên tục trong lúc chuyển hướng',
    'Đi theo hướng cong của đoạn đường ở nơi đường không giao nhau cùng mức (ghi trong điểm này)', 'thời điểm bật và tắt xi nhan, bên xi nhan, quãng thời gian xe đổi hướng, tốc độ trước và trong lúc rẽ',
    'Chuyển hướng không có tín hiệu báo hướng rẽ, hoặc không giữ tín hiệu liên tục trong quá trình chuyển hướng.', (800000, 1000000), 0)
# --- nhường đường
pen(5, 'l', 'khong_nhuong_nguoi_di_bo', 'noi_co_vach_di_bo', 'Khi chuyển hướng, tại nơi có vạch kẻ đường dành cho người đi bộ', 'Không nhường quyền đi trước cho người đi bộ, xe lăn của người khuyết tật đang qua đường; hoặc xe thô sơ trên phần đường của xe thô sơ', NOEX,
    'quỹ đạo rẽ của xe, vị trí vạch đi bộ, vị trí và hướng của người đi bộ lúc xe tới, tốc độ xe', 'Chuyển hướng không nhường quyền đi trước cho người đi bộ qua đường tại nơi có vạch đi bộ.', (4000000, 6000000), 0)
pen(5, 'm', 'khong_nhuong_khi_chuyen_huong', 'moi_duong', 'Khi chuyển hướng', 'Không nhường đường cho xe đi ngược chiều; cho người đi bộ, xe thô sơ đang qua đường ở nơi không có vạch đi bộ', NOEX,
    'quỹ đạo rẽ của xe, vị trí và tốc độ xe ngược chiều, người đi bộ lúc xe cắt qua', 'Chuyển hướng không nhường đường cho xe đi ngược chiều, người đi bộ, xe thô sơ đang qua đường nơi không có vạch.', (4000000, 6000000), 0)
pen(2, 'c', 'khong_nhuong_duong_tai_nut', 'nut_giao', 'Nơi đường bộ giao nhau', 'Không tuân thủ quy định nhường đường, khi hành vi không thuộc điểm n, điểm o khoản 5', 'Hành vi ở điểm n, điểm o khoản 5, ghi trong điểm này',
    'thứ tự và hướng vào nút của các xe, biển ưu tiên, ai phải nhường theo Điều 22 của Luật', 'Không tuân thủ các quy định về nhường đường tại nơi đường bộ giao nhau (mức chung).', (600000, 800000), 0)
pen(5, 'n', 'khong_nhuong_duong_uu_tien', 'nut_giao', 'Đi từ đường không ưu tiên ra đường ưu tiên, từ đường nhánh ra đường chính', 'Không giảm tốc độ (hoặc dừng lại) và nhường đường', NOEX,
    'biển W.208, R.122 hoặc I.401 tại nút, tốc độ xe khi vào nút, xe trên đường ưu tiên phải phanh hay đổi hướng', 'Từ đường không ưu tiên ra đường ưu tiên mà không giảm tốc độ và nhường đường.', (4000000, 6000000), 2)
pen(5, 'o', 'khong_nhuong_xe_ben_phai', 'nut_giao', 'Nút không có đèn, không có biển ưu tiên; hoặc nút đi theo vòng xuyến', 'Không giảm tốc độ và nhường xe đến từ bên phải (nút không có báo hiệu vòng xuyến) hoặc từ bên trái (có báo hiệu vòng xuyến)', NOEX,
    'hướng tới của hai xe, có hay không báo hiệu vòng xuyến, tốc độ xe khi vào nút', 'Không nhường xe đến từ bên phải ở nút không có vòng xuyến, hoặc từ bên trái ở nút có vòng xuyến.', (4000000, 6000000), 2)
pen(6, 'b', 'khong_nhuong_xe_uu_tien', 'moi_duong', 'Có xe được quyền ưu tiên đang phát tín hiệu ưu tiên đi làm nhiệm vụ', 'Không nhường đường hoặc gây cản trở xe đó', NOEX,
    'xe ưu tiên có đang phát tín hiệu không, khoảng cách và làn của hai xe, xe người chơi có dạt ra hay không', 'Không nhường đường hoặc gây cản trở xe ưu tiên đang phát tín hiệu đi làm nhiệm vụ.', (6000000, 8000000), 4)
# --- vượt xe
pen(5, 'a', 'vuot_xe_sai', 'moi_duong', 'Khi vượt xe', 'Vượt ở nơi không được vượt hoặc có biển cấm vượt; không có tín hiệu trước khi vượt hoặc không giữ tín hiệu suốt lúc vượt; vượt bên phải khi không được phép', NOEX,
    'biển cấm vượt, loại vạch tim đường, xi nhan trong lúc vượt, bên vượt, xe ngược chiều', 'Vượt xe trong trường hợp không được vượt, không tín hiệu, hoặc vượt bên phải khi không được phép.', (4000000, 6000000), 2)
pen(4, 'd', 'khong_nhuong_xe_xin_vuot', 'moi_duong', 'Có xe phía sau xin vượt, đủ điều kiện an toàn', 'Không nhường đường cho xe xin vượt', NOEX, 'tín hiệu xin vượt của xe sau, tình trạng đường phía trước, phản ứng của xe người chơi',
    'Không nhường đường cho xe xin vượt khi có đủ điều kiện an toàn.', (2000000, 3000000), 2)
# --- dừng, đỗ
EVP = 'thời gian đứng yên, người lái có rời xe không (dừng hay đỗ), vị trí xe so với mép đường, biển và vạch tại chỗ'
pen(1, 'b', 'dung_do_khong_tin_hieu', 'moi_duong', 'Khi ra, vào vị trí dừng xe, đỗ xe', 'Không có tín hiệu báo cho người điều khiển phương tiện khác', NOEX, 'xi nhan lúc tấp vào và lúc rời chỗ',
    'Ra, vào vị trí dừng xe, đỗ xe mà không có tín hiệu.', (400000, 600000), 0)
pen(2, 'đ', 'dung_xe_sai', 'duong_pho', 'Khi dừng xe', 'Dừng không sát lề đường, vỉa hè bên phải hoặc bánh gần nhất cách lề, vỉa hè quá 0,25 mét', 'Hành vi ở điểm đ khoản 4, điểm c khoản 7, ghi ở cuối điểm này',
    EVP + ', khoảng cách từ bánh xe gần nhất tới lề hoặc vỉa hè', 'Dừng xe không sát lề đường, vỉa hè bên phải, hoặc bánh xe gần nhất cách lề, vỉa hè quá 0,25 mét.', (600000, 800000), 0,
    part=('Dừng xe không sát theo lề đường', 'quá 0,25 mét'))
row('penalties', **{**ROWS['penalties'][-1], 'id': 'ND168-D6-K2-DD-BIEN', 'behaviour': 'dung_xe_noi_cam',
    'context': 'Nơi có biển "Cấm dừng xe và đỗ xe" (P.130); phần đường dành cho người đi bộ qua đường',
    'trigger': 'Dừng xe, đỗ xe trên phần đường dành cho người đi bộ qua đường; dừng xe nơi có biển "Cấm dừng xe và đỗ xe"',
    'evidence': EVP + ', phạm vi hiệu lực của biển P.130',
    'description': 'Dừng xe, đỗ xe trên phần đường dành cho người đi bộ qua đường; dừng xe nơi có biển "Cấm dừng xe và đỗ xe".',
    'quote': P6[2]['đ'][P6[2]['đ'].find('dừng xe, đỗ xe trên phần đường dành cho người đi bộ qua đường'):P6[2]['đ'].find('”, trừ hành vi') + 1]})
pen(3, 'đ', 'dung_do_tai_nut', 'nut_giao', 'Khi dừng xe, đỗ xe', 'Dừng, đỗ tại nơi đường bộ giao nhau hoặc trong phạm vi 05 mét tính từ mép đường giao nhau', NOEX, EVP + ', khoảng cách tới mép đường giao nhau',
    'Dừng xe, đỗ xe tại nơi đường bộ giao nhau hoặc trong phạm vi 05 mét tính từ mép đường giao nhau.', (800000, 1000000), 0,
    part=('Dừng xe, đỗ xe tại vị trí: nơi đường bộ giao nhau', 'tính từ mép đường giao nhau'))
pen(3, 'e', 'do_xe_sai', 'duong_pho', 'Khi đỗ xe', 'Đỗ không sát lề đường, vỉa hè bên phải hoặc bánh gần nhất cách lề, vỉa hè quá 0,25 mét; đỗ nơi có biển "Cấm đỗ xe" hoặc "Cấm dừng xe và đỗ xe"',
    'Hành vi ở điểm đ khoản 4, điểm c khoản 7, ghi ở cuối điểm này', EVP + ', phạm vi hiệu lực của biển cấm',
    'Đỗ xe không sát lề đường, vỉa hè bên phải hoặc cách quá 0,25 mét; đỗ xe nơi có biển "Cấm đỗ xe" hoặc "Cấm dừng xe và đỗ xe".', (800000, 1000000), 0)
pen(4, 'b', 'dung_do_noi_nguy_hiem', 'moi_duong', 'Khi dừng xe, đỗ xe', 'Dừng, đỗ bên trái đường một chiều hoặc bên trái của đường đôi; trên đoạn đường cong hoặc gần đầu dốc khuất tầm nhìn; trên cầu, gầm cầu vượt; song song với xe khác đang dừng, đỗ',
    'Hành vi ở điểm c khoản 7 (trên cao tốc), ghi trong điểm này; nơi tổ chức giao thông cho phép', EVP,
    'Dừng xe, đỗ xe bên trái đường một chiều hoặc đường đôi, trên đoạn cong khuất tầm nhìn, trên cầu, gầm cầu vượt, song song với xe khác.', (2000000, 3000000), 2)
pen(5, 'k', 'dung_do_gay_un_tac', 'moi_duong', 'Khi dừng xe, đỗ xe, quay đầu xe trái quy định', 'Hành vi đó gây ùn tắc giao thông', NOEX, EVP + ', dòng xe bị chặn phía sau',
    'Dừng xe, đỗ xe, quay đầu xe trái quy định gây ùn tắc giao thông.', (4000000, 6000000), 2)
pen(7, 'c', 'cao_toc_dung_do', 'cao_toc', 'Trên đường cao tốc', 'Dừng xe, đỗ xe không đúng nơi quy định; dừng ở làn dừng khẩn cấp vì sự cố mà không bật đèn khẩn cấp; dừng trên làn xe chạy vì sự cố mà không bật đèn khẩn cấp, không đặt biển hoặc đèn cảnh báo cách sau xe tối thiểu 150 mét',
    'Điểm này không ghi ngoại lệ; Luật (Điều 25 khoản 2) cho dừng ở làn dừng khẩn cấp khi gặp sự cố kỹ thuật hoặc bất khả kháng', EVP + ', có sự cố hay không, đèn khẩn cấp, khoảng cách đặt biển cảnh báo',
    'Dừng xe, đỗ xe trên đường cao tốc không đúng nơi quy định; gặp sự cố mà không báo hiệu đúng cách.', (12000000, 14000000), 6)
# --- lùi, quay đầu
pen(4, 'e', 'lui_xe_sai', 'moi_duong_tru_cao_toc', 'Khi lùi xe', 'Lùi ở đường một chiều, đường có biển "Cấm đi ngược chiều", khu vực cấm dừng, phần đường người đi bộ qua đường, nơi đường giao nhau, nơi khuất tầm nhìn; lùi không quan sát hoặc không có tín hiệu lùi',
    'Hành vi ở điểm đ khoản 11 (trên cao tốc), ghi trong điểm này', EV_POS + ', tốc độ có dấu (lùi), đèn lùi', 'Lùi xe ở nơi không được lùi, hoặc lùi không quan sát, không có tín hiệu lùi.', (2000000, 3000000), 0)
pen(4, 'i', 'quay_dau_sai', 'moi_duong_tru_cao_toc', 'Khi quay đầu xe', 'Quay đầu ở phần đường người đi bộ qua đường, trên cầu, đầu cầu, gầm cầu vượt, ngầm, đường hẹp, đường dốc, đoạn cong khuất tầm nhìn, trên đường một chiều',
    'Có hiệu lệnh của người điều khiển giao thông, biển báo tạm thời, hoặc nơi được bố trí chỗ quay đầu (ghi trong điểm này)', EV_POS + ', hướng mũi xe trước và sau',
    'Quay đầu xe ở nơi không được quay đầu (phần đường người đi bộ, cầu, đường một chiều...).', (2000000, 3000000), 0)
pen(4, 'k', 're_quay_dau_noi_co_bien_cam', 'nut_giao', 'Nơi có biển cấm quay đầu, cấm rẽ trái hoặc cấm rẽ phải đối với loại xe đang lái', 'Quay đầu, rẽ trái hoặc rẽ phải tại đó', NOEX,
    'biển P.123a, P.123b, P.124a có hiệu lực tại nút, đường xe đã rẽ vào', 'Quay đầu, rẽ trái, rẽ phải tại nơi có biển cấm tương ứng.', (2000000, 3000000), 0)
pen(4, 'đ', 'vi_pham_trong_ham', 'ham', 'Trong hầm đường bộ', 'Lùi xe, quay đầu xe; dừng xe, đỗ xe không đúng nơi quy định; gặp sự cố mà không báo hiệu', NOEX, EV_POS + ', đèn khẩn cấp',
    'Lùi xe, quay đầu xe trong hầm đường bộ; dừng xe, đỗ xe trong hầm không đúng nơi quy định.', (2000000, 3000000), 2)
# --- khoảng cách, cao tốc
pen(4, 'l', 'khoang_cach_an_toan', 'moi_duong_tru_cao_toc', 'Có xe chạy liền trước; hoặc nơi có biển "Cự ly tối thiểu giữa hai xe" (P.121)', 'Không giữ khoảng cách an toàn ĐỂ XẢY RA VA CHẠM với xe chạy liền trước; hoặc đi gần hơn trị số trên biển P.121',
    'Hành vi ở điểm d khoản 5 (trên cao tốc), ghi trong điểm này', 'va chạm với xe liền trước (ai đâm vào ai), khoảng cách và tốc độ hai xe ngay trước đó; trị số biển P.121 nếu có',
    'Không giữ khoảng cách an toàn để xảy ra va chạm với xe chạy liền trước, hoặc không giữ khoảng cách theo biển "Cự ly tối thiểu giữa hai xe".', (2000000, 3000000), 0)
pen(5, 'd', 'cao_toc_lan_khoang_cach', 'cao_toc', 'Trên đường cao tốc, đường nhánh vào ra', 'Không tuân thủ quy định khi vào hoặc ra cao tốc; chạy ở làn dừng xe khẩn cấp hoặc phần lề đường; không giữ khoảng cách an toàn với xe liền trước (không cần có va chạm)', NOEX,
    'làn xe đang chạy (làn dừng khẩn cấp, lề), có dùng làn tăng tốc, giảm tốc không; khoảng cách tới xe liền trước và tốc độ, so với Bảng 3 của Thông tư 38/2024 hoặc biển',
    'Trên cao tốc: vào, ra không đúng quy định; chạy ở làn dừng xe khẩn cấp hoặc lề đường; không giữ khoảng cách an toàn với xe liền trước.', (4000000, 6000000), 2)
# --- dây an toàn, đèn, còi, điện thoại
pen(3, 'k', 'day_an_toan', 'moi_duong', 'Khi xe chạy trên đường', 'Người lái không thắt dây đai an toàn', NOEX, 'trạng thái dây đai an toàn của người lái, xe có đang chạy không',
    'Không thắt dây đai an toàn khi điều khiển xe chạy trên đường.', (800000, 1000000), 0)
pen(3, 'g', 'den_chieu_sang', 'moi_duong', 'Từ 18 giờ đến 06 giờ hôm sau; hoặc khi sương mù, khói, bụi, mưa, thời tiết xấu làm hạn chế tầm nhìn', 'Không bật hoặc bật không đủ đèn chiếu sáng', NOEX,
    'giờ trong game, thời tiết và tầm nhìn, trạng thái đèn chiếu sáng phía trước', 'Không sử dụng hoặc sử dụng không đủ đèn chiếu sáng từ 18 giờ đến 06 giờ hoặc khi tầm nhìn bị hạn chế.', (800000, 1000000), 0)
pen(3, 'n', 'den_trong_ham', 'ham', 'Trong hầm đường bộ', 'Không bật đèn chiếu sáng gần', NOEX, 'xe đang ở trong hầm, trạng thái đèn chiếu gần', 'Chạy trong hầm đường bộ không sử dụng đèn chiếu sáng gần.', (800000, 1000000), 0)
pen(3, 'b', 'coi_den_chieu_xa', 'moi_duong', 'Gặp người đi bộ qua đường; đoạn qua khu dân cư có đèn đường đang sáng; gặp xe ngược chiều; chuyển hướng tại nơi giao nhau', 'Dùng đèn chiếu xa trong các trường hợp đó; hoặc bấm còi, rú ga liên tục; dùng còi hơi',
    'Dải phân cách có khả năng chống chói (với xe ngược chiều); xe ưu tiên đang làm nhiệm vụ (ghi trong điểm này)', 'trạng thái đèn chiếu xa, có người đi bộ hay xe ngược chiều phía trước, đèn đường, dải phân cách; thời gian bấm còi',
    'Sử dụng đèn chiếu xa khi gặp người đi bộ qua đường, trong khu dân cư có chiếu sáng, gặp xe ngược chiều, khi chuyển hướng tại nơi giao nhau; bấm còi, rú ga liên tục.', (800000, 1000000), 0)
pen(1, 'đ', 'coi_ban_dem', 'khu_dong_dan_cu', 'Từ 22 giờ đến 05 giờ hôm sau, trong khu đông dân cư, khu vực cơ sở khám bệnh, chữa bệnh', 'Sử dụng còi', PRIO, 'giờ trong game, xe có ở khu đông dân cư không, lần bấm còi',
    'Sử dụng còi từ 22 giờ đến 05 giờ trong khu đông dân cư, khu vực cơ sở khám bệnh, chữa bệnh.', (400000, 600000), 0)
pen(5, 'h', 'dien_thoai', 'moi_duong', 'Xe đang di chuyển trên đường bộ', 'Dùng tay cầm và sử dụng điện thoại hoặc thiết bị điện tử khác', NOEX, 'xe đang di chuyển, người lái đang cầm và dùng thiết bị (game phải có hành động này mới ghi được)',
    'Dùng tay cầm và sử dụng điện thoại hoặc thiết bị điện tử khác khi xe đang di chuyển.', (4000000, 6000000), 4)
# --- nồng độ cồn (chỉ ghi, game không phát hiện)
ALC = 'Game không mô phỏng nồng độ cồn: dòng này chỉ để ghi mức, không dùng để phát hiện'
pen(6, 'c', 'nong_do_con', 'moi_duong', 'Điều khiển xe trên đường', 'Có nồng độ cồn nhưng chưa vượt quá 50 miligam/100 mililít máu hoặc 0,25 miligam/1 lít khí thở', NOEX, ALC,
    'Có nồng độ cồn nhưng chưa vượt quá 50 mg/100 ml máu hoặc 0,25 mg/l khí thở.', (6000000, 8000000), 4, params={'breath_mg_l_over': 0, 'breath_mg_l_to': 0.25, 'blood_mg_100ml_to': 50})
pen(9, 'a', 'nong_do_con', 'moi_duong', 'Điều khiển xe trên đường', 'Nồng độ cồn vượt quá 50 đến 80 miligam/100 mililít máu hoặc vượt quá 0,25 đến 0,4 miligam/1 lít khí thở', NOEX, ALC,
    'Nồng độ cồn vượt quá 50 đến 80 mg/100 ml máu hoặc vượt quá 0,25 đến 0,4 mg/l khí thở.', (18000000, 20000000), 10, params={'breath_mg_l_over': 0.25, 'breath_mg_l_to': 0.4, 'blood_mg_100ml_over': 50, 'blood_mg_100ml_to': 80})
pen(11, 'a', 'nong_do_con', 'moi_duong', 'Điều khiển xe trên đường', 'Nồng độ cồn vượt quá 80 miligam/100 mililít máu hoặc vượt quá 0,4 miligam/1 lít khí thở', NOEX, ALC,
    'Nồng độ cồn vượt quá 80 mg/100 ml máu hoặc vượt quá 0,4 mg/l khí thở.', (30000000, 40000000), 0, params={'breath_mg_l_over': 0.4, 'blood_mg_100ml_over': 80, 'licence_suspended_months_min': 22, 'licence_suspended_months_max': 24},
    extra='Tước quyền sử dụng giấy phép lái xe từ 22 tháng đến 24 tháng (Điều 6 khoản 15 điểm c)')
# --- gây tai nạn
pen(10, 'a', 'gay_tai_nan', 'moi_duong', 'Có tai nạn giao thông do hành vi của người lái', 'Không quan sát, giảm tốc độ, dừng lại để bảo đảm an toàn; chạy quá tốc độ; dừng, đỗ, quay đầu, lùi, tránh, vượt, chuyển hướng, chuyển làn sai; sai phần đường, làn đường; không giữ khoảng cách; đi vào đường cấm, MÀ GÂY TAI NẠN',
    'Hành vi ở điểm đ khoản 11, ghi trong điểm này', 'va chạm đã xảy ra, hành vi vi phạm ngay trước va chạm và quan hệ giữa hai việc; game cần phân biệt va chạm với "tai nạn giao thông"',
    'Vi phạm (quá tốc độ, chuyển làn, chuyển hướng, khoảng cách, phần đường... không đúng quy định) mà gây tai nạn giao thông.', (20000000, 22000000), 10)
pen(10, 'b', 'gay_tai_nan', 'moi_duong', 'Có tai nạn giao thông do một trong các hành vi được liệt kê', 'Vi phạm một trong các điểm được liệt kê (trong đó có: không chấp hành đèn tín hiệu, đi ngược chiều, dùng điện thoại, không bật đèn, chạy dưới tốc độ tối thiểu, không nhường đường tại nút, chạy ở làn dừng khẩn cấp) MÀ GÂY TAI NẠN',
    NOEX, 'va chạm đã xảy ra, hành vi vi phạm ngay trước va chạm và quan hệ giữa hai việc', 'Vi phạm một trong các điểm được liệt kê của Điều 6 mà gây tai nạn giao thông.', (20000000, 22000000), 10)
pen(8, None, 'bo_chay_sau_tai_nan', 'moi_duong', 'Sau khi gây tai nạn giao thông', 'Không dừng ngay xe, không giữ nguyên hiện trường, không trợ giúp người bị nạn, không ở lại hiện trường hoặc không đến trình báo ngay',
    'Khoản này không ghi ngoại lệ', 'va chạm đã xảy ra, xe người chơi có dừng lại không và trong bao lâu', 'Gây tai nạn giao thông mà không dừng ngay, không ở lại hiện trường, không trợ giúp người bị nạn.', (16000000, 18000000), 6)
K15 = points_of(K6[15])
assert '22 tháng đến 24 tháng' in K15['c'] and 'điểm a, điểm b, điểm c, điểm d khoản 11' in K15['c']

# ---------------------------------------------------------------- Luật 36/2024: quy tắc
UL = URL['l36a']
def rule(id, art, clause, point, behaviour, road, context, trigger, exceptions, description, start, end=None, key='l36a', note=''):
    if key == 'l36a' and start not in TXT['l36a'] and start in TXT['l36b']: key = 'l36b'
    r = row('traffic_rules', id=id, behaviour=behaviour, document='luat-36-2024', article=art, clause=clause, point=point, effective_from='2025-01-01', effective_to=None,
            vehicle='moi_phuong_tien', road=road, context=context, trigger=trigger, exceptions=exceptions,
            evidence='Xem dòng mức phạt tương ứng trong penalties.json', description=description, quote=cut(key, start, end), url=URL[key])
    if note: r['note'] = note
    return r
rule('L36-D9-K2', 'Điều 9', 'khoản 2', '', 'nong_do_con', 'moi_duong', 'Hành vi bị nghiêm cấm', 'Điều khiển phương tiện mà trong máu hoặc hơi thở có nồng độ cồn', '', 'Cấm điều khiển phương tiện khi trong máu hoặc hơi thở có nồng độ cồn.',
     '2. Điều khiển phương tiện tham gia giao thông đường bộ mà trong máu', 'có nồng độ cồn.')
rule('L36-D9-K6', 'Điều 9', 'khoản 6', '', 'dien_thoai', 'moi_duong', 'Hành vi bị nghiêm cấm', 'Dùng tay cầm và sử dụng điện thoại hoặc thiết bị điện tử khác khi xe đang di chuyển', '', 'Cấm dùng tay cầm và sử dụng điện thoại khi đang điều khiển phương tiện di chuyển.',
     '6. Dùng tay cầm và sử dụng điện thoại', 'đang di chuyển trên đường bộ.')
rule('L36-D10-K1', 'Điều 10', 'khoản 1', '', 'sai_lan_phan_duong', 'moi_duong', 'Quy tắc chung', 'Phải đi bên phải theo chiều đi, đúng làn đường, phần đường, chấp hành báo hiệu đường bộ', '', 'Đi bên phải theo chiều đi của mình, đúng làn đường, phần đường quy định, chấp hành báo hiệu đường bộ.',
     '1. Người tham gia giao thông đường bộ phải đi bên phải', 'các quy tắc giao thông đường bộ khác.')
rule('L36-D10-K2', 'Điều 10', 'khoản 2', '', 'day_an_toan', 'moi_duong', 'Trên xe ô tô', 'Người lái và người được chở phải thắt dây đai an toàn ở chỗ có trang bị', '', 'Người lái xe và người được chở trên xe ô tô phải thắt dây đai an toàn tại những chỗ có trang bị.',
     '2. Người lái xe và người được chở trên xe ô tô phải thắt dây đai an toàn', 'khi tham gia giao thông đường bộ.')
rule('L36-D11-K4-A', 'Điều 11', 'khoản 4', 'điểm a', 'den_tin_hieu', 'nut_co_den', 'Đèn xanh', 'Được đi; phải giảm tốc độ hoặc dừng lại nhường người đi bộ, xe lăn đang đi ở lòng đường', '', 'Đèn xanh là được đi; vẫn phải nhường người đi bộ đang ở lòng đường.',
     'a) Tín hiệu đèn màu xanh là được đi', 'xe lăn của người khuyết tật qua đường;')
rule('L36-D11-K4-B', 'Điều 11', 'khoản 4', 'điểm b', 'den_tin_hieu', 'nut_co_den', 'Đèn vàng', 'Phải dừng lại trước vạch dừng', 'Đang đi trên vạch dừng hoặc đã đi qua vạch dừng thì được đi tiếp; đèn vàng nhấp nháy thì được đi nhưng phải quan sát, giảm tốc độ, nhường đường',
     'Đèn vàng phải dừng lại trước vạch dừng; đã ở trên hoặc qua vạch dừng thì được đi tiếp.', 'b) Tín hiệu đèn màu vàng phải dừng lại trước vạch dừng', 'hoặc các phương tiện khác;',
     note='Luật không có ngoại lệ "không kịp dừng an toàn": chỉ xe đang ở trên vạch dừng hoặc đã qua vạch mới được đi tiếp.')
rule('L36-D11-K4-C', 'Điều 11', 'khoản 4', 'điểm c', 'den_tin_hieu', 'nut_co_den', 'Đèn đỏ', 'Cấm đi', '', 'Đèn đỏ là cấm đi.', 'c) Tín hiệu đèn màu đỏ là cấm đi.')
rule('L36-D12-K1', 'Điều 12', 'khoản 1', '', 'qua_toc_do', 'moi_duong', 'Mọi lúc', 'Phải chấp hành quy định về tốc độ và khoảng cách an toàn tối thiểu với xe phía trước cùng làn hoặc phần đường', '', 'Phải chấp hành quy định về tốc độ, khoảng cách an toàn tối thiểu với xe phía trước.',
     '1. Người lái xe, người điều khiển xe máy chuyên dùng phải chấp hành quy định về tốc độ', 'cùng làn đường hoặc phần đường.')
rule('L36-D12-K3-A', 'Điều 12', 'khoản 3', 'điểm a', 'khong_nhuong_nguoi_di_bo', 'noi_co_vach_di_bo', 'Nơi có vạch hoặc báo hiệu dành cho người đi bộ; nơi người đi bộ, xe lăn đang qua đường', 'Phải quan sát, giảm tốc độ hoặc dừng lại để bảo đảm an toàn', '',
     'Phải quan sát, giảm tốc độ hoặc dừng lại ở nơi có vạch đi bộ hoặc nơi người đi bộ đang qua đường.', '3. Người điều khiển phương tiện tham gia giao thông đường bộ phải quan sát, giảm tốc độ hoặc dừng lại', 'đang qua đường;')
rule('L36-D13-K1', 'Điều 13', 'khoản 1', '', 'chay_cham_khong_ve_lan_phai', 'moi_duong', 'Mọi lúc', 'Xe chạy tốc độ thấp hơn phải đi về bên phải', '', 'Phương tiện di chuyển với tốc độ thấp hơn phải đi về bên phải theo chiều đi của mình.',
     '1. Phương tiện tham gia giao thông đường bộ di chuyển với tốc độ thấp hơn', 'theo chiều đi của mình.')
rule('L36-D13-K2', 'Điều 13', 'khoản 2', '', 'chuyen_lan', 'duong_nhieu_lan', 'Đường có nhiều làn cùng chiều phân bằng vạch', 'Đi trong một làn; chỉ chuyển làn ở nơi cho phép; mỗi lần chỉ sang một làn liền kề; phải có tín hiệu báo trước; phải quan sát, bảo đảm khoảng cách an toàn', '',
     'Chuyển làn: chỉ ở nơi cho phép, mỗi lần một làn liền kề, phải có tín hiệu báo trước và bảo đảm khoảng cách an toàn.', '2. Trên đường có nhiều làn đường cho xe đi cùng chiều', 'mới được chuyển làn.',
     note='Luật chỉ ghi "phải có tín hiệu báo trước", KHÔNG cho số giây hay số mét.')
rule('L36-D14-K2', 'Điều 14', 'khoản 2', '', 'vuot_xe_sai', 'moi_duong', 'Khi vượt xe', 'Phải vượt bên trái', 'Xe phía trước có tín hiệu rẽ trái hoặc đang rẽ trái, hoặc xe chuyên dùng đang làm việc mà không thể vượt bên trái: được vượt bên phải', 'Khi vượt phải vượt bên trái, trừ hai trường hợp được vượt bên phải.',
     '2. Khi vượt các xe phải vượt bên trái', 'thì được vượt về bên phải.')
rule('L36-D15-K2', 'Điều 15', 'khoản 2', '', 'chuyen_huong_khong_tin_hieu', 'moi_duong', 'Trước và trong khi rẽ trái, rẽ phải, quay đầu', 'Phải quan sát, bảo đảm khoảng cách với xe sau, giảm tốc độ, có tín hiệu báo hướng rẽ; tín hiệu phải dùng liên tục trong quá trình chuyển hướng', '',
     'Trước khi chuyển hướng phải có tín hiệu báo hướng rẽ và giữ tín hiệu liên tục trong quá trình chuyển hướng.', '2. Trước khi chuyển hướng, người điều khiển phương tiện', 'mới được chuyển hướng.',
     note='Luật KHÔNG cho số giây hay số mét phải bật tín hiệu trước khi rẽ.')
rule('L36-D15-K3', 'Điều 15', 'khoản 3', '', 'khong_nhuong_khi_chuyen_huong', 'moi_duong', 'Khi chuyển hướng', 'Phải nhường đường cho người đi bộ, xe thô sơ, xe đi ngược chiều', '', 'Khi chuyển hướng phải nhường đường cho người đi bộ, xe thô sơ, xe đi ngược chiều.',
     '3. Khi chuyển hướng, người lái xe', 'cho người, phương tiện khác.')
rule('L36-D15-K4', 'Điều 15', 'khoản 4', '', 'quay_dau_sai', 'moi_duong', 'Khi quay đầu xe', 'Không được quay đầu ở phần đường người đi bộ qua đường, trên cầu, đầu cầu, gầm cầu vượt, ngầm, đường hẹp, đường dốc, đoạn cong khuất tầm nhìn, trên đường cao tốc, trong hầm, trên đường một chiều',
     'Có hiệu lệnh của người điều khiển giao thông hoặc chỉ dẫn của biển báo hiệu tạm thời', 'Các nơi không được quay đầu xe, trong đó có đường cao tốc, hầm đường bộ, đường một chiều.', '4. Không được quay đầu xe ở phần đường dành cho người đi bộ qua đường', 'biển báo hiệu tạm thời.')
rule('L36-D16-K2', 'Điều 16', 'khoản 2', '', 'lui_xe_sai', 'moi_duong', 'Khi lùi xe', 'Không được lùi ở đường một chiều, khu vực cấm dừng, phần đường người đi bộ qua đường, nơi đường giao nhau, nơi khuất tầm nhìn, trong hầm, trên đường cao tốc', '',
     'Các nơi không được lùi xe, trong đó có đường một chiều, hầm đường bộ, đường cao tốc.', '2. Không được lùi xe ở đường một chiều', 'trên đường cao tốc.')
rule('L36-D18-K4-GH', 'Điều 18', 'khoản 4', 'điểm g, điểm h', 'dung_do_tai_nut', 'moi_duong', 'Khi dừng xe, đỗ xe', 'Không được dừng, đỗ trên phần đường người đi bộ qua đường; nơi đường giao nhau và trong phạm vi 05 mét tính từ mép đường giao nhau', '',
     'Không dừng xe, đỗ xe trên phần đường dành cho người đi bộ qua đường, nơi đường giao nhau và trong phạm vi 05 mét tính từ mép đường giao nhau.', 'g) Trên phần đường dành cho người đi bộ qua đường; h) Nơi đường giao nhau', 'tính từ mép đường giao nhau;')
rule('L36-D18-K6', 'Điều 18', 'khoản 6', '', 'dung_xe_sai', 'duong_pho', 'Dừng xe, đỗ xe trên đường phố', 'Phải sát lề đường, vỉa hè bên phải; bánh gần nhất không cách lề, vỉa hè quá 0,25 mét', '', 'Trên đường phố chỉ được dừng, đỗ sát lề đường, vỉa hè bên phải; bánh xe gần nhất không cách quá 0,25 mét.',
     '6. Trên đường phố, người điều khiển phương tiện', 'tham gia giao thông đường bộ.')
rule('L36-D20-K1', 'Điều 20', 'khoản 1', '', 'den_chieu_sang', 'moi_duong', 'Từ 18 giờ đến 06 giờ hôm sau; hoặc khi sương mù, khói, bụi, mưa, thời tiết xấu làm hạn chế tầm nhìn', 'Phải bật đèn chiếu sáng phía trước', '',
     'Phải bật đèn chiếu sáng phía trước từ 18 giờ đến 06 giờ hôm sau hoặc khi tầm nhìn bị hạn chế.', '1. Người lái xe, người điều khiển xe máy chuyên dùng tham gia giao thông đường bộ phải bật đèn chiếu sáng phía trước', 'làm hạn chế tầm nhìn.',
     note='"Người lái xe" gồm cả người lái xe mô tô, xe gắn máy. Điều 20 KHÔNG buộc bật đèn ban ngày khi tầm nhìn tốt, và cũng không cấm.')
rule('L36-D20-K2', 'Điều 20', 'khoản 2', '', 'coi_den_chieu_xa', 'moi_duong', 'Gặp người đi bộ qua đường; đoạn qua khu đông dân cư có đèn đường đang sáng; gặp xe ngược chiều; chuyển hướng tại nơi giao nhau', 'Phải tắt đèn chiếu xa, bật đèn chiếu gần',
     'Gặp xe ngược chiều mà dải phân cách có khả năng chống chói', 'Bốn trường hợp phải tắt đèn chiếu xa, bật đèn chiếu gần.', '2. Người lái xe, người điều khiển xe máy chuyên dùng phải tắt đèn chiếu xa', 'd) Khi chuyển hướng xe tại nơi đường giao nhau.')
rule('L36-D22', 'Điều 22', 'khoản 1, 2, 3', '', 'khong_nhuong_duong_tai_nut', 'nut_giao', 'Khi đến gần đường giao nhau', 'Phải quan sát, giảm tốc độ; nhường xe trên đường ưu tiên hoặc đường chính; nút không có vòng xuyến nhường xe đến từ bên phải; nút có vòng xuyến nhường xe đến từ bên trái', '',
     'Thứ tự nhường đường tại nơi đường giao nhau.', 'Điều 22. Nhường đường tại nơi đường giao nhau', 'phải nhường đường cho xe đi đến từ bên trái.')
rule('L36-D25-K1-AB', 'Điều 25', 'khoản 1', 'điểm a, điểm b', 'cao_toc_lan_khoang_cach', 'cao_toc', 'Vào và ra đường cao tốc', 'Vào: có tín hiệu xin vào, nhường xe đang chạy, đi làn tăng tốc nếu có. Ra: chuyển dần sang làn sát bên phải, đi làn giảm tốc nếu có', '',
     'Quy tắc vào, ra đường cao tốc.', 'a) Trước khi nhập vào làn đường của đường cao tốc', 'trước khi ra khỏi đường cao tốc;')
rule('L36-D25-K1-C', 'Điều 25', 'khoản 1', 'điểm c', 'cao_toc_lan_khoang_cach', 'cao_toc', 'Trên đường cao tốc', 'Không được cho xe chạy ở làn dừng xe khẩn cấp và phần lề đường', '', 'Không được cho xe chạy ở làn dừng xe khẩn cấp và phần lề đường của đường cao tốc.',
     'c) Không được cho xe chạy ở làn dừng xe khẩn cấp và phần lề đường;')
rule('L36-D25-K2', 'Điều 25', 'khoản 2', '', 'cao_toc_dung_do', 'cao_toc', 'Dừng xe, đỗ xe trên đường cao tốc', 'Chỉ được dừng, đỗ ở nơi quy định', 'Gặp sự cố kỹ thuật hoặc bất khả kháng: được dừng ở làn dừng khẩn cấp cùng chiều và phải bật đèn khẩn cấp; không vào được làn đó thì bật đèn khẩn cấp và đặt biển hoặc đèn cảnh báo sau xe tối thiểu 150 mét',
     'Trên cao tốc chỉ dừng, đỗ ở nơi quy định; gặp sự cố thì dừng ở làn dừng khẩn cấp và phải báo hiệu.', '2. Chỉ được dừng xe, đỗ xe ở nơi quy định; trường hợp gặp sự cố kỹ thuật', 'cơ quan quản lý đường cao tốc.')
rule('L36-D26', 'Điều 26', 'khoản 1, 2', '', 'vi_pham_trong_ham', 'ham', 'Trong hầm đường bộ', 'Xe cơ giới phải bật đèn chiếu gần; không dừng xe, đỗ xe trong hầm', 'Gặp sự cố kỹ thuật hoặc bất khả kháng: đưa xe vào vị trí dừng khẩn cấp, không được thì báo hiệu', 'Trong hầm đường bộ phải bật đèn chiếu gần, không dừng xe, đỗ xe.',
     '1. Xe cơ giới, xe máy chuyên dùng phải bật đèn chiếu gần', '2. Không dừng xe, đỗ xe trong hầm đường bộ;')
def same_in_vbhn(r):
    assert r['quote'] in TXT['vbhn'], ('câu này không còn nguyên trong VBHN 55', r['id'])
    r['consolidated'] = {'document': 'vbhn-55-2026', 'same_text': True, 'url': URL['vbhn'],
                         'note': 'Câu trích có nguyên văn trong Văn bản hợp nhất 55/VBHN-VPQH: Luật 118/2025/QH15 (hiệu lực 01/07/2026) không sửa câu này'}
for r in ROWS['traffic_rules']: same_in_vbhn(r)
row('traffic_rules', id='QCVN41-PLG-VACH', behaviour='bien_bao_vach_ke', document='qcvn-41-2024', article='Phụ lục G', effective_from='2025-01-01', vehicle='moi_phuong_tien', road='moi_duong',
    context='Vạch kẻ đường', trigger='Ý nghĩa từng loại vạch (liền, đứt, vạch dừng, vạch đi bộ) và khi nào được đè, được cắt', description='Ý nghĩa và hiệu lực của từng loại vạch kẻ đường.',
    url=URL['q41_3'], status='chua_doi_chieu', unverified='Phụ lục G đã tải nhưng chưa đọc từng loại vạch; trước khi V05-03 phát hiện "đè vạch" phải đọc và thêm dòng riêng cho từng vạch dùng trong game')
row('traffic_rules', id='L35-DINH-NGHIA-CAO-TOC', behaviour='cao_toc_lan_khoang_cach', document='luat-35-2024', article='chưa xác định', effective_from='2025-01-01', vehicle='moi_phuong_tien', road='cao_toc',
    context='Định nghĩa đường cao tốc, làn dừng xe khẩn cấp', trigger='', description='Định nghĩa pháp lý của đường cao tốc và các bộ phận của nó trong Luật Đường bộ.',
    url=URL['l35'], status='chua_doi_chieu', unverified='Luật Đường bộ 35/2024/QH15 đã tải, chưa đọc; chưa tra các văn bản sửa nó')

# ---------------------------------------------------------------- Thông tư 38/2024: tốc độ, khoảng cách
UT = URL['t38']
def t38(file, id, clause, point, behaviour, road, context, trigger, exceptions, description, start, end=None, params=None, vehicle='o_to_con', note=''):
    r = row(file, id=id, behaviour=behaviour, document='tt-38-2024', article=clause[0], clause=clause[1], point=point, effective_from='2025-01-01', effective_to=None, vehicle=vehicle, road=road,
            context=context, trigger=trigger, exceptions=exceptions, evidence='', description=description, quote=cut('t38', start, end), url=UT)
    if params: r['params'] = params
    if note: r['note'] = note
    return r
B1 = ('1. Tốc độ khai thác tối đa cho phép xe cơ giới tham gia giao thông trên đường bộ trong khu vực đông dân cư', 'Điều 8 Thông tư này 60 50')
B2 = ('2. Tốc độ khai thác tối đa cho phép xe cơ giới tham gia giao thông trên đường bộ ngoài khu vực đông dân cư', 'không lớn hơn 3,5 tấn 90 80')
TBL = 'Trích từ bảng: các ô được ghi nối nhau theo thứ tự trong văn bản; hai số cuối là cột "Đường đôi; đường một chiều có từ hai làn xe cơ giới trở lên" rồi cột "Đường hai chiều; đường một chiều có một làn xe cơ giới".'
t38('speed_limits', 'TT38-D3-K1', ('Điều 3', 'khoản 1'), '', 'qua_toc_do', 'khu_dong_dan_cu', 'Định nghĩa', 'Đường bộ trong khu đông dân cư được xác định bằng biển "Bắt đầu khu đông dân cư" và "Hết khu đông dân cư"', '',
    'Khu đông dân cư được xác định bằng biển báo bắt đầu và hết khu đông dân cư.', '1. Đường bộ trong khu đông dân cư là đoạn đường bộ', 'biển báo “Hết khu đông dân cư”.', vehicle='moi_xe_co_gioi')
t38('speed_limits', 'TT38-D3-K2-4', ('Điều 3', 'khoản 2, 3, 4'), '', 'qua_toc_do', 'moi_duong', 'Định nghĩa', 'Đường đôi: có dải phân cách giữa. Đường một chiều. Đường hai chiều: chung phần đường xe chạy, không có dải phân cách giữa', '',
    'Định nghĩa đường đôi, đường một chiều, đường hai chiều dùng trong bảng tốc độ.', '2. Đường đôi là đường có chiều đi và chiều về', 'không có dải phân cách giữa.', vehicle='moi_xe_co_gioi')
t38('speed_limits', 'TT38-D4-K2', ('Điều 4', 'khoản 2'), '', 'qua_toc_do', 'moi_duong', 'Đoạn đường không có biển tốc độ tối đa, không có biển khoảng cách an toàn', 'Áp dụng mức mặc định ở Điều 6, 7, 8 và Điều 11', '',
    'Không có biển thì theo mức mặc định của Thông tư; có biển thì theo biển.', '2. Tại những đoạn đường không bố trí biển báo tốc độ khai thác tối đa', 'Điều 11 Thông tư này.', vehicle='moi_xe_co_gioi')
t38('speed_limits', 'TT38-D6-B1-DOI', ('Điều 6', 'khoản 1'), 'Bảng 1', 'qua_toc_do', 'khu_dong_dan_cu', 'Trong khu đông dân cư, không có biển tốc độ; đường đôi hoặc đường một chiều có từ hai làn xe cơ giới trở lên', 'Tốc độ tối đa 60 km/h',
    'Xe quy định ở Điều 7, Điều 8 (xe máy chuyên dùng, xe gắn máy, xe bốn bánh có gắn động cơ)', 'Trong khu đông dân cư, đường đôi hoặc đường một chiều từ hai làn xe cơ giới: tối đa 60 km/h.', *B1, params={'max_kmh': 60, 'carriageway': 'duong_doi'}, note=TBL)
t38('speed_limits', 'TT38-D6-B1-HAI-CHIEU', ('Điều 6', 'khoản 1'), 'Bảng 1', 'qua_toc_do', 'khu_dong_dan_cu', 'Trong khu đông dân cư, không có biển tốc độ; đường hai chiều hoặc đường một chiều có một làn xe cơ giới', 'Tốc độ tối đa 50 km/h',
    'Xe quy định ở Điều 7, Điều 8 (xe máy chuyên dùng, xe gắn máy, xe bốn bánh có gắn động cơ)', 'Trong khu đông dân cư, đường hai chiều hoặc đường một chiều có một làn xe cơ giới: tối đa 50 km/h.', *B1, params={'max_kmh': 50, 'carriageway': 'duong_hai_chieu'}, note=TBL)
t38('speed_limits', 'TT38-D6-B2-DOI', ('Điều 6', 'khoản 2'), 'Bảng 2', 'qua_toc_do', 'ngoai_khu_dong_dan_cu', 'Ngoài khu đông dân cư, không phải cao tốc, không có biển tốc độ; đường đôi hoặc đường một chiều có từ hai làn xe cơ giới trở lên', 'Tốc độ tối đa 90 km/h (xe ô tô chở người đến 28 chỗ)',
    '', 'Ngoài khu đông dân cư, đường đôi hoặc đường một chiều từ hai làn xe cơ giới: ô tô chở người đến 28 chỗ tối đa 90 km/h.', *B2, params={'max_kmh': 90, 'carriageway': 'duong_doi'}, note=TBL)
t38('speed_limits', 'TT38-D6-B2-HAI-CHIEU', ('Điều 6', 'khoản 2'), 'Bảng 2', 'qua_toc_do', 'ngoai_khu_dong_dan_cu', 'Ngoài khu đông dân cư, không phải cao tốc, không có biển tốc độ; đường hai chiều hoặc đường một chiều có một làn xe cơ giới', 'Tốc độ tối đa 80 km/h (xe ô tô chở người đến 28 chỗ)',
    '', 'Ngoài khu đông dân cư, đường hai chiều hoặc đường một chiều có một làn xe cơ giới: ô tô chở người đến 28 chỗ tối đa 80 km/h.', *B2, params={'max_kmh': 80, 'carriageway': 'duong_hai_chieu'}, note=TBL)
t38('speed_limits', 'TT38-D9-K1', ('Điều 9', 'khoản 1'), '', 'qua_toc_do', 'cao_toc', 'Đường cao tốc', 'Phải được đặt biển báo tốc độ tối đa và tốc độ tối thiểu', '', 'Đường cao tốc phải có biển tốc độ khai thác tối đa và tối thiểu.',
    '1. Đường cao tốc phải được đặt biển báo', 'tốc độ khai thác tối thiểu.', vehicle='moi_xe_co_gioi')
t38('speed_limits', 'TT38-D9-K2', ('Điều 9', 'khoản 2'), '', 'qua_toc_do', 'cao_toc', 'Đường cao tốc', 'Tốc độ tối đa cho phép không quá 120 km/h', '', 'Tốc độ khai thác tối đa cho phép trên đường cao tốc là 120 km/h.',
    '2. Tốc độ khai thác tối đa cho phép trên đường cao tốc là 120 km/h.', params={'max_kmh': 120}, vehicle='moi_xe_co_gioi')
t38('speed_limits', 'TT38-D9-K3', ('Điều 9', 'khoản 3'), '', 'duoi_toc_do_toi_thieu', 'cao_toc', 'Đường cao tốc', 'Tốc độ tối thiểu cho phép là 60 km/h', 'Đường cao tốc có tốc độ thiết kế 60 km/h: theo phương án tổ chức giao thông được duyệt',
    'Tốc độ khai thác tối thiểu cho phép trên đường cao tốc là 60 km/h.', '3. Tốc độ khai thác tối thiểu cho phép trên đường cao tốc là 60 km/h.', 'được cấp có thẩm quyền phê duyệt.', params={'min_kmh': 60}, vehicle='moi_xe_co_gioi')
t38('speed_limits', 'TT38-D9-K4', ('Điều 9', 'khoản 4'), '', 'qua_toc_do', 'cao_toc', 'Đường cao tốc và đường nhánh ra, vào', 'Trị số tối đa, tối thiểu của từng đoạn do phương án tổ chức giao thông quy định', '',
    'Trị số tốc độ tối đa, tối thiểu trên cao tốc, kể cả đường nhánh ra vào, theo phương án tổ chức giao thông: văn bản không cho số riêng cho đường nhánh.', '4. Trị số tốc độ khai thác tối đa, tối thiểu cho phép trên đường cao tốc', 'được cấp có thẩm quyền phê duyệt.', vehicle='moi_xe_co_gioi')
T3 = ('Bảng 3 Tốc độ lưu hành (V km/h) Khoảng cách an toàn (m)', '100 < V ≤ 120 100')
TBL3 = 'Trích từ bảng: mỗi cặp là một dòng, tốc độ lưu hành rồi tới khoảng cách an toàn tính bằng mét.'
COND = 'Mặt đường khô ráo, không sương mù, không trơn trượt, địa hình bằng phẳng, đường thẳng, tầm nhìn bảo đảm'
t38('following_distance', 'TT38-D11-K1', ('Điều 11', 'khoản 1'), '', 'khoang_cach_an_toan', 'moi_duong', 'Có xe chạy liền trước cùng làn hoặc cùng phần đường, cùng chiều', 'Phải giữ khoảng cách an toàn; nơi có biển "Cự ly tối thiểu giữa hai xe" thì không nhỏ hơn trị số trên biển', '',
    'Phải giữ khoảng cách an toàn với xe chạy liền trước; có biển cự ly tối thiểu thì theo biển.', '1. Khi điều khiển phương tiện tham gia giao thông trên đường bộ, người lái xe', 'trị số ghi trên biển báo.', vehicle='moi_xe_co_gioi')
for code, lo, lo_in, hi, m in [('60', 60, True, 60, 35), ('60-80', 60, False, 80, 55), ('80-100', 80, False, 100, 70), ('100-120', 100, False, 120, 100)]:
    label = 'V = 60 km/h' if code == '60' else f'{lo} < V ≤ {hi} km/h'
    t38('following_distance', f'TT38-D11-B3-{code}', ('Điều 11', 'khoản 2'), 'điểm a, Bảng 3', 'khoang_cach_an_toan', 'moi_duong', COND, f'Tốc độ lưu hành {label}: khoảng cách an toàn {m} m',
        'Điều kiện xấu (điểm b): phải giữ xa hơn', f'Tốc độ lưu hành {label}: khoảng cách an toàn {m} m.', *T3,
        params={'speed_kmh_from': lo, 'from_inclusive': lo_in, 'speed_kmh_to': hi, 'to_inclusive': True, 'distance_m': m}, vehicle='moi_xe_co_gioi', note=TBL3)
t38('following_distance', 'TT38-D11-DUOI-60', ('Điều 11', 'khoản 2'), 'điểm a', 'khoang_cach_an_toan', 'moi_duong', 'Tốc độ lưu hành dưới 60 km/h', 'Chủ động giữ khoảng cách an toàn phù hợp; văn bản KHÔNG cho số mét', '',
    'Dưới 60 km/h: người lái chủ động giữ khoảng cách phù hợp, không có trị số.', 'Khi điều khiển xe chạy với tốc độ dưới 60 km/h', 'để đảm bảo an toàn giao thông.', vehicle='moi_xe_co_gioi')
t38('following_distance', 'TT38-D11-K2-B', ('Điều 11', 'khoản 2'), 'điểm b', 'khoang_cach_an_toan', 'moi_duong', 'Trời mưa, sương mù, mặt đường trơn trượt, đường quanh co, đèo dốc, tầm nhìn hạn chế', 'Phải giữ khoảng cách lớn hơn trị số trên biển hoặc trong Bảng 3; văn bản không cho số', '',
    'Điều kiện xấu: khoảng cách phải lớn hơn trị số trên biển hoặc Bảng 3.', 'b) Trong điều kiện trời mưa, có sương mù', 'quy định tại điểm a khoản này.', vehicle='moi_xe_co_gioi')

# ---------------------------------------------------------------- nguyên tắc áp dụng
def app(id, doc, key, art, clause, point, frm, to, context, description, start, end=None, **kw):
    return row('application_rules', id=id, behaviour='ap_dung', document=doc, article=art, clause=clause, point=point, effective_from=frm, effective_to=to, vehicle='moi_phuong_tien', road='moi_duong',
               context=context, description=description, quote=cut(key, start, end), url=URL[key], **kw)
app('ND168-D53-K1', 'nd-168-2024', 'n168b', 'Điều 53', 'khoản 1', '', '2025-01-01', None, 'Hiệu lực', 'Nghị định 168/2024/NĐ-CP có hiệu lực từ 01/01/2025.', '1. Nghị định này có hiệu lực thi hành từ ngày 01 tháng 01 năm 2025', 'khoản 2 Điều này.')
app('ND168-D54', 'nd-168-2024', 'n168b', 'Điều 54', 'khoản 1, 2', '', '2025-01-01', None, 'Chọn nghị định theo ngày', 'Hành vi đã kết thúc trước ngày nghị định có hiệu lực: áp dụng nghị định đang có hiệu lực lúc thực hiện hành vi. Hành vi đang thực hiện: áp dụng nghị định đang có hiệu lực lúc phát hiện.',
    '1. Trường hợp hành vi vi phạm hành chính về trật tự, an toàn giao thông trong lĩnh vực giao thông đường bộ xảy ra và kết thúc trước ngày', 'tại thời điểm phát hiện hành vi vi phạm để xử phạt.')
app('ND238-D20-K1', 'nd-238-2026', 'n238', 'Điều 20', 'khoản 1', '', '2026-08-15', None, 'Hiệu lực', 'Nghị định 238/2026/NĐ-CP (sửa Nghị định 168/2024) có hiệu lực từ 15/08/2026.', '1. Nghị định này có hiệu lực thi hành từ ngày 15 tháng 8 năm 2026.')
app('ND238-D21', 'nd-238-2026', 'n238', 'Điều 21', '', '', '2026-08-15', None, 'Chọn nghị định theo ngày', 'Hành vi xảy ra và kết thúc trước 15/08/2026: xử phạt theo nghị định đang có hiệu lực lúc thực hiện hành vi (bản chưa sửa).',
    'Điều 21. Điều khoản chuyển tiếp', 'tại thời điểm thực hiện hành vi vi phạm để xử phạt.')
app('ND168-D4-K1', 'nd-168-2024', 'n168a', 'Điều 4', 'khoản 1', '', '2025-01-01', None, 'Thời hiệu', 'Thời hiệu xử phạt là 01 năm.', '1. Thời hiệu xử phạt vi phạm hành chính về trật tự, an toàn giao thông trong lĩnh vực giao thông đường bộ là 01 năm.')
app('ND168-D4-K3-B', 'nd-168-2024', 'n168a', 'Điều 4', 'khoản 3', 'điểm b', '2025-01-01', None, 'Vi phạm do thiết bị kỹ thuật ghi nhận (camera)', 'Thời điểm chấm dứt hành vi vi phạm tính từ lúc thiết bị ghi nhận hành vi.',
    'b) Đối với các hành vi vi phạm được phát hiện thông qua phương tiện, thiết bị kỹ thuật nghiệp vụ', 'ghi nhận hành vi vi phạm.')
app('ND168-D5-K2', 'nd-168-2024', 'n168a', 'Điều 5', 'khoản 2', '', '2025-01-01', None, 'Nhiều hành vi trong một lần xử phạt', 'Phạt tiền từng hành vi; nếu có hành vi bị tước giấy phép lái xe và hành vi bị trừ điểm thì chỉ tước giấy phép lái xe.',
    'Trường hợp một cá nhân thực hiện nhiều hành vi vi phạm hành chính mà bị xử phạt trong cùng một lần thì bị phạt tiền đối với từng hành vi vi phạm', 'tước quyền sử dụng giấy phép lái xe.')
app('L36-D58-K1', 'luat-36-2024', 'l36b', 'Điều 58', 'khoản 1', '', '2025-01-01', None, 'Điểm giấy phép lái xe', 'Giấy phép lái xe có 12 điểm; trừ điểm sau khi quyết định xử phạt có hiệu lực.', '1. Điểm của giấy phép lái xe được dùng để quản lý', 'bao gồm 12 điểm.', params={'full_points': 12})
app('L36-D58-K2', 'luat-36-2024', 'l36b', 'Điều 58', 'khoản 2', '', '2025-01-01', None, 'Phục hồi điểm', 'Chưa bị trừ hết điểm và không bị trừ điểm trong 12 tháng kể từ lần trừ gần nhất thì được phục hồi đủ 12 điểm.',
    '2. Giấy phép lái xe chưa bị trừ hết điểm', 'được phục hồi đủ 12 điểm.', params={'restore_after_months': 12})
app('L36-D58-K3', 'luat-36-2024', 'l36b', 'Điều 58', 'khoản 3', '', '2025-01-01', None, 'Bị trừ hết điểm', 'Bị trừ hết điểm thì không được lái theo giấy phép đó; sau ít nhất 06 tháng được kiểm tra lại kiến thức pháp luật, đạt thì phục hồi đủ 12 điểm.',
    '3. Trường hợp giấy phép lái xe bị trừ hết điểm', 'thì được phục hồi đủ 12 điểm.', params={'retest_after_months': 6})
for r in ROWS['application_rules']:
    if r['document'] == 'luat-36-2024': same_in_vbhn(r)
app('ND168-D50-K1-A', 'nd-168-2024', 'n168b', 'Điều 50', 'khoản 1', 'điểm a', '2025-01-01', None, 'Trừ điểm', 'Trừ điểm ngay sau khi quyết định xử phạt có hiệu lực thi hành.', 'a) Việc trừ điểm giấy phép lái xe được thực hiện ngay sau khi', 'có hiệu lực thi hành;')
app('ND168-D50-K1-B', 'nd-168-2024', 'n168b', 'Điều 50', 'khoản 1', 'điểm b', '2025-01-01', None, 'Nhiều hành vi bị trừ điểm trong một lần xử phạt', 'Chỉ trừ điểm của hành vi bị trừ nhiều điểm nhất (không cộng dồn).',
    'b) Trường hợp cá nhân thực hiện nhiều hành vi vi phạm hành chính hoặc vi phạm hành chính nhiều lần mà bị xử phạt trong cùng một lần', 'bị trừ nhiều điểm nhất;')
app('ND168-D50-K1-C', 'nd-168-2024', 'n168b', 'Điều 50', 'khoản 1', 'điểm c', '2025-01-01', None, 'Số điểm còn lại ít hơn số bị trừ', 'Trừ hết số điểm còn lại.', 'c) Trường hợp số điểm còn lại của giấy phép lái xe ít hơn số điểm bị trừ', 'của giấy phép lái xe đó;')
app('ND168-D50-K1-DD', 'nd-168-2024', 'n168b', 'Điều 50', 'khoản 1', 'điểm đ', '2025-01-01', '2026-08-14', 'Giấy phép đang bị tước', 'Không trừ điểm khi giấy phép lái xe đang trong thời hạn bị tước quyền sử dụng.',
    'đ) Không trừ điểm giấy phép lái xe khi giấy phép lái xe đó đang trong thời hạn bị tước quyền sử dụng giấy phép lái xe.')
app('ND168-D50-K1-DD@2026-08-15', 'nd-168-2024', 'n238', 'Điều 50', 'khoản 1', 'điểm đ', '2026-08-15', None, 'Giấy phép đang bị tước', 'Như trước, thêm trường hợp giấy phép lái xe quốc tế (Nghị định 238/2026 Điều 17 khoản 1 viết lại điểm này).',
    'đ) Không trừ điểm giấy phép lái xe khi giấy phép lái xe đó đang trong thời hạn bị tước quyền sử dụng giấy phép lái xe, giấy phép lái xe quốc tế.',
    None, amendment={'document': 'nd-238-2026', 'article': 'Điều 17 khoản 1', 'quote': cut('n238', '1. Sửa đổi, bổ sung điểm đ khoản 1 như sau:', 'giấy phép lái xe quốc tế.".'), 'url': URL['n238'], 'effect': 'Viết lại điểm đ khoản 1 Điều 50.'})
app('ND168-D51-K2-A', 'nd-168-2024', 'n168b', 'Điều 51', 'khoản 2', 'điểm a', '2025-01-01', None, 'Phục hồi điểm', 'Đủ 12 tháng kể từ lần bị trừ điểm gần nhất thì điểm tự động phục hồi đủ 12 điểm.', 'a) Khi đủ thời hạn 12 tháng, kể từ ngày bị trừ điểm giấy phép lái xe gần nhất', 'an toàn giao thông đường bộ;')
row('application_rules', id='ND168-D47', behaviour='ap_dung', document='nd-168-2024', article='Điều 47', effective_from='2025-01-01', vehicle='moi_phuong_tien', road='moi_duong', context='Thủ tục xử phạt, việc dùng thiết bị kỹ thuật nghiệp vụ để phát hiện vi phạm',
    description='Thủ tục xử phạt đối với vi phạm do thiết bị kỹ thuật ghi nhận.', url=URL['n168b'], status='chua_doi_chieu',
    unverified='Chưa đọc Điều 47 và Nghị định 238/2026 sửa điểm h khoản 3, điểm c khoản 5 của điều này; V05-04 (camera, biên bản) phải đọc trước khi dùng')
row('application_rules', id='SAI-SO-DO-TOC-DO', behaviour='qua_toc_do', document='', article='', effective_from=None, vehicle='moi_phuong_tien', road='moi_duong', context='Sai số của thiết bị đo tốc độ khi xác định mức vượt',
    description='Có trừ sai số của thiết bị đo trước khi so với giới hạn hay không.', url='', status='chua_doi_chieu',
    unverified='Không thấy quy định này trong Luật 36/2024, Nghị định 168/2024, Nghị định 238/2026, Thông tư 38/2024; chưa tìm văn bản đo lường của ngành công an. Game không được tự đặt một mức trừ sai số rồi gọi đó là luật')

# ---------------------------------------------------------------- nguồn
def files(*keys, notes=None):
    out = []
    for k in keys:
        e = LOG[URL[k]]; e = {'url': URL[k], 'downloaded_at': e['downloaded_at'], 'bytes': e['bytes'], 'sha256': e['sha256']}
        if k in PAGES: e['pages'] = PAGES[k]
        if notes and k in notes: e['note'] = notes[k]
        out.append(e)
    return out
def searches():
    """Các lần tìm văn bản sửa đổi là việc làm tay bằng congbao_search.py: giữ nguyên phần đã ghi trong sources.json, sửa tay ở đó."""
    return json.loads((LAWS / 'sources.json').read_text(encoding='utf-8'))['amendment_checks'][0]['searches']
CHECKS = [
 {'checked_on': TODAY, 'where': 'Công báo, tìm văn bản quy phạm pháp luật: https://api-searchcongbao.chinhphu.vn/search/van-ban/nhom/vbqpp (API mà trang congbao.chinhphu.vn dùng)', 'searches': searches(),
  'result': 'Sửa Nghị định 168/2024: chỉ thấy 238/2026/NĐ-CP. Sửa Luật 36/2024: chỉ thấy Luật 118/2025/QH15 (Luật 135/2025/QH15 và 146/2025/QH15 hiện trong kết quả nhưng toàn văn không nhắc Luật 36/2024: đã tải và tìm chữ). Sửa hoặc thay Thông tư 38/2024: không thấy. Sửa hoặc thay QCVN 41:2024 (Thông tư 51/2024): không thấy. Các nghị định 236/2026, 241/2026 sửa nghị định khác (151/2024, 165/2024).'},
 {'checked_on': TODAY, 'where': 'Nguồn thứ cấp (báo, trang tra cứu), chỉ để biết có gì cần tìm, không dùng làm căn cứ', 'searches': [],
  'result': 'Có dự thảo thông tư sửa Thông tư 38/2024 (đăng lấy ý kiến tháng 11/2026) và dự thảo QCVN 41:2026/BXD; chưa thấy bản ban hành ở nguồn chính thức.'},
]
SOURCES = {
 'format': 'carsml-law-sources', 'version': 1, 'checked_on': TODAY,
 'notes': [
  'Chỉ ghi URL, ngày giờ tải (UTC), cỡ file và SHA-256. File tải về và toàn văn không nằm trong repo: tải lại theo URL rồi so SHA-256.',
  'Mọi file đều tải từ máy chủ chính thức: congbao.chinhphu.vn / congbaocdn.chinhphu.vn (Công báo), vanban.chinhphu.vn / datafiles.chinhphu.vn (Cổng thông tin điện tử Chính phủ).',
  'read: toan_van = đã đọc cả văn bản; mot_phan = chỉ đọc các điều ghi ở read_parts; chua_doc = đã tải, chưa đọc.'],
 'documents': [
  {'id': 'luat-36-2024', 'number': '36/2024/QH15', 'type': 'Luật', 'title': 'Luật Trật tự, an toàn giao thông đường bộ', 'issuer': 'Quốc hội', 'issued': '2024-06-27', 'effective_from': '2025-01-01', 'effective_to': None,
   'published': 'Công báo số 977+978 và 979+980 ngày 24-08-2024', 'page_url': 'https://vanban.chinhphu.vn/?pageid=27160&docid=211194&classid=1&typegroupid=3',
   'relations': [{'kind': 'duoc_sua_boi', 'target': 'luat-118-2025', 'note': 'Từ 01/07/2026. Trong Chương II (quy tắc giao thông): sửa khoản 3 Điều 10, khoản 3 Điều 27 và đổi tên bộ ở vài khoản (trong đó có khoản 13 Điều 11, khoản 4 Điều 12); Điều 13 đến 22, 24 đến 26, 28 đến 33 giữ nguyên từng chữ (so từng điều của Luật gốc với VBHN 55)'},
                 {'kind': 'duoc_hop_nhat_trong', 'target': 'vbhn-55-2026'}, {'kind': 'thay_the', 'target': 'Luật Giao thông đường bộ 23/2008/QH12', 'note': 'Điều 88 khoản 3: Luật 23/2008/QH12 hết hiệu lực từ ngày Luật này có hiệu lực, trừ các trường hợp ở Điều 89'}],
   'note': 'Khoản 3 Điều 10 (trẻ em trên ô tô) có ngày hiệu lực riêng: 01/01/2026 theo bản gốc, Luật 118/2025 đổi thành 01/07/2026.',
   'read': 'mot_phan', 'read_parts': 'Điều 9 đến 16, 18, 20, 22, 25, 26, 58, 88; mọi điều được so tự động với VBHN 55', 'files': files('l36a', 'l36b')},
  {'id': 'luat-118-2025', 'number': '118/2025/QH15', 'type': 'Luật', 'title': 'Luật sửa đổi, bổ sung một số điều của 10 luật có liên quan đến an ninh, trật tự', 'issuer': 'Quốc hội', 'issued': '2025-12-10', 'effective_from': '2026-07-01', 'effective_to': None,
   'published': 'Công báo số 35 ngày 21-01-2026', 'page_url': '',
   'relations': [{'kind': 'sua_doi', 'target': 'luat-36-2024', 'note': 'Điều 7 của Luật 118/2025. Điểm a khoản 20 Điều 7 (sửa khoản 2 Điều 88 của Luật 36/2024) có hiệu lực từ 01/01/2026 (Điều 11 khoản 2)'}],
   'read': 'mot_phan', 'read_parts': 'Điều 7 (các khoản sửa Luật 36/2024), Điều 11', 'files': files('l118')},
  {'id': 'vbhn-55-2026', 'number': '55/VBHN-VPQH', 'type': 'Văn bản hợp nhất', 'title': 'Luật Trật tự, an toàn giao thông đường bộ (hợp nhất Luật 36/2024/QH15 và Luật 118/2025/QH15)', 'issuer': 'Văn phòng Quốc hội', 'issued': '2026-03-23',
   'effective_from': None, 'effective_to': None, 'published': 'Công báo số 193 ngày 09-04-2026', 'page_url': 'https://congbao.chinhphu.vn/van-ban/van-ban-hop-nhat-so-55-vbhn-vpqh-469185.htm',
   'relations': [{'kind': 'hop_nhat', 'target': 'luat-36-2024'}, {'kind': 'hop_nhat', 'target': 'luat-118-2025'}],
   'note': 'Văn bản hợp nhất không có ngày hiệu lực riêng: hiệu lực của từng điều theo luật gốc và luật sửa đổi.',
   'read': 'mot_phan', 'read_parts': 'Các câu trích trong traffic_rules.json và Điều 58; mọi điều được so tự động với Luật gốc', 'files': files('vbhn', 'vbhn_cp', notes={'vbhn_cp': 'Bản trên vanban.chinhphu.vn (docid 217295), không dùng để trích'})},
  {'id': 'luat-35-2024', 'number': '35/2024/QH15', 'type': 'Luật', 'title': 'Luật Đường bộ', 'issuer': 'Quốc hội', 'issued': '2024-06-27', 'effective_from': '2025-01-01', 'effective_to': None,
   'published': 'Công báo số 983+984 ngày 25-08-2024', 'page_url': '', 'relations': [], 'note': 'Điều 85: hiệu lực từ 01/01/2025, riêng điểm a, b khoản 2 Điều 42, Điều 43, Điều 50, khoản 1 Điều 84 từ 01/10/2024. Chưa tra các luật sửa nó.',
   'read': 'mot_phan', 'read_parts': 'Chỉ Điều 85 (hiệu lực) và dòng thông qua; nội dung chưa đọc', 'files': files('l35')},
  {'id': 'nd-168-2024', 'number': '168/2024/NĐ-CP', 'type': 'Nghị định', 'title': 'Quy định xử phạt vi phạm hành chính về trật tự, an toàn giao thông trong lĩnh vực giao thông đường bộ; trừ điểm, phục hồi điểm giấy phép lái xe', 'issuer': 'Chính phủ',
   'issued': '2024-12-26', 'effective_from': '2025-01-01', 'effective_to': None, 'published': 'Công báo số 75+76 và 77+78 ngày 16-01-2025', 'page_url': 'https://congbao.chinhphu.vn/tai-ve-van-ban-so-168-2024-nd-cp-43733-54010',
   'relations': [{'kind': 'duoc_sua_boi', 'target': 'nd-238-2026', 'note': 'Từ 15/08/2026. Sửa, không thay thế'}],
   'note': 'Điểm m khoản 3 Điều 6 có hiệu lực từ 01/01/2026 (Điều 53 khoản 2).',
   'read': 'mot_phan', 'read_parts': 'Điều 4, 5, 6 (toàn bộ), 7 khoản 1 và 2, 50, 51, 53, 54', 'files': files('n168a', 'n168b')},
  {'id': 'nd-238-2026', 'number': '238/2026/NĐ-CP', 'type': 'Nghị định', 'title': 'Sửa đổi, bổ sung một số điều của Nghị định số 168/2024/NĐ-CP', 'issuer': 'Chính phủ', 'issued': '2026-06-26', 'effective_from': '2026-08-15', 'effective_to': None,
   'published': 'Công báo số 391 ngày 13-07-2026', 'page_url': 'https://congbao.chinhphu.vn/van-ban/nghi-dinh-so-238-2026-nd-cp-469913/66580.htm',
   'relations': [{'kind': 'sua_doi', 'target': 'nd-168-2024', 'note': 'Với Điều 6 (ô tô): Điều 2 thêm khoản 1a (cảnh cáo, thiết bị an toàn cho trẻ em) và viết lại điểm m khoản 3; Điều 19 thêm cụm từ vào điểm h khoản 3, điểm a khoản 2, điểm g và điểm i khoản 5, điểm c khoản 7, thay cụm từ ở điểm p khoản 5. KHÔNG đổi mức tiền hay điểm trừ của hành vi nào trong bảng penalties.json. Điều 17 viết lại điểm đ khoản 1 Điều 50'}],
   'read': 'mot_phan', 'read_parts': 'Điều 2, 17, 19, 20, 21; đã tìm mọi chỗ văn bản nhắc tới Điều 6', 'files': files('n238')},
  {'id': 'nd-336-2025', 'number': '336/2025/NĐ-CP', 'type': 'Nghị định', 'title': 'Quy định xử phạt vi phạm hành chính trong hoạt động đường bộ', 'issuer': 'Chính phủ', 'issued': '2025-12-22', 'effective_from': '2026-03-01', 'effective_to': None,
   'published': 'Công báo số 01 ngày 06-01-2026', 'page_url': '', 'relations': [], 'note': 'Không sửa, không thay Nghị định 168/2024. Chỗ duy nhất nhắc số 168/2024 là tên Điều 25, điều này bãi bỏ một số điều khoản của Nghị định 100/2019/NĐ-CP (văn bản đã được 123/2021 và 168/2024 sửa).',
   'read': 'mot_phan', 'read_parts': 'Điều 25, 26, 27 và mọi chỗ nhắc tới số 168/2024', 'files': files('n336')},
  {'id': 'tt-38-2024', 'number': '38/2024/TT-BGTVT', 'type': 'Thông tư', 'title': 'Quy định về tốc độ và khoảng cách an toàn của xe cơ giới, xe máy chuyên dùng tham gia giao thông trên đường bộ', 'issuer': 'Bộ Giao thông vận tải',
   'issued': '2024-11-15', 'effective_from': '2025-01-01', 'effective_to': None, 'published': 'Công báo số 1355+1356 ngày 18-12-2024', 'page_url': 'https://vanban.chinhphu.vn/?pageid=27160&docid=211873&classid=1',
   'relations': [{'kind': 'thay_the', 'target': 'Thông tư 31/2019/TT-BGTVT', 'note': 'Điều 12 khoản 1'}],
   'read': 'mot_phan', 'read_parts': 'Điều 3 đến 12', 'files': files('t38', 't38_cp', notes={'t38_cp': 'Bản trên vanban.chinhphu.vn, không dùng để trích'})},
  {'id': 'qcvn-41-2024', 'number': 'QCVN 41:2024/BGTVT (Thông tư 51/2024/TT-BGTVT)', 'type': 'Quy chuẩn kỹ thuật quốc gia', 'title': 'Quy chuẩn kỹ thuật quốc gia về báo hiệu đường bộ', 'issuer': 'Bộ Giao thông vận tải',
   'issued': '2024-11-15', 'effective_from': '2025-01-01', 'effective_to': None, 'published': 'Công báo số 1359+1360 đến 1367+1368 ngày 19-12-2024', 'page_url': 'https://vanban.chinhphu.vn/?pageid=27160&docid=211908&classid=1&orggroupid=4',
   'relations': [{'kind': 'thay_the', 'target': 'Thông tư 54/2019/TT-BGTVT (QCVN 41:2019/BGTVT)', 'note': 'Điều 2 khoản 2 của Thông tư 51/2024/TT-BGTVT'}], 'note': 'Bản Công báo in hình xám; bản kèm Thông tư trên vanban.chinhphu.vn (51-bgtvt-kem.pdf) có hình màu. Kết quả đối chiếu từng biển nằm ở data/signs/signs.json.',
   'read': 'mot_phan', 'read_parts': 'Thông tư ban hành; Điều 12 (Bảng 1, 2), 16, 17, 18, 39, 41, 47; Phụ lục A mục A.2; các mục và hình của Phụ lục B, C, D, E, F, M, P về 45 mã biển trong game. Phụ lục G (vạch kẻ đường) chưa đọc',
   'files': files('q41_1', 'q41_2', 'q41_3', 'q41_4', 'q41_5', 'q41_tt', 'q41_mau', notes={'q41_mau': 'Bản màu, 403 trang; "bản màu trang N" trong signs.json là trang của file này', 'q41_tt': 'Thông tư ban hành, 1 trang'})},
 ],
 'amendment_checks': CHECKS,
 'not_reachable': [
  {'site': 'vbpl.vn', 'tried_on': TODAY, 'result': 'Trang là ứng dụng JavaScript: tải bằng curl chỉ nhận vỏ trang, không đọc được lược đồ hay toàn văn'},
  {'site': 'moc.gov.vn', 'tried_on': TODAY, 'result': 'Không kết nối được từ máy dựng'},
  {'site': 'tieuchuan.vsqi.gov.vn', 'tried_on': TODAY, 'result': 'Không kết nối được từ máy dựng'},
  {'site': 'vanban.chinhphu.vn (ô tìm kiếm)', 'tried_on': TODAY, 'result': 'Tìm kiếm trả HTTP 500 khi gọi bằng máy; trang của từng văn bản và file đính kèm thì tải được'},
 ],
}

# ---------------------------------------------------------------- số trong game
GAME = {
 'format': 'carsml-law-game-numbers', 'version': 1, 'checked_on': TODAY,
 'notes': ['Mỗi dòng: một số đang dùng trong game, luật nói gì về nó (rules là id trong các file cùng thư mục), và kết luận.',
           'verdict: khop = đúng với luật; theo_bien = luật để cho biển hoặc phương án tổ chức giao thông quyết định, số trong game là số tự chọn hợp lệ; luat_khong_cho_so = luật không có con số, số trong game là [ước] và không được dùng làm ngưỡng phạt; luat_khong_buoc = luật không buộc và không cấm điều game đang làm; khac = game làm khác luật, cần ticket; chua_ro = chưa tìm được quy định.',
           'Ticket này không sửa code hay dữ liệu đường: các dòng khac và chua_ro là việc để mở ticket.'],
 'rows': [
  {'id': 'G-TOC-DO-PHO', 'number': 'Giới hạn 50 km/h trên phố hai làn, hai chiều (mặt cắt pho_hai_lan, pho_bai_ben_phai)', 'where': 'data/roads/ha_noi_hai_phong_01.json: sections.*.speed_kmh', 'game_value': '50 km/h',
   'rules': ['TT38-D6-B1-HAI-CHIEU', 'TT38-D3-K1'], 'law_says': 'Trong khu đông dân cư, đường hai chiều: tối đa 50 km/h khi không có biển.', 'verdict': 'khop',
   'note': 'Tuyến không có biển "Bắt đầu khu đông dân cư" (R.420) nên về chữ nghĩa chưa có gì xác định đây là khu đông dân cư; giới hạn hiện đứng được là nhờ biển P.127 ghi 50. Thư viện biển của game chưa có R.420 "Bắt đầu khu đông dân cư", R.421 "Hết khu đông dân cư": nên thêm vào thư viện và vào tuyến.'},
  {'id': 'G-TOC-DO-DAI-LO', 'number': 'Giới hạn 60 km/h trên đại lộ có dải phân cách, hai làn mỗi chiều (mặt cắt dai_lo)', 'where': 'data/roads/ha_noi_hai_phong_01.json: sections.dai_lo.speed_kmh', 'game_value': '60 km/h',
   'rules': ['TT38-D6-B1-DOI', 'TT38-D3-K2-4'], 'law_says': 'Trong khu đông dân cư, đường đôi: tối đa 60 km/h khi không có biển.', 'verdict': 'khop', 'note': 'Cùng ghi chú về biển khu đông dân cư như dòng trên.'},
  {'id': 'G-TOC-DO-40', 'number': 'Các đoạn 40 km/h: pho_2 từ lý trình 90 đến 270, pho_vong_nam, cau_vuot', 'where': 'data/roads/ha_noi_hai_phong_01.json: segments.*.speed_kmh, speeds', 'game_value': '40 km/h',
   'rules': ['TT38-D4-K2'], 'law_says': 'Có biển tốc độ thì theo biển; biển có thể ghi thấp hơn mức mặc định. Thông tư không cho con số 40 cho trường hợp nào của ô tô con.', 'verdict': 'theo_bien', 'note': 'Game tự sinh biển P.127 ở chỗ đổi giới hạn.'},
  {'id': 'G-TOC-DO-NGOAI-THANH', 'number': 'Giới hạn 60 km/h trên đường ngoại thành hai chiều, một làn mỗi chiều (mặt cắt duong_ngoai_thanh)', 'where': 'data/roads/ha_noi_hai_phong_01.json: sections.duong_ngoai_thanh.speed_kmh', 'game_value': '60 km/h',
   'rules': ['TT38-D6-B2-HAI-CHIEU', 'TT38-D4-K2'], 'law_says': 'Ngoài khu đông dân cư, đường hai chiều, ô tô chở người đến 28 chỗ: tối đa 80 km/h khi không có biển.', 'verdict': 'theo_bien',
   'note': 'Game đặt biển P.127 ghi 60, thấp hơn mức mặc định 80: hợp lệ. Nếu bỏ biển thì mức mặc định là 80 (hoặc 50 nếu coi đoạn này là khu đông dân cư).'},
  {'id': 'G-TOC-DO-DUONG-DAN', 'number': 'Đường dẫn lên cao tốc 50 rồi 80 km/h; lối ra 80, 60, 40 km/h', 'where': 'data/roads/ha_noi_hai_phong_01.json: segments duong_len, loi_ra', 'game_value': '50 / 80 / 60 / 40 km/h',
   'rules': ['TT38-D9-K4'], 'law_says': 'Trị số trên đường nhánh ra, vào cao tốc do phương án tổ chức giao thông quy định; Thông tư không cho con số.', 'verdict': 'theo_bien', 'note': ''},
  {'id': 'G-TOC-DO-CAO-TOC', 'number': 'Giới hạn 100 km/h trên cao tốc (mặt cắt cao_toc, cao_toc_lan_phu)', 'where': 'data/roads/ha_noi_hai_phong_01.json: sections.cao_toc.speed_kmh', 'game_value': '100 km/h',
   'rules': ['TT38-D9-K1', 'TT38-D9-K2'], 'law_says': 'Cao tốc phải có biển tốc độ tối đa; tối đa cho phép là 120 km/h.', 'verdict': 'theo_bien', 'note': '100 nằm trong mức cho phép. Tuyến có biển P.127 và biển IE.452 ghi trị số.'},
  {'id': 'G-TOC-DO-TOI-THIEU', 'number': 'Tốc độ tối thiểu 60 km/h trên cao tốc', 'where': 'data/roads/ha_noi_hai_phong_01.json: sections.cao_toc.min_kmh', 'game_value': '60 km/h',
   'rules': ['TT38-D9-K3', 'TT38-D9-K1', 'ND168-D6-K3-O'], 'law_says': 'Tốc độ tối thiểu cho phép trên cao tốc là 60 km/h và phải được đặt biển.', 'verdict': 'khop',
   'note': 'min_kmh hiện chỉ dùng để vẽ số trên biển IE.452 (biển bắt đầu đường cao tốc); chưa có gì trong lõi dùng nó để đánh giá người chơi. Thư viện biển của game chưa có biển R.306 "Tốc độ tối thiểu cho phép".'},
  {'id': 'G-KHOANG-CACH', 'number': 'Khoảng cách xe do máy lái muốn giữ với xe trước = gap của tài xế + tốc độ x (headway của xe x headway của tài xế): xe 1,3 đến 1,9 giây (xe máy 0,9), tài xế nhân 0,8 / 1,0 / 1,35, gap 1,7 / 2,1 / 2,6 m',
   'where': 'data/traffic/vehicles.toml: headway, gap; crates/core/src/traffic/follow.rs (wanted_gap); crates/core/src/traffic/sim.rs (k.headway * d.headway)',
   'game_value': 'Sedan: tài xế "normal" 24 m ở 60 km/h, 38 m ở 100 km/h; "impatient" 19 m và 31 m; "careful" 32 m và 51 m. Chỉ citybus với tài xế "careful" đạt Bảng 3 ở 60 đến 100 km/h (45 m, 60 m, 74 m); pickup và postvan "careful" chỉ đạt ở đúng 60 km/h',
   'rules': ['TT38-D11-K1', 'TT38-D11-B3-60', 'TT38-D11-B3-60-80', 'TT38-D11-B3-80-100', 'TT38-D11-B3-100-120', 'TT38-D11-DUOI-60', 'ND168-D6-K4-L', 'ND168-D6-K5-D'],
   'law_says': 'Khi không có biển: 35 m ở 60 km/h; 55 m khi trên 60 đến 80; 70 m khi trên 80 đến 100; 100 m khi trên 100 đến 120. Dưới 60 km/h không có số.', 'verdict': 'khac',
   'note': 'Từ 60 km/h trở lên gần như mọi xe do máy lái bám gần hơn Bảng 3 (55% tài xế là "normal", 20% "impatient"). Ngoài cao tốc chỉ bị phạt khi để xảy ra va chạm (hoặc có biển P.121); trên cao tốc thì không giữ khoảng cách đã là hành vi bị phạt. Số trong game tính bằng công thức trên từ file thông số, chưa đo trong mô phỏng. Với người chơi: V05-03 lấy ngưỡng từ following_distance.json, không lấy từ thói quen của xe máy lái.'},
  {'id': 'G-XI-NHAN-CHUYEN-LAN', 'number': 'Xe do máy lái bật xi nhan 3 giây (ô tô), 1,5 giây (xe máy) rồi mới sang làn', 'where': 'crates/core/src/traffic/lanes.rs: WARN = 3.0; crates/core/src/traffic/bike.rs: WARN = 1.5', 'game_value': '3,0 s và 1,5 s',
   'rules': ['L36-D13-K2', 'ND168-D6-K2-A', 'ND168-D6-K5-G'], 'law_says': '"Khi chuyển làn đường phải có tín hiệu báo trước". Luật và nghị định không cho số giây hay số mét.', 'verdict': 'luat_khong_cho_so',
   'note': 'Giữ làm thói quen lái của xe máy lái thì được. V05-03 không được phạt người chơi vì "xi nhan chưa đủ 3 giây": chỉ có thể xét có tín hiệu trước khi bánh xe qua vạch hay không.'},
  {'id': 'G-XI-NHAN-RE', 'number': 'Xi nhan trước khi rẽ; mấu tự trả xi nhan theo góc vô lăng', 'where': 'crates/core/src/lights.rs: CANCEL_ARM, CANCEL_AT', 'game_value': 'Không có ngưỡng thời gian',
   'rules': ['L36-D15-K2', 'ND168-D6-K3-C'], 'law_says': 'Trước khi chuyển hướng phải có tín hiệu báo hướng rẽ và phải dùng liên tục trong quá trình chuyển hướng. Không có số giây hay số mét.', 'verdict': 'luat_khong_cho_so',
   'note': 'Mấu tự trả có thể tắt xi nhan khi xe chưa rẽ xong; khi V05-03 xét "liên tục trong quá trình chuyển hướng" phải tính tới điều này.'},
  {'id': 'G-DEN-XE-MAY', 'number': 'Xe máy do máy lái luôn bật đèn trước, cả ban ngày', 'where': 'game/traffic/bike_model.gd; DECISIONS.md (đèn trước xe máy luôn bật)', 'game_value': 'Luôn bật',
   'rules': ['L36-D20-K1', 'ND168-D6-K3-G'], 'law_says': 'Phải bật đèn chiếu sáng phía trước từ 18 giờ đến 06 giờ hoặc khi tầm nhìn bị hạn chế. Không có quy định buộc xe máy bật đèn ban ngày, và cũng không cấm. Mức phạt xe máy không bật đèn trong khung giờ đó ở điểm g khoản 1 Điều 7 Nghị định 168/2024 (200.000 đến 400.000 đồng), chưa đưa vào bảng vì bảng chỉ có ô tô.',
   'verdict': 'luat_khong_buoc', 'note': 'Không trái luật. Đây là lựa chọn hình ảnh (xe đời mới không có công tắc tắt đèn), không phải quy định; đừng ghi trong game rằng luật bắt buộc.'},
  {'id': 'G-DEN-VANG', 'number': 'Đèn vàng 3 giây, mọi hướng cùng đỏ 2 giây, xanh 18 đến 28 giây', 'where': 'data/roads/ha_noi_hai_phong_01.json: junction.signals', 'game_value': 'vàng 3 s, cùng đỏ 2 s, xanh 18 đến 28 s',
   'rules': ['L36-D11-K4-B'], 'law_says': 'QCVN 41:2024/BGTVT Phụ lục A mục A.2: "Thời gian đèn xanh tối thiểu cho một hướng giao thông ít nhất là 15 giây". Không tìm thấy số giây cho đèn vàng trong phần quy chuẩn đã đọc.', 'verdict': 'chua_ro',
   'note': 'Xanh trong game đều từ 18 giây: đạt mức tối thiểu. Thời gian vàng và cùng đỏ là [ước].'},
  {'id': 'G-DEN-VANG-XE-MAY-LAI', 'number': 'Xe do máy lái gặp đèn vàng: chỉ dừng nếu phanh êm hơn 2,0 m/s² mà kịp trước vạch, không thì đi tiếp', 'where': 'crates/core/src/traffic/junction.rs: SOFT = 2.0', 'game_value': '2,0 m/s²',
   'rules': ['L36-D11-K4-B', 'ND168-D6-K9-B'], 'law_says': 'Đèn vàng phải dừng lại trước vạch dừng; chỉ xe đang ở trên vạch dừng hoặc đã qua vạch mới được đi tiếp.', 'verdict': 'khac',
   'note': 'Luật không có ngoại lệ "không kịp dừng êm". Với xe máy lái đây là cách lái thường gặp ngoài đường; với người chơi thì V05-03 phải xét theo câu chữ của luật, và nên cân nhắc ghi đây là "cần xem xét thêm" thay vì phạt khi phanh gấp mới kịp.'},
 ],
}

# ---------------------------------------------------------------- kiểm và ghi
if MISS:
    for m in MISS: print('KHÔNG THẤY', m)
    sys.exit(1)
ALL = [r for rows in ROWS.values() for r in rows]
ids = [r['id'] for r in ALL]; assert len(ids) == len(set(ids)), [i for i in ids if ids.count(i) > 1]
DOCS = {d['id'] for d in SOURCES['documents']}
HAY = {'nd-168-2024': ['n168a', 'n168b', 'n238'], 'nd-238-2026': ['n238'], 'luat-36-2024': ['l36a', 'l36b'], 'tt-38-2024': ['t38'], 'qcvn-41-2024': ['q41_1', 'q41_2']}
for r in ALL:
    if r['status'] == 'da_doi_chieu':
        assert r['document'] in DOCS and r['url'].startswith('https://') and r['quote'] and not r['unverified'], r['id']
        assert any(r['quote'].strip('"') in TXT[k] or r['quote'] in TXT[k] for k in HAY[r['document']]), ('trích dẫn không có trong văn bản', r['id'])
        assert r['effective_from'], r['id']
    else:
        assert r['unverified'], r['id']
    if r['fine_min_vnd'] is not None: assert 0 < r['fine_min_vnd'] <= r['fine_max_vnd'], r['id']
    if r['effective_to']: assert r['effective_from'] < r['effective_to'], r['id']
    if 'amendment' in r: assert r['amendment']['quote'] in TXT['n238'], r['id']
for g in GAME['rows']:
    for i in g['rules']: assert i in ids, (g['id'], i)
# các bậc tốc độ không chồng nhau, không hở
tiers = sorted((r['params']['over_kmh_from'], r['params']['over_kmh_to'], r['params']['from_inclusive'], r['params']['to_inclusive']) for r in ROWS['penalties'] if r['behaviour'] == 'qua_toc_do')
assert [t[0] for t in tiers] == [5, 10, 20, 35] and [t[1] for t in tiers] == [10, 20, 35, None], tiers

HEAD = {
 'penalties': ('Mức phạt và điểm trừ đối với người điều khiển xe ô tô (Điều 6 Nghị định 168/2024/NĐ-CP, đã tính các sửa đổi của Nghị định 238/2026/NĐ-CP). Mỗi dòng một mức phạt với khoảng hiệu lực riêng.', [
   'Điều 6 không có điểm nào phạt chạy quá tốc độ dưới 05 km/h.',
   'Nghị định 238/2026 không đổi mức tiền hay điểm trừ của dòng nào ở đây; bốn điểm bị thêm cụm từ có hai dòng (trước và từ 15/08/2026), dòng sau có trường amendment trích câu sửa. Không có văn bản hợp nhất chính thức của hai nghị định nên không ghép lời văn mới.',
   'fine_quote là câu đầu của khoản; points lấy từ khoản 16 Điều 6 (points_ref). Điểm nào khoản 16 không liệt kê thì points = 0.',
   'evidence (bằng chứng cần) là điều dự án suy ra từ cấu thành của điểm đó để V05-03 biết phải ghi gì; không phải lời văn bản.',
   'Chưa có trong bảng: khoản 1a và điểm m khoản 3 (trẻ em), khoản 12, 13, 14 (lạng lách, đánh võng, đuổi nhau), điểm b, c, d khoản 11 (không chấp hành kiểm tra, ma túy), các điểm về xe kéo, chở người, chở hàng, thu phí, đường sắt, xe ưu tiên.']),
 'traffic_rules': ('Quy tắc giao thông trong Luật Trật tự, an toàn giao thông đường bộ 36/2024/QH15 mà các mức phạt dựa vào. Không có tiền phạt ở đây.', []),
 'speed_limits': ('Tốc độ tối đa, tối thiểu theo Thông tư 38/2024/TT-BGTVT cho ô tô con (ô tô chở người đến 28 chỗ).', ['Tính đến 2026-12-25 không thấy văn bản sửa hoặc thay Thông tư 38/2024 trên Công báo.']),
 'following_distance': ('Khoảng cách an toàn giữa hai xe theo Điều 11 Thông tư 38/2024/TT-BGTVT.', []),
 'application_rules': ('Nguyên tắc áp dụng: nghị định nào theo ngày nào, nhiều hành vi một lần, trừ điểm và phục hồi điểm giấy phép lái xe.', []),
}
OUT.mkdir(parents=True, exist_ok=True)
def dump(name, obj):
    (OUT / name).write_text(json.dumps(obj, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
counts = {}
for name, rows in ROWS.items():
    d, notes = HEAD[name]
    dump(name + '.json', {'format': 'carsml-law-rules', 'version': 1, 'checked_on': TODAY, 'about': d, 'notes': notes, 'rules': rows})
    counts[name] = (sum(r['status'] == 'da_doi_chieu' for r in rows), sum(r['status'] != 'da_doi_chieu' for r in rows))
dump('sources.json', SOURCES); dump('game_numbers.json', GAME)
dump('manifest.json', {'format': 'carsml-laws', 'version': 1, 'country': 'VN', 'checked_on': TODAY, 'scope': 'Xe ô tô con của người chơi; hành vi ở mục 30 của đặc tả mà V05-03 sẽ phát hiện',
  'files': [{'file': 'sources.json', 'about': 'Văn bản đã tải: URL, ngày tải, SHA-256, hiệu lực, quan hệ sửa đổi, các lần tìm văn bản sửa đổi'}] +
           [{'file': n + '.json', 'about': HEAD[n][0], 'rules': len(ROWS[n]), 'da_doi_chieu': counts[n][0], 'chua_doi_chieu': counts[n][1]} for n in ROWS] +
           [{'file': 'game_numbers.json', 'about': 'Số đang dùng trong game so với luật', 'rows': len(GAME['rows'])}],
  'statuses': {'da_doi_chieu': 'Đã đọc đúng điều khoản đó trong toàn văn ở nguồn chính thức; có url và quote', 'chua_doi_chieu': 'Chưa đọc hoặc chưa tìm thấy; lý do ở unverified. Không được dùng để áp mức phạt chính thức trong game'}})
print('file | đã đối chiếu | chưa')
for n, (a, b) in counts.items(): print(f'{n} | {a} | {b}')
print('tổng', sum(a for a, b in counts.values()), sum(b for a, b in counts.values()), '| số trong game', len(GAME['rows']))
