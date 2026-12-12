import '../../../whats_new/whats_new_screen.dart';
import '../../../tidy/presentation/tidy_prompt.dart';
import '../../../tidy/presentation/tidy_screen.dart';
import '../../../ai/presentation/ai_settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../exercise/data/providers/effort_scale_provider.dart';
import '../../../exercise/domain/effort.dart';
import '../../../metrics/presentation/widgets/weekly_guide_section.dart';
import '../../../../core/app_version.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/palette.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../shared/services/export/export_service.dart';
import '../../../../shared/providers/common_providers.dart';
import '../../../sleep/data/providers/sleep_providers.dart';
import '../../../meals/data/providers/meal_providers.dart';
import '../../../exercise/data/providers/exercise_providers.dart';
import '../../../tags/data/providers/tag_providers.dart';
import '../../../tags/presentation/screens/tags_screen.dart';
import '../../../health/presentation/health_settings_card.dart';
import '../../../garden/data/garden_providers.dart';
import '../../../garden/data/plant_style_provider.dart';
import '../../../garden/domain/plant_ink.dart';
import '../../../spending/data/spending_providers.dart';
import '../../../metrics/data/providers/metrics_providers.dart';
import '../../../profile/data/profile_providers.dart';
import '../../../profile/presentation/profile_screen.dart';
import '../../../../shared/widgets/ui/ui.dart';
import 'backup_settings_screen.dart';
import 'debug_database_screen.dart';

/// Where the app's code is published.
const sourceCodeUrl = 'github.com/NotYuSheng/DailyRhythm';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  /// Closes every group, as when the app starts.
  @visibleForTesting
  static void closeGroups() => _Group._open.clear();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);

    final c = context.theme.colors;
    final palette = ref.watch(paletteProvider);
    final version = ref.watch(appVersionProvider).value;
    final profile = ref.watch(profileProvider).value;
    final arrow = Icon(Icons.chevron_right, color: c.mutedForeground);
    void push(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    final aboutYou = [
      if (profile?.birthYear case final y?) '${DateTime.now().year - y} years',
      if (profile?.heightCm case final h?) '${h.round()} cm',
      if (profile?.weightKg case final w?) '${w.toStringAsFixed(w % 1 == 0 ? 0 : 1)} kg',
    ];

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Semantics(header: true, child: Text('Me', style: uiText(32, FontWeight.w800, c.foreground, height: 1.15))),
            const SizedBox(height: 16),
            _Row(
              icon: FLucideIcons.userRound,
              title: 'Your profile',
              subtitle: aboutYou.isEmpty ? 'Age, height and weight, for your typical ranges' : aboutYou.join(' · '),
              onTap: () => push(const ProfileScreen()),
              boxed: true,
            ),
            const SizedBox(height: 12),
            _Group(
              id: 'data',
              icon: FLucideIcons.database,
              title: 'Your data',
              summary: 'Tidy up, backup, export and import',
              children: [
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: const Text('Tidy up entries'),
                  subtitle: const Text('Snacks, sides, brands, names and slips, for any dates'),
                  trailing: arrow,
                  onTap: () => push(const TidyScreen()),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.event_repeat_outlined),
                  title: const Text('Monthly tidy-up'),
                  subtitle: const Text('Offer last month’s on Today in a month’s first week'),
                  value: ref.watch(tidyMonthlyProvider),
                  onChanged: (on) => ref.read(tidyMonthlyProvider.notifier).set(on),
                ),
                ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('Backup & Sync'),
                  subtitle: const Text('Google Drive backup'),
                  trailing: arrow,
                  onTap: () => push(const BackupSettingsScreen()),
                ),
                ListTile(
                  leading: const Icon(Icons.download_outlined),
                  title: const Text('Export Data'),
                  subtitle: const Text('Save all data as a zip of CSV files'),
                  trailing: arrow,
                  onTap: () => _handleExportData(context),
                ),
                ListTile(
                  leading: const Icon(Icons.upload_outlined),
                  title: const Text('Import Data'),
                  subtitle: const Text('Load an export zip or CSV files'),
                  trailing: arrow,
                  onTap: () => _handleImportData(context, ref),
                ),
              ],
            ),
            _Group(
              id: 'connections',
              icon: FLucideIcons.plug,
              title: 'Connections',
              summary: 'AI assistant, Health Connect and Garmin',
              children: [
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('AI assistant'),
                  subtitle: const Text('Optional: your own AI model for estimates and tidying'),
                  trailing: arrow,
                  onTap: () => push(const AiSettingsScreen()),
                ),
                const HealthSettingsCard(flat: true),
              ],
            ),
            _Group(
              id: 'logging',
              icon: FLucideIcons.listChecks,
              title: 'Logging',
              summary: 'Tags, and how exercise effort is counted',
              children: [
                ListTile(
                  leading: const Icon(Icons.label_outline),
                  title: const Text('Tags'),
                  subtitle: const Text('Activities, symptoms and food sources'),
                  trailing: arrow,
                  onTap: () => push(const TagsScreen()),
                ),
                ListTile(
                  leading: const Icon(Icons.fitness_center_outlined),
                  title: const Text('Exercise effort'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in EffortScale.values)
                              ChoiceChip(
                                label: Text(s.label),
                                selected: ref.watch(effortScaleProvider) == s,
                                onSelected: (_) => ref.read(effortScaleProvider.notifier).set(s),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('${ref.watch(effortScaleProvider).about}. How hard an exercise felt counts too.'),
                        ),
                        const WeeklyTargetsPicker(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            _Group(
              id: 'look',
              icon: FLucideIcons.palette,
              title: 'Look',
              summary: '${appearance.label} · ${palette.label}',
              children: [
                ListTile(
                  leading: Icon(switch (appearance) {
                    Appearance.system => Icons.brightness_auto_outlined,
                    Appearance.light => Icons.light_mode_outlined,
                    Appearance.dark => Icons.dark_mode_outlined,
                    Appearance.time => Icons.schedule_outlined,
                  }),
                  title: const Text('Appearance'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Chips, which wrap on a narrow phone with large text.
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final a in Appearance.values)
                              ChoiceChip(
                                label: Text(a.label),
                                selected: appearance == a,
                                onSelected: (_) => ref.read(appearanceProvider.notifier).set(a),
                              ),
                          ],
                        ),
                        if (appearance == Appearance.time)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text('Light from 7am, dark from 7pm'),
                          ),
                      ],
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Colour'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 8,
                      children: [
                        for (final p in AppPalette.values)
                          _Swatch(
                            palette: p,
                            selected: palette == p,
                            onTap: () => ref.read(paletteProvider.notifier).set(p),
                          ),
                      ],
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.local_florist_outlined),
                  title: const Text('Plant style'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SegmentedButton<PlantStyle>(
                      showSelectedIcon: false,
                      segments: [for (final s in PlantStyle.values) ButtonSegment(value: s, label: Text(s.label))],
                      selected: {ref.watch(plantStyleProvider)},
                      onSelectionChanged: (s) => ref.read(plantStyleProvider.notifier).set(s.first),
                    ),
                  ),
                ),
              ],
            ),
            _Group(
              id: 'about',
              icon: FLucideIcons.info,
              title: 'About',
              summary: 'Version ${version ?? '…'} · what’s new',
              children: [
                ListTile(
                  leading: const Icon(Icons.new_releases_outlined),
                  title: const Text('What’s new'),
                  subtitle: const Text('Release notes, and updating older entries'),
                  trailing: arrow,
                  onTap: () => push(const WhatsNewScreen()),
                ),
                ListTile(
                  leading: const Icon(Icons.info_outlined),
                  title: const Text('About DailyRhythm'),
                  subtitle: Text('Version ${version ?? '…'}\nCreated by NotYuSheng'),
                  isThreeLine: true,
                  trailing: arrow,
                  onTap: () => _showAboutDialog(context, ref.read(appVersionProvider).value ?? ''),
                ),
                // The raw database viewer is for development builds only.
                if (kDebugMode)
                  ListTile(
                    leading: const Icon(Icons.bug_report_outlined),
                    title: const Text('Debug Database'),
                    subtitle: const Text('View database contents'),
                    trailing: arrow,
                    onTap: () => push(const DebugDatabaseScreen()),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showAboutDialog(BuildContext context, String version) {
    showAboutDialog(
      context: context,
      applicationName: 'DailyRhythm',
      applicationVersion: version,
      applicationLegalese: 'Created by NotYuSheng\n© 2025–2026 DailyRhythm',
      children: [
        const SizedBox(height: AppTheme.spacePulse3),
        Text(
          'A local-first journal that grows a memory garden. Free, with no ads, no accounts and no tracking. '
          'Its code is public, so you can read every line, check what it does with your data, or build it yourself.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppTheme.spacePulse2),
        Row(
          children: [
            const Expanded(child: SelectableText(sourceCodeUrl)),
            IconButton(
              tooltip: 'Copy link',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () {
                Clipboard.setData(const ClipboardData(text: 'https://$sourceCodeUrl'));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
              },
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _handleExportData(BuildContext context) async {
    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export Data'),
        content: const Text(
          'This will export all your data as a zip of CSV files. You choose where to save it next. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Export'),
          ),
        ],
      ),
    );

    // If user cancelled, return early
    if (confirmed != true) return;

    // Show loading dialog
    if (context.mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(AppTheme.spacePulse4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: AppTheme.spacePulse3),
                  Text('Exporting your data...'),
                ],
              ),
            ),
          ),
        ),
      );
    }

    try {
      final exportService = ExportService.instance;

      // Export all data - this opens the system save dialog
      final result = await exportService.exportAllData();

      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Show success message with location
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result == null
                  ? 'Export cancelled'
                  : 'Exported ${result.totalEntries} entries in ${result.fileCount} files',
            ),
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Show error message
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _handleImportData(BuildContext context, WidgetRef ref) async {
    // Rows applied so far and the total; null until the file is read.
    final progress = ValueNotifier<(int, int)?>(null);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(AppTheme.spacePulse4),
            child: SizedBox(
              width: 240,
              child: ValueListenableBuilder(
                valueListenable: progress,
                builder: (context, value, _) {
                  final (done, total) = value ?? (0, 0);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LinearProgressIndicator(value: total == 0 ? null : done / total),
                      const SizedBox(height: AppTheme.spacePulse3),
                      Text(total == 0 ? 'Importing your data...' : 'Importing $done of $total entries'),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );

    try {
      final exportService = ExportService.instance;

      // Opens a file picker, then imports in one transaction.
      final result = await exportService.importData(
        onProgress: (done, total) => progress.value = (done, total),
      );

      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Refresh every screen that shows imported data
      if (result != null) {
        for (final provider in [
          sleepEntriesProvider,
          mealEntriesProvider,
          moodEntryProvider,
          exerciseEntriesProvider,
          taskEntriesProvider,
          activityEntriesProvider,
          tagsByCategoryProvider,
          gardenDayProvider,
          gardenMonthProvider,
          gardenYearProvider,
          periodOverviewProvider,
          checkinProvider,
          momentsProvider,
          spendingProvider,
          todaySleepEntriesProvider,
          todayMealEntriesProvider,
          todayMoodEntryProvider,
          allTagsProvider,
          allTagCategoriesProvider,
        ]) {
          ref.invalidate(provider);
        }
        invalidateMetrics(ref);
      }

      final String message;
      if (result == null) {
        message = 'Import cancelled';
      } else if (!result.foundFiles) {
        message = 'No DailyRhythm export files found in that folder';
      } else {
        message = 'Imported ${result.imported} entries'
            '${result.duplicates > 0 ? ', skipped ${result.duplicates} already present' : ''}'
            '${result.invalid > 0 ? ', ${result.invalid} unreadable rows' : ''}';
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Show error message
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Import failed: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }
}

/// A colour theme to pick: its accent as a round swatch, ticked when chosen.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.palette, required this.selected, required this.onTap});

  final AppPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final accent = palette.accent(brightness);
    return Semantics(
      button: true,
      selected: selected,
      label: '${palette.label} colour',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 30,
        child: SizedBox(
          width: 60,
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                    width: 2.5,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                ),
                child: selected ? Icon(Icons.check, size: 20, color: palette.onAccent(brightness)) : null,
              ),
              const SizedBox(height: 4),
              Text(palette.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row that opens a screen; [boxed] gives it a card of its own.
class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.title, required this.subtitle, required this.onTap, this.boxed = false});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final row = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            UiIconTile(icon, color: PaletteScope.of(context).accentText(c.brightness)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: uiText(16, FontWeight.w600, c.foreground)),
                  Text(subtitle, style: uiText(13, FontWeight.w400, c.mutedForeground)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: c.mutedForeground),
          ],
        ),
      ),
    );
    if (!boxed) return row;
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.border)),
      clipBehavior: Clip.antiAlias,
      child: row,
    );
  }
}

/// A card for a group of settings: its title and what's in it, opening in
/// place to show them. Which are open is remembered while the app runs.
class _Group extends StatefulWidget {
  const _Group({required this.id, required this.icon, required this.title, required this.summary, required this.children});

  final String id;
  final IconData icon;
  final String title;
  final String summary;
  final List<Widget> children;

  static final _open = <String>{};

  @override
  State<_Group> createState() => _GroupState();
}

class _GroupState extends State<_Group> {
  bool get _open => _Group._open.contains(widget.id);

  void _toggle() => setState(() => _open ? _Group._open.remove(widget.id) : _Group._open.add(widget.id));

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: _open,
              child: InkWell(
                onTap: _toggle,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    children: [
                      UiIconTile(widget.icon, color: PaletteScope.of(context).accentText(c.brightness)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.title, style: uiText(16, FontWeight.w600, c.foreground)),
                            Text(widget.summary, style: uiText(13, FontWeight.w400, c.mutedForeground)),
                          ],
                        ),
                      ),
                      AnimatedRotation(
                        turns: _open ? .5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(Icons.expand_more, color: c.mutedForeground),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: _open
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final child in widget.children) ...[Divider(height: 1, color: c.border), child],
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}
