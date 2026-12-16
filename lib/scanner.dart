import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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
  ScanFrame? frame; // what the camera box showed when the photo was taken
  Set<String>? types; // only these card types (e.g. {'Legend'})
  void Function(Scan)? onDone;
  Scan(this.id, this.photoPath);
  bool get pending => result == null;
  bool get isGridShot => gridRows * gridCols > 1;
  int choice = 0; // which of [options] the user picked (0 = the scanner's best guess)

  /// The best guess plus up to 2 runner-ups.
  List<RCard> get options => [if (result?.card != null) result!.card!, ...?result?.alts];

  /// The card this scan counts as (what was picked), even if removed.
  RCard? get picked {
    final o = options;
    if (o.isEmpty) return null;
    return o[choice.clamp(0, o.length - 1)];
  }

  RCard? get card => (removed || qty <= 0) ? null : picked;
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

/// Where the outlines were on screen, so only text inside them is read.
class ScanFrame {
  final Size box; // camera box size on screen
  final Size preview; // camera preview size, upright
  final List<Rect> cells; // outlines in box coordinates, row by row
  const ScanFrame(this.box, this.preview, this.cells);
}

/// Outline rectangles for a layout inside a camera box of [box] size. [insets] keeps the outlines out of
/// whatever is drawn over the camera (header, side strip, bottom bar), so they're centred in the part you see.
List<Rect> guideRects(Size box, GridLayout layout, {EdgeInsets insets = EdgeInsets.zero}) {
  final area = insets.deflateRect(Offset.zero & box);
  if (area.width <= 0 || area.height <= 0) return guideRects(box, layout);
  const gap = 6.0;
  final grid = layout.cells > 1;
  final aspect = (layout.cols * 63 + (layout.cols - 1) * gap) / (layout.rows * 88 + (layout.rows - 1) * gap);
  var w = area.width * (grid ? 0.96 : 0.98), h = w / aspect;
  final maxH = area.height * (grid ? 0.9 : 0.84);
  if (h > maxH) {
    h = maxH;
    w = h * aspect;
  }
  final cw = (w - gap * (layout.cols - 1)) / layout.cols;
  final ch = (h - gap * (layout.rows - 1)) / layout.rows;
  final left = area.left + (area.width - w) / 2, top = area.top + (area.height - h) / 2;
  return [
    for (var r = 0; r < layout.rows; r++)
      for (var c = 0; c < layout.cols; c++) Rect.fromLTWH(left + c * (cw + gap), top + r * (ch + gap), cw, ch)
  ];
}

/// Maps a point in the camera box to pixel coordinates in the photo. The preview fills the box
/// (cover); preview and photo are both centred crops of a 3:4 sensor.
Offset _boxToPhoto(Offset p, ScanFrame f, Size photo) {
  final pv = f.preview;
  final s = math.max(f.box.width / pv.width, f.box.height / pv.height);
  final dw = pv.width * s, dh = pv.height * s;
  final u = (p.dx - (f.box.width - dw) / 2) / dw, v = (p.dy - (f.box.height - dh) / 2) / dh;
  (double, double) crop(double aspect) => aspect < 0.75 ? (aspect / 0.75, 1.0) : (1.0, 0.75 / aspect);
  final (pfx, pfy) = crop(pv.width / pv.height);
  final (ffx, ffy) = crop(photo.width / photo.height);
  final sx = 0.5 + (u - 0.5) * pfx, sy = 0.5 + (v - 0.5) * pfy; // sensor
  return Offset((0.5 + (sx - 0.5) / ffx) * photo.width, (0.5 + (sy - 0.5) / ffy) * photo.height);
}

Rect _rectToPhoto(Rect r, ScanFrame f, Size photo) =>
    Rect.fromPoints(_boxToPhoto(r.topLeft, f, photo), _boxToPhoto(r.bottomRight, f, photo));

/// Upright pixel size of a JPEG (reads the header and EXIF orientation only).
Size? jpegSize(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var orientation = 1;
  var i = 2;
  int? w, h;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) {
      i++;
      continue;
    }
    final m = b[i + 1];
    if (m == 0xFF) {
      i++;
      continue;
    }
    if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
      i += 2;
      continue;
    }
    final len = (b[i + 2] << 8) | b[i + 3];
    if (m == 0xE1 && orientation == 1) orientation = _exifOrientation(b, i + 4);
    if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) {
      h = (b[i + 5] << 8) | b[i + 6];
      w = (b[i + 7] << 8) | b[i + 8];
      break;
    }
    i += 2 + len;
  }
  if (w == null || h == null || w == 0 || h == 0) return null;
  return orientation >= 5 ? Size(h.toDouble(), w.toDouble()) : Size(w.toDouble(), h.toDouble());
}

int _exifOrientation(Uint8List b, int start) {
  if (start + 14 > b.length) return 1;
  if (!(b[start] == 0x45 && b[start + 1] == 0x78 && b[start + 2] == 0x69 && b[start + 3] == 0x66)) return 1;
  final t = start + 6;
  final little = b[t] == 0x49;
  int u16(int o) => little ? b[o] | (b[o + 1] << 8) : (b[o] << 8) | b[o + 1];
  int u32(int o) => little
      ? b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)
      : (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  final ifd = t + u32(t + 4);
  if (ifd + 2 > b.length) return 1;
  final n = u16(ifd);
  for (var k = 0; k < n; k++) {
    final e = ifd + 2 + k * 12;
    if (e + 12 > b.length) break;
    if (u16(e) == 0x0112) return u16(e + 8);
  }
  return 1;
}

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
  Future<List<Identification>> recognize(String path,
      {int rows = 1, int cols = 1, ScanFrame? frame, Set<String>? types}) {
    final done = Completer<List<Identification>>();
    _tail = _tail.then((_) async {
      try {
        _ocr ??= TextRecognizer(script: TextRecognitionScript.latin);
        final text = await _ocr!.processImage(InputImage.fromFilePath(path));
        final lines = <_Line>[
          for (final b in text.blocks)
            for (final l in b.lines) _Line(l.boundingBox, l.text),
        ];
        // Where the on-screen outlines fall in the photo.
        List<Rect>? cells;
        if (frame != null && frame.cells.length == rows * cols && frame.preview.width > 0) {
          final size = jpegSize(await File(path).readAsBytes());
          if (size != null) cells = [for (final r in frame.cells) _rectToPhoto(r, frame, size)];
        }
        if (rows * cols == 1) {
          var use = lines;
          if (cells != null) {
            final zone = cells.first.inflate(cells.first.width * 0.12);
            final inside = lines.where((l) => zone.contains(l.box.center)).toList();
            if (inside.isNotEmpty) use = inside;
          }
          done.complete([db!.identify(use.map((l) => l.text).toList(), types: types)]);
        } else {
          List<List<String>> split;
          final byCell = cells == null ? null : List.generate(cells.length, (_) => <_Line>[]);
          var placed = 0;
          if (cells != null) {
            final zones = [for (final c in cells) c.inflate(c.width * 0.04)];
            for (final l in lines) {
              for (var k = 0; k < zones.length; k++) {
                if (zones[k].contains(l.box.center)) {
                  byCell![k].add(l);
                  placed++;
                  break;
                }
              }
            }
          }
          if (byCell != null && placed >= 2) {
            split = [
              for (final c in byCell)
                (c..sort((a, b) => a.box.top.compareTo(b.box.top))).map((l) => l.text).toList()
            ];
          } else {
            split = splitGrid(lines, rows, cols);
          }
          final out = <Identification>[];
          for (final cell in split) {
            if (cell.join().replaceAll(RegExp(r'\s'), '').length < 4) continue; // empty spot
            out.add(db!.identify(cell, types: types));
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
    recognize(s.photoPath, frame: s.frame, types: s.types).then((r) {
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
  final EdgeInsets guideInsets; // parts of the box covered by other widgets
  final bool fullScreen; // no rounded corners
  final bool showTorch; // false when the page puts the flash button in its own toolbar
  bool get _hi => highRes ?? layout.cells > 1;
  const CameraBox(
      {super.key,
      required this.onShot,
      this.hint = 'One card in the frame · tap anywhere',
      this.pending = 0,
      this.layout = const GridLayout(1, 1),
      this.banner,
      this.highRes,
      this.guideInsets = EdgeInsets.zero,
      this.fullScreen = false,
      this.showTorch = true});

  @override
  State<CameraBox> createState() => CameraBoxState();
}

class CameraBoxState extends State<CameraBox> with WidgetsBindingObserver {
  CameraController? _cam;
  String? _error;
  bool _capturing = false;
  int _queued = 0;
  bool _torch = false;
  Size _box = Size.zero;

  ScanFrame? _frame() {
    final cam = _cam;
    final ps = cam?.value.previewSize;
    if (cam == null || ps == null || _box.isEmpty) return null;
    final upright = ps.width > ps.height ? Size(ps.height, ps.width) : ps;
    return ScanFrame(_box, upright, guideRects(_box, widget.layout, insets: widget.guideInsets));
  }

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
        widget.onShot(ScanService.instance.newScan(file.path)..frame = _frame());
      } while (_queued > 0 && _cam == cam && mounted);
    } catch (_) {
      _queued = 0;
      if (mounted) toast(context, 'Photo failed, tap again');
    } finally {
      _capturing = false;
    }
  }

  bool get torch => _torch;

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
    return LayoutBuilder(builder: (ctx, constraints) {
      _box = Size(constraints.maxWidth, constraints.maxHeight);
      return _buildBox(preview);
    });
  }

  Widget _buildBox(Widget preview) {
    final ins = widget.guideInsets;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.fullScreen ? 0 : 26),
      child: Container(
        color: Colors.black,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: shutter,
          child: Stack(
            fit: StackFit.expand,
            children: [
              preview,
              IgnorePointer(child: GridGuide(layout: widget.layout, insets: ins)),
              if (widget.banner != null)
                Positioned(
                  left: ins.left,
                  right: ins.right,
                  top: ins.top + 54,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: P.orange, borderRadius: BorderRadius.circular(14)),
                      child: Text(widget.banner!,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              if (widget.showTorch)
              Positioned(
                right: ins.right + 8,
                top: ins.top + 8,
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
                  left: ins.left + 10,
                  top: ins.top + 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                    child: Text('Reading ${widget.pending}…',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                ),
              Positioned(
                left: ins.left,
                right: ins.right,
                bottom: ins.bottom + 10,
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
    final card = s.picked;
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
  final EdgeInsets insets;
  const GridGuide({super.key, required this.layout, this.insets = EdgeInsets.zero});
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, box) {
      final rects = guideRects(Size(box.maxWidth, box.maxHeight), layout, insets: insets);
      return Stack(children: [
        for (final r in rects)
          Positioned.fromRect(
            rect: r,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white70, width: layout.cells > 1 ? 1.5 : 2),
                borderRadius: BorderRadius.circular(layout.cells > 4 ? 6 : 12),
              ),
            ),
          ),
      ]);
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
