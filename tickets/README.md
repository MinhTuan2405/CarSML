# Tickets CarSML

**Board:** https://staging.inkcube.app/projects/prj_1948ca4e20a3/items/it-d2217f5a93bd

Thư mục này nói mỗi việc là gì và thế nào là xong. Board nói việc đó đang ở đâu. Trạng thái chỉ ghi trên board, không ghi ở đây,
để hai nơi không lệch nhau.

| Bản | Nội dung | Số ticket |
|---|---|---|
| [v0.0](v0.0.md) | Chuẩn bị | 3 |
| [v0.1](v0.1.md) | Lái được | 16 |
| [v0.2](v0.2.md) | Xe thật | 12 |
| [v0.3](v0.3.md) | Tuyến đầu | 7 |
| [v0.4](v0.4.md) | Giao thông | 11 |
| [v0.5](v0.5.md) | Luật | 8 |
| [v0.6](v0.6.md) | Học lái | 5 |
| [v0.7](v0.7.md) | Mở rộng | 7 |
| [v0.8](v0.8.md) | Tối ưu | 3 |
| [v0.9](v0.9.md) | Hoàn thiện | 4 |
| [v1.0](v1.0.md) | Phát hành | 3 |
| [v1.1](v1.1.md) | Bản đồ thật (sau v1.0) | 11 |

Yêu cầu chung của game nằm ở [master-prompt/MASTER_PROMPT.md](master-prompt/MASTER_PROMPT.md).

## Cách dùng

- Mã ticket, ví dụ `V01-03`, là phần nối giữa file, thẻ trên board, tên nhánh và commit. Không đổi mã đã cấp.
- Bắt đầu làm: chuyển thẻ sang In progress. Bị chặn: Blocked, ghi rõ đang chờ gì.
- Chỉ chuyển sang Done khi đã kiểm tra đúng dòng **Xong khi**, và ghi bằng chứng (commit, ảnh, số đo) vào ghi chú thay đổi của thẻ.
- Việc mới hoặc lỗi mới: thêm vào file của bản tương ứng với mã kế tiếp, rồi thêm thẻ.
- v0.1 chia chi tiết. Các bản sau còn ở mức lớn; chia nhỏ khi làm tới.
