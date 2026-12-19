import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/scan_record.dart';
import '../services/app_localizations.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/disease_info_service.dart';
import '../services/image_storage_service.dart';
import '../services/language_service.dart';
import '../services/ml_service.dart';
import '../services/scan_sync_service.dart';
import '../utils/theme.dart';
import 'result_screen.dart';

enum CropCategory { all, fruit, vegetable, crop }

class PlantCropOption {
  const PlantCropOption({
    required this.prefix,
    required this.nameEn,
    required this.nameAr,
    required this.icon,
    required this.category,
  });

  final String prefix;
  final String nameEn;
  final String nameAr;
  final String icon;
  final CropCategory category;

  String localizedName(bool isAr) => isAr ? nameAr : nameEn;
}

const List<PlantCropOption> kSupportedCrops = [
  // Fruits
  PlantCropOption(
    prefix: 'Apple',
    nameEn: 'Apple',
    nameAr: 'تفاح',
    icon: '🍎',
    category: CropCategory.fruit,
  ),
  PlantCropOption(
    prefix: 'Banana',
    nameEn: 'Banana',
    nameAr: 'موز',
    icon: '🍌',
    category: CropCategory.fruit,
  ),
  PlantCropOption(
    prefix: 'Cherry_(including_sour)',
    nameEn: 'Cherry',
    nameAr: 'كريز',
    icon: '🍒',
    category: CropCategory.fruit,
  ),
  PlantCropOption(
    prefix: 'Grape',
    nameEn: 'Grape',
    nameAr: 'عنب',
    icon: '🍇',
    category: CropCategory.fruit,
  ),
  PlantCropOption(
    prefix: 'Jackfruit',
    nameEn: 'Jackfruit',
    nameAr: 'جاك فروت',
    icon: '🍈',
    category: CropCategory.fruit,
  ),
  PlantCropOption(
    prefix: 'Mango',
    nameEn: 'Mango',
    nameAr: 'مانجو',
    icon: '🥭',
    category: CropCategory.fruit,
  ),
  PlantCropOption(
    prefix: 'Peach',
    nameEn: 'Peach',
    nameAr: 'خوخ',
    icon: '🍑',
    category: CropCategory.fruit,
  ),
  PlantCropOption(
    prefix: 'Strawberry',
    nameEn: 'Strawberry',
    nameAr: 'فراولة',
    icon: '🍓',
    category: CropCategory.fruit,
  ),

  // Vegetables
  PlantCropOption(
    prefix: 'Tomato',
    nameEn: 'Tomato',
    nameAr: 'طماطم',
    icon: '🍅',
    category: CropCategory.vegetable,
  ),
  PlantCropOption(
    prefix: 'Potato',
    nameEn: 'Potato',
    nameAr: 'بطاطس',
    icon: '🥔',
    category: CropCategory.vegetable,
  ),
  PlantCropOption(
    prefix: 'Pepper,_bell',
    nameEn: 'Bell Pepper',
    nameAr: 'فلفل رومي',
    icon: '🫑',
    category: CropCategory.vegetable,
  ),
  PlantCropOption(
    prefix: 'Pumpkin',
    nameEn: 'Pumpkin',
    nameAr: 'قرع عسلي',
    icon: '🎃',
    category: CropCategory.vegetable,
  ),

  // Field Crops
  PlantCropOption(
    prefix: 'Corn_(maize)',
    nameEn: 'Corn',
    nameAr: 'ذرة',
    icon: '🌽',
    category: CropCategory.crop,
  ),
  PlantCropOption(
    prefix: 'Wheat',
    nameEn: 'Wheat',
    nameAr: 'قمح',
    icon: '🌾',
    category: CropCategory.crop,
  ),
  PlantCropOption(
    prefix: 'Rice',
    nameEn: 'Rice',
    nameAr: 'أرز',
    icon: '🌱',
    category: CropCategory.crop,
  ),
  PlantCropOption(
    prefix: 'Sugarcane',
    nameEn: 'Sugarcane',
    nameAr: 'قصب السكر',
    icon: '🎋',
    category: CropCategory.crop,
  ),
];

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

  CropCategory _selectedCategory = CropCategory.all;
  PlantCropOption? _selectedCrop;
  bool _pendingGalleryAfterCropSelect = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeCamera();
    if (widget.openGalleryOnStart) {
      _pendingGalleryAfterCropSelect = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          final isAr = context.read<LanguageService>().language.isArabic;
          _showError(
            isAr
                ? 'من فضلك اختر نوع الفاكهة أو الخضار أولاً ثم اختر الصورة'
                : 'Please select the fruit or vegetable type first',
          );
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

  void _onCropSelected(PlantCropOption crop) {
    setState(() {
      _selectedCrop = crop;
    });

    if (_pendingGalleryAfterCropSelect) {
      _pendingGalleryAfterCropSelect = false;
      _selectGalleryImage();
    }
  }

  bool _ensureCropSelected(bool isAr) {
    if (_selectedCrop != null) {
      return true;
    }
    _showError(
      isAr
          ? 'اختر نوع الفاكهة أو الخضار أولاً قبل التصوير'
          : 'Please select a fruit or vegetable type first',
    );
    return false;
  }

  Future<void> _captureImage() async {
    final isAr = context.read<LanguageService>().language.isArabic;
    if (!_ensureCropSelected(isAr)) {
      return;
    }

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
    final isAr = context.read<LanguageService>().language.isArabic;
    if (!_ensureCropSelected(isAr) || _isProcessing) {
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
    final selectedCrop = _selectedCrop;
    final auth = context.read<AuthService>();
    final capturedEpoch = auth.sessionEpoch;
    final capturedOwnerId = auth.isLoggedIn && !auth.isGuest
        ? auth.currentUser?.id
        : null;
    final syncService = _scanSyncFor(context, auth);

    setState(() {
      _isProcessing = true;
    });

    try {
      final predictions = await MLService().classifyImageBytes(
        imageBytes,
        selectedCropPrefix: selectedCrop?.prefix,
      );
      final topPrediction = predictions.isEmpty ? null : predictions.first;

      if (topPrediction != null) {
        final diseaseInfo = await DiseaseInfoService().findByPredictionLabel(
          topPrediction.label,
          language: language,
        );
        final timestamp = DateTime.now();
        final clientScanId = ScanRecord.generateClientScanId();
        final ownerIsCurrent =
            capturedOwnerId != null &&
            auth.isUserSessionCurrent(
              epoch: capturedEpoch,
              userId: capturedOwnerId,
            );
        final ownerUserId = ownerIsCurrent ? capturedOwnerId : null;
        final diagnosisResult = <String, dynamic>{
          'client_scan_id': clientScanId,
          if (diseaseInfo.id.isNotEmpty) 'disease_id': diseaseInfo.id,
          'top_predictions': [
            for (final prediction in predictions.take(3))
              {
                'disease': prediction.label,
                'confidence': prediction.confidence,
              },
          ],
          'local_created_at': timestamp.toIso8601String(),
        };

        await DatabaseService().insertScan(
          ScanRecord(
            imagePath: imagePath ?? '',
            imageBytesBase64: _historyImageBase64(imageBytes),
            diseaseName: topPrediction.label,
            diseaseId: diseaseInfo.id,
            confidence: topPrediction.confidence,
            timestamp: timestamp,
            cropName: selectedCrop != null
                ? selectedCrop.nameEn
                : _cropFromPredictionLabel(topPrediction.label),
            clientScanId: clientScanId,
            syncStatus: ownerUserId == null
                ? ScanSyncStatus.localOnly
                : ScanSyncStatus.pending,
            syncUserId: ownerUserId,
            diagnosisResult: diagnosisResult,
          ),
        );
        if (ownerUserId != null) {
          unawaited(
            syncService.syncCurrentUser().then<void>(
              (_) {},
              onError: (_) {
                // Best-effort upload; the local scan remains saved.
              },
            ),
          );
        }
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

  ScanSyncService _scanSyncFor(BuildContext context, AuthService auth) {
    try {
      return context.read<ScanSyncService>();
    } on ProviderNotFoundException {
      return ScanSyncService.forAuth(auth);
    }
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<PlantCropOption> get _filteredCrops {
    if (_selectedCategory == CropCategory.all) {
      return kSupportedCrops;
    }
    return kSupportedCrops
        .where((c) => c.category == _selectedCategory)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.watch<LanguageService>().language.isArabic;
    final hasSelection = _selectedCrop != null;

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
              _CropSelectorSection(
                isAr: isAr,
                selectedCategory: _selectedCategory,
                selectedCrop: _selectedCrop,
                crops: _filteredCrops,
                onCategoryChanged: (cat) {
                  setState(() {
                    _selectedCategory = cat;
                  });
                },
                onCropSelected: _onCropSelected,
              ),
              const SizedBox(height: 16),
              _CameraStage(
                controller: _cameraController,
                capturedImageBytes: _capturedImageBytes,
                isInitializing: _isInitializingCamera,
                error: _cameraError,
                isAr: isAr,
                selectedCrop: _selectedCrop,
              ),
              const SizedBox(height: 16),
              Text(
                !hasSelection
                    ? (isAr
                        ? 'اختر نوع الفاكهة أو الخضار أعلاه لتفعيل التصوير'
                        : 'Select a fruit or vegetable above to enable capture')
                    : (isAr
                        ? 'ثبّت الكاميرا على بُعد ١٥–٢٥ سم من سطح ورقة ${_selectedCrop!.nameAr}.'
                        : 'Keep the camera steady 15–25 cm from the ${_selectedCrop!.nameEn} leaf.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: hasSelection
                      ? AppColors.textSecondary
                      : Colors.orange.shade800,
                  height: 1.4,
                  fontWeight: hasSelection ? FontWeight.w500 : FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              if (_capturedImageBytes == null)
                FilledButton.icon(
                  onPressed: (_isCapturing || !hasSelection)
                      ? null
                      : _captureImage,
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
                onPressed: (_isProcessing || !hasSelection)
                    ? null
                    : _selectGalleryImage,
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

class _CropSelectorSection extends StatelessWidget {
  const _CropSelectorSection({
    required this.isAr,
    required this.selectedCategory,
    required this.selectedCrop,
    required this.crops,
    required this.onCategoryChanged,
    required this.onCropSelected,
  });

  final bool isAr;
  final CropCategory selectedCategory;
  final PlantCropOption? selectedCrop;
  final List<PlantCropOption> crops;
  final ValueChanged<CropCategory> onCategoryChanged;
  final ValueChanged<PlantCropOption> onCropSelected;

  String _categoryLabel(CropCategory category) {
    return switch (category) {
      CropCategory.all => isAr ? 'الكل' : 'All',
      CropCategory.fruit => isAr ? 'فواكه' : 'Fruits',
      CropCategory.vegetable => isAr ? 'خضروات' : 'Vegetables',
      CropCategory.crop => isAr ? 'محاصيل' : 'Crops',
    };
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: selectedCrop == null
              ? Colors.orange.withValues(alpha: 0.45)
              : primary.withValues(alpha: 0.25),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                selectedCrop == null
                    ? Icons.eco_outlined
                    : Icons.check_circle_rounded,
                size: 18,
                color: selectedCrop == null ? Colors.orange.shade700 : primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? '١. اختر نوع الفاكهة أو الخضار'
                      : '1. Select Fruit or Vegetable Type',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF161D19),
                  ),
                ),
              ),
              if (selectedCrop != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${selectedCrop!.icon} ${selectedCrop!.localizedName(isAr)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: CropCategory.values.map((category) {
                final isSelected = selectedCategory == category;
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(
                      _categoryLabel(category),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected ? Colors.white : Colors.black87,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: primary,
                    backgroundColor: const Color(0xFFF3F6F4),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onCategoryChanged(category),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: crops.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final crop = crops[index];
                final isSelected = selectedCrop?.prefix == crop.prefix;

                return GestureDetector(
                  onTap: () => onCropSelected(crop),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 78,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected ? primary : const Color(0xFFF6F8F7),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected
                            ? primary
                            : Colors.black.withValues(alpha: 0.08),
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          crop.icon,
                          style: const TextStyle(fontSize: 24),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          crop.localizedName(isAr),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isSelected
                                ? Colors.white
                                : const Color(0xFF161D19),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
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
    required this.selectedCrop,
  });

  final CameraController? controller;
  final Uint8List? capturedImageBytes;
  final bool isInitializing;
  final String? error;
  final bool isAr;
  final PlantCropOption? selectedCrop;

  @override
  Widget build(BuildContext context) {
    final cameraController = controller;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: AspectRatio(
        aspectRatio: 0.78,
        child: Container(
          color: const Color(0xFF161D19),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (capturedImageBytes != null)
                Image.memory(capturedImageBytes!, fit: BoxFit.cover)
              else if (cameraController != null &&
                  cameraController.value.isInitialized)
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
                  message: selectedCrop == null
                      ? (isAr
                          ? 'اختر نوع النبات أولاً للبدء'
                          : 'Select plant type first to start')
                      : (isAr
                          ? 'ضع ورقة ${selectedCrop!.nameAr} في المنتصف بإضاءة ساطعة'
                          : 'Center one ${selectedCrop!.nameEn} leaf in bright light'),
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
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