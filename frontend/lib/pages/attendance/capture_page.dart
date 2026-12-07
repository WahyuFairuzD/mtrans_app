import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

const _maxPhotoBytes = 1024 * 1024;

Uint8List _compressJpeg(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw StateError('Foto tidak dapat dibaca.');
  final oriented = img.bakeOrientation(decoded);
  for (final width in [1280, 1024, 860, 720, 600]) {
    final resized = oriented.width > width
        ? img.copyResize(oriented, width: width)
        : oriented;
    for (final quality in [85, 75, 65, 55, 45]) {
      final result = Uint8List.fromList(
        img.encodeJpg(resized, quality: quality),
      );
      if (result.lengthInBytes <= _maxPhotoBytes) return result;
    }
  }
  throw StateError('Ukuran foto masih melebihi 1 MB. Coba ambil ulang.');
}

class CapturePage extends StatefulWidget {
  /// Judul halaman. Izin sakit memakai "Foto Surat Dokter".
  final String title;

  /// true: pengguna boleh memilih gambar dari galeri perangkat, bukan hanya
  /// memotret. Dipakai izin sakit karena surat dokter biasanya sudah ada
  /// sebagai file/gambar.
  final bool allowGallery;

  const CapturePage({
    super.key,
    this.title = 'Foto Absensi',
    this.allowGallery = false,
  });

  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> {
  CameraController? _controller;
  Uint8List? _captured;
  bool _initializing = true;
  bool _processing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('Kamera tidak ditemukan.');
      final camera = cameras.firstWhere(
        (item) => item.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
        _error = null;
      });
    } on CameraException catch (error) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _error = switch (error.code) {
          'CameraAccessDenied' =>
            'Izin kamera ditolak. Izinkan akses kamera untuk absensi.',
          'CameraAccessDeniedWithoutPrompt' =>
            'Izin kamera diblokir. Aktifkan izin kamera di pengaturan.',
          _ => 'Kamera tidak dapat dibuka. ${error.description ?? ''}'.trim(),
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _error = 'Kamera tidak tersedia di perangkat ini.';
      });
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _processing) {
      return;
    }
    setState(() => _processing = true);
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      final compressed = await compute(_compressJpeg, bytes);
      if (!mounted) return;
      setState(() {
        _captured = compressed;
        _processing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal mengambil foto. Coba lagi.')),
      );
    }
  }

  /// Ambil gambar dari galeri perangkat. Gambar dikompres dengan aturan yang
  /// sama seperti hasil kamera supaya tetap di bawah batas 1 MB server.
  Future<void> _pickFromGallery() async {
    if (_processing) return;
    setState(() => _processing = true);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (picked == null) {
        if (mounted) setState(() => _processing = false);
        return;
      }
      final bytes = await picked.readAsBytes();
      final compressed = await compute(_compressJpeg, bytes);
      if (!mounted) return;
      setState(() {
        _captured = compressed;
        _processing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Gambar tidak dapat dipakai. Pilih gambar lain atau perkecil ukurannya.',
          ),
        ),
      );
    }
  }

  void _retake() => setState(() => _captured = null);

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final captured = _captured;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: _initializing
                    ? const CircularProgressIndicator(color: Colors.white)
                    : _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                      )
                    : captured != null
                    ? Image.memory(captured, fit: BoxFit.contain)
                    : _controller == null
                    ? const SizedBox.shrink()
                    : CameraPreview(_controller!),
              ),
            ),
            if (captured != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _processing ? null : _retake,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Ulangi'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _processing
                                ? null
                                : () => Navigator.pop(context, captured),
                            icon: const Icon(Icons.check),
                            label: const Text('Gunakan Foto'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFD9191F),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (widget.allowGallery)
                      TextButton.icon(
                        onPressed: _processing ? null : _pickFromGallery,
                        icon: const Icon(
                          Icons.photo_library_outlined,
                          size: 18,
                          color: Colors.white70,
                        ),
                        label: const Text(
                          'Pilih gambar lain dari galeri',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: FloatingActionButton(
                        onPressed: _initializing || _error != null || _processing
                            ? null
                            : _capture,
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFFD9191F),
                        child: _processing
                            ? const CircularProgressIndicator()
                            : const Icon(Icons.camera_alt, size: 30),
                      ),
                    ),
                    // Galeri tetap tersedia walau kamera tidak bisa dibuka,
                    // supaya surat dokter masih bisa diunggah.
                    if (widget.allowGallery) ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: _processing ? null : _pickFromGallery,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Pilih dari Galeri'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white),
                          padding: const EdgeInsets.symmetric(
                            vertical: 14,
                            horizontal: 20,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
