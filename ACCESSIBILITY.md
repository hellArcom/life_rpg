# Accessibilité — Life RPG

Ce fichier décrit les réglages d'accessibilité de l'application et ce qui
n'est pas encore couvert.

## Réglages disponibles

Tous les réglages sont dans **Réglages** (dernier onglet de la barre du bas).

| Réglage | Plage | Effet |
| --- | --- | --- |
| Taille du texte | 80 % à 150 % | Agrandit ou réduit tout le texte de l'interface. Le réglage est appliqué à toute l'app, pas seulement à un écran. |
| Contraste élevé | activé / désactivé | Change le thème clair et le thème sombre par une variante à contraste renforcé. |
| Mode daltonisme | aucun, protanopie (rouge), deutéranopie (vert), tritanopie (bleu) | Corrige les couleurs de toute l'interface pour le type de daltonisme choisi. |
| Thème | système, clair, sombre | Suit le réglage du téléphone, ou force un thème. |
| Audio | volume du son | Met le son à zéro. |
| Retour haptique | désactivé, faible, moyen, fort | Règle la vibration lors d'une réussite ou d'un passage de niveau. « Désactivé » coupe toute vibration. |
| Langue | 13 langues | Français, anglais, espagnol, chinois, hindi, arabe, portugais, russe, allemand, japonais, vietnamien, turc, indonésien. |

Les réglages sont enregistrés sur l'appareil et gardés après un redémarrage.

## Lecteur d'écran

L'app utilise les composants standard Flutter (`Material`), donc TalkBack lit
les boutons, les champs de texte et les listes de base.

Couverture actuelle :

- La barre de progression de la page d'accueil a un libellé explicite.
- Les icônes de quête dans la liste des quêtes ont un libellé.
- Le reste de l'interface n'a pas de description ajoutée à la main.

## Ce qui n'est pas encore couvert

- **Couverture TalkBack partielle.** Beaucoup d'éléments décoratifs (émojis,
  avatars, barres de statistiques) n'ont pas de description. Un lecteur
  d'écran les annonce parfois de façon peu claire.
- **Aucun test sur appareil réel** avec TalkBack ou avec un agrandissement
  système. Les réglages existent, mais leur rendu n'a pas été vérifié sur un
  téléphone.
- **Pas de navigation complète au clavier** ni de raccourcis.
- **Pas de réduction des animations** : les transitions gardent leur durée
  normale.

## Signaler un problème

Ouvre un ticket sur le dépôt GitHub :
<https://github.com/hellArcom/life_rpg/issues>

Indique le modèle du téléphone, la version d'Android, le réglage utilisé
(TalkBack, taille du texte, contraste) et l'écran concerné.
