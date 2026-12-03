import 'package:flutter/material.dart';

class AdaptiveTile extends StatelessWidget {
  const AdaptiveTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });
  final Widget? leading, subtitle, trailing;
  final Widget title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth >= 520 &&
          MediaQuery.textScalerOf(context).scale(16) <= 22) {
        return ListTile(
          leading: leading,
          title: title,
          subtitle: subtitle,
          trailing: trailing,
          onTap: onTap,
        );
      }
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (leading != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: leading!,
                ),
              const SizedBox(height: 8),
              title,
              if (subtitle != null) ...[const SizedBox(height: 8), subtitle!],
              if (trailing != null) ...[const SizedBox(height: 8), trailing!],
            ],
          ),
        ),
      );
    },
  );
}
