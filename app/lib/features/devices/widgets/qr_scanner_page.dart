import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sparkdrop/core/theme/tokens.dart';
import 'package:sparkdrop/l10n/generated/app_localizations.dart';

/// Full-screen camera scanner for `sparkdrop://pair?...` QR codes.
///
/// Only shown on platforms where `mobile_scanner` has a camera backend. The
/// desktop builds fall back to pasting the link (see [PairDeviceDialog]).
class QrScannerPage extends StatefulWidget {
  const QrScannerPage({super.key});

  static Future<String?> show(BuildContext context) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        fullscreenDialog: true,
        builder: (context) => const QrScannerPage(),
      ),
    );
  }

  @override
  State<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<QrScannerPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value == null || !value.startsWith('sparkdrop://pair')) continue;
      _handled = true;
      Navigator.of(context).pop(value);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(l10n.pairScanTitle),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) {
              final palette = SparkPalette.of(context);
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(SparkSpacing.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.no_photography_rounded,
                        size: 36,
                        color: palette.textTertiary,
                      ),
                      const SizedBox(height: SparkSpacing.md),
                      Text(
                        l10n.pairCameraUnavailable,
                        textAlign: TextAlign.center,
                        style: text.bodyMedium?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: SparkSpacing.lg),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(l10n.commonClose),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.45),
                  width: 72,
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(
                SparkSpacing.xl,
                SparkSpacing.lg,
                SparkSpacing.xl,
                SparkSpacing.xxxl,
              ),
              color: Colors.black.withValues(alpha: 0.65),
              child: Text(
                l10n.pairScanHint,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
