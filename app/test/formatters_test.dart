import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/utils/formatters.dart';

void main() {
  group('formatBytes', () {
    test('uses decimal units', () {
      expect(formatBytes(999), '999 B');
      expect(formatBytes(1500), '1.5 KB');
      expect(formatBytes(2800000000), '2.8 GB');
      expect(formatBytes(1400000000000), '1.4 TB');
    });

    test('drops decimals above one hundred', () {
      expect(formatBytes(123456), '123 KB');
    });
  });

  group('formatSpeed', () {
    test('handles idle and active rates', () {
      expect(formatSpeed(0), '—');
      expect(formatSpeed(86400000), '86.4 MB/s');
    });
  });

  group('formatEta', () {
    test('formats seconds, minutes and hours', () {
      expect(formatEta(0), '—');
      expect(formatEta(18), '18s');
      expect(formatEta(90), '1m 30s');
      expect(formatEta(120), '2m');
      expect(formatEta(3900), '1h 5m');
    });
  });

  group('formatCount', () {
    test('compacts large counts', () {
      expect(formatCount(480), '480');
      expect(formatCount(1200), '1.2k');
      expect(formatCount(24000), '24k');
      expect(formatCount(3400000), '3.4M');
    });
  });

  group('shortFingerprint', () {
    test('groups the first eight hex characters', () {
      expect(shortFingerprint('A1B2C3D4E5F60718'), 'A1B2 C3D4…');
      expect(shortFingerprint('a1-b2-c3'), 'A1B2C3');
    });
  });

  group('greetingFor', () {
    test('changes with the hour in both languages', () {
      expect(
        greetingFor(DateTime(2026, 1, 1, 8), vietnamese: true),
        'Chào buổi sáng',
      );
      expect(
        greetingFor(DateTime(2026, 1, 1, 20), vietnamese: true),
        'Chào buổi tối',
      );
      expect(
        greetingFor(DateTime(2026, 1, 1, 8), vietnamese: false),
        'Good morning',
      );
      expect(
        greetingFor(DateTime(2026, 1, 1, 20), vietnamese: false),
        'Good evening',
      );
    });
  });
}
