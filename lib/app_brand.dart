import 'package:flutter/material.dart';

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 72, this.compact = false});

  final double size;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final icon = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colorScheme.primary,
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: compact
            ? null
            : [
                BoxShadow(
                  color: colorScheme.primary.withOpacity(0.24),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.directions_car_filled_rounded,
              size: size * 0.48, color: colorScheme.onPrimary),
          Positioned(
            bottom: size * 0.15,
            child: Container(
              width: size * 0.38,
              height: size * 0.14,
              decoration: BoxDecoration(
                color: colorScheme.onPrimary,
                borderRadius: BorderRadius.circular(size * 0.04),
              ),
              alignment: Alignment.center,
              child: Text(
                'LPR',
                style: TextStyle(
                  color: colorScheme.primary,
                  fontSize: size * 0.085,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return compact
        ? icon
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              SizedBox(height: size * 0.24),
              Text(
                'IndoLPR Vision',
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: size * 0.28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                ),
              ),
              SizedBox(height: size * 0.06),
              Text(
                'Campus Gate Recognition',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: size * 0.16,
                  letterSpacing: 0,
                ),
              ),
            ],
          );
  }
}
