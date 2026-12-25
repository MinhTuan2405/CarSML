# Tải các văn bản nguồn của data/laws/vietnam/ và trích chữ, vào .scratch/laws/ (ngoài git).
# Dùng (từ gốc repo): uv run --with pymupdf python tools/laws/fetch.py
# File đã tải thì không tải lại. SHA-256 được so với data/laws/vietnam/sources.json: khớp thì giữ giờ tải đã ghi ở đó, lệch thì
# thoát 1 sau khi tải hết, vì cơ quan ban hành đã thay file và phải đọc lại trước khi dựng bảng.
import hashlib, json, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
import pymupdf
from sources import FILES, LAWS, WORK, text_file

AGENT = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36'


def download(url, to):
    request = urllib.request.Request(url, headers={'User-Agent': AGENT})
    data = urllib.request.urlopen(request, timeout=300).read()
    if not data.startswith(b'%PDF'):
        raise ValueError(f'{url}: không phải PDF')
    to.parent.mkdir(parents=True, exist_ok=True)
    part = to.with_suffix('.part')
    part.write_bytes(data)
    part.replace(to)


def extract(pdf, to):
    to.parent.mkdir(parents=True, exist_ok=True)
    pages = [f'\n=== trang {i + 1}\n{page.get_text()}' for i, page in enumerate(pymupdf.open(pdf))]
    to.write_text(''.join(pages), encoding='utf-8')


known = {f['url']: f for d in json.loads((LAWS / 'sources.json').read_text(encoding='utf-8'))['documents'] for f in d['files']}
missing = [(url, WORK / 'nguon' / name) for name, _, url in FILES.values() if not (WORK / 'nguon' / name).exists()]
with ThreadPoolExecutor(4) as pool:
    list(pool.map(lambda job: download(*job), missing))
fetched, changed = {}, []
for name, has_text, url in FILES.values():
    pdf = WORK / 'nguon' / name
    data = pdf.read_bytes()
    entry = {'downloaded_at': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(pdf.stat().st_mtime)), 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
    old = known.get(url)
    state = 'mới'
    if old:
        state = 'khớp' if old['sha256'] == entry['sha256'] else 'LỆCH SHA-256'
        if state == 'khớp':
            entry['downloaded_at'] = old['downloaded_at']
        else:
            changed.append(name)
    fetched[url] = entry
    if has_text and not text_file(name).exists():
        extract(pdf, text_file(name))
    print(f'{state:14} {len(data):>10} {name}', flush=True)
(WORK / 'fetched.json').write_text(json.dumps(fetched, indent=1), encoding='utf-8')
if changed:
    sys.exit('Nguồn đã đổi, đọc lại trước khi dựng bảng: ' + ', '.join(changed))
