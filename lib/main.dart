import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cards.dart';
import 'pacode.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const ScannerApp());
}

class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Riftbound Scanner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF1F5F94),
        useMaterial3: true,
      ),
      home: const ScannerPage(),
    );
  }
}

/* ---------------- saved list ---------------- */

class Store extends ChangeNotifier {
  final Map<String, int> counts = {};
  SharedPreferences? _prefs;

  int get total => counts.values.fold(0, (a, b) => a + b);

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString('counts');
    if (raw != null) {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      m.forEach((k, v) => counts[k] = (v as num).toInt());
    }
    notifyListeners();
  }

  void _save() {
    _prefs?.setString('counts', jsonEncode(counts));
    notifyListeners();
  }

  void add(String key, [int n = 1]) {
    counts[key] = (counts[key] ?? 0) + n;
    if (counts[key]! <= 0) counts.remove(key);
    _save();
  }

  void clear() {
    counts.clear();
    _save();
  }
}

/* ---------------- one scan ---------------- */

class Scan {
  final int id;
  final String photoPath;
  Identification? result;
  bool removed = false;
  bool added = false;
  Scan(this.id, this.photoPath);
  bool get pending => result == null;
}

Color confColor(int c) {
  if (c >= 90) return const Color(0xFF2E9E5B); // green
  if (c >= 71) return const Color(0xFFE5C02A); // yellow
  if (c >= 51) return const Color(0xFFF08A24); // orange
  return const Color(0xFFD93B30); // red
}

/* ---------------- scanner screen ---------------- */

class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> with WidgetsBindingObserver {
  CameraController? _cam;
  String? _camError;
  CardDb? _db;
  final Store _store = Store();
  final TextRecognizer _ocr = TextRecognizer(script: TextRecognitionScript.latin);

  final List<Scan> _scans = []; // newest first
  final List<Scan> _ocrQueue = [];
  int _nextId = 0;
  bool _capturing = false;
  int _queuedTaps = 0;
  bool _ocrBusy = false;
  bool _torch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store.addListener(_onStore);
    _start();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    await _store.load();
    final db = await CardDb.load();
    if (!mounted) return;
    setState(() => _db = db);
    await _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        setState(() => _camError = 'No camera found');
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
        _camError = null;
      });
    } on CameraException catch (e) {
      setState(() => _camError = e.code == 'CameraAccessDenied'
          ? 'Camera permission is off. Turn it on in Settings > Apps > Riftbound Scanner.'
          : 'Camera error: ${e.description ?? e.code}');
    } catch (e) {
      setState(() => _camError = 'Camera error: $e');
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
    } else if (state == AppLifecycleState.resumed && _cam == null && _db != null) {
      _initCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_onStore);
    _cam?.dispose();
    _ocr.close();
    super.dispose();
  }

  /* ----- capture: only taking the photo blocks; reading happens in the background ----- */

  Future<void> _shutter() async {
    final cam = _cam;
    if (cam == null || !cam.value.isInitialized || _db == null) return;
    if (_capturing) {
      _queuedTaps++;
      return;
    }
    _capturing = true;
    try {
      do {
        if (_queuedTaps > 0) _queuedTaps--;
        final file = await cam.takePicture();
        HapticFeedback.lightImpact();
        final scan = Scan(_nextId++, file.path);
        setState(() {
          _scans.insert(0, scan);
          _trimOld();
        });
        _ocrQueue.add(scan);
        unawaited(_pumpOcr());
      } while (_queuedTaps > 0 && _cam == cam);
    } catch (_) {
      _queuedTaps = 0;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo failed, tap again')));
      }
    } finally {
      _capturing = false;
    }
  }

  void _trimOld() {
    while (_scans.length > 12) {
      final old = _scans.removeLast();
      if (!old.pending) {
        File(old.photoPath).delete().catchError((_) => File(old.photoPath));
      }
    }
  }

  Future<void> _pumpOcr() async {
    if (_ocrBusy) return;
    _ocrBusy = true;
    while (_ocrQueue.isNotEmpty) {
      final scan = _ocrQueue.removeAt(0);
      Identification res;
      try {
        final text = await _ocr.processImage(InputImage.fromFilePath(scan.photoPath));
        final lines = <String>[
          for (final b in text.blocks)
            for (final l in b.lines) l.text,
        ];
        res = _db!.identify(lines);
      } catch (_) {
        res = const Identification(null, 0, 'Couldn\'t read photo');
      }
      if (!mounted) break;
      setState(() {
        scan.result = res;
        final card = res.card;
        if (card != null && !scan.removed) {
          _store.add(card.key);
          scan.added = true;
        }
      });
    }
    _ocrBusy = false;
  }

  void _wrong(Scan s) {
    setState(() {
      if (s.removed) return;
      s.removed = true;
      final card = s.result?.card;
      if (s.added && card != null) _store.add(card.key, -1);
      s.added = false;
    });
  }

  Future<void> _toggleTorch() async {
    final cam = _cam;
    if (cam == null) return;
    _torch = !_torch;
    try {
      await cam.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
    } catch (_) {
      _torch = false;
    }
    setState(() {});
  }

  /* ----- UI ----- */

  @override
  Widget build(BuildContext context) {
    final pending = _scans.where((s) => s.pending).length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Text('${_store.total}',
                      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
                  const SizedBox(width: 6),
                  const Text('cards', style: TextStyle(fontSize: 16, color: Colors.white70)),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Torch',
                    onPressed: _toggleTorch,
                    icon: Icon(_torch ? Icons.flashlight_on : Icons.flashlight_off, color: Colors.white),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _db == null
                        ? null
                        : () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => ListPage(store: _store, db: _db!))),
                    icon: const Icon(Icons.list_alt),
                    label: const Text('List'),
                  ),
                ],
              ),
            ),
            Expanded(child: _cameraArea()),
            SizedBox(height: 196, child: _recentStrip()),
            SizedBox(
              height: 104,
              child: Center(
                child: GestureDetector(
                  onTap: _shutter,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 4),
                        ),
                      ),
                      Container(
                        width: 64,
                        height: 64,
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                      ),
                      if (pending > 0)
                        Text('$pending',
                            style: const TextStyle(color: Colors.black, fontSize: 20, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cameraArea() {
    final cam = _cam;
    Widget preview;
    if (_camError != null) {
      preview = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_camError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        ),
      );
    } else if (cam == null || !cam.value.isInitialized || _db == null) {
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _shutter,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            preview,
            IgnorePointer(
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: 0.72,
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
            const Positioned(
              left: 0,
              right: 0,
              bottom: 10,
              child: IgnorePointer(
                child: Text(
                  'One card in the frame, bottom code visible · tap anywhere',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 13, shadows: [Shadow(blurRadius: 6)]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recentStrip() {
    final recent = _scans.take(4).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        children: [
          for (var i = 0; i < 4; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: i < recent.length ? _tile(recent[i]) : _emptyTile(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyTile() => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white12),
        ),
      );

  Widget _tile(Scan s) {
    final res = s.result;
    final card = res?.card;
    final photo = Image.file(File(s.photoPath), fit: BoxFit.cover, cacheWidth: 240);
    Widget image;
    if (card != null && card.code.isNotEmpty) {
      image = Image.network(card.imageUrl,
          fit: BoxFit.cover, cacheWidth: 240, errorBuilder: (_, __, ___) => photo);
    } else {
      image = photo;
    }
    final name = s.pending ? 'Reading…' : (card?.name ?? 'Not recognised');
    final conf = res?.confidence ?? 0;
    return Opacity(
      opacity: s.removed ? 0.35 : 1,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF17212B),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  image,
                  if (s.pending) const Center(child: CircularProgressIndicator(strokeWidth: 3)),
                  if (!s.pending)
                    Positioned(
                      left: 4,
                      top: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: confColor(conf), borderRadius: BorderRadius.circular(8)),
                        child: Text('$conf%',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: conf >= 51 && conf < 90 ? Colors.black : Colors.white)),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(5, 4, 5, 0),
              child: Text(s.removed ? 'Removed' : name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, height: 1.15, fontWeight: FontWeight.w600)),
            ),
            if (card != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Text(card.key,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 10, color: Colors.white60, fontFamily: 'monospace')),
              ),
            SizedBox(
              height: 32,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: const Color(0xFFFF8A80),
                ),
                onPressed: s.removed ? null : () => _wrong(s),
                child: const Text('Wrong', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ---------------- list screen ---------------- */

class ListPage extends StatelessWidget {
  final Store store;
  final CardDb db;
  const ListPage({super.key, required this.store, required this.db});

  List<MapEntry<String, int>> _sorted() {
    int order(String k) {
      final c = db.byKey[k];
      if (c == null) return 99999;
      final i = setOrder.indexOf(c.set);
      return (i < 0 ? 99 : i) * 1000 + c.num;
    }

    return store.counts.entries.toList()
      ..sort((a, b) {
        final d = order(a.key) - order(b.key);
        return d != 0 ? d : a.key.compareTo(b.key);
      });
  }

  void _copy(BuildContext context, String text, String msg) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _copyCodes(BuildContext context) {
    final text = _sorted().map((e) => '${e.key} x${e.value}').join('\n');
    _copy(context, text, 'Codes copied');
  }

  void _copyPa(BuildContext context) {
    final code = encodeCollection(store.counts);
    final left = store.counts.entries.where((e) => !canEncode(e.key)).fold<int>(0, (a, e) => a + e.value);
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nothing to copy yet')));
      return;
    }
    _copy(context, code,
        left > 0 ? 'Piltover Archive code copied ($left promo cards left out)' : 'Piltover Archive code copied');
  }

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clear the whole list?'),
        content: const Text('This removes every scanned card.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok == true) store.clear();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final items = _sorted();
        return Scaffold(
          appBar: AppBar(
            title: Text('${store.total} cards · ${items.length} different'),
            actions: [
              IconButton(
                tooltip: 'Clear list',
                onPressed: items.isEmpty ? null : () => _clear(context),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          body: items.isEmpty
              ? const Center(child: Text('No cards yet — go scan some.'))
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 120),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final e = items[i];
                    final c = db.byKey[e.key];
                    return ListTile(
                      title: Text(c?.name ?? e.key),
                      subtitle: Text(
                          '${e.key}${c != null && c.variant.isNotEmpty ? ' · ${c.variant}' : ''}${c != null && c.price > 0 ? ' · \$${c.price.toStringAsFixed(2)}' : ''}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(onPressed: () => store.add(e.key, -1), icon: const Icon(Icons.remove)),
                          Text('${e.value}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                          IconButton(onPressed: () => store.add(e.key), icon: const Icon(Icons.add)),
                        ],
                      ),
                    );
                  },
                ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: items.isEmpty ? null : () => _copyCodes(context),
                      child: const Text('Copy codes'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: items.isEmpty ? null : () => _copyPa(context),
                      child: const Text('Copy Piltover code'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
