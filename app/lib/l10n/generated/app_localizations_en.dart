// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'SparkDrop';

  @override
  String get tagline => 'Fast · Private · Local';

  @override
  String get navNearby => 'Nearby';

  @override
  String get navTransfers => 'Transfers';

  @override
  String get navHistory => 'History';

  @override
  String get navDevices => 'Devices';

  @override
  String get navSettings => 'Settings';

  @override
  String get greeting => 'Good evening';

  @override
  String homeSubtitle(String network) {
    return 'Your computer is on $network';
  }

  @override
  String get networkScanning => 'Looking for devices…';

  @override
  String get networkOnline => 'Network online';

  @override
  String get nearbyTitle => 'Nearby devices';

  @override
  String nearbyCount(int count) {
    return '$count devices nearby';
  }

  @override
  String get refresh => 'Refresh';

  @override
  String get trusted => 'Trusted';

  @override
  String get newDevice => 'New';

  @override
  String get send => 'Send';

  @override
  String get cancel => 'Cancel';

  @override
  String get pause => 'Pause';

  @override
  String get resume => 'Resume';

  @override
  String get dropTitle => 'Drop files to send';

  @override
  String get dropSubtitle => 'or choose something from this device';

  @override
  String get chooseFiles => 'Choose files';

  @override
  String get chooseFolder => 'Choose folder';

  @override
  String get manualConnect => 'Manual connect';

  @override
  String get radarScanning => 'Scanning your network';

  @override
  String radarFound(int count) {
    return '$count reachable';
  }

  @override
  String get activeTransfers => 'Active transfers';

  @override
  String get viewAll => 'View all';

  @override
  String get completed => 'Completed';

  @override
  String get verifying => 'Verifying';

  @override
  String get paused => 'Paused';

  @override
  String get failed => 'Failed';

  @override
  String get eta => 'ETA';

  @override
  String sendTitle(String device) {
    return 'Send to $device';
  }

  @override
  String get sendSubtitle => 'Review what you are about to send';

  @override
  String get destination => 'Destination';

  @override
  String get transferOptions => 'Transfer options';

  @override
  String get totalSize => 'Total size';

  @override
  String itemsCount(int count) {
    return '$count items';
  }

  @override
  String get startTransfer => 'Start transfer';

  @override
  String get addMore => 'Add more';

  @override
  String get encryptedNote => 'End-to-end encrypted · TLS 1.3';

  @override
  String get transfersTitle => 'Transfers';

  @override
  String get transfersSubtitle => 'Everything moving right now';

  @override
  String get activeSection => 'In progress';

  @override
  String get completedSection => 'Recently completed';

  @override
  String get noTransfersTitle => 'Nothing is moving';

  @override
  String get noTransfersBody =>
      'Start a transfer from Nearby and it will show up here.';

  @override
  String get historyTitle => 'History';

  @override
  String get historySubtitle => 'A record of every session';

  @override
  String get filterAll => 'All';

  @override
  String get filterSent => 'Sent';

  @override
  String get filterReceived => 'Received';

  @override
  String get filterIncomplete => 'Incomplete';

  @override
  String get today => 'Today';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get earlier => 'Earlier';

  @override
  String get noHistoryTitle => 'No history yet';

  @override
  String get noHistoryBody =>
      'Completed and interrupted transfers appear here.';

  @override
  String get devicesTitle => 'Devices';

  @override
  String get devicesSubtitle => 'People and machines you can reach';

  @override
  String get trustedDevices => 'Trusted devices';

  @override
  String get seenRecently => 'Seen recently';

  @override
  String get pairDevice => 'Pair a device';

  @override
  String get fingerprint => 'Fingerprint';

  @override
  String get lastSeen => 'Last seen';

  @override
  String get forgetDevice => 'Forget device';

  @override
  String get pairTitle => 'Pair a new device';

  @override
  String get pairBody => 'Enter the six-digit code shown on the other device.';

  @override
  String get pairConfirm => 'Confirm';

  @override
  String get pairScanQr => 'Scan QR instead';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSubtitle => 'Tune SparkDrop to your network';

  @override
  String get general => 'General';

  @override
  String get deviceName => 'Device name';

  @override
  String get language => 'Language';

  @override
  String get appearance => 'Appearance';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get reduceMotion => 'Reduce motion';

  @override
  String get reduceMotionHint => 'Use short fades instead of large animations';

  @override
  String get transferSettings => 'Transfer';

  @override
  String get downloadFolder => 'Download folder';

  @override
  String get autoAccept => 'Auto-accept from trusted devices';

  @override
  String get autoAcceptHint => 'Only devices you have paired with';

  @override
  String get maxThreads => 'Maximum connections';

  @override
  String get security => 'Security';

  @override
  String get diagnostics => 'Diagnostics';

  @override
  String get exportLogs => 'Export logs';

  @override
  String get about => 'About';

  @override
  String get version => 'Version';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get diagnosticsSubtitle => 'Measure the link before you blame the app';

  @override
  String get rawThroughput => 'Raw TCP throughput';

  @override
  String get runTest => 'Run test';

  @override
  String get networkInterfaces => 'Network interfaces';

  @override
  String get logs => 'Logs';

  @override
  String get logsHint => 'No file contents are ever written to logs';

  @override
  String get commonDone => 'Done';

  @override
  String get commonClose => 'Close';

  @override
  String get commonBack => 'Back';

  @override
  String get compress => 'Compress when it helps';

  @override
  String get compressHint => 'Skips formats that are already compressed';

  @override
  String get verify => 'Verify after transfer';

  @override
  String get verifyHint => 'Re-hash every file before marking it complete';

  @override
  String get keepMetadata => 'Keep modified time';

  @override
  String get readyToSend => 'Ready to send';

  @override
  String get pairShowCode => 'Show my code';

  @override
  String get pairEnterCode => 'Enter their code';

  @override
  String get pairReceiveHint =>
      'Show this code on the other device, then confirm the same digits.';

  @override
  String get pairQrHint => 'Or paste a sparkdrop:// pair link.';

  @override
  String pairSuccess(String name) {
    return 'Paired with $name';
  }

  @override
  String get pairSasTitle => 'Confirm the code';

  @override
  String get pairSasBody => 'Both devices must show the same six digits.';

  @override
  String get pairPeer => 'Peer';

  @override
  String get pairFailed => 'Pairing failed';

  @override
  String get pairPinTitle => 'Pairing code';

  @override
  String get pairWaiting => 'Waiting for the other device…';

  @override
  String get pairAddress => 'Address';

  @override
  String get pairReject => 'Reject';

  @override
  String get pairDeviceFound => 'Device found';

  @override
  String get noDevicesTitle => 'No devices yet';

  @override
  String get noDevicesBody => 'Make sure both devices are on the same network.';

  @override
  String get accept => 'Accept';

  @override
  String offerBody(String name, int count, String size) {
    return '$name · $count items · $size';
  }

  @override
  String get incomingTitle => 'Incoming transfer';

  @override
  String incomingItems(int count, String size) {
    return '$count items · $size';
  }

  @override
  String get savedTo => 'Save to';

  @override
  String get conflictPolicy => 'Name conflicts';

  @override
  String get conflictRename => 'Keep both';

  @override
  String get conflictOverwrite => 'Replace';

  @override
  String get conflictSkip => 'Skip';

  @override
  String get scanningFiles => 'Still scanning the sender\'s files…';

  @override
  String get reject => 'Reject';

  @override
  String get desktopSection => 'Desktop';

  @override
  String get notifications => 'Notifications';

  @override
  String get notificationsHint =>
      'Show a system notification when transfers start or finish';

  @override
  String get minimizeToTray => 'Keep running in the tray';

  @override
  String get minimizeToTrayHint =>
      'Closing the window keeps SparkDrop in the system tray';

  @override
  String get trayOpen => 'Open SparkDrop';

  @override
  String get trayQuit => 'Quit SparkDrop';

  @override
  String get filesTitle => 'Files';

  @override
  String get fileStatusPending => 'waiting';

  @override
  String get fileStatusCompleted => 'done';

  @override
  String get fileStatusSkipped => 'skipped';

  @override
  String get fileStatusFailed => 'failed';

  @override
  String get resumeTransfer => 'Continue';

  @override
  String get resumeStarted => 'Continuing the transfer';

  @override
  String get resumeNeedsPeer =>
      'The other device must be online to continue this transfer.';

  @override
  String get saveToDownloads => 'Save to Downloads';

  @override
  String saveToDownloadsDone(int count) {
    return 'Saved $count files to Downloads';
  }

  @override
  String get saveToDownloadsFailed => 'Nothing could be saved to Downloads.';

  @override
  String get speedTestNoPeer =>
      'Pair a device and make sure it is online first.';

  @override
  String get speedTestRunning => 'Measuring…';

  @override
  String speedTestResult(String speed, int elapsed) {
    return '$speed over $elapsed ms';
  }

  @override
  String get speedTestFailed => 'Speed test failed';

  @override
  String logsExported(String path) {
    return 'Diagnostics saved to $path';
  }

  @override
  String get noWarnings => 'No warnings recorded.';

  @override
  String get interfacesHint => 'Addresses other devices can reach';

  @override
  String get port => 'Port';

  @override
  String get portHint => 'Listening port for transfers (1024–65535)';

  @override
  String get portRestart => 'Port saved — restart SparkDrop to apply';

  @override
  String get portInvalid => 'Enter a port between 1024 and 65535';

  @override
  String get welcomeTitle => 'Welcome to SparkDrop';

  @override
  String get welcomeBody =>
      'Send files directly between devices on your local network — no cloud, no account, no size limit.';

  @override
  String get welcomeSetup => 'First-time setup';

  @override
  String get welcomeSetupBody =>
      'Pick a few options, then start sending files on your local network.';

  @override
  String get welcomeLanguage => 'Language';

  @override
  String get welcomeTheme => 'Theme';

  @override
  String get welcomeFolder => 'Install folder';

  @override
  String get welcomeFolderHint =>
      'The app is copied here so the Desktop shortcut opens instantly.';

  @override
  String get welcomeChooseFolder => 'Choose folder';

  @override
  String get welcomeShortcut => 'Create a Desktop shortcut';

  @override
  String get welcomeShortcutHint => 'Open SparkDrop from your main screen';

  @override
  String get welcomeStart => 'Get started';

  @override
  String get welcomeSkip => 'Skip';

  @override
  String get welcomeInstalling => 'Installing…';

  @override
  String welcomeInstallFailed(String error) {
    return 'Could not install: $error';
  }

  @override
  String get welcomeShortcutFailed =>
      'Settings saved, but the Desktop shortcut could not be created.';

  @override
  String get welcomeFeatureLocal => 'No cloud';

  @override
  String get welcomeFeatureEncrypted => 'TLS 1.3 encrypted';

  @override
  String get welcomeFeatureFast => 'LAN speed';

  @override
  String get pastePathTitle => 'Paste a path';

  @override
  String get pastePathHint => 'Paste a file or folder path';

  @override
  String get pastePathHelp =>
      'One path per line. You can paste several quoted paths at once.';

  @override
  String get pasteFromClipboard => 'Paste';

  @override
  String get addPath => 'Add';

  @override
  String get createShortcut => 'Create Desktop shortcut';

  @override
  String get shortcutCreated => 'SparkDrop shortcut created on the Desktop.';

  @override
  String get shortcutFailed => 'Could not create the Desktop shortcut.';
}
