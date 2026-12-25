# Đếm các số hiệu biển có trong QCVN 41:2024/BGTVT rồi ghi data/signs/standard_numbers.json, để thư viện biển nói đúng còn thiếu bao nhiêu.
# Dùng (từ gốc repo, sau fetch.py): python3 tools/laws/count_signs.py
# Đếm theo số ba chữ số (P.127 và DP.127 là một số hiệu, P.106a và P.106b cũng vậy): các biến thể có chữ cái thì văn bản có chỗ chỉ ghi
# khoảng "a, b, c" nên đếm bằng máy không chắc. Số chỉ xuất hiện dưới ba lần là lỗi in, in ra để người xem.
import collections, json, re
from sources import FILES, ROOT, text_file

name, _, url = FILES['q41_mau']
text = re.sub(r'\s+', '', text_file(name).read_text(encoding='utf-8'))
seen = collections.Counter()
for prefix, number in re.findall(r'(?<![A-Z.])(DP|IE|P|R|W|I|S)\.(\d{3})(?!\d)', text):
    seen[int(number)] += 1
odd = {n: c for n, c in seen.items() if c < 3}
numbers = sorted(n for n in seen if n not in odd)
print(len(numbers), 'số hiệu; bỏ', odd)
out = {'format': 'carsml-sign-numbers', 'version': 1, 'document': 'QCVN 41:2024/BGTVT', 'url': url,
       'how': 'Đếm bằng tools/laws/count_signs.py: số ba chữ số của mọi mã biển có trong văn bản, không tách biến thể a, b, c', 'numbers': numbers}
(ROOT / 'data/signs/standard_numbers.json').write_text(json.dumps(out, ensure_ascii=False) + '\n', encoding='utf-8')
