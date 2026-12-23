# Politique de confidentialité d'Agate

*Dernière mise à jour : 23 décembre 2026* · [English version](PRIVACY.md)

Agate est une app de notes pour Mac et iPhone. Elle est pensée pour que vos notes restent à vous : elles vivent dans vos propres fichiers, et Agate n'a ni serveur, ni compte, ni outil de mesure d'audience.

## En bref

- **Nous ne collectons aucune donnée.** Agate ne nous envoie rien sur vous ni sur vos notes. Elle n'envoie une partie de vos notes à quelqu'un d'autre que dans un cas : quand vous posez une question dans le chat, à l'IA que vous avez connectée vous-même.
- **Aucun pistage, aucune publicité, aucune statistique.** Agate ne contient aucun code tiers de statistiques, de publicité ou de pistage.
- **Vos notes sont des fichiers qui vous appartiennent**, dans le dossier de votre choix : sur votre appareil ou dans votre iCloud Drive.

## Où sont vos notes

Vos notes, bases et pièces jointes sont des fichiers ordinaires (Markdown, JSON, images, PDF) dans le dossier que vous choisissez, appelé vault. Si ce dossier est dans iCloud Drive, Apple le stocke et le synchronise sous votre compte Apple, comme tout autre fichier d'iCloud Drive. La politique de confidentialité d'Apple s'applique à ce service. Nous n'y avons pas accès.

Agate garde aussi quelques éléments sur votre appareil uniquement, dans ses propres dossiers : un index de recherche du vault, les versions précédentes des notes pour leur historique, un cache d'images, vos conversations avec une IA et vos réglages. Ils ne quittent jamais votre appareil, sauf dans une sauvegarde que vous faites (sauvegarde iCloud ou sauvegarde du Mac).

## Chiffrement

Vous pouvez verrouiller une note, un fichier ou une base entière. Le contenu verrouillé est chiffré sur votre appareil en AES-256-GCM avant d'être écrit sur le disque. La clé du vault est gardée dans le trousseau de votre appareil, derrière Face ID, Touch ID ou votre code, et ne le quitte jamais. Une clé de secours de 24 mots vous est montrée une fois : gardez-la précieusement, car sans elle personne, nous compris, ne peut récupérer le contenu verrouillé sur un nouvel appareil.

Certaines informations restent lisibles pour que l'app puisse lister et trier vos notes : le titre et les propriétés d'une note verrouillée, et le nom, l'icône et la couleur d'une base verrouillée. Pour cacher aussi le titre et les propriétés d'une note, verrouillez sa base entière. Verrouiller une note enregistrée auparavant en clair n'efface pas ses anciennes copies (versions iCloud, Time Machine, instantanés). Les versions précédentes qu'Agate garde elle-même sur cet appareil pour l'historique de la note sont, elles, chiffrées avec elle.

Face ID et Touch ID sont gérés par le système d'Apple : Agate apprend seulement si vous avez été reconnu, jamais votre visage ni votre empreinte.

## Le chat avec une IA

Le chat est facultatif. Il ne répond qu'avec une IA que vous connectez : un service, avec votre propre clé API ; un modèle qui tourne sur votre ordinateur ; ou, sur Mac, une app comme Claude Code, avec votre propre compte. Agate n'a pas d'IA à elle et ne se place pas entre vous et l'une d'elles : vos questions vont directement de votre appareil à l'IA choisie, sans jamais passer par nous.

- **Ce qui est envoyé** : votre question, la conversation en cours, et ce que l'IA consulte dans votre vault pour répondre, comme les noms de vos bases, et le texte et les propriétés de notes. Une app comme Claude Code tourne dans le dossier de votre vault et lit elle-même ses fichiers. Avec un modèle sur votre ordinateur, rien ne va plus loin que cet ordinateur.
- **Ce qu'Agate ne lui donne pas** : le texte d'une note verrouillée, et tout ce que contient une base verrouillée, sauf son nom. Le titre et les propriétés d'une note verrouillée, qui restent lisibles, peuvent être envoyés.
- **Vos clés API** sont gardées dans le trousseau de votre appareil, et chacune n'est envoyée qu'à son service.
- **Ce que l'éditeur de l'IA fait** de ce qu'il reçoit dépend de ses propres conditions et de sa politique de confidentialité.
- **Pour tout couper** : Réglages › AI › Use AI. Le chat disparaît et rien n'est envoyé.

Sur Mac, Agate ne cherche les apps d'IA installées que si vous le lui demandez. Ce qu'elle trouve reste sur votre Mac, et Stop Finding l'oublie.

## Quand Agate se connecte à Internet

Agate fonctionne sans connexion. Elle ne se connecte que dans ces cas, et seulement aux sites concernés :

- **Partager une page web vers Agate** (extension de partage sur iPhone) : Agate télécharge la page partagée pour lire son titre, sa description et son image.
- **Les images du web dans vos notes**, si vous activez cette option dans les Réglages : Agate les télécharge depuis leurs sites et en garde une copie dans son cache.
- **Les liens que vous ouvrez** dans vos notes s'ouvrent dans votre navigateur.
- **Le chat avec une IA**, une fois un service connecté : Agate lui envoie vos questions, comme décrit plus haut, et lui demande la liste de ses modèles.

Ces sites et services reçoivent ce que tout navigateur envoie en chargeant une page, comme votre adresse IP. Leurs propres politiques de confidentialité s'appliquent.

## Rapports de plantage

Votre appareil peut transmettre à Agate des rapports de plantage et de blocage (MetricKit d'Apple). Agate les garde sur votre appareil uniquement. Vous pouvez les consulter, les partager vous-même ou les supprimer dans les Réglages. Si vous l'autorisez dans les réglages de votre appareil, Apple peut aussi partager des données de plantage anonymes avec les développeurs via l'App Store.

## Enfants

Agate ne collecte aucune donnée, enfants compris.

## Modifications

Si cette politique change, la nouvelle version sera publiée ici avec sa date.

## Contact

Pour toute question sur la confidentialité dans Agate : [agate@belfaida.com](mailto:agate@belfaida.com).
