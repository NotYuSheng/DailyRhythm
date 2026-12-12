import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/palette.dart';
import '../../../shared/widgets/ui/ui.dart';
import '../../garden/presentation/widgets/moment_sheet.dart';
import '../../journal/data/models/journal_entry.dart';

/// One moment: its mood word, text and what it was about. Tapping it opens
/// it to change or delete.
class MomentTile extends StatelessWidget {
  const MomentTile({super.key, required this.moment, required this.tagNames, this.onTap});

  final JournalEntry moment;
  final Map<int?, String> tagNames;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    // A moment belongs to its day, not a clock time.
    final meta = moment.mood == null ? '' : momentMoodWords[moment.mood]!;
    final about = [for (final id in moment.tagIds) tagNames[id]].whereType<String>().join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (meta.isNotEmpty) Text(meta, style: uiText(12, FontWeight.w600, c.mutedForeground)),
                      if (moment.text.isNotEmpty) Text(moment.text, style: uiText(15, FontWeight.w500, c.foreground)),
                      if (about.isNotEmpty)
                        Text(about, style: uiText(13, FontWeight.w500, PaletteScope.of(context).accentText(c.brightness))),
                    ],
                  ),
                ),
                if (onTap != null) Icon(FLucideIcons.pencil, size: 16, color: c.mutedForeground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
