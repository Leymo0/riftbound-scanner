import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cards.dart';
import 'model.dart';

/// Colours: bright, soft, rounded "binder" look.
class P {
  static const bgTop = Color(0xFFF3F7FF);
  static const bgBottom = Color(0xFFE3ECFB);
  static const ink = Color(0xFF1C2742);
  static const sub = Color(0xFF6E7C9A);
  static const line = Color(0xFFD9E2F2);
  static const card = Colors.white;
  static const accent = Color(0xFF3B7BF6);
  static const accent2 = Color(0xFF8A5CF6);
  static const red = Color(0xFFE5484D);
  static const orange = Color(0xFFF59E2B);
  static const yellow = Color(0xFFF2C94C);
  static const green = Color(0xFF30A46C);
  static const blue = Color(0xFF2F80ED);
  static const shared = Color(0xFF7B61FF);
}

ThemeData appTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorSchemeSeed: P.accent,
    scaffoldBackgroundColor: P.bgTop,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: P.ink, displayColor: P.ink),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: P.ink,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: P.ink),
      systemOverlayStyle: SystemUiOverlayStyle.dark,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      side: const BorderSide(color: P.line),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: P.line)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: P.line)),
    ),
  );
}

Color confColor(int c) {
  if (c >= 90) return P.green;
  if (c >= 71) return P.yellow;
  if (c >= 51) return P.orange;
  return P.red;
}

Color progressColor(DeckReport r) {
  if (r.isBlue) return P.blue;
  final p = r.progress;
  if (p >= 1) return P.green;
  if (p >= 0.8) return P.yellow;
  if (p >= 0.5) return P.orange;
  return P.red;
}

const domainColors = {
  'Fury': Color(0xFFE5484D),
  'Calm': Color(0xFF30A46C),
  'Mind': Color(0xFF2F80ED),
  'Body': Color(0xFFF08C2E),
  'Chaos': Color(0xFF8A5CF6),
  'Order': Color(0xFFE2B53E),
};

/// Soft gradient page background.
class Bg extends StatelessWidget {
  final Widget child;
  const Bg({super.key, required this.child});
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [P.bgTop, P.bgBottom]),
        ),
        child: child,
      );
}

/// White rounded panel.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: P.card,
        borderRadius: BorderRadius.circular(22),
        elevation: 0,
        shadowColor: Colors.black12,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: P.line),
              boxShadow: const [BoxShadow(color: Color(0x14324B7A), blurRadius: 14, offset: Offset(0, 4))],
            ),
            child: child,
          ),
        ),
      );
}

/// Small rounded label.
class Tag extends StatelessWidget {
  final String text;
  final Color color;
  final VoidCallback? onTap;
  final bool solid;
  const Tag(this.text, this.color, {super.key, this.onTap, this.solid = true});
  @override
  Widget build(BuildContext context) {
    final t = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text,
          maxLines: 1,
          style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: solid ? (color == P.yellow ? P.ink : Colors.white) : color)),
    );
    return onTap == null ? t : GestureDetector(onTap: onTap, child: t);
  }
}

/// Card picture from Piltover Archive, with a soft placeholder.
class CardImage extends StatelessWidget {
  final RCard? card;
  final double radius;
  final int cacheWidth;
  const CardImage(this.card, {super.key, this.radius = 12, this.cacheWidth = 300});
  @override
  Widget build(BuildContext context) {
    final c = card;
    final ph = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFFDCE6FA), Color(0xFFEDE4FF)]),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(6),
      child: Text(c?.name ?? '?',
          textAlign: TextAlign.center,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: P.sub)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AspectRatio(
        aspectRatio: 63 / 88,
        child: (c == null || c.code.isEmpty)
            ? ph
            : Image.network(c.imageUrl,
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                errorBuilder: (_, __, ___) => ph,
                loadingBuilder: (ctx, child, prog) => prog == null ? child : ph),
      ),
    );
  }
}

/// Flips in from a card back the first time it's shown.
class FlipIn extends StatelessWidget {
  final Widget child;
  const FlipIn({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutBack,
      builder: (ctx, t, _) {
        final angle = (1 - t.clamp(0.0, 1.0)) * math.pi;
        final showBack = angle > math.pi / 2;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angle),
          child: showBack ? const CardBack() : child,
        );
      },
    );
  }
}

class CardBack extends StatelessWidget {
  const CardBack({super.key});
  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 63 / 88,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: const LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [P.accent, P.accent2]),
          ),
          child: const Center(child: Icon(Icons.auto_awesome, color: Colors.white70, size: 28)),
        ),
      );
}

/// Stop sign / orange circle next to a deck.
class DeckStatus extends StatelessWidget {
  final DeckReport? r;
  const DeckStatus(this.r, {super.key});
  @override
  Widget build(BuildContext context) {
    final r = this.r;
    if (r == null) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (r.isIllegal)
        const Padding(
          padding: EdgeInsets.only(left: 4),
          child: Icon(Icons.dangerous, color: P.red, size: 20),
        ),
      if (r.issues.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Container(
              width: 14, height: 14, decoration: const BoxDecoration(color: P.orange, shape: BoxShape.circle)),
        ),
    ]);
  }
}

class DeckProgress extends StatelessWidget {
  final DeckReport r;
  const DeckProgress(this.r, {super.key});
  @override
  Widget build(BuildContext context) {
    final col = progressColor(r);
    return Row(children: [
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: r.progress,
            minHeight: 9,
            backgroundColor: P.line,
            valueColor: AlwaysStoppedAnimation(col),
          ),
        ),
      ),
      const SizedBox(width: 8),
      Text('${r.ownedMainLegend}/41',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: P.sub)),
    ]);
  }
}

Future<String?> askText(BuildContext context, String title, {String initial = '', String hint = ''}) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctl,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String body, {String yes = 'Yes'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  return r == true;
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}
