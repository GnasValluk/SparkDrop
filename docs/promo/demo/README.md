# SparkDrop — video demo sử dụng (12 bước)

Gói material cho **video demo cách dùng app**, không phải video quảng cáo.
Toàn bộ khung hình dựng từ ảnh giao diện thật trong `docs/screenshots/` —
**không cần chạy app**, không quay màn hình, không có server hay web quảng cáo.

- Độ dài: **79 giây**, 1920×1080, 30 fps, H.264 `yuv420p` + `faststart`.
- Nội dung: 12 bước đi hết các màn hình và chức năng chính của bản 0.2.0.
- Chưa có nhạc/VO — thêm ở bước dựng cuối nếu cần.

## Tệp bàn giao

| Tệp / thư mục | Nội dung |
|---|---|
| `SparkDrop-demo-1080p.mp4` | Video demo hoàn chỉnh, 79 giây, không tiếng. |
| `frames/01-onboarding.png` … `12-endcard.png` | 12 key frame 1920×1080, không có UI trình phát. Dùng làm ảnh tĩnh hoặc đưa vào timeline. |
| `index.html` | Animatic xem trước, tự chạy 12 bước; nguồn render frame. Không phải web quảng cáo. |
| `scripts/render-promo.ps1` | Script render lại frame + MP4 (`-Pack demo`). |

## Nội dung 12 bước

| # | Thời lượng | Cảnh | Chức năng thể hiện |
|---|---|---|---|
| 1 | 6,0 s | `01-onboarding` | Thiết lập lần đầu: ngôn ngữ, giao diện, thư mục nhận, lối tắt Desktop |
| 2 | 6,5 s | `02-discovery` | Tự dò thiết bị LAN, danh sách online/offline, chọn tệp/thư mục/text/paste |
| 3 | 7,0 s | `03-pairing` | Ghép đôi QR + mã 6 số, chọn đường chia sẻ, ghim fingerprint |
| 4 | 8,0 s | `04-send` | Gửi nhiều thiết bị, thêm mục, nén, xác minh, giữ thời gian sửa đổi |
| 5 | 7,5 s | `05-receive` | Lời mời nhận file, nơi lưu, xử lý trùng tên, nhận/từ chối |
| 6 | 8,0 s | `06-transfers` | Tiến trình từng tệp, tốc độ/ETA, tuyến đang dùng, tạm dừng/huỷ |
| 7 | 8,0 s | `07-routes` | Trung tâm kết nối: Wi-Fi/Ethernet/USB/hotspot/Wi-Fi Direct, đề xuất, đổi/ghim tuyến |
| 8 | 7,0 s | `08-history` | Lịch sử gửi/nhận/đang dở, lọc, tiếp tục phiên bị ngắt |
| 9 | 6,5 s | `09-devices` | Thiết bị online/đã biết, fingerprint, tuyến tốt nhất, quên thiết bị |
| 10 | 6,0 s | `10-diagnostics` | Đồng hồ tốc độ, thống kê phiên, đo đường truyền tới từng máy |
| 11 | 7,0 s | `11-settings` | Tên máy, ngôn ngữ, theme, chuyển động, thông báo |
| 12 | 5,0 s | `12-endcard` | End card thương hiệu + repo |

Tổng 79 giây sau khi trừ 11 lần chuyển cảnh dip-to-black 0,32 giây.

## Xem trước

Mở `docs/promo/demo/index.html` bằng trình duyệt. Animatic tự chạy:

- **Space**: dừng / tiếp tục.
- **← →**: chuyển bước.
- `index.html?scene=6` để bắt đầu từ bước 6.
- `index.html?capture=1&scene=6` để xem đúng khung hình dùng khi render.

## Render lại

```powershell
# Frame + MP4
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -Pack demo

# Chỉ frame
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -Pack demo -SkipVideo

# Chỉ MP4 từ frame có sẵn
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -Pack demo -SkipFrames
```

Cần Microsoft Edge để chụp headless và ffmpeg để xuất MP4. ImageMagick là tuỳ
chọn: thiếu thì frame giữ 3840×2160 thay vì hạ về 1920×1080.

Nếu giao diện thay đổi, chụp lại ảnh gốc trước rồi mới render:

```powershell
cd app
flutter test tool/screenshots/capture_screenshots_test.dart
cd ..
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -Pack demo
```

## Quy ước nội dung

- Chỉ dùng ảnh trong `docs/screenshots/`; không tự vẽ lại UI.
- Số liệu trên ảnh là **dữ liệu demo** từ fixture widget test: 86,4 MB/s,
  1,2/2,8 GB, 214/480 tệp, 418203, 84 mục · 1,2 GB.
- Không dùng các con số này để cam kết tốc độ. Tốc độ thật phụ thuộc thiết bị,
  tuyến mạng và băng thông LAN; số đo tham khảo ở `docs/benchmarks.md`.
- Không thêm gradient/glow. Nền `#0B0B0C`, chữ `#F4F4F1`, nhấn cam `#FF6A1A`.
- Chữ dùng Inter, số/URL/mã dùng JetBrains Mono. Không thêm font khác.

## Ghi chú hậu kỳ

- Ảnh bìa: dùng `frames/01-onboarding.png` hoặc crop 16:9 quanh tiêu đề
  “Cài đặt trong một lần.”; giữ logo và số bước trong vùng an toàn.
- Video im lặng; nếu thêm VO, đọc theo đúng thứ tự 12 bước ở trên, mỗi bước
  1–2 câu. Nhạc nền gợi ý 100–110 BPM, không lời.
- Có thể cắt ngắn còn 45–60 giây bằng cách bỏ bước 10–11 hoặc gộp 8–9; giữ
  nguyên thứ tự còn lại.
- Muốn bản dọc 9:16: dựng lại bố cục từ `frames/` + ảnh `mobile-*.png`, không
  crop ngang frame 16:9 vì sẽ mất chữ.
