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
      child: Image.asset(
        'assets/Lambang_Universitas_Negeri_Medan.png',
        fit: BoxFit.contain,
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
                'Sistem Identifikasi Kendaraan',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: size * 0.28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                ),
              ),
              SizedBox(height: size * 0.06),
              Text(
                'Universitas Negeri Medan',
                textAlign: TextAlign.center,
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
