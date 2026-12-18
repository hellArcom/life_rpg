import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/server_service.dart';
import '../ui/screens/update_screen.dart';

class UpdateService {
  /// Empreinte SHA-256 du certificat de signature des versions publiées sur
  /// GitHub (package_info_plus renvoie le hash en majuscules).
  static const String _upstreamSignature =
      'D7DA0AAF54F83D2723BAA1AC4F007AC1F1EFAE18A9744B3289D538B4383B91FB';

  /// Seuls les APK signés par la clé de release officielle proposent une
  /// mise à jour. Les builds F-Droid (autre clé de signature) et les builds
  /// de test ne le font jamais : l'APK GitHub ne pourrait pas s'installer
  /// par-dessus et F-Droid gère lui-même les mises à jour de ses builds.
  static bool _canPromptUpdate(PackageInfo info) {
    if ((info.installerStore ?? '').toLowerCase().contains('fdroid')) {
      return false;
    }
    final signature = info.buildSignature.toUpperCase();
    return signature.isNotEmpty && signature == _upstreamSignature;
  }

  // S'il n'y a pas de mise à jour à faire, rien ne s'affiche.
  static Future<void> checkForUpdate(BuildContext context) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!_canPromptUpdate(packageInfo)) return;

      final data = await ServerService.fetchUpdate();
      if (data == null) return;

      final String latestVersion = data['version'] ?? '';
      final String downloadUrl = data['download_url'] ?? '';
      final String releaseNotes = data['release_notes'] ?? '';
      if (latestVersion.isEmpty || downloadUrl.isEmpty) return;

      final String currentVersion = packageInfo.version;

      if (_isVersionGreater(latestVersion, currentVersion) && context.mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => UpdateScreen(
              version: latestVersion,
              downloadUrl: downloadUrl,
              releaseNotes: releaseNotes,
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Erreur lors de la vérification de la mise à jour : $e');
    }
  }

  static bool _isVersionGreater(String latest, String current) {
    final int? latestNum = _parse(latest);
    final int? currentNum = _parse(current);
    if (latestNum == null || currentNum == null) return false;
    return latestNum > currentNum;
  }

  static int? _parse(String v) {
    final parts = v.trim().split('.');
    var total = 0;
    for (var i = 0; i < parts.length; i++) {
      final n = int.tryParse(parts[i]);
      if (n == null || n < 0) return null;
      total = total * 1000 + n;
    }
    return total;
  }
}