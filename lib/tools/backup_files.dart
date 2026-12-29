import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:preconnect/tools/app_paths.dart';
import 'package:share_plus/share_plus.dart';

class BackupFiles {
  const BackupFiles();

  static const String _mimeType = 'application/json';

  Future<void> share(String content, String name, Rect? origin) async {
    final XFile file;
    if (kIsWeb) {
      file = XFile.fromData(
        utf8.encode(content),
        mimeType: _mimeType,
        name: name,
      );
    } else {
      final directory = await AppPaths.temporaryDirectory();
      final export = File('${directory.path}/$name');
      await export.writeAsString(content, flush: true);
      file = XFile(export.path, mimeType: _mimeType, name: name);
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [file],
        fileNameOverrides: [name],
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<XFile?> pick() => openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'PreConnect Backup',
        extensions: ['json'],
        mimeTypes: [_mimeType],
        uniformTypeIdentifiers: ['public.json'],
      ),
    ],
  );
}
