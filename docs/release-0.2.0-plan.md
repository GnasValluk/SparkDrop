# SparkDrop 0.2.0 — Kế hoạch "Đa kết nối, tự chọn đường & UI liền mạch"

> Trạng thái: **đã phát hành 0.2.0 (2026-12-04); KPI phần cứng thật vẫn chờ
> kiểm chứng thêm**.
> Ngày lập: 2026-12-04 (bản 3, chốt phạm vi 6 loại kết nối + tự chọn/đề xuất + vá
> khoảng lặng UI).
> Căn cứ: phản hồi người dùng — chỉ thêm **Wi-Fi LAN, Ethernet, USB tethering,
> hotspot, Wi-Fi Direct (Android↔Android), IP thủ công/QR**; có **cơ chế tự động**
> và **đề xuất đường tốt nhất / nhanh nhất / ổn định nhất**; sửa **khoảng lặng UI**
> để người dùng không tưởng tín hiệu có vấn đề. Mạng 2.4 GHz thực tế 8–10 MB/s;
> LocalSend cùng mạng 1,5–2 MB/s.
> Liên quan: [`benchmarks.md`](benchmarks.md), [`protocol.md`](protocol.md),
> [`architecture.md`](architecture.md), [`android.md`](android.md),
> [`windows.md`](windows.md), [`ui-ux-plan.md`](ui-ux-plan.md).

> **Tiến độ (2026-12-04):** M1–M11 đã triển khai trong working tree.
> - M1: `speed.rs` (`SpeedMeter` cửa sổ 1,5 s/giữ 2 s), ETA thật, tiến trình lũy
>   kế, `stalled`/`last_progress_at`/`started_at` trong FFI JSON.
> - M2: card không còn "—" giả; có "Đang kết nối", "Đang chờ dữ liệu", "Kết nối
>   có vẻ chậm"; thanh tiến trình có hiệu ứng chờ; poll 500 ms; l10n vi/en.
> - M3: `link.rs` (`LinkKind`, `LocalLink`, `RouteCandidate`, `RouteSet`,
>   `RouteStats`/scoring, `connect_via` bind); `DiscoverySource::UNICAST` +
>   `observe_unicast`/`announce_to`; `SendOptions.local_ip`/`routes` và failover
>   control connection; `status.links[]` trong JSON; test bind `127.0.0.2` và
>   failover sang route kế tiếp.
> - M4: `PeerView.addresses[]` (host/port/kind/interface/rtt/mbps/source, dedup
>   theo `host:port`, đường tốt nhất đứng đầu); `resolve_target` trả
>   `ResolvedTarget` gồm route set; send/probe dùng toàn bộ route set; SQLite
>   schema v3 thêm `trusted_devices.addresses` (JSON) và fallback địa chỉ đã lưu
>   khi peer offline; Dart parse `addresses` + `status.links`.
> - M5: `RouteBook` + happy eyeballs, cooldown 30 s, probe tính điểm 1 MiB
>   (2,5 s/route, ngân sách 4 s, tối đa 3 route, không probe khi đang truyền),
>   `route_trace` gán lỗi đúng đường đã chạy.
> - M6: nhãn **Đề xuất / Nhanh nhất / Ổn định nhất** kèm lý do và số đo; ghim
>   đường theo peer; công tắc tự chọn trong Settings; **Trung tâm kết nối**,
>   route picker và nút đo lại.
> - M7: QR hiển thị kèm link kind, IP thủ công IPv4/IPv6, link info trong model
>   và màn hình chẩn đoán.
> - M8: nhận diện USB/Ethernet/hotspot qua `NetworkBridge` (Android) và
>   `flutter_window.cpp` (Windows), deep link tới bảng cài đặt hệ thống.
> - M9: `WifiDirectBridge` tạo/tham gia/đóng nhóm Android↔Android; quyền
>   `NEARBY_WIFI_DEVICES` và location ≤ Android 12.
> - M10: profile truyền `auto/weak_wifi/fast_lan/custom`, adaptive stream có
>   backoff 30 s và tối đa 3 lần thử.
> - M11: docs (`protocol`, `architecture`, `android`, `windows`, `benchmarks`),
>   CHANGELOG, README, version 0.2.0; protocol vẫn **v5**.
> - Đã chạy: `cargo fmt --all -- --check`, `cargo clippy --workspace
>   --all-targets -- -D warnings`, `cargo test --workspace -- --test-threads=1`,
>   `dart format lib test`, `flutter analyze`, `flutter test`,
>   `flutter build windows --debug`, `flutter build apk --debug`; soak 20 s
>   (release, loopback, 4 luồng) digest khớp, RSS +6,5 MiB.
> - KPI phần cứng (2 Android khác hãng, router 5 GHz, USB/hotspot/Wi-Fi Direct
>   thật) vẫn **chờ kiểm chứng**; xem `docs/benchmarks.md`.
> - Đã phát hành: build Windows + APK release, commit, tag `v0.2.0`, push và tạo
>   GitHub Release kèm `SHA256SUMS.txt`.

## 0. Tóm tắt điều hành

0.2.0 là bản **"Đa kết nối, tự chọn đường & UI liền mạch"**. Phạm vi đã chốt:

- **Đúng 6 loại kết nối**, tất cả GA: Wi-Fi LAN, Ethernet, USB tethering, hotspot,
  Wi-Fi Direct (Android↔Android), IP thủ công/QR.
- **Không** làm Bluetooth PAN, Wi-Fi Aware (NAN), NFC, Windows Wi-Fi Direct,
  relay/NAT traversal trong bản này.
- **Tự động chọn đường** theo điểm số đo được (tốc độ, độ ổn định, độ trễ).
- **Đề xuất cho người dùng** đường *tốt nhất*, *nhanh nhất*, *ổn định nhất* kèm
  lý do ngắn gọn; người dùng vẫn có thể chọn tay.
- **Vá khoảng lặng UI**: không còn "—" giả, không thanh tiến trình đứng im gây
  hiểu nhầm mất tín hiệu.
- Kèm sửa ETA và tiến trình gửi nhiều file.

**Nguyên tắc kiến trúc:** cả 6 loại đều cho ra **một đường IP** (Wi-Fi, Ethernet,
USB RNDIS, hotspot, Wi-Fi Direct group đều cấp địa chỉ IP). Vì vậy tầng TCP +
TLS 1.3 mutual + fingerprint pinning **không đổi**. 0.2.0 chỉ thêm:

1. Liệt kê và phân loại **local link** (interface, IP, loại, link rate).
2. Gom **nhiều địa chỉ cho một peer** thay vì một địa chỉ.
3. **Chấm điểm – chọn đường – failover**.
4. **Bind IP local** trước khi connect để đi đúng interface.
5. Platform hook để tạo/join Wi-Fi Direct, phát hiện USB/hotspot, mở settings.
6. UI **Trung tâm kết nối** + nhãn đề xuất.

**Không đổi protocol:** wire vẫn là **v5**. Announcement giữ nguyên format; loại
link được suy ra từ interface/địa chỉ nguồn ở máy nhận. QR hiện có
`host/port/fp/token`; thêm field `kind` tùy chọn và parser cũ đã bỏ qua field lạ
(`pairing.rs`, test `ticket_accepts_ip_alias_and_ignores_unknown_fields`).

### Kỳ vọng đúng mức

| Câu hỏi | 0.2.0 trả lời thế nào |
|---|---|
| Có thêm nhiều kiểu kết nối? | Có 6 loại, xem ma trận §3. |
| Không có router thì sao? | Android↔Android: Wi-Fi Direct/hotspot. Windows↔Android: USB tethering/hotspot. Windows↔Windows: cáp Ethernet + IP link-local/thủ công. |
| App có tự chọn đường không? | Có, mặc định bật; chọn theo điểm đo tốc độ/ổn định/độ trễ, có giải thích và cho phép ghi đè. |
| Có biết đường nào nhanh/ổn định nhất? | Có nhãn *Nhanh nhất*, *Ổn định nhất*, *Đề xuất* kèm số đo. |
| 2.4 GHz có nhanh hơn nhiều? | Không. 8–10 MB/s đã sát trần; 0.2.0 nhắm ổn định, minh bạch, tránh chọn nhầm đường chậm. |
| Có phải nâng cấp cả hai phía? | Không bắt buộc. Peer cũ vẫn truyền qua Wi-Fi LAN/IP thủ công như trước. |
| iOS/macOS? | Vẫn tạm hoãn theo `AGENTS.md`. |

---

## 1. Căn cứ và hiện trạng

### 1.1. Phản hồi người dùng

| Trường | Giá trị |
|---|---|
| Phạm vi | 6 loại kết nối nêu trên; không thêm loại khác |
| Yêu cầu thêm | Tự động chọn đường tốt nhất; đề xuất nhanh nhất/ổn định nhất |
| Yêu cầu UI | Không để khoảng lặng khiến người dùng tưởng mất tín hiệu |
| Băng tần hiện tại | 2.4 GHz |
| SparkDrop | 8–10 MB/s (64–80 Mbps) |
| LocalSend cùng mạng | 1,5–2 MB/s |

### 1.2. Số liệu nội bộ

| Phép đo | Kết quả |
|---|---|
| 1 GiB một file, loopback, release | 254,6 MB/s (4,22 s) |
| Soak 20 s × 240 vòng × 16 MiB | 201,0 MB/s, RSS đỉnh 15,3 MiB |
| LAN thật | **chưa đo**; 0.2.0 bắt buộc đo theo từng loại kết nối |

Ở 8–10 MB/s, lõi gần như rảnh. Vấn đề chính là **chọn đường**, **đo đúng**,
**hiển thị đúng**, không phải tối ưu CPU.

### 1.3. Khoảng trống trong mã

| Hạng mục | Hiện tại | Vấn đề | Đích 0.2.0 |
|---|---|---|---|
| Địa chỉ peer | `DiscoveredPeer.addresses: Vec<IpAddr>` đã gom nhiều địa chỉ, nhưng `PeerView` chỉ có **một** `address` (`node/lib.rs:80–86`, `:1466`) | Không biết peer có thể tới qua Wi-Fi, USB, P2P cùng lúc | `PeerView.addresses[]` kèm loại link, điểm số, RTT |
| Chọn địa chỉ | `DiscoveredPeer::addr()` chọn theo rank IPv4/IPv6 (`discovery.rs:264–288`) | Không xét loại link, không đo, không failover | Chấm điểm + chọn + failover (§4.5) |
| Bind interface | `TcpStream::connect(addr)` để OS chọn route | Máy nhiều interface có thể đi sai đường | `connect_via(local_ip, peer)` bằng `socket2` |
| IP cho QR | `reachable_host()` lấy IPv4 đầu tiên (`node/lib.rs:1925`) | QR có thể chứa IP Wi-Fi khi muốn chia sẻ qua USB/P2P | Chọn interface khi tạo QR |
| Discovery | Multicast bind **mọi IPv4 interface** (`discovery.rs:391–429`), mDNS đăng ký mọi địa chỉ (`:684`) | Chưa có unicast/QR fallback cho mạng không multicast | Thêm `UNICAST`, manual/QR first-class |
| Wi-Fi Direct | Không có | Không nối được Android↔Android khi không có router | `WifiP2pManager` + provider |
| USB/hotspot/Ethernet | Chỉ là interface OS; không phân loại/không hướng dẫn | Người dùng không biết đã nối đúng chưa | Phát hiện + Trung tâm kết nối + QR đúng IP |
| Tự chọn đường | Không có | Người dùng phải tự đoán | Chấm điểm + probe + happy-eyeballs |
| Đề xuất | Không có | Không biết đường nào tốt nhất | Nhãn + lý do + số đo |
| Lưu địa chỉ | `trusted_devices` không có cột địa chỉ | Offline peer mất đường nối | Migration thêm `addresses` JSON |
| Tốc độ | `speed_of` 500 ms tức thời (`node/lib.rs:1778`); ETA chia cứng 4 MB/s (`:1789`) | Nhấp nháy, ETA sai | `SpeedMeter`, ETA thật |
| Tiến trình | `progress.store(0)` mỗi path (`node/lib.rs:846`) + `committed` | Nhảy lùi/đếm trùng ở ranh giới | Một bộ đếm lũy kế |
| UI poll | 600 ms (`node_state.dart:56`), không làm mượt | "—" 1–2 s | 500 ms + giữ kim + trạng thái chờ |
| Link info | Chỉ danh sách IP | Không biết 2.4/5 GHz, link Mbps | `links[]` trong status |

---

## 2. Mục tiêu và KPI

### 2.1. KPI kết nối

| Chỉ số | Mục tiêu |
|---|---|
| Mỗi loại trong 6 loại | Ghép + gửi 100 MB, digest khớp, test trên nền tảng hỗ trợ (Wi-Fi Direct: Android↔Android) |
| Đa địa chỉ | Một peer hiện đủ các đường đang có; không trùng entry |
| Tự chọn đường | Chọn đúng đường nhanh hơn trong ≥90% lần đo; bắt đầu truyền <3 s khi có sẵn số đo |
| Failover | Đường đang dùng chết → chuyển đường khác trong ≤5 s, resume không mất dữ liệu |
| QR/manual | Ghép + gửi được khi **tắt mDNS/multicast** |
| Wi-Fi Direct | Tạo nhóm <15 s; gửi 100 MB; đóng nhóm sạch |
| Link info | Hiện đúng transport/băng tần/kênh/link Mbps hoặc `null` an toàn |
| Bảo mật | Fingerprint mismatch bị từ chối trên **mọi** đường; peer mới phải có SAS/PIN |

### 2.2. KPI đề xuất

| Chỉ số | Mục tiêu |
|---|---|
| Nhãn đúng | *Nhanh nhất* đúng theo số đo gần nhất; *Ổn định nhất* đúng theo tỉ lệ lỗi |
| Giải thích | Mỗi đề xuất có lý do đọc được trong ≤80 ký tự |
| Ghi đè | Người dùng chọn tay được và được ghi nhớ theo peer |
| Không gây nhiễu | Chỉ hiện đề xuất khi peer có ≥2 đường; không lặp lại quá 1 lần/phiên |
| Độ trễ ra quyết định | Cold start ≤1,5 s cho tối đa 3 đường; không chặn UI |

### 2.3. KPI tốc độ và UI

| Chỉ số | Mục tiêu |
|---|---|
| "—" khi đang tăng byte | 0 lần trong 60 s |
| Khoảng lặng gây hiểu nhầm | 0 lần: mọi trạng thái đều có nhãn rõ ràng |
| Ổn định tốc độ | Sau 3 s warmup, dao động ≤ ±20% trong cửa sổ 2 s |
| ETA | Sai <20% sau 10 s; ẩn nếu <100 KB/s hoặc đang chờ |
| Tiến trình nhiều file | `bytes_done` đơn điệu 100% |
| Thanh tiến trình | Không bao giờ giảm; không đứng im quá 2 s mà không có hiệu ứng |
| 2.4 GHz | App ≥85% `nettest` cùng link |
| 5 GHz | ≥40 MB/s khi link ≥866 Mbps |
| Loopback | Không giảm >5% so với 254,6 MB/s / 201 MB/s |

> **Chờ kiểm chứng phần cứng:** hiện chưa có 2 Android khác hãng/router 5 GHz.
> Các KPI 2.4/5 GHz, Wi-Fi Direct 2 máy, USB/hotspot được giữ làm mục tiêu nhưng
> đánh dấu "chờ kiểm chứng"; sẽ điền số thật vào `docs/benchmarks.md` khi có máy.

---

## 3. Phạm vi kết nối

Tất cả đều GA trong 0.2.0. Không có mục thử nghiệm trong bản này.

| # | Loại | Cách hoạt động | Android | Windows | Bootstrap |
|---|---|---|---|---|---|
| 1 | **Wi-Fi LAN** | Qua router/AP hiện có | ✅ | ✅ | mDNS + UDP multicast |
| 2 | **Ethernet** | Cáp LAN, switch, hoặc cáp trực tiếp | ✅ (USB-C adapter) | ✅ | Multicast; link-local + IP thủ công |
| 3 | **USB tethering** | RNDIS/USB, điện thoại phát cho PC | ✅ phát | ✅ nhận | QR/IP thủ công; multicast nếu qua |
| 4 | **Hotspot** | Một máy phát Wi-Fi AP | ✅ phát (qua Settings) | ✅ phát (Mobile Hotspot) | Multicast + QR; deep link settings |
| 5 | **Wi-Fi Direct** | Nhóm P2P, không cần AP | ✅ | ❌ | `WifiP2pManager`; QR chứa IP owner |
| 6 | **IP thủ công / QR** | Bất kỳ đường IP nào | ✅ | ✅ | Nhập `host:port` hoặc quét QR |

### 3.1. "Không cần router" — dùng được gì?

| Cặp thiết bị | Cách GA | Ghi chú |
|---|---|---|
| Android ↔ Android | Wi-Fi Direct, hotspot | Wi-Fi Direct không cần AP; hotspot vẫn cần một máy phát |
| Windows ↔ Android | USB tethering (điện thoại phát), hotspot Android | Wi-Fi Direct Windows ngoài phạm vi |
| Windows ↔ Windows | Cáp Ethernet trực tiếp + IP link-local/thủ công; Mobile Hotspot | Cần đặt IP nếu link-local không tự lên |
| iOS | — | Tạm hoãn theo `AGENTS.md` |

### 3.2. Ngoài phạm vi

- Bluetooth PAN, Wi-Fi Aware (NAN), NFC pairing.
- Windows Wi-Fi Direct.
- Relay, NAT traversal, truyền qua Internet.
- iOS/macOS (chưa có phần cứng kiểm thử).

### 3.3. Vì sao không cần đổi protocol

- Mọi loại trên đều cho ra `IP:port`; TLS 1.3 mutual + fingerprint pinning giữ
  nguyên.
- `DiscoveredPeer` đã có `Vec<IpAddr>`; chỉ cần đưa danh sách này lên UI/route.
- Announcement không cần thêm field: máy nhận suy ra loại link từ interface
  nguồn (`p2p0`, `rndis0`, `eth0`, `wlan0`) hoặc từ chính địa chỉ.
- QR đã có `host/port/fp/token`; thêm `kind` tùy chọn, parser cũ bỏ qua field lạ.
- Không thêm message, không đổi capability, không buộc nâng cấp cùng lúc.

---

## 4. Kiến trúc đa kết nối

### 4.1. Mô hình "link provider"

Tất cả loại kết nối được biểu diễn bằng:

```rust
pub enum LinkKind {
    WifiLan,      // wlan0 / Wi-Fi
    Ethernet,     // eth0 / Ethernet
    Usb,          // rndis0 / usb0
    Hotspot,      // ap0 / swlan0
    WifiDirect,   // p2p0 / Wi-Fi Direct
    Manual,       // người dùng nhập
    Unknown,
}

pub struct LocalLink {
    pub kind: LinkKind,
    pub interface: String,
    pub address: IpAddr,
    pub prefix_len: u8,
    pub link_mbps: Option<u32>,
    pub ssid: Option<String>,
    pub band_ghz: Option<f32>,
    pub channel: Option<u16>,
}

pub struct RouteCandidate {
    pub peer: PeerAddr,
    pub local_ip: IpAddr,
    pub kind: LinkKind,
    pub source: DiscoverySource,
    pub rtt_ms: Option<u32>,
    pub link_mbps: Option<u32>,
}
```

Không cần trait transport mới: `RouteCandidate` được đưa vào `connect_via`.
Wi-Fi Direct chỉ khác ở bước **dựng đường IP**; sau đó dùng nguyên session.

### 4.2. Liệt kê local link

- Module mới `core/crates/sparkdrop-net/src/link.rs`:
  - Dùng `if_addrs` (đã có) để lấy **tên interface + địa chỉ**, không chỉ IP.
  - Phân loại theo tên và platform:
    - `wlan*`, `Wi-Fi*` → `WifiLan`
    - `eth*`, `Ethernet*` → `Ethernet`
    - `rndis*`, `usb*` → `Usb`
    - `p2p*` → `WifiDirect`
    - `ap*`, `swlan*`, `wlan1` (hotspot) → `Hotspot`
  - Bỏ qua `lo`, `tun*`, `vpn*` mặc định (tránh lộ qua VPN) — có thể thêm tùy chọn.
- Android: platform channel trả thêm `transport`, `ssid`, `frequency`, `linkSpeed`
  từ `ConnectivityManager`/`WifiManager`.
- Windows: `GetAdaptersAddresses` cho tên/transport; WLAN API cho SSID/kênh/rate.
- Rust tổng hợp thành `status.links[]` và dùng cho QR/route/UI.
- Giữ `local_addresses()` cũ để không phá code hiện tại.

### 4.3. Discovery theo từng loại

- **Giữ nguyên** multicast trên mọi IPv4 interface (`discovery.rs:391–429`) và
  mDNS đăng ký mọi địa chỉ (`:684`).
- Thêm **unicast discovery**: gửi announcement trực tiếp tới `IP:47201` hoặc
  `sparkdrop://pair` để bootstrap mạng không multicast (USB, cáp, Wi-Fi Direct).
- Thêm `DiscoverySource::UNICAST`; TTL/merge như hiện tại.
- Android đa mạng: nếu multicast chỉ đi trên mạng mặc định, fallback unicast/QR;
  không chặn tính năng.
- Không đổi format announcement.

### 4.4. Peer nhiều địa chỉ

- `PeerView` thêm:

```json
{
  "id": "…",
  "name": "Laptop",
  "address": "192.168.1.20:47200",
  "addresses": [
    {"host":"192.168.1.20","port":47200,"kind":"wifi","interface":"wlan0","rtt_ms":4,"mbps":9.2},
    {"host":"192.168.42.129","port":47200,"kind":"usb","interface":"rndis0","rtt_ms":1,"mbps":38.4},
    {"host":"192.168.49.1","port":47200,"kind":"wifi_direct","interface":"p2p0","rtt_ms":6,"mbps":22.0}
  ]
}
```

- Giữ `address` (đường tốt nhất) để app/CLI cũ vẫn đọc được.
- Dedup theo `(host, port)`; merge theo `device_id`; không hiện trùng thiết bị.
- Sinh `RouteCandidate` bằng cách ghép địa chỉ peer với **local link cùng subnet**:
  - `192.168.49.x` + `p2p0` → Wi-Fi Direct.
  - `192.168.42.x` + `rndis0` → USB.
  - `192.168.43.x` + `ap0` → Hotspot.
  - Không khớp subnet nào → `Manual`/`Unknown` và dùng route mặc định của OS.
- Lưu địa chỉ gần nhất vào SQLite:
  - `ALTER TABLE trusted_devices ADD COLUMN addresses TEXT` (JSON, nullable).
  - Migration trong `sparkdrop-store`; đọc/ghi best-effort, lỗi không chặn.
- `resolve_target` trả `Vec<RouteCandidate>` thay vì một `PeerAddr`; `probe` cũng
  dùng route set.

### 4.5. Cơ chế tự động chọn đường

#### 4.5.1. Số liệu theo dõi mỗi route

```rust
pub struct RouteStats {
    pub throughput_bps: Option<u64>, // EWMA từ transfer/probe
    pub rtt_ms: Option<u32>,         // EWMA từ handshake
    pub rtt_var_ms: Option<u32>,     // độ dao động
    pub attempts: u32,
    pub successes: u32,
    pub drops_10m: u32,              // số lần đứt trong 10 phút
    pub last_ok: Option<Instant>,
    pub last_probe: Option<Instant>,
}
```

- Cập nhật sau mỗi lần handshake, mỗi lần truyền xong, mỗi lần failover.
- EWMA: `new = old * 0,7 + sample * 0,3`.
- Lưu bản rút gọn (`mbps`, `success`, `fail`, `rtt_ms`, `last_ok`) vào cột
  `addresses` để lần mở app sau vẫn có cơ sở đề xuất.

#### 4.5.2. Điểm số

```text
speed     = throughput / max(throughput của các route)        // 0..1
stability = (successes + 1) / (attempts + 2)                 // Laplace
            * (1 - min(rtt_var_ms / 50, 0,3))
            * 0,7^drops_10m
latency   = 1 - min(rtt_ms / 150, 1)                         // 0..1
prior     = LINK_PRIOR[kind]                                 // chỉ khi chưa đo

score = 100 * (0,55*speed + 0,30*stability + 0,10*latency + 0,05*prior)
```

`LINK_PRIOR` chỉ dùng cho **cold start**:

| Loại | prior | Ghi chú |
|---|---|---|
| Ethernet | 1,00 | Kỳ vọng cao nhất |
| USB | 0,95 | Rất ổn định, RTT thấp |
| Wi-Fi Direct | 0,85 | Không double-hop |
| Wi-Fi 5/6 GHz | 0,80 | Nhanh nhưng phụ thuộc sóng |
| Wi-Fi 2.4 GHz | 0,55 | Trần thực tế 8–10 MB/s |
| Hotspot | 0,50 | Phụ thuộc máy phát |
| Manual/Unknown | 0,40 | Không có thông tin |

Khi đã có số đo, `speed` và `stability` lấn át prior; prior chỉ còn 5% trọng số.

#### 4.5.3. Đo nhanh (probe) khi cần

- Dùng `probe_throughput` có sẵn (`probe.rs:50`), không tạo offer/history.
- Chỉ probe khi:
  - peer có **≥2 route**, và
  - không có truyền đang chạy, và
  - chưa có số đo mới hơn **10 phút**, hoặc người dùng bấm "Đo lại".
- Kích thước **1 MiB**, timeout **2,5 s/route**, tuần tự (không song song để
  không nhiễu sóng), tối đa 3 route, tổng ngân sách **4 s**.
- Probe lỗi → route bị loại khỏi đề xuất 10 phút, hiện lý do "Không kết nối được".
- Khi bắt đầu truyền mà chưa có số đo: dùng prior + RTT handshake để chọn ngay,
  **không chặn** người dùng; probe nền chỉ để cập nhật cho lần sau.

#### 4.5.4. Quy trình chọn

1. Tập ứng viên = mọi `RouteCandidate` của peer, trừ route người dùng đã tắt và
   route đang bị đánh dấu lỗi.
2. Nếu người dùng đã ghim route cho peer → dùng route đó, bỏ qua điểm số.
3. Sắp theo `(score, kind)`; ưu tiên route có số đo mới.
4. **Happy-eyeballs**: thử TCP tới top 2, cách nhau 1,5 s; route nào nối TCP
   trước thì thắng, sau đó chạy TLS trên route đó; TLS lỗi mới thử route kế.
   Không mở nhiều TLS song song để tránh phiên thừa.
5. Ghi `rtt_ms`, `successes`, `throughput`; cập nhật đề xuất.
6. **Failover**: nếu control/data đứt, thử lại cùng route 1 lần, sau đó chuyển
   route kế tiếp; tối đa 3 route; giữ `session_id` + resume như hiện tại.
7. Route lỗi bị nghỉ 30 s trước khi thử lại; tránh vòng lặp failover.

**Bind local IP** trước khi connect (`socket2` đã có):

- `Socket::new` → `bind(SocketAddr::new(local_ip, 0))` → `connect`.
- IPv6 link-local: set `scope_id` từ interface.
- Dùng cùng `local_ip` cho các kết nối dữ liệu để không lệch đường.

### 4.6. Cơ chế đề xuất cho người dùng

#### 4.6.1. Ba nhãn

| Nhãn | Điều kiện |
|---|---|
| **Nhanh nhất** | `throughput_bps` cao nhất trong các route có số đo |
| **Ổn định nhất** | `stability` cao nhất; ưu tiên route 0 lần rớt trong 10 phút |
| **Đề xuất** | `score` cao nhất (tổng hợp); mặc định dùng cho tự động |

- Nếu một route thắng cả ba → chỉ hiện **Đề xuất** kèm dòng "Nhanh nhất và ổn
  định nhất".
- Nếu chưa đủ số đo → hiện **Đề xuất** kèm "Tạm tính theo loại kết nối".
- Không hiện nhãn khi peer chỉ có 1 route.

#### 4.6.2. Lý do đề xuất

Sinh từ Rust dưới dạng **khóa + tham số**, Dart dịch qua l10n:

| Khóa | Ví dụ |
|---|---|
| `recommendFastest` | "Nhanh nhất trong 3 đường · 38 MB/s" |
| `recommendStable` | "12/12 lần ổn định · RTT 2 ms" |
| `recommendOverall` | "Cân bằng tốc độ và độ ổn định" |
| `recommendColdStart` | "Tạm tính theo loại kết nối, chưa đủ số đo" |
| `recommendSlower` | "Chậm hơn đề xuất khoảng 4×" |
| `recommendUnreachable` | "Không kết nối được ở lần thử gần nhất" |

#### 4.6.3. Cách hiển thị

- **Trung tâm kết nối**: mỗi peer một nhóm route; route đề xuất đứng đầu, có nhãn
  và dòng lý do; các route khác hiện số đo để so sánh.
- **Trước khi gửi**: nếu có ≥2 route, hiện chip đường sẽ dùng + nút "Đổi đường".
  Chỉ hiện một lần/phiên/peer, không popup lặp.
- **Trong khi truyền**: chip `USB · 38 MB/s · Ổn định`; failover hiện snackbar
  "Đã chuyển sang USB".
- **Người dùng chọn đường chậm hơn**: bottom sheet so sánh ("Wi-Fi 2.4 chậm hơn
  USB khoảng 4×") + nút "Vẫn dùng"; ghi nhớ lựa chọn.
- **Không làm phiền**: không badge động, không đổi thứ hạng liên tục; chỉ cập
  nhật khi mở màn hoặc sau khi truyền xong.

### 4.7. QR và IP thủ công

- `PairingTicket` hiện có `host/port/fp/token` (`pairing.rs:492–518`).
  - Thêm field `kind` (và tùy chọn `name`) vào URI; parser cũ đã bỏ qua field lạ.
  - Không đổi protocol; QR chỉ là bootstrap cục bộ.
- Thay `reachable_host()` bằng **chọn link**:
  - UI "Chia sẻ qua: Wi-Fi / USB / Wi-Fi Direct / Hotspot".
  - QR và dòng `address` dùng IP của link đã chọn.
  - Mặc định: link có rank tốt nhất đang hoạt động (Ethernet → USB → Wi-Fi).
- IP thủ công:
  - Chấp nhận IPv4, IPv6, `host:port`, mặc định port 47200.
  - Hỗ trợ `%iface`/scope id cho IPv6 link-local; báo lỗi rõ nếu không phân giải.
  - Ghép thiết bị chưa từng thấy qua discovery; hiện fingerprint + SAS.
  - Lưu địa chỉ vào trust store; gửi/nhận sau đó không cần discovery.
- Wi-Fi Direct/hotspot/USB: QR phát ra sau khi đường IP đã lên, dùng đúng IP của
  `p2p0`/`ap0`/`rndis0`.

### 4.8. Wi-Fi Direct (Android ↔ Android)

- Dùng `WifiP2pManager` + `Channel` + `BroadcastReceiver`:
  - Quyền: `NEARBY_WIFI_DEVICES` (API 33+, `neverForLocation`),
    `ACCESS_FINE_LOCATION` (≤ API 32), `CHANGE_WIFI_STATE`, `ACCESS_WIFI_STATE`.
  - Bật Wi-Fi + Location (một số máy yêu cầu) và hướng dẫn nếu thiếu.
- Luồng:
  1. Máy A "Tạo nhóm" (`createGroup` hoặc `connect` với `groupOwnerIntent` cao).
  2. Máy B "Tìm & tham gia" (`discoverPeers` → `connect` với WPS PBC).
  3. Nhận `WifiP2pInfo.groupOwnerAddress` (thường `192.168.49.1`).
  4. Owner hiện QR `sparkdrop://pair?host=<owner_ip>&port=47200&fp=…&token=…&kind=wifi_direct`;
     client quét và ghép.
  5. Kết nối TCP 47200 qua `p2p0`; TLS + SAS như mọi đường.
- Không phụ thuộc mDNS: multicast trên `p2p0` có thể bị chặn; QR/manual là chính.
- Dọn dẹp: `removeGroup`, `cancelConnect`, tắt receiver khi thoát; timeout 30 s.
- Test trên ít nhất 2 máy Android thật, khác hãng nếu có.

### 4.9. USB tethering, Ethernet, hotspot

| Loại | Cách làm | Mức |
|---|---|---|
| **Ethernet** | Phát hiện `eth*`; ưu tiên rank 0; hiển thị link Mbps; hỗ trợ link-local `169.254/16` + IP thủ công | GA |
| **USB tethering** | Phát hiện `rndis*`/`usb*`; hướng dẫn bật USB tethering; QR dùng IP RNDIS; không tự bật (quyền hệ thống) | GA |
| **Hotspot** | Deep link Settings (`Settings.Panel.ACTION_INTERNET_CONNECTIVITY` / `ms-settings:network-mobilehotspot`); phát hiện `ap0`/`swlan0`; QR đúng IP; không tự bật | GA |

Nguyên tắc chung: app **không tự bật hotspot/USB tethering**; chỉ mở settings và
hướng dẫn. Việc phát hiện interface và QR đúng IP là phần app làm được.

### 4.10. Trung tâm kết nối (UI)

Màn mới `ConnectionCenterScreen` (hoặc sheet toàn màn hình), mở từ Home,
Devices và empty state:

1. **Đường đang có** — mỗi `LocalLink` một hàng:
   - Icon loại (Wi-Fi/Ethernet/USB/P2P).
   - Tên + IP + link Mbps/băng tần/kênh.
   - Nút "Chia sẻ qua đường này" (tạo QR/IP).
2. **Thiết bị** — mỗi peer:
   - Chip các đường tới peer (`Wi-Fi`, `USB`, `P2P`).
   - Nhãn **Đề xuất**, **Nhanh nhất**, **Ổn định nhất** + số đo.
   - Chọn "Tự động" hoặc một đường cụ thể; ghi nhớ theo peer.
   - Trạng thái online/offline, lần cuối thấy.
3. **Hành động**:
   - "Tạo nhóm Wi-Fi Direct" (Android) / "Tham gia nhóm".
   - "Bật hotspot" (mở settings + hướng dẫn).
   - "Kết nối USB" (hướng dẫn + làm mới).
   - "Nhập IP / Quét QR".
   - "Đo lại đường" (probe 1 MiB).
4. **Chuyển truyền đang chạy**:
   - Card hiện route chip `Wi-Fi Direct · 22 MB/s`.
   - Tap → chi tiết route, đổi đường nếu đang rảnh.
   - Thông báo khi failover: "Đã chuyển sang USB".
- Tất cả chuỗi vào `app/lib/l10n/app_vi.arb` / `app_en.arb`; dùng token theme,
  không hard-code.
- Empty state: "Chưa có đường nào" + nút bật Wi-Fi/USB/hotspot.

### 4.11. Bảo mật

- **Mọi đường** dùng TLS 1.3 mutual + fingerprint pinning; không có "trust vì
  cùng Wi-Fi Direct/USB".
- QR mang fingerprint; quét QR là pin luôn.
- Manual IP không có fingerprint → phải ghép PIN/SAS; không TOFU.
- Wi-Fi Direct group owner không được tin mặc định; SAS vẫn hiện khi ghép mới.
- Không log token/fingerprint đầy đủ; giữ quy ước hiện tại.

---

## 5. Vá khoảng lặng UI (P0)

Đây là phần người dùng yêu cầu trực tiếp: hiện tượng 8–10 MB/s → "—" → 8–10 MB/s
khiến người dùng tưởng tín hiệu có vấn đề.

### 5.1. Nguyên nhân đã xác định

| Nguyên nhân | Chi tiết |
|---|---|
| Cửa sổ đo quá ngắn | `speed_of` tính trên 500 ms (`node/lib.rs:1778`); chunk 4 MiB ở 9 MB/s mất ~466 ms, có cửa sổ không có chunk nào xong |
| Không giữ giá trị | Tốc độ 0 bị đẩy thẳng ra UI |
| Poll thưa | UI poll 600 ms (`node_state.dart:56`), lệch pha với tick 500 ms |
| Formatter | `formatSpeed` biến ≤0 thành "—" |
| Tiến trình nhảy | `progress.store(0)` mỗi path + `committed` gây lùi/đếm trùng |

### 5.2. Máy trạng thái hiển thị

| Trạng thái | Điều kiện | UI |
|---|---|---|
| `connecting` | Mới bắt đầu, chưa có byte, <1,5 s | "Đang kết nối" + spinner; **không** hiện tốc độ/ETA |
| `active` | Byte tăng trong ≤2 s | Tốc độ đã làm mượt + thanh tiến trình + ETA |
| `waiting` | Không tăng byte 2–5 s, socket còn sống | "Đang chờ dữ liệu" + icon đồng hồ; giữ tốc độ cuối ở dòng phụ |
| `slow` | Không tăng byte >5 s | "Kết nối có vẻ chậm" + nút "Thử đường khác" nếu có |
| `completed` | Xong | Tốc độ trung bình; **không** hiện 0 |
| `failed` | Lỗi socket/TLS/ghi file | Lỗi thật + hành động thử lại |

### 5.3. Quy tắc bắt buộc

- **Không bao giờ** hiện "—" khi trạng thái là `connecting`, `active`, `waiting`
  hoặc `slow`.
- `waiting`/`slow` dùng màu trung tính, **không** dùng đỏ/cảnh báo.
- Thanh tiến trình **đơn điệu**, không giảm; khi không có byte mới thì dùng hiệu
  ứng nhấp nháy nhẹ (không đứng im).
- Poll 500 ms; nếu một lần poll lỗi, giữ snapshot cũ tối đa 3 lần (1,5 s) trước
  khi hiện "Đang kết nối lại".
- Không xoá tên peer, chip đường, tổng dung lượng trong bất kỳ trạng thái nào.
- ETA chỉ hiện khi `active` và tốc độ ≥100 KB/s; ẩn khi `waiting`/`slow`.
- Khi hoàn tất, tốc độ hiển thị = tổng byte / thời gian, không phải 0.
- Chỉ chuyển sang `failed` khi có lỗi thật (socket đóng, TLS lỗi, ghi file lỗi).

### 5.4. `SpeedMeter`

Thay `speed_of` bằng module `core/crates/sparkdrop-node/src/speed.rs`:

- Cửa sổ **1,5 s**, tick 500 ms.
- Rate = delta byte / dt; yêu cầu dt ≥1 s.
- Byte không tăng ≤2 s → giữ `last_speed`; quá 2 s → `bps = 0`, `stalled = true`.
- Byte giảm (defensive) → reset cửa sổ, ghi warning.
- Trả `SpeedSample { bps, stalled }`.
- Test với clock tiêm:
  - Chunk 4 MiB mỗi 466 ms → 8–10 MB/s ±15%, không có mẫu 0.
  - Nghỉ 1,9 s → giữ tốc độ, `stalled = false`.
  - Nghỉ 2,1 s → 0, `stalled = true`.

### 5.5. ETA

- Bỏ `(total - done) / 4_000_000` (`node/lib.rs:1789`).
- `eta = remaining / rate` với rate đã làm mượt.
- `None` nếu rate <100 KB/s, `stalled`, hoặc đã xong.
- Test: 1 GiB @ 9 MB/s sai <5% lý thuyết.

### 5.6. Tiến trình gửi lũy kế

- Bỏ `progress.store(0)` mỗi path (`node/lib.rs:846`) và biến `committed`.
- `Progress` là `Arc<AtomicU64>` và đã dùng `fetch_add` (`session.rs:105`, `:1932`)
  nên chỉ cần **không reset** giữa các path.
- Thêm `skipped` (AtomicU64) cho byte được bỏ qua khi resume; cộng dồn khi path
  xong.
- `bytes_done = min(progress + skipped, bytes_total)`.
- `AdaptiveStreams` vẫn đọc delta ở đầu mỗi pool → không ảnh hưởng.
- Test 3 file rời + 1 resume: đơn điệu, kết thúc đúng tổng, không tick 0 ở biên.

### 5.7. Dữ liệu cho UI

Thêm vào `TransferView` (FFI JSON, additive):

```json
{
  "stalled": false,
  "last_progress_at": 1733400000123,
  "route": {"kind":"usb","mbps":38.4,"rtt_ms":2}
}
```

- `stalled` để UI không phải suy đoán từ `speed_bps = 0`.
- `last_progress_at` (unix ms) để UI tự đếm thời gian chờ mà không nhấp nháy.
- `route` để hiện chip đường đang dùng.
- App cũ bỏ qua field lạ; không phá tương thích.

### 5.8. Chẩn đoán

- Gauge lấy trung bình trượt 1 s của tổng `speed_bps`.
- Sparkline 60 mẫu (60 s), đỉnh thật, tách gửi/nhận; khoảng lặng vẽ đường
  phẳng, **không** để trống.
- Chip link: `Wi-Fi 2.4 GHz · 144 Mbps · kênh 6` hoặc `Ethernet 1 Gbps`.
- Nút "Đo lại đường" dùng probe 1 MiB.

### 5.9. Chuỗi l10n mới

`app_vi.arb` / `app_en.arb`:

- `speedConnecting`, `speedWaiting`, `speedSlow`, `speedAverage`,
  `speedReconnecting`
- `recommendBest`, `recommendFastest`, `recommendStable`, `recommendColdStart`,
  `recommendSlower`, `recommendUnreachable`
- `linkWifi`, `linkEthernet`, `linkUsb`, `linkHotspot`, `linkWifiDirect`,
  `linkManual`, `linkUnknown`
- `routeAuto`, `routeChange`, `routeProbeAgain`, `routeUseAnyway`
- `failoverSwitched`, `failoverNoRoute`

---

## 6. Hồ sơ truyền và adaptive

### 6.1. `TransferProfile`

| Hồ sơ | Streams | Chunk | Dùng khi |
|---|---|---|---|
| `auto` (mặc định) | `None` → adaptive 2→8 | Auto: <256 KB batch; file vừa một chunk (cap theo platform); file lớn 4 MiB desktop / 2 MiB mobile | Mọi trường hợp |
| `weak_wifi` | 4 (cố định) | 1 MiB (mọi file ≥256 KB) | Wi-Fi 2.4 GHz nhiễu, link <20 MB/s |
| `fast_lan` | 8 (cố định) | 4 MiB (mọi file ≥256 KB) | Ethernet/5–6 GHz, link ≥300 Mbps |
| `custom` | 2–8 | 256 KiB–4 MiB | Người dùng tự chỉnh |

- `SendOptions.chunk_size` đã có (`session.rs:168`); node nhận `chunk_size` từ
  lệnh `send`, UI truyền theo hồ sơ.
- Receiver dựng layout theo manifest; **không đổi wire protocol**.
- Resume dùng plan/manifest đã lưu nên giữ chunk size phiên gốc.
- Migration `max_threads`: 0 → auto; 2–8 → custom.

### 6.2. Adaptive streams

- Bỏ `exhausted` vĩnh viễn trong `AdaptiveStreams`.
- Backoff 30 s, tối đa 3 lần thử lại; warmup 500 ms sau khi thêm luồng.
- Test loopback 1 MiB chunk + resume.

---

## 7. Thông tin link

- `status.links[]` và `peer.addresses[].kind` như §4.2/§4.4.
- Android:
  - `ConnectivityManager` + `NetworkCapabilities.getTransportInfo()` (API 31+)
    hoặc `WifiManager.getConnectionInfo()`.
  - Tần số → băng tần/kênh; `linkSpeed`; SSID chỉ khi có quyền.
  - Trả `null` an toàn nếu không đọc được.
- Windows:
  - WLAN API (`WlanQueryInterface`) cho SSID/kênh/rx-tx rate; fallback
    `GetAdaptersAddresses` cho transport/IP.
  - Không parse `netsh` (phụ thuộc ngôn ngữ).
- UI: chip `Wi-Fi 2.4 GHz · 144 Mbps · kênh 6`, `Ethernet 1 Gbps`, `USB`,
  `Wi-Fi Direct`.
- Đây là mục Link speed (P1) đã nêu trong `release-0.1.3-plan.md`.

---

## 8. Benchmark

### 8.1. Ma trận

| Cặp | Wi-Fi 2.4 | Wi-Fi 5/6 | Ethernet | USB | Hotspot | Wi-Fi Direct |
|---|---|---|---|---|---|---|
| Windows ↔ Windows | ✅ | ✅ | ✅ | — | ✅ | — |
| Android ↔ Windows | ✅ | ✅ | — | ✅ | ✅ | — |
| Android ↔ Android | ✅ | ✅ | — | — | ✅ | ✅ |

- Bộ dữ liệu: 1 GiB một file; 100 MB; 10.000 × 4 KB.
- Mỗi ô: 5 lần, median; ghi link rate, kênh, signal, hướng, CPU/RAM.
- `nettest` ngay trước mỗi phép đo (cùng link).
- Ghi vào `docs/benchmarks.md`, **không xóa số cũ**.
- Ghi rõ 2.4 GHz qua AP bị double-hop, trần ~25–35% PHY.
- LocalSend (tùy chọn): chỉ baseline tham khảo, kèm phiên bản/điều kiện.

### 8.2. KPI theo loại

- Mỗi loại GA: app ≥85% `nettest` (desktop), ≥80% (mobile).
- Wi-Fi Direct: ≥80% Wi-Fi trực tiếp cùng máy, hoặc ≥30 MB/s nếu phần cứng cho.
- Failover: mất đường chính, resume trong ≤5 s, 0 byte sai.
- Đề xuất: chọn đúng đường nhanh hơn trong ≥90% lần thử có ≥2 đường.

---

## 9. Phân rã công việc và lịch

| Mốc | Nội dung | Sản phẩm | Ước lượng | Phụ thuộc |
|---|---|---|---|---|
| M0 | Baseline | `nettest` 2.4, link rate, log 0.1.3; lưu số thô | 0,5 ngày | — |
| M1 | `SpeedMeter` + ETA + tiến trình | Module, monitor, test | 2,5 ngày | M0 |
| M2 | UI khoảng lặng + poll 500 ms | Card, trạng thái chờ, diagnostics, widget test | 2 ngày | M1 |
| M3 | Hạ tầng đa link | `link.rs`, `LocalLink`, route set, bind, failover, test | 4,5 ngày | M1 |
| M4 | Peer/store đa địa chỉ | `PeerView.addresses`, migration SQLite, resolve | 2 ngày | M3 |
| M5 | Tự chọn đường | Scoring, probe, happy-eyeballs, test | 3,5 ngày | M4 |
| M6 | Đề xuất + Trung tâm kết nối | Nhãn, lý do, UI, ghi đè | 2,5 ngày | M5 |
| M7 | QR/manual + link info | QR theo link, IPv4/IPv6, platform API | 2 ngày | M4 |
| M8 | USB/Ethernet/hotspot | Phát hiện, hướng dẫn, QR đúng IP, test | 2 ngày | M6 |
| M9 | Wi-Fi Direct Android | Manager, group, QR, test 2 máy | 4,5 ngày | M6 |
| M10 | Hồ sơ truyền + adaptive | Profile, chunk, backoff, test | 2 ngày | M1 |
| M11 | Benchmark + docs + phát hành | Số đo, CHANGELOG, build | 3 ngày | tất cả |

- Tổng GA: **~28–31 ngày công**.
- M1–M2 có thể bắt đầu ngay, độc lập với phần kết nối.
- Nếu thiếu thời gian: giữ thứ tự M1 → M2 → M3 → M4 → M5 → M6 → M7 → M11;
  M8/M9/M10 chuyển sau, nhưng **không cắt M1–M2** vì đây là lỗi người dùng thấy.

---

## 10. Điểm chạm mã dự kiến

| File / khu vực | Thay đổi |
|---|---|
| `core/crates/sparkdrop-net/src/link.rs` (mới) | `LinkKind`, `LocalLink`, `RouteCandidate`, `RouteStats`, scoring, `connect_via`, test |
| `core/crates/sparkdrop-net/src/discovery.rs` | `local_links()` giữ tên interface; `DiscoverySource::UNICAST`; announce tới IP cụ thể; map source→kind |
| `core/crates/sparkdrop-net/src/session.rs` | `connect_via`; `SendOptions.routes`; data connection dùng cùng local IP; failover nhiều route |
| `core/crates/sparkdrop-net/src/probe.rs` | Probe 1 MiB cho chấm điểm; giữ `probe_throughput` hiện tại |
| `core/crates/sparkdrop-net/src/pairing.rs` | QR thêm `kind` (tùy chọn), giữ parser cũ |
| `core/crates/sparkdrop-node/src/lib.rs` | `PeerView.addresses`; `status.links`; `resolve_target` trả route; QR chọn link; scoring; `speed.rs`; progress |
| `core/crates/sparkdrop-node/src/speed.rs` (mới) | `SpeedMeter`, test clock tiêm |
| `core/crates/sparkdrop-store/src/lib.rs` | Migration `trusted_devices.addresses`; đọc/ghi JSON |
| `core/crates/sparkdrop-api/src/lib.rs` | `stalled`, `last_progress_at`, `links`, `addresses`, `recommendation` |
| `app/lib/core/bridge/models.dart` | Model link/route/address/stalled/recommendation |
| `app/lib/core/state/node_state.dart` | Poll 500 ms; giữ snapshot khi poll lỗi; chọn route |
| `app/lib/features/transfers/widgets/transfer_card.dart` | Trạng thái chờ/chậm, tốc độ mượt, route chip |
| `app/lib/core/utils/formatters.dart` | Không dùng "—" cho trạng thái active/waiting |
| `app/lib/features/diagnostics/...` | Gauge 1 s, sparkline, link chip, "Đo lại" |
| `app/lib/features/connection/...` (mới) | `ConnectionCenterScreen`, route picker, nhãn đề xuất, QR theo link |
| `app/lib/features/devices/widgets/pair_dialog.dart` | Manual IP/IPv6, chọn link, SAS |
| `app/lib/features/send/...` | Profile/chunk, route chip, gợi ý Wi-Fi yếu |
| `app/lib/features/settings/...` | Profile + migration `max_threads`; bật/tắt tự chọn |
| `app/android/.../MainActivity.kt` | `networkLinks`, `wifiDirect*`, mở settings hotspot/USB |
| `app/android/.../AndroidManifest.xml` | `NEARBY_WIFI_DEVICES`, location ≤32 |
| `app/windows/runner/*` | `networkLinks`, mở Mobile Hotspot |
| `app/lib/l10n/app_vi.arb`, `app_en.arb` | Chuỗi mới vi/en |
| `docs/benchmarks.md` | Ma trận đa kết nối + KPI |
| `docs/android.md`, `docs/windows.md` | Quyền, Wi-Fi Direct, link info, giới hạn |
| `docs/architecture.md` | Link provider/route; không đổi protocol |
| `CHANGELOG.md`, `app/pubspec.yaml`, `core/Cargo.toml` | 0.2.0 |

---

## 11. Kiểm thử và nghiệm thu

### 11.1. Rust

```bash
cd core
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace -- --test-threads=1
cargo build -p sparkdrop-bridge
```

- Unit: `SpeedMeter`, ETA, progress đa path, `LinkKind` classification, scoring,
  route rank, happy-eyeballs, `connect_via` bind, QR cũ/mới, migration store.
- Integration: 2 tiến trình loopback với `127.0.0.2`/`127.0.0.3`; giả lập route
  đầu fail → failover; resume sau failover; chunk 1 MiB.
- Loopback 1 GiB + soak: không giảm >5%; digest khớp.

### 11.2. Flutter

```bash
cd app
dart format lib test
flutter analyze
flutter test
flutter build windows --debug
flutter build apk --debug
```

- Widget: không có "—" khi active; `waiting` hiện đúng; thanh tiến trình không
  giảm; nhãn đề xuất; Connection Center empty state; QR link.
- Model parse thiếu field (tương thích).
- Migration settings.

### 11.3. Thủ công

| Kịch bản | Kỳ vọng |
|---|---|
| Wi-Fi 2.4, 1 GiB, 60 s | Không "—"; không khoảng lặng gây hiểu nhầm; ETA đúng |
| Nghỉ dữ liệu 3 s (bóp băng thông) | Chuyển `waiting` rồi `slow`, không báo mất kết nối |
| Ethernet cáp trực tiếp | Tự thấy hoặc manual IP; gửi thành công |
| USB tethering Windows↔Android | QR dùng IP RNDIS; gửi 100 MB; digest |
| Hotspot Android | QR dùng IP AP; gửi thành công |
| Wi-Fi Direct Android↔Android | Tạo/tham gia nhóm <15 s; gửi 100 MB; đóng nhóm sạch |
| Peer có Wi-Fi + USB | Đề xuất đúng đường nhanh hơn; chọn tay được |
| Rút USB giữa truyền | Failover sang Wi-Fi ≤5 s; resume đúng |
| Manual IP khác subnet | Ghép + gửi khi tắt mDNS |
| QR cũ (không `kind`) | Vẫn parse và ghép bình thường |
| Fingerprint sai trên mọi route | Bị từ chối, không ghi trust |

---

## 12. Tài liệu và phát hành

- `app/pubspec.yaml`: `0.2.0+N`; `core/Cargo.toml`: workspace `0.2.0`.
- Protocol giữ **v5**; ghi rõ trong `docs/protocol.md`: không đổi wire, chỉ thêm
  field FFI và QR tùy chọn.
- `CHANGELOG.md`:
  - Added: Trung tâm kết nối, Wi-Fi Direct Android, USB/hotspot/Ethernet,
    multi-route, tự chọn/đề xuất, link info, profile.
  - Changed: poll 500 ms, speed smoothing, trạng thái chờ.
  - Fixed: "—" giả, ETA, tiến trình lùi, adaptive bỏ cuộc.
- `README.md`: bảng loại kết nối + kỳ vọng tốc độ theo medium.
- `docs/benchmarks.md`: ma trận 0.2.0.
- `docs/android.md`: quyền Wi-Fi Direct, USB/hotspot, multicast đa mạng.
- `docs/windows.md`: link info, Mobile Hotspot, giới hạn (không Wi-Fi Direct).
- `docs/architecture.md`: link provider/route; no wire change.
- Screenshot mới cho Connection Center nếu UI đổi.

---

## 13. Rủi ro và phương án

| Rủi ro | Ảnh hưởng | Phương án |
|---|---|---|
| Wi-Fi Direct phân mảnh giữa hãng Android | Không kết nối được một số máy | Test ≥2 hãng; timeout rõ; fallback hotspot/USB/QR |
| Multicast Android đa mạng | Không tự thấy peer trên p2p0/rndis0 | QR/IP thủ công first-class; unicast fallback |
| USB driver/RNDIS trên Windows | PC không thấy điện thoại | Hướng dẫn driver; ưu tiên hotspot nếu lỗi |
| Hotspot không tự bật được | UX gián đoạn | Deep link settings + hướng dẫn từng bước |
| Chấm điểm sai ở lần đầu | Chọn nhầm đường | Prior hợp lý + probe 1 MiB + cho ghi đè + học sau mỗi lần truyền |
| Probe tranh băng thông | Chậm truyền | Chỉ 1 MiB, tuần tự, không probe khi đang truyền |
| Chọn route sai gây failover loop | Rớt liên tục | Nghỉ 30 s/route, tối đa 3 route, log |
| Bind local IP lỗi trên IPv6 | Không nối link-local | Fallback không bind + cảnh báo; test scope id |
| Refactor route/progress gây regression | Hỏng truyền | Test loopback/resume/failover; giữ protocol |
| Kỳ vọng tốc độ 2.4 GHz | Thất vọng | Link info + README + benchmark nói rõ trần |

---

## 14. Quyết định đã chốt

1. **Tự chọn đường**: bật mặc định cho mọi peer; có công tắc trong Settings và
   ghi đè theo từng peer.
2. **Probe 1 MiB**: chạy nền khi peer có ≥2 đường và số đo cũ hơn 10 phút;
   ngân sách tối đa **4 s** (2,5 s/route, tối đa 3 route). Probe không chặn
   người dùng: lần gửi hiện tại dùng prior + RTT, số đo được cập nhật cho lần sau.
3. **Thiết bị test**: hiện **chưa có** bộ 2 Android khác hãng + router 5 GHz.
   Triển khai trước, kiểm thử phần cứng sau; mọi KPI cần máy thật được đánh dấu
   "chờ kiểm chứng" và sẽ điền vào `docs/benchmarks.md` khi có thiết bị.
4. **LocalSend baseline**: tùy chọn, chỉ ghi khi đo cùng điều kiện và có phiên
   bản; không dùng làm KPI chặn phát hành.

> Ghi chú: không push các file kế hoạch/`*.md`/`AGENTS.md` khi chưa được yêu cầu.
> Các thay đổi này chỉ nằm trong working tree.

---

## 15. Định nghĩa hoàn thành (DoD)

> Ghi chú: các mục đánh dấu **[mã]** đã xong trong mã và được kiểm bằng test
> loopback/widget/build; các mục **[máy thật]** vẫn chờ phần cứng và giữ nguyên
> trạng thái chưa hoàn tất.

- [ ] **[máy thật]** 6 loại kết nối: ghép + gửi 100 MB + digest khớp trên máy thật.
- [x] **[mã]** Trung tâm kết nối hiển thị local link + đường tới peer; không trùng peer.
- [x] **[mã]** Tự chọn đường + ghi đè theo peer + failover ≤5 s, resume đúng
  (loopback: `control_connection_fails_over_to_the_next_route`).
- [x] **[mã]** Nhãn **Đề xuất / Nhanh nhất / Ổn định nhất** kèm lý do và số đo.
- [x] **[mã]** QR chọn đúng link (Wi-Fi/USB/P2P/hotspot); manual IP IPv4/IPv6.
- [ ] **[máy thật]** Wi-Fi Direct Android↔Android tạo/tham gia/đóng nhóm sạch.
- [x] **[mã]** `SpeedMeter`, ETA, tiến trình lũy kế; không còn "—" giả.
- [x] **[mã]** Không còn khoảng lặng UI gây hiểu nhầm; có `waiting`/`slow` rõ ràng.
- [x] **[mã]** Link info Android + Windows (hoặc fallback đã ghi rõ).
- [ ] **[máy thật]** Benchmark theo loại kết nối trong `docs/benchmarks.md`.
- [x] **[mã]** `cargo fmt/clippy/test`, `dart format/analyze/test`, build Windows + APK.
- [x] **[mã]** `CHANGELOG`, README, docs liên quan cập nhật.
- [x] **[mã]** Protocol vẫn v5; không commit file build/`jniLibs`/`target`.
