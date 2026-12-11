import 'package:flutter_test/flutter_test.dart';
import 'package:memories/features/settings/domain/version_compare.dart';

void main() {
  group('compareVersions', () {
    test('detects newer minor and patch versions', () {
      expect(compareVersions('0.2.0', '0.1.0'), greaterThan(0));
      expect(compareVersions('0.1.10', '0.1.9'), greaterThan(0));
      expect(compareVersions('1.0', '0.9.9'), greaterThan(0));
    });

    test('handles v prefix and pre-release suffix', () {
      expect(compareVersions('v1.0.0', '1.0.0'), equals(0));
      expect(compareVersions('1.0.0-beta', '1.0.0'), equals(0));
      expect(compareVersions('0.1.0', '0.2.0'), lessThan(0));
    });
  });
}
