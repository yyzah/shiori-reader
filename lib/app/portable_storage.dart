import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// Call once from main() before runApp.
///
/// When the folder that contains shiori.exe is writable, every persistent
/// file (library database, imported books, settings) is kept in
/// `<exe folder>\shiori-data`, so the reader can live entirely on a USB stick.
Future<void> enablePortableStorage() async {
  if (!Platform.isWindows) return;
  final root = await _writableDataRoot();
  if (root == null) return;
  PathProviderPlatform.instance = PortablePathProvider(root);
  SharedPreferencesAsyncPlatform.instance = PortablePreferences(
    File(p.join(root, 'shared_preferences.json')),
  );
}

Future<String?> _writableDataRoot() async {
  final root = p.join(
    File(Platform.resolvedExecutable).parent.path,
    'shiori-data',
  );
  try {
    await Directory(root).create(recursive: true);
    final probe = File(p.join(root, '.write-test'));
    await probe.writeAsString('');
    await probe.delete();
    return root;
  } on FileSystemException {
    return null; // Read-only location: keep the normal per-user data folder.
  }
}

/// Serves application support/cache paths from the portable root.
class PortablePathProvider extends PathProviderPlatform {
  PortablePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async {
    await Directory(root).create(recursive: true);
    return root;
  }

  @override
  Future<String?> getApplicationDocumentsPath() => getApplicationSupportPath();

  @override
  Future<String?> getApplicationCachePath() async {
    final directory = Directory(p.join(root, 'cache'));
    await directory.create(recursive: true);
    return directory.path;
  }

  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;
}

/// Keeps `shared_preferences.json` next to the executable instead of %APPDATA%.
  base  class PortablePreferences extends SharedPreferencesAsyncPlatform {
  PortablePreferences(this._file);

  final File _file;
  Map<String, Object>? _values;

  Future<Map<String, Object>> _load() async {
    final cached = _values;
    if (cached != null) return cached;
    final values = <String, Object>{};
    try {
      final text = await _file.readAsString();
      if (text.isNotEmpty) {
        final decoded = jsonDecode(text);
        if (decoded is Map) values.addAll(decoded.cast<String, Object>());
      }
    } on FileSystemException {
      // First launch on a fresh device.
    } on FormatException {
      // Ignore a damaged settings file instead of refusing to start.
    }
    return _values = values;
  }

  Future<void> _store(Map<String, Object> values) async {
    _values = values;
    await _file.parent.create(recursive: true);
    await _file.writeAsString(jsonEncode(values), flush: true);
  }

  static bool _allowed(PreferencesFilters filter, String key) =>
      filter.allowList?.contains(key) ?? true;

  @override
  Future<void> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) async => _store({...await _load(), key: value});

  @override
  Future<void> setBool(
    String key,
    bool value,
    SharedPreferencesOptions options,
  ) async => _store({...await _load(), key: value});

  @override
  Future<void> setDouble(
    String key,
    double value,
    SharedPreferencesOptions options,
  ) async => _store({...await _load(), key: value});

  @override
  Future<void> setInt(
    String key,
    int value,
    SharedPreferencesOptions options,
  ) async => _store({...await _load(), key: value});

  @override
  Future<void> setStringList(
    String key,
    List<String> value,
    SharedPreferencesOptions options,
  ) async => _store({...await _load(), key: value});

  @override
  Future<String?> getString(String key, SharedPreferencesOptions options) async =>
      (await _load())[key] as String?;

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) async =>
      (await _load())[key] as bool?;

  @override
  Future<double?> getDouble(String key, SharedPreferencesOptions options) async =>
      (await _load())[key] as double?;

  @override
  Future<int?> getInt(String key, SharedPreferencesOptions options) async =>
      (await _load())[key] as int?;

  @override
  Future<List<String>?> getStringList(
    String key,
    SharedPreferencesOptions options,
  ) async {
    final value = (await _load())[key];
    return value is List ? value.cast<String>().toList() : null;
  }

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async => {
    for (final entry in (await _load()).entries)
      if (_allowed(parameters.filter, entry.key)) entry.key: entry.value,
  };

  @override
  Future<Set<String>> getKeys(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async => (await getPreferences(parameters, options)).keys.toSet();

  @override
  Future<void> clear(
    ClearPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    final values = await _load();
    await _store({
      for (final entry in values.entries)
        if (!_allowed(parameters.filter, entry.key)) entry.key: entry.value,
    });
  }
}
