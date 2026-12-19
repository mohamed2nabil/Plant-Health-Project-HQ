import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:multi_crop_disease_detector/screens/camera_screen.dart';

/// Guards the mandatory crop selector against drifting from the final model
/// labels. A selector entry without matching labels produces an empty
/// prediction list, while a label crop without an entry is unreachable.
void main() {
  late List<String> labels;
  late Set<String> modelCrops;

  setUpAll(() {
    labels = File('assets/labels/labels.txt')
        .readAsLinesSync()
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    modelCrops = labels.map((label) => label.split('___').first).toSet();
  });

  test('selector offers exactly the 14 crops present in the model labels', () {
    final selectorCrops =
        kSupportedCrops.map((crop) => crop.prefix).toList(growable: false);

    expect(selectorCrops.toSet(), hasLength(selectorCrops.length),
        reason: 'duplicate crop prefixes');
    expect(selectorCrops.toSet(), modelCrops);
    expect(selectorCrops, hasLength(14));
  });

  test('every selector crop matches at least one model label', () {
    for (final crop in kSupportedCrops) {
      final matching =
          labels.where((label) => label.startsWith('${crop.prefix}___'));
      expect(matching, isNotEmpty,
          reason: '${crop.prefix} has no matching model labels');
    }
  });

  test('every model label crop is selectable', () {
    final selectorCrops = kSupportedCrops.map((crop) => crop.prefix).toSet();

    for (final label in labels) {
      expect(selectorCrops, contains(label.split('___').first), reason: label);
    }
  });

  test('every selector crop carries English, Arabic and icon metadata', () {
    for (final crop in kSupportedCrops) {
      expect(crop.nameEn.trim(), isNotEmpty, reason: crop.prefix);
      expect(crop.nameAr.trim(), isNotEmpty, reason: crop.prefix);
      expect(crop.icon.trim(), isNotEmpty, reason: crop.prefix);
    }
  });
}
