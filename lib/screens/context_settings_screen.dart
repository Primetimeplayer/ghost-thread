import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../models/context_template.dart';
import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../services/context_service.dart';
import '../widgets/text_entry_dialog.dart';

class ContextSettingsScreen extends ConsumerWidget {
  const ContextSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final signals = ref.read(contextServiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Places and context modes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Saved places', style: Theme.of(context).textTheme.titleLarge),
          for (final place in settings.savedPlaces.entries)
            ListTile(
              title: Text(place.value),
              trailing: IconButton(
                tooltip: 'Remove place',
                icon: const Icon(Icons.close),
                onPressed: () => notifier.replace(
                  ref
                      .read(settingsProvider)
                      .copyWith(
                        savedPlaces: {...ref.read(settingsProvider).savedPlaces}
                          ..remove(place.key),
                      ),
                ),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.add_location_alt_outlined),
            title: const Text('Name this place'),
            subtitle: const Text('Requires approximate location'),
            enabled: ContextService.supportsLocation && settings.useLocation,
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              final captured = await signals.captureContext(
                settings: settings,
                refreshLocation: true,
              );
              final place = captured[ContextKeys.place];
              if (place is! String) {
                if (messenger.mounted) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Your approximate place is unavailable.'),
                    ),
                  );
                }
                return;
              }
              if (!context.mounted) return;
              final name = await askForText(
                context,
                title: 'Name this place',
                label: 'Place name',
              );
              if (!context.mounted || name == null || name.isEmpty) return;
              final current = ref.read(settingsProvider);
              await notifier.replace(
                current.copyWith(
                  savedPlaces: {...current.savedPlaces, place: name},
                ),
              );
            },
          ),
          const Divider(),
          Text('Context modes', style: Theme.of(context).textTheme.titleLarge),
          for (final template in settings.templates)
            ListTile(
              title: Text(template.name),
              trailing: IconButton(
                tooltip: 'Remove mode',
                icon: const Icon(Icons.close),
                onPressed: () {
                  final current = ref.read(settingsProvider);
                  notifier.replace(
                    current.copyWith(
                      templates: current.templates
                          .where((entry) => entry.id != template.id)
                          .toList(),
                    ),
                  );
                },
              ),
            ),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('Save current context'),
            onTap: () async {
              final name = await askForText(
                context,
                title: 'Save a context mode',
                label: 'Mode name',
              );
              if (!context.mounted || name == null || name.isEmpty) return;
              final current = ref.read(settingsProvider);
              final ambient = await signals.captureContext(
                settings: current,
                refreshLocation: true,
              );
              if (!context.mounted) return;
              final latest = ref.read(settingsProvider);
              await notifier.replace(
                latest.copyWith(
                  templates: [
                    ...latest.templates,
                    ContextTemplate(
                      id: const Uuid().v4(),
                      name: name,
                      signals: ambient,
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
