# SparkDrop — gói material video demo 30 giây

Bộ material dựng sẵn để làm video quảng cáo **không cần chạy app trên máy thật**.
Toàn bộ khung hình lấy từ giao diện thật (render bằng widget test), ghép với
typography và mockup thiết bị theo brand. Có thể dùng trực tiếp làm ảnh
screenshot quảng cáo, hoặc đưa vào timeline dựng video.

## 1. Tệp bàn giao

| Tệp / thư mục | Nội dung |
|---|---|
| `index.html` | Animatic 16:9 tự chạy 6 cảnh, có progress bar và điều khiển bàn phím. Mở trực tiếp bằng trình duyệt. |
| `frames/01-hook.png` … `06-endcard.png` | 6 key frame **1920×1080** đã render sẵn, không có UI trình phát. |
| `thumbnail-1280x720.png` | Ảnh bìa/thumbnail 16:9 cho YouTube, Facebook, landing page. |
| `cutouts/*.png` | Ảnh sản phẩm nền trong suốt: laptop + điện thoại, dùng để bố cục lại trong Premiere/CapCut/After Effects. |
| `SparkDrop-promo-1080p.mp4` | Animatic 28 giây, 1080p30, fade + zoom nhẹ, **chưa có nhạc/VO**. |
| `parts.html` | Nguồn render các cutout. |
| `scripts/render-promo.ps1` | Render lại toàn bộ frame, cutout và MP4. |

## 2. Ý tưởng

**Một câu:** File nặng cứ gửi thẳng — không cloud, không dây, không tài khoản.

**Tagline:** Nhanh · Riêng tư · Cục bộ.

**Tông:** nền tối `#0B0B0C`, chữ trắng `#F4F4F1`, một điểm nhấn cam `#FF6A1A`.
Không gradient, không glow, viền 1 px — đúng tinh thần UI v2.

**Nhịp:** hook bằng con số → cho thấy app tự tìm thiết bị → ghép đôi → truyền
→ chốt lợi ích riêng tư → end card. Tổng 28–31 giây, phù hợp pre-roll và video
giới thiệu sản phẩm.

## 3. Storyboard

| # | Thời lượng | Frame | Copy trên màn hình | Hình ảnh | Chuyển cảnh |
|---|---|---|---|---|---|
| 1 | 0:00–0:05 | `01-hook.png` | **2,8 GB. Không dây.** — Gửi nguyên thư mục qua Wi-Fi nhà bạn — không cloud, không cần USB, không tài khoản. | Laptop + điện thoại, cả hai đang chạy màn hình Truyền; số liệu 86,4 MB/s · 480 tệp · TLS 1.3 | Fade + zoom nhẹ |
| 2 | 0:05–0:10 | `02-discovery.png` | **Mở app. Thấy nhau ngay.** — Tự dò thiết bị trong LAN, không nhập IP. | App bản sáng trên laptop, điện thoại bên cạnh; checklist 3 dòng | Fade |
| 3 | 0:10–0:15 | `03-pairing.png` | **Quét QR. Xong.** — Ghép đôi QR hoặc mã 6 số, khoá tin cậy lưu lại. | Điện thoại với hộp thoại ghép đôi, QR + mã `418203` | Fade |
| 4 | 0:15–0:21 | `04-transfer.png` | **Kéo thả. Theo dõi từng tệp.** — Tạm dừng, gửi tiếp, đổi tuyến. | Màn hình Truyền: 44%, 1,2/2,8 GB, 214/480 tệp, còn 18 giây, badge USB | Fade |
| 5 | 0:21–0:26 | `05-privacy.png` | **Không cloud. Không tài khoản.** — Dữ liệu đi thẳng máy ↔ máy. | Sơ đồ LAN: Windows ↔ Android có khoá TLS 1.3, cloud bị gạch chéo; 3 thẻ lợi ích | Fade |
| 6 | 0:26–0:31 | `06-endcard.png` | **SparkDrop** — Nhanh · Riêng tư · Cục bộ. `github.com/GnasValluk/SparkDrop` | Logo trắng, wordmark, nền tảng Windows/Android, Apache-2.0 | Fade to black |

Animatic MP4 dùng chuyển mờ qua đen (dip-to-black) 0,6 giây nên tổng còn
**28 giây**. Nếu dựng tay, giữ đúng thời lượng từng cảnh ở bảng trên để khớp
nhịp nhạc; nên dùng cắt thẳng hoặc dip-to-black thay vì crossfade trực tiếp,
vì hai bố cục chữ khác nhau sẽ chồng mờ trong lúc chuyển.

## 4. Lời thoại gợi ý (VO tiếng Việt)

> 0:00 — Hai phẩy tám giga. Không dây.
> 0:05 — Mở SparkDrop, mọi thiết bị trong nhà tự xuất hiện.
> 0:10 — Quét một mã QR là xong. Kết nối được mã hoá hai chiều.
> 0:15 — Kéo thả cả thư mục. Tốc độ theo băng thông mạng LAN, gửi tiếp được nếu ngắt.
> 0:21 — Không server, không tài khoản. File không rời khỏi nhà bạn.
> 0:26 — SparkDrop. Nhanh, riêng tư, cục bộ.

Bản tiếng Anh ngắn (phụ đề):

> 2.8 GB. No cables. — SparkDrop finds every device on your LAN. — Scan the QR,
> pair once, stay trusted. — Drag a folder and watch every file. — No cloud, no
> account, no server in the middle. — SparkDrop. Fast, private, local.

## 5. Nhạc và thiết kế âm thanh

- Nhạc: 100–110 BPM, synth/percussion gọn, không lời. Vào nhạc ngay 0:00.
- Điểm nhấn (hit/whoosh): 0:00, 0:10 (QR hiện), 0:15 (bắt đầu truyền), 0:26 (logo).
- SFX gợi ý: tiếng "tick" nhẹ khi chip/checklist xuất hiện, whoosh 200–300 ms ở
  mỗi lần chuyển cảnh, riser 1 giây trước end card.
- Mix: nhạc −18 LUFS, VO −14 LUFS, true peak ≤ −1 dBTP. Animatic hiện không có
  audio track nên không cần lột tiếng.

## 6. Dựng và xuất bản

| Thông số | Giá trị |
|---|---|
| Khung hình | 1920×1080, 16:9, 30 fps |
| Chuẩn màu | Rec.709 / sRGB |
| Codec | H.264 High, CRF 18–20, `yuv420p`, `+faststart` |
| Audio | AAC 320 kbps, 48 kHz (khi thêm nhạc/VO) |
| Độ dài | 28–31 giây |
| Safe area | Giữ chữ trong 5% mép; logo góc dưới đã nằm trong vùng an toàn |
| Phụ đề | Đặt dưới lede, dùng Inter Medium 28–32 px, nền tối 60% nếu cần |

Gợi ý dựng nhanh trong CapCut/Premiere:

1. Import 6 frame theo thứ tự, đặt duration 5/5/5/6/5/5 giây.
2. Thêm chuyển cảnh: cắt thẳng, hoặc dip-to-black 0,4–0,6 giây. Tránh
   crossfade trực tiếp giữa hai cảnh có bố cục chữ khác nhau.
3. Phóng nhẹ 100% → 103% cho mỗi cảnh (hoặc dùng MP4 có sẵn).
4. Đặt nhạc, đánh dấu hit tại các mốc ở mục 5.
5. Thêm end card 2 giây cuối nếu cần logo lâu hơn.

## 7. Ảnh tĩnh và biến thể

- **Ảnh quảng cáo:** dùng nguyên `frames/*.png`; không cần chạy app.
- **Thumbnail:** `thumbnail-1280x720.png` đã đủ tỉ lệ 16:9; nếu cần bản 4K, render
  lại `thumbnail.html` ở device scale factor 2 rồi giữ nguyên kích thước.
- **Story/Reels 9:16:** crop lại theo chiều dọc sẽ mất chữ. Nên bố cục lại bằng
  `cutouts/` + copy rút gọn; giữ một thông điệp mỗi khung.
- **Thumbnail YouTube:** dùng `01-hook.png`, crop 16:9 quanh “2,8 GB. Không dây.”;
  hoặc đặt logo + “Gửi 2,8 GB qua Wi-Fi” trên nền `#0B0B0C`.

## 8. Kiểm chứng nội dung

Các con số trên frame là **dữ liệu demo** lấy từ fixture của widget test
(`app/tool/screenshots/capture_screenshots_test.dart`) và ảnh chụp tương ứng
trong `docs/screenshots/`:

| Nội dung | Nguồn |
|---|---|
| 86,4 MB/s, 44%, 1,2/2,8 GB, 214/480 tệp, còn 18 giây | `desktop-transfers.png` |
| 480 tệp / phiên, gửi tiếp sau ngắt | Fixture chuyển file + tính năng resume |
| QR + mã 6 số, TLS 1.3 mutual, fingerprint pinning | `desktop-pair.png`, `docs/protocol.md` |
| Tự chọn tuyến Wi-Fi / USB / Ethernet | `docs/protocol.md`, `desktop-devices.png` |
| Windows + Android | Trạng thái nền tảng trong `AGENTS.md` |

Không dùng các frame này để tuyên bố tốc độ phổ quát. Nếu đưa vào landing page,
ghi rõ “ảnh minh hoạ giao diện; tốc độ phụ thuộc thiết bị và mạng LAN”. Số đo
tham khảo nằm trong `docs/benchmarks.md`.

## 9. Render lại

```powershell
# Toàn bộ frame + cutout + MP4
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1

# Chỉ frame và cutout
powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -SkipVideo
```

Yêu cầu: Microsoft Edge (chụp headless), ffmpeg (MP4), ImageMagick (hạ 4K →
1080p; không có vẫn chạy nhưng frame sẽ giữ 3840×2160). Script ghi đè
`frames/`, `cutouts/` và MP4; không sửa `docs/screenshots/`.

Muốn xem từng cảnh ở chế độ tĩnh: mở
`index.html?capture=1&scene=3` (số cảnh 1–6). Animatic đầy đủ: mở
`index.html` và bấm Space.
