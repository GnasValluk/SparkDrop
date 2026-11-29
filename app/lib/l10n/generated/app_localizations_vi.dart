// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class AppLocalizationsVi extends AppLocalizations {
  AppLocalizationsVi([String locale = 'vi']) : super(locale);

  @override
  String get appName => 'Meshgate';

  @override
  String get tagline => 'Nhanh · Riêng tư · Cục bộ';

  @override
  String get navNearby => 'Gần đây';

  @override
  String get navTransfers => 'Truyền';

  @override
  String get navHistory => 'Lịch sử';

  @override
  String get navDevices => 'Thiết bị';

  @override
  String get navSettings => 'Cài đặt';

  @override
  String get greeting => 'Chào buổi tối';

  @override
  String homeSubtitle(String network) {
    return 'Máy của bạn đang ở trên $network';
  }

  @override
  String get networkScanning => 'Đang tìm thiết bị…';

  @override
  String get networkOnline => 'Mạng đang hoạt động';

  @override
  String get nearbyTitle => 'Thiết bị gần đây';

  @override
  String nearbyCount(int count) {
    return '$count thiết bị gần đây';
  }

  @override
  String get refresh => 'Làm mới';

  @override
  String get trusted => 'Tin cậy';

  @override
  String get newDevice => 'Mới';

  @override
  String get send => 'Gửi';

  @override
  String get cancel => 'Hủy';

  @override
  String get pause => 'Tạm dừng';

  @override
  String get resume => 'Tiếp tục';

  @override
  String get dropTitle => 'Thả tệp để gửi';

  @override
  String get dropSubtitle => 'hoặc chọn từ máy này';

  @override
  String get chooseFiles => 'Chọn tệp';

  @override
  String get chooseFolder => 'Chọn thư mục';

  @override
  String get manualConnect => 'Kết nối thủ công';

  @override
  String get radarScanning => 'Đang quét mạng của bạn';

  @override
  String radarFound(int count) {
    return '$count thiết bị trong tầm';
  }

  @override
  String get activeTransfers => 'Đang truyền';

  @override
  String get viewAll => 'Xem tất cả';

  @override
  String get completed => 'Hoàn tất';

  @override
  String get verifying => 'Đang xác minh';

  @override
  String get paused => 'Tạm dừng';

  @override
  String get failed => 'Lỗi';

  @override
  String get eta => 'Còn lại';

  @override
  String sendTitle(String device) {
    return 'Gửi tới $device';
  }

  @override
  String get sendSubtitle => 'Xem lại nội dung trước khi gửi';

  @override
  String get destination => 'Thiết bị đích';

  @override
  String get transferOptions => 'Tùy chọn truyền';

  @override
  String get totalSize => 'Tổng dung lượng';

  @override
  String itemsCount(int count) {
    return '$count mục';
  }

  @override
  String get startTransfer => 'Bắt đầu gửi';

  @override
  String get addMore => 'Thêm mục';

  @override
  String get encryptedNote => 'Mã hóa đầu cuối · TLS 1.3';

  @override
  String get transfersTitle => 'Truyền';

  @override
  String get transfersSubtitle => 'Mọi thứ đang chạy ngay lúc này';

  @override
  String get activeSection => 'Đang thực hiện';

  @override
  String get completedSection => 'Vừa hoàn tất';

  @override
  String get noTransfersTitle => 'Chưa có gì đang chạy';

  @override
  String get noTransfersBody =>
      'Bắt đầu gửi từ màn Gần đây, phiên sẽ xuất hiện ở đây.';

  @override
  String get historyTitle => 'Lịch sử';

  @override
  String get historySubtitle => 'Bản ghi của mọi phiên';

  @override
  String get filterAll => 'Tất cả';

  @override
  String get filterSent => 'Đã gửi';

  @override
  String get filterReceived => 'Đã nhận';

  @override
  String get filterIncomplete => 'Dở dang';

  @override
  String get today => 'Hôm nay';

  @override
  String get yesterday => 'Hôm qua';

  @override
  String get noHistoryTitle => 'Chưa có lịch sử';

  @override
  String get noHistoryBody => 'Các phiên hoàn tất và bị ngắt sẽ hiện ở đây.';

  @override
  String get devicesTitle => 'Thiết bị';

  @override
  String get devicesSubtitle => 'Những máy bạn có thể kết nối';

  @override
  String get trustedDevices => 'Thiết bị tin cậy';

  @override
  String get seenRecently => 'Thấy gần đây';

  @override
  String get pairDevice => 'Ghép đôi thiết bị';

  @override
  String get fingerprint => 'Fingerprint';

  @override
  String get lastSeen => 'Lần cuối';

  @override
  String get forgetDevice => 'Quên thiết bị';

  @override
  String get pairTitle => 'Ghép đôi thiết bị mới';

  @override
  String get pairBody => 'Nhập mã sáu số đang hiển thị trên thiết bị kia.';

  @override
  String get pairConfirm => 'Xác nhận';

  @override
  String get pairScanQr => 'Quét QR thay thế';

  @override
  String get settingsTitle => 'Cài đặt';

  @override
  String get settingsSubtitle => 'Tinh chỉnh Meshgate theo mạng của bạn';

  @override
  String get general => 'Chung';

  @override
  String get deviceName => 'Tên thiết bị';

  @override
  String get language => 'Ngôn ngữ';

  @override
  String get appearance => 'Giao diện';

  @override
  String get themeSystem => 'Theo hệ thống';

  @override
  String get themeLight => 'Sáng';

  @override
  String get themeDark => 'Tối';

  @override
  String get reduceMotion => 'Giảm chuyển động';

  @override
  String get reduceMotionHint => 'Dùng fade ngắn thay cho animation lớn';

  @override
  String get transferSettings => 'Truyền';

  @override
  String get downloadFolder => 'Thư mục nhận';

  @override
  String get autoAccept => 'Tự động nhận từ thiết bị tin cậy';

  @override
  String get autoAcceptHint => 'Chỉ áp dụng cho thiết bị đã ghép đôi';

  @override
  String get maxThreads => 'Số kết nối tối đa';

  @override
  String get security => 'Bảo mật';

  @override
  String get diagnostics => 'Chẩn đoán';

  @override
  String get exportLogs => 'Xuất log';

  @override
  String get about => 'Giới thiệu';

  @override
  String get version => 'Phiên bản';

  @override
  String get diagnosticsTitle => 'Chẩn đoán';

  @override
  String get diagnosticsSubtitle => 'Đo đường truyền trước khi đổ lỗi cho app';

  @override
  String get rawThroughput => 'Băng thông TCP thô';

  @override
  String get runTest => 'Chạy đo';

  @override
  String get networkInterfaces => 'Giao diện mạng';

  @override
  String get logs => 'Nhật ký';

  @override
  String get logsHint => 'Không bao giờ ghi nội dung tệp vào log';

  @override
  String get commonDone => 'Xong';

  @override
  String get commonClose => 'Đóng';

  @override
  String get commonBack => 'Quay lại';

  @override
  String get compress => 'Nén khi có lợi';

  @override
  String get compressHint => 'Bỏ qua định dạng đã được nén sẵn';

  @override
  String get verify => 'Xác minh sau khi gửi';

  @override
  String get verifyHint => 'Băm lại từng tệp trước khi đánh dấu hoàn tất';

  @override
  String get keepMetadata => 'Giữ thời gian sửa đổi';

  @override
  String get readyToSend => 'Sẵn sàng gửi';

  @override
  String get demoNotice => 'Dữ liệu demo — engine truyền có ở M2';
}
