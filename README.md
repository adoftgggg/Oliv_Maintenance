# Oliv_Maintenance

**Entretenir, réparer et mettre à jour son PC Windows, sans être informaticien.**

Gratuit, en français, sans publicité, sans installation : un seul fichier à lancer, pour Windows 10 et 11.

[![Dernière version](https://img.shields.io/github/v/release/adoftgggg/Oliv_Maintenance?label=derni%C3%A8re%20version&color=257de0)](https://github.com/adoftgggg/Oliv_Maintenance/releases/latest)
![Windows 10 et 11](https://img.shields.io/badge/Windows-10%20%7C%2011-257de0)
![Gratuit](https://img.shields.io/badge/prix-gratuit-0aac23)

### [Télécharger Oliv_Maintenance](https://github.com/adoftgggg/Oliv_Maintenance/releases/latest)

---

## À quoi ça sert ?

Votre PC est lent, son disque est plein, Windows affiche des erreurs ou les mises à jour s'accumulent ?
Oliv_Maintenance fait le point sur l'état du poste dès l'ouverture et propose de tout corriger en un clic :

| Problème | Ce que fait l'application |
|---|---|
| **Le disque est plein** | nettoie les fichiers inutiles, montre ce qui prend de la place, trouve les fichiers en double |
| **Windows plante ou affiche des erreurs** | répare les fichiers système, Windows Update, le réseau, l'impression |
| **Des mises à jour en retard** | installe celles de Windows, du constructeur du PC et de tous vos logiciels |
| **Le PC est lent** | règle les performances, l'alimentation, les programmes lancés au démarrage |
| **Trop de publicités et de suggestions** | désactive publicités, suggestions et collecte de données, réglage par réglage |
| **Un doute sur le matériel** | santé des disques, batterie, températures, tests du micro, de la webcam, du clavier, de la manette |

Chaque réglage est expliqué en clair, et tout ce que fait l'application est noté dans un journal.

## Démarrer

1. Ouvrir la [page de la dernière version](https://github.com/adoftgggg/Oliv_Maintenance/releases/latest) et cliquer
   sur le lien **Téléchargement** : le fichier `Oliv_Maintenance_x.y.z.exe` arrive dans Téléchargements.
2. Le lancer : Windows demande l'autorisation administrateur, nécessaire pour réparer et régler le système.

Si Windows affiche « Windows a protégé votre ordinateur » : c'est l'avertissement habituel pour un programme peu répandu.
Vérifier que le fichier vient bien de cette page, puis cliquer sur **Informations complémentaires** > **Exécuter quand même**.

C'est tout : rien à installer, rien à configurer.

**Autre méthode**, en une commande dans PowerShell (télécharge la dernière version, vérifie son empreinte puis la lance) :

```powershell
irm https://raw.githubusercontent.com/adoftgggg/Oliv_Maintenance/main/lancer.ps1 | iex
```

## Tout ce qu'elle sait faire

- **Nettoyage** : fichiers temporaires, caches, corbeilles, anciens points de restauration, analyse de l'espace disque,
  fichiers en double, restes des logiciels désinstallés.
- **Réparation de Windows** : fichiers système (SFC), image Windows (DISM), contrôle du disque, réinitialisation du
  réseau, de Windows Update et de l'impression, cache du Microsoft Store, heure, point de restauration.
- **Mises à jour** : Windows, outil du constructeur du PC, logiciels installés et applications du Microsoft Store.
- **Matériel** : santé des disques, rapport de batterie, températures, mémoire ; réglage des écrans et du son ; tests
  de manette, de micro, de webcam et de clavier.
- **Réglages de Windows** : performances, sécurité, confidentialité, publicités, menu Démarrer, barre des tâches,
  Explorateur.
- **Applications** : catalogue d'applications à installer en quelques clics, suppression des applications
  préinstallées, programmes au démarrage.
- **Services et tâches planifiées**, **réseau** (diagnostic, Wi-Fi enregistrés, fichier hosts).
- **Sauvegarde** de la configuration du poste, à restaurer sur le même PC ou un autre ; retour en arrière sur les
  réglages modifiés.
- **Rapport d'intervention** de tout ce qui a été fait.

## Bon à savoir

- L'application se met à jour toute seule ; vos paramètres, votre historique et vos sauvegardes sont toujours conservés.
- Chaque nouvelle version est vérifiée (empreinte SHA-256 et signature) avant d'être installée ; si elle ne démarre pas,
  la précédente est remise en place.
- Le code est ouvert : tout ce que fait l'application peut être lu ici.
- Vie privée : ni compte, ni publicité, ni pistage. Le détail de ce qui est envoyé, et comment le couper : [Confidentialité](PRIVACY.md).

---

Pour construire l'application ou lire le code : [DEVELOPPEMENT.md](DEVELOPPEMENT.md).

## Signature du code

L'exe n'est pas signé. Vérifier l'empreinte SHA-256 indiquée sur la page de chaque version.

## Licence

Copyright (C) 2026 adoftgggg. Logiciel libre sous [licence GPL v3](LICENSE) : vous pouvez l'utiliser, le modifier et le redistribuer ; une version modifiée que vous redistribuez doit rester sous la même licence, avec ses sources. Fourni sans garantie.
