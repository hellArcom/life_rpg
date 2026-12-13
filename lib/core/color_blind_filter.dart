import 'package:flutter/material.dart';
import '../providers/settings_provider.dart';

/// Correction colorimétrique (daltonisation) appliquée à toute l'interface.
///
/// Principe : on projette la couleur RVB dans l'espace LMS, on simule la
/// vision du type de daltonisme, on calcule l'erreur entre la couleur réelle
/// et la couleur perçue, puis on réinjecte cette erreur dans les canaux que
/// l'utilisateur distingue encore. Toute l'opération est linéaire : elle se
/// réduit donc à une matrice 3×3 passée à un [ColorFiltered] global.
class ColorBlindFilter {
  ColorBlindFilter._();

  // RGB -> LMS (Viénot, Brettel & Mollon).
  static const List<List<double>> _rgbToLms = [
    [17.8824, 43.5161, 4.11935],
    [3.45565, 27.1554, 3.86714],
    [0.0299566, 0.184309, 1.46709],
  ];

  // LMS -> RGB (inverse de la matrice ci-dessus).
  static const List<List<double>> _lmsToRgb = [
    [0.080944, -0.130504, 0.116721],
    [-0.0102485, 0.0540194, -0.113615],
    [-0.000365294, -0.00412163, 0.693513],
  ];

  // Simulation de chaque déficience dans l'espace LMS.
  static const Map<ColorBlindMode, List<List<double>>> _simulation = {
    ColorBlindMode.protanopia: [
      [0.0, 2.02344, -2.52581],
      [0.0, 1.0, 0.0],
      [0.0, 0.0, 1.0],
    ],
    ColorBlindMode.deuteranopia: [
      [1.0, 0.0, 0.0],
      [0.494207, 0.0, 1.24827],
      [0.0, 0.0, 1.0],
    ],
    ColorBlindMode.tritanopia: [
      [1.0, 0.0, 0.0],
      [0.0, 1.0, 0.0],
      [-0.395913, 0.801109, 0.0],
    ],
  };

  // Réinjection de l'erreur dans les canaux encore perçus.
  static const Map<ColorBlindMode, List<List<double>>> _correction = {
    ColorBlindMode.protanopia: [
      [0.0, 0.0, 0.0],
      [0.7, 1.0, 0.0],
      [0.7, 0.0, 1.0],
    ],
    ColorBlindMode.deuteranopia: [
      [0.0, 0.0, 0.0],
      [0.7, 1.0, 0.0],
      [0.7, 0.0, 1.0],
    ],
    ColorBlindMode.tritanopia: [
      [1.0, 0.0, 0.7],
      [0.0, 1.0, 0.7],
      [0.0, 0.0, 0.0],
    ],
  };

  static List<List<double>> _multiply(
    List<List<double>> a,
    List<List<double>> b,
  ) {
    final result = List.generate(3, (_) => List<double>.filled(3, 0.0));
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 3; col++) {
        var sum = 0.0;
        for (var k = 0; k < 3; k++) {
          sum += a[row][k] * b[k][col];
        }
        result[row][col] = sum;
      }
    }
    return result;
  }

  static List<List<double>> _add(
    List<List<double>> a,
    List<List<double>> b,
  ) {
    return List.generate(
      3,
      (row) => List.generate(3, (col) => a[row][col] + b[row][col]),
    );
  }

  /// Matrice 3×3 de correction pour [mode], ou null si aucun filtre.
  static List<List<double>>? matrixFor(ColorBlindMode mode) {
    final simulation = _simulation[mode];
    final correction = _correction[mode];
    if (simulation == null || correction == null) return null;

    // erreur = (I - LMS->RGB * simulation * RGB->LMS)
    final identity = [
      [1.0, 0.0, 0.0],
      [0.0, 1.0, 0.0],
      [0.0, 0.0, 1.0],
    ];
    final perceived = _multiply(
      _lmsToRgb,
      _multiply(simulation, _rgbToLms),
    );
    final error = List.generate(
      3,
      (row) => List.generate(3, (col) => identity[row][col] - perceived[row][col]),
    );
    return _add(identity, _multiply(correction, error));
  }

  static Widget wrap(ColorBlindMode mode, Widget child) {
    final matrix = matrixFor(mode);
    if (matrix == null) return child;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix([
        matrix[0][0], matrix[0][1], matrix[0][2], 0, 0,
        matrix[1][0], matrix[1][1], matrix[1][2], 0, 0,
        matrix[2][0], matrix[2][1], matrix[2][2], 0, 0,
        0, 0, 0, 1, 0,
      ]),
      child: child,
    );
  }
}
