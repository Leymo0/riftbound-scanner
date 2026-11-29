import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'cards.dart';
import 'theme.dart';

/// One photo and what it was read as.
class Scan {
  final int id;
  final String photoPath;
  Identification? result;
  bool removed = false;
  void Function(Scan)? onDone;
  Scan(this.id, this.photoPath);
  bool get pending => result == null;
  RCard? get card => removed ? null : result?.card;
}

/// Reads photos in the background, one after another, even if the screen that took them closes.
class ScanService {
  static final ScanService instance = ScanService._();
  ScanService._();

  CardDb? db;
  TextRecognizer? _ocr;
  final List<Scan> _queue = [];
  bool _busy = false;
  int _nextId = 0;

  Scan newScan(String path) => Scan(_nextId++, path);

  void read(Scan s) {
    _queue.add(s);
    unawaited(_pump());
  }

  Future<void> _pump() async {
    if (_busy) return;
    _busy = true;
    _ocr ??= TextRecognizer(script: TextRecognitionScript.latin);
    while (_queue.isNotEmpty) {
      final s = _queue.removeAt(0);
      Identification res;
      try {
        final text = await _ocr!.processImage(InputImage.fromFilePath(s.photoPath));
        final lines = <String>[
          for (final b in text.blocks)
            for (final l in b.lines) l.text,
        ];
        res = db!.identify(lines);
      } catch (_) {
        res = const Identification(null, 0, 'Couldn\'t read photo');
      }
      s.result = res;
      try {
        s.onDone?.call(s);
      } catch (_) {}
    }
    _busy = false;
  }
}

/// Camera area: tap anywhere to take a photo. Taking the photo is the only thing that waits;
/// extra taps are queued and reading happens in the background.
class CameraBox extends StatefulWidget {
  final void Function(Scan) onShot;
  final String hint;
  final int pending;
  const CameraBox({super.key, required this.onShot, this.hint = 'One card in the frame · tap anywhere', this.pending = 0});

  @override
  State<CameraBox> createState() => CameraBoxState();
}

class CameraBoxState extends State<CameraBox> with WidgetsBindingObserver {
  CameraController? _cam;
  String? _error;
  bool _capturing = false;
  int _queued = 0;
  bool _torch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        if (mounted) setState(() => _error = 'No camera found');
        return;
      }
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final cam = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false);
      await cam.initialize();
      await cam.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
      if (!mounted) {
        await cam.dispose();
        return;
      }
      setState(() {
        _cam = cam;
        _error = null;
      });
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'CameraAccessDenied'
            ? 'Camera permission is off. Turn it on in Settings > Apps > Riftbound Scanner.'
            : 'Camera error: ${e.description ?? e.code}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Camera error: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cam = _cam;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (cam != null) {
        _cam = null;
        cam.dispose();
        if (mounted) setState(() {});
      }
    } else if (state == AppLifecycleState.resumed && _cam == null) {
      _init();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam?.dispose();
    super.dispose();
  }

  Future<void> shutter() async {
    final cam = _cam;
    if (cam == null || !cam.value.isInitialized) return;
    if (_capturing) {
      _queued++;
      return;
    }
    _capturing = true;
    try {
      do {
        if (_queued > 0) _queued--;
        final file = await cam.takePicture();
        HapticFeedback.lightImpact();
        widget.onShot(ScanService.instance.newScan(file.path));
      } while (_queued > 0 && _cam == cam && mounted);
    } catch (_) {
      _queued = 0;
      if (mounted) toast(context, 'Photo failed, tap again');
    } finally {
      _capturing = false;
    }
  }

  Future<void> toggleTorch() async {
    final cam = _cam;
    if (cam == null) return;
    _torch = !_torch;
    try {
      await cam.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
    } catch (_) {
      _torch = false;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    Widget preview;
    if (_error != null) {
      preview = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        ),
      );
    } else if (cam == null || !cam.value.isInitialized) {
      preview = const Center(child: CircularProgressIndicator());
    } else {
      final size = cam.value.previewSize;
      preview = size == null
          ? CameraPreview(cam)
          : FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(width: size.height, height: size.width, child: CameraPreview(cam)),
            );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Container(
        color: Colors.black,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: shutter,
          child: Stack(
            fit: StackFit.expand,
            children: [
              preview,
              IgnorePointer(
                child: Center(
                  child: FractionallySizedBox(
                    heightFactor: 0.82,
                    child: AspectRatio(
                      aspectRatio: 63 / 88,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white70, width: 2),
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 8,
                top: 8,
                child: Material(
                  color: Colors.black38,
                  shape: const CircleBorder(),
                  child: IconButton(
                    onPressed: toggleTorch,
                    icon: Icon(_torch ? Icons.flashlight_on : Icons.flashlight_off, color: Colors.white),
                  ),
                ),
              ),
              if (widget.pending > 0)
                Positioned(
                  left: 10,
                  top: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                    child: Text('Reading ${widget.pending}…',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 10,
                child: IgnorePointer(
                  child: Text(
                    widget.hint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13, shadows: [Shadow(blurRadius: 6)]),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A scanned card in a tray: picture, % pill, name, Wrong button.
class ScanTile extends StatelessWidget {
  final Scan s;
  final VoidCallback? onWrong;
  final String? badge; // e.g. "Main" or "Filled"
  const ScanTile(this.s, {super.key, this.onWrong, this.badge});

  @override
  Widget build(BuildContext context) {
    final res = s.result;
    final card = res?.card;
    final conf = res?.confidence ?? 0;
    final photo = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
          aspectRatio: 63 / 88, child: Image.file(File(s.photoPath), fit: BoxFit.cover, cacheWidth: 240)),
    );
    final Widget image = s.pending ? const CardBack() : FlipIn(child: card != null ? CardImage(card) : photo);
    return Opacity(
      opacity: s.removed ? 0.35 : 1,
      child: SizedBox(
        width: 96,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(children: [
              image,
              if (s.pending)
                const Positioned.fill(
                    child: Center(
                        child: SizedBox(
                            width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white)))),
              if (!s.pending)
                Positioned(left: 4, top: 4, child: Tag('$conf%', confColor(conf))),
              if (badge != null && !s.removed)
                Positioned(right: 4, bottom: 4, child: Tag(badge!, P.accent)),
            ]),
            const SizedBox(height: 4),
            Text(s.removed ? 'Removed' : (s.pending ? 'Reading…' : (card?.name ?? 'Not recognised')),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, height: 1.15, fontWeight: FontWeight.w700)),
            if (card != null)
              Text(card.key, maxLines: 1, style: const TextStyle(fontSize: 10, color: P.sub)),
            SizedBox(
              height: 30,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: P.red),
                onPressed: (s.removed || onWrong == null) ? null : onWrong,
                child: const Text('Wrong', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
