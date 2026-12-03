import '../models/app_settings.dart';
import 'private_store.dart';

class SettingsService {
  SettingsService._(this.store, this._current);

  static const _key = 'settings';
  final PrivateStore store;
  AppSettings _current;

  static Future<SettingsService> init(PrivateStore store) =>
      store.transaction((db) async {
        final box = await db.box<String>(PrivateStore.settings);
        final raw = box.get(_key);
        return SettingsService._(
          store,
          raw == null ? const AppSettings() : AppSettings.fromJson(raw),
        );
      });

  AppSettings load() => _current;

  Future<void> save(AppSettings settings) async {
    await store.transaction((db) async {
      final box = await db.box<String>(PrivateStore.settings);
      await box.put(_key, settings.toJson());
    });
    _current = settings;
  }
}
