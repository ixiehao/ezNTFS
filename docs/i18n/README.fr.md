# ezNTFS

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · Français · [Русский](README.ru.md) · [Español](README.es.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

**Votre Mac ouvre les fichiers d’un disque externe NTFS, mais vous ne pouvez pas en copier de nouveaux dessus ?** Dans le Finder, sélectionnez le disque et appuyez sur Commande-I (⌘I) pour vérifier son format. [Le guide d’Apple sur les disques externes](https://support.apple.com/en-us/101830) explique comment faire.

Si le disque est au format NTFS, ezNTFS permet de copier, modifier et enregistrer des fichiers depuis le Finder sans reformater le disque. Vous pouvez continuer à utiliser le même disque pour transférer vos fichiers entre Mac et Windows. ezNTFS est gratuit et open source, et s’appuie sur NTFS-3G et macFUSE.

## Télécharger la version stable 1.0.1

**Signée avec Developer ID et notariée par Apple. L’éjection sûre est synchronisée entre l’application et la ligne de commande.** L’assistant d’installation, l’application, le service de montage et les paquets d’installation sont signés.

Vérifiez la puce ou le processeur dans **menu Apple → À propos de ce Mac**, puis téléchargez le Setup ZIP correspondant.

| Mac | Système minimum | Installation |
| --- | --- | --- |
| Mac avec puce Apple | macOS 14 ou version ultérieure | [ZIP pour Mac avec puce Apple](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-AppleSilicon-Setup.zip) |
| Mac Intel | macOS 12.7 Monterey ou version ultérieure | [ZIP pour Mac Intel](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) |

[Notes de version et sommes de contrôle](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [Site officiel d’ezNTFS](https://ixiehao.github.io/ezNTFS/fr/)

La page de la version propose aussi les installateurs PKG autonomes et les [sommes de contrôle SHA-256](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt).

<p align="center"><img src="../promotion/ezntfs-overview-fr.webp" width="790" alt="ezNTFS — Écrivez sur NTFS avec votre Mac. Montez vos disques, vérifiez les copies, puis éjectez-les."></p>

## Copier et vérifier

Vous devez remettre des photos, des vidéos volumineuses ou des documents de travail à quelqu’un et souhaitez vérifier que leur contenu est identique à celui des originaux ? Montez le disque NTFS en lecture-écriture et choisissez **Copier et vérifier…** dans ezNTFS. L’application synchronise sur le disque les écritures de tout le lot, relit chaque copie et compare son empreinte SHA-256 à celle de l’original. Les copies n’apparaissent dans un nouveau dossier qu’une fois tous les fichiers vérifiés.

<img src="../../website/assets/ezntfs-fr.webp" width="660" alt="Fenêtre d’ezNTFS montrant trois disques NTFS de démonstration et leurs états de montage, avec les commandes de montage automatique, de copie et d’éjection">

## Installer

Avant l’installation ou la mise à jour, fermez les fichiers sur les disques externes, éjectez ces disques en toute sécurité et quittez ezNTFS s’il est ouvert.

Décompressez le fichier ZIP, ouvrez **Install ezNTFS** et suivez les instructions. L’assistant vérifie la présence de macFUSE 5.5.0. Si nécessaire, il télécharge, vérifie et ouvre le programme d’installation officiel. Suivez les demandes d’autorisation ou de redémarrage de macOS. [Guide d’installation pour Mac Intel (anglais)](../INSTALL-INTEL.md)

Si un composant manque, cliquez sur **Installer ou réparer les dépendances**.

<img src="../../website/assets/guide/setup-fr.webp" width="510" alt="L’installation d’ezNTFS affiche les composants manquants et le bouton « Installer ou réparer les dépendances »">

Si vous utilisez macFUSE pour la première fois sur un Mac à puce Apple, suivez [les instructions officielles de macFUSE pour activer les extensions de noyau tierces](https://github.com/macfuse/macfuse/wiki/Getting-Started#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs). Gardez Gatekeeper activé pendant l’installation d’ezNTFS et suivez les demandes de macOS concernant l’autorisation administrateur, l’extension et l’accès complet au disque pour le service de montage.

Si vous utilisez le PKG seul, installez macFUSE 5.5.0 si nécessaire, puis ouvrez le PKG et autorisez l’installation. Si le téléchargement automatique échoue, installez macFUSE manuellement avant de rouvrir Install ezNTFS. [Version officielle de macFUSE](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

Une fois l’installation terminée, ouvrez ezNTFS et suivez les indications de Vérification de l’environnement pour les autorisations ou composants manquants. Connectez le disque NTFS, choisissez **Monter en lecture et écriture**, puis ouvrez-le dans le Finder quand il est accessible en lecture et écriture.

Si vous passez d’une version 0.5.x à cette version, utilisez l’installateur complet de la version 1.0.1 pour mettre à jour tous les composants. macOS peut vous demander d’accorder de nouveau l’accès complet au disque à Service.app en raison de la nouvelle identité de signature du service de montage. Suivez [les étapes d’autorisation (en anglais)](../PRIVACY.md#add-the-mount-service-to-full-disk-access).

### Installer avec Homebrew

Utilisez ces commandes pour obtenir l’assistant officiel.

```sh
brew tap ixiehao/ezntfs https://github.com/ixiehao/ezNTFS.git
brew install --cask ixiehao/ezntfs/ezntfs-setup
open -a "Install ezNTFS"
```

Homebrew choisit le ZIP signé correspondant à votre Mac et vérifie son empreinte SHA-256. Suivez l’assistant pour installer macFUSE et ezNTFS et accorder les autorisations de macOS. Après une mise à jour du cask, rouvrez l’assistant. La désinstallation du cask supprime uniquement l’assistant.

## Utiliser ezNTFS

- Pour copier ou enregistrer des fichiers du Mac sur le disque, choisissez **Monter en lecture et écriture**, puis ouvrez-le dans le Finder. Si un autre pilote NTFS utilise le disque, démontez-le au préalable.
- Si vous branchez régulièrement le même disque, activez **Monter à la connexion** et **Monter ce disque automatiquement** dans **Réglages**. Vous pouvez monter manuellement les disques sans identifiant stable.

  <img src="../../website/assets/guide/auto-mount-fr.webp" width="330" alt="Réglages d’ezNTFS avec les deux options de montage automatique activées pour un disque de démonstration">

- **Copier et vérifier** traite les fichiers ordinaires et les dossiers, y compris vides. Les dates et les attributs étendus dépendent du pilote. Les permissions macOS complètes, les liens physiques et les fichiers spéciaux ne sont pas pris en charge.

  <img src="../../website/assets/guide/copy-fr.webp" width="550" alt="Disque accessible en lecture et écriture, commandes du Finder et de copie, et résultat de vérification">

- La taille de bloc est réglable à 1, 4 (par défaut) ou 8 MiB. Fermez les fichiers, éjectez le disque en toute sécurité puis reconnectez-le pour appliquer le réglage.
- Avant de débrancher le disque, fermez les fichiers et choisissez **Éjecter en toute sécurité**. Tous les volumes du disque sont éjectés. Si le disque est utilisé, fermez les fenêtres ou applications concernées et réessayez.

La fermeture de la fenêtre laisse ezNTFS dans la barre des menus. Choisissez **Ouvrir ezNTFS** pour rouvrir la fenêtre.

<details>
<summary>Mesures d’écriture de gros fichiers</summary>

Lors de tests d’ezNTFS 0.5.6 Build 43 sur un Mac à puce Apple, un disque dur Seagate de 4 To a atteint environ 101 Mo/s en écriture (médiane de trois essais). Un SSD externe a atteint 320 Mo/s sur un essai. Chaque mesure porte sur l’écriture d’un nouveau fichier de 4 Gio et inclut la synchronisation finale. Le débit dépend du disque et de la charge.

[Résumé des vérifications (en chinois)](../QA.md#056-build-43-大文件写入)

</details>

## Langues de l’application

La version 1.0.1 pour Mac avec puce Apple et Mac Intel est disponible en anglais, chinois simplifié, chinois traditionnel, français, russe, espagnol, japonais et coréen. L’application suit la langue du système par défaut. Le menu **Langue** permet de la changer.

## Aide et développement

Si macOS bloque l’accès au disque, choisissez **Ouvrir l’accès complet au disque** dans ezNTFS. Si Service.app est absent de la liste, cliquez sur **+**, appuyez sur **Command + Shift + G** (⇧⌘G) et saisissez `/Library/Application Support/ezNTFS/Service.app`. Ajoutez Service.app et activez son autorisation. Revenez dans Vérification de l’environnement et cliquez sur **Vérifier à nouveau**. Si le montage avait échoué, cliquez sur **Réessayer le montage**. Vous pouvez réparer les dépendances depuis la **Vérification de l’environnement** et rechercher une nouvelle version depuis **Aide → Rechercher des mises à jour**. [Confidentialité et autorisations](../PRIVACY.md) · [Signaler un problème](https://github.com/ixiehao/ezNTFS/issues)

[Documentation de développement](../README.md) · [Contribuer](../CONTRIBUTING.md) · [Licence MIT](../../LICENSE) · [Composants tiers](../THIRD_PARTY.md)

## Autres applications du même développeur

[Soutenir le développement sur Afdian](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/"><img src="../../website/assets/apps/singyourwayup-card-en.webp" width="660" alt="Sing Your Way Up — une application Mac gratuite pour apprendre une chanson ligne par ligne : importez votre audio et vos paroles, puis répétez, ralentissez et transposez chaque ligne."></a></p>

- [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/) — Apprenez une chanson ligne par ligne : répétez, ralentissez et transposez votre propre audio et vos paroles. Nécessite une puce Apple et macOS 14 ou version ultérieure.
- [ShotMap](https://ixiehao.github.io/ShotMap/fr/) — Créez une planche-contact pour retrouver vos séquences vidéo.
- [LumaView](https://ixiehao.github.io/LumaView/fr/) — Parcourez les photos et les images d’un dossier sur votre Mac.
- [MP4Flow](https://ixiehao.github.io/MP4Flow/fr/) — Convertissez, découpez et assemblez vos vidéos sur Mac.
- [Any2WebP](https://ixiehao.github.io/Any2WebP/) — Convertissez des images et des clips en WebP ou GIF par lot.
- [Video Locator](https://ixiehao.github.io/VideoLocator/) — Recherchez une scène dans vos vidéos locales et accédez-y directement.
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/) — Lisez en japonais avec les furigana et la lecture audio sur Mac.
