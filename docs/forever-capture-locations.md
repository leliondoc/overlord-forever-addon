# Emplacements des captures Forever

Les coordonnées sont celles de Vanilla. Référence reproductible :
[Questie v10.0.0, classicNpcDB.lua](https://github.com/Questie/Questie/blob/v10.0.0/Database/Classic/classicNpcDB.lua).
Les positions de PNJ terrestres ci-dessous servent de points atteignables dans chaque cercle.
Les tests exécutent la détection réelle de capture à ces positions pour les deux familles d’identifiants de cartes.
Cela ne simule pas le relief ni les modifications propres au serveur Forever : un parcours en jeu reste nécessaire pour certifier tous les accès.

## Corrections

- Arathi : fort, crique, fermes, Refuge et Trépas replacés sur leurs positions Vanilla. Les trois noms propres aux objectifs Retail sont remplacés par des repères Classic.
- Durotar : flotte remplacée par la combe des Kolkar, rocher des Esprits par la vallée des Épreuves pour éviter le chemin étroit, capitale nord aux abords d’Orgrimmar.
- Orneval : retraite de Raynewood, Course de la nuit et camp Dent-Rouge recalés ; objectifs de lacs sur des positions de PNJ terrestres.
- Loch Modan : véritable sortie du col sud, vallée des Rois, sommet du barrage et rive est du Loch (au lieu du lac).
- Les cartes Vanilla sont préférées lorsque le client expose aussi les alias Retail.

Les identifiants, prérequis, rayons et scores ne changent pas. Les sauvegardes restaurent les états des objectifs, pas leurs coordonnées. Tous les joueurs doivent charger la même mise à jour ; un ancien client conserve ses anciens cercles jusqu’à mise à jour et rechargement.

## Références des 40 objectifs initiaux

| Objectif (ID historique) | Centre corrigé ou conservé (%) | Référence terrestre Classic : PNJ, position (%) |
| --- | --- | --- |
| `stromgarde` | 25.38, 58.36 | Stromgarde Defender (2584), 25.38 / 58.36 |
| `faldir` | 32.28, 81.38 | Shakes O'Breen (2610), 32.28 / 81.38 |
| `witherbark` | 62.00, 74.00 | Witherbark Headhunter (2556), 62.55 / 73.17 |
| `goshek` | 61.88, 57.33 | Hammerfall Peon (2618), 61.88 / 57.33 |
| `dabyrie` | 54.18, 38.09 | Marcel Dabyrie (4481), 54.18 / 38.09 |
| `refuge` | 45.83, 47.56 | Captain Nials (2700), 45.83 / 47.56 |
| `highperch` | 44.0, 79.4 | Viaduc de Thandol, extrémité nord (1.7.1, relevé en jeu) |
| `newstead` | 21.2, 34.0 | Mur de Thoradin (1.7.1, relevé en jeu) |
| `hammerfell` | 74.18, 33.96 | Uttnar (4954), 74.18 / 33.96 |
| `argorok` | 27.43, 31.39 | Burning Exile (2760), 27.43 / 31.39 |
| `loch_alliance_capital` | 35.40, 46.60 | Mountaineer Ozmok (2510), 35.10 / 46.79 |
| `loch_valley_of_kings` | 22.07, 73.13 | Mountaineer Cobbleflint (1089), 22.07 / 73.13 |
| `loch_south_gate_pass` | 18.18, 84.01 | Mountaineer Pebblebitty (3836), 18.18 / 84.01 |
| `loch_farstrider_lodge` | 82.60, 64.20 | Kat Sampson (954), 82.65 / 64.11 |
| `loch_ironband` | 69.20, 63.80 | Stonesplinter Geomancer (1165), 69.11 / 63.29 |
| `loch_silver_stream_mine` | 34.60, 21.20 | Tunnel Rat Geomancer (1174), 35.41 / 21.57 |
| `loch_algaz_post` | 24.50, 17.30 | Mountaineer Yuttha (1335), 24.74 / 17.71 |
| `loch_stonewrought_dam` | 46.05, 13.61 | Chief Engineer Hinderweir VII (1093), 46.05 / 13.61 |
| `loch_the_loch` | 63.56, 47.92 | Bingles Blastenheimer (6577), 63.56 / 47.92 |
| `loch_horde_capital` | 69.80, 24.10 | Mo'grosh Enforcer (1179), 68.93 / 24.54 |
| `durotar_tiragarde_keep` | 58.40, 57.20 | Kul Tiras Sailor (3128), 58.51 / 57.50 |
| `durotar_alliance_fleet` | 52.08, 82.03 | Kolkar Drudge (3119), 52.08 / 82.03 |
| `durotar_senjin_village` | 54.80, 74.10 | Sen'jin Watcher (3297), 55.21 / 74.78 |
| `durotar_razor_hill` | 52.60, 42.50 | Razor Hill Grunt (5953), 53.06 / 42.48 |
| `durotar_deadeye_shore` | 59.40, 24.30 | Elder Mottled Boar (3100), 59.05 / 24.24 |
| `durotar_southfury` | 39.90, 36.60 | Dire Mottled Boar (3099), 39.40 / 36.54 |
| `durotar_spirit_rock` | 44.63, 68.65 | Foreman Thazz'ril (11378), 44.63 / 68.65 |
| `durotar_thunder_ridge` | 39.20, 25.40 | Lightning Hide (3131), 38.88 / 25.27 |
| `durotar_drygulch_ravine` | 49.10, 29.10 | Dustwind Harpy (3115), 49.96 / 27.56 |
| `durotar_dranosh_blockade` | 46.1, 16.0 | 3.0.0 : au sud de Javnir Nashak (15012), hors de la zone d'Orgrimmar |
| `ash_astranaar` | 35.00, 49.00 | Shindrell Swiftfire (3845), 34.67 / 48.84 |
| `ash_maestra` | 26.00, 38.50 | Poste de Maestra (1.7.1, carte Classic) |
| `ash_zoram_strand` | 16.00, 23.50 | Milieu du rivage de Zoram, sur la terre (1.7.1) |
| `ash_darkshore_road` | 27.00, 22.00 | Route du nord vers Sombrivage (1.7.1) |
| `ash_aessina` | 22.00, 52.70 | Sanctuaire d'Aessina, sud-ouest (1.7.1) |
| `ash_stardust` | 32.90, 67.20 | Île des ruines de Poussière-d'étoile, au sud d'Astranaar (1.7.1) |
| `ash_iris_lake` | 45.82, 43.25 | Shadethicket Moss Eater (3780), 45.82 / 43.25 |
| `ash_raynewood` | 60.96, 51.84 | Laughing Sister (4054), 60.96 / 51.84 |
| `ash_dor_danil` | 72.00, 74.00 | Ashenvale Outrunner (12856), 71.91 / 73.67 |
| `ash_splintertree` | 73.50, 61.00 | Qeeju (15131), 73.38 / 61.02 |


1.7.1 : Orneval est redessiné sur 10 objectifs (tracé ouest/sud-ouest ; Night Run, Bloodtooth, Silverwind, Mystral et le lac du Ciel-Déchu retirés) ; le test couvrait alors 59 objectifs, 67 depuis la 2.0.3 (Hautebrande passe de 2 à 10).

## Extension 1.0.14 : 57 objectifs

Le test couvre désormais les 57 objectifs et les cartes Classic 1429 (Elwynn) et 1433 (Carmines), ainsi que leurs alias.

- (Avant 1.7.1) Night Run et Mystral avaient leurs propres références ; ces deux objectifs ont été retirés d'Orneval en 1.7.1.
- Les dix références d'Elwynn reprennent la disposition Retail restaurée à la demande de l'auteur. Elles vérifient la détection et le choix de carte ; elles ne constituent pas un relevé indépendant du relief Forever.
- Les sept références des Carmines utilisent les repères de la [carte antérieure à Cataclysm](https://www.mmo4ever.com/wow/map.php?creature=3085&id=44) : Lakeshire 25/43, Alther 53/42, Ilgalar 80/49, Three Corners 18/69, Lakeridge Highway 38/73, Stonewatch Falls 75/67 et Render's Valley 73/78.

La validation automatisée confirme que chaque référence sélectionne le bon objectif dans les deux familles d'identifiants. Elle ne certifie pas la navigation en jeu.

## Contreforts de Hautebrande (2.0.3 : vrai front)

Carte Classic 1424 (alias 25). Jusqu'à la 2.0.2, seulement deux capitales en mêlée permanente (rayon 7.5). Depuis la 2.0.3, un front de 10 points comme les autres, placé sur l'image de la carte Classic lue dans le client Forever (tuiles UiMapArtTile, calques de sous-zones WorldMapOverlay et leurs zones de survol). Chaque cercle entier est vérifié sur le terrain du client : toutes les parcelles de sol (ADT, MCNK) qu'il touche, jusqu'à leurs coins, appartiennent aux Contreforts de Hautebrande (un joueur sur le sol d'Alterac quitte le front et perd sa capture) :

| Objectif | Centre (%) | Repère |
| --- | --- | --- |
| `hillsbrad_southshore` (capitale Alliance) | 50.9, 46.0 | sur la route au nord d'Austrivage, hors de la ville, rayon de capitale 5 |
| `hillsbrad_western_strand` | 39.5, 60.5 | pente herbeuse au-dessus du rivage occidental |
| `hillsbrad_fields` | 33.0, 40.5 | entre les fermes des Champs de Hautebrande |
| `hillsbrad_internment_camp` | 29.5, 32.0 | bord du camp d'internement de Lordamere, côté Hautebrande (le camp lui-même est en Alterac, où aucune capture ne compte) |
| `hillsbrad_bridge` | 60.5, 39.5 | grand-route, bout ouest du pont sous Moulin-de-Tarren |
| `hillsbrad_nethander` | 65.0, 60.3 | champs de la ferme des Nethander, rive est |
| `hillsbrad_dun_garok` | 69.5, 70.5 | bout du sentier de Dun Garok, avant sa porte |
| `hillsbrad_thoradin_gate` | 79.3, 54.8 | route d'Arathi, côté Hautebrande de la porte du mur de Thoradin |
| `hillsbrad_durnholde` | 75.8, 44.5 | chemin qui monte à la porte du donjon de Fort-de-Durn |
| `hillsbrad_tarren_mill` (capitale Horde) | 57.0, 29.0 | rase campagne au sud-ouest de Moulin-de-Tarren, rayon de capitale 5 (2.0.3 : décalée vers le sud-est depuis 54.8, 26.6, dont le flanc ouest était en Alterac) |

Deux routes contournent la colline de Darrow, dont la mine de coins reste neutre au milieu : ouest Austrivage -> Rivage occidental -> Champs -> Camp d'internement -> Pont -> Moulin-de-Tarren ; est Austrivage -> Nethander -> Dun Garok -> Porte de Thoradin -> Fort-de-Durn -> Moulin-de-Tarren. La Horde suit les mêmes routes en sens inverse. Austrivage, Fort-de-Durn et Nethander recalés par l'auteur sur la carte (Austrivage sur la route, idée de Lesi). Avant-poste : Vigie de Lordaeron, à la tour de la Pointe du Midi (20.8, 48.6), sur la route des Pins-Argentés, loin des deux routes. Positions non relevées en jeu : à confirmer sur place.

Les deux villes elles-mêmes ([aubergiste d'Austrivage à 51/58](https://wowwiki-archive.fandom.com/wiki/Innkeeper_Anderson), [Tarren Mill vers 60/19](https://classictinker.com/locations/tarren-mill/)) ne sont plus des points de capture : le test couvre les centres, les abords, l'ancien cercle de 2.0 d'Austrivage devenu terrain libre, la mine de Darrow hors du front et le fait que les deux centres-villes restent en dehors. La carte 623 du champ de bataille homonyme est exclue du front de monde ouvert.

## Tanaris (2.6.0, points replacés en 2.9.0)

Carte Classic 1446 (alias 71), 6 900 m de large : la plus grande carte de front, d'où des rayons de 3.5 (points) et 4.5 (capitales). Points placés sur le terrain du client Forever (parcelles ADT/MCNK de Kalimdor) : chaque cercle est en Tanaris, sur un sol qu'on atteint à pied depuis Gadgetzan, au plus près du lieu dont il porte le nom. Les deux capitales sont choisies par l'auteur. En 2.9.0, Cognedunes et Guetteurs laissent la place aux ruines d'Ombre-du-Zénith (au nord) et aux ruines de Sudelune (au sud).

| Objectif | Centre (%) |
| --- | --- |
| `tanaris_lost_rigger` (capitale Alliance, rayon 4.5) | 72.7, 46.5 |
| `tanaris_waterspring` | 61.0, 36.2 |
| `tanaris_noonshade` | 60.0, 25.0 |
| `tanaris_sandsorrow` | 40.6, 28.8 |
| `tanaris_noxious_lair` | 36.2, 45.0 |
| `tanaris_southbreak` | 62.0, 58.0 |
| `tanaris_gaping_chasm` | 55.3, 65.8 |
| `tanaris_eastmoon` | 46.5, 65.2 |
| `tanaris_southmoon` | 40.6, 72.5 |
| `tanaris_thistleshrub` (capitale Horde, rayon 4.5) | 29.8, 66.8 |

Route nord : Gréements -> Puisatiers -> Noonshade -> Tristesable -> Repaire nuisible -> Chardonniers. Route sud : Gréements -> Brisesud -> Gouffre béant -> Estelune -> Sudelune -> Chardonniers. La Horde suit les mêmes routes en sens inverse. Avant-poste : dans les ruines du Pilier brisé (53.0, 45.8). Positions non relevées en jeu : à confirmer sur place.

## Arathi redessinée (2.9.0)

Mêmes dix identifiants, mêmes centres. La capitale de l'Alliance est le Refuge de l'Ornière (`refuge`, rayon 5) ; Stromgarde devient un point comme les autres. Route ouest : Refuge -> Stromgarde -> mur de Thoradin -> Argorok -> ferme de Dabyrie -> Trépas-d'Orgrim. Route sud : Refuge -> viaduc de Thandol -> crique de Faldir -> Witherbark -> Go'Shek -> Trépas-d'Orgrim. Avant-poste : la tour au sud-ouest de Stromgarde (18.5, 67.8). `layoutRev = 2` change la marque des captures du front et la signature de carte ; l'état sauvegardé de l'ancien front est effacé une fois.

## Rives Claires (2.9.0, neuvième front)

Carte 2548 (zone propre à Forever). Points placés sur le terrain du client, atteignables à pied ; rayons 3.5 et 4.5.

| Objectif | Centre (%) |
| --- | --- |
| `riverglades_farholde` (capitale Alliance, rayon 4.5) | 64.6, 82.2 |
| `riverglades_meadowsbrook` | 44.9, 80.6 |
| `riverglades_twilight_shroud` | 29.0, 45.0 |
| `riverglades_kroldok` | 43.5, 39.5 |
| `riverglades_sunnyglade` | 48.4, 48.9 |
| `riverglades_terral_watch` | 60.2, 63.0 |
| `riverglades_windstead` | 79.2, 33.8 |
| `riverglades_bolderok` | 64.5, 16.6 |
| `riverglades_tower` | 65.0, 42.6 |
| `riverglades_rogmar` (capitale Horde, rayon 4.5) | 59.0, 46.4 |

Avant-poste : camp de bûcherons de Turner (39.8, 63.8). Aucune image de la zone dans le client : celle de la Marche de l'Ouest la remplace. Positions non relevées en jeu ; le fort d'ogres de Krol'dok est à vérifier en premier.

## Dun Morogh (3.0.0)

Carte Classic 1426 (alias 27). Points placés sur le terrain du client Forever ; rayons 3 et 4. Aucun avant-poste. Positions non relevées en jeu : à confirmer sur place, d'abord les deux portes entre Loch Modan et le lac.

| Objectif | Centre (%) |
| --- | --- |
| `dm_gates` (capitale Alliance, rayon 4) | 48.2, 44.6 |
| `dm_iceflow` | 33.4, 40.0 |
| `dm_grizzled` | 42.5, 56.6 |
| `dm_tundrid` | 58.0, 58.6 |
| `dm_golbolar` | 69.4, 57.6 |
| `dm_ironband` | 77.0, 60.8 |
| `dm_misty` | 56.8, 45.2 |
| `dm_amberstill` | 64.3, 50.8 |
| `dm_north_pass` | 79.8, 45.2 |
| `dm_helmsbed` (capitale Horde, rayon 4) | 77.1, 52.8 |

## Clairières de Tirisfal (3.0.0)

Carte Classic 1420 (alias 18). Points placés sur le terrain du client Forever ; rayons 3.5 et 4.5. Aucun avant-poste. Positions non relevées en jeu : à confirmer sur place.

| Objectif | Centre (%) |
| --- | --- |
| `tir_crusader` (capitale Alliance, rayon 4.5) | 79.0, 57.8 |
| `tir_north_coast` | 68.5, 29.0 |
| `tir_garren` | 59.1, 33.8 |
| `tir_agamand` | 48.0, 34.0 |
| `tir_solliden` | 37.7, 49.6 |
| `tir_nightmare` | 46.0, 65.0 |
| `tir_brightwater` | 69.5, 55.3 |
| `tir_brill` | 57.9, 51.6 |
| `tir_cold_hearth` | 51.0, 57.1 |
| `tir_lordaeron` (capitale Horde, rayon 4.5) | 61.9, 63.7 |

## Sombrivage (3.0.0)

Carte Classic 1439 (alias 62). Points placés sur le terrain du client Forever, chaque cercle mesuré : part du sol atteinte à pied par les deux camps, eau, bâtiments, gardes. Jamais parcourus en jeu.

| Point | Centre | Rayon |
|---|---|---|
| `dks_auberdine` (capitale Alliance) | 41.0, 54.7 | 3 |
| `dks_amethara` | 43.4, 60.2 | 2.4 |
| `dks_vale` | 41.7, 68.6 | 2.4 |
| `dks_grove` | 41.6, 79.4 | 2.4 |
| `dks_blackwood` | 42.8, 85.7 | 2.4 |
| `dks_wash` | 36.8, 54.0 | 2.4 |
| `dks_shore` | 37.7, 61.6 | 2.4 |
| `dks_wildbend` | 38.3, 75.7 | 2.4 |
| `dks_remtravel` | 36.3, 81.8 | 2.4 |
| `dks_glaive` (capitale Horde) | 40.0, 91.2 | 3 |

## Les Serres-Rocheuses (3.0.1)

Carte Classic 1442 (alias 65). Front redessiné : la capitale de chaque camp est son propre village, deux routes de quatre points. Points placés sur le terrain du client Forever. Jamais parcourus en jeu ; la pente entre le Val calciné et la Retraite de Roche-Soleil reste à vérifier à pied.

| Point | Centre | Rayon |
|---|---|---|
| `stm_peak` (capitale Alliance) | 37.0, 10.0 | 3 |
| `stm_lake_north` | 47.0, 34.0 | 2.5 |
| `stm_mirkfallon` | 48.8, 45.9 | 3 |
| `stm_vale_pass` | 36.5, 50.0 | 2.2 |
| `stm_charred` | 35.0, 64.9 | 3 |
| `stm_talondeep` | 74.2, 45.8 | 3 |
| `stm_blackwolf` | 61.3, 52.2 | 3 |
| `stm_crag` | 61.8, 62.5 | 3 |
| `stm_sun_rock_road` | 53.25, 61.5 | 2.5 |
| `stm_sun_rock` (capitale Horde) | 47.0, 60.0 | 2.5 |

## Les Tarides (3.0.0)

Carte Classic 1413 (alias 10). Points placés sur le terrain du client Forever, chaque cercle mesuré : part du sol atteinte à pied par les deux camps, eau, bâtiments, gardes. Jamais parcourus en jeu.

| Point | Centre | Rayon |
|---|---|---|
| `bar_honors_stand` (capitale Alliance) | 37.0, 27.2 | 2 |
| `bar_forgotten_pools` | 46.0, 24.4 | 1.5 |
| `bar_lushwater` | 45.3, 41.6 | 1.5 |
| `bar_stagnant` | 55.9, 39.6 | 1.5 |
| `bar_thorn_hill` | 60.2, 29.0 | 1.5 |
| `bar_dry_hills` | 44.7, 14.6 | 1.5 |
| `bar_gold_road` | 49.6, 13.6 | 1.5 |
| `bar_sludge_fen` | 55.2, 9.0 | 1.5 |
| `bar_groldom` | 55.5, 21.3 | 1.5 |
| `bar_far_watch` (capitale Horde) | 59.9, 21.2 | 2 |
