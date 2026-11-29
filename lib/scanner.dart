import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'cards.dart';
import 'sfx.dart';
import 'theme.dart';

/// One scanned card (or, while [gridRows] > 1 and pending, a whole grid photo being read).
class Scan {
  final int id;
  String photoPath;
  Identification? result;
  bool removed = false;
  int qty = 1;
  int gridRows = 1, gridCols = 1;
  void Function(Scan)? onDone;
  Scan(this.id, this.photoPath);
  bool get pending => result == null;
  bool get isGridShot => gridRows * gridCols > 1;
  RCard? get card => (removed || qty <= 0) ? null : result?.card;
}

/// Grid layouts offered before scanning (rows x columns).
class GridLayout {
  final int rows, cols;
  const GridLayout(this.rows, this.cols);
  int get cells => rows * cols;
  String get label => cells == 1 ? 'Single' : '$cols×$rows';
  @override
  bool operator ==(Object o) => o is GridLayout && o.rows == rows && o.cols == cols;
  @override
  int get hashCode => rows * 31 + cols;
}

const gridLayouts = [
  GridLayout(1, 1),
  GridLayout(1, 2),
  GridLayout(1, 3),
  GridLayout(2, 2),
  GridLayout(2, 3),
  GridLayout(3, 3),
  GridLayout(3, 4),
  GridLayout(4, 3),
  GridLayout(4, 4),
];

class _Line {
  final Rect box;
  final String text;
  _Line(this.box, this.text);
}

/// Splits a photo's text lines into grid cells (row by row). Text on a Riftbound card starts
/// around the middle (name) and ends at the collector line, so the top row's text begins about
/// half a card below the cards' top edge; the cell maths allows for that.
List<List<String>> splitGrid(List<_Line> lines, int rows, int cols) {
  final cells = List.generate(rows * cols, (_) => <_Line>[]);
  final useful = lines.where((l) => l.text.trim().length >= 2).toList();
  if (useful.isEmpty) return cells.map((_) => <String>[]).toList();
  var top = double.infinity, bottom = -double.infinity, left = double.infinity, right = -double.infinity;
  for (final l in useful) {
    top = math.min(top, l.box.top);
    bottom = math.max(bottom, l.box.bottom);
    left = math.min(left, l.box.left);
    right = math.max(right, l.box.right);
  }
  const textStart = 0.5; // fraction of a card above the first text line
  final h = (bottom - top) / (rows - textStart).clamp(0.5, 99);
  final w = (right - left) / cols;
  for (final l in useful) {
    final c = l.box.center;
    final r = ((c.dy - top + textStart * h) / h).floor().clamp(0, rows - 1);
    final k = ((c.dx - left) / w).floor().clamp(0, cols - 1);
    cells[r * cols + k].add(l);
  }
  return [
    for (final cell in cells) (cell..sort((a, b) => a.box.top.compareTo(b.box.top))).map((l) => l.text).toList()
  ];
}

/// Reads photos in the background, one after another, even if the screen that took them closes.
class ScanService {
  static final ScanService instance = ScanService._();
  ScanService._();

  CardDb? db;
  TextRecognizer? _ocr;
  int _nextId = 0;

  Scan newScan(String path) => Scan(_nextId++, path);

  Future<void> _tail = Future.value();

  /// Reads one photo. For a grid, returns one result per cell that has a card (row by row).
  Future<List<Identification>> recognize(String path, {int rows = 1, int cols = 1}) {
    final done = Completer<List<Identification>>();
    _tail = _tail.then((_) async {
      try {
        _ocr ??= TextRecognizer(script: TextRecognitionScript.latin);
        final text = await _ocr!.processImage(InputImage.fromFilePath(path));
        final lines = <_Line>[
          for (final b in text.blocks)
            for (final l in b.lines) _Line(l.boundingBox, l.text),
        ];
        if (rows * cols == 1) {
          done.complete([db!.identify(lines.map((l) => l.text).toList())]);
        } else {
          final out = <Identification>[];
          for (final cell in splitGrid(lines, rows, cols)) {
            if (cell.join().replaceAll(RegExp(r'\s'), '').length < 4) continue; // empty spot
            out.add(db!.identify(cell));
          }
          done.complete(out);
        }
      } catch (_) {
        done.complete([const Identification(null, 0, 'Couldn\'t read photo')]);
      }
    });
    return done.future;
  }

  /// Single-card read for the deck scanner.
  void read(Scan s) {
    recognize(s.photoPath).then((r) {
      s.result = r.first;
      try {
        s.onDone?.call(s);
      } catch (_) {}
    });
  }
}

/// Camera area: tap anywhere to take a photo. Taking the photo is the only thing that waits;
/// extra taps are queued and reading happens in the background.
class CameraBox extends StatefulWidget {
  final void Function(Scan) onShot;
  final String hint;
  final int pending;
  final GridLayout layout;
  final String? banner; // e.g. "Rescanning card #4"
  final bool? highRes; // defaults to true for grids
  bool get _hi => highRes ?? layout.cells > 1;
  const CameraBox(
      {super.key,
      required this.onShot,
      this.hint = 'One card in the frame · tap anywhere',
      this.pending = 0,
      this.layout = const GridLayout(1, 1),
      this.banner,
      this.highRes});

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
      final cam = CameraController(back, widget._hi ? ResolutionPreset.max : ResolutionPreset.veryHigh,
          enableAudio: false);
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
  void didUpdateWidget(CameraBox old) {
    super.didUpdateWidget(old);
    if (old._hi != widget._hi) {
      final cam = _cam;
      _cam = null;
      cam?.dispose();
      setState(() {});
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
        Sfx.tick();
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
              IgnorePointer(child: GridGuide(layout: widget.layout)),
              if (widget.banner != null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 54,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: P.orange, borderRadius: BorderRadius.circular(14)),
                      child: Text(widget.banner!,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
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


/// Card outlines drawn over the camera for the chosen layout.
class GridGuide extends StatelessWidget {
  final GridLayout layout;
  const GridGuide({super.key, required this.layout});
  @override
  Widget build(BuildContext context) {
    const gap = 6.0;
    return LayoutBuilder(builder: (ctx, box) {
      final aspect = (layout.cols * 63 + (layout.cols - 1) * gap) / (layout.rows * 88 + (layout.rows - 1) * gap);
      var w = box.maxWidth * 0.9, h = w / aspect;
      if (h > box.maxHeight * 0.84) {
        h = box.maxHeight * 0.84;
        w = h * aspect;
      }
      final cw = (w - gap * (layout.cols - 1)) / layout.cols;
      final ch = (h - gap * (layout.rows - 1)) / layout.rows;
      return Center(
        child: SizedBox(
          width: w,
          height: h,
          child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (var r = 0; r < layout.rows; r++)
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (var c = 0; c < layout.cols; c++)
                  Container(
                    width: cw,
                    height: ch,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white70, width: layout.cells > 1 ? 1.5 : 2),
                      borderRadius: BorderRadius.circular(layout.cells > 4 ? 6 : 12),
                    ),
                  ),
              ]),
          ]),
        ),
      );
    });
  }
}

/// Tiny picture of a layout, for the layout picker.
class LayoutDiagram extends StatelessWidget {
  final GridLayout layout;
  final double height;
  final Color color;
  const LayoutDiagram(this.layout, {super.key, this.height = 34, this.color = P.accent});
  @override
  Widget build(BuildContext context) {
    final gap = height / 22;
    final ch = (height - gap * (layout.rows - 1)) / layout.rows;
    final cw = ch * 63 / 88;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (var r = 0; r < layout.rows; r++)
        Padding(
          padding: EdgeInsets.only(top: r == 0 ? 0 : gap),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var c = 0; c < layout.cols; c++)
              Container(
                width: cw,
                height: ch,
                margin: EdgeInsets.only(left: c == 0 ? 0 : gap),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(cw / 6)),
              ),
          ]),
        ),
    ]);
  }
}

/// Bottom sheet to pick the grid layout. Returns the chosen layout.
Future<GridLayout?> pickLayout(BuildContext context, GridLayout current) {
  return showModalBottomSheet<GridLayout>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('How are the cards laid out?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Lay cards in a neat grid, edges close together, bottom code lines visible.',
              style: TextStyle(color: P.sub, fontSize: 13)),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.05,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final l in gridLayouts)
                Material(
                  color: l == current ? P.accent.withValues(alpha: 0.12) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: l == current ? P.accent : P.line, width: l == current ? 2 : 1),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => Navigator.pop(ctx, l),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      LayoutDiagram(l, height: 46),
                      const SizedBox(height: 8),
                      Text(l.cells == 1 ? 'Single' : '${l.cols}×${l.rows} · ${l.cells}',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ),
            ],
          ),
        ]),
      ),
    ),
  );
}
