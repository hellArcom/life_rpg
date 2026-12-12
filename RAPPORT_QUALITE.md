# Rapport qualité — Life RPG

Date : 12 décembre 2026
Version de l'app : 0.6.0+10
Branche : DEV

## 1. Fonctionnalité ajoutée : assistant IA (BÊTA)

L'assistant IA est maintenant implémenté et marqué **Bêta** dans l'interface
(écran « Assistant IA · Bêta » et carte du menu Autres).

Ce qu'il fait :

- **Connexion** : fournisseur « OpenAI compatible » par défaut (OpenAI, Groq,
  OpenRouter, Ollama…), puis Gemini. L'adresse et le modèle sont modifiables.
- **Clé API** : stockée avec `flutter_secure_storage` (Keystore Android /
  Keychain iOS), saisie masquée. Elle n'est jamais écrite dans Hive, jamais
  dans une sauvegarde, et jamais envoyée au serveur Life RPG.
- **Requêtes** : réglage « Requêtes par minute » : sans limite, 5 max
  (12 s, par défaut, compatible clé gratuite Gemini) ou 1 max (60 s).
  Ce n'est pas un blocage définitif : un message indique le temps restant.
- **Suggestions** : l'IA propose des quêtes (titre, description, difficulté,
  catégorie) ; l'utilisateur ajoute celles qu'il veut, une par une.
- **Validation par texte uniquement** : l'utilisateur choisit une quête et
  décrit ce qu'il a fait. L'IA répond VALIDE ou REFUSE avec une raison.
  La quête n'est terminée que si l'utilisateur appuie ensuite sur
  « Marquer terminée ».

Fichiers :

- `life_rpg/lib/core/ai_quests.dart` : prompts, lecture des réponses.
- `life_rpg/lib/services/ai_service.dart` : appels HTTP, clé chiffrée, rythme.
- `life_rpg/lib/providers/ai_provider.dart` : état de l'écran.
- `life_rpg/lib/ui/screens/ai_screen.dart` : interface.
- `life_rpg/test/ai_quests_test.dart` : 12 tests.
- `lib/core/translations.dart` : 34 clés IA dans les 13 langues.

## 2. Méthode d'audit

- `flutter analyze`
- `flutter test`
- Audit automatique des 13 langues : comparaison de toutes les clés avec le
  français (clés manquantes, valeurs vides, valeurs « TODO »).
- Recherche des textes en dur dans l'interface et les notifications.
- Relecture du code ajouté (clé, réseau, erreurs, contexte asynchrone).

## 3. Problèmes trouvés et corrigés

1. **Traductions manquantes (grave pour les utilisateurs non francophones)** :
   46 clés absentes en chinois, hindi, arabe, portugais, russe, allemand,
   japonais, vietnamien, turc et indonésien (compte, RGPD, documents légaux),
   et 13 en espagnol. Les 12 langues sont maintenant complètes.
2. **Valeur « TODO » en espagnol** pour la clé `all` (« Toutes »).
   Remplacée par « Todo ».
3. **Avertissement d'analyse** dans `ai_screen.dart`
   (`use_build_context_synchronously`) : appel de focus après un `await`.
   Supprimé. `flutter analyze` ne signale plus rien sur le nouveau code.
4. **Lecture de la raison de l'IA** : un chiffre collé au verdict
   (« VALIDE 5 km ») était mangé. Corrigé et couvert par un test.
5. **Échec de test** sur cette raison : corrigé, 12/12 tests IA passent.

## 4. Problèmes restants (non corrigés dans cette passe)

Classés par priorité.

### P1 — Messages de notification en français uniquement

Environ 45 messages de `NotificationService.showFeedback(...)` sont écrits en
français dans `lib/providers/game_provider.dart` (boutique, pénalités, série,
synchronisation, guildes, quêtes de guilde). Ils s'affichent tels quels pour
tous les utilisateurs, quelle que soit la langue choisie.

Correctif prévu : ajouter des clés de traduction (comme `_aiTranslations`) et
lire `ref.read(translationsProvider)` dans ces méthodes. C'est un travail
mécanique mais long (≈45 phrases × 13 langues).

### P1 — Fonctions non testées sur un vrai appareil

Aucun téléphone ni émulateur disponible pendant cette passe. Non vérifié :

- lectures réelles du podomètre, du GPS, du temps d'écran et de la série d'app ;
- affichage et ergonomie du nouvel écran IA ;
- enregistrement de la clé dans le Keystore Android ;
- appels réels OpenAI et Gemini.

### P2 — Vérification automatique limitée sur iOS

Le canal natif est écrit en Kotlin : pas, temps d'écran et série d'app
répondent « indisponible » sur iOS. Seul le GPS fonctionne. À implémenter en
Swift ou à masquer dans l'interface iOS.

### P2 — Adresse HTTP refusée par iOS et Android récents

L'utilisateur peut saisir une adresse `http://` (ex. Ollama local). Android 9+
et iOS bloquent le trafic en clair par défaut : la requête échouera avec
« Connexion au fournisseur IA impossible ». Les adresses HTTPS (OpenAI,
Gemini, Groq, OpenRouter) fonctionnent. Il faudrait soit l'indiquer dans
l'écran, soit autoriser le trafic local explicitement.

### P2 — Analyse statique : 10 avertissements anciens

- `lib/models/game_models.dart` : noms d'enums `sub_chief`, `invite_accepted`,
  `quest_completed`, `quest_created` ; variables locales `_safeInt`,
  `_safeDouble`, `_safeDate`, `_safeStrList`, `_safeStrMap`.
- `lib/services/chat_service.dart` : préfixe d'import `IO`.

Aucun n'est une erreur ; les renommer toucherait la sérialisation ou le style
sans gain fonctionnel. À faire lors d'un nettoyage dédié.

### P3 — Divers

- `note.txt` est ignoré par Git (`.gitignore`) : les notes de dev ne sont pas
  versionnées.
- `test/translations_test.dart` ne vérifie que le couple fr/en ; les 11 autres
  langues ne sont pas couvertes automatiquement. Un test de couverture
  complète serait utile pour éviter une nouvelle dérive.
- L'IA n'affiche pas de quota restant ni de coût estimé.
- La suggestion de quête choisit la catégorie par nom exact ; si l'IA renvoie
  un nom inconnu, la première catégorie est utilisée.
- Pas de streaming : la réponse arrive en une fois (30 s maximum).

## 5. Résumé court

L'assistant IA (bêta) est en place : connexion OpenAI compatible ou Gemini,
clé chiffrée sur le téléphone et jamais envoyée au serveur Life RPG, 5 requêtes
par minute par défaut (réglable), suggestions de quêtes et validation par
texte avec confirmation de l'utilisateur. Deux vraies lacunes de traduction
ont été trouvées et corrigées (46 clés × 10 langues + 13 en espagnol, plus un
« TODO » espagnol). L'analyse ne signale plus rien sur le nouveau code et les
tests passent. Restent surtout les ≈45 notifications en français codées en dur,
les fonctions capteurs non vérifiées sur appareil et le canal natif absent sur
iOS.
