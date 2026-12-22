# AI Training & Evaluation

Training notebook and evaluation artifacts for the final **38-class / 14-crop**
plant-disease TensorFlow Lite model used by the Flutter app.

## Provenance

These files were produced by the AI team on the `main` branch
(`40abd3e`, `fb98773`, `6b4cc6f`) and are preserved here unchanged. The
canonical runtime copies of the model and labels live in the mobile app:

- `mobile_app/assets/models/plant_model_v3.tflite`
- `mobile_app/assets/labels/labels.txt`

The former root-level duplicates (`plant_model_v3.tflite`, `labels (1).txt`)
were removed only after verifying they were byte-identical (Git blob hashes
`2ccdba5…` and `9b66e62…`) to the mobile-app copies.

## Structure

```
ai_training/
├── notebooks/
│   └── plant_health_training_v3.ipynb   # training, quantization and evaluation (Kaggle)
├── evaluation/
│   ├── confusion_matrix_plantdoc.png    # PlantDoc confusion matrix
│   ├── report_plantdoc.csv              # precision / recall / F1 per class
│   └── results_summary.json             # accuracy, agreement, latency, calibration
└── datasets/
    └── test_images.zip                  # 54 held-out test images used for evaluation
```

The notebook uses Kaggle absolute paths (`/kaggle/working`, `/kaggle/input`).
Adjust those paths when running it outside Kaggle; moving the notebook within
this repository does not affect its contents.

## Model contract

| Property | Value |
|---|---|
| Architecture | MobileNetV2-based classifier (fine-tuned) |
| Input | `[1, 224, 224, 3]` float32, pixels `0–255` (rescaling/normalization baked into the graph) |
| Output | `[1, 38]` float32 softmax in `labels.txt` order |
| Classes | 38 |
| Crops | 14 |
| Model size | 2,576,288 bytes (~2.46 MiB) |

Canonical checksums (SHA-256):

- model: `4dd3539d6fb147832724da365a3ffb1ebcd4a08fddb8b26c2226a3b430acf323`
- labels (LF bytes, 983 bytes): `916d510df0d836b382c6daa553a2fde564f227f8d0d33989f8ce24520202de12`
- test images: `c67c0b020f43256689c08ea2e8424c5deab24463a8aead09ea20d71530a19f33`

## Evaluation summary

From `evaluation/results_summary.json`:

- PlantDoc test accuracy: **54.1 %**
- PlantVillage 500-image test sample: **94.8 %**
- TFLite vs Keras prediction agreement: **87.3 %**
- Mean inference time on Kaggle CPU: **19.1 ms/image**
- Calibration temperature: **2.2**

The calibration temperature is recorded for reference only; the Flutter app
displays the model's raw softmax confidence and does not apply temperature
scaling.
