import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The helper stages and verifies the ZIP before asking the app to quit.
Future<void> prepareWindowsPortableUpdate(String zip, String sha256) async {
  final exe = Platform.resolvedExecutable;
  final script = await File(
    p.join(p.dirname(exe), 'data', 'update_portable.ps1'),
  ).readAsString();
  final shell = p.join(Platform.environment['SystemRoot']!, 'System32',
      'WindowsPowerShell', 'v1.0', 'powershell.exe');
  final helper = await Process.start(
    shell,
    ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', script],
    workingDirectory: Directory.systemTemp.path,
    environment: {
      'KAZUMI_UPDATE_EXE': exe,
      'KAZUMI_UPDATE_PID': pid.toString(),
      'KAZUMI_UPDATE_ZIP': zip,
      'KAZUMI_UPDATE_SHA256': sha256,
      'KAZUMI_UPDATE_NOTIFY': '1',
    },
    mode: ProcessStartMode.detachedWithStdio,
  );
  final errors = helper.stderr.transform(systemEncoding.decoder).join();
  try {
    final status = await helper.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    if (status != 'READY') {
      throw StateError(status.isEmpty ? await errors : status);
    }
    helper.stdin.writeln('APPLY');
    await helper.stdin.flush();
  } finally {
    await helper.stdin.close();
  }
}
