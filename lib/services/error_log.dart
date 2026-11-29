import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Small local error log — no network, no account. On Android it lives in
/// the app's external files dir so it can be pulled without root:
///   adb pull /sdcard/Android/data/com.kivo.tv/files/kivo-errors.log
/// Rotates to `kivo-errors.log.1` past [_maxBytes], so at most ~2× that.
class ErrorLog {
  ErrorLog._();
  static final instance = ErrorLog._();

  static const _maxBytes = 256 * 1024;
  static const _maxStackLines = 8;

  late final Future<File?> _file = _open();

  /// Serializes writes so concurrent records never interleave or race the
  /// rotation.
  Future<void> _tail = Future.value();

  static Future<File?> _open() async {
    try {
      Directory? dir;
      try {
        dir = await getExternalStorageDirectory();
      } on UnsupportedError {
        // Desktop: no external storage concept.
      }
      dir ??= await getApplicationSupportDirectory();
      return File(p.join(dir.path, 'kivo-errors.log'));
    } catch (_) {
      return null;
    }
  }

  /// Stream URLs carry short-lived access tokens in their query string; keep
  /// them out of the file.
  static final _query = RegExp(r'\?\S*');

  void record(String context, [Object? error, StackTrace? stack]) {
    final b = StringBuffer()
      ..write(DateTime.now().toIso8601String())
      ..write(' ')
      ..write(context);
    if (error != null) b.write(': ${'$error'.replaceAll(_query, '?…')}');
    b.writeln();
    if (stack != null) {
      final lines = '$stack'.trimRight().split('\n');
      for (final l in lines.take(_maxStackLines)) {
        b.writeln('    $l');
      }
    }
    final entry = b.toString();
    debugPrint(entry);
    _tail = _tail.then((_) => _write(entry)).catchError((_) {});
  }

  Future<void> _write(String entry) async {
    final f = await _file;
    if (f == null) return;
    if (await f.exists() && await f.length() > _maxBytes) {
      await f.rename('${f.path}.1');
    }
    await f.writeAsString(entry, mode: FileMode.append, flush: true);
  }
}
