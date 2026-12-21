# Rushes

Éditeur vidéo pour iPhone (SwiftUI + AVFoundation + Core Image), inspiré des fonctions d'un éditeur mobile grand public, avec son propre nom, son propre look et sa propre icône.

## Fonctions (V1)

**Projets**
- Accueil avec la grille des projets (aperçu, durée, date), renommer, dupliquer et supprimer par appui long.
- « Nouveau projet » ouvre directement Photos (vidéos et photos, dans l'ordre choisi).
- Enregistrement automatique (`Documents/Projects/<id>/`).

**Montage**
- Timeline à tête de lecture centrale : on fait défiler pour se déplacer, on pince pour zoomer.
- Ajouter des médias (bouton « + » ou outil Médias), inséré après le clip sélectionné.
- Diviser à la tête de lecture, rogner (poignées début/fin), dupliquer, déplacer avant/après, supprimer.
- Photos : durée réglable de 0,5 à 30 s.
- Annuler / rétablir (60 niveaux).

**Effets**
- Vitesse de 0,25× à 4×, avec la hauteur du son conservée.
- Volume du clip, coupure du son, « appliquer à tous ».
- 11 filtres (Éclat, Chaud, Froid, Cinéma, Pastel, Rétro, Chrome, Mono, Noir, Sépia), avec aperçu.
- Réglages : luminosité, contraste, saturation, température.
- Cadrage Ajuster/Remplir ; fond noir, blanc ou flou.
- Formats 9:16, 16:9, 1:1, 4:5 et 3:4.
- Transitions entre clips : Fondu, Noir, Glisser, Monter, Zoom (0,2 à 1,5 s), avec un fondu croisé du son.

**Musique**
- Import depuis Fichiers (MP3, M4A, WAV…), position calée sur la tête de lecture, rognage, volume, fondus d'entrée et de sortie, division.
- Coupée automatiquement à la fin de la vidéo.

**Export**
- MP4 en 720p, 1080p ou 4K, à 30 ou 60 i/s, en H.264 ou HEVC.
- Enregistrement automatique dans Photos et bouton Partager.

## Architecture

```
Rushes/
├─ App/RushesApp.swift            Point d'entrée
├─ Design/Theme.swift             Couleurs, boutons, curseur double
├─ Models/Project.swift           Modèle Codable + calcul de la timeline
├─ Models/ProjectStore.swift      Enregistrement des projets sur le disque
├─ Engine/CompositionBuilder.swift  Project → AVMutableComposition (pistes A/B)
├─ Engine/RushesCompositor.swift  Compositeur vidéo Core Image (aperçu + export)
├─ Engine/FrameRenderer.swift     Filtres, cadrage, fond, transitions
├─ Engine/MediaImporter.swift     Import Photos/Fichiers, photo → vidéo fixe
├─ Engine/ThumbnailProvider.swift Vignettes en cache
├─ Engine/Exporter.swift          Export MP4 + enregistrement dans Photos
├─ Editor/…                       Écran de montage, timeline, feuilles d'outils
└─ Home/HomeView.swift            Accueil
```

**Pourquoi des pistes A/B ?** Pour qu'une transition puisse montrer deux clips en même temps : les clips alternent entre deux pistes et se chevauchent pendant la transition. Le même compositeur dessine l'aperçu (en 720p) et l'export (à la résolution choisie), donc ce que tu vois correspond à ce que tu exportes.

## Compiler et installer

Ton Mac est trop ancien pour Xcode 16, donc tout passe par GitHub Actions.

1. Crée un dépôt **public** (par exemple `crix64/rushes`, pour ne pas consommer tes minutes Actions) et pousse ce dossier :
   ```powershell
   cd Rushes
   git init -b main
   git add .
   git commit -m "Rushes : première version"
   git remote add origin https://github.com/crix64/rushes.git
   git push -u origin main
   ```
2. Le workflow **Compilation** se lance tout seul et vérifie que tout compile (sans signature ni secret).
3. Pour **TestFlight** :
   - Dans App Store Connect, crée l'appli avec l'identifiant de bundle `fr.crix.rushes` (modifiable dans `project.yml`).
   - Ajoute les secrets du dépôt (Settings → Secrets and variables → Actions) :
     | Secret | Contenu |
     |---|---|
     | `APP_STORE_CONNECT_KEY_ID` | Identifiant de la clé API |
     | `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID |
     | `APP_STORE_CONNECT_KEY_P8` | Contenu complet du fichier `.p8` |

     Si tes autres dépôts (Coucou, Pointage) utilisent d'autres noms, renomme-les en haut de `testflight.yml`.
   - La clé doit avoir le rôle **Admin** pour qu'Apple puisse gérer seul le certificat de distribution (signature dans le cloud).
   - Onglet Actions → **TestFlight** → *Run workflow*. Le numéro de build suit automatiquement le numéro du workflow.
4. **Sideloadly** : ce dépôt ne produit pas d'`.ipa` (tu as choisi TestFlight à la demande). Si tu en veux un, il suffit d'ajouter un workflow qui le dépose en artefact.

Il faut au minimum **iOS 18**, que l'iPhone 15 et l'iPhone 11 prennent en charge.

## Utilisation rapide

- **Toucher l'aperçu** : lecture ou pause.
- **Faire défiler la timeline** : se déplacer ; **pincer** : zoomer.
- **Toucher un clip** : outils du clip ; **toucher le carré entre deux clips** : transition.
- **Toucher la piste verte** : outils de la musique.
- **Toucher le nom du projet** en haut : le renommer.

## Dépannage

| Problème | Solution |
|---|---|
| Une vidéo iCloud met longtemps à s'importer | Photos la télécharge d'abord ; reste sur l'écran d'import. |
| Pas de son en mode silencieux | Rushes utilise la session audio « lecture » : vérifie le volume média. |
| « Rushes n'a pas l'autorisation d'enregistrer dans Photos » | Réglages → Rushes → Photos → « Ajouter uniquement ». La vidéo reste partageable avec le bouton Partager. |
| L'export 4K est lent | C'est normal sur iPhone 11 : chaque image passe par le compositeur Core Image. Préfère le 1080p. |
| Échec TestFlight « No profiles » | La clé API n'a pas le rôle Admin, ou l'appli `fr.crix.rushes` n'existe pas encore dans App Store Connect. |

## Idées pour la V2

Texte et sous-titres automatiques (Whisper), autocollants, incrustation d'une vidéo dans une autre, images clés pour le zoom et le déplacement, voix off, détourage par IA.
