import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// A tab in the bottom bar.
class AppTab {
  const AppTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The bottom bar: two tabs, a round + in the middle for logging, two tabs.
class AppNavBar extends StatelessWidget {
  const AppNavBar({
    super.key,
    required this.tabs,
    required this.index,
    required this.onTab,
    required this.onAdd,
  }) : assert(tabs.length == 4, 'Two tabs either side of the +');

  final List<AppTab> tabs;
  final int index;
  final ValueChanged<int> onTab;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    Widget tab(int i) {
      final selected = i == index;
      final color = selected ? colors.primary : colors.mutedForeground;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: tabs[i].label,
          excludeSemantics: true,
          child: InkResponse(
            onTap: () => onTab(i),
            radius: 36,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(tabs[i].icon, size: 22, color: color),
                  const SizedBox(height: 4),
                  Text(
                    tabs[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            children: [
              tab(0),
              tab(1),
              Expanded(
                child: Center(
                  heightFactor: 1,
                  child: Semantics(
                    button: true,
                    label: 'Log something',
                    excludeSemantics: true,
                    child: Material(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(18),
                      elevation: 2,
                      shadowColor: colors.primary.withValues(alpha: .3),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: onAdd,
                        child: SizedBox(
                          width: 56,
                          height: 52,
                          child: Icon(FLucideIcons.plus, size: 26, color: colors.primaryForeground),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              tab(2),
              tab(3),
            ],
          ),
        ),
      ),
    );
  }
}
