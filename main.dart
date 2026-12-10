import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:easy_video_editor/easy_video_editor.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

const Color ink = Color(0xFF151319);
const Color panel = Color(0xFF211E27);
const Color panelSoft = Color(0xFF2A2631);
const Color cream = Color(0xFFF4EFE8);
const Color muted = Color(0xFFA7A0AE);
const Color lilac = Color(0xFFC5A7F4);
const Color peach = Color(0xFFFFB69E);

String? previousExportCrash;

Future<File> _exportLogFile() async {
  final Directory documents = await getApplicationDocumentsDirectory();
  return File('${documents.path}/vlgit_export_log.txt');
}

Future<void> _logExportStage(String stage) async {
  try {
    final File file = await _exportLogFile();
    await file.writeAsString(stage, flush: true);
  } catch (_) {}
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  final ClipStore store = ClipStore();
  await store.init();
  try {
    final File log = await _exportLogFile();
    if (await log.exists()) {
      final String last = (await log.readAsString()).trim();
      if (last.isNotEmpty && last != 'DONE' && !last.startsWith('FAILED')) {
        previousExportCrash = last;
      }
      await log.delete();
    }
  } catch (_) {}
  runApp(VlgitApp(store: store));
}

class ClipItem {
  const ClipItem({
    required this.path,
    required this.createdAt,
    required this.seconds,
    required this.source,
  });

  final String path;
  final DateTime createdAt;
  final int seconds;
  final String source;

  Map<String, Object?> toJson() => <String, Object?>{
        'path': path,
        'createdAt': createdAt.toIso8601String(),
        'seconds': seconds,
        'source': source,
      };

  factory ClipItem.fromJson(Map<String, dynamic> json) => ClipItem(
        path: json['path'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        seconds: (json['seconds'] as num?)?.toInt() ?? 1,
        source: json['source'] as String? ?? 'camera',
      );
}

class ClipStore {
  late Directory _clipsDirectory;
  late File _indexFile;
  List<ClipItem> _clips = <ClipItem>[];

  List<ClipItem> get clips => List<ClipItem>.unmodifiable(_clips);

  Future<void> init() async {
    final Directory documents = await getApplicationDocumentsDirectory();
    _clipsDirectory = Directory('${documents.path}/vlgit_clips');
    await _clipsDirectory.create(recursive: true);
    _indexFile = File('${documents.path}/vlgit_clips.json');
    if (await _indexFile.exists()) {
      try {
        final Object? decoded = jsonDecode(await _indexFile.readAsString());
        if (decoded is List<dynamic>) {
          _clips = decoded
              .whereType<Map<String, dynamic>>()
              .map(ClipItem.fromJson)
              .where((ClipItem clip) => File(clip.path).existsSync())
              .toList();
          await _saveIndex();
        }
      } catch (_) {
        _clips = <ClipItem>[];
      }
    }
    _sortClips();
  }

  Future<ClipItem> add(XFile sourceFile, int seconds, String source) async {
    final String extension = _extensionOf(sourceFile.path);
    final String fileName =
        'clip_${DateTime.now().microsecondsSinceEpoch}.$extension';
    final String destination = '${_clipsDirectory.path}/$fileName';
    await File(sourceFile.path).copy(destination);
    final ClipItem clip = ClipItem(
      path: destination,
      createdAt: DateTime.now(),
      seconds: seconds < 1 ? 1 : seconds,
      source: source,
    );
    _clips.add(clip);
    _sortClips();
    await _saveIndex();
    return clip;
  }

  Future<void> delete(ClipItem clip) async {
    final File file = File(clip.path);
    if (await file.exists()) await file.delete();
    _clips.removeWhere((ClipItem item) => item.path == clip.path);
    await _saveIndex();
  }

  Future<void> _saveIndex() async {
    await _indexFile.writeAsString(
      jsonEncode(_clips.map((ClipItem clip) => clip.toJson()).toList()),
      flush: true,
    );
  }

  void _sortClips() {
    _clips.sort((ClipItem a, ClipItem b) =>
        b.createdAt.compareTo(a.createdAt));
  }

  String _extensionOf(String path) {
    final String name = path.split(Platform.pathSeparator).last;
    final int dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return 'mp4';
    final String extension = name.substring(dot + 1).toLowerCase();
    return extension.length <= 5 ? extension : 'mp4';
  }
}

class VlgitApp extends StatelessWidget {
  const VlgitApp({super.key, required this.store});
  final ClipStore store;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'vlgit',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: ink,
        colorScheme: const ColorScheme.dark(
          primary: lilac,
          secondary: peach,
          surface: panel,
          onSurface: cream,
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: MainShell(store: store),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.store});
  final ClipStore store;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tab = 0;

  Future<void> _openCamera() async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => CameraPage(
        store: widget.store,
        onSaved: () {
          if (mounted) setState(() {});
        },
      ),
    ));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(
          index: _tab,
          children: <Widget>[
            HomePage(
              store: widget.store,
              onCapture: _openCamera,
              onChanged: () => setState(() {}),
            ),
            MemoriesPage(
              store: widget.store,
              onChanged: () => setState(() {}),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: ink,
          border: Border(top: BorderSide(color: Color(0xFF302B36))),
        ),
        padding: const EdgeInsets.fromLTRB(18, 9, 18, 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: <Widget>[
            _NavItem(
              icon: Icons.home_rounded,
              label: 'Today',
              selected: _tab == 0,
              onTap: () => setState(() => _tab = 0),
            ),
            GestureDetector(
              onTap: _openCamera,
              child: Container(
                width: 54,
                height: 44,
                decoration: BoxDecoration(
                  color: lilac,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(Icons.add_rounded, color: ink, size: 30),
              ),
            ),
            _NavItem(
              icon: Icons.calendar_month_rounded,
              label: 'Memories',
              selected: _tab == 1,
              onTap: () => setState(() => _tab = 1),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color color = selected ? cream : muted;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 88,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                )),
          ],
        ),
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    required this.store,
    required this.onCapture,
    required this.onChanged,
  });
  final ClipStore store;
  final VoidCallback onCapture;
  final VoidCallback onChanged;

  Future<void> _createDailyVideo(
      BuildContext context, List<ClipItem> today) async {
    if (today.isEmpty) return;

    final List<ClipItem> ordered = today.reversed.toList();
    final DateTime day = DateTime.now();
    final String dateKey =
        '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

    final Directory documents = await getApplicationDocumentsDirectory();
    final Directory exports = Directory('${documents.path}/vlgit_exports');
    await exports.create(recursive: true);
    final String outputPath = '${exports.path}/vlgit_$dateKey.mp4';

    double progress = 0;
    StateSetter? updateDialog;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext dialogContext, StateSetter setDialogState) {
          updateDialog = setDialogState;
          return AlertDialog(
            backgroundColor: panel,
            title: const Text('Making your daily video',
                style: TextStyle(color: cream, fontSize: 17)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text('Putting today’s moments together…',
                    style: TextStyle(color: muted, fontSize: 12)),
                const SizedBox(height: 18),
                LinearProgressIndicator(value: progress, color: lilac),
                const SizedBox(height: 8),
                Text('${(progress * 100).round()}%',
                    style: const TextStyle(color: muted, fontSize: 11)),
              ],
            ),
          );
        },
      ),
    );

    try {
      final File outputFile = File(outputPath);
      if (await outputFile.exists()) {
        await outputFile.delete();
      }

      String finalPath;
      if (ordered.length == 1) {
        await _logExportStage('Copying your single clip');
        await File(ordered.first.path).copy(outputPath);
        finalPath = outputPath;
      } else {
        await _logExportStage('Merging ${ordered.length} clips');
        final VideoEditorBuilder editor =
            VideoEditorBuilder(videoPath: ordered.first.path);
        editor.merge(
          otherVideoPaths:
              ordered.skip(1).map((ClipItem clip) => clip.path).toList(),
        );
        final String? exportedPath = await editor.export(
          outputPath: outputPath,
          onProgress: (double value) {
            progress = value.clamp(0.0, 1.0);
            updateDialog?.call(() {});
          },
        );
        finalPath = exportedPath ?? outputPath;
      }

      if (!await File(finalPath).exists()) {
        throw Exception('The video export did not create a file.');
      }

      await _logExportStage('Saving to Gallery');
      await SaverGallery.saveFile(
        filePath: finalPath,
        skipIfExists: false,
        fileName: 'vlgit_$dateKey.mp4',
        albumPath: 'vlgit',
      );
      await _logExportStage('DONE');

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Your daily video was saved to the Gallery.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (error) {
      await _logExportStage('FAILED: $error');
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not create the daily video: $error'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final DateTime now = DateTime.now();
    final List<ClipItem> today = store.clips
        .where((ClipItem clip) => _sameDay(clip.createdAt, now))
        .toList();
    final String dateLabel =
        '${_weekday(now.weekday)}, ${now.day} ${_month(now.month)}';

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 28),
      children: <Widget>[
        Row(
          children: <Widget>[
            const Text('vlgit',
                style: TextStyle(
                  color: cream,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.2,
                )),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: panel,
                borderRadius: BorderRadius.circular(30),
              ),
              child: const Row(
                children: <Widget>[
                  Icon(Icons.lock_outline_rounded, size: 13, color: lilac),
                  SizedBox(width: 6),
                  Text('ON THIS DEVICE',
                      style: TextStyle(
                          color: muted,
                          fontSize: 9,
                          letterSpacing: 1.0,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 30),
        Text(dateLabel.toUpperCase(),
            style: const TextStyle(
                color: muted,
                fontSize: 11,
                letterSpacing: 1.8,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 9),
        const Text('Little moments.\nA life in clips.',
            style: TextStyle(
                color: cream,
                fontSize: 34,
                height: 1.08,
                fontWeight: FontWeight.w700,
                letterSpacing: -1.4)),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Color(0xFF332B40), Color(0xFF24202B)],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFF4A4058)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text('TODAY, IN FRAGMENTS',
                        style: TextStyle(
                            color: lilac,
                            fontSize: 10,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.w800)),
                  ),
                  Icon(Icons.auto_awesome_rounded,
                      color: peach.withValues(alpha: 0.9), size: 20),
                ],
              ),
              const SizedBox(height: 18),
              Text('${today.length}',
                  style: const TextStyle(
                      color: cream,
                      fontSize: 54,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -2)),
              const SizedBox(height: 5),
              Text(today.length == 1 ? 'moment saved' : 'moments saved',
                  style: const TextStyle(color: muted, fontSize: 13)),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onCapture,
                  style: FilledButton.styleFrom(
                    backgroundColor: lilac,
                    foregroundColor: ink,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.fiber_manual_record_rounded, size: 17),
                  label: const Text('Capture a moment',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Row(
          children: <Widget>[
            const Expanded(
              child: Text('RECENT MOMENTS',
                  style: TextStyle(
                      color: cream,
                      fontSize: 11,
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.w800)),
            ),
            Text('${store.clips.length} total',
                style: const TextStyle(color: muted, fontSize: 11)),
          ],
        ),
        const SizedBox(height: 13),
        if (store.clips.isEmpty)
          const _EmptyCard(
            icon: Icons.movie_creation_outlined,
            title: 'Your story starts here',
            subtitle: 'Record a tiny clip or add one from your gallery.',
          )
        else
          ...store.clips.take(4).map(
                (ClipItem clip) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ClipTile(clip: clip, store: store, onChanged: onChanged),
                ),
              ),
        const SizedBox(height: 12),
        if (previousExportCrash != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('Last export stopped at: $previousExportCrash',
                style: const TextStyle(color: peach, fontSize: 11)),
          ),
        Material(
          color: panel,
          borderRadius: BorderRadius.circular(19),
          child: InkWell(
            borderRadius: BorderRadius.circular(19),
            onTap: today.isEmpty
                ? null
                : () => _createDailyVideo(context, today),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.movie_filter_outlined,
                      color: peach, size: 23),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('Create today’s mini-vlog',
                            style: TextStyle(
                                color: cream, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text(
                          today.isEmpty
                              ? 'Save a moment first to make your daily video.'
                              : 'Combine ${today.length} clips and save to Gallery.',
                          style: const TextStyle(color: muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    today.isEmpty
                        ? Icons.lock_clock_rounded
                        : Icons.download_rounded,
                    color: today.isEmpty ? muted : lilac,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class MemoriesPage extends StatelessWidget {
  const MemoriesPage({
    super.key,
    required this.store,
    required this.onChanged,
  });
  final ClipStore store;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final Map<String, List<ClipItem>> grouped = <String, List<ClipItem>>{};
    for (final ClipItem clip in store.clips) {
      final String key =
          '${clip.createdAt.year}-${clip.createdAt.month}-${clip.createdAt.day}';
      grouped.putIfAbsent(key, () => <ClipItem>[]).add(clip);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
      children: <Widget>[
        const Text('Your memories',
            style: TextStyle(
                color: cream,
                fontSize: 30,
                fontWeight: FontWeight.w700,
                letterSpacing: -1)),
        const SizedBox(height: 7),
        const Text('A little timeline of the days you kept.',
            style: TextStyle(color: muted, fontSize: 13)),
        const SizedBox(height: 25),
        if (grouped.isEmpty)
          const _EmptyCard(
            icon: Icons.calendar_month_rounded,
            title: 'No memories yet',
            subtitle: 'Your saved moments will appear here, grouped by day.',
          )
        else
          ...grouped.entries.map((MapEntry<String, List<ClipItem>> entry) {
            final DateTime day = entry.value.first.createdAt;
            return Padding(
              padding: const EdgeInsets.only(bottom: 23),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        '${_weekday(day.weekday)}, ${day.day} ${_month(day.month)}',
                        style: const TextStyle(
                            color: cream,
                            fontSize: 14,
                            fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      Text('${entry.value.length} clips',
                          style: const TextStyle(color: muted, fontSize: 11)),
                    ],
                  ),
                  const SizedBox(height: 11),
                  ...entry.value.map((ClipItem clip) => Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: ClipTile(
                          clip: clip,
                          store: store,
                          onChanged: onChanged,
                        ),
                      )),
                ],
              ),
            );
          }),
      ],
    );
  }
}

class ClipTile extends StatelessWidget {
  const ClipTile({
    super.key,
    required this.clip,
    required this.store,
    required this.onChanged,
  });
  final ClipItem clip;
  final ClipStore store;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: panel,
      borderRadius: BorderRadius.circular(17),
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (_) => VideoPage(clip: clip),
        )),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: <Widget>[
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: panelSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.play_circle_fill_rounded,
                    color: lilac, size: 30),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${_time(clip.createdAt)}  ·  ${clip.seconds}s moment',
                      style: const TextStyle(
                          color: cream,
                          fontSize: 12,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      clip.source == 'gallery' ? 'Added from gallery' : 'Camera clip',
                      style: const TextStyle(color: muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz_rounded, color: muted),
                color: panelSoft,
                onSelected: (String value) async {
                  if (value == 'delete') {
                    await store.delete(clip);
                    onChanged();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Moment deleted')),
                      );
                    }
                  }
                },
                itemBuilder: (_) => const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'delete',
                    child: Text('Delete moment'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class VideoPage extends StatefulWidget {
  const VideoPage({super.key, required this.clip});
  final ClipItem clip;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> {
  VideoPlayerController? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadVideo();
  }

  Future<void> _loadVideo() async {
    try {
      final VideoPlayerController controller =
          VideoPlayerController.file(File(widget.clip.path));
      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      if (mounted) setState(() {});
      await controller.play();
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not open this video.');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final VideoPlayerController? controller = _controller;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ink,
        title: const Text('Your moment',
            style: TextStyle(color: cream, fontSize: 16)),
      ),
      body: Center(
        child: _error != null
            ? Text(_error!, style: const TextStyle(color: muted))
            : controller == null || !controller.value.isInitialized
                ? const CircularProgressIndicator(color: lilac)
                : GestureDetector(
                    onTap: () {
                      if (controller.value.isPlaying) {
                        controller.pause();
                      } else {
                        controller.play();
                      }
                      setState(() {});
                    },
                    child: AspectRatio(
                      aspectRatio: controller.value.aspectRatio,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          VideoPlayer(controller),
                          if (!controller.value.isPlaying)
                            const Icon(Icons.play_circle_fill_rounded,
                                color: Colors.white, size: 58),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }
}

class CameraPage extends StatefulWidget {
  const CameraPage({
    super.key,
    required this.store,
    required this.onSaved,
  });
  final ClipStore store;
  final VoidCallback onSaved;

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> {
  CameraController? _controller;
  List<CameraDescription> _cameras = <CameraDescription>[];
  int _cameraIndex = 0;
  int _duration = 2;
  int _secondsLeft = 2;
  bool _recording = false;
  bool _finishing = false;
  bool _flashOn = false;
  bool _loading = true;
  String? _cameraError;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) throw CameraException('NoCamera', 'No camera found');
      final int backIndex = _cameras.indexWhere(
          (CameraDescription camera) => camera.lensDirection == CameraLensDirection.back);
      _cameraIndex = backIndex >= 0 ? backIndex : 0;
      await _createController();
    } catch (error) {
      if (mounted) {
        setState(() {
          _cameraError = _friendlyCameraError(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _createController() async {
    final CameraController? old = _controller;
    _controller = null;
    await old?.dispose();
    final CameraController controller = CameraController(
      _cameras[_cameraIndex],
      ResolutionPreset.veryHigh,
      enableAudio: true,
    );
    _controller = controller;
    await controller.initialize();
    await controller.setFlashMode(FlashMode.off);
    if (mounted) {
      setState(() {
        _loading = false;
        _cameraError = null;
      });
    }
  }

  Future<void> _switchCamera() async {
    if (_recording || _cameras.length < 2) return;
    setState(() => _loading = true);
    final CameraLensDirection current = _cameras[_cameraIndex].lensDirection;
    final CameraLensDirection wanted = current == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    final int next = _cameras.indexWhere(
        (CameraDescription camera) => camera.lensDirection == wanted);
    _cameraIndex = next >= 0 ? next : (_cameraIndex + 1) % _cameras.length;
    try {
      await _createController();
      _flashOn = false;
    } catch (error) {
      if (mounted) {
        setState(() {
          _cameraError = _friendlyCameraError(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _toggleFlash() async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized || _recording) return;
    try {
      final bool next = !_flashOn;
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashOn = next);
    } catch (_) {
      _showMessage('Flash is not available on this camera.');
    }
  }

  Future<void> _startRecording() async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized || _recording) return;
    try {
      await controller.startVideoRecording();
      if (!mounted) return;
      setState(() {
        _recording = true;
        _secondsLeft = _duration;
      });
      _countdown?.cancel();
      _countdown = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (_secondsLeft <= 1) {
          timer.cancel();
          setState(() => _secondsLeft = 0);
          _finishRecording();
        } else {
          setState(() => _secondsLeft -= 1);
        }
      });
    } catch (error) {
      _showMessage('Could not start recording: ${_friendlyCameraError(error)}');
    }
  }

  Future<void> _finishRecording() async {
    if (_finishing) return;
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isRecordingVideo) return;
    _finishing = true;
    _countdown?.cancel();
    final int actualSeconds =
        (_duration - _secondsLeft).clamp(1, _duration).toInt();
    try {
      final XFile file = await controller.stopVideoRecording();
      await widget.store.add(file, actualSeconds, 'camera');
      widget.onSaved();
      _showMessage('Moment saved to today.');
    } catch (error) {
      _showMessage('The clip could not be saved. Please try again.');
    } finally {
      _finishing = false;
      if (mounted) {
        setState(() {
          _recording = false;
          _secondsLeft = _duration;
        });
      }
    }
  }

  Future<void> _pickFromGallery() async {
    if (_recording) return;
    try {
      final XFile? picked = await ImagePicker().pickVideo(
        source: ImageSource.gallery,
      );
      if (picked == null) return;
      int seconds = 1;
      final VideoPlayerController preview =
          VideoPlayerController.file(File(picked.path));
      try {
        await preview.initialize();
        seconds = preview.value.duration.inSeconds.clamp(1, 999999).toInt();
      } catch (_) {
        // Keep a one-second fallback if the file's duration cannot be read.
      } finally {
        await preview.dispose();
      }
      await widget.store.add(picked, seconds, 'gallery');
      widget.onSaved();
      _showMessage('Video added to your memories.');
    } catch (_) {
      _showMessage('Could not import that video.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  String _friendlyCameraError(Object error) {
    if (error is CameraException) {
      if (error.code.toLowerCase().contains('permission')) {
        return 'Camera or microphone permission was not granted. Enable it in Android app settings.';
      }
      return error.description ?? 'Camera could not be started.';
    }
    return 'Camera could not be started. Check the app permissions.';
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final CameraController? controller = _controller;
    final bool ready = controller != null && controller.value.isInitialized;
    return Scaffold(
      backgroundColor: ink,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 9, 18, 12),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: cream),
                  ),
                  const Expanded(
                    child: Text('a moment, please',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: cream,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                  ),
                  IconButton(
                    onPressed: _toggleFlash,
                    icon: Icon(
                      _flashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                      color: _flashOn ? peach : cream,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 18),
                  constraints: const BoxConstraints(maxWidth: 420),
                  width: double.infinity,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: ColoredBox(
                      color: panel,
                      child: ready
                          ? Center(
                              // CameraPreview maintains the sensor's native aspect
                              // ratio. We deliberately avoid BoxFit.cover/zoom scaling.
                              child: CameraPreview(controller),
                            )
                          : Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    if (_loading)
                                      const CircularProgressIndicator(color: lilac)
                                    else
                                      const Icon(Icons.camera_alt_outlined,
                                          color: peach, size: 38),
                                    const SizedBox(height: 14),
                                    Text(
                                      _cameraError ?? 'Starting camera…',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          color: muted, fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                _DurationChip(
                    seconds: 2,
                    selected: _duration == 2,
                    onTap: () => setState(() => _duration = 2)),
                const SizedBox(width: 8),
                _DurationChip(
                    seconds: 4,
                    selected: _duration == 4,
                    onTap: () => setState(() => _duration = 4)),
                const SizedBox(width: 8),
                _DurationChip(
                    seconds: 6,
                    selected: _duration == 6,
                    onTap: () => setState(() => _duration = 6)),
                const SizedBox(width: 8),
                _DurationChip(
                    seconds: 10,
                    selected: _duration == 10,
                    onTap: () => setState(() => _duration = 10)),
              ],
            ),
            const SizedBox(height: 19),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: <Widget>[
                IconButton(
                  onPressed: _recording ? null : _pickFromGallery,
                  icon: const Icon(Icons.add_rounded, color: cream, size: 29),
                  tooltip: 'Add from gallery',
                ),
                GestureDetector(
                  onTap: !ready
                      ? null
                      : _recording
                          ? _finishRecording
                          : _startRecording,
                  child: SizedBox(
                    width: 88,
                    height: 88,
                    child: CustomPaint(
                      painter: FlowerPainter(recording: _recording),
                      child: Center(
                        child: _recording
                            ? Text('$_secondsLeft',
                                style: const TextStyle(
                                    color: ink,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800))
                            : const Icon(Icons.circle,
                                color: ink, size: 18),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _recording ? null : _switchCamera,
                  icon: const Icon(Icons.flip_camera_android_rounded,
                      color: cream, size: 27),
                  tooltip: 'Switch camera',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _recording ? 'TAP THE FLOWER TO STOP' : 'TAP THE FLOWER TO RECORD',
              style: const TextStyle(
                  color: muted,
                  fontSize: 9,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 19),
          ],
        ),
      ),
    );
  }
}

class FlowerPainter extends CustomPainter {
  FlowerPainter({required this.recording});
  final bool recording;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint petalPaint = Paint()
      ..color = recording ? peach : lilac
      ..style = PaintingStyle.fill;
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double petalRadius = size.width * 0.205;
    final double orbit = size.width * 0.235;
    for (int i = 0; i < 8; i++) {
      final double angle = (i * 45 - 90) * 3.141592653589793 / 180;
      final Offset petalCenter = Offset(
        center.dx + orbit * math.cos(angle),
        center.dy + orbit * math.sin(angle),
      );
      canvas.drawCircle(petalCenter, petalRadius, petalPaint);
    }
    canvas.drawCircle(center, size.width * 0.19, petalPaint);
  }

  @override
  bool shouldRepaint(covariant FlowerPainter oldDelegate) =>
      oldDelegate.recording != recording;
}

class _DurationChip extends StatelessWidget {
  const _DurationChip({
    required this.seconds,
    required this.selected,
    required this.onTap,
  });
  final int seconds;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? lilac : panel,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Text(
          '${seconds}s',
          style: TextStyle(
            color: selected ? ink : cream,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 25),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(21),
      ),
      child: Column(
        children: <Widget>[
          Icon(icon, color: lilac, size: 30),
          const SizedBox(height: 12),
          Text(title,
              style: const TextStyle(
                  color: cream, fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Text(subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, fontSize: 11, height: 1.4)),
        ],
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _weekday(int day) =>
    const <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][day - 1];

String _month(int month) => const <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ][month - 1];

String _time(DateTime date) {
  final int hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final String minute = date.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${date.hour >= 12 ? 'PM' : 'AM'}';
}
