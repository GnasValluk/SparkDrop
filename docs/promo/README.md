# SparkDrop promo material

Bộ ảnh và animatic dựng sẵn cho video quảng cáo 16:9. Không cần chạy app thật:
các màn hình được render từ widget test, sau đó bố cục lại theo brand.

```
docs/promo/
  index.html                  animatic 6 cảnh (mở bằng trình duyệt)
  frames/                     6 key frame 1920x1080
  thumbnail-1280x720.png      ảnh bìa cho YouTube/landing page
  cutouts/                    laptop/điện thoại nền trong suốt
  SparkDrop-promo-1080p.mp4   animatic 28s, chưa có nhạc/VO
  parts.html                  nguồn render cutout
  storyboard.md               kịch bản, copy, nhịp, hậu kỳ
  demo/                       gói video demo sử dụng 12 bước (xem demo/README.md)
scripts/render-promo.ps1      render lại toàn bộ
```

Muốn **video demo cách dùng app** thay vì video quảng cáo, dùng
`docs/promo/demo/`: 12 bước, 79 giây, đi hết các màn hình và chức năng chính.
Gói này dựng hoàn toàn từ ảnh giao diện thật, không cần chạy app.

## Xem nhanh

Mở `docs/promo/index.html` trong trình duyệt. Animatic tự chạy; **Space** để
dừng/tiếp tục, **← →** đổi cảnh. Thêm `?scene=3` để bắt đầu từ cảnh 3.

Xem tĩnh một cảnh (dùng cho chụp màn hình hoặc so sánh bố cục):

```
index.html?capture=1&scene=3
```

## Dùng material

- **Dựng video:** import `frames/*.png` theo thứ tự, hoặc dùng thẳng MP4 rồi
  thêm nhạc/VO. Nhịp và copy nằm trong `storyboard.md`.
- **Chỉnh bố cục:** đặt `cutouts/desktop-*.png` hoặc `cutouts/phone-*.png` lên
  nền `#0B0B0C`. Cutout đã có sẵn viền máy và bóng đổ, không cần mask lại.
- **Ảnh tĩnh:** dùng frame 1920×1080; chữ đã nằm trong safe area.
- **Landing page:** copy từ `storyboard.md`; nhớ ghi chú ảnh minh hoạ và số liệu
  phụ thuộc thiết bị.

## Render lại

```powershell
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -SkipVideo

# Video demo sử dụng (docs/promo/demo/)
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -Pack demo
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -Pack demo -SkipVideo
```

Cần Microsoft Edge. MP4 cần ffmpeg trên PATH. ImageMagick để hạ 4K → 1080p.
Script không sửa `docs/screenshots/`; nếu giao diện thay đổi, chạy lại
`app/tool/screenshots/capture_screenshots_test.dart` trước rồi mới render.

## Quy ước

- Chỉ dùng ảnh trong `docs/screenshots/` làm nguồn; không tự vẽ lại UI.
- Không thêm gradient/glow; nền phẳng, viền 1 px, một điểm nhấn cam `#FF6A1A`.
- Dùng Inter cho chữ và JetBrains Mono cho URL/mã. Không thêm font khác.
- Không dùng các frame để cam kết tốc độ tuyệt đối. Số đo tham khảo:
  `docs/benchmarks.md`.
