// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class AppLocalizationsVi extends AppLocalizations {
  AppLocalizationsVi([String locale = 'vi']) : super(locale);

  @override
  String get notifyStarted => 'Bắt đầu truyền';

  @override
  String get notifyStartedHint => 'Báo khi phiên truyền bắt đầu có dữ liệu';

  @override
  String get notifyPairing => 'Yêu cầu ghép đôi';

  @override
  String get notifyPairingHint =>
      'Báo khi cần xác nhận mã ghép đôi với thiết bị khác';

  @override
  String get notifyChat => 'Tin nhắn mới';

  @override
  String get notifyChatHint =>
      'Báo khi thiết bị đã ghép đôi gửi tin nhắn hoặc tệp';

  @override
  String get appName => 'SparkDrop';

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
    return 'Đang kết nối qua $network';
  }

  @override
  String get networkScanning => 'Đang tìm thiết bị…';

  @override
  String get networkOnline => 'Mạng đang hoạt động';

  @override
  String get homeReady => 'Sẵn sàng nhận tệp';

  @override
  String get quickSendTitle => 'Gửi tới thiết bị';

  @override
  String get quickSendHint => 'Chạm một thiết bị để gửi ngay.';

  @override
  String get quickSendOptions => 'Tùy chọn khác…';

  @override
  String get quickSendEmpty =>
      'Chưa có thiết bị online. Bật máy kia rồi thử lại.';

  @override
  String get alertSentDone => 'Đã gửi xong';

  @override
  String get alertReceivedDone => 'Đã nhận xong';

  @override
  String get alertFailed => 'Truyền thất bại';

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
  String get online => 'Đang online';

  @override
  String get offline => 'Đang offline';

  @override
  String get onlineDevices => 'Đang online';

  @override
  String get knownDevices => 'Thiết bị đã biết';

  @override
  String devicesOnlineCount(int online, int offline) {
    return '$online đang online · $offline offline';
  }

  @override
  String get lastSeenJustNow => 'Vừa thấy';

  @override
  String lastSeenMinutes(int count) {
    return 'Thấy $count phút trước';
  }

  @override
  String lastSeenHours(int count) {
    return 'Thấy $count giờ trước';
  }

  @override
  String lastSeenDays(int count) {
    return 'Thấy $count ngày trước';
  }

  @override
  String get offlineSendHint => 'Thiết bị đang offline';

  @override
  String get noOnlineDevicesTitle => 'Không có thiết bị online';

  @override
  String get noOnlineDevicesBody => 'Bật thiết bị kia rồi làm mới để quét lại.';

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
  String get transferConnecting => 'Đang kết nối';

  @override
  String get transferWaiting => 'Đang chờ dữ liệu';

  @override
  String get transferWaitingHint => 'Vẫn đang kết nối, chưa có dữ liệu mới.';

  @override
  String get transferSlow => 'Kết nối có vẻ chậm';

  @override
  String get sendFilesTitle => 'Gửi tệp';

  @override
  String sendTitle(String device) {
    return 'Gửi tới $device';
  }

  @override
  String get sendSubtitle => 'Xem lại nội dung trước khi gửi';

  @override
  String get destination => 'Thiết bị đích';

  @override
  String sendToDevices(int count) {
    return '$count thiết bị';
  }

  @override
  String sendingToCount(int count) {
    return 'Tới $count thiết bị';
  }

  @override
  String get addRecipient => 'Thêm thiết bị';

  @override
  String recipientLimit(int count) {
    return 'Tối đa $count thiết bị cùng lúc';
  }

  @override
  String get recipientLimitReached => 'Đã đạt giới hạn';

  @override
  String startedSessions(int started, int total) {
    return 'Đã bắt đầu $started/$total phiên';
  }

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
  String get encryptedNote => 'TLS 1.3 · Xác thực hai phía';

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
  String get earlier => 'Trước đó';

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
  String get settingsSubtitle => 'Tùy chỉnh SparkDrop cho mạng của bạn';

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
  String get reduceMotion => 'Chuyển động';

  @override
  String get reduceMotionHint => 'Dùng fade ngắn thay cho animation lớn';

  @override
  String get motionHint => 'Hiệu ứng và chuyển trang. Tắt trên máy rất yếu.';

  @override
  String get motionFull => 'Đầy đủ';

  @override
  String get motionReduced => 'Nhẹ';

  @override
  String get motionOff => 'Tắt';

  @override
  String get replayLogo => 'Phát lại hiệu ứng logo';

  @override
  String get logoAnimationHint =>
      'Bắt đầu · lặp · kết thúc — ba pha thương hiệu';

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
  String get maintenance => 'Bảo trì';

  @override
  String get resetApp => 'Đặt lại ứng dụng';

  @override
  String get resetAppHint =>
      'Xóa danh tính, thiết bị tin cậy, lịch sử và tùy chọn. SparkDrop mở lại màn hình chào mừng.';

  @override
  String get resetConfirmTitle => 'Đặt lại SparkDrop?';

  @override
  String get resetConfirmBody =>
      'Danh tính thiết bị, thiết bị tin cậy, lịch sử truyền và tùy chọn sẽ bị xóa. Tệp bạn đã lưu vào thư mục Downloads được giữ nguyên. Không thể hoàn tác.';

  @override
  String get resetConfirmAction => 'Đặt lại';

  @override
  String get uninstallApp => 'Gỡ cài đặt ứng dụng';

  @override
  String get uninstallAppHint =>
      'Xóa bản cài đặt, lối tắt và dữ liệu ứng dụng khỏi máy này.';

  @override
  String get uninstallConfirmTitle => 'Gỡ cài đặt SparkDrop?';

  @override
  String get uninstallConfirmBody =>
      'SparkDrop sẽ đóng, sau đó bản cài đặt, lối tắt và dữ liệu ứng dụng sẽ bị xóa. Tệp bạn đã lưu vào thư mục Downloads được giữ nguyên.';

  @override
  String get uninstallConfirmAction => 'Gỡ cài đặt';

  @override
  String get working => 'Đang xử lý…';

  @override
  String get diagnosticsTitle => 'Chẩn đoán';

  @override
  String get diagnosticsSubtitle => 'Kiểm tra kết nối mạng và nhật ký ứng dụng';

  @override
  String get speedTestTitle => 'Đo tốc độ';

  @override
  String get speedTestSubtitle =>
      'Đo thông lượng LAN — trên máy này hoặc giữa hai thiết bị';

  @override
  String get benchTitle => 'Kiểm tra mạng cục bộ';

  @override
  String get benchSubtitle =>
      'Đo thông lượng ngay trên máy này; không cần thiết bị thứ hai.';

  @override
  String get benchHint =>
      'Chọn đường mạng rồi chạy. Dữ liệu chỉ nằm trong RAM và không vào lịch sử.';

  @override
  String get benchTarget => 'Đường mạng';

  @override
  String get benchLoopback => 'Tự động (loopback)';

  @override
  String get benchStart => 'Chạy kiểm tra';

  @override
  String get benchAgain => 'Chạy lại';

  @override
  String get benchRunning => 'Đang đo…';

  @override
  String get benchFailed => 'Kiểm tra mạng thất bại';

  @override
  String get speedTestSection => 'Đo tới thiết bị';

  @override
  String get speedTestHint =>
      'Chọn một thiết bị rồi bấm Đo. Bài đo chỉ gửi byte thử qua TLS trong RAM — không ghi tệp lên máy nào và không vào lịch sử.';

  @override
  String speedTestPayload(String size) {
    return 'Lưu lượng thử: $size';
  }

  @override
  String get speedTestMeasure => 'Đo';

  @override
  String get speedTestAgainShort => 'Đo lại';

  @override
  String get speedTestMeasuring => 'Đang đo…';

  @override
  String get speedTestNoPeerTitle => 'Chưa có thiết bị để đo';

  @override
  String get speedTestNoPeerBody =>
      'Bài kiểm tra cục bộ ở trên vẫn chạy khi chỉ có một thiết bị. Muốn đo tới thiết bị khác, hãy bật máy kia và đợi nó xuất hiện ở tab Gần đây.';

  @override
  String get speedTestNoFiles => 'Không tạo tệp trên máy gửi hay máy nhận.';

  @override
  String speedTestRoute(String link) {
    return 'Qua $link';
  }

  @override
  String get technicalDetails => 'Chi tiết kỹ thuật';

  @override
  String get warningsTitle => 'Cảnh báo';

  @override
  String get advancedOptions => 'Tùy chọn nâng cao';

  @override
  String get sendNow => 'Gửi';

  @override
  String sendCount(int count) {
    return 'Gửi ($count)';
  }

  @override
  String get selectDevicesHint => 'Chọn một hoặc nhiều thiết bị';

  @override
  String get rawThroughput => 'Băng thông TCP thô';

  @override
  String get runTest => 'Chạy đo';

  @override
  String get networkInterfaces => 'Giao diện mạng';

  @override
  String get logs => 'Nhật ký';

  @override
  String get logsHint => 'Không ghi nội dung tệp vào nhật ký';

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
  String get pairShowCode => 'Máy này hiện mã';

  @override
  String get pairEnterCode => 'Nhập mã máy kia';

  @override
  String get pairReceiveHint =>
      'Hiện mã này trên máy kia, rồi xác nhận đúng sáu chữ số.';

  @override
  String get pairReceiveSteps =>
      'Trên máy kia chọn \"Nhập mã máy kia\", rồi nhập mã này hoặc quét QR. Quét QR trên màn hình này để ghép chỉ với một lần chạm.';

  @override
  String get pairSendSteps =>
      'Quét mã QR trên máy kia, hoặc chọn thiết bị gần đây và nhập mã 6 số đang hiện trên máy đó.';

  @override
  String get pairOr => 'hoặc';

  @override
  String get pairAction => 'Ghép đôi';

  @override
  String get pairTryAgain => 'Thử lại';

  @override
  String get pairCodeLabel => 'Mã 6 số';

  @override
  String get pairManualEntry => 'Hoặc nhập địa chỉ thủ công';

  @override
  String get pairNoNearby =>
      'Không thấy thiết bị gần đây. Hãy quét mã QR hoặc nhập địa chỉ bên dưới.';

  @override
  String get pairQrHint => 'Hoặc dán liên kết sparkdrop://.';

  @override
  String get pairScanQrAction => 'Quét mã QR';

  @override
  String get pairPasteLink => 'Dán liên kết';

  @override
  String get pairNearbyDevices => 'Thiết bị gần đây';

  @override
  String get pairNearbyHint =>
      'Chạm vào thiết bị để điền địa chỉ, sau đó nhập mã sáu số.';

  @override
  String get pairScanTitle => 'Quét QR ghép đôi';

  @override
  String get pairScanHint =>
      'Hướng camera vào mã QR đang hiển thị trên thiết bị kia.';

  @override
  String get pairLinkMissing =>
      'Bộ nhớ tạm không có liên kết ghép đôi sparkdrop://.';

  @override
  String get pairQrInvalid => 'Đây không phải mã QR ghép đôi của SparkDrop.';

  @override
  String get pairNeedTarget =>
      'Nhập địa chỉ hoặc quét mã QR trên thiết bị kia.';

  @override
  String get pairPinInvalid => 'Mã phải có 6 chữ số.';

  @override
  String get pairCameraUnavailable =>
      'Thiết bị này không quét được camera. Hãy dán liên kết QR.';

  @override
  String get oneOffSendHint => 'Chưa ghép đôi — máy nhận sẽ hỏi chấp nhận.';

  @override
  String pairSuccess(String name) {
    return 'Đã ghép đôi với $name';
  }

  @override
  String get pairSasTitle => 'Xác nhận mã';

  @override
  String get pairSasBody => 'Hai máy phải hiện cùng một dãy sáu chữ số.';

  @override
  String get pairPeer => 'Thiết bị';

  @override
  String get pairFailed => 'Ghép đôi thất bại';

  @override
  String get pairPinTitle => 'Mã ghép đôi';

  @override
  String get pairWaiting => 'Đang chờ thiết bị kia…';

  @override
  String get pairAddress => 'Địa chỉ';

  @override
  String get pairAddressHint =>
      'IPv4, IPv6 hoặc host:port · mặc định cổng 47200';

  @override
  String get pairReject => 'Từ chối';

  @override
  String get pairDeviceFound => 'Đã tìm thấy thiết bị';

  @override
  String get noDevicesTitle => 'Chưa có thiết bị';

  @override
  String get noDevicesBody => 'Hãy chắc hai máy đang ở cùng một mạng.';

  @override
  String get accept => 'Nhận';

  @override
  String offerBody(String name, int count, String size) {
    return '$name · $count mục · $size';
  }

  @override
  String offerFromBody(String peer, String name, int count, String size) {
    return '$peer · $name · $count mục · $size';
  }

  @override
  String get incomingTitle => 'Có bản gửi đến';

  @override
  String incomingFrom(String name) {
    return 'Từ $name';
  }

  @override
  String incomingItems(int count, String size) {
    return '$count mục · $size';
  }

  @override
  String get savedTo => 'Lưu vào';

  @override
  String get conflictPolicy => 'Khi trùng tên';

  @override
  String get conflictRename => 'Giữ cả hai';

  @override
  String get conflictOverwrite => 'Ghi đè';

  @override
  String get conflictSkip => 'Bỏ qua';

  @override
  String get scanningFiles => 'Đang quét tệp từ máy gửi…';

  @override
  String get reject => 'Từ chối';

  @override
  String get desktopSection => 'Máy tính';

  @override
  String get systemSection => 'Hệ thống';

  @override
  String get notifications => 'Thông báo';

  @override
  String get notificationsHint =>
      'Hiện thông báo hệ thống khi bắt đầu hoặc xong truyền';

  @override
  String get notifyOffers => 'Lời mời nhận';

  @override
  String get notifyOffersHint => 'Báo khi thiết bị khác muốn gửi tệp';

  @override
  String get notifyResults => 'Hoàn tất và lỗi';

  @override
  String get notifyResultsHint => 'Báo khi một phiên truyền xong hoặc thất bại';

  @override
  String get notifyOnlyBackground => 'Chỉ khi chạy nền';

  @override
  String get notifyOnlyBackgroundHint =>
      'Im lặng khi cửa sổ SparkDrop đang được chọn';

  @override
  String get minimizeToTray => 'Chạy trong khay hệ thống';

  @override
  String get minimizeToTrayHint => 'Đóng cửa sổ vẫn giữ SparkDrop trong khay';

  @override
  String get trayOpen => 'Mở SparkDrop';

  @override
  String get trayQuit => 'Thoát SparkDrop';

  @override
  String get filesTitle => 'Tệp';

  @override
  String get fileStatusPending => 'đang chờ';

  @override
  String get fileStatusCompleted => 'xong';

  @override
  String get fileStatusSkipped => 'bỏ qua';

  @override
  String get fileStatusFailed => 'lỗi';

  @override
  String get resumeTransfer => 'Tiếp tục';

  @override
  String get resumeStarted => 'Đang tiếp tục truyền';

  @override
  String get resumeNeedsPeer =>
      'Thiết bị kia phải trực tuyến để tiếp tục phiên này.';

  @override
  String get noticeResumeRestarted =>
      'Thiết bị kia không còn dữ liệu của phiên này nên đã gửi lại từ đầu.';

  @override
  String get saveToDownloads => 'Lưu vào Downloads';

  @override
  String saveToDownloadsDone(int count) {
    return 'Đã lưu $count tệp vào Downloads';
  }

  @override
  String get saveToDownloadsFailed => 'Không lưu được tệp nào vào Downloads.';

  @override
  String get openLocation => 'Mở vị trí';

  @override
  String get openLocationFailed => 'Không mở được vị trí đã lưu.';

  @override
  String get receiveFolderUnavailable =>
      'Thiết bị này không có trình chọn thư mục. SparkDrop dùng Downloads/SparkDrop.';

  @override
  String receivePublishPending(int count) {
    return '$count mục đã nhận vẫn đang ở bộ nhớ ứng dụng, chưa nằm trong thư mục hiển thị.';
  }

  @override
  String get receivePublishFailedTitle =>
      'Tệp đã nhận chưa được lưu ra thư mục hiển thị';

  @override
  String get receivePublishPermissionHint =>
      'Cần quyền lưu trữ hoặc một thư mục nhận để chép tệp ra khỏi bộ nhớ ứng dụng.';

  @override
  String get receivePublishFailedHint =>
      'SparkDrop sẽ tiếp tục thử lại. Chọn thư mục nhận để lưu ngay.';

  @override
  String get receivePublishFolderLost =>
      'Thư mục nhận đã chọn không còn truy cập được. Hãy chọn lại thư mục.';

  @override
  String get speedTestNoPeer => 'Hãy ghép đôi và bật thiết bị kia trước.';

  @override
  String get speedTestRunning => 'Đang đo…';

  @override
  String speedTestResult(String speed, int elapsed) {
    return '$speed trong $elapsed ms';
  }

  @override
  String get speedTestFailed => 'Đo tốc độ thất bại';

  @override
  String get currentSpeed => 'Tốc độ hiện tại';

  @override
  String get peakSpeed => 'Đỉnh';

  @override
  String get sendingSpeed => 'Đang gửi';

  @override
  String get receivingSpeed => 'Đang nhận';

  @override
  String activeSessions(int count) {
    return '$count phiên đang chạy';
  }

  @override
  String get noActiveTransfer => 'Đang chờ dữ liệu';

  @override
  String get measureLink => 'Đo đường truyền';

  @override
  String get probeTitle => 'Đo đường truyền';

  @override
  String get probeBody =>
      'Đo thông lượng TLS thực tế giữa máy này và thiết bị kia. Phép đo không xuất hiện trong lịch sử.';

  @override
  String get probeStart => 'Bắt đầu đo';

  @override
  String get probeAgain => 'Đo lại';

  @override
  String get probeBusy => 'Đang có phép đo khác chạy';

  @override
  String get probeSize => 'Dữ liệu đo';

  @override
  String probeSending(String size) {
    return 'Đang gửi $size qua TLS 1.3…';
  }

  @override
  String get probeNotRun => 'Chưa đo thiết bị này';

  @override
  String get probeFailed => 'Đo đường truyền thất bại';

  @override
  String logsExported(String path) {
    return 'Đã lưu chẩn đoán vào $path';
  }

  @override
  String get logsExportPermissionDenied =>
      'Chưa lưu được chẩn đoán: cần quyền lưu trữ. Hãy cho phép quyền hoặc chọn thư mục nhận rồi thử lại.';

  @override
  String logsExportFailed(String error) {
    return 'Không lưu được chẩn đoán: $error';
  }

  @override
  String get noWarnings => 'Không có cảnh báo.';

  @override
  String get interfacesHint => 'Địa chỉ thiết bị khác có thể kết nối tới';

  @override
  String get port => 'Cổng';

  @override
  String get portHint => 'Cổng lắng nghe khi truyền (1024–65535)';

  @override
  String get portRestart => 'Đã lưu cổng — khởi động lại SparkDrop để áp dụng';

  @override
  String get portInvalid => 'Nhập cổng trong khoảng 1024 đến 65535';

  @override
  String get welcomeTitle => 'Chào mừng đến với SparkDrop';

  @override
  String get welcomeBody =>
      'Truyền tệp trực tiếp giữa các thiết bị trong mạng nội bộ. Không máy chủ, không tài khoản, không giới hạn dung lượng.';

  @override
  String get welcomeSetup => 'Thiết lập nhanh';

  @override
  String get welcomeSetupBody =>
      'Chọn ngôn ngữ và giao diện bạn muốn dùng. Có thể thay đổi bất cứ lúc nào trong Cài đặt.';

  @override
  String get welcomeLanguage => 'Ngôn ngữ';

  @override
  String get welcomeTheme => 'Giao diện';

  @override
  String get welcomeFolder => 'Thư mục cài đặt';

  @override
  String get welcomeFolderHint =>
      'SparkDrop được cài tại thư mục này và mở từ lối tắt trên Desktop.';

  @override
  String get welcomeChooseFolder => 'Chọn thư mục';

  @override
  String get welcomeReceiveFolder => 'Thư mục nhận tệp';

  @override
  String get welcomeReceiveFolderHint =>
      'Tệp nhận xong sẽ được lưu vào thư mục này. Mặc định là Downloads/SparkDrop để mọi ứng dụng quản lý tệp đều thấy.';

  @override
  String get welcomeShortcut => 'Tạo lối tắt trên Desktop';

  @override
  String get welcomeShortcutHint => 'Thêm lối tắt SparkDrop trên Desktop.';

  @override
  String get welcomeStart => 'Bắt đầu';

  @override
  String get welcomeSkip => 'Để sau';

  @override
  String get welcomeInstalling => 'Đang cài đặt…';

  @override
  String welcomeInstallFailed(String error) {
    return 'Không thể cài đặt: $error';
  }

  @override
  String get welcomeShortcutFailed =>
      'Đã lưu thiết lập nhưng chưa tạo được lối tắt Desktop.';

  @override
  String get welcomeFeatureLocal => 'Không qua cloud';

  @override
  String get welcomeFeatureEncrypted => 'Mã hóa TLS 1.3';

  @override
  String get welcomeFeatureFast => 'Tốc độ mạng LAN';

  @override
  String get textPath => 'Text';

  @override
  String get pastePath => 'Paste';

  @override
  String get textPathTitle => 'Nhập đường dẫn';

  @override
  String get pasteEmpty => 'Clipboard không có đường dẫn tệp.';

  @override
  String get pastePathTitle => 'Dán đường dẫn';

  @override
  String get pastePathHint => 'Dán đường dẫn tệp hoặc thư mục';

  @override
  String get pastePathHelp =>
      'Mỗi dòng một đường dẫn. Có thể dán nhiều đường dẫn trong dấu ngoặc kép.';

  @override
  String get pasteFromClipboard => 'Dán';

  @override
  String get addPath => 'Thêm';

  @override
  String get createShortcut => 'Tạo lối tắt Desktop';

  @override
  String get shortcutCreated => 'Đã tạo lối tắt SparkDrop trên Desktop.';

  @override
  String get shortcutFailed => 'Không tạo được lối tắt Desktop.';

  @override
  String get connectionCenter => 'Trung tâm kết nối';

  @override
  String get connectionCenterSubtitle =>
      'Đường mạng đang có và lộ trình tới từng thiết bị';

  @override
  String get connectionLinks => 'Đường đang có';

  @override
  String get connectionLinksHint =>
      'Chia sẻ qua Wi-Fi, Ethernet, USB, hotspot hoặc Wi-Fi Direct';

  @override
  String get connectionPeers => 'Đường tới thiết bị';

  @override
  String get connectionPeersHint =>
      'Đề xuất dựa trên tốc độ, độ ổn định và độ trễ đo được';

  @override
  String get connectionNoLinks => 'Chưa có đường nào';

  @override
  String get connectionNoLinksBody =>
      'Bật Wi-Fi, cắm cáp Ethernet hoặc bật hotspot rồi làm mới.';

  @override
  String get connectionNoPeers => 'Chưa có thiết bị';

  @override
  String get connectionNoPeersBody =>
      'Ghép đôi hoặc nhập IP thủ công để thấy đường tới thiết bị.';

  @override
  String get connectionActions => 'Hành động';

  @override
  String get connectionShareVia => 'Chia sẻ qua đường này';

  @override
  String get connectionOpenSettings => 'Mở cài đặt mạng';

  @override
  String get connectionRefreshLinks => 'Làm mới đường';

  @override
  String get connectionManualIp => 'Nhập IP / Quét QR';

  @override
  String get connectionLinkEmpty => 'Chưa có đường';

  @override
  String get openHotspotSettings => 'Bật hotspot';

  @override
  String get openWifiSettings => 'Mở Wi-Fi';

  @override
  String get usbHint => 'Bật USB tethering trên điện thoại rồi cắm cáp.';

  @override
  String get hotspotHint =>
      'App không tự bật hotspot; mở cài đặt hệ thống để bật.';

  @override
  String get wifiDirectTitle => 'Wi-Fi Direct';

  @override
  String get wifiDirectCreate => 'Tạo nhóm';

  @override
  String get wifiDirectJoin => 'Tìm & tham gia';

  @override
  String get wifiDirectLeave => 'Rời nhóm';

  @override
  String get wifiDirectScanning => 'Đang tìm nhóm Wi-Fi Direct…';

  @override
  String get wifiDirectNoPeers => 'Không thấy thiết bị Wi-Fi Direct nào';

  @override
  String get wifiDirectOwner => 'Máy phát nhóm';

  @override
  String get wifiDirectClient => 'Máy tham gia';

  @override
  String wifiDirectGroupReady(String address) {
    return 'Nhóm đã sẵn sàng tại $address';
  }

  @override
  String get wifiDirectUnsupported => 'Wi-Fi Direct chỉ hỗ trợ trên Android';

  @override
  String get wifiDirectPermission =>
      'Hãy cấp quyền thiết bị lân cận rồi thử lại.';

  @override
  String wifiDirectError(String error) {
    return 'Wi-Fi Direct gặp lỗi: $error';
  }

  @override
  String get routeAuto => 'Tự động';

  @override
  String get routeChange => 'Đổi đường';

  @override
  String get routePin => 'Ghim đường này';

  @override
  String get routePinned => 'Đã ghim';

  @override
  String get routeUnpin => 'Bỏ ghim';

  @override
  String get routeUseAnyway => 'Vẫn dùng';

  @override
  String get routeProbeAgain => 'Đo lại đường';

  @override
  String get routeAutoHint => 'SparkDrop tự chọn đường nhanh và ổn định nhất';

  @override
  String get routePinHint =>
      'Ghim một đường cho thiết bị này; bỏ ghim để quay lại tự động.';

  @override
  String routePickerTitle(String name) {
    return 'Chọn đường tới $name';
  }

  @override
  String get recommendBest => 'Nhanh nhất và ổn định nhất';

  @override
  String recommendFastest(int count, String speed) {
    return 'Nhanh nhất trong $count đường · $speed';
  }

  @override
  String recommendStable(int ok, int total, int rtt) {
    return '$ok/$total lần ổn định · RTT $rtt ms';
  }

  @override
  String get recommendOverall => 'Cân bằng tốc độ và độ ổn định';

  @override
  String get recommendColdStart => 'Tạm tính theo loại kết nối, chưa đủ số đo';

  @override
  String recommendSlower(String factor) {
    return 'Chậm hơn đề xuất khoảng $factor×';
  }

  @override
  String get recommendUnreachable => 'Không kết nối được ở lần thử gần nhất';

  @override
  String get recommendPinned => 'Bạn đã chọn đường này';

  @override
  String get labelFastest => 'Nhanh nhất';

  @override
  String get labelStable => 'Ổn định nhất';

  @override
  String failoverSwitched(String link) {
    return 'Đã chuyển sang $link';
  }

  @override
  String get failoverNoRoute => 'Không còn đường nào để chuyển';

  @override
  String get linkWifi => 'Wi-Fi';

  @override
  String get linkEthernet => 'Ethernet';

  @override
  String get linkUsb => 'USB';

  @override
  String get linkHotspot => 'Hotspot';

  @override
  String get linkWifiDirect => 'Wi-Fi Direct';

  @override
  String get linkManual => 'Thủ công';

  @override
  String get linkUnknown => 'Không rõ';

  @override
  String get linkNoMeasurement => 'Chưa đo';

  @override
  String linkMeasured(String mbps, int rtt) {
    return '$mbps MB/s · RTT $rtt ms';
  }

  @override
  String get linkSpeed => 'Tốc độ liên kết';

  @override
  String get linkInfoHint =>
      'SSID, băng tần, kênh và tốc độ liên kết do hệ điều hành báo';

  @override
  String get transferProfile => 'Hồ sơ truyền';

  @override
  String get profileAuto => 'Tự động';

  @override
  String get profileWeakWifi => 'Wi-Fi yếu';

  @override
  String get profileFastLan => 'LAN nhanh';

  @override
  String get profileCustom => 'Tùy chỉnh';

  @override
  String get profileHint =>
      'Tự động thích nghi; Wi-Fi yếu dùng ít luồng; LAN nhanh dùng 8 luồng.';

  @override
  String get autoSelectRoutes => 'Tự chọn đường';

  @override
  String get autoSelectRoutesHint =>
      'Chọn đường nhanh và ổn định nhất; có thể ghi đè theo từng thiết bị';

  @override
  String get diagnosticsSparkline => '60 giây gần nhất';

  @override
  String get conversationNote => 'Tin nhắn được lưu trên máy này · TLS 1.3';

  @override
  String get conversations => 'Hội thoại';

  @override
  String get endSession => 'Kết thúc phiên';

  @override
  String get endSessionTitle => 'Kết thúc phiên này?';

  @override
  String get endSessionBody =>
      'Các phiên đang truyền sẽ bị huỷ, lời mời nhận bị từ chối và lịch sử trò chuyện trên máy này sẽ bị xoá.';

  @override
  String get endSessionAction => 'Kết thúc & xoá';

  @override
  String get sessionCleared => 'Đã kết thúc và xoá phiên';

  @override
  String get noConversationTitle => 'Chưa có thiết bị nào gần đây';

  @override
  String get noConversationBody =>
      'Ghép đôi thiết bị hoặc bật SparkDrop trên máy khác cùng mạng.';

  @override
  String get noMessagesTitle => 'Bắt đầu hội thoại';

  @override
  String get noMessagesBody =>
      'Nhắn tin hoặc gửi tệp như ứng dụng chat. Thiết bị kia chỉ nhận tệp khi đồng ý, hoặc tự động nếu là thiết bị tin cậy.';

  @override
  String composerHint(String name) {
    return 'Nhắn tin cho $name…';
  }

  @override
  String composerOffline(String name) {
    return '$name đang ngoại tuyến';
  }

  @override
  String get pairToChatTitle => 'Ghép đôi để trò chuyện';

  @override
  String pairToChatBody(String name) {
    return 'Trò chuyện yêu cầu ghép đôi. Bạn vẫn có thể gửi tệp tới $name mà không cần ghép đôi — máy nhận sẽ hỏi chấp nhận. Ghép đôi bằng mã PIN hoặc QR để bật trò chuyện.';
  }

  @override
  String get pairNow => 'Ghép đôi ngay';

  @override
  String get unpairedLabel => 'Chưa ghép đôi';

  @override
  String get sendAction => 'Gửi';

  @override
  String get messageSending => 'Đang gửi…';

  @override
  String get messageDelivered => 'Đã gửi';

  @override
  String get messageFailedSend => 'Gửi lỗi';

  @override
  String get retryAction => 'Thử lại';

  @override
  String get deleteMessage => 'Xoá tin nhắn';

  @override
  String get youLabel => 'Bạn';

  @override
  String previewOutgoing(String text) {
    return 'Bạn: $text';
  }

  @override
  String get attachmentKindImage => 'Ảnh';

  @override
  String get attachmentKindVideo => 'Video';

  @override
  String get attachmentKindAudio => 'Âm thanh';

  @override
  String get attachmentKindFile => 'Tệp';

  @override
  String unreadMessages(int count) {
    return '$count tin nhắn chưa đọc';
  }

  @override
  String get chooseFilesAction => 'Tệp';

  @override
  String get chooseFolderAction => 'Thư mục';

  @override
  String get enterPathAction => 'Đường dẫn';

  @override
  String get pastePathAction => 'Dán đường dẫn';

  @override
  String get incomingRequest => 'Muốn gửi tệp';

  @override
  String get waitingConsent => 'Đang chờ bạn đồng ý';

  @override
  String get receivingAuto => 'Tự động nhận · thiết bị tin cậy';

  @override
  String get trustedAutoHint =>
      'Thiết bị tin cậy có bật tự động nhận sẽ nhận mà không cần hỏi.';

  @override
  String get sessionActive => 'Đang hoạt động';

  @override
  String get messageSentTitle => 'Đã gửi';

  @override
  String get messageReceivedTitle => 'Đã nhận';

  @override
  String get messageFailedTitle => 'Thất bại';

  @override
  String filesCount(int count) {
    return '$count tệp';
  }

  @override
  String sendTo(String name) {
    return 'Gửi cho $name';
  }

  @override
  String get historyRowHint => 'Các phiên gần đây được lưu trên node';

  @override
  String get devicesRowHint => 'Ghép đôi, xoá hoặc xem thiết bị đã biết';

  @override
  String get connectionRowHint =>
      'Kết nối nội bộ, Wi-Fi Direct và ghép thủ công';

  @override
  String get openSettings => 'Mở cài đặt';

  @override
  String get noActivityPreview => 'Chưa có tin nhắn';

  @override
  String get activeNow => 'Đang truyền';

  @override
  String offersWaiting(int count) {
    return '$count lời mời';
  }

  @override
  String get tabHome => 'SparkDrop';

  @override
  String get tabDevices => 'Thiết bị';

  @override
  String get tabSettings => 'Cài đặt';

  @override
  String get devicesSegmentDevices => 'Thiết bị';

  @override
  String get devicesSegmentMedia => 'Đa phương tiện';

  @override
  String get homeTitle => 'SparkDrop';

  @override
  String homeGreetingMorning(String name) {
    return 'Chào buổi sáng, $name';
  }

  @override
  String homeGreetingNoon(String name) {
    return 'Chào buổi trưa, $name';
  }

  @override
  String homeGreetingAfternoon(String name) {
    return 'Chào buổi chiều, $name';
  }

  @override
  String homeGreetingEvening(String name) {
    return 'Chào buổi tối, $name';
  }

  @override
  String get homeLead => 'Máy này, việc đang chạy và những gì bạn đã nhận.';

  @override
  String homeStatusOnline(int count) {
    return '$count trực tuyến';
  }

  @override
  String get homeStatusReady => 'Sẵn sàng nhận tệp';

  @override
  String get homeReceiveFolder => 'Đang lưu vào';

  @override
  String get homeSendAction => 'Gửi tệp';

  @override
  String get homePairAction => 'Ghép đôi';

  @override
  String get homeOpenFolder => 'Mở thư mục';

  @override
  String get homeActiveSection => 'Đang diễn ra';

  @override
  String get homeDevicesSection => 'Thiết bị';

  @override
  String get homeSeeAll => 'Xem tất cả';

  @override
  String get homeNoPeers =>
      'Chưa có thiết bị. Ghép đôi hoặc mở SparkDrop trên máy khác.';

  @override
  String get homeRecentMediaSection => 'Nhận gần đây';

  @override
  String get homeRecentMediaHint => 'Mỗi tệp đã lưu được kiểm tra lại trên đĩa';

  @override
  String get homeDevicePickerTitle => 'Gửi tới';

  @override
  String get mediaTitle => 'Đa phương tiện đã nhận';

  @override
  String get mediaSubtitle => 'Đã lưu vào đĩa, kiểm tra trực tiếp';

  @override
  String get mediaEmptyTitle => 'Chưa nhận được gì';

  @override
  String get mediaEmptyBody =>
      'Các phiên bạn nhận sẽ hiện ở đây kèm thư mục đã lưu.';

  @override
  String get mediaIssuesTitle => 'Một số tệp đã bị xoá hoặc thay đổi';

  @override
  String mediaIssuesBody(int missing, int changed) {
    return '$missing tệp bị xoá · $changed tệp thay đổi';
  }

  @override
  String get mediaSavedTo => 'Đã lưu vào';

  @override
  String get mediaOpen => 'Mở';

  @override
  String get mediaReveal => 'Mở thư mục';

  @override
  String get mediaRemove => 'Xoá';

  @override
  String get mediaRemoveTitle => 'Xoá mục này?';

  @override
  String get mediaRemoveBody =>
      'Chỉ xoá bản ghi lịch sử. Tệp vẫn còn trên máy.';

  @override
  String get mediaRemoved => 'Đã xoá khỏi danh sách';

  @override
  String get mediaStatusOk => 'Còn nguyên';

  @override
  String get mediaStatusMissing => 'Đã xoá';

  @override
  String get mediaStatusModified => 'Đã thay đổi';

  @override
  String get mediaStatusUnknown => 'Chưa xác minh';

  @override
  String mediaReceivedAt(String when) {
    return 'Nhận $when';
  }

  @override
  String get mediaAllItemsOk => 'Mọi tệp vẫn khớp với lúc nhận';

  @override
  String get mediaItemMissing => 'Đã bị xoá khỏi đĩa';

  @override
  String get mediaItemModified => 'Kích thước hoặc ngày đã đổi';

  @override
  String get mediaItemUnknown => 'Nhận trước khi có kiểm tra tệp';

  @override
  String get trustedTitle => 'Thiết bị tin cậy';

  @override
  String get watchNow => 'Hiện tại';

  @override
  String get languageVietnamese => 'Tiếng Việt';

  @override
  String get languageEnglish => 'English';
}
