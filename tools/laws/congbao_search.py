# Tìm văn bản trên Công báo (API mà trang congbao.chinhphu.vn/tim-kiem-van-ban.htm gọi).
# Usage: python3 tools/laws/congbao_search.py <file ra .json> <từ khóa> [cơ quan] [loại văn bản] [từ ngày yyyy-mm-dd] [đến ngày]
import sys, json, urllib.request
out, q = sys.argv[1], sys.argv[2]
f = {}
if len(sys.argv) > 3 and sys.argv[3]: f['ten_co_quan_ban_hanh'] = [sys.argv[3]]
if len(sys.argv) > 4 and sys.argv[4]: f['ten_loai_van_ban'] = [sys.argv[4]]
if len(sys.argv) > 5 and sys.argv[5]: f['ngay_ban_hanh_tu'] = sys.argv[5]
if len(sys.argv) > 6 and sys.argv[6]: f['ngay_ban_hanh_den'] = sys.argv[6]
res = []; page = 1
while True:
    body = json.dumps({'filters': f, 'page': page, 'page_size': 50, 'query': q}).encode()
    r = urllib.request.Request('https://api-searchcongbao.chinhphu.vn/search/van-ban/nhom/vbqpp', data=body,
        headers={'Content-Type': 'application/json', 'User-Agent': 'Mozilla/5.0', 'Origin': 'https://congbao.chinhphu.vn', 'Referer': 'https://congbao.chinhphu.vn/'})
    d = json.load(urllib.request.urlopen(r, timeout=90))
    if page == 1: print({k: (v if not isinstance(v, (list, dict)) else type(v).__name__) for k, v in d.items()}, file=sys.stderr)
    items = d.get('data') or d.get('results') or d.get('items') or []
    if isinstance(items, dict): items = items.get('items') or items.get('data') or []
    res += items
    if len(items) < 50 or page >= 10: break
    page += 1
json.dump({'request': {'filters': f, 'query': q}, 'items': res}, open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(len(res), 'kết quả', file=sys.stderr)
for it in res[:80]:
    print(' | '.join(str(it.get(k, ''))[:150] for k in ('so_ky_hieu', 'ngay_ban_hanh', 'ngay_hieu_luc', 'ten_co_quan_ban_hanh', 'trich_yeu') if k in it) or json.dumps(it, ensure_ascii=False)[:400])
