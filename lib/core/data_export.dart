import 'dart:convert';
import 'dart:io' as io;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Dossier Documents d'Android, donné au sélecteur de fichier.
const String _androidDocuments =
    'content://com.android.externalstorage.documents/document/primary%3ADocuments';

/// Enregistre [jsonData] dans un fichier choisi par l'utilisateur, en général
/// le dossier Documents du téléphone.
///
/// Rend le chemin du fichier enregistré, ou `null` si l'utilisateur annule.
Future<String?> saveJsonToDocuments(String jsonData, String fileName) async {
  // Le web n'a pas de dossier : on garde le partage du texte.
  if (kIsWeb) {
    await Share.share(jsonData, subject: fileName);
    return fileName;
  }

  try {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: fileName,
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: const ['json'],
      // Ouvre directement le dossier Documents sur Android.
      initialDirectory: defaultTargetPlatform == TargetPlatform.android
          ? _androidDocuments
          : null,
      bytes: Uint8List.fromList(utf8.encode(jsonData)),
    );
    // `null` veut dire que l'utilisateur a annulé.
    return path;
  } catch (e) {
    debugPrint('saveFile error: $e');
  }

  // Repli : le dossier de l'application, toujours accessible en écriture.
  final dir = await getApplicationDocumentsDirectory();
  final file = io.File('${dir.path}/$fileName');
  await file.writeAsString(jsonData);
  return file.path;
}

/// Nom de fichier du jour, par exemple `life_rpg_backup_2026-12-12.json`.
String datedFileName(String prefix, {String extension = 'json'}) {
  final now = DateTime.now();
  final day = '${now.year}-${now.month.toString().padLeft(2, '0')}'
      '-${now.day.toString().padLeft(2, '0')}';
  return '${prefix}_$day.$extension';
}
