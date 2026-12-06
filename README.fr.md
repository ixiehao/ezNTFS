# ezNTFS

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · Français · [Русский](README.ru.md) · [Español](README.es.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

Lisez et écrivez sur des disques Windows au format NTFS depuis votre Mac. ezNTFS est gratuit et open source. Connectez un disque externe NTFS, choisissez **Monter en lecture et écriture**, puis copiez vos fichiers dans le Finder. Le disque conserve son format et son contenu.

Activez le montage automatique pour les disques que vous utilisez régulièrement. Pour les fichiers importants, **Copier et vérifier** relit chaque copie et contrôle son empreinte SHA-256 avant de mettre les fichiers à disposition. ezNTFS utilise NTFS-3G et macFUSE.

## Télécharger la version stable 0.5.7

| Mac | Système minimum | Installation |
| --- | --- | --- |
| Mac avec puce Apple | macOS 14 | [ZIP pour Mac avec puce Apple](https://github.com/ixiehao/ezNTFS/releases/download/v0.5.7/ezNTFS-0.5.7-Mac-AppleSilicon-Setup.zip) |
| Mac Intel | macOS 12.7 Monterey | [ZIP pour Mac Intel](https://github.com/ixiehao/ezNTFS/releases/download/v0.5.7/ezNTFS-0.5.7-Mac-Intel-Monterey-Setup.zip) |

[Notes de version et sommes de contrôle](https://github.com/ixiehao/ezNTFS/releases/tag/v0.5.7) · [Site officiel d’ezNTFS (anglais)](https://ixiehao.github.io/ezNTFS/)

## Langues de l’application

La version 0.5.7 à télécharger est disponible en anglais, en chinois simplifié et en japonais. Une compilation du code source actuel ajoute le chinois traditionnel, le français, le russe, l’espagnol et le coréen. L’application suit la langue du système par défaut. Le menu **Langue** permet de la changer.

## Installer

Décompressez le fichier ZIP, ouvrez **Install ezNTFS** et suivez les instructions. L’assistant vérifie la présence de macFUSE 5.5.0. Si nécessaire, il télécharge, vérifie et ouvre le programme d’installation officiel. Suivez les demandes d’autorisation ou de redémarrage de macOS. [Guide d’installation pour Mac Intel (anglais)](docs/INSTALL-INTEL.md)

Si vous utilisez le PKG seul, fermez les fichiers ouverts sur les disques externes et éjectez ces disques en toute sécurité. Installez macFUSE 5.5.0 si nécessaire, puis ouvrez le PKG et autorisez l’installation. Si le téléchargement automatique échoue, installez macFUSE manuellement avant de rouvrir Install ezNTFS. [Version officielle de macFUSE](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

L’application et ses exécutables sont signés en mode ad hoc. Le PKG est non signé et n’a pas été notarié par Apple.

## Utiliser ezNTFS

- Si un autre pilote NTFS utilise le disque, démontez-le avant de choisir **Monter en lecture et écriture**.
- Dans **Réglages**, activez **Monter à la connexion**, puis cochez **Montage automatique** pour le disque concerné. Vous pouvez monter manuellement les disques sans identifiant stable.
- **Copier et vérifier** traite les fichiers ordinaires et les dossiers, y compris vides. Les copies apparaissent dans un nouveau dossier après vérification. Les dates et les attributs étendus dépendent du pilote. Les permissions macOS complètes, les liens physiques et les fichiers spéciaux ne sont pas pris en charge.
- La taille de bloc est réglable à 1, 4 (par défaut) ou 8 MiB. Fermez les fichiers, éjectez le disque en toute sécurité puis reconnectez-le pour appliquer le réglage.
- Avant de débrancher le disque, fermez les fichiers et choisissez **Éjecter en toute sécurité**. Tous les volumes du disque sont éjectés. Si le disque est utilisé, fermez les fenêtres ou applications concernées et réessayez.

La fermeture de la fenêtre laisse ezNTFS dans la barre des menus. Choisissez **Ouvrir ezNTFS** pour rouvrir la fenêtre.

## Aide et développement

Si macOS bloque l’accès au disque, ouvrez **Aide → Vérifier les dépendances**, accordez l’**accès complet au disque** à `Service.app`, puis réessayez. Vous pouvez réparer les dépendances depuis la **Vérification de l’environnement** et rechercher une nouvelle version depuis **Aide → Rechercher des mises à jour**. [Confidentialité et autorisations](docs/PRIVACY.md) · [Signaler un problème](https://github.com/ixiehao/ezNTFS/issues)

[Documentation de développement](docs/README.md) · [Contribuer](CONTRIBUTING.md) · [Licence MIT](LICENSE) · [Composants tiers](docs/THIRD_PARTY.md)
