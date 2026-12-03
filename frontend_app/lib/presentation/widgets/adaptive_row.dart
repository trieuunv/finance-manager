import 'package:flutter/material.dart';

/// Keeps dashboard cards and form actions readable with narrow widths/large text.
class AdaptiveRow extends StatelessWidget {
  const AdaptiveRow({
    super.key,
    required this.children,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });
  final List<Widget> children;
  final MainAxisAlignment mainAxisAlignment;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (!constraints.hasBoundedWidth) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: mainAxisAlignment,
          crossAxisAlignment: crossAxisAlignment,
          children: children,
        );
      }
      if (constraints.maxWidth >= 420 &&
          MediaQuery.textScalerOf(context).scale(16) <= 22) {
        return Row(
          mainAxisAlignment: mainAxisAlignment,
          crossAxisAlignment: crossAxisAlignment,
          children: children,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children
            .map(
              (child) => child is Flexible
                  ? child.child
                  : child is SizedBox &&
                        child.width != null &&
                        child.child == null
                  ? const SizedBox(height: 12)
                  : child,
            )
            .toList(),
      );
    },
  );
}
