// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get notifyStarted => 'Transfer started';

  @override
  String get notifyStartedHint => 'Notify when a transfer starts moving data';

  @override
  String get notifyPairing => 'Pairing requests';

  @override
  String get notifyPairingHint =>
      'Notify when a device needs the pairing code confirmed';

  @override
  String get notifyChat => 'New messages';

  @override
  String get notifyChatHint =>
      'Notify when a paired device sends a message or file';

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
  String get homeReady => 'Ready to receive files';

  @override
  String get quickSendTitle => 'Send to a device';

  @override
  String get quickSendHint => 'Tap a device to send right away.';

  @override
  String get quickSendOptions => 'More options…';

  @override
  String get quickSendEmpty =>
      'No device is online. Turn the other device on and try again.';

  @override
  String get alertSentDone => 'Transfer sent';

  @override
  String get alertReceivedDone => 'Transfer received';

  @override
  String get alertFailed => 'Transfer failed';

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
  String get online => 'Online';

  @override
  String get offline => 'Offline';

  @override
  String get onlineDevices => 'Online now';

  @override
  String get knownDevices => 'Known devices';

  @override
  String devicesOnlineCount(int online, int offline) {
    return '$online online · $offline offline';
  }

  @override
  String get lastSeenJustNow => 'Seen just now';

  @override
  String lastSeenMinutes(int count) {
    return 'Seen $count min ago';
  }

  @override
  String lastSeenHours(int count) {
    return 'Seen $count h ago';
  }

  @override
  String lastSeenDays(int count) {
    return 'Seen $count d ago';
  }

  @override
  String get offlineSendHint => 'This device is offline';

  @override
  String get noOnlineDevicesTitle => 'No devices online';

  @override
  String get noOnlineDevicesBody =>
      'Turn the other device on, then refresh to scan again.';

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
  String get transferConnecting => 'Connecting';

  @override
  String get transferWaiting => 'Waiting for data';

  @override
  String get transferWaitingHint => 'Still connected, waiting for new data.';

  @override
  String get transferSlow => 'Connection looks slow';

  @override
  String get sendFilesTitle => 'Send files';

  @override
  String sendTitle(String device) {
    return 'Send to $device';
  }

  @override
  String get sendSubtitle => 'Review what you are about to send';

  @override
  String get destination => 'Destination';

  @override
  String sendToDevices(int count) {
    return '$count devices';
  }

  @override
  String sendingToCount(int count) {
    return 'To $count devices';
  }

  @override
  String get addRecipient => 'Add device';

  @override
  String recipientLimit(int count) {
    return 'Up to $count devices at once';
  }

  @override
  String get recipientLimitReached => 'Limit reached';

  @override
  String startedSessions(int started, int total) {
    return 'Started $started of $total sessions';
  }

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
  String get encryptedNote => 'TLS 1.3 · Mutual authentication';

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
  String get reduceMotion => 'Motion';

  @override
  String get reduceMotionHint => 'Use short fades instead of large animations';

  @override
  String get motionHint =>
      'Animations and transitions. Turn off on very weak machines.';

  @override
  String get motionFull => 'Full';

  @override
  String get motionReduced => 'Light';

  @override
  String get motionOff => 'Off';

  @override
  String get replayLogo => 'Replay the logo animation';

  @override
  String get logoAnimationHint => 'Start · loop · end — the three brand phases';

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
  String get maintenance => 'Maintenance';

  @override
  String get resetApp => 'Reset app';

  @override
  String get resetAppHint =>
      'Erase identity, trusted devices, history and preferences. SparkDrop reopens on the welcome screen.';

  @override
  String get resetConfirmTitle => 'Reset SparkDrop?';

  @override
  String get resetConfirmBody =>
      'Device identity, trusted devices, transfer history and preferences will be erased. Files you saved to Downloads are kept. This cannot be undone.';

  @override
  String get resetConfirmAction => 'Reset';

  @override
  String get uninstallApp => 'Uninstall app';

  @override
  String get uninstallAppHint =>
      'Remove the installed copy, shortcuts and app data from this device.';

  @override
  String get uninstallConfirmTitle => 'Uninstall SparkDrop?';

  @override
  String get uninstallConfirmBody =>
      'SparkDrop will close, then the installed copy, shortcuts and app data will be removed. Files you saved to Downloads are kept.';

  @override
  String get uninstallConfirmAction => 'Uninstall';

  @override
  String get working => 'Working…';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get diagnosticsSubtitle =>
      'Check the network link and application logs';

  @override
  String get speedTestTitle => 'Speed test';

  @override
  String get speedTestSubtitle =>
      'Measure LAN throughput — on this device or between two devices';

  @override
  String get benchTitle => 'Local network test';

  @override
  String get benchSubtitle =>
      'Run a throughput check on this device; no second device is needed.';

  @override
  String get benchHint =>
      'Pick a path and run the test. Bytes stay in RAM and nothing enters history.';

  @override
  String get benchTarget => 'Path';

  @override
  String get benchLoopback => 'Automatic (loopback)';

  @override
  String get benchStart => 'Run test';

  @override
  String get benchAgain => 'Run again';

  @override
  String get benchRunning => 'Testing…';

  @override
  String get benchFailed => 'Network test failed';

  @override
  String get speedTestSection => 'Test to a device';

  @override
  String get speedTestHint =>
      'Pick a device and tap Test. The test only sends scratch bytes over TLS in RAM — no files are written on either device and nothing enters history.';

  @override
  String speedTestPayload(String size) {
    return 'Test payload: $size';
  }

  @override
  String get speedTestMeasure => 'Test';

  @override
  String get speedTestAgainShort => 'Test again';

  @override
  String get speedTestMeasuring => 'Testing…';

  @override
  String get speedTestNoPeerTitle => 'No device to test';

  @override
  String get speedTestNoPeerBody =>
      'The local test above still works with one device. For a peer test, turn the other device on and wait for it on Nearby.';

  @override
  String get speedTestNoFiles =>
      'No files are created on the sender or receiver.';

  @override
  String speedTestRoute(String link) {
    return 'Over $link';
  }

  @override
  String get technicalDetails => 'Technical details';

  @override
  String get warningsTitle => 'Warnings';

  @override
  String get advancedOptions => 'Advanced options';

  @override
  String get sendNow => 'Send';

  @override
  String sendCount(int count) {
    return 'Send ($count)';
  }

  @override
  String get selectDevicesHint => 'Pick one or more devices';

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
  String get pairShowCode => 'Show code on this device';

  @override
  String get pairEnterCode => 'Enter code from other device';

  @override
  String get pairReceiveHint =>
      'Show this code on the other device, then confirm the same digits.';

  @override
  String get pairReceiveSteps =>
      'On the other device choose \"Enter code from other device\", then type this code or scan the QR. Scan this screen\'s QR for a one-tap pair.';

  @override
  String get pairSendSteps =>
      'Scan the QR shown on the other device, or pick a nearby device and type the 6-digit code it displays.';

  @override
  String get pairOr => 'or';

  @override
  String get pairAction => 'Pair';

  @override
  String get pairTryAgain => 'Try again';

  @override
  String get pairCodeLabel => '6-digit code';

  @override
  String get pairManualEntry => 'Or enter an address manually';

  @override
  String get pairNoNearby =>
      'No nearby device found. Scan the QR code or enter its address below.';

  @override
  String get pairQrHint => 'Or paste a sparkdrop:// pair link.';

  @override
  String get pairScanQrAction => 'Scan QR code';

  @override
  String get pairPasteLink => 'Paste link';

  @override
  String get pairNearbyDevices => 'Nearby devices';

  @override
  String get pairNearbyHint =>
      'Tap a device to fill its address, then enter its six-digit code.';

  @override
  String get pairScanTitle => 'Scan pairing QR';

  @override
  String get pairScanHint =>
      'Point the camera at the QR code shown on the other device.';

  @override
  String get pairLinkMissing =>
      'The clipboard does not contain a sparkdrop:// pair link.';

  @override
  String get pairQrInvalid => 'That is not a SparkDrop pairing QR code.';

  @override
  String get pairNeedTarget =>
      'Enter an address or scan the other device\'s QR code.';

  @override
  String get pairPinInvalid => 'The code must have six digits.';

  @override
  String get pairCameraUnavailable =>
      'Camera scanning is unavailable on this device. Paste the QR link instead.';

  @override
  String get oneOffSendHint =>
      'Not paired yet — the receiver will be asked to accept.';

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
  String get pairAddressHint =>
      'IPv4, IPv6 or host:port · port defaults to 47200';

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
  String offerFromBody(String peer, String name, int count, String size) {
    return '$peer · $name · $count items · $size';
  }

  @override
  String get incomingTitle => 'Incoming transfer';

  @override
  String incomingFrom(String name) {
    return 'From $name';
  }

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
  String get systemSection => 'System';

  @override
  String get notifications => 'Notifications';

  @override
  String get notificationsHint =>
      'Show a system notification when transfers start or finish';

  @override
  String get notifyOffers => 'Incoming offers';

  @override
  String get notifyOffersHint =>
      'Notify when another device wants to send files';

  @override
  String get notifyResults => 'Completed and failed';

  @override
  String get notifyResultsHint => 'Notify when a transfer finishes or fails';

  @override
  String get notifyOnlyBackground => 'Only when in background';

  @override
  String get notifyOnlyBackgroundHint =>
      'Stay quiet while the SparkDrop window is focused';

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
  String get noticeResumeRestarted =>
      'The other device no longer had this transfer saved, so it started again from the beginning.';

  @override
  String get saveToDownloads => 'Save to Downloads';

  @override
  String saveToDownloadsDone(int count) {
    return 'Saved $count files to Downloads';
  }

  @override
  String get saveToDownloadsFailed => 'Nothing could be saved to Downloads.';

  @override
  String get openLocation => 'Open location';

  @override
  String get openLocationFailed => 'The saved location could not be opened.';

  @override
  String get receiveFolderUnavailable =>
      'This device has no folder picker. SparkDrop keeps using Downloads/SparkDrop.';

  @override
  String receivePublishPending(int count) {
    return '$count received items are still in app storage and not yet in a visible folder.';
  }

  @override
  String get receivePublishFailedTitle =>
      'Received files are not in a visible folder';

  @override
  String get receivePublishPermissionHint =>
      'Storage access or a receive folder is needed to copy completed files out of app storage.';

  @override
  String get receivePublishFailedHint =>
      'SparkDrop will keep retrying. Choose a receive folder to save them now.';

  @override
  String get receivePublishFolderLost =>
      'The chosen receive folder is no longer accessible. Choose it again.';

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
  String get currentSpeed => 'Current speed';

  @override
  String get peakSpeed => 'Peak';

  @override
  String get sendingSpeed => 'Sending';

  @override
  String get receivingSpeed => 'Receiving';

  @override
  String activeSessions(int count) {
    return '$count active';
  }

  @override
  String get noActiveTransfer => 'Waiting for data';

  @override
  String get measureLink => 'Test connection';

  @override
  String get probeTitle => 'Connection test';

  @override
  String get probeBody =>
      'Measures raw TLS throughput between this device and the peer. It never appears in history.';

  @override
  String get probeStart => 'Start test';

  @override
  String get probeAgain => 'Test again';

  @override
  String get probeBusy => 'Another test is running';

  @override
  String get probeSize => 'Payload';

  @override
  String probeSending(String size) {
    return 'Sending $size over TLS 1.3…';
  }

  @override
  String get probeNotRun => 'No test for this device yet';

  @override
  String get probeFailed => 'Connection test failed';

  @override
  String logsExported(String path) {
    return 'Diagnostics saved to $path';
  }

  @override
  String get logsExportPermissionDenied =>
      'Diagnostics were not saved: storage access is required. Allow storage access or choose a receive folder, then try again.';

  @override
  String logsExportFailed(String error) {
    return 'Diagnostics could not be saved: $error';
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
      'Transfer files directly between devices on your local network. No server, no account, no size limit.';

  @override
  String get welcomeSetup => 'Quick setup';

  @override
  String get welcomeSetupBody =>
      'Choose your language and appearance. You can change these anytime in Settings.';

  @override
  String get welcomeLanguage => 'Language';

  @override
  String get welcomeTheme => 'Appearance';

  @override
  String get welcomeFolder => 'Install folder';

  @override
  String get welcomeFolderHint =>
      'SparkDrop installs here and opens from the Desktop shortcut.';

  @override
  String get welcomeChooseFolder => 'Choose folder';

  @override
  String get welcomeReceiveFolder => 'Receive folder';

  @override
  String get welcomeReceiveFolderHint =>
      'Completed receives are saved here. The default, Downloads/SparkDrop, is visible to every file manager.';

  @override
  String get welcomeShortcut => 'Create a Desktop shortcut';

  @override
  String get welcomeShortcutHint => 'Add a SparkDrop shortcut to the Desktop.';

  @override
  String get welcomeStart => 'Get started';

  @override
  String get welcomeSkip => 'Skip for now';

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
  String get textPath => 'Text';

  @override
  String get pastePath => 'Paste';

  @override
  String get textPathTitle => 'Enter paths';

  @override
  String get pasteEmpty => 'The clipboard has no file paths.';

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

  @override
  String get connectionCenter => 'Connection centre';

  @override
  String get connectionCenterSubtitle =>
      'Available links and the route to each device';

  @override
  String get connectionLinks => 'Available links';

  @override
  String get connectionLinksHint =>
      'Share over Wi-Fi, Ethernet, USB, hotspot or Wi-Fi Direct';

  @override
  String get connectionPeers => 'Routes to devices';

  @override
  String get connectionPeersHint =>
      'Recommendations use measured speed, stability and latency';

  @override
  String get connectionNoLinks => 'No links yet';

  @override
  String get connectionNoLinksBody =>
      'Turn on Wi-Fi, plug in Ethernet or start a hotspot, then refresh.';

  @override
  String get connectionNoPeers => 'No devices yet';

  @override
  String get connectionNoPeersBody =>
      'Pair a device or enter an IP manually to see its routes.';

  @override
  String get connectionActions => 'Actions';

  @override
  String get connectionShareVia => 'Share over this link';

  @override
  String get connectionOpenSettings => 'Open network settings';

  @override
  String get connectionRefreshLinks => 'Refresh links';

  @override
  String get connectionManualIp => 'Enter IP / Scan QR';

  @override
  String get connectionLinkEmpty => 'No route';

  @override
  String get openHotspotSettings => 'Turn on hotspot';

  @override
  String get openWifiSettings => 'Open Wi-Fi';

  @override
  String get usbHint =>
      'Turn on USB tethering on the phone, then plug in the cable.';

  @override
  String get hotspotHint =>
      'SparkDrop never toggles the hotspot itself; open system settings.';

  @override
  String get wifiDirectTitle => 'Wi-Fi Direct';

  @override
  String get wifiDirectCreate => 'Create group';

  @override
  String get wifiDirectJoin => 'Find & join';

  @override
  String get wifiDirectLeave => 'Leave group';

  @override
  String get wifiDirectScanning => 'Looking for Wi-Fi Direct groups…';

  @override
  String get wifiDirectNoPeers => 'No Wi-Fi Direct device found';

  @override
  String get wifiDirectOwner => 'Group owner';

  @override
  String get wifiDirectClient => 'Group client';

  @override
  String wifiDirectGroupReady(String address) {
    return 'Group ready at $address';
  }

  @override
  String get wifiDirectUnsupported => 'Wi-Fi Direct is Android only';

  @override
  String get wifiDirectPermission =>
      'Allow the nearby devices permission, then try again.';

  @override
  String wifiDirectError(String error) {
    return 'Wi-Fi Direct error: $error';
  }

  @override
  String get routeAuto => 'Automatic';

  @override
  String get routeChange => 'Change route';

  @override
  String get routePin => 'Pin this route';

  @override
  String get routePinned => 'Pinned';

  @override
  String get routeUnpin => 'Unpin';

  @override
  String get routeUseAnyway => 'Use anyway';

  @override
  String get routeProbeAgain => 'Measure again';

  @override
  String get routeAutoHint => 'SparkDrop picks the fastest, most stable route';

  @override
  String get routePinHint =>
      'Pin one route for this device; unpin to return to automatic.';

  @override
  String routePickerTitle(String name) {
    return 'Choose a route to $name';
  }

  @override
  String get recommendBest => 'Fastest and most stable';

  @override
  String recommendFastest(int count, String speed) {
    return 'Fastest of $count routes · $speed';
  }

  @override
  String recommendStable(int ok, int total, int rtt) {
    return '$ok/$total successful · RTT $rtt ms';
  }

  @override
  String get recommendOverall => 'Balanced speed and stability';

  @override
  String get recommendColdStart =>
      'Estimated from the link type; not measured yet';

  @override
  String recommendSlower(String factor) {
    return 'About $factor× slower than the recommendation';
  }

  @override
  String get recommendUnreachable => 'Could not connect on the last attempt';

  @override
  String get recommendPinned => 'You chose this route';

  @override
  String get labelFastest => 'Fastest';

  @override
  String get labelStable => 'Most stable';

  @override
  String failoverSwitched(String link) {
    return 'Switched to $link';
  }

  @override
  String get failoverNoRoute => 'No other route to switch to';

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
  String get linkManual => 'Manual';

  @override
  String get linkUnknown => 'Unknown';

  @override
  String get linkNoMeasurement => 'Not measured';

  @override
  String linkMeasured(String mbps, int rtt) {
    return '$mbps MB/s · RTT $rtt ms';
  }

  @override
  String get linkSpeed => 'Link speed';

  @override
  String get linkInfoHint =>
      'SSID, band, channel and link rate reported by the OS';

  @override
  String get transferProfile => 'Transfer profile';

  @override
  String get profileAuto => 'Automatic';

  @override
  String get profileWeakWifi => 'Weak Wi-Fi';

  @override
  String get profileFastLan => 'Fast LAN';

  @override
  String get profileCustom => 'Custom';

  @override
  String get profileHint =>
      'Auto adapts; weak Wi-Fi uses fewer streams; fast LAN uses eight.';

  @override
  String get autoSelectRoutes => 'Choose routes automatically';

  @override
  String get autoSelectRoutesHint =>
      'Pick the fastest, most stable route; override per device';

  @override
  String get diagnosticsSparkline => 'Last 60 seconds';

  @override
  String get conversationNote => 'Messages are stored on this device · TLS 1.3';

  @override
  String get conversations => 'Conversations';

  @override
  String get endSession => 'End session';

  @override
  String get endSessionTitle => 'End this session?';

  @override
  String get endSessionBody =>
      'Active transfers are cancelled, incoming offers are rejected, and the local chat history on this device is cleared.';

  @override
  String get endSessionAction => 'End & clear';

  @override
  String get sessionCleared => 'Session ended and cleared';

  @override
  String get noConversationTitle => 'No device nearby yet';

  @override
  String get noConversationBody =>
      'Pair a device or turn on SparkDrop on another machine on the same network.';

  @override
  String get noMessagesTitle => 'Start the conversation';

  @override
  String get noMessagesBody =>
      'Chat or send files like a messaging app. The other device only receives files when it accepts, or automatically when it is a trusted device.';

  @override
  String composerHint(String name) {
    return 'Message $name…';
  }

  @override
  String composerOffline(String name) {
    return '$name is offline';
  }

  @override
  String get pairToChatTitle => 'Pair to chat';

  @override
  String pairToChatBody(String name) {
    return 'Chat requires a paired device. You can still send files to $name without pairing — the receiver will be asked to accept. Pair with a PIN or QR code to enable chat.';
  }

  @override
  String get pairNow => 'Pair now';

  @override
  String get unpairedLabel => 'Not paired';

  @override
  String get sendAction => 'Send';

  @override
  String get messageSending => 'Sending…';

  @override
  String get messageDelivered => 'Sent';

  @override
  String get messageFailedSend => 'Not sent';

  @override
  String get retryAction => 'Retry';

  @override
  String get deleteMessage => 'Delete message';

  @override
  String get youLabel => 'You';

  @override
  String previewOutgoing(String text) {
    return 'You: $text';
  }

  @override
  String get attachmentKindImage => 'Image';

  @override
  String get attachmentKindVideo => 'Video';

  @override
  String get attachmentKindAudio => 'Audio';

  @override
  String get attachmentKindFile => 'File';

  @override
  String unreadMessages(int count) {
    return '$count unread messages';
  }

  @override
  String get chooseFilesAction => 'Files';

  @override
  String get chooseFolderAction => 'Folder';

  @override
  String get enterPathAction => 'Path or text';

  @override
  String get pastePathAction => 'Paste path';

  @override
  String get incomingRequest => 'Wants to send files';

  @override
  String get waitingConsent => 'Waiting for your consent';

  @override
  String get receivingAuto => 'Auto-accept · trusted device';

  @override
  String get trustedAutoHint =>
      'Trusted devices with auto-accept enabled receive without prompts.';

  @override
  String get sessionActive => 'Active';

  @override
  String get messageSentTitle => 'Sent';

  @override
  String get messageReceivedTitle => 'Received';

  @override
  String get messageFailedTitle => 'Failed';

  @override
  String filesCount(int count) {
    return '$count files';
  }

  @override
  String sendTo(String name) {
    return 'Send to $name';
  }

  @override
  String get historyRowHint => 'Recent sessions kept by the node';

  @override
  String get devicesRowHint => 'Pair, forget or inspect known devices';

  @override
  String get connectionRowHint =>
      'Local links, Wi-Fi Direct and manual pairing';

  @override
  String get openSettings => 'Open settings';

  @override
  String get noActivityPreview => 'No messages yet';

  @override
  String get activeNow => 'Transferring';

  @override
  String offersWaiting(int count) {
    return '$count requests';
  }

  @override
  String get tabHome => 'Home';

  @override
  String get tabDevices => 'Devices';

  @override
  String get tabSettings => 'Settings';

  @override
  String get devicesSegmentDevices => 'Devices';

  @override
  String get devicesSegmentMedia => 'Media';

  @override
  String get homeTitle => 'Home';

  @override
  String homeGreetingMorning(String name) {
    return 'Good morning, $name';
  }

  @override
  String homeGreetingNoon(String name) {
    return 'Good afternoon, $name';
  }

  @override
  String homeGreetingAfternoon(String name) {
    return 'Good afternoon, $name';
  }

  @override
  String homeGreetingEvening(String name) {
    return 'Good evening, $name';
  }

  @override
  String get homeLead => 'This machine, live work and what you received.';

  @override
  String homeStatusOnline(int count) {
    return '$count online';
  }

  @override
  String get homeStatusReady => 'Ready to receive';

  @override
  String get homeReceiveFolder => 'Saving to';

  @override
  String get homeSendAction => 'Send';

  @override
  String get homePairAction => 'Pair device';

  @override
  String get homeOpenFolder => 'Open folder';

  @override
  String get homeActiveSection => 'Happening now';

  @override
  String get homeDevicesSection => 'Devices';

  @override
  String get homeSeeAll => 'See all';

  @override
  String get homeNoPeers =>
      'No device yet. Pair one, or open SparkDrop on another machine.';

  @override
  String get homeRecentMediaSection => 'Recently received';

  @override
  String get homeRecentMediaHint => 'Every saved file is checked against disk';

  @override
  String get homeDevicePickerTitle => 'Send to';

  @override
  String get mediaTitle => 'Received media';

  @override
  String get mediaSubtitle => 'Saved to disk, checked live';

  @override
  String get mediaEmptyTitle => 'Nothing received yet';

  @override
  String get mediaEmptyBody =>
      'Accepted transfers appear here with the folder they were saved to.';

  @override
  String get mediaIssuesTitle => 'Some saved files are gone or changed';

  @override
  String mediaIssuesBody(int missing, int changed) {
    return '$missing deleted · $changed changed';
  }

  @override
  String get mediaSavedTo => 'Saved to';

  @override
  String get mediaOpen => 'Open';

  @override
  String get mediaReveal => 'Show in folder';

  @override
  String get mediaRemove => 'Remove';

  @override
  String get mediaRemoveTitle => 'Remove this entry?';

  @override
  String get mediaRemoveBody =>
      'Only the history entry is removed. The file stays on disk.';

  @override
  String get mediaRemoved => 'Removed from the list';

  @override
  String get mediaStatusOk => 'On disk';

  @override
  String get mediaStatusMissing => 'Deleted';

  @override
  String get mediaStatusModified => 'Changed';

  @override
  String get mediaStatusUnknown => 'Unverified';

  @override
  String mediaReceivedAt(String when) {
    return 'Received $when';
  }

  @override
  String get mediaAllItemsOk => 'All files match what was received';

  @override
  String get mediaItemMissing => 'Deleted from disk';

  @override
  String get mediaItemModified => 'Size or date changed';

  @override
  String get mediaItemUnknown => 'Received before file checks existed';

  @override
  String get trustedTitle => 'Trusted devices';

  @override
  String get watchNow => 'Now';

  @override
  String get languageVietnamese => 'Tiếng Việt';

  @override
  String get languageEnglish => 'English';
}
