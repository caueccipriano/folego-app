import 'package:flutter/material.dart';

import '../../core/layout/app_breakpoints.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_color_tokens.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_radii.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/folego_motion.dart';
import 'liquid_glass_navigation_bar.dart';

/// Responsive application chrome. The content stack stays in the same branch of
/// the element tree while the sidebar appears/disappears, preserving page State
/// across window resizes.
class ResponsiveNavigationShell extends StatelessWidget {
  const ResponsiveNavigationShell({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.pages,
    this.onOpenTools,
    this.lazyMount = false,
    this.manualMenu,
  }) : assert(pages.length >= 5);

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<Widget> pages;
  final VoidCallback? onOpenTools;
  final List<ManualFinanceNavAction>? manualMenu;

  /// When enabled, unvisited destinations are not mounted until first opened.
  /// A visited page stays mounted, keeping form and scroll state.
  final bool lazyMount;

  @override
  Widget build(BuildContext context) {
    final layout = AppBreakpoints.of(context);
    final desktop =
        layout == AppLayoutSize.expanded || layout == AppLayoutSize.wide;
    // On iOS PWAs the virtual keyboard may take most of the viewport.
    // Do not render the dock above it: let the active form use that space.
    // Pages remain mounted by IndexedStack, including unsaved form drafts.
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      // Keep the mobile body and navigation in separate layout regions. This
      // prevents an oversized/transformed nav compositor layer from covering
      // the page or intercepting touches on iOS PWAs.
      extendBody: false,
      body: Row(
        children: [
          if (desktop && manualMenu != null)
            _ManualFinanceSidebar(
              items: manualMenu!,
              compact: layout == AppLayoutSize.expanded,
            ),
          if (desktop && manualMenu == null)
            DesktopNavigationSidebar(
              selectedIndex: selectedIndex,
              onDestinationSelected: onDestinationSelected,
              compact: layout == AppLayoutSize.expanded,
              onOpenTools: onOpenTools,
            ),
          Expanded(
            key: const ValueKey('shell-content'),
            // First visit mounts the section; later visits reuse its state.
            child: _VisitedPageStack(
              selectedIndex: selectedIndex,
              pages: pages,
              lazyMount: lazyMount,
            ),
          ),
        ],
      ),
      bottomNavigationBar: desktop || keyboardVisible
          ? null
          : KeyedSubtree(
              key: const ValueKey('mobile-bottom-navigation'),
              child: LiquidGlassNavigationBar(
                selectedIndex: selectedIndex,
                onDestinationSelected: onDestinationSelected,
                onOpenTools: onOpenTools,
                manualLabels: manualMenu != null,
              ),
            ),
    );
  }
}

class _VisitedPageStack extends StatefulWidget {
  const _VisitedPageStack({
    required this.selectedIndex,
    required this.pages,
    required this.lazyMount,
  });

  final int selectedIndex;
  final List<Widget> pages;
  final bool lazyMount;

  @override
  State<_VisitedPageStack> createState() => _VisitedPageStackState();
}

class _VisitedPageStackState extends State<_VisitedPageStack> {
  final Set<int> _visited = <int>{};

  void _recordMountedDestinations() {
    if (widget.lazyMount) {
      _visited.add(widget.selectedIndex);
    } else {
      _visited.addAll(Iterable<int>.generate(widget.pages.length));
    }
  }

  @override
  void initState() {
    super.initState();
    _recordMountedDestinations();
  }

  @override
  void didUpdateWidget(covariant _VisitedPageStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    _recordMountedDestinations();
  }

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: widget.selectedIndex,
    children: [
      for (var index = 0; index < widget.pages.length; index++)
        if (_visited.contains(index))
          AnimatedOpacity(
            key: ValueKey('shell-page-transition-$index'),
            opacity: index == widget.selectedIndex ? 1 : 0,
            duration: FolegoMotion.duration(context, milliseconds: 150),
            curve: Curves.easeOutCubic,
            child: widget.pages[index],
          )
        else
          const SizedBox.shrink(),
    ],
  );
}

class DesktopNavigationSidebar extends StatelessWidget {
  const DesktopNavigationSidebar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.compact,
    this.onOpenTools,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final bool compact;
  final VoidCallback? onOpenTools;

  @override
  Widget build(BuildContext context) {
    final items = <_DesktopNavItem>[
      _DesktopNavItem(icon: AppIcons.home, label: 'hoje'),
      _DesktopNavItem(icon: AppIcons.transactions, label: 'movimentos'),
      _DesktopNavItem(icon: AppIcons.plan, label: 'futuro'),
    ];

    final brightness = Theme.of(context).brightness;
    final surface = AppColors.surface(brightness);
    final border = AppColors.border(brightness);
    final primaryText = AppColors.primaryText(brightness);
    final secondaryText = AppColors.secondaryText(brightness);
    final accent = AppColors.primaryPurple(brightness);
    final width = compact ? 216.0 : 248.0;
    final motionDuration = FolegoMotion.duration(context, milliseconds: 160);

    return Material(
      key: const ValueKey('desktop-sidebar'),
      color: surface,
      child: SafeArea(
        right: false,
        child: Container(
          width: width,
          decoration: BoxDecoration(
            border: Border(right: BorderSide(color: border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 24, 18, 18),
                child: Text(
                  'fôlego',
                  style: AppTypography.display(
                    context,
                    fontSize: 26,
                    color: primaryText,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
                child: Container(
                  height: 3,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: .24,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 5),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return Semantics(
                      selected: selectedIndex == index,
                      button: true,
                      label: item.label,
                      child: Tooltip(
                        message: item.label,
                        waitDuration: const Duration(milliseconds: 600),
                        child: InkWell(
                          key: ValueKey('desktop-nav-$index'),
                          onTap: () => onDestinationSelected(index),
                          borderRadius: BorderRadius.circular(AppRadii.control),
                          hoverColor: accent.withValues(alpha: .07),
                          focusColor: accent.withValues(alpha: .10),
                          highlightColor: accent.withValues(alpha: .10),
                          child: AnimatedContainer(
                            duration: motionDuration,
                            curve: Curves.easeOutCubic,
                            constraints: const BoxConstraints(minHeight: 52),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: selectedIndex == index
                                  ? accent.withValues(alpha: .11)
                                  : AppColors.transparent,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  item.icon,
                                  size: 21,
                                  color: selectedIndex == index
                                      ? accent
                                      : secondaryText,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    item.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.body(
                                      context,
                                      fontSize: 14,
                                      fontWeight: selectedIndex == index
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selectedIndex == index
                                          ? accent
                                          : primaryText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (onOpenTools != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                    key: const ValueKey('desktop-tools-button'),
                    onPressed: onOpenTools,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('contas e ajustes'),
                  ),
                ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopNavItem {
  const _DesktopNavItem({required this.icon, required this.label});

  final IconData icon;
  final String label;
}

/// The manual finance menu gives every everyday money tool a direct destination.
/// Pages and actions still use the existing authenticated Fôlego feature screens.
class ManualFinanceNavAction {
  const ManualFinanceNavAction(
    this.label,
    this.icon,
    this.onTap, {
    this.selected = false,
    this.sectionStart = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;
  final bool sectionStart;
}

class _ManualFinanceSidebar extends StatelessWidget {
  const _ManualFinanceSidebar({required this.items, required this.compact});
  final List<ManualFinanceNavAction> items;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = FolegoColorTokens.of(context);
    return SizedBox(
      width: compact ? 226 : 300,
      child: SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 0, 16),
          child: Material(
            key: const ValueKey('desktop-sidebar'),
            color: color.superficie,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 16, 20),
                  child: Row(
                    children: [
                      Icon(
                        Icons.donut_large_rounded,
                        color: color.marca,
                        size: 29,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'fôlego',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 25,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -1,
                            color: color.textoPrincipal,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                    children: [
                      for (final item in items) ...[
                        if (item.sectionStart)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 9),
                            child: Divider(height: 1),
                          ),
                        Semantics(
                          button: true,
                          selected: item.selected,
                          label: item.label,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: item.onTap,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 44),
                              decoration: BoxDecoration(
                                color: item.selected
                                    ? (Theme.of(context).brightness ==
                                              Brightness.light
                                          ? const Color(0xFFD9FBE6)
                                          : color.marca.withValues(alpha: .16))
                                    : AppColors.transparent,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    item.icon,
                                    size: 20,
                                    color: item.selected
                                        ? color.marca
                                        : color.textoSecundario,
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      style: TextStyle(
                                        color: color.textoPrincipal,
                                        fontFamily: 'Inter',
                                        fontSize: 14,
                                        fontWeight: item.selected
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                  child: Text(
                    'Minhas finanças',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: color.textoSecundario,
                      letterSpacing: .4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
