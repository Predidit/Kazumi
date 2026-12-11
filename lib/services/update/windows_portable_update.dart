import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The helper stages and verifies the ZIP before asking the app to quit.
Future<void> prepareWindowsPortableUpdate(String zip, String sha256) async {
  final exe = Platform.resolvedExecutable;
  final script = p.join(p.dirname(exe), 'data', 'update_portable.ps1');
  final shell = p.join(Platform.environment['SystemRoot']!, 'System32',
      'WindowsPowerShell', 'v1.0', 'powershell.exe');
  final session = await Directory.systemTemp.createTemp('kazumi-update-');
  Process? helper;
  try {
    // Normal mode supplies redirected pipes and CREATE_NO_WINDOW on Windows.
    final process = helper = await Process.start(
      shell,
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script,
      ],
      workingDirectory: Directory.systemTemp.path,
      environment: {
        'KAZUMI_UPDATE_EXE': exe,
        'KAZUMI_UPDATE_PID': pid.toString(),
        'KAZUMI_UPDATE_ZIP': zip,
        'KAZUMI_UPDATE_SHA256': sha256,
        'KAZUMI_UPDATE_SESSION': session.path,
        'KAZUMI_UPDATE_NOTIFY': '1',
      },
    );
    await process.stdin.close();
    // PowerShell startup errors can use the system encoding. The helper writes
    // its status to redirected stdout in UTF-8.
    final errors = process.stderr.transform(systemEncoding.decoder).join();
    Future<void> waitUntilReady() async {
      final status = await process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .firstWhere((line) => line.isNotEmpty, orElse: () => '');
      if (status != 'READY') {
        throw ProcessException(
            shell, [script], status.isEmpty ? await errors : status);
      }
    }

    await waitUntilReady().timeout(const Duration(minutes: 2));
    // The helper commits only after it sees both this marker and app exit.
    await File(p.join(session.path, 'apply')).create(exclusive: true);
  } catch (_) {
    helper?.kill();
    try {
      await session.delete();
    } on FileSystemException {
      // The helper also removes its session directory when it exits.
    }
    rethrow;
  }
}
