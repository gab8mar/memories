import 'dart:io';

import 'package:flutter/services.dart';

String friendlyErrorMessage(
  Object error, {
  String fallback = 'Ocurrió un error inesperado. Intenta de nuevo.',
}) {
  if (error is SocketException) {
    return 'No se pudo conectar. Verifica tu conexión a internet.';
  }
  if (error is HttpException) {
    return error.message;
  }

  final raw = error is PlatformException
      ? '${error.code} ${error.message ?? ''} ${error.details ?? ''}'
      : error.toString();
  final lower = raw.toLowerCase();

  if (lower.contains('permission') ||
      lower.contains('securityexception') ||
      lower.contains('access denied')) {
    return 'No se tienen permisos suficientes para acceder a este archivo.';
  }
  if (lower.contains('filenotfound') ||
      lower.contains('enoent') ||
      lower.contains('no such file')) {
    return 'El archivo ya no se encuentra disponible en el dispositivo.';
  }
  if (lower.contains('java.') ||
      lower.contains('exception:') ||
      lower.contains('platformexception') ||
      lower.contains('\n\tat ') ||
      raw.length > 180) {
    return fallback;
  }
  return fallback;
}
