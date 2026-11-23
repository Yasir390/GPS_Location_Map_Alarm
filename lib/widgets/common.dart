import 'package:flutter/material.dart';

import '../theme.dart';

class SectionTitle extends StatelessWidget {
  final String text;
  final Color? color;
  const SectionTitle(this.text, {super.key, this.color});
  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: color));
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool loading;
  const PrimaryButton({super.key, required this.label, required this.icon, this.onTap, this.loading = false});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: onTap == null ? AppColors.violet.withValues(alpha: 0.5) : AppColors.violet,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: loading ? null : onTap,
            child: SizedBox(
              height: 62,
              child: Center(
                child: loading
                    ? const SizedBox(
                        width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.6))
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, color: Colors.white),
                          const SizedBox(width: 10),
                          Text(label,
                              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
}

/// Teardrop destination pin.
class DestPin extends StatelessWidget {
  final double size;
  const DestPin({super.key, this.size = 48});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Icon(Icons.location_on_rounded, size: size, color: AppColors.pink,
                shadows: const [Shadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))]),
            Positioned(
              top: size * 0.2,
              child: Container(
                width: size * 0.3,
                height: size * 0.3,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              ),
            ),
          ],
        ),
      );
}

/// Pulsing blue "you are here" dot.
class MeDot extends StatefulWidget {
  const MeDot({super.key});
  @override
  State<MeDot> createState() => _MeDotState();
}

class _MeDotState extends State<MeDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 16 + 30 * _c.value,
              height: 16 + 30 * _c.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF3D8BFF).withValues(alpha: 0.35 * (1 - _c.value)),
              ),
            ),
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF3D8BFF),
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
              ),
            ),
          ],
        ),
      );
}

Future<void> showInfoSheet(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String body,
  required String action,
  required Future<dynamic> Function() onAction,
}) =>
    showModalBottomSheet(
      context: context,
      backgroundColor: context.pal.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                  width: 40, height: 4,
                  decoration: BoxDecoration(color: ctx.pal.line, borderRadius: BorderRadius.circular(4))),
              const SizedBox(height: 22),
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: AppColors.violet, borderRadius: BorderRadius.circular(22)),
                child: Icon(icon, color: Colors.white, size: 32),
              ),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(body, textAlign: TextAlign.center,
                  style: TextStyle(color: ctx.pal.muted, height: 1.5)),
              const SizedBox(height: 22),
              PrimaryButton(
                label: action,
                icon: Icons.arrow_forward_rounded,
                onTap: () async {
                  Navigator.pop(ctx);
                  await onAction();
                },
              ),
            ],
          ),
        ),
      ),
    );

/// Small round icon button used for the theme / language toggles.
class ToggleChip extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;
  final VoidCallback onTap;
  const ToggleChip({super.key, required this.icon, this.label, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: pal.card,
        shape: StadiumBorder(side: BorderSide(color: pal.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: 44,
            constraints: const BoxConstraints(minWidth: 44),
            padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 12),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  transitionBuilder: (c, a) => RotationTransition(turns: Tween(begin: 0.6, end: 1.0).animate(a),
                      child: FadeTransition(opacity: a, child: c)),
                  child: Icon(icon, key: ValueKey(icon), size: 20, color: AppColors.violet),
                ),
                if (label != null) ...[
                  const SizedBox(width: 6),
                  Text(label!, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: pal.ink)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
