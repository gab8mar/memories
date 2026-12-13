import 'dart:ui';

enum CropPreset {
  free('Libre', null),
  square('1:1', 1.0),
  fourThree('4:3', 4 / 3),
  sixteenNine('16:9', 16 / 9);

  const CropPreset(this.label, this.aspectRatio);

  final String label;
  final double? aspectRatio;
}

class BrushStroke {
  const BrushStroke({
    required this.points,
    required this.radiusNormalized,
  });

  final List<Offset> points;
  final double radiusNormalized;
}

class PhotoEditState {
  const PhotoEditState({
    this.brightness = 0.0,
    this.contrast = 0.0,
    this.exposure = 0.0,
    this.sharpness = 0.0,
    this.rotationQuarters = 0,
    this.straightenDegrees = 0.0,
    this.cropPreset = CropPreset.free,
    this.cropRect = const Rect.fromLTWH(0, 0, 1, 1),
  });

  final double brightness;
  final double contrast;
  final double exposure;
  final double sharpness;
  final int rotationQuarters;
  final double straightenDegrees;
  final CropPreset cropPreset;
  final Rect cropRect;

  bool get isModified {
    return brightness.abs() > 0.001 ||
        contrast.abs() > 0.001 ||
        exposure.abs() > 0.001 ||
        sharpness > 0.001 ||
        rotationQuarters % 4 != 0 ||
        straightenDegrees.abs() > 0.05 ||
        cropRect.left > 0.005 ||
        cropRect.top > 0.005 ||
        cropRect.right < 0.995 ||
        cropRect.bottom < 0.995;
  }

  PhotoEditState copyWith({
    double? brightness,
    double? contrast,
    double? exposure,
    double? sharpness,
    int? rotationQuarters,
    double? straightenDegrees,
    CropPreset? cropPreset,
    Rect? cropRect,
  }) {
    return PhotoEditState(
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      exposure: exposure ?? this.exposure,
      sharpness: sharpness ?? this.sharpness,
      rotationQuarters: rotationQuarters ?? this.rotationQuarters,
      straightenDegrees: straightenDegrees ?? this.straightenDegrees,
      cropPreset: cropPreset ?? this.cropPreset,
      cropRect: cropRect ?? this.cropRect,
    );
  }

  static Rect computeCenteredCrop(CropPreset preset, double imageAspect) {
    final targetRatio = preset.aspectRatio;
    if (targetRatio == null || imageAspect <= 0) {
      return const Rect.fromLTWH(0, 0, 1, 1);
    }
    if (imageAspect > targetRatio) {
      final normW = (targetRatio / imageAspect).clamp(0.1, 1.0);
      return Rect.fromLTWH((1 - normW) / 2, 0, normW, 1);
    } else {
      final normH = (imageAspect / targetRatio).clamp(0.1, 1.0);
      return Rect.fromLTWH(0, (1 - normH) / 2, 1, normH);
    }
  }
}
