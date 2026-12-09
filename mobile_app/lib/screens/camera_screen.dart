import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/scan_record.dart';
import '../services/app_localizations.dart';
import '../services/database_service.dart';
import '../services/disease_info_service.dart';
import '../services/image_storage_service.dart';
import '../services/language_service.dart';
import '../services/ml_service.dart';
import '../utils/theme.dart';
import 'result_screen.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, this.openGalleryOnStart = false});

  final bool openGalleryOnStart;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  final ImagePicker _imagePicker = ImagePicker();

  CameraController? _cameraController;
  bool _isInitializingCamera = true;
  bool _isCapturing = false;
  bool _isProcessing = false;
  Uint8List? _capturedImageBytes;
  String? _capturedImagePath;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeCamera();
    if (widget.openGalleryOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _selectGalleryImage();
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      controller?.dispose();
      _cameraController = null;
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera();
    }
  }

  Future<void> _initializeCamera() async {
    setState(() {
      _isInitializingCamera = true;
      _cameraError = null;
    });

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('no_camera', 'No camera found on this device.');
      }

      final backCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        backCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await _cameraController?.dispose();
      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _cameraController = controller;
        _isInitializingCamera = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _cameraController = null;
        _isInitializingCamera = false;
        _cameraError = AppLocalizations.read(
          context,
        ).text('camera_unavailable', values: {'error': '$error'});
      });
    }
  }

  Future<void> _captureImage() async {
    final controller = _cameraController;
    if (_isCapturing ||
        controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    setState(() {
      _isCapturing = true;
    });

    try {
      final captured = await controller.takePicture();
      final imageBytes = await captured.readAsBytes();
      final savedPath = await ImageStorageService().saveScanImage(imageBytes);

      if (!mounted) {
        return;
      }

      setState(() {
        _capturedImageBytes = imageBytes;
        _capturedImagePath = savedPath;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showError(
        AppLocalizations.read(
          context,
        ).text('capture_failed', values: {'error': '$error'}),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isCapturing = false;
        });
      }
    }
  }

  Future<void> _selectGalleryImage() async {
    if (_isProcessing) {
      return;
    }

    try {
      final pickedImage = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1920,
        maxHeight: 1920,
      );

      if (pickedImage == null) {
        return;
      }

      final imageBytes = await pickedImage.readAsBytes();
      final savedPath = await ImageStorageService().saveScanImage(imageBytes);
      await _analyzeImage(imageBytes: imageBytes, imagePath: savedPath);
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showError(
        AppLocalizations.read(
          context,
        ).text('analysis_failed', values: {'error': '$error'}),
      );
    }
  }

  Future<void> _analyzeCapturedImage() async {
    final imageBytes = _capturedImageBytes;
    if (imageBytes == null) {
      return;
    }

    await _analyzeImage(imageBytes: imageBytes, imagePath: _capturedImagePath);
  }

  Future<void> _analyzeImage({
    required Uint8List imageBytes,
    required String? imagePath,
  }) async {
    if (_isProcessing) {
      return;
    }
    final language = context.read<LanguageService>().language;

    setState(() {
      _isProcessing = true;
    });

    try {
      final predictions = await MLService().classifyImageBytes(imageBytes);
      final topPrediction = predictions.isEmpty ? null : predictions.first;

      if (topPrediction != null) {
        final diseaseInfo = await DiseaseInfoService().findByPredictionLabel(
          topPrediction.label,
          language: language,
        );

        await DatabaseService().insertScan(
          ScanRecord(
            imagePath: imagePath ?? '',
            imageBytesBase64: _historyImageBase64(imageBytes),
            diseaseName: topPrediction.label,
            diseaseId: diseaseInfo.id,
            confidence: topPrediction.confidence,
            timestamp: DateTime.now(),
            cropName: _cropFromPredictionLabel(topPrediction.label),
          ),
        );
      }

      if (!mounted) {
        return;
      }

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ResultScreen(
            imageBytes: imageBytes,
            imagePath: imagePath,
            predictions: predictions,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showError(
        AppLocalizations.read(
          context,
        ).text('analysis_failed', values: {'error': '$error'}),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  void _retakeImage() {
    setState(() {
      _capturedImageBytes = null;
      _capturedImagePath = null;
    });
  }

  String _historyImageBase64(Uint8List imageBytes) {
    final decodedImage = img.decodeImage(imageBytes);
    if (decodedImage == null) {
      return base64Encode(imageBytes);
    }

    final orientedImage = img.bakeOrientation(decodedImage);
    final longestSide = math.max(orientedImage.width, orientedImage.height);
    final historyImage = longestSide > 360
        ? img.copyResize(
            orientedImage,
            width: orientedImage.width >= orientedImage.height ? 360 : null,
            height: orientedImage.height > orientedImage.width ? 360 : null,
            interpolation: img.Interpolation.linear,
          )
        : orientedImage;

    return base64Encode(img.encodeJpg(historyImage, quality: 70));
  }

  String _cropFromPredictionLabel(String label) {
    return label.split('___').first.replaceAll('_', ' ').trim();
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.watch<LanguageService>().language.isArabic;

    return Scaffold(
      backgroundColor: AppColors.backgroundCream,
      appBar: AppBar(
        title: Text(
          isAr ? 'فحص ورقة النبات' : 'Scan Plant Leaf',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CameraStage(
                controller: _cameraController,
                capturedImageBytes: _capturedImageBytes,
                isInitializing: _isInitializingCamera,
                error: _cameraError,
                isAr: isAr,
              ),
              const SizedBox(height: 16),
              Text(
                isAr
                    ? 'ثبّت الكاميرا على بُعد ١٥–٢٥ سم من سطح الورقة.'
                    : 'Keep the camera steady 15–25 cm from the leaf surface.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 20),
              if (_capturedImageBytes == null)
                FilledButton.icon(
                  onPressed: _isCapturing ? null : _captureImage,
                  icon: _isCapturing
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.camera_alt_outlined, size: 22),
                  label: Text(
                    _isCapturing
                        ? (isAr ? 'جاري الالتقاط...' : 'Capturing...')
                        : (isAr ? 'التقاط صورة' : 'Capture Photo'),
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing ? null : _retakeImage,
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                        label: Text(isAr ? 'إعادة الالتقاط' : 'Retake'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _isProcessing ? null : _analyzeCapturedImage,
                        icon: _isProcessing
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.analytics_outlined, size: 20),
                        label: Text(
                          _isProcessing
                              ? (isAr ? 'جاري الفحص...' : 'Analyzing...')
                              : (isAr ? 'تحليل الورقة' : 'Analyze Leaf'),
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isProcessing ? null : _selectGalleryImage,
                icon: const Icon(Icons.photo_library_outlined, size: 20),
                label: Text(isAr ? 'اختيار من المعرض' : 'Choose from Gallery'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CameraStage extends StatelessWidget {
  const _CameraStage({
    required this.controller,
    required this.capturedImageBytes,
    required this.isInitializing,
    required this.error,
    required this.isAr,
  });

  final CameraController? controller;
  final Uint8List? capturedImageBytes;
  final bool isInitializing;
  final String? error;
  final bool isAr;

@override
  Widget build(BuildContext context) {
    final cameraController = controller;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: AspectRatio(
        aspectRatio: 0.72,
        child: Container(
          color: const Color(0xFF161D19),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (capturedImageBytes != null)
                Image.memory(capturedImageBytes!, fit: BoxFit.cover)
              else if (cameraController != null && cameraController.value.isInitialized)
                CameraPreview(cameraController)
              else if (isInitializing)
                const Center(
                  child: CircularProgressIndicator(color: Color(0xFFA3D5C3)),
                )
              else if (error != null)
                _CameraMessage(message: error!)
              else
                const SizedBox.shrink(),

              if (capturedImageBytes == null && error == null)
                _LeafGuideOverlay(
                  message: isAr
                      ? 'ضع ورقة واحدة في المنتصف بإضاءة ساطعة'
                      : 'Center one leaf in bright, even light',
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LeafGuideOverlay extends StatelessWidget {
  const _LeafGuideOverlay({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _DashedRRectPainter(
                  color: const Color(0xFFA3D5C3),
                  strokeWidth: 2.2,
                  radius: 22,
                  dashLength: 7,
                  gapLength: 6,
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(0, 12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFF161D19),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                    width: 1,
                  ),
                ),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.strokeWidth,
    required this.radius,
    required this.dashLength,
    required this.gapLength,
  });

  final Color color;
  final double strokeWidth;
  final double radius;
  final double dashLength;
  final double gapLength;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashLength + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.radius != radius;
  }
}

class _CameraMessage extends StatelessWidget {
  const _CameraMessage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
      ),
    );
  }
}