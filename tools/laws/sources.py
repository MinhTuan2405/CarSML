"""Văn bản nguồn của `data/laws/vietnam/`: khóa -> (file dưới .scratch/laws/nguon/, có trích chữ hay không, URL).
Thêm văn bản: thêm một dòng ở đây, chạy fetch.py, rồi thêm mục của văn bản đó trong build_laws.py."""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parents[2]
LAWS = ROOT / 'data/laws/vietnam'
WORK = ROOT / '.scratch/laws'  # ngoài git: file tải về và toàn văn không được vào repo

FILES = {
 'l36a': ('luat36/36-2024-qh15.pdf', True, 'https://datafiles.chinhphu.vn/cpp/files/vbpq/2024/9/36-2024-qh15.pdf'),
 'l36b': ('luat36/36-2024-qh15_tiep.pdf', True, 'https://datafiles.chinhphu.vn/cpp/files/vbpq/2024/9/36-2024-qh15_tiep.pdf'),
 'l118': ('luat118/118-2025-QH15_congbao.pdf', True, 'https://congbaocdn.chinhphu.vn/180507251028987904/2026/1/23/118signed-17691635738211760822134.pdf'),
 'vbhn': ('vbhn55/55-VBHN-VPQH_congbao_193.pdf', True, 'https://congbaocdn.chinhphu.vn/180507251028987904/2026/4/9/469185-1775546423_v1_1775697063_signed.pdf'),
 'vbhn_cp': ('vbhn55/55-vbhn-vpqh.pdf', False, 'https://datafiles.chinhphu.vn/cpp/files/vbpq/2026/3/55-vbhn-vpqh.pdf'),
 'l35': ('luat35/35-2024-qh15.pdf', True, 'https://datafiles.chinhphu.vn/cpp/files/vbpq/2024/9/35-2024-qh15.pdf'),
 'n168a': ('nd168/168-2024-ND-CP_congbao_75-76.pdf', True, 'https://congbaocdn.chinhphu.vn/CongBaoCP/VanBan/2024/12/43733/54010-1-202575-76168-2024-nd-cp.pdf'),
 'n168b': ('nd168/168-2024-ND-CP_congbao_77-78.pdf', True, 'https://congbaocdn.chinhphu.vn/CongBaoCP/VanBan/2024/12/43733/54013-1-202577-78168-2024-nd-cp.pdf'),
 'n238': ('nd238/238-2026-ND-CP_congbao.pdf', True, 'https://congbaocdn.chinhphu.vn/180507251028987904/2026/7/13/469913-1783914973_v1_1783915444_signed.pdf'),
 'n336': ('nd336/336-2025-ND-CP_congbao.pdf', True, 'https://congbaocdn.chinhphu.vn/180507251028987904/2026/1/8/336signed-17678729023141607911083.pdf'),
 't38': ('tt38/38-2024-TT-BGTVT_congbao.pdf', True, 'https://congbaocdn.chinhphu.vn/CongBaoCP/VanBan/2024/11/43378/53130-1-20241355-135638-2024-tt-bgtvt.pdf'),
 't38_cp': ('tt38/38-bgtvt_vanban.pdf', False, 'https://datafiles.chinhphu.vn/cpp/files/vbpq/2024/11/38-bgtvt.pdf'),
 'q41_1': ('qcvn41/51-2024-TT-BGTVT_congbao_1359-1360.pdf', True, 'https://congbaocdn.chinhphu.vn/CongBaoCP/VanBan/2024/11/43387/53148-1-20241359-136051-2024-tt-bgtvt.pdf'),
 'q41_2': ('qcvn41/51-2024-TT-BGTVT_congbao_1361-1362.pdf', True, 'https://congbaocdn.chinhphu.vn/CongBaoCP/VanBan/2024/11/43387/53152-1-20241361-136251-2024-tt-bgtvt.pdf'),
 'q41_3': ('qcvn41/51-2024-TT-BGTVT_congbao_1363-1364.pdf', True, 'https://congbaocdn.chinhphu.vn/CongBaoCP/VanBan/2024/11/43387/53155-1-20241363-136451-2024-tt-bgtvt.pdf'),
 'q41_4': ('qcvn41/51-2024-TT-BGTVT_congbao_1365-1366.pdf', True, 'https://congbaocdn.chinhphu.vn/CongBaoCP/VanBan/2024/11/43387/53158-1-20241365-136651-2024-tt-bgtvt.pdf'),
 'q41_5': ('qcvn41/51-2024-TT-BGTVT_congbao_1367-1368.pdf', True, 'https://congbaocdn.chinhphu.vn/CongBaoCP/VanBan/2024/11/43387/53161-1-20241367-136851-2024-tt-bgtvt.pdf'),
 'q41_tt': ('qcvn41/51-bgtvt.pdf', False, 'https://datafiles.chinhphu.vn/cpp/files/vbpq/2024/11/51-bgtvt.pdf'),
 'q41_mau': ('qcvn41/51-bgtvt-kem.pdf', True, 'https://datafiles.chinhphu.vn/cpp/files/vbpq/2024/11/51-bgtvt-kem.pdf'),
}


def text_file(name):
    return WORK / 'text' / (name[:-4].replace('/', '__') + '.txt')
