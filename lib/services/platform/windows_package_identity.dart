import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// A process keeps the same Windows package identity throughout its lifetime.
final String? currentPackageFamilyName =
    Platform.isWindows ? _readPackageFamilyName() : null;

final _getCurrentPackageFamilyName = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<Int32 Function(Pointer<Uint32>, Pointer<Utf16>),
        int Function(Pointer<Uint32>, Pointer<Utf16>)>(
  'GetCurrentPackageFamilyName',
);

String? _readPackageFamilyName() => using((arena) {
      final length = arena<Uint32>();
      if (_getCurrentPackageFamilyName(length, nullptr) !=
          ERROR_INSUFFICIENT_BUFFER) {
        return null;
      }
      final name = arena<Uint16>(length.value).cast<Utf16>();
      if (_getCurrentPackageFamilyName(length, name) != ERROR_SUCCESS) {
        return null;
      }
      return name.toDartString();
    });
