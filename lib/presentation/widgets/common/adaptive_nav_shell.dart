// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/presentation/widgets/timeline/timeline_metrics.dart';
import 'package:flutter/material.dart';

class AdaptiveNavDestination {
  const AdaptiveNavDestination({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badgeCount;
}

/// 宽屏自适应导航壳：宽度 >= 680dp（平板/折叠屏）左侧渲染常驻 [NavigationRail]，
/// 窄屏直接返回 [body] 由传统抽屉承担导航。
class AdaptiveNavShell extends StatelessWidget {
  const AdaptiveNavShell({
    super.key,
    required this.destinations,
    required this.body,
    this.trailing,
  });

  final List<AdaptiveNavDestination> destinations;
  final Widget body;
  final Widget? trailing;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= kWideLayoutBreakpoint;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < kWideLayoutBreakpoint) return body;
    final extended = width >= 1080;
    final theme = Theme.of(context);

    return Row(
      children: [
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: NavigationRail(
                  extended: extended,
                  minWidth: 68,
                  minExtendedWidth: 196,
                  selectedIndex: null,
                  backgroundColor: theme.colorScheme.surface,
                  onDestinationSelected: (index) {
                    if (index >= 0 && index < destinations.length) {
                      destinations[index].onTap();
                    }
                  },
                  trailing: trailing,
                  destinations: [
                    for (final d in destinations)
                      NavigationRailDestination(
                        icon: d.badgeCount > 0
                            ? Badge.count(
                                count: d.badgeCount,
                                child: Icon(d.icon),
                              )
                            : Icon(d.icon),
                        label: Text(
                          d.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        VerticalDivider(
          width: 1,
          thickness: 1,
          color: theme.colorScheme.outlineVariant.withOpacity(0.5),
        ),
        Expanded(child: body),
      ],
    );
  }
}
