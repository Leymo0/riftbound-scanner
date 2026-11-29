import 'package:audioplayers/audioplayers.dart';

/// Soft UI sounds. Fire-and-forget; never throws.
class Sfx {
  static bool enabled = true;
  static final Map<String, List<AudioPlayer>> _pool = {};
  static final Map<String, int> _next = {};

  static Future<void> play(String name, {double volume = 1.0}) async {
    if (!enabled) return;
    try {
      final players = _pool.putIfAbsent(name, () => List.generate(3, (_) => AudioPlayer()));
      final i = (_next[name] ?? 0) % players.length;
      _next[name] = i + 1;
      final p = players[i];
      await p.stop();
      await p.play(AssetSource('sfx/$name.wav'), volume: volume, mode: PlayerMode.lowLatency);
    } catch (_) {}
  }

  static void tick() => play('tick');
  static void pop() => play('pop');
  static void error() => play('soft_error');
  static void chime() => play('chime');
  static void flip() => play('flip');
  static void sparkle() => play('sparkle');
  static void whoosh() => play('whoosh');
  static void ding() => play('ding');
}
