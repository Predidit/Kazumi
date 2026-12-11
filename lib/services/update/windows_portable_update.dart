import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:path/path.dart' as p;

const _updaterName = 'kazumi_update.exe';

/// Extracts the update next to the installation directory and starts the
/// updater, which swaps the two directories after the app exits.
///
/// Returns an error message if the update cannot be started.
Future<String?> prepareWindowsPortableUpdate(String zip) async {
  final appDir = p.dirname(Platform.resolvedExecutable);
  final parent = p.dirname(appDir);
  final prefix = '.${p.basename(appDir)}.kazumi-';
  Directory? staging;
  Process? updater;
  try {
    if (p.equals(parent, appDir)) {
      throw FileSystemException('Cannot update a volume root', appDir);
    }
    await _deleteEntries(parent, prefix);
    await _deleteEntries(Directory.systemTemp.path, 'kazumi-update-');
    staging = await Directory(parent).createTemp('${prefix}staging-');
    final target = staging.path;
    await Isolate.run(() => _extract(zip, target));

    // The updater cannot run from the directory it renames.
    final session = await Directory.systemTemp.createTemp('kazumi-update-');
    final exe = await File(p.join(appDir, _updaterName))
        .copy(p.join(session.path, _updaterName));
    updater = await Process.start(
      exe.path,
      ['--pid', '$pid', '--app-dir', appDir, '--staging', target],
      workingDirectory: session.path,
    );
    await updater.stdin.close();
    unawaited(updater.stderr.drain<void>());
    final status = await updater.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '')
        .timeout(const Duration(seconds: 30));
    if (status != 'READY') {
      throw ProcessException(exe.path, const [], status);
    }
  } catch (e) {
    KazumiLogger().e('Update: portable update failed', error: e);
    updater?.kill();
    if (staging != null) await _delete(staging);
    return switch (e) {
      TimeoutException() => '准备更新超时，可打开压缩包手动安装。',
      ProcessException(:final message) when message.startsWith('ERROR ') =>
        message.substring(6),
      _ => '无法启动自动更新，可打开压缩包手动安装。',
    };
  }
  await _delete(File(zip));
  return null;
}

void _extract(String zip, String target) {
  final input = InputFileStream(zip);
  try {
    for (final entry in ZipDecoder().decodeStream(input)) {
      final path = p.normalize(p.join(target, entry.name));
      if (entry.isSymbolicLink || !p.isWithin(target, path)) {
        throw FormatException('Unexpected ZIP entry', entry.name);
      }
      if (entry.isDirectory) {
        Directory(path).createSync(recursive: true);
        continue;
      }
      Directory(p.dirname(path)).createSync(recursive: true);
      final output = OutputFileStream(path);
      try {
        entry.writeContent(output);
      } finally {
        output.closeSync();
      }
    }
  } finally {
    input.closeSync();
  }
}

Future<void> _deleteEntries(String dir, String prefix) async {
  try {
    await for (final entity in Directory(dir).list()) {
      if (p.basename(entity.path).startsWith(prefix)) await _delete(entity);
    }
  } on FileSystemException catch (_) {}
}

Future<void> _delete(FileSystemEntity entity) async {
  try {
    await entity.delete(recursive: true);
  } on FileSystemException catch (_) {}
}
