import 'package:flutter/material.dart';

class AppBrand {
  static const String name = 'Salam News Agency';
}


class BrandTitle extends StatelessWidget {
  final Color color;
  final double titleSize;
  final double subtitleSize;
  final bool showSubtitle;
  final String subtitle;
  final MainAxisAlignment alignment;

  const BrandTitle({
    super.key,
    this.color = Colors.white,
    this.titleSize = 18,
    this.subtitleSize = 11,
    this.showSubtitle = true,
    this.subtitle = 'Billing & Ledger',
    this.alignment = MainAxisAlignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: alignment,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Icon(Icons.newspaper, color: color, size: 20),
        ),
        const SizedBox(width: 10),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppBrand.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: titleSize,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
            ),
            if (showSubtitle)
              Text(
                subtitle,
                style: TextStyle(
                  color: color.withValues(alpha: 0.85),
                  fontSize: subtitleSize,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.3,
                ),
              ),
          ],
        ),
      ],
    );
  }
}