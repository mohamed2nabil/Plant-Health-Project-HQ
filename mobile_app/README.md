# multi_crop_disease_detector

Flutter mobile application for detecting plant diseases using a MobileNetV2-based TensorFlow Lite model (**38 classes / 14 crops**) with on-device inference.

##  Features

### Core Functionality
- **Real-time Disease Detection**: Use camera to capture leaf images and get instant diagnosis
- **Multi-Crop Support**: Detects 38 classes across 14 crops (Tomato, Potato, Corn, Apple, Grape, Cherry, Peach, Strawberry, Blueberry, Raspberry, Orange, Soybean, Squash, Bell Pepper)
- **Offline Inference**: All processing happens on-device using TensorFlow Lite
- **High Accuracy**: 94.8% on a 500-image PlantVillage test sample (54.1% on PlantDoc)
- **Fast Performance**: Fully on-device float32 inference, no network round trip

### User Features
- **Scan History**: SQLite database stores all previous scans with timestamps
- **Cloud Sync**: Registered users can sync scan history with the backend; guests stay fully offline
- **Accounts & Guest Mode**: Secure JWT authentication with `flutter_secure_storage`, registration and guest access
- **AI Assistant**: Context-aware chat with persistent sessions and an offline fallback
- **Treatment Recommendations**: Detailed treatment guides (cultural, chemical, biological)
- **Disease Information**: Comprehensive disease descriptions and symptoms
- **Statistics Dashboard**: Track scans by crop, disease frequency, and success rates
- **Image Gallery**: Pick images from gallery for analysis
- **Search & Filter**: Filter history by crop type and search by disease name

### Technical Features
- **Material Design 3**: Modern UI with custom theme
- **Camera Integration**: Live preview with flash control and camera switching
- **Image Preprocessing**: Validation, quality checks, and optimization
- **Result Confidence**: Top-3 predictions with confidence scores
- **Responsive Design**: Optimized for phones and tablets

##  Model Details

### Supported Crops & Diseases
- The model targets the labels in `assets/labels/labels.txt`: **38 classes** across **14 crops**
- Crops: Apple, Blueberry, Cherry, Corn (maize), Grape, Orange, Peach, Raspberry, Soybean, Squash, Strawberry, Tomato, Bell Pepper, Potato
- If you retrain with a different class set, regenerate `assets/labels/labels.txt` and replace `assets/models/plant_model_v3.tflite`, then update `MLService.modelAssetPath` if the filename changes

### Model Performance
- **Architecture**: MobileNetV2, ImageNet pre-trained, fine-tuned
- **Input**: 224x224 float32 RGB, raw 0-255 (normalization is baked into the graph)
- **Output**: 38-class softmax in `labels.txt` order
- **Accuracy**: 94.8% on a 500-image PlantVillage test sample; 54.1% on PlantDoc
- **Agreement**: 87.3% between the TFLite model and its Keras source
- **Model Size**: 2,576,288 bytes (~2.46 MiB), optimized TFLite
- **Latency**: ~19.1 ms/image on Kaggle CPU (mean)
- **Calibration**: training recorded a temperature of 2.2; the app displays the model's raw softmax confidence without temperature scaling

Precision/recall/F1 and the confusion matrix live in
`ai_training/evaluation/` (`report_plantdoc.csv`,
`confusion_matrix_plantdoc.png`, `results_summary.json`).

### Training Details
- **Training notebook**: `ai_training/notebooks/plant_health_training_v3.ipynb`
- **Base Model**: ImageNet pre-trained MobileNetV2, fine-tuned
- **Dataset**: 38 canonical classes over 14 crops
- **Reference repository**: [An-Efficient-Multi-Crop-Leaf-Disease-Detection-System](https://github.com/hit1363/An-Efficient-Multi-Crop-Leaf-Disease-Detection-System) — dataset preparation, training and comparison scripts

## 📄 License

MIT License - See LICENSE file for details

## 👥 Contributors

Developed as part of a Bachelor's thesis:
**"An Efficient Multi-Crop Leaf Disease Detection System Using Deep Learning"**

## 🤝 Contributing

Contributions welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Submit a pull request


## 🔮 Future Enhancements

- [x] Cloud sync for scan history
- [ ] Crop health tracking over time
- [ ] Community features (share results)
- [ ] Weather integration
- [ ] Fertilizer recommendations
- [ ] Pest detection (beyond diseases)
- [ ] AR visualization of treatments
- [ ] Voice-guided scanning