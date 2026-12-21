import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Win32 `DATA_BLOB` (DWORD cbData; BYTE* pbData).
final class DataBlob extends Struct {
  @Uint32()
  external int cbData;

  external Pointer<Uint8> pbData;
}

typedef _CryptProtectDataNative = Int32 Function(
  Pointer<DataBlob> pDataIn,
  Pointer<Utf16> szDataDescr,
  Pointer<DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<DataBlob> pDataOut,
);
typedef _CryptProtectDataDart = int Function(
  Pointer<DataBlob> pDataIn,
  Pointer<Utf16> szDataDescr,
  Pointer<DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<DataBlob> pDataOut,
);

typedef _CryptUnprotectDataNative = Int32 Function(
  Pointer<DataBlob> pDataIn,
  Pointer<Pointer<Utf16>> ppszDataDescr,
  Pointer<DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  Uint32 dwFlags,
  Pointer<DataBlob> pDataOut,
);
typedef _CryptUnprotectDataDart = int Function(
  Pointer<DataBlob> pDataIn,
  Pointer<Pointer<Utf16>> ppszDataDescr,
  Pointer<DataBlob> pOptionalEntropy,
  Pointer<Void> pvReserved,
  Pointer<Void> pPromptStruct,
  int dwFlags,
  Pointer<DataBlob> pDataOut,
);

typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void> hMem);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void> hMem);

typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();

class WindowsDpapiException implements Exception {
  final String operation;
  final int errorCode;

  const WindowsDpapiException(this.operation, this.errorCode);

  @override
  String toString() =>
      'WindowsDpapiException: $operation failed (Win32 error $errorCode)';
}

/// Windows DPAPI (`CryptProtectData` / `CryptUnprotectData`) with
/// `CRYPTPROTECT_UI_FORBIDDEN` in the default CurrentUser scope.
class WindowsDpapi {
  static const int _uiForbidden = 0x1;

  static bool get isSupported => Platform.isWindows;

  final DynamicLibrary _crypt32;
  final DynamicLibrary _kernel32;

  WindowsDpapi._(this._crypt32, this._kernel32);

  factory WindowsDpapi() {
    if (!isSupported) {
      throw UnsupportedError('Windows DPAPI is only available on Windows.');
    }
    return WindowsDpapi._(
      DynamicLibrary.open('crypt32.dll'),
      DynamicLibrary.open('kernel32.dll'),
    );
  }

  late final _CryptProtectDataDart _cryptProtectData =
      _crypt32.lookupFunction<_CryptProtectDataNative, _CryptProtectDataDart>(
    'CryptProtectData',
  );
  late final _CryptUnprotectDataDart _cryptUnprotectData =
      _crypt32.lookupFunction<_CryptUnprotectDataNative,
          _CryptUnprotectDataDart>('CryptUnprotectData');
  late final _LocalFreeDart _localFree =
      _kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');
  late final _GetLastErrorDart _getLastError =
      _kernel32.lookupFunction<_GetLastErrorNative, _GetLastErrorDart>(
    'GetLastError',
  );

  Uint8List protect(Uint8List plaintext) {
    final inputBlob = calloc<DataBlob>();
    final outputBlob = calloc<DataBlob>();
    final inputData = calloc<Uint8>(plaintext.isEmpty ? 1 : plaintext.length);
    try {
      if (plaintext.isNotEmpty) {
        inputData.asTypedList(plaintext.length).setAll(0, plaintext);
      }
      inputBlob.ref.cbData = plaintext.length;
      inputBlob.ref.pbData = inputData;

      final ok = _cryptProtectData(
        inputBlob,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        _uiForbidden,
        outputBlob,
      );
      if (ok == 0) {
        throw WindowsDpapiException('CryptProtectData', _getLastError());
      }
      return Uint8List.fromList(
        outputBlob.ref.pbData.asTypedList(outputBlob.ref.cbData),
      );
    } finally {
      if (outputBlob.ref.pbData != nullptr) {
        _localFree(outputBlob.ref.pbData.cast());
      }
      calloc.free(inputData);
      calloc.free(inputBlob);
      calloc.free(outputBlob);
    }
  }

  Uint8List unprotect(Uint8List protected) {
    final inputBlob = calloc<DataBlob>();
    final outputBlob = calloc<DataBlob>();
    final inputData = calloc<Uint8>(protected.isEmpty ? 1 : protected.length);
    try {
      if (protected.isNotEmpty) {
        inputData.asTypedList(protected.length).setAll(0, protected);
      }
      inputBlob.ref.cbData = protected.length;
      inputBlob.ref.pbData = inputData;

      final ok = _cryptUnprotectData(
        inputBlob,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
        _uiForbidden,
        outputBlob,
      );
      if (ok == 0) {
        throw WindowsDpapiException('CryptUnprotectData', _getLastError());
      }
      return Uint8List.fromList(
        outputBlob.ref.pbData.asTypedList(outputBlob.ref.cbData),
      );
    } finally {
      if (outputBlob.ref.pbData != nullptr) {
        _localFree(outputBlob.ref.pbData.cast());
      }
      calloc.free(inputData);
      calloc.free(inputBlob);
      calloc.free(outputBlob);
    }
  }
}
