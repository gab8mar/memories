import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memories/core/utils/error_messages.dart';

void main() {
  group('friendlyErrorMessage', () {
    test('hides Java stacktraces from PlatformException', () {
      final err = PlatformException(
        code: '1',
        message: 'java.lang.IllegalStateException: Cursor closed',
        details: 'java.lang.RuntimeException\n\tat com.fluttercandies.PM',
      );
      final msg = friendlyErrorMessage(
        err,
        fallback: 'No se pudieron cargar tus fotos.',
      );
      expect(msg.toLowerCase(), isNot(contains('java')));
      expect(msg, 'No se pudieron cargar tus fotos.');
    });

    test('maps permission and network errors clearly', () {
      final permErr = PlatformException(
        code: 'EPERM',
        message: 'java.lang.SecurityException: Permission denied',
      );
      expect(
        friendlyErrorMessage(permErr),
        'No se tienen permisos suficientes para acceder a este archivo.',
      );

      expect(
        friendlyErrorMessage(const SocketException('No route to host')),
        'No se pudo conectar. Verifica tu conexión a internet.',
      );
    });
  });
}
