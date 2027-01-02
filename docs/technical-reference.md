# Overlord Forever

Addon **World of Warcraft Forever** pour la capture de zones sur les fronts du monde ouvert : synchronisation entre joueurs, carte, classement et domination hebdomadaire.

| | |
|---|---|
| **Auteur** | Troma |
| **Licence** | All Rights Reserved |
| **Version** | [Dernière release](https://github.com/leliondoc/overlord-forever-addon/releases/latest) |
| **Jeu** | WoW Forever (`## Interface: 16001`) |
| **CurseForge** | https://www.curseforge.com/wow/addons/overlord-forever |
| **Dépôt** | https://github.com/leliondoc/overlord-forever-addon |
| **Retail** | [Overlord](https://www.curseforge.com/wow/addons/overlord) |

## Installation

**WowUp (les deux éditions) :** sélectionner le client **Forever**, ouvrir **Get Addons → Install from URL**, puis coller **https://github.com/leliondoc/overlord-forever-addon**. WowUp pourra suivre les releases GitHub pour les mises à jour. Utiliser WowUp 2.24.0 ou plus récent et vérifier que le jeu est reconnu comme Forever.

**CurseForge :** installer via [la page du projet](https://www.curseforge.com/wow/addons/overlord-forever) ou l'application CurseForge. La présence sur GitHub n'inscrit pas automatiquement le projet dans la recherche WowUp Hub.

**Overlord Retail :** utiliser le dépôt public [overlord-releases](https://github.com/leliondoc/overlord-releases), avec le client Retail sélectionné dans WowUp.

**Manuel :** cloner ou télécharger ce dépôt, placer le dossier `Overlord` dans `World of Warcraft\_classic_beta_\Interface\AddOns\`, puis redémarrer WoW.

### Bêta : captures et réglages perdus à la reconnexion

La bêta Forever peut écrire `OverlordDB` dans `WTF`, sans le relire au prochain
`/reload`, changement de personnage ou redémarrage. Les captures et les drapeaux
des pop-up sont alors remplacés par un état neuf. Attendre après la connexion
ne répare pas cette lecture. Voir le [repro sur le forum Blizzard](https://eu.forums.blizzard.com/en/wow/t/addon-savedvariables-never-load-on-160169893/629799).

La synchronisation communautaire récupère automatiquement les classements auprès
des joueurs encore connectés, y compris après un chargement vide. Depuis 1.0.6,
elle essaie rapidement plusieurs pairs si le premier est également vide. Cela
ne remplace pas une sauvegarde persistante : si tous les joueurs perdent leur
état au redémarrage, aucun message d'addon ne peut reconstruire seul les scores.
La version CurseForge ne contient aucune sauvegarde personnelle.

Quand aucune sauvegarde n'a été chargée au login, Overlord ne relance pas
automatiquement les annonces de bienvenue : il ne peut pas savoir si elles
ont déjà été vues. Le guide reste
accessible par `/ov guide` ou le panneau. Ce comportement est inclus pour tous
les joueurs et ne nécessite aucun pont local.

La position déplacée du panneau principal utilise aussi le cache de placement
natif de WoW, par personnage. Le cadre est créé avant la connexion pour récupérer
ce placement lorsque les SavedVariables de l'addon sont absentes. Les positions
sauvegardées dans `OverlordDB` restent prioritaires lorsqu'elles sont présentes.
`/ov resetpos` réinitialise les deux mémorisations du panneau.

### Distinguer un chargement lent, un reset et une perte

Le classement peut se remplir progressivement au login pendant le rattrapage
par les pairs. Un tableau initialement vide ne prouve pas une perte sur disque.
`/ov persistence` affiche si une sauvegarde était présente avant l’initialisation,
les epochs de campagne au login et après initialisation, ainsi que les totaux
actifs et de la dernière archive.

Un reset hebdomadaire ouvre normalement un nouveau classement. La semaine terminée
n’est gardée dans le jeu que par l’historique compact (top 100) ; depuis 1.8.0 aucune
copie complète n’est plus conservée (elle occupait toute la mémoire d’un classement
pendant sept jours), l’historique complet étant archivé hors du jeu.

## Fronts de guerre

Overlord Forever gère onze fronts avec leurs zones de capture, prérequis et capitales de faction :

- **Hautes-terres d'Arathi** (`arathi`), deux routes entre le Refuge de l'Ornière et Trépas-d'Orgrim (redessinées en 2.9.0)
- **Loch Modan** (`loch_modan`)
- **Durotar** (`durotar`)
- **Orneval / Ashenvale** (`ashenvale`)
- **Forêt d'Elwynn** (`elwynn`), parcours rétabli du front Retail
- **Carmines / Comté-du-Lac** (`redridge`), parcours autour du lac Placide
- **Contreforts de Hautebrande** (`hillsbrad`), deux routes autour de la colline de Darrow entre Austrivage et Moulin-de-Tarren
- **Tanaris** (`tanaris`), deux routes autour du désert Abysséen entre la crique des Gréements (Alliance, côte est) et la vallée des Chardonniers (Horde, ouest)
- **Rives Claires** (`riverglades`), deux routes entre Farholde (Alliance, sud) et Rog'mar (Horde, centre)
- **Dun Morogh** (`dun_morogh`, 3.0.0), deux routes entre le pied de la rampe de Forgefer (Alliance) et le lac du Lit d'Helm (Horde)
- **Clairières de Tirisfal** (`tirisfal`, 3.0.0), deux routes entre l'avant-poste des Croisés (Alliance) et les ruines de Lordaeron (Horde)

- **Sombrivage** (`darkshore`), **Les Serres-Rocheuses** (`stonetalon`) et **Les Tarides** (`barrens`), 3.0.0, dix points chacun

**Le front mouvant (3.0.0, `Campaign.lua`).** Un front est ouvert sur chaque continent, le même pour tout le monde. Royaumes de l'Est : Tirisfal, Hautebrande, Arathi, puis un embranchement (3.0.1) où Loch Modan et Rives Claires s'ouvrent ensemble, l'un vers Dun Morogh et Forgefer, l'autre vers les Carmines, Elwynn et Hurlevent ; le premier des deux qui est gagné décide de la route. Kalimdor (Durotar, Les Tarides, Les Serres-Rocheuses, Orneval, Sombrivage). Gagner le front ouvert avance la ligne d'un front vers la ville ennemie ; chaque front repart de zéro à chaque ouverture. Le reset hebdomadaire ramène chaque ligne à son front du milieu (Arathi et Les Serres-Rocheuses). La semaine de la mise à jour (numéro 364), la 3.0.1 reprend le registre de la 3.0.0 et part de Rives Claires, comme elle (`Adopt`).

- La seule donnée partagée est un petit registre par continent (le dernier pas de la ligne). Les registres se fusionnent par un ordre strict : tout ordre d'arrivée donne le même état. Le front ouvert, la ville assiégée, les tenants et la barre de domination se calculent à partir du registre, de l'heure du serveur et de la semaine.
- Le registre voyage dans les messages existants (capture, présence, demande et réponse de carte, victoire). Rien de reçu n'est refusé parce que ce client croit un autre front ouvert.
- La capitale ennemie peut être attaquée 60 minutes après l'ouverture du front. Sa prise est le pas.
- Après le dernier front d'une ligne, la capitale ennemie est assiégée 60 minutes au plus. La mort de son chef est un pas de la ligne, fait par les clients qui l'ont vue : elle arrête le siège, ramène la ligne au front du milieu, est annoncée à tous et créditée à toutes les guildes vues à l'assaut. Si la ville tient l'heure, l'horloge du serveur suffit : le front recule d'un cran, et la victoire suivante porte cette issue dans son histoire.
- Sur un front fermé, rien ne commence : ni capture, ni siège, ni victoire.
- Les victoires honorables, les Guild Keeps, tous les avant-postes, l'arène des Gurubashi et le tableau des chefs de ville ne changent pas.
- **Les morts poussent le front (3.0.1, `FrontPush.lua`).** Sur la carte d'un front ouvert, chaque ennemi tué ajoute un à son camp sur la route la plus proche, chaque allié tué retire un. À 30 d'avance, le prochain point de la route tombe, sans personne dessus. Chaque joueur n'écrit que ses propres coups fatals et ses propres morts ; les compteurs se fusionnent par maximum, et la chute du point est une capture ordinaire.
- Les versions antérieures à la 3.0.1 n'échangent plus les captures, les victoires de front ni la campagne avec elle.

**Une seule carte pour les deux factions.** Deux liens portent les captures d'une faction à l'autre : un ami Battle.net de l'autre faction, et un groupe ou raid qui réunit les deux factions. Le chuchotement ne traverse pas les factions. Dans un tel groupe, une capture de notre faction est dite une fois ; une capture de l'autre faction est ensuite répétée à la nôtre par quelques membres. Un membre dont la carte diffère demande au groupe les fronts qui diffèrent, et seulement eux. Sans aucun de ces liens, chaque faction garde sa propre carte ; `/ov network` le signale.

Le panneau principal permet de basculer entre les fronts disponibles. Les pins et la logique de capture s'adaptent à la carte où vous vous trouvez.


## Fonctionnalités

### Capture et contrôle de zones

- Points de capture en open world avec timer de maintien, contestation et prérequis entre zones.
- Indicateur HUD de zone active (`/ov where`).
- Section **Zone active** dans le panneau (visible uniquement lorsqu'une capture est en cours).

### Synchronisation multi-joueurs

- État partagé entre joueurs de la même région NA/EU (canal addon, groupe/raid et relais Battle.net ; la guilde, à très bas débit, quand le canal ne marche pas : `SyncGuild.lua`).
- Les communautés ne sont pas utilisées. Les captures, fortins, avant-postes, classements et historiques passent par ces passerelles, y compris entre factions via Battle.net.
- Le relais conserve l'auteur initial, élimine les doublons et limite les trajets à trois relais. Son budget partagé est de 1 Ko/s, réserve de 500 octets comprise, avec 128 messages en attente au maximum. Les grosses données sont fragmentées.
- Ponts Battle.net : jusqu'à 40 amis sont pris en compte. Les amis de l'autre faction entendus récemment sous Overlord servent de ponts (cinq au plus par message), les autres reçoivent des copies à tour de rôle, et la présence de chacun (huit amis sondés toutes les deux minutes, à tour de rôle) permet de se retrouver en quelques minutes (une dizaine au plus avec 40 amis silencieux). Quand une faction compte de nombreux ponts, seule une petite partie d'entre eux fait traverser le trafic de routine ; l'auteur d'un message et les événements terminaux (captures, victoires) traversent toujours.
- Voie de guilde (seulement quand le canal ne marche pas : refusé par le serveur, pas rejoint depuis une minute, ou personne d'entendu depuis 5 min malgré nos envois) : un fait n'y est dit qu'une fois, après une courte attente qui suit l'écho mesuré, et rien n'y répond. Un siège y est annoncé au début et à la fin, sans ses ticks (abandonné avant que son début parte, il n'y est pas dit du tout) : son minuteur suit l'horloge de la vague, sur le front ou ailleurs, un joueur de notre camp qui le suit le garde jusqu'à sa fin prévue + 15 s, et une capture alliée dite là par son auteur clôt une vague locale. Elle lui compte aussitôt quand son début et sa fin ont été dits là par lui, à 45 s d'écart au moins ; sinon elle lui compte par les pages de classement. La date la plus tardive d'une capture est toujours dite, pour que toutes les cartes convergent. Une diffusion ne voyage jamais en chuchotement : reçue ainsi, elle n'est jamais répétée dans la guilde.
- Liste des membres du canal (même condition que la voie de guilde, `SyncDirectory.lua`) : la liste des membres du canal reste lisible quand le serveur refuse les messages d'addon. Elle est relue toutes les 10 min ; après une connexion, le jeu ne la charge qu'en sélectionnant un instant une autre entrée de la liste des canaux (le canal du groupe, sinon un autre canal : personnalisé avant un canal mondial ; le jeu peut aussi mettre notre canal en veille pour une session, l'annuaire attend alors qu'il revienne), jamais pendant que la fenêtre des canaux est ouverte, en combat ou en instance. Tant que moins de six joueurs nous répondent, un joueur de la liste reçoit notre présence par chuchotement environ une fois par minute ; une version 2.2.0 ou plus récente y répond par la sienne (une fois toutes les 150 s par joueur, ou dès qu'il revient d'un /reload ou d'une reconnexion ; 6 réponses par minute au plus, jamais à une présence relayée, diffusée ou entendue dans la guilde), une version plus ancienne non. Un tour de classement et un tour de carte de notre camp sur deux vont alors à l'un de ces partenaires (des joueurs que l'on a salués soi-même), quelle que soit sa guilde. Les tours de classement se rapprochent tant qu'un partenaire peut prendre l'un des prochains tours (toutes les 20 à 40 s au lieu de 45 à 105 s ; pas un partenaire mis de côté après un tour resté sans réponse) ; les tours de carte gardent leur rythme, notre présence partant juste avant chez un joueur de la liste dont on a des nouvelles (un partenaire, ou un joueur qui nous a salués) pour qu'une carte identique revienne sans ses pages. Une route ouverte par une présence envoyée ne compte comme voisin qu'une fois que ce joueur a répondu. Un tour de rattrapage reste adressé à un seul partenaire.
- La chaîne (même condition, `SyncDirectory.lua`) : les nouvelles vivantes (captures, fins de siège, débuts et relâches de siège, forteresses et avant-postes en cours, nouvelles de carte, victoires, événements généraux, appels de faction) passent de main en main par chuchotement entre les joueurs de la liste qui nous ont salués en 2.2.0 ou plus récent. L'auteur chuchote la nouvelle à 10-12 de ces contacts, chacun la repasse à quelques-uns des siens au hasard (moins à chaque saut, selon la taille de la liste ; quatre noms au plus sur le trajet, comme tout relais), jamais à ceux déjà sur le trajet. Un même fait n'est repassé qu'une fois ; une relâche ne suit que les mains qui ont passé son début. Une copie entendue dans la guilde ou le groupe n'est repassée que par deux d'entre eux environ. Une copie chuchotée par un inconnu (pas un contact) n'est pas repassée. Plafonds : 0,75 chuchotement par seconde (réserve de 30), 8 copies par minute venues d'un même contact, 30 par minute en tout. Une capture de l'autre faction reçue d'un ami Battle.net trop loin de son auteur pour être repassée est redite par nous comme nouvelle de carte. Une nouvelle de carte d'un auteur dont on n'a jamais entendu la présence est acceptée quand un contact à jour l'a chuchotée le long de la chaîne ; elle n'est repassée que par qui connaît son auteur à jour, ou l'a reçue ainsi d'un contact. Un siège appris par la chaîne n'a pas de ticks : sans nouvelle de son issue une fois sa capture possible, plus 10 à 40 s, un partenaire est interrogé sur sa carte (une fois par siège, au plus une fois par 30 s). Rien de tout cela tant que le canal transporte, ni en instance.
- Le total de kills (K) : notre propre total part de première main à six contacts, au plus une fois par 30 s, jamais sur la réserve gardée aux captures ; personne ne le repasse (un K relayé n'est jamais crédité), le reste du classement suit par les pages.
- Présence : elle porte aussi notre marque Layers OL (`~s`, lue comme un SH quand la présence vient de son auteur) ; sans le canal, l'infobulle du layer montre ainsi les joueurs avec qui on échange, en plus du groupe et des amis Battle.net.
- Layers OL (2.7.0, `Core.lua`, `Overlord.Shard`) : depuis le correctif 1.60.1, le layer ne se lit plus dans les GUID. Chaque client tire une marque = étiquette × 1000 + numéro (étiquette 100 à 999999 tirée au hasard, numéro 0 ou 1 à 999 lu dans l'étiquette — étiquette modulo 999, plus 1, ou le suivant libre si une autre étiquette entendue le porte : deux joueurs qui prennent la même étiquette affichent le même code sans s'être parlé), qui tient dans tous les champs de layer existants (SH, `~s`, ZS, mines, ZD) : aucun format ne change. Deux marques fusionnent quand un joueur que le jeu nous montre (barre de nom, cible, survol, membre du groupe à portée) dit la sienne au moins 6 s après être entré en vue ; seule sa propre parole compte, datée du moment où il l'a dite. Même étiquette = même layer, prouvé ; deux étiquettes différentes ne prouvent rien. Une alerte de capture affiche la marque portée par la ligne de la capture elle-même (« (le tien) » quand c'est notre layer), jamais une recherche par nom ; pendant sa propre capture, la marque du capteur ne change pas (60 s après chaque ligne). La marque est abandonnée à un écran de chargement, à UNIT_PHASE, à l'entrée dans un groupe et au changement de front. Rejoindre le layer d'une capture ou d'une bataille (2.10.0, `LayerGate.lua`, `CallAnswer.lua`) : une invitation de groupe ordinaire par un allié qui y est, puis le jeu déplace lui-même le joueur. Un allié qui ne peut pas inviter (simple membre d'un groupe) transmet la demande (`F:`) à son chef, ou à un assistant qui a Overlord si le chef ne l'a pas. Pour une bataille ou un ennemi, seulement si le chef est à l'écran ou sur la même carte. Le demandeur l'apprend (`R:l:`, 2.10.1) quand le destinataire a Overlord et que le chef est proche ; le destinataire décide d'un clic.
- Outils (2.11.0, `ToolsUI.lua`) et Vos batailles (`BattleReport.lua`, `BattleReportUI.lua`) : deux panneaux accrochés au panneau principal, sans aucun message réseau. Le compte rendu est local, par personnage (dix batailles au plus, `OverlordCharDB.battles`), fait de ce que ce client a vu ou entendu. Les ennemis marqués par le joueur (20 au plus, `OverlordCharDB.enemyMarks`) ne sont envoyés à personne.
- Guildes ennemies (3.0.0, `GuildKills.lua`, `GuildKillsUI.lua`) : troisième onglet de la fenêtre de guilde, ouvert aussi sans guilde, sans aucun message réseau. Nos propres coups fatals en monde ouvert, comptés par guilde ennemie (total, semaine, date du dernier) et par personnage (`OverlordCharDB.guildKills`, 200 guildes au plus). La guilde se lit sur la victime encore visible, sinon dans le classement ; inconnue, le coup fatal est compté à part et rejoint sa guilde si elle est connue dans les 15 minutes (40 noms retenus au plus). Les assistances ne sont pas comptées : le jeu ne nomme pas leur victime. La page d'accueil de la fenêtre (onglet Forteresse, sans guilde aussi) en montre la forme courte : la guilde suivie, puis les plus tuées de la semaine, cinq lignes en tout.
- Rejoindre un layer (2.11.0) : l'invitation d'un allié à qui l'on vient de demander est acceptée automatiquement, jamais quand elle coûterait une file d'attente. L'option « Ouvrir mon raid aux demandes de layer » (`joinRaid`, désactivée par défaut) invite sans clic les alliés de passage, 10 à la fois au plus.
- Rejoindre un combat (2.12.0) : dans l'activité récente, chaque combat de 10 victoires honorables ou plus a un bouton (la fenêtre Layers en liste quatre au plus). Il demande une invitation à un allié entendu sur place dans les dernières minutes ; aucun message ne part sans clic.
- Appel à l'aide (2.12.0, `HelpCall.lua`, `HelpAlert.lua`) : un clic prévient les joueurs Overlord de sa faction qui sont dans la même zone (message `CH`, une trentaine d'octets, jamais vers l'autre faction). Un appel toutes les cinq minutes par joueur, une fenêtre par minute au plus chez celui qui le lit, coupé en instance. Personne ne répond sans cliquer.
- Groupes planifiés (2.11.0, `GroupFinder.lua`) : l'heure de départ voyage dans les indicateurs de l'annonce ; les versions antérieures ignorent l'annonce jusqu'au départ. Une réservation coûte un chuchotement et une réponse.
- Capteur repéré (`CaptorSpot.lua`) : un capteur ennemi d'un point du front où l'on se trouve est suivi par son nom pendant 135 s après sa dernière ligne (24 au plus) ; quand le jeu le montre, sa bannière de faction s'affiche près de sa barre de vie et une ligne de chat le signale (une fois par capteur toutes les 180 s). Aucun trafic réseau ; rien en instance.
- Ruleset de la session (`RealmPools.lua`, 2.7.0) : les règles du royaume sont relues après la connexion (entrée dans le monde, puis toutes les 5 s environ pendant la première minute, et à 90 s, 2, 3 et 5 min). Une lecture complète qui nomme un autre ruleset, vue deux fois de suite à au moins 3 s d'écart (une relecture est faite 3,5 s après la première ; 30 s pour une lecture « Normal » que le nom du royaume ne confirme pas, car le jeu répond aussi « aucune règle » avant de connaître les siennes ; rien n'est lu en instance), met Overlord en pause pour la session (tout s'arrête comme en instance) et demande un /reload ; `/ov network` l'indique.
- Tous les participants doivent avoir cette version et un chemin de communication entre eux. La découverte périodique permet le rattrapage ; une file saturée ou un paquet expiré peut retarder la synchronisation. Les auteurs antérieurs sont attestés par le relais, pas authentifiés directement par Blizzard. Les contrôles de campagne et de validité des données restent actifs.
- Noms Forever en deux parties acceptés dans la sync et les whispers.
- Commande `/ov sync` pour demander un rattrapage manuel.

Le canal utilisé par cette version Forever est `OverlordF` sur le ruleset PvP, `OverlordFE` (Normal), `OverlordFRP` (RP), `OverlordFRPP` (Roleplay PvP) et `OverlordFHC` (Hardcore) ailleurs. Le classement se
réconcilie aussi à la connexion par échanges ciblés entre pairs : kills,
captures, races et métadonnées de guilde, puis retour des données fusionnées.
Ces échanges passent par les mêmes bridges que les événements en direct, sans
communauté. Les gros rattrapages réessaient les lignes refusées par une file
pleine et disposent d'un délai adapté au débit du relais. Les kills en gros
événement et les messages supplémentaires des envois communautaires (autres
fronts, bonus, stocks) empruntent également ce réseau.

### Carte et minimap

- Overlays sur la carte du monde et la minimap (opacité réglable dans les options).
- Chemin vers l'objectif suivant (optionnel).
- Marqueurs pour zones, fortins, avant-postes et événements liés.

### Panneau principal

- **Activité récente** des fronts sur les cinq dernières minutes.
- Liste des **zones de contrôle** dans le volet latéral (grille deux colonnes, tooltips, icônes carte).
- Barre de **domination hebdomadaire** : une victoire de front de la semaine vaut 1 % pour son camp.
- Barre des **victoires honorables du front ouvert** (`KillBar.lua`, 3.0.0 : un compte par continent, remis à zéro quand son front se déplace), sous la barre de domination. Elle suit le continent du joueur, ou sa capitale assiégée. Affichage seul : elle ne change ni les captures ni les classements.
- Compteur de forces alliées / ennemies sur le front.
- **Guilde d'un point** (2.12.0) : la guilde qui a pris un point de front voyage avec sa capture ; les infobulles du panneau et de la carte la nomment.
- Classement des contributeurs (captures, éliminations).
- **Groupes JcJ** : recherche de groupe du monde ouvert. Un chef publie son groupe (objectif, lieu, taille, niveau minimum), les joueurs Overlord de sa faction le voient et s'inscrivent d'un clic ; le chef invite, automatiquement ou après validation. Les annonces passent par le canal de faction sous un préfixe à part, jamais par le relais ni Battle.net. Coupé en instance.

### Ressources et stratégie

- **Mines de platine**, renforts et barricades selon le front.
- Économie locale liée à la progression de capture.

### Guild Keep

- Cinq fortins de guilde, à l'écart des villages de quêtes : Camp Aparaje (Serres-Rocheuses), Donjon de Menethil (Les Paluns), Forteresse d'Angor (Terres Ingrates), Bastion de la Savane (Les Tarides) et Fort des Prairies (Mulgore).
- Ouverts à toute heure : un membre de la guilde tient le carré 10 minutes ; seule la faction adverse peut le contester ou le prendre. Le fortin reste à sa guilde jusqu'à une prise ennemie ou le reset hebdomadaire.

### Autres systèmes

- **Victoires honorables Blizzard (VH)** en monde ouvert, à tous les niveaux : une hausse du compteur officiel donne exactement autant de crédits. Exception (3.0.2) : rien de ce qui est tué dans l'Arène de Gurubashi (fosse et gradins, `Combat:InGurubashiArena`) ne compte, ni VH ni coup fatal ni prime ; ces VH sont aussi retirées du classement de tous les temps (`OverlordCharDB.arenaHK`). Exception (2.10.1) : ailleurs en JcJ libre, une victime de notre propre faction tuée par notre groupe ne compte pas. Les coups fatals et les cibles supposées à la mort ne donnent aucun crédit supplémentaire. Un front ouvert ajoute seulement du platine. Les instances (BG, arènes, donjons et raids) sont exclues.
- Le classement affiche jusqu’à **5 000 joueurs connus**. Les clients à jour échangent jusqu’à 5 000 joueurs par pages reprenables, kills et captures à partir de la version 1.8.0, races à partir de la 1.8.1 (la 1.8.0 ne connaît pas la race Skyborne). Le tri, la préparation du transfert et les envois sont répartis dans le temps ; seules les lignes visibles sont dessinées.
- Les totaux reçus par synchronisation sont acceptés jusqu’à **5 000 VH par joueur et par campagne**, incluses. Au-delà, le total reçu est refusé. Les clients antérieurs à 1.0.13 refusent encore les totaux supérieurs à 1 000 ; tous les participants doivent mettre à jour pour partager ces scores. Le compteur local de VH continue de progresser indépendamment de ce seuil réseau.
- Une fois affiché, le dernier tableau est conservé en mémoire et dans `OverlordDB`. À la prochaine connexion, ce cache borné apparaît immédiatement, avec la flèche verte de synchronisation dans l’en-tête, pendant la préparation des données locales. Il ne déclenche aucun transfert et ne remplace jamais les scores ; les mises à jour réseau continuent en arrière-plan. Une autre campagne, un autre pool ou un format incompatible invalide ce cache. Il ne peut pas survivre au défaut de chargement de toutes les SavedVariables décrit plus haut.
- Au centre de l’en-tête du classement, une flèche verte glisse doucement tant que des données arrivent encore ; elle devient une coche verte quand une comparaison complète avec un voisin n’a presque rien trouvé de manquant (3 lignes ou 1 % du classement au plus). La coche pulse quand des victoires arrivent en direct. Ce badge lit seulement l’état local et n’envoie rien.
- Le réseau de relais bêta partage un budget estimé de 1 000 octets/s et une file de 128 messages. Le rattrapage adressé dispose de 16 places protégées et d’une part de service de 300 octets/s, afin de progresser même avec du trafic courant. Les envois inutilisés laissent leur débit disponible aux autres messages. Les pages restent vérifiées et soumises aux filtres de scores existants ; `/ov relay` affiche leur progression et les copies de présence évitées ; `/ov network` en donne le résumé et les ponts.
- Les totaux de guilde additionnent les VH de tous les membres connus, même hors du classement affiché, avec dédoublonnage des identités. Ce ne sont pas des victimes uniques. Une guilde temporairement indisponible au chargement ne supprime plus le rattachement connu.
- Le volet latéral **Prochain objectif** remplace le bandeau flottant : vignette du front actuel et nom du prochain point à capturer. Le repère automatique sur la carte et les minuteurs de capture restent disponibles. Avec l'option « Prochain objectif flottant », la petite fenêtre au milieu de l'écran montre aussi le minuteur et la barre pendant la capture d'une zone.
- Depuis la 2.1.0, chaque région suit son reset hebdomadaire : Amériques mardi 15:00 UTC, Europe mercredi 04:00 UTC, Corée et Taïwan mercredi 23:00 UTC (une autre région : le reset lu dans le client). Pendant la bêta, tous les comptes utilisaient la même semaine américaine (mardi 08:00 UTC, ancre commune de l’addon). Aucun reset EU le mercredi. Une sauvegarde absente au login ne déclenche plus de faux reset hebdomadaire.
- **Avant-postes** sur les neuf fronts (Hautebrande : Vigie de Lordaeron, à la tour de la Pointe du Midi), plus **Savix Chapel** dans la forêt des Pins-Argentés (61,8 / 64,4), **Aeythyr Lodge** aux Maleterres de l'Est (52,1 / 18,4), **Lesi's Bear Cave** à Sombrivage (43,4 / 45,8) et **Anad'Ora Moonwell** à Féralas (58,1 / 44,9), près de l'entrée de Hache-Tripes, capturables en permanence.
- **Forêts de bois** dans les Paluns (53,8 / 43,7) et en Orneval (33,6 / 63,6).
- Appel de faction pour alerter les alliés accessibles par les passerelles de synchronisation.
- **Réponses aux cors** (2.9.0, `CallAnswer.lua`, préfixe `OverlordCA`) : la ligne de chat d'un cor porte « J'arrive »
  (repère sur la carte, l'appelant est prévenu) et « Rejoindre » (invitation ordinaire du jeu, envoyée par le client de
  l'appelant) ; la ligne d'un assaut allié sur un fort ou un avant-poste porte « Rejoindre ». Chuchotements seulement,
  jamais relayés, rien en instance. Touches dans `Bindings.xml`, commandes `/ov horn`, `/ov coming`, `/ov join`.
- **Chefs de capitale** (3.0.0, `CityBosses.lua`) : la mort d'un chef est créditée à toutes les guildes vues au combat
  contre lui (liste de menace, cible du chef, compteur de dégâts du jeu hors combat), quelle que soit leur taille. L'objet
  partagé est un ensemble de noms complets par mort ; deux ensembles s'unissent, dans n'importe quel ordre. Chaque client
  du camp des vainqueurs dit les guildes que personne n'a encore dites (`BC`, à tour de rôle avec les victoires
  honorables). Rattrapage : une marque de cinq caractères dans la demande de carte (`SR`) pendant six heures, puis le
  tableau « F » de `SideBoards.lua`. Pendant un siège, la chute est annoncée tout de suite sans guilde, et la liste
  entière dans le chat 75 s après la mort. Un raid où personne n'a Overlord, et que personne d'équipé ne voit, reste
  invisible. Affichée dans la Salle de Guerre et dans le classement, à droite de l'arène de Gurubashi (bouton parchemin :
  guildes, puis derniers tombés). **VH à vie** (`LifetimeBoard.lua`) : le total du jeu, dit toutes les 6 h par chaque client, les 64
  premiers rattrapés d'abord. Le rattrapage de ces deux tableaux et l'arène passent en dernier sur le réseau : un délai d'une heure y est
  normal, une perte ne l'est pas. D'où, depuis l'audit du 2026-12-14 : 2 000 prises d'arène par
  semaine (plus que ce que la semaine peut produire), une page arrivée en retard est lue, un parcours coupé
  reprend où il s'est arrêté, et une ligne ancienne manquante est cherchée page par page, une fois par heure au plus. Deux
  morts d'un même chef à moins de 15 min comptent pour une (`SLOT`) ; 200 guildes par mort, 300 morts par semaine. Une prise d'arène
  dont le joueur a changé de guilde depuis est crue si le tableau d'un voisin la porte (`MOVED_GUILDS`).
- **Commandant** : rôle du chef de groupe sur un front, position sur la carte/minimap,
  badge de nameplate et libération du rôle à la mort ou à la perte du commandement.
  La communauté n'est pas requise ; les annonces passent aussi par les bridges Forever.
- **Contrats en or** : cibles ennemies connues, preuves de kill, approbation du
  signataire et préparation du règlement par courrier/COD. Les identités utilisent
  le prénom et le nom Forever, sans royaume. L'envoi du courrier reste manuel.
  Voir la [vérification des API et les limites de validation](forever-commandant-contracts.md).

### Langues

Interface traduite en **anglais**, **français**, **espagnol**, **allemand**, **russe**, **portugais brésilien** et **chinois simplifié**. Le guide Forever dans `GuideLocales.lua` décrit les neuf fronts, les layers et la synchronisation ; les chaînes ptBR et zhCN se trouvent dans leurs fichiers `Locales_*.lua`.

## Commandes

Alias : `/ov` et `/overlord`. Tapez **`/ov help`** en jeu pour la liste complète.

| Commande | Description |
|---|---|
| `/ov` | Liste les commandes |
| `/ov show` / `hide` / `toggle` | Affiche, cache ou bascule l'interface |
| `/ov map` / `map compact` / `map full` / `map circles` / `map off` | Affichage de la carte du monde : compact (par défaut, nom écrit dans le cercle), complet, cercles seuls ou masqué ; sans argument, passe au mode suivant (aussi le bouton Overlord dans le coin de la carte) |
| `/ov map war` | Mode campagne sur la carte (aussi dans les Outils) : allume ou éteint la table de la Salle de Guerre sur les cartes de Kalimdor et des Royaumes de l'Est ; éteint par défaut, les autres cartes gardent leur affichage |
| `/ov status` | État de toutes les zones du front |
| `/ov zones` | Zones disponibles avec coordonnées |
| `/ov where` | Bascule l'indicateur de zone |
| `/ov start <zone>` | Démarre la capture d'une zone |
| `/ov lb` | Classement |
| `/ov sync [Joueur]` | Demande une synchronisation |
| `/ov scale [0.8–1.2]` | Échelle du panneau |
| `/ov guide` | Guide visuel rapide |
| `/ov groups` | Recherche de groupe JcJ |
| `/ov guild` / `guild on` / `guild off` | Messages envoyés en guilde quand le canal ne marche pas : affiche leur état, les coupe ou les rétablit (ce que disent les autres reste lu) |

## Options

**Échap → Options → AddOns → Overlord** : échelle UI, opacité des overlays carte/minimap, notifications chat, waypoint automatique, affichage minimap, etc.

Carte du monde : quatre modes (compact par défaut, avec le nom écrit dans le cercle ; complet ; cercles seuls ; masqué), dans les options, le menu Filtres de la carte, le menu de suivi de la minicarte, le bouton Overlord dans le coin de la carte et `/ov map`.

## Releases

Les versions publiées sur CurseForge sont déclenchées par des **tags Git** (`X.Y.Z`, sans préfixe `v`) sur `main`. Le fichier `CHANGELOG.md` contient les notes de patch de la version en cours.

## Développement

Ce dépôt inclut des fichiers ignorés par le client WoW (`.github/`, `CHANGELOG.md`, `.pkgmeta`, etc.) : seuls les fichiers listés dans `Overlord.toc` sont chargés en jeu.

Positions de capture et références Classic : [audit des emplacements](forever-capture-locations.md).

### Transition du compteur PvP

Les scores déjà enregistrés sont conservés : les anciennes versions mélangeaient VH, coups fatals, bonus et certaines attributions supposées. Ils ne peuvent pas être recalculés exactement en VH faute de journal détaillé. Les nouveaux crédits suivent la règle 1 VH = 1 crédit ; tous les participants doivent mettre à jour pour appliquer la même règle. Le prochain reset US ouvrira une campagne entièrement comptée selon cette règle chez les clients à jour.

La bêta peut toujours omettre de charger les SavedVariables. Le correctif empêche un effacement supplémentaire au login mais ne permet pas à Lua de relire un fichier que le client n’a pas chargé. Le rattrapage réseau reste nécessaire dans ce cas.

Les guildes et factions déjà connues ne sont plus remplacées par les copies du classement envoyées par des tiers. Les changements de guilde et les départs doivent venir du personnage concerné ; ses déclarations corrigent les anciennes informations relayées, même si celles-ci portent une date plus récente. Un relais peut toujours renseigner une guilde inconnue. Une affiliation déjà erronée doit être corrigée par le personnage ou par une restauration locale vérifiée.

La monnaie fictive des mines s’appelle **platine** dans l’interface (avant la 2.0.4 : **coins**), y compris pour le bonus des fronts ouverts. Les contrats et dons en véritable or du jeu conservent leur libellé.

