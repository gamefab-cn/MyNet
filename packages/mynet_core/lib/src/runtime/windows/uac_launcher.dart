import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

final class _ShellExecuteInfo extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int fMask;
  external Pointer<Void> hwnd;
  external Pointer<Utf16> lpVerb;
  external Pointer<Utf16> lpFile;
  external Pointer<Utf16> lpParameters;
  external Pointer<Utf16> lpDirectory;
  @Int32()
  external int nShow;
  external Pointer<Void> hInstApp;
  external Pointer<Void> lpIDList;
  external Pointer<Utf16> lpClass;
  external Pointer<Void> hkeyClass;
  @Uint32()
  external int dwHotKey;
  external Pointer<Void> hIcon;
  external Pointer<Void> hProcess;
}

class UacLaunchResult {
  final bool success;
  final int errorCode;

  const UacLaunchResult({required this.success, this.errorCode = 0});

  bool get cancelled => errorCode == 1223;

  @override
  String toString() => success ? '已启动提权助手' : '启动提权助手失败（Win32 错误 $errorCode）';
}

/// Launches an executable through the Windows UAC "runas" verb.
class UacLauncher {
  const UacLauncher._();

  static const int _seeMaskNoCloseProcess = 0x00000040;
  static final DynamicLibrary _shell32 = DynamicLibrary.open('shell32.dll');
  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');
  static final _shellExecuteEx = _shell32
      .lookupFunction<
        Int32 Function(Pointer<_ShellExecuteInfo>),
        int Function(Pointer<_ShellExecuteInfo>)
      >('ShellExecuteExW');
  static final _getLastError = _kernel32
      .lookupFunction<Uint32 Function(), int Function()>('GetLastError');
  static final _closeHandle = _kernel32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  static UacLaunchResult launch({
    required String executablePath,
    List<String> arguments = const [],
    String? workingDirectory,
  }) {
    if (!Platform.isWindows) {
      throw UnsupportedError('UAC 提权仅支持 Windows');
    }
    if (!File(executablePath).existsSync()) {
      throw FileSystemException('找不到提权助手', executablePath);
    }
    final info = calloc<_ShellExecuteInfo>();
    final verb = 'runas'.toNativeUtf16();
    final file = executablePath.toNativeUtf16();
    final parameters = buildWindowsCommandLine(arguments).toNativeUtf16();
    final directory = (workingDirectory ?? File(executablePath).parent.path)
        .toNativeUtf16();
    try {
      info.ref
        ..cbSize = sizeOf<_ShellExecuteInfo>()
        ..fMask = _seeMaskNoCloseProcess
        ..hwnd = nullptr
        ..lpVerb = verb
        ..lpFile = file
        ..lpParameters = parameters
        ..lpDirectory = directory
        ..nShow = 0;
      final ok = _shellExecuteEx(info) != 0;
      final error = ok ? 0 : _getLastError();
      final process = info.ref.hProcess;
      if (process.address != 0) _closeHandle(process.address);
      return UacLaunchResult(success: ok, errorCode: error);
    } finally {
      malloc.free(verb);
      malloc.free(file);
      malloc.free(parameters);
      malloc.free(directory);
      calloc.free(info);
    }
  }

  static String buildWindowsCommandLine(List<String> args) {
    return args.map(quoteWindowsArgument).join(' ');
  }

  static String quoteWindowsArgument(String arg) {
    if (arg.isEmpty) return '""';
    if (!RegExp(r'[\s"]').hasMatch(arg)) return arg;
    final buffer = StringBuffer('"');
    var backslashes = 0;
    for (final codeUnit in arg.codeUnits) {
      if (codeUnit == 0x5C) {
        backslashes++;
      } else if (codeUnit == 0x22) {
        buffer
          ..write('\\' * (backslashes * 2 + 1))
          ..write('"');
        backslashes = 0;
      } else {
        if (backslashes > 0) {
          buffer.write('\\' * backslashes);
          backslashes = 0;
        }
        buffer.writeCharCode(codeUnit);
      }
    }
    buffer
      ..write('\\' * (backslashes * 2))
      ..write('"');
    return buffer.toString();
  }
}

/// A per-user exclusive file lock used to enforce a single application instance.
///
/// A Win32 named mutex is not used here because it can be isolated between
/// child processes in some sandboxed/remote Windows environments. File sharing
/// violation detection works consistently across processes and sessions.
class WindowsSingleInstance {
  final String lockFilePath;
  int? _handle;

  WindowsSingleInstance({String? lockFilePath})
    : lockFilePath = lockFilePath ?? _defaultLockFilePath();

  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');
  static final _createFile = _kernel32
      .lookupFunction<
        IntPtr Function(
          Pointer<Utf16>,
          Uint32,
          Uint32,
          Pointer<Void>,
          Uint32,
          Uint32,
          IntPtr,
        ),
        int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)
      >('CreateFileW');
  static final _closeHandle = _kernel32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  static String _defaultLockFilePath() {
    final env = Platform.environment['MYNET_DATA_DIR'];
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final dataDir = env != null && env.trim().isNotEmpty
        ? env
        : p.join(exeDir, 'userdata');
    return p.join(dataDir, 'runtime', 'instance.lock');
  }

  bool acquire() {
    if (!Platform.isWindows) return true;
    final lockFile = File(lockFilePath);
    lockFile.parent.createSync(recursive: true);
    final filePath = lockFilePath.toNativeUtf16();
    try {
      // GENERIC_READ | GENERIC_WRITE, no sharing, OPEN_ALWAYS, normal file.
      final handle = _createFile(filePath, 0xC0000000, 0, nullptr, 4, 0x80, 0);
      if (handle == -1 || handle == 0xFFFFFFFF) return false;
      _handle = handle;
      return true;
    } finally {
      malloc.free(filePath);
    }
  }

  void release() {
    final handle = _handle;
    if (handle != null) {
      _closeHandle(handle);
      _handle = null;
    }
  }
}
