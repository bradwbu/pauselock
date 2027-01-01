import 'dart:convert';
import 'dart:io';

/// Loads JSON data once and persists mutations atomically.
///
/// An in-memory backend is also available for deterministic unit tests.
class AuthStore {
  AuthStore({String? directory})
      : directory = directory ?? defaultDirectory(),
        memory = null;

  AuthStore.memory()
      : directory = null,
        memory = <String, dynamic>{};

  final String? directory;
  final Map<String, dynamic>? memory;
  RandomAccessFile? _processLock;
  Future<void> _writeQueue = Future<void>.value();
  int _writeSequence = 0;

  static String defaultDirectory() =>
      Platform.environment['PAUSELOCK_DATA_DIR'] ??
      (Platform.isWindows
          ? '${Platform.environment['LOCALAPPDATA'] ?? Directory.current.path}'
              '${Platform.pathSeparator}Pauselock'
          : '/opt/pauselock/data');

  dynamic read(String name) {
    if (memory != null) return memory![name];
    try {
      final file = File(
        '$directory${Platform.pathSeparator}$name.json',
      );
      if (!file.existsSync()) return null;
      return jsonDecode(file.readAsStringSync());
    } on Object catch (error) {
      stderr.writeln('Failed to load $name: $error');
      return null;
    }
  }

  /// Unlike [read], corruption is never silently treated as an empty catalog.
  dynamic readStrict(String name) {
    if (memory != null) return memory![name];
    final file = File('$directory${Platform.pathSeparator}$name.json');
    if (!file.existsSync()) return null;
    return jsonDecode(file.readAsStringSync());
  }

  Future<void> write(String name, Object? value) {
    if (memory != null) {
      memory![name] = value;
      return Future<void>.value();
    }
    final operation = _writeQueue.then((_) => _writeFile(name, value));
    _writeQueue = operation.catchError((_) {});
    return operation;
  }

  Future<void> _writeFile(String name, Object? value) async {
    final root = Directory(directory!);
    await root.create(recursive: true);
    final path = '${root.path}${Platform.pathSeparator}$name.json';
    final temporary = File(
      '$path.${pid}.${_writeSequence++}.tmp',
    );
    try {
      await temporary.writeAsString(
        const JsonEncoder.withIndent('  ').convert(value),
        flush: true,
      );
      // Windows cannot rename over an existing file, unlike POSIX.
      if (Platform.isWindows) {
        final target = File(path);
        if (await target.exists()) await target.delete();
      }
      await temporary.rename(path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<void> acquireProcessLock() async {
    if (memory != null || _processLock != null) return;
    final root = Directory(directory!);
    await root.create(recursive: true);
    final lockFile = File(
      '${root.path}${Platform.pathSeparator}pauselock.lock',
    );
    final lock = await lockFile.open(mode: FileMode.write);
    try {
      await lock.lock(FileLock.exclusive);
      _processLock = lock;
    } catch (_) {
      await lock.close();
      rethrow;
    }
  }

  Future<void> close() async {
    final lock = _processLock;
    _processLock = null;
    if (lock != null) {
      await lock.unlock();
      await lock.close();
    }
  }
}
