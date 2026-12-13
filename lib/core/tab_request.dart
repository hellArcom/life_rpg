import 'package:flutter/foundation.dart';

/// Demande d'ouvrir un onglet du menu principal depuis un autre écran.
///
/// `null` = aucune demande en attente. Le menu lit la valeur, puis la remet à
/// `null`, sinon la même demande s'appliquerait à chaque reconstruction.
final ValueNotifier<int?> mainTabRequest = ValueNotifier<int?>(null);

/// Index de l'onglet « Quêtes » du menu principal.
const int questsTabIndex = 1;

/// Ouvre l'onglet [index] du menu principal.
void openMainTab(int index) => mainTabRequest.value = index;
