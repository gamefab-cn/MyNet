import 'dart:ffi';

import 'package:ffi/ffi.dart';

class SystemProxyState {
  final int? proxyEnable;
  final String? proxyServer;
  final String? proxyOverride;

  const SystemProxyState({
    required this.proxyEnable,
    required this.proxyServer,
    required this.proxyOverride,
  });

  bool get enabled => proxyEnable == 1;

  Map<String, dynamic> toJson() => {
    'proxyEnable': proxyEnable,
    'proxyServer': proxyServer,
    'proxyOverride': proxyOverride,
  };

  factory SystemProxyState.fromJson(Map<String, dynamic> json) {
    return SystemProxyState(
      proxyEnable: (json['proxyEnable'] as num?)?.toInt(),
      proxyServer: json['proxyServer'] as String?,
      proxyOverride: json['proxyOverride'] as String?,
    );
  }
}

abstract interface class SystemProxyRegistry {
  SystemProxyState read();
  void setDword(String name, int value);
  void setString(String name, String value);
  void deleteValue(String name);
  void notify();
}

class WindowsRegistryException implements Exception {
  final String message;
  final int code;

  const WindowsRegistryException(this.message, this.code);

  @override
  String toString() => '$message（Win32 错误 $code）';
}

class WindowsSystemProxyRegistry implements SystemProxyRegistry {
  static const int _hkeyCurrentUser = -2147483647;
  static const String _subKey =
      r'Software\Microsoft\Windows\CurrentVersion\Internet Settings';
  static const int _keyQueryValue = 0x0001;
  static const int _keySetValue = 0x0002;
  static const int _regSz = 1;
  static const int _regDword = 4;

  static final DynamicLibrary _advapi32 = DynamicLibrary.open('advapi32.dll');
  static final DynamicLibrary _wininet = DynamicLibrary.open('wininet.dll');

  static final _regOpenKeyEx = _advapi32
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<IntPtr>),
        int Function(int, Pointer<Utf16>, int, int, Pointer<IntPtr>)
      >('RegOpenKeyExW');
  static final _regCloseKey = _advapi32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('RegCloseKey');
  static final _regQueryValueEx = _advapi32
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Utf16>,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Uint8>,
          Pointer<Uint32>,
        ),
        int Function(
          int,
          Pointer<Utf16>,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Uint8>,
          Pointer<Uint32>,
        )
      >('RegQueryValueExW');
  static final _regSetValueEx = _advapi32
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Utf16>,
          Uint32,
          Uint32,
          Pointer<Uint8>,
          Uint32,
        ),
        int Function(int, Pointer<Utf16>, int, int, Pointer<Uint8>, int)
      >('RegSetValueExW');
  static final _regDeleteValue = _advapi32
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Utf16>),
        int Function(int, Pointer<Utf16>)
      >('RegDeleteValueW');
  static final _internetSetOption = _wininet
      .lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32),
        int Function(int, int, Pointer<Void>, int)
      >('InternetSetOptionW');

  @override
  SystemProxyState read() {
    final key = _openKey();
    try {
      return SystemProxyState(
        proxyEnable: _readDword(key, 'ProxyEnable'),
        proxyServer: _readString(key, 'ProxyServer'),
        proxyOverride: _readString(key, 'ProxyOverride'),
      );
    } finally {
      _regCloseKey(key);
    }
  }

  @override
  void setDword(String name, int value) {
    final key = _openKey();
    final data = calloc<Uint32>();
    final namePtr = name.toNativeUtf16();
    try {
      data.value = value;
      final rc = _regSetValueEx(
        key,
        namePtr,
        0,
        _regDword,
        data.cast<Uint8>(),
        4,
      );
      if (rc != 0) {
        throw WindowsRegistryException('写入注册表值 $name 失败', rc);
      }
    } finally {
      calloc.free(data);
      malloc.free(namePtr);
      _regCloseKey(key);
    }
  }

  @override
  void setString(String name, String value) {
    final key = _openKey();
    final namePtr = name.toNativeUtf16();
    final valuePtr = value.toNativeUtf16();
    try {
      final rc = _regSetValueEx(
        key,
        namePtr,
        0,
        _regSz,
        valuePtr.cast<Uint8>(),
        (value.length + 1) * 2,
      );
      if (rc != 0) {
        throw WindowsRegistryException('写入注册表值 $name 失败', rc);
      }
    } finally {
      malloc.free(namePtr);
      malloc.free(valuePtr);
      _regCloseKey(key);
    }
  }

  @override
  void deleteValue(String name) {
    final key = _openKey();
    final namePtr = name.toNativeUtf16();
    try {
      final rc = _regDeleteValue(key, namePtr);
      if (rc != 0 && rc != 2) {
        throw WindowsRegistryException('删除注册表值 $name 失败', rc);
      }
    } finally {
      malloc.free(namePtr);
      _regCloseKey(key);
    }
  }

  @override
  void notify() {
    // INTERNET_OPTION_SETTINGS_CHANGED (39) and INTERNET_OPTION_REFRESH (37).
    _internetSetOption(0, 39, nullptr, 0);
    _internetSetOption(0, 37, nullptr, 0);
  }

  int _openKey() {
    final key = calloc<IntPtr>();
    final subKey = _subKey.toNativeUtf16();
    try {
      final rc = _regOpenKeyEx(
        _hkeyCurrentUser,
        subKey,
        0,
        _keyQueryValue | _keySetValue,
        key,
      );
      if (rc != 0) {
        throw WindowsRegistryException('无法打开 Internet Settings 注册表项', rc);
      }
      return key.value;
    } finally {
      malloc.free(subKey);
      calloc.free(key);
    }
  }

  int? _readDword(int key, String name) {
    final size = calloc<Uint32>();
    final data = calloc<Uint32>();
    final namePtr = name.toNativeUtf16();
    try {
      size.value = 4;
      final rc = _regQueryValueEx(
        key,
        namePtr,
        nullptr,
        nullptr,
        data.cast<Uint8>(),
        size,
      );
      if (rc != 0) return null;
      return data.value;
    } finally {
      calloc.free(size);
      calloc.free(data);
      malloc.free(namePtr);
    }
  }

  String? _readString(int key, String name) {
    final size = calloc<Uint32>();
    final namePtr = name.toNativeUtf16();
    try {
      var rc = _regQueryValueEx(key, namePtr, nullptr, nullptr, nullptr, size);
      if (rc != 0) return null;
      if (size.value == 0) return '';
      final buffer = calloc<Uint8>(size.value + 2);
      try {
        final requested = size.value + 2;
        size.value = requested;
        rc = _regQueryValueEx(key, namePtr, nullptr, nullptr, buffer, size);
        if (rc != 0) return null;
        final units = buffer.cast<Uint16>();
        final codeUnits = <int>[];
        for (var i = 0; i < size.value ~/ 2; i++) {
          final unit = units[i];
          if (unit == 0) break;
          codeUnits.add(unit);
        }
        return String.fromCharCodes(codeUnits);
      } finally {
        calloc.free(buffer);
      }
    } finally {
      calloc.free(size);
      malloc.free(namePtr);
    }
  }
}
