import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_vi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('vi'),
  ];

  /// No description provided for @notifyStarted.
  ///
  /// In en, this message translates to:
  /// **'Transfer started'**
  String get notifyStarted;

  /// No description provided for @notifyStartedHint.
  ///
  /// In en, this message translates to:
  /// **'Notify when a transfer starts moving data'**
  String get notifyStartedHint;

  /// No description provided for @notifyPairing.
  ///
  /// In en, this message translates to:
  /// **'Pairing requests'**
  String get notifyPairing;

  /// No description provided for @notifyPairingHint.
  ///
  /// In en, this message translates to:
  /// **'Notify when a device needs the pairing code confirmed'**
  String get notifyPairingHint;

  /// No description provided for @notifyChat.
  ///
  /// In en, this message translates to:
  /// **'New messages'**
  String get notifyChat;

  /// No description provided for @notifyChatHint.
  ///
  /// In en, this message translates to:
  /// **'Notify when a paired device sends a message or file'**
  String get notifyChatHint;

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'SparkDrop'**
  String get appName;

  /// No description provided for @tagline.
  ///
  /// In en, this message translates to:
  /// **'Fast · Private · Local'**
  String get tagline;

  /// No description provided for @navNearby.
  ///
  /// In en, this message translates to:
  /// **'Nearby'**
  String get navNearby;

  /// No description provided for @navTransfers.
  ///
  /// In en, this message translates to:
  /// **'Transfers'**
  String get navTransfers;

  /// No description provided for @navHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get navHistory;

  /// No description provided for @navDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get navDevices;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @greeting.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get greeting;

  /// No description provided for @homeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your computer is on {network}'**
  String homeSubtitle(String network);

  /// No description provided for @networkScanning.
  ///
  /// In en, this message translates to:
  /// **'Looking for devices…'**
  String get networkScanning;

  /// No description provided for @networkOnline.
  ///
  /// In en, this message translates to:
  /// **'Network online'**
  String get networkOnline;

  /// No description provided for @homeReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to receive files'**
  String get homeReady;

  /// No description provided for @quickSendTitle.
  ///
  /// In en, this message translates to:
  /// **'Send to a device'**
  String get quickSendTitle;

  /// No description provided for @quickSendHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a device to send right away.'**
  String get quickSendHint;

  /// No description provided for @quickSendOptions.
  ///
  /// In en, this message translates to:
  /// **'More options…'**
  String get quickSendOptions;

  /// No description provided for @quickSendEmpty.
  ///
  /// In en, this message translates to:
  /// **'No device is online. Turn the other device on and try again.'**
  String get quickSendEmpty;

  /// No description provided for @alertSentDone.
  ///
  /// In en, this message translates to:
  /// **'Transfer sent'**
  String get alertSentDone;

  /// No description provided for @alertReceivedDone.
  ///
  /// In en, this message translates to:
  /// **'Transfer received'**
  String get alertReceivedDone;

  /// No description provided for @alertFailed.
  ///
  /// In en, this message translates to:
  /// **'Transfer failed'**
  String get alertFailed;

  /// No description provided for @nearbyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nearby devices'**
  String get nearbyTitle;

  /// No description provided for @nearbyCount.
  ///
  /// In en, this message translates to:
  /// **'{count} devices nearby'**
  String nearbyCount(int count);

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @trusted.
  ///
  /// In en, this message translates to:
  /// **'Trusted'**
  String get trusted;

  /// No description provided for @newDevice.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get newDevice;

  /// No description provided for @online.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get online;

  /// No description provided for @offline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get offline;

  /// No description provided for @onlineDevices.
  ///
  /// In en, this message translates to:
  /// **'Online now'**
  String get onlineDevices;

  /// No description provided for @knownDevices.
  ///
  /// In en, this message translates to:
  /// **'Known devices'**
  String get knownDevices;

  /// No description provided for @devicesOnlineCount.
  ///
  /// In en, this message translates to:
  /// **'{online} online · {offline} offline'**
  String devicesOnlineCount(int online, int offline);

  /// No description provided for @lastSeenJustNow.
  ///
  /// In en, this message translates to:
  /// **'Seen just now'**
  String get lastSeenJustNow;

  /// No description provided for @lastSeenMinutes.
  ///
  /// In en, this message translates to:
  /// **'Seen {count} min ago'**
  String lastSeenMinutes(int count);

  /// No description provided for @lastSeenHours.
  ///
  /// In en, this message translates to:
  /// **'Seen {count} h ago'**
  String lastSeenHours(int count);

  /// No description provided for @lastSeenDays.
  ///
  /// In en, this message translates to:
  /// **'Seen {count} d ago'**
  String lastSeenDays(int count);

  /// No description provided for @offlineSendHint.
  ///
  /// In en, this message translates to:
  /// **'This device is offline'**
  String get offlineSendHint;

  /// No description provided for @noOnlineDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'No devices online'**
  String get noOnlineDevicesTitle;

  /// No description provided for @noOnlineDevicesBody.
  ///
  /// In en, this message translates to:
  /// **'Turn the other device on, then refresh to scan again.'**
  String get noOnlineDevicesBody;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @resume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get resume;

  /// No description provided for @dropTitle.
  ///
  /// In en, this message translates to:
  /// **'Drop files to send'**
  String get dropTitle;

  /// No description provided for @dropSubtitle.
  ///
  /// In en, this message translates to:
  /// **'or choose something from this device'**
  String get dropSubtitle;

  /// No description provided for @chooseFiles.
  ///
  /// In en, this message translates to:
  /// **'Choose files'**
  String get chooseFiles;

  /// No description provided for @chooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get chooseFolder;

  /// No description provided for @manualConnect.
  ///
  /// In en, this message translates to:
  /// **'Manual connect'**
  String get manualConnect;

  /// No description provided for @radarScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning your network'**
  String get radarScanning;

  /// No description provided for @radarFound.
  ///
  /// In en, this message translates to:
  /// **'{count} reachable'**
  String radarFound(int count);

  /// No description provided for @activeTransfers.
  ///
  /// In en, this message translates to:
  /// **'Active transfers'**
  String get activeTransfers;

  /// No description provided for @viewAll.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get viewAll;

  /// No description provided for @completed.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get completed;

  /// No description provided for @verifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying'**
  String get verifying;

  /// No description provided for @paused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get paused;

  /// No description provided for @failed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get failed;

  /// No description provided for @eta.
  ///
  /// In en, this message translates to:
  /// **'ETA'**
  String get eta;

  /// No description provided for @transferConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get transferConnecting;

  /// No description provided for @transferWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for data'**
  String get transferWaiting;

  /// No description provided for @transferWaitingHint.
  ///
  /// In en, this message translates to:
  /// **'Still connected, waiting for new data.'**
  String get transferWaitingHint;

  /// No description provided for @transferSlow.
  ///
  /// In en, this message translates to:
  /// **'Connection looks slow'**
  String get transferSlow;

  /// No description provided for @sendFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Send files'**
  String get sendFilesTitle;

  /// No description provided for @sendTitle.
  ///
  /// In en, this message translates to:
  /// **'Send to {device}'**
  String sendTitle(String device);

  /// No description provided for @sendSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Review what you are about to send'**
  String get sendSubtitle;

  /// No description provided for @destination.
  ///
  /// In en, this message translates to:
  /// **'Destination'**
  String get destination;

  /// No description provided for @sendToDevices.
  ///
  /// In en, this message translates to:
  /// **'{count} devices'**
  String sendToDevices(int count);

  /// No description provided for @sendingToCount.
  ///
  /// In en, this message translates to:
  /// **'To {count} devices'**
  String sendingToCount(int count);

  /// No description provided for @addRecipient.
  ///
  /// In en, this message translates to:
  /// **'Add device'**
  String get addRecipient;

  /// No description provided for @recipientLimit.
  ///
  /// In en, this message translates to:
  /// **'Up to {count} devices at once'**
  String recipientLimit(int count);

  /// No description provided for @recipientLimitReached.
  ///
  /// In en, this message translates to:
  /// **'Limit reached'**
  String get recipientLimitReached;

  /// No description provided for @startedSessions.
  ///
  /// In en, this message translates to:
  /// **'Started {started} of {total} sessions'**
  String startedSessions(int started, int total);

  /// No description provided for @transferOptions.
  ///
  /// In en, this message translates to:
  /// **'Transfer options'**
  String get transferOptions;

  /// No description provided for @totalSize.
  ///
  /// In en, this message translates to:
  /// **'Total size'**
  String get totalSize;

  /// No description provided for @itemsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String itemsCount(int count);

  /// No description provided for @startTransfer.
  ///
  /// In en, this message translates to:
  /// **'Start transfer'**
  String get startTransfer;

  /// No description provided for @addMore.
  ///
  /// In en, this message translates to:
  /// **'Add more'**
  String get addMore;

  /// No description provided for @encryptedNote.
  ///
  /// In en, this message translates to:
  /// **'TLS 1.3 · Mutual authentication'**
  String get encryptedNote;

  /// No description provided for @transfersTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfers'**
  String get transfersTitle;

  /// No description provided for @transfersSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Everything moving right now'**
  String get transfersSubtitle;

  /// No description provided for @activeSection.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get activeSection;

  /// No description provided for @completedSection.
  ///
  /// In en, this message translates to:
  /// **'Recently completed'**
  String get completedSection;

  /// No description provided for @noTransfersTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing is moving'**
  String get noTransfersTitle;

  /// No description provided for @noTransfersBody.
  ///
  /// In en, this message translates to:
  /// **'Start a transfer from Nearby and it will show up here.'**
  String get noTransfersBody;

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @historySubtitle.
  ///
  /// In en, this message translates to:
  /// **'A record of every session'**
  String get historySubtitle;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get filterSent;

  /// No description provided for @filterReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get filterReceived;

  /// No description provided for @filterIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Incomplete'**
  String get filterIncomplete;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @earlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get earlier;

  /// No description provided for @noHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'No history yet'**
  String get noHistoryTitle;

  /// No description provided for @noHistoryBody.
  ///
  /// In en, this message translates to:
  /// **'Completed and interrupted transfers appear here.'**
  String get noHistoryBody;

  /// No description provided for @devicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get devicesTitle;

  /// No description provided for @devicesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'People and machines you can reach'**
  String get devicesSubtitle;

  /// No description provided for @trustedDevices.
  ///
  /// In en, this message translates to:
  /// **'Trusted devices'**
  String get trustedDevices;

  /// No description provided for @seenRecently.
  ///
  /// In en, this message translates to:
  /// **'Seen recently'**
  String get seenRecently;

  /// No description provided for @pairDevice.
  ///
  /// In en, this message translates to:
  /// **'Pair a device'**
  String get pairDevice;

  /// No description provided for @fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get fingerprint;

  /// No description provided for @lastSeen.
  ///
  /// In en, this message translates to:
  /// **'Last seen'**
  String get lastSeen;

  /// No description provided for @forgetDevice.
  ///
  /// In en, this message translates to:
  /// **'Forget device'**
  String get forgetDevice;

  /// No description provided for @pairTitle.
  ///
  /// In en, this message translates to:
  /// **'Pair a new device'**
  String get pairTitle;

  /// No description provided for @pairBody.
  ///
  /// In en, this message translates to:
  /// **'Enter the six-digit code shown on the other device.'**
  String get pairBody;

  /// No description provided for @pairConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get pairConfirm;

  /// No description provided for @pairScanQr.
  ///
  /// In en, this message translates to:
  /// **'Scan QR instead'**
  String get pairScanQr;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tune SparkDrop to your network'**
  String get settingsSubtitle;

  /// No description provided for @general.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get general;

  /// No description provided for @deviceName.
  ///
  /// In en, this message translates to:
  /// **'Device name'**
  String get deviceName;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @reduceMotion.
  ///
  /// In en, this message translates to:
  /// **'Motion'**
  String get reduceMotion;

  /// No description provided for @reduceMotionHint.
  ///
  /// In en, this message translates to:
  /// **'Use short fades instead of large animations'**
  String get reduceMotionHint;

  /// No description provided for @motionHint.
  ///
  /// In en, this message translates to:
  /// **'Animations and transitions. Turn off on very weak machines.'**
  String get motionHint;

  /// No description provided for @motionFull.
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get motionFull;

  /// No description provided for @motionReduced.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get motionReduced;

  /// No description provided for @motionOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get motionOff;

  /// No description provided for @replayLogo.
  ///
  /// In en, this message translates to:
  /// **'Replay the logo animation'**
  String get replayLogo;

  /// No description provided for @logoAnimationHint.
  ///
  /// In en, this message translates to:
  /// **'Start · loop · end — the three brand phases'**
  String get logoAnimationHint;

  /// No description provided for @transferSettings.
  ///
  /// In en, this message translates to:
  /// **'Transfer'**
  String get transferSettings;

  /// No description provided for @downloadFolder.
  ///
  /// In en, this message translates to:
  /// **'Download folder'**
  String get downloadFolder;

  /// No description provided for @autoAccept.
  ///
  /// In en, this message translates to:
  /// **'Auto-accept from trusted devices'**
  String get autoAccept;

  /// No description provided for @autoAcceptHint.
  ///
  /// In en, this message translates to:
  /// **'Only devices you have paired with'**
  String get autoAcceptHint;

  /// No description provided for @maxThreads.
  ///
  /// In en, this message translates to:
  /// **'Maximum connections'**
  String get maxThreads;

  /// No description provided for @security.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get security;

  /// No description provided for @diagnostics.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get diagnostics;

  /// No description provided for @exportLogs.
  ///
  /// In en, this message translates to:
  /// **'Export logs'**
  String get exportLogs;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @version.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get version;

  /// No description provided for @maintenance.
  ///
  /// In en, this message translates to:
  /// **'Maintenance'**
  String get maintenance;

  /// No description provided for @resetApp.
  ///
  /// In en, this message translates to:
  /// **'Reset app'**
  String get resetApp;

  /// No description provided for @resetAppHint.
  ///
  /// In en, this message translates to:
  /// **'Erase identity, trusted devices, history and preferences. SparkDrop reopens on the welcome screen.'**
  String get resetAppHint;

  /// No description provided for @resetConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset SparkDrop?'**
  String get resetConfirmTitle;

  /// No description provided for @resetConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Device identity, trusted devices, transfer history and preferences will be erased. Files you saved to Downloads are kept. This cannot be undone.'**
  String get resetConfirmBody;

  /// No description provided for @resetConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get resetConfirmAction;

  /// No description provided for @uninstallApp.
  ///
  /// In en, this message translates to:
  /// **'Uninstall app'**
  String get uninstallApp;

  /// No description provided for @uninstallAppHint.
  ///
  /// In en, this message translates to:
  /// **'Remove the installed copy, shortcuts and app data from this device.'**
  String get uninstallAppHint;

  /// No description provided for @uninstallConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Uninstall SparkDrop?'**
  String get uninstallConfirmTitle;

  /// No description provided for @uninstallConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'SparkDrop will close, then the installed copy, shortcuts and app data will be removed. Files you saved to Downloads are kept.'**
  String get uninstallConfirmBody;

  /// No description provided for @uninstallConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Uninstall'**
  String get uninstallConfirmAction;

  /// No description provided for @working.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get working;

  /// No description provided for @diagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get diagnosticsTitle;

  /// No description provided for @diagnosticsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Check the network link and application logs'**
  String get diagnosticsSubtitle;

  /// No description provided for @speedTestTitle.
  ///
  /// In en, this message translates to:
  /// **'Speed test'**
  String get speedTestTitle;

  /// No description provided for @speedTestSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Measure LAN throughput — on this device or between two devices'**
  String get speedTestSubtitle;

  /// No description provided for @benchTitle.
  ///
  /// In en, this message translates to:
  /// **'Local network test'**
  String get benchTitle;

  /// No description provided for @benchSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Run a throughput check on this device; no second device is needed.'**
  String get benchSubtitle;

  /// No description provided for @benchHint.
  ///
  /// In en, this message translates to:
  /// **'Pick a path and run the test. Bytes stay in RAM and nothing enters history.'**
  String get benchHint;

  /// No description provided for @benchTarget.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get benchTarget;

  /// No description provided for @benchLoopback.
  ///
  /// In en, this message translates to:
  /// **'Automatic (loopback)'**
  String get benchLoopback;

  /// No description provided for @benchStart.
  ///
  /// In en, this message translates to:
  /// **'Run test'**
  String get benchStart;

  /// No description provided for @benchAgain.
  ///
  /// In en, this message translates to:
  /// **'Run again'**
  String get benchAgain;

  /// No description provided for @benchRunning.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get benchRunning;

  /// No description provided for @benchFailed.
  ///
  /// In en, this message translates to:
  /// **'Network test failed'**
  String get benchFailed;

  /// No description provided for @speedTestSection.
  ///
  /// In en, this message translates to:
  /// **'Test to a device'**
  String get speedTestSection;

  /// No description provided for @speedTestHint.
  ///
  /// In en, this message translates to:
  /// **'Pick a device and tap Test. The test only sends scratch bytes over TLS in RAM — no files are written on either device and nothing enters history.'**
  String get speedTestHint;

  /// No description provided for @speedTestPayload.
  ///
  /// In en, this message translates to:
  /// **'Test payload: {size}'**
  String speedTestPayload(String size);

  /// No description provided for @speedTestMeasure.
  ///
  /// In en, this message translates to:
  /// **'Test'**
  String get speedTestMeasure;

  /// No description provided for @speedTestAgainShort.
  ///
  /// In en, this message translates to:
  /// **'Test again'**
  String get speedTestAgainShort;

  /// No description provided for @speedTestMeasuring.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get speedTestMeasuring;

  /// No description provided for @speedTestNoPeerTitle.
  ///
  /// In en, this message translates to:
  /// **'No device to test'**
  String get speedTestNoPeerTitle;

  /// No description provided for @speedTestNoPeerBody.
  ///
  /// In en, this message translates to:
  /// **'The local test above still works with one device. For a peer test, turn the other device on and wait for it on Nearby.'**
  String get speedTestNoPeerBody;

  /// No description provided for @speedTestNoFiles.
  ///
  /// In en, this message translates to:
  /// **'No files are created on the sender or receiver.'**
  String get speedTestNoFiles;

  /// No description provided for @speedTestRoute.
  ///
  /// In en, this message translates to:
  /// **'Over {link}'**
  String speedTestRoute(String link);

  /// No description provided for @technicalDetails.
  ///
  /// In en, this message translates to:
  /// **'Technical details'**
  String get technicalDetails;

  /// No description provided for @warningsTitle.
  ///
  /// In en, this message translates to:
  /// **'Warnings'**
  String get warningsTitle;

  /// No description provided for @advancedOptions.
  ///
  /// In en, this message translates to:
  /// **'Advanced options'**
  String get advancedOptions;

  /// No description provided for @sendNow.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get sendNow;

  /// No description provided for @sendCount.
  ///
  /// In en, this message translates to:
  /// **'Send ({count})'**
  String sendCount(int count);

  /// No description provided for @selectDevicesHint.
  ///
  /// In en, this message translates to:
  /// **'Pick one or more devices'**
  String get selectDevicesHint;

  /// No description provided for @rawThroughput.
  ///
  /// In en, this message translates to:
  /// **'Raw TCP throughput'**
  String get rawThroughput;

  /// No description provided for @runTest.
  ///
  /// In en, this message translates to:
  /// **'Run test'**
  String get runTest;

  /// No description provided for @networkInterfaces.
  ///
  /// In en, this message translates to:
  /// **'Network interfaces'**
  String get networkInterfaces;

  /// No description provided for @logs.
  ///
  /// In en, this message translates to:
  /// **'Logs'**
  String get logs;

  /// No description provided for @logsHint.
  ///
  /// In en, this message translates to:
  /// **'No file contents are ever written to logs'**
  String get logsHint;

  /// No description provided for @commonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// No description provided for @commonClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// No description provided for @commonBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// No description provided for @compress.
  ///
  /// In en, this message translates to:
  /// **'Compress when it helps'**
  String get compress;

  /// No description provided for @compressHint.
  ///
  /// In en, this message translates to:
  /// **'Skips formats that are already compressed'**
  String get compressHint;

  /// No description provided for @verify.
  ///
  /// In en, this message translates to:
  /// **'Verify after transfer'**
  String get verify;

  /// No description provided for @verifyHint.
  ///
  /// In en, this message translates to:
  /// **'Re-hash every file before marking it complete'**
  String get verifyHint;

  /// No description provided for @keepMetadata.
  ///
  /// In en, this message translates to:
  /// **'Keep modified time'**
  String get keepMetadata;

  /// No description provided for @readyToSend.
  ///
  /// In en, this message translates to:
  /// **'Ready to send'**
  String get readyToSend;

  /// No description provided for @pairShowCode.
  ///
  /// In en, this message translates to:
  /// **'Show code on this device'**
  String get pairShowCode;

  /// No description provided for @pairEnterCode.
  ///
  /// In en, this message translates to:
  /// **'Enter code from other device'**
  String get pairEnterCode;

  /// No description provided for @pairReceiveHint.
  ///
  /// In en, this message translates to:
  /// **'Show this code on the other device, then confirm the same digits.'**
  String get pairReceiveHint;

  /// No description provided for @pairReceiveSteps.
  ///
  /// In en, this message translates to:
  /// **'On the other device choose \"Enter code from other device\", then type this code or scan the QR. Scan this screen\'s QR for a one-tap pair.'**
  String get pairReceiveSteps;

  /// No description provided for @pairSendSteps.
  ///
  /// In en, this message translates to:
  /// **'Scan the QR shown on the other device, or pick a nearby device and type the 6-digit code it displays.'**
  String get pairSendSteps;

  /// No description provided for @pairOr.
  ///
  /// In en, this message translates to:
  /// **'or'**
  String get pairOr;

  /// No description provided for @pairAction.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get pairAction;

  /// No description provided for @pairTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get pairTryAgain;

  /// No description provided for @pairCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'6-digit code'**
  String get pairCodeLabel;

  /// No description provided for @pairManualEntry.
  ///
  /// In en, this message translates to:
  /// **'Or enter an address manually'**
  String get pairManualEntry;

  /// No description provided for @pairNoNearby.
  ///
  /// In en, this message translates to:
  /// **'No nearby device found. Scan the QR code or enter its address below.'**
  String get pairNoNearby;

  /// No description provided for @pairQrHint.
  ///
  /// In en, this message translates to:
  /// **'Or paste a sparkdrop:// pair link.'**
  String get pairQrHint;

  /// No description provided for @pairScanQrAction.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get pairScanQrAction;

  /// No description provided for @pairPasteLink.
  ///
  /// In en, this message translates to:
  /// **'Paste link'**
  String get pairPasteLink;

  /// No description provided for @pairNearbyDevices.
  ///
  /// In en, this message translates to:
  /// **'Nearby devices'**
  String get pairNearbyDevices;

  /// No description provided for @pairNearbyHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a device to fill its address, then enter its six-digit code.'**
  String get pairNearbyHint;

  /// No description provided for @pairScanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan pairing QR'**
  String get pairScanTitle;

  /// No description provided for @pairScanHint.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at the QR code shown on the other device.'**
  String get pairScanHint;

  /// No description provided for @pairLinkMissing.
  ///
  /// In en, this message translates to:
  /// **'The clipboard does not contain a sparkdrop:// pair link.'**
  String get pairLinkMissing;

  /// No description provided for @pairQrInvalid.
  ///
  /// In en, this message translates to:
  /// **'That is not a SparkDrop pairing QR code.'**
  String get pairQrInvalid;

  /// No description provided for @pairNeedTarget.
  ///
  /// In en, this message translates to:
  /// **'Enter an address or scan the other device\'s QR code.'**
  String get pairNeedTarget;

  /// No description provided for @pairPinInvalid.
  ///
  /// In en, this message translates to:
  /// **'The code must have six digits.'**
  String get pairPinInvalid;

  /// No description provided for @pairCameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Camera scanning is unavailable on this device. Paste the QR link instead.'**
  String get pairCameraUnavailable;

  /// No description provided for @oneOffSendHint.
  ///
  /// In en, this message translates to:
  /// **'Not paired yet — the receiver will be asked to accept.'**
  String get oneOffSendHint;

  /// No description provided for @pairSuccess.
  ///
  /// In en, this message translates to:
  /// **'Paired with {name}'**
  String pairSuccess(String name);

  /// No description provided for @pairSasTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm the code'**
  String get pairSasTitle;

  /// No description provided for @pairSasBody.
  ///
  /// In en, this message translates to:
  /// **'Both devices must show the same six digits.'**
  String get pairSasBody;

  /// No description provided for @pairPeer.
  ///
  /// In en, this message translates to:
  /// **'Peer'**
  String get pairPeer;

  /// No description provided for @pairFailed.
  ///
  /// In en, this message translates to:
  /// **'Pairing failed'**
  String get pairFailed;

  /// No description provided for @pairPinTitle.
  ///
  /// In en, this message translates to:
  /// **'Pairing code'**
  String get pairPinTitle;

  /// No description provided for @pairWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the other device…'**
  String get pairWaiting;

  /// No description provided for @pairAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get pairAddress;

  /// No description provided for @pairAddressHint.
  ///
  /// In en, this message translates to:
  /// **'IPv4, IPv6 or host:port · port defaults to 47200'**
  String get pairAddressHint;

  /// No description provided for @pairReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get pairReject;

  /// No description provided for @pairDeviceFound.
  ///
  /// In en, this message translates to:
  /// **'Device found'**
  String get pairDeviceFound;

  /// No description provided for @noDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'No devices yet'**
  String get noDevicesTitle;

  /// No description provided for @noDevicesBody.
  ///
  /// In en, this message translates to:
  /// **'Make sure both devices are on the same network.'**
  String get noDevicesBody;

  /// No description provided for @accept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get accept;

  /// No description provided for @offerBody.
  ///
  /// In en, this message translates to:
  /// **'{name} · {count} items · {size}'**
  String offerBody(String name, int count, String size);

  /// No description provided for @offerFromBody.
  ///
  /// In en, this message translates to:
  /// **'{peer} · {name} · {count} items · {size}'**
  String offerFromBody(String peer, String name, int count, String size);

  /// No description provided for @incomingTitle.
  ///
  /// In en, this message translates to:
  /// **'Incoming transfer'**
  String get incomingTitle;

  /// No description provided for @incomingFrom.
  ///
  /// In en, this message translates to:
  /// **'From {name}'**
  String incomingFrom(String name);

  /// No description provided for @incomingItems.
  ///
  /// In en, this message translates to:
  /// **'{count} items · {size}'**
  String incomingItems(int count, String size);

  /// No description provided for @savedTo.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get savedTo;

  /// No description provided for @conflictPolicy.
  ///
  /// In en, this message translates to:
  /// **'Name conflicts'**
  String get conflictPolicy;

  /// No description provided for @conflictRename.
  ///
  /// In en, this message translates to:
  /// **'Keep both'**
  String get conflictRename;

  /// No description provided for @conflictOverwrite.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get conflictOverwrite;

  /// No description provided for @conflictSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get conflictSkip;

  /// No description provided for @scanningFiles.
  ///
  /// In en, this message translates to:
  /// **'Still scanning the sender\'s files…'**
  String get scanningFiles;

  /// No description provided for @reject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get reject;

  /// No description provided for @desktopSection.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get desktopSection;

  /// No description provided for @systemSection.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get systemSection;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @notificationsHint.
  ///
  /// In en, this message translates to:
  /// **'Show a system notification when transfers start or finish'**
  String get notificationsHint;

  /// No description provided for @notifyOffers.
  ///
  /// In en, this message translates to:
  /// **'Incoming offers'**
  String get notifyOffers;

  /// No description provided for @notifyOffersHint.
  ///
  /// In en, this message translates to:
  /// **'Notify when another device wants to send files'**
  String get notifyOffersHint;

  /// No description provided for @notifyResults.
  ///
  /// In en, this message translates to:
  /// **'Completed and failed'**
  String get notifyResults;

  /// No description provided for @notifyResultsHint.
  ///
  /// In en, this message translates to:
  /// **'Notify when a transfer finishes or fails'**
  String get notifyResultsHint;

  /// No description provided for @notifyOnlyBackground.
  ///
  /// In en, this message translates to:
  /// **'Only when in background'**
  String get notifyOnlyBackground;

  /// No description provided for @notifyOnlyBackgroundHint.
  ///
  /// In en, this message translates to:
  /// **'Stay quiet while the SparkDrop window is focused'**
  String get notifyOnlyBackgroundHint;

  /// No description provided for @minimizeToTray.
  ///
  /// In en, this message translates to:
  /// **'Keep running in the tray'**
  String get minimizeToTray;

  /// No description provided for @minimizeToTrayHint.
  ///
  /// In en, this message translates to:
  /// **'Closing the window keeps SparkDrop in the system tray'**
  String get minimizeToTrayHint;

  /// No description provided for @trayOpen.
  ///
  /// In en, this message translates to:
  /// **'Open SparkDrop'**
  String get trayOpen;

  /// No description provided for @trayQuit.
  ///
  /// In en, this message translates to:
  /// **'Quit SparkDrop'**
  String get trayQuit;

  /// No description provided for @filesTitle.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get filesTitle;

  /// No description provided for @fileStatusPending.
  ///
  /// In en, this message translates to:
  /// **'waiting'**
  String get fileStatusPending;

  /// No description provided for @fileStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'done'**
  String get fileStatusCompleted;

  /// No description provided for @fileStatusSkipped.
  ///
  /// In en, this message translates to:
  /// **'skipped'**
  String get fileStatusSkipped;

  /// No description provided for @fileStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'failed'**
  String get fileStatusFailed;

  /// No description provided for @resumeTransfer.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get resumeTransfer;

  /// No description provided for @resumeStarted.
  ///
  /// In en, this message translates to:
  /// **'Continuing the transfer'**
  String get resumeStarted;

  /// No description provided for @resumeNeedsPeer.
  ///
  /// In en, this message translates to:
  /// **'The other device must be online to continue this transfer.'**
  String get resumeNeedsPeer;

  /// No description provided for @noticeResumeRestarted.
  ///
  /// In en, this message translates to:
  /// **'The other device no longer had this transfer saved, so it started again from the beginning.'**
  String get noticeResumeRestarted;

  /// No description provided for @saveToDownloads.
  ///
  /// In en, this message translates to:
  /// **'Save to Downloads'**
  String get saveToDownloads;

  /// No description provided for @saveToDownloadsDone.
  ///
  /// In en, this message translates to:
  /// **'Saved {count} files to Downloads'**
  String saveToDownloadsDone(int count);

  /// No description provided for @saveToDownloadsFailed.
  ///
  /// In en, this message translates to:
  /// **'Nothing could be saved to Downloads.'**
  String get saveToDownloadsFailed;

  /// No description provided for @openLocation.
  ///
  /// In en, this message translates to:
  /// **'Open location'**
  String get openLocation;

  /// No description provided for @openLocationFailed.
  ///
  /// In en, this message translates to:
  /// **'The saved location could not be opened.'**
  String get openLocationFailed;

  /// No description provided for @receiveFolderUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This device has no folder picker. SparkDrop keeps using Downloads/SparkDrop.'**
  String get receiveFolderUnavailable;

  /// No description provided for @receivePublishPending.
  ///
  /// In en, this message translates to:
  /// **'{count} received items are still in app storage and not yet in a visible folder.'**
  String receivePublishPending(int count);

  /// No description provided for @receivePublishFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Received files are not in a visible folder'**
  String get receivePublishFailedTitle;

  /// No description provided for @receivePublishPermissionHint.
  ///
  /// In en, this message translates to:
  /// **'Storage access or a receive folder is needed to copy completed files out of app storage.'**
  String get receivePublishPermissionHint;

  /// No description provided for @receivePublishFailedHint.
  ///
  /// In en, this message translates to:
  /// **'SparkDrop will keep retrying. Choose a receive folder to save them now.'**
  String get receivePublishFailedHint;

  /// No description provided for @receivePublishFolderLost.
  ///
  /// In en, this message translates to:
  /// **'The chosen receive folder is no longer accessible. Choose it again.'**
  String get receivePublishFolderLost;

  /// No description provided for @speedTestNoPeer.
  ///
  /// In en, this message translates to:
  /// **'Pair a device and make sure it is online first.'**
  String get speedTestNoPeer;

  /// No description provided for @speedTestRunning.
  ///
  /// In en, this message translates to:
  /// **'Measuring…'**
  String get speedTestRunning;

  /// No description provided for @speedTestResult.
  ///
  /// In en, this message translates to:
  /// **'{speed} over {elapsed} ms'**
  String speedTestResult(String speed, int elapsed);

  /// No description provided for @speedTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Speed test failed'**
  String get speedTestFailed;

  /// No description provided for @currentSpeed.
  ///
  /// In en, this message translates to:
  /// **'Current speed'**
  String get currentSpeed;

  /// No description provided for @peakSpeed.
  ///
  /// In en, this message translates to:
  /// **'Peak'**
  String get peakSpeed;

  /// No description provided for @sendingSpeed.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get sendingSpeed;

  /// No description provided for @receivingSpeed.
  ///
  /// In en, this message translates to:
  /// **'Receiving'**
  String get receivingSpeed;

  /// No description provided for @activeSessions.
  ///
  /// In en, this message translates to:
  /// **'{count} active'**
  String activeSessions(int count);

  /// No description provided for @noActiveTransfer.
  ///
  /// In en, this message translates to:
  /// **'Waiting for data'**
  String get noActiveTransfer;

  /// No description provided for @measureLink.
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get measureLink;

  /// No description provided for @probeTitle.
  ///
  /// In en, this message translates to:
  /// **'Connection test'**
  String get probeTitle;

  /// No description provided for @probeBody.
  ///
  /// In en, this message translates to:
  /// **'Measures raw TLS throughput between this device and the peer. It never appears in history.'**
  String get probeBody;

  /// No description provided for @probeStart.
  ///
  /// In en, this message translates to:
  /// **'Start test'**
  String get probeStart;

  /// No description provided for @probeAgain.
  ///
  /// In en, this message translates to:
  /// **'Test again'**
  String get probeAgain;

  /// No description provided for @probeBusy.
  ///
  /// In en, this message translates to:
  /// **'Another test is running'**
  String get probeBusy;

  /// No description provided for @probeSize.
  ///
  /// In en, this message translates to:
  /// **'Payload'**
  String get probeSize;

  /// No description provided for @probeSending.
  ///
  /// In en, this message translates to:
  /// **'Sending {size} over TLS 1.3…'**
  String probeSending(String size);

  /// No description provided for @probeNotRun.
  ///
  /// In en, this message translates to:
  /// **'No test for this device yet'**
  String get probeNotRun;

  /// No description provided for @probeFailed.
  ///
  /// In en, this message translates to:
  /// **'Connection test failed'**
  String get probeFailed;

  /// No description provided for @logsExported.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics saved to {path}'**
  String logsExported(String path);

  /// No description provided for @logsExportPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics were not saved: storage access is required. Allow storage access or choose a receive folder, then try again.'**
  String get logsExportPermissionDenied;

  /// No description provided for @logsExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics could not be saved: {error}'**
  String logsExportFailed(String error);

  /// No description provided for @noWarnings.
  ///
  /// In en, this message translates to:
  /// **'No warnings recorded.'**
  String get noWarnings;

  /// No description provided for @interfacesHint.
  ///
  /// In en, this message translates to:
  /// **'Addresses other devices can reach'**
  String get interfacesHint;

  /// No description provided for @port.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get port;

  /// No description provided for @portHint.
  ///
  /// In en, this message translates to:
  /// **'Listening port for transfers (1024–65535)'**
  String get portHint;

  /// No description provided for @portRestart.
  ///
  /// In en, this message translates to:
  /// **'Port saved — restart SparkDrop to apply'**
  String get portRestart;

  /// No description provided for @portInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a port between 1024 and 65535'**
  String get portInvalid;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to SparkDrop'**
  String get welcomeTitle;

  /// No description provided for @welcomeBody.
  ///
  /// In en, this message translates to:
  /// **'Transfer files directly between devices on your local network. No server, no account, no size limit.'**
  String get welcomeBody;

  /// No description provided for @welcomeSetup.
  ///
  /// In en, this message translates to:
  /// **'Quick setup'**
  String get welcomeSetup;

  /// No description provided for @welcomeSetupBody.
  ///
  /// In en, this message translates to:
  /// **'Choose your language and appearance. You can change these anytime in Settings.'**
  String get welcomeSetupBody;

  /// No description provided for @welcomeLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get welcomeLanguage;

  /// No description provided for @welcomeTheme.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get welcomeTheme;

  /// No description provided for @welcomeFolder.
  ///
  /// In en, this message translates to:
  /// **'Install folder'**
  String get welcomeFolder;

  /// No description provided for @welcomeFolderHint.
  ///
  /// In en, this message translates to:
  /// **'SparkDrop installs here and opens from the Desktop shortcut.'**
  String get welcomeFolderHint;

  /// No description provided for @welcomeChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get welcomeChooseFolder;

  /// No description provided for @welcomeReceiveFolder.
  ///
  /// In en, this message translates to:
  /// **'Receive folder'**
  String get welcomeReceiveFolder;

  /// No description provided for @welcomeReceiveFolderHint.
  ///
  /// In en, this message translates to:
  /// **'Completed receives are saved here. The default, Downloads/SparkDrop, is visible to every file manager.'**
  String get welcomeReceiveFolderHint;

  /// No description provided for @welcomeShortcut.
  ///
  /// In en, this message translates to:
  /// **'Create a Desktop shortcut'**
  String get welcomeShortcut;

  /// No description provided for @welcomeShortcutHint.
  ///
  /// In en, this message translates to:
  /// **'Add a SparkDrop shortcut to the Desktop.'**
  String get welcomeShortcutHint;

  /// No description provided for @welcomeStart.
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get welcomeStart;

  /// No description provided for @welcomeSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get welcomeSkip;

  /// No description provided for @welcomeInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get welcomeInstalling;

  /// No description provided for @welcomeInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not install: {error}'**
  String welcomeInstallFailed(String error);

  /// No description provided for @welcomeShortcutFailed.
  ///
  /// In en, this message translates to:
  /// **'Settings saved, but the Desktop shortcut could not be created.'**
  String get welcomeShortcutFailed;

  /// No description provided for @welcomeFeatureLocal.
  ///
  /// In en, this message translates to:
  /// **'No cloud'**
  String get welcomeFeatureLocal;

  /// No description provided for @welcomeFeatureEncrypted.
  ///
  /// In en, this message translates to:
  /// **'TLS 1.3 encrypted'**
  String get welcomeFeatureEncrypted;

  /// No description provided for @welcomeFeatureFast.
  ///
  /// In en, this message translates to:
  /// **'LAN speed'**
  String get welcomeFeatureFast;

  /// No description provided for @textPath.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get textPath;

  /// No description provided for @pastePath.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get pastePath;

  /// No description provided for @textPathTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter paths'**
  String get textPathTitle;

  /// No description provided for @pasteEmpty.
  ///
  /// In en, this message translates to:
  /// **'The clipboard has no file paths.'**
  String get pasteEmpty;

  /// No description provided for @pastePathTitle.
  ///
  /// In en, this message translates to:
  /// **'Paste a path'**
  String get pastePathTitle;

  /// No description provided for @pastePathHint.
  ///
  /// In en, this message translates to:
  /// **'Paste a file or folder path'**
  String get pastePathHint;

  /// No description provided for @pastePathHelp.
  ///
  /// In en, this message translates to:
  /// **'One path per line. You can paste several quoted paths at once.'**
  String get pastePathHelp;

  /// No description provided for @pasteFromClipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get pasteFromClipboard;

  /// No description provided for @addPath.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get addPath;

  /// No description provided for @createShortcut.
  ///
  /// In en, this message translates to:
  /// **'Create Desktop shortcut'**
  String get createShortcut;

  /// No description provided for @shortcutCreated.
  ///
  /// In en, this message translates to:
  /// **'SparkDrop shortcut created on the Desktop.'**
  String get shortcutCreated;

  /// No description provided for @shortcutFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not create the Desktop shortcut.'**
  String get shortcutFailed;

  /// No description provided for @connectionCenter.
  ///
  /// In en, this message translates to:
  /// **'Connection centre'**
  String get connectionCenter;

  /// No description provided for @connectionCenterSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Available links and the route to each device'**
  String get connectionCenterSubtitle;

  /// No description provided for @connectionLinks.
  ///
  /// In en, this message translates to:
  /// **'Available links'**
  String get connectionLinks;

  /// No description provided for @connectionLinksHint.
  ///
  /// In en, this message translates to:
  /// **'Share over Wi-Fi, Ethernet, USB, hotspot or Wi-Fi Direct'**
  String get connectionLinksHint;

  /// No description provided for @connectionPeers.
  ///
  /// In en, this message translates to:
  /// **'Routes to devices'**
  String get connectionPeers;

  /// No description provided for @connectionPeersHint.
  ///
  /// In en, this message translates to:
  /// **'Recommendations use measured speed, stability and latency'**
  String get connectionPeersHint;

  /// No description provided for @connectionNoLinks.
  ///
  /// In en, this message translates to:
  /// **'No links yet'**
  String get connectionNoLinks;

  /// No description provided for @connectionNoLinksBody.
  ///
  /// In en, this message translates to:
  /// **'Turn on Wi-Fi, plug in Ethernet or start a hotspot, then refresh.'**
  String get connectionNoLinksBody;

  /// No description provided for @connectionNoPeers.
  ///
  /// In en, this message translates to:
  /// **'No devices yet'**
  String get connectionNoPeers;

  /// No description provided for @connectionNoPeersBody.
  ///
  /// In en, this message translates to:
  /// **'Pair a device or enter an IP manually to see its routes.'**
  String get connectionNoPeersBody;

  /// No description provided for @connectionActions.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get connectionActions;

  /// No description provided for @connectionShareVia.
  ///
  /// In en, this message translates to:
  /// **'Share over this link'**
  String get connectionShareVia;

  /// No description provided for @connectionOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open network settings'**
  String get connectionOpenSettings;

  /// No description provided for @connectionRefreshLinks.
  ///
  /// In en, this message translates to:
  /// **'Refresh links'**
  String get connectionRefreshLinks;

  /// No description provided for @connectionManualIp.
  ///
  /// In en, this message translates to:
  /// **'Enter IP / Scan QR'**
  String get connectionManualIp;

  /// No description provided for @connectionLinkEmpty.
  ///
  /// In en, this message translates to:
  /// **'No route'**
  String get connectionLinkEmpty;

  /// No description provided for @openHotspotSettings.
  ///
  /// In en, this message translates to:
  /// **'Turn on hotspot'**
  String get openHotspotSettings;

  /// No description provided for @openWifiSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Wi-Fi'**
  String get openWifiSettings;

  /// No description provided for @usbHint.
  ///
  /// In en, this message translates to:
  /// **'Turn on USB tethering on the phone, then plug in the cable.'**
  String get usbHint;

  /// No description provided for @hotspotHint.
  ///
  /// In en, this message translates to:
  /// **'SparkDrop never toggles the hotspot itself; open system settings.'**
  String get hotspotHint;

  /// No description provided for @wifiDirectTitle.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi Direct'**
  String get wifiDirectTitle;

  /// No description provided for @wifiDirectCreate.
  ///
  /// In en, this message translates to:
  /// **'Create group'**
  String get wifiDirectCreate;

  /// No description provided for @wifiDirectJoin.
  ///
  /// In en, this message translates to:
  /// **'Find & join'**
  String get wifiDirectJoin;

  /// No description provided for @wifiDirectLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave group'**
  String get wifiDirectLeave;

  /// No description provided for @wifiDirectScanning.
  ///
  /// In en, this message translates to:
  /// **'Looking for Wi-Fi Direct groups…'**
  String get wifiDirectScanning;

  /// No description provided for @wifiDirectNoPeers.
  ///
  /// In en, this message translates to:
  /// **'No Wi-Fi Direct device found'**
  String get wifiDirectNoPeers;

  /// No description provided for @wifiDirectOwner.
  ///
  /// In en, this message translates to:
  /// **'Group owner'**
  String get wifiDirectOwner;

  /// No description provided for @wifiDirectClient.
  ///
  /// In en, this message translates to:
  /// **'Group client'**
  String get wifiDirectClient;

  /// No description provided for @wifiDirectGroupReady.
  ///
  /// In en, this message translates to:
  /// **'Group ready at {address}'**
  String wifiDirectGroupReady(String address);

  /// No description provided for @wifiDirectUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi Direct is Android only'**
  String get wifiDirectUnsupported;

  /// No description provided for @wifiDirectPermission.
  ///
  /// In en, this message translates to:
  /// **'Allow the nearby devices permission, then try again.'**
  String get wifiDirectPermission;

  /// No description provided for @wifiDirectError.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi Direct error: {error}'**
  String wifiDirectError(String error);

  /// No description provided for @routeAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get routeAuto;

  /// No description provided for @routeChange.
  ///
  /// In en, this message translates to:
  /// **'Change route'**
  String get routeChange;

  /// No description provided for @routePin.
  ///
  /// In en, this message translates to:
  /// **'Pin this route'**
  String get routePin;

  /// No description provided for @routePinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get routePinned;

  /// No description provided for @routeUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get routeUnpin;

  /// No description provided for @routeUseAnyway.
  ///
  /// In en, this message translates to:
  /// **'Use anyway'**
  String get routeUseAnyway;

  /// No description provided for @routeProbeAgain.
  ///
  /// In en, this message translates to:
  /// **'Measure again'**
  String get routeProbeAgain;

  /// No description provided for @routeAutoHint.
  ///
  /// In en, this message translates to:
  /// **'SparkDrop picks the fastest, most stable route'**
  String get routeAutoHint;

  /// No description provided for @routePinHint.
  ///
  /// In en, this message translates to:
  /// **'Pin one route for this device; unpin to return to automatic.'**
  String get routePinHint;

  /// No description provided for @routePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a route to {name}'**
  String routePickerTitle(String name);

  /// No description provided for @recommendBest.
  ///
  /// In en, this message translates to:
  /// **'Fastest and most stable'**
  String get recommendBest;

  /// No description provided for @recommendFastest.
  ///
  /// In en, this message translates to:
  /// **'Fastest of {count} routes · {speed}'**
  String recommendFastest(int count, String speed);

  /// No description provided for @recommendStable.
  ///
  /// In en, this message translates to:
  /// **'{ok}/{total} successful · RTT {rtt} ms'**
  String recommendStable(int ok, int total, int rtt);

  /// No description provided for @recommendOverall.
  ///
  /// In en, this message translates to:
  /// **'Balanced speed and stability'**
  String get recommendOverall;

  /// No description provided for @recommendColdStart.
  ///
  /// In en, this message translates to:
  /// **'Estimated from the link type; not measured yet'**
  String get recommendColdStart;

  /// No description provided for @recommendSlower.
  ///
  /// In en, this message translates to:
  /// **'About {factor}× slower than the recommendation'**
  String recommendSlower(String factor);

  /// No description provided for @recommendUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Could not connect on the last attempt'**
  String get recommendUnreachable;

  /// No description provided for @recommendPinned.
  ///
  /// In en, this message translates to:
  /// **'You chose this route'**
  String get recommendPinned;

  /// No description provided for @labelFastest.
  ///
  /// In en, this message translates to:
  /// **'Fastest'**
  String get labelFastest;

  /// No description provided for @labelStable.
  ///
  /// In en, this message translates to:
  /// **'Most stable'**
  String get labelStable;

  /// No description provided for @failoverSwitched.
  ///
  /// In en, this message translates to:
  /// **'Switched to {link}'**
  String failoverSwitched(String link);

  /// No description provided for @failoverNoRoute.
  ///
  /// In en, this message translates to:
  /// **'No other route to switch to'**
  String get failoverNoRoute;

  /// No description provided for @linkWifi.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi'**
  String get linkWifi;

  /// No description provided for @linkEthernet.
  ///
  /// In en, this message translates to:
  /// **'Ethernet'**
  String get linkEthernet;

  /// No description provided for @linkUsb.
  ///
  /// In en, this message translates to:
  /// **'USB'**
  String get linkUsb;

  /// No description provided for @linkHotspot.
  ///
  /// In en, this message translates to:
  /// **'Hotspot'**
  String get linkHotspot;

  /// No description provided for @linkWifiDirect.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi Direct'**
  String get linkWifiDirect;

  /// No description provided for @linkManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get linkManual;

  /// No description provided for @linkUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get linkUnknown;

  /// No description provided for @linkNoMeasurement.
  ///
  /// In en, this message translates to:
  /// **'Not measured'**
  String get linkNoMeasurement;

  /// No description provided for @linkMeasured.
  ///
  /// In en, this message translates to:
  /// **'{mbps} MB/s · RTT {rtt} ms'**
  String linkMeasured(String mbps, int rtt);

  /// No description provided for @linkSpeed.
  ///
  /// In en, this message translates to:
  /// **'Link speed'**
  String get linkSpeed;

  /// No description provided for @linkInfoHint.
  ///
  /// In en, this message translates to:
  /// **'SSID, band, channel and link rate reported by the OS'**
  String get linkInfoHint;

  /// No description provided for @transferProfile.
  ///
  /// In en, this message translates to:
  /// **'Transfer profile'**
  String get transferProfile;

  /// No description provided for @profileAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get profileAuto;

  /// No description provided for @profileWeakWifi.
  ///
  /// In en, this message translates to:
  /// **'Weak Wi-Fi'**
  String get profileWeakWifi;

  /// No description provided for @profileFastLan.
  ///
  /// In en, this message translates to:
  /// **'Fast LAN'**
  String get profileFastLan;

  /// No description provided for @profileCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get profileCustom;

  /// No description provided for @profileHint.
  ///
  /// In en, this message translates to:
  /// **'Auto adapts; weak Wi-Fi uses fewer streams; fast LAN uses eight.'**
  String get profileHint;

  /// No description provided for @autoSelectRoutes.
  ///
  /// In en, this message translates to:
  /// **'Choose routes automatically'**
  String get autoSelectRoutes;

  /// No description provided for @autoSelectRoutesHint.
  ///
  /// In en, this message translates to:
  /// **'Pick the fastest, most stable route; override per device'**
  String get autoSelectRoutesHint;

  /// No description provided for @diagnosticsSparkline.
  ///
  /// In en, this message translates to:
  /// **'Last 60 seconds'**
  String get diagnosticsSparkline;

  /// No description provided for @conversationNote.
  ///
  /// In en, this message translates to:
  /// **'Messages are stored on this device · TLS 1.3'**
  String get conversationNote;

  /// No description provided for @conversations.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get conversations;

  /// No description provided for @endSession.
  ///
  /// In en, this message translates to:
  /// **'End session'**
  String get endSession;

  /// No description provided for @endSessionTitle.
  ///
  /// In en, this message translates to:
  /// **'End this session?'**
  String get endSessionTitle;

  /// No description provided for @endSessionBody.
  ///
  /// In en, this message translates to:
  /// **'Active transfers are cancelled, incoming offers are rejected, and the local chat history on this device is cleared.'**
  String get endSessionBody;

  /// No description provided for @endSessionAction.
  ///
  /// In en, this message translates to:
  /// **'End & clear'**
  String get endSessionAction;

  /// No description provided for @sessionCleared.
  ///
  /// In en, this message translates to:
  /// **'Session ended and cleared'**
  String get sessionCleared;

  /// No description provided for @noConversationTitle.
  ///
  /// In en, this message translates to:
  /// **'No device nearby yet'**
  String get noConversationTitle;

  /// No description provided for @noConversationBody.
  ///
  /// In en, this message translates to:
  /// **'Pair a device or turn on SparkDrop on another machine on the same network.'**
  String get noConversationBody;

  /// No description provided for @noMessagesTitle.
  ///
  /// In en, this message translates to:
  /// **'Start the conversation'**
  String get noMessagesTitle;

  /// No description provided for @noMessagesBody.
  ///
  /// In en, this message translates to:
  /// **'Chat or send files like a messaging app. The other device only receives files when it accepts, or automatically when it is a trusted device.'**
  String get noMessagesBody;

  /// No description provided for @composerHint.
  ///
  /// In en, this message translates to:
  /// **'Message {name}…'**
  String composerHint(String name);

  /// No description provided for @composerOffline.
  ///
  /// In en, this message translates to:
  /// **'{name} is offline'**
  String composerOffline(String name);

  /// No description provided for @pairToChatTitle.
  ///
  /// In en, this message translates to:
  /// **'Pair to chat'**
  String get pairToChatTitle;

  /// No description provided for @pairToChatBody.
  ///
  /// In en, this message translates to:
  /// **'Chat requires a paired device. You can still send files to {name} without pairing — the receiver will be asked to accept. Pair with a PIN or QR code to enable chat.'**
  String pairToChatBody(String name);

  /// No description provided for @pairNow.
  ///
  /// In en, this message translates to:
  /// **'Pair now'**
  String get pairNow;

  /// No description provided for @unpairedLabel.
  ///
  /// In en, this message translates to:
  /// **'Not paired'**
  String get unpairedLabel;

  /// No description provided for @sendAction.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get sendAction;

  /// No description provided for @messageSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get messageSending;

  /// No description provided for @messageDelivered.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get messageDelivered;

  /// No description provided for @messageFailedSend.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get messageFailedSend;

  /// No description provided for @retryAction.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryAction;

  /// No description provided for @deleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete message'**
  String get deleteMessage;

  /// No description provided for @youLabel.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get youLabel;

  /// No description provided for @previewOutgoing.
  ///
  /// In en, this message translates to:
  /// **'You: {text}'**
  String previewOutgoing(String text);

  /// No description provided for @attachmentKindImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get attachmentKindImage;

  /// No description provided for @attachmentKindVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get attachmentKindVideo;

  /// No description provided for @attachmentKindAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get attachmentKindAudio;

  /// No description provided for @attachmentKindFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get attachmentKindFile;

  /// No description provided for @unreadMessages.
  ///
  /// In en, this message translates to:
  /// **'{count} unread messages'**
  String unreadMessages(int count);

  /// No description provided for @chooseFilesAction.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get chooseFilesAction;

  /// No description provided for @chooseFolderAction.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get chooseFolderAction;

  /// No description provided for @enterPathAction.
  ///
  /// In en, this message translates to:
  /// **'Path or text'**
  String get enterPathAction;

  /// No description provided for @pastePathAction.
  ///
  /// In en, this message translates to:
  /// **'Paste path'**
  String get pastePathAction;

  /// No description provided for @incomingRequest.
  ///
  /// In en, this message translates to:
  /// **'Wants to send files'**
  String get incomingRequest;

  /// No description provided for @waitingConsent.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your consent'**
  String get waitingConsent;

  /// No description provided for @receivingAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto-accept · trusted device'**
  String get receivingAuto;

  /// No description provided for @trustedAutoHint.
  ///
  /// In en, this message translates to:
  /// **'Trusted devices with auto-accept enabled receive without prompts.'**
  String get trustedAutoHint;

  /// No description provided for @sessionActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get sessionActive;

  /// No description provided for @messageSentTitle.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get messageSentTitle;

  /// No description provided for @messageReceivedTitle.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get messageReceivedTitle;

  /// No description provided for @messageFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get messageFailedTitle;

  /// No description provided for @filesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} files'**
  String filesCount(int count);

  /// No description provided for @sendTo.
  ///
  /// In en, this message translates to:
  /// **'Send to {name}'**
  String sendTo(String name);

  /// No description provided for @historyRowHint.
  ///
  /// In en, this message translates to:
  /// **'Recent sessions kept by the node'**
  String get historyRowHint;

  /// No description provided for @devicesRowHint.
  ///
  /// In en, this message translates to:
  /// **'Pair, forget or inspect known devices'**
  String get devicesRowHint;

  /// No description provided for @connectionRowHint.
  ///
  /// In en, this message translates to:
  /// **'Local links, Wi-Fi Direct and manual pairing'**
  String get connectionRowHint;

  /// No description provided for @openSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get openSettings;

  /// No description provided for @noActivityPreview.
  ///
  /// In en, this message translates to:
  /// **'No messages yet'**
  String get noActivityPreview;

  /// No description provided for @activeNow.
  ///
  /// In en, this message translates to:
  /// **'Transferring'**
  String get activeNow;

  /// No description provided for @offersWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count} requests'**
  String offersWaiting(int count);

  /// No description provided for @tabHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// No description provided for @tabDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get tabDevices;

  /// No description provided for @tabSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get tabSettings;

  /// No description provided for @devicesSegmentDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get devicesSegmentDevices;

  /// No description provided for @devicesSegmentMedia.
  ///
  /// In en, this message translates to:
  /// **'Media'**
  String get devicesSegmentMedia;

  /// No description provided for @homeTitle.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeTitle;

  /// No description provided for @homeGreetingMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning, {name}'**
  String homeGreetingMorning(String name);

  /// No description provided for @homeGreetingNoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon, {name}'**
  String homeGreetingNoon(String name);

  /// No description provided for @homeGreetingAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon, {name}'**
  String homeGreetingAfternoon(String name);

  /// No description provided for @homeGreetingEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening, {name}'**
  String homeGreetingEvening(String name);

  /// No description provided for @homeLead.
  ///
  /// In en, this message translates to:
  /// **'This machine, live work and what you received.'**
  String get homeLead;

  /// No description provided for @homeStatusOnline.
  ///
  /// In en, this message translates to:
  /// **'{count} online'**
  String homeStatusOnline(int count);

  /// No description provided for @homeStatusReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to receive'**
  String get homeStatusReady;

  /// No description provided for @homeReceiveFolder.
  ///
  /// In en, this message translates to:
  /// **'Saving to'**
  String get homeReceiveFolder;

  /// No description provided for @homeSendAction.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get homeSendAction;

  /// No description provided for @homePairAction.
  ///
  /// In en, this message translates to:
  /// **'Pair device'**
  String get homePairAction;

  /// No description provided for @homeOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get homeOpenFolder;

  /// No description provided for @homeActiveSection.
  ///
  /// In en, this message translates to:
  /// **'Happening now'**
  String get homeActiveSection;

  /// No description provided for @homeDevicesSection.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get homeDevicesSection;

  /// No description provided for @homeSeeAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get homeSeeAll;

  /// No description provided for @homeNoPeers.
  ///
  /// In en, this message translates to:
  /// **'No device yet. Pair one, or open SparkDrop on another machine.'**
  String get homeNoPeers;

  /// No description provided for @homeRecentMediaSection.
  ///
  /// In en, this message translates to:
  /// **'Recently received'**
  String get homeRecentMediaSection;

  /// No description provided for @homeRecentMediaHint.
  ///
  /// In en, this message translates to:
  /// **'Every saved file is checked against disk'**
  String get homeRecentMediaHint;

  /// No description provided for @homeDevicePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Send to'**
  String get homeDevicePickerTitle;

  /// No description provided for @mediaTitle.
  ///
  /// In en, this message translates to:
  /// **'Received media'**
  String get mediaTitle;

  /// No description provided for @mediaSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Saved to disk, checked live'**
  String get mediaSubtitle;

  /// No description provided for @mediaEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing received yet'**
  String get mediaEmptyTitle;

  /// No description provided for @mediaEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Accepted transfers appear here with the folder they were saved to.'**
  String get mediaEmptyBody;

  /// No description provided for @mediaIssuesTitle.
  ///
  /// In en, this message translates to:
  /// **'Some saved files are gone or changed'**
  String get mediaIssuesTitle;

  /// No description provided for @mediaIssuesBody.
  ///
  /// In en, this message translates to:
  /// **'{missing} deleted · {changed} changed'**
  String mediaIssuesBody(int missing, int changed);

  /// No description provided for @mediaSavedTo.
  ///
  /// In en, this message translates to:
  /// **'Saved to'**
  String get mediaSavedTo;

  /// No description provided for @mediaOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get mediaOpen;

  /// No description provided for @mediaReveal.
  ///
  /// In en, this message translates to:
  /// **'Show in folder'**
  String get mediaReveal;

  /// No description provided for @mediaRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get mediaRemove;

  /// No description provided for @mediaRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this entry?'**
  String get mediaRemoveTitle;

  /// No description provided for @mediaRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'Only the history entry is removed. The file stays on disk.'**
  String get mediaRemoveBody;

  /// No description provided for @mediaRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from the list'**
  String get mediaRemoved;

  /// No description provided for @mediaStatusOk.
  ///
  /// In en, this message translates to:
  /// **'On disk'**
  String get mediaStatusOk;

  /// No description provided for @mediaStatusMissing.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get mediaStatusMissing;

  /// No description provided for @mediaStatusModified.
  ///
  /// In en, this message translates to:
  /// **'Changed'**
  String get mediaStatusModified;

  /// No description provided for @mediaStatusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unverified'**
  String get mediaStatusUnknown;

  /// No description provided for @mediaReceivedAt.
  ///
  /// In en, this message translates to:
  /// **'Received {when}'**
  String mediaReceivedAt(String when);

  /// No description provided for @mediaAllItemsOk.
  ///
  /// In en, this message translates to:
  /// **'All files match what was received'**
  String get mediaAllItemsOk;

  /// No description provided for @mediaItemMissing.
  ///
  /// In en, this message translates to:
  /// **'Deleted from disk'**
  String get mediaItemMissing;

  /// No description provided for @mediaItemModified.
  ///
  /// In en, this message translates to:
  /// **'Size or date changed'**
  String get mediaItemModified;

  /// No description provided for @mediaItemUnknown.
  ///
  /// In en, this message translates to:
  /// **'Received before file checks existed'**
  String get mediaItemUnknown;

  /// No description provided for @trustedTitle.
  ///
  /// In en, this message translates to:
  /// **'Trusted devices'**
  String get trustedTitle;

  /// No description provided for @watchNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get watchNow;

  /// No description provided for @languageVietnamese.
  ///
  /// In en, this message translates to:
  /// **'Tiếng Việt'**
  String get languageVietnamese;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'vi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'vi':
      return AppLocalizationsVi();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
