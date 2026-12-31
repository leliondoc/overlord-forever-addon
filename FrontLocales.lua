-- Names for the Forever Redridge, Hillsbrad, Tanaris and Riverglades fronts.
local L = Overlord.L
local locale = GetLocale() or "enUS"
local names = {
    enUS = { "Redridge Mountains", "Lakeshire", "Lakeshire", "Alther's Mill",
        "Tower of Ilgalar", "Three Corners", "Lakeridge Highway", "Stonewatch Falls",
        "Render's Valley", "Renosh Camp" },
    frFR = { "Les Carmines", "Comté-du-Lac", "Comté-du-Lac", "Scierie d'Alther",
        "Tour d'Ilgalar", "Trois chemins", "Grand-route de la Crête du lac", "Chutes de Guet-de-pierre",
        "Vallée des Etripeurs", "Camp de Renosh" },
    esES = { "Montañas Crestagrana", "Villa del Lago", "Villa del Lago", "Molino de Alther",
        "Torre de Ilgalar", "Tres Caminos", "Camino del Lago", "Cascadas Petravista",
        "Valle de Render", "Campamento de Renosh" },
    deDE = { "Rotkammgebirge", "Seenhain", "Seenhain", "Althers Mühle",
        "Turm von Ilgalar", "Drei Ecken", "Seeweg", "Steinwachfälle",
        "Renders Tal", "Renosh-Lager" },
    ruRU = { "Красногорье", "Приозерье", "Приозерье", "Мельница Алтера",
        "Башня Илгалара", "Три Угла", "Дорога у озера", "Водопад Каменной Стражи",
        "Долина Рендера", "Лагерь Renosh" },
    ptBR = { "Montanhas Cristarrubra", "Vila Plácida", "Vila Plácida", "Serraria Alther",
        "Torre de Ilgalar", "Três Caminhos", "Estrada Beira-lago", "Cachoeira do Mirante de Pedra",
        "Vale dos Laceradores", "Acampamento de Renosh" },
    zhCN = { "赤脊山", "湖畔镇", "湖畔镇", "奥瑟尔伐木场",
        "伊尔加拉之塔", "三角路口", "湖边大道", "石堡瀑布",
        "撕裂者山谷", "Renosh 营地" },
}
names.esMX = names.esES
local n = names[locale] or names.enUS
-- { zone, Southshore, Tarren Mill, Hillsbrad Fields, bridge, Nethander Stead,
--   Durnholde Keep, outpost (Lordaeron Watch, at Southpoint Tower), Western Strand,
--   Lordamere Camp (Hillsbrad edge of Lordamere Internment Camp), Dun Garok, gate of Thoradin's Wall }
-- Place names as the game writes them (client AreaTable: enUS, frFR, ptBR, zhCN; deDE and
-- esES from the Retail client where the area kept its name; ruRU not checked). The
-- bridge, the gate, the camp's short name and the outpost are Overlord's own names.
local hillsbradNames = {
    enUS = { "Hillsbrad Foothills", "Southshore", "Tarren Mill", "Hillsbrad Fields",
        "Hillsbrad Bridge", "Nethander Stead", "Durnholde Keep", "Lordaeron Watch",
        "Western Strand", "Lordamere Camp", "Dun Garok", "Thoradin's Gate" },
    frFR = { "Contreforts de Hautebrande", "Austrivage", "Moulin-de-Tarren", "Champs de Hautebrande",
        "Pont de Hautebrande", "Ferme des Nethander", "Donjon de Fort-de-Durn", "Vigie de Lordaeron",
        "Rivage occidental", "Camp de Lordamere", "Dun Garok", "Porte de Thoradin" },
    esES = { "Laderas de Trabalomas", "Costasur", "Molino Tarren", "Campos de Trabalomas",
        "Puente de Trabalomas", "Granja Nethander", "Castillo de Durnholde", "Atalaya de Lordaeron",
        "Playa del Oeste", "Campo de Lordamere", "Dun Garok", "Puerta de Thoradin" },
    deDE = { "Vorgebirge des Hügellands", "Süderstade", "Tarrens Mühle", "Felder des Hügellands",
        "Hügellandbrücke", "Nethandersiedlung", "Burg Durnholde", "Lordaeronwacht",
        "Weststrand", "Lager von Lordamere", "Dun Garok", "Thoradins Tor" },
    ruRU = { "Предгорья Хилсбрада", "Южнобережье", "Мельница Таррен", "Поля Хилсбрада",
        "Мост Хилсбрада", "Усадьба Нетандера", "Крепость Дарнхольд", "Дозор Лордерона",
        "Западный берег", "Лагерь Лордамера", "Дун Гарок", "Врата Торадина" },
    ptBR = { "Contraforte de Eira dos Montes", "Costa Sul", "Serraria Tarren", "Campos de Eira dos Montes",
        "Ponte de Eira dos Montes", "Sítio de Nethander", "Forte do Desterro", "Vigia de Lordaeron",
        "Praia Ocidental", "Campo de Lordamere", "Dun Garok", "Portão de Thoradin" },
    zhCN = { "希尔斯布莱德丘陵", "南海镇", "塔伦米尔", "希尔斯布莱德农场",
        "希尔斯布莱德桥", "奈杉德哨岗", "敦霍尔德城堡", "洛丹伦哨塔",
        "西部海岸", "洛丹米尔营地", "丹加洛克", "索拉丁之门" },
}
hillsbradNames.esMX = hillsbradNames.esES
local h = hillsbradNames[locale] or hillsbradNames.enUS
L.FRONT_HILLSBRAD_NAME = h[1]
L.FRONT_HILLSBRAD_DROPDOWN = h[1]
for index, id in ipairs({ "hillsbrad_southshore", "hillsbrad_tarren_mill", "hillsbrad_fields",
    "hillsbrad_bridge", "hillsbrad_nethander", "hillsbrad_durnholde" }) do
    L.ZONE_NAMES[id] = h[index + 1]
end
for index, id in ipairs({ "hillsbrad_western_strand", "hillsbrad_internment_camp", "hillsbrad_dun_garok",
    "hillsbrad_thoradin_gate" }) do
    L.ZONE_NAMES[id] = h[index + 8]
end
L.OUTPOST_HILLSBRAD_NAME = h[8]
-- { zone, Lost Rigger Cove, Thistleshrub Valley, Waterspring Field, Noonshade Ruins,
--   Sandsorrow Watch, The Noxious Lair, Southbreak Shore, The Gaping Chasm, Eastmoon Ruins,
--   Southmoon Ruins, outpost (Broken Pillar) }
-- Place names as the Forever client writes them (its AreaTable, in every language).
local tanarisNames = {
    enUS = { "Tanaris", "Lost Rigger Cove", "Thistleshrub Valley", "Waterspring Field",
        "Noonshade Ruins", "Sandsorrow Watch", "The Noxious Lair", "Southbreak Shore",
        "The Gaping Chasm", "Eastmoon Ruins", "Southmoon Ruins", "Broken Pillar" },
    frFR = { "Tanaris", "Crique des Gréements", "Vallée des Chardonniers", "Champ des puisatiers",
        "Ruines d'Ombre-du-Zénith", "Guet de Tristesable", "Le Repaire nuisible", "Rivage de Brisesud",
        "Le Gouffre béant", "Ruines d'Estelune", "Ruines de Sudelune", "Pilier brisé" },
    esES = { "Tanaris", "Cala del Aparejo Perdido", "Valle Cardizal", "Campo del Manantial",
        "Ruinas Sombrasol", "Vigía Penas de Arena", "La Guarida Ponzoñosa", "Tierras del Sur",
        "Sima Abierta", "Ruinas de Lunaeste", "Ruinas de Lunasur", "Pilar Partido" },
    deDE = { "Tanaris", "Lost-Rigger-Bucht", "Disteltal", "Waterspring-Feld", "Noonshade-Ruinen",
        "Sandsorrow-Wache", "Der Giftige Unterschlupf", "Southbreak Shore", "Die Klaffende Schlucht",
        "Eastmoon-Ruinen", "Southmoon-Ruinen", "Zerbrochene Säule" },
    ruRU = { "Танарис", "Бухта Сорванных Парусов", "Долина Кактусов", "Родниковое поле",
        "Руины Полуденной Тени", "Застава Скорбных Песков", "Ядовитый улей", "Берег за Южной грядой",
        "Зияющая бездна", "Руины Восточной Луны", "Руины Южной Луны", "Разбитая Колонна" },
    ptBR = { "Tanaris", "Enseada do Armador Perdido", "Vale Moitagulhas", "Campo das Minas d'Água",
        "Ruínas da Sombrassolar", "Posto Silitriste", "Covil Nóxio", "Costa Quebra-sul",
        "Fenda Hazzali", "Ruínas de Lunaleste", "Ruínas de Lunassul", "Pilar Partido" },
    zhCN = { "塔纳利斯", "落帆海湾", "灌木谷", "清泉平原", "热影废墟", "流沙岗哨", "腐化之巢", "塔纳利斯南海", "大裂口", "东月废墟", "南月废墟",
        "破碎石柱" },
}
tanarisNames.esMX = tanarisNames.esES
local tn = tanarisNames[locale] or tanarisNames.enUS
L.FRONT_TANARIS_NAME = tn[1]
L.FRONT_TANARIS_DROPDOWN = tn[1]
for index, id in ipairs({ "tanaris_lost_rigger", "tanaris_thistleshrub", "tanaris_waterspring",
    "tanaris_noonshade", "tanaris_sandsorrow", "tanaris_noxious_lair",
    "tanaris_southbreak", "tanaris_gaping_chasm", "tanaris_eastmoon",
    "tanaris_southmoon" }) do
    L.ZONE_NAMES[id] = tn[index + 1]
end
L.OUTPOST_TANARIS_NAME = tn[12]
-- Riverglades: { zone, Farholde Keep, Rog'mar, Meadowsbrook, Twilight's Shroud, Krol'dok
--   Stronghold, Sunnyglade, Terral's Watch, Windstead, Bolder'ok, the tower on the road near
--   Rog'mar (Overlord's own name), outpost (Turner's Logging Camp) }. Client AreaTable names.
local rivergladesNames = {
    enUS = { "Riverglades", "Farholde Keep", "Rog'mar", "Meadowsbrook", "Twilight's Shroud",
        "Krol'dok Stronghold", "Sunnyglade", "Terral's Watch", "Windstead", "Bolder'ok",
        "Riverglades Tower", "Turner's Logging Camp" },
    frFR = { "Rives Claires", "Donjon de Fort-Lointain", "Rog'mar", "Ruissepré",
        "Suaire du Crépuscule", "Bastion Krol'dok", "Clairsoleil", "Guet de Terral", "Venteuse",
        "Bolder'ok", "Tour des Rives Claires", "Camp de bûcherons de Turner" },
    esES = { "Clarofluvial", "Castillo de Farholde", "Rog'mar", "Campoarroyo", "Sudario Crepuscular",
        "Bastión Krol'dok", "Clarosol", "Avanzada de Terral", "Finca del Viento", "Bolder'ok",
        "Torre de Clarofluvial", "Aserradero de Turner" },
    esMX = { "Claros del Río", "Fortaleza de Farholde", "Rog'mar", "Arroyo del Prado",
        "Sudario Crepuscular", "Bastión de Krol'dok", "Claro Soleado", "Avanzada de Terral",
        "Hacienda Ventosa", "Pedreg'ok", "Torre de Claros del Río", "Aserradero de Turner" },
    deDE = { "Flusslande", "Burg Farholde", "Rog'mar", "Wiesenbach", "Zwielichtschleier",
        "Feste Krol'dok", "Sonnengrund", "Terrals Wacht", "Windhof", "Bolder'ok",
        "Turm der Flusslande", "Turners Holzfällerlager" },
    ruRU = { "Лесоречье", "Крепость Фархолд", "Рог'мар", "Ручьевина", "Сумеречный покров",
        "Крепость Крол'док", "Светогладь", "Дозор Террала", "Ветроземье", "Болдер'ок",
        "Башня Лесоречья", "Лесопилка Тернера" },
    ptBR = { "Sendas do Rio", "Bastilha de Ermoforte", "Rog'mar", "Arroio dos Prados",
        "Mortalha do Crepúsculo", "Fortaleza de Krol'Dok", "Solclaro", "Mirante de Terral",
        "Posto do Vento", "Bolder'ok", "Torre das Sendas do Rio", "Madeireira dos Turner" },
    zhCN = { "河林", "法霍德要塞", "洛格玛", "草甸溪", "暮光之帷", "克罗多克要塞", "阳光林地", "泰拉尔之望", "迎风庄园", "博尔德罗克", "河林之塔",
        "特纳的伐木场" },
}
local rg = rivergladesNames[locale] or rivergladesNames.enUS
L.FRONT_RIVERGLADES_NAME = rg[1]
L.FRONT_RIVERGLADES_DROPDOWN = rg[1]
for index, id in ipairs({ "riverglades_farholde", "riverglades_rogmar", "riverglades_meadowsbrook",
    "riverglades_twilight_shroud", "riverglades_kroldok", "riverglades_sunnyglade",
    "riverglades_terral_watch", "riverglades_windstead", "riverglades_bolderok",
    "riverglades_tower" }) do
    L.ZONE_NAMES[id] = rg[index + 1]
end
L.OUTPOST_RIVERGLADES_NAME = rg[12]
L.FRONT_REDRIDGE_NAME = n[1]
L.FRONT_REDRIDGE_DROPDOWN = n[1]
L.OUTPOST_REDRIDGE_NAME = n[10]
-- Standalone outpost names, translated per locale.
local standaloneOutpostNames = {
    enUS = { "Savix Chapel", "Aeythyr Lodge", "Lesi's Bear Cave", "Anad'Ora Moonwell" },
    frFR = { "Chapelle de Savix", "Pavillon d'Aeythyr", "Grotte de l'ours de Lesi", "Puits de lune d'Anad'Ora" },
    esES = { "Capilla de Savix", "Pabellón de Aeythyr", "Cueva del oso de Lesi", "Pozo de la Luna de Anad'Ora" },
    deDE = { "Kapelle von Savix", "Aeythyrs Jagdhütte", "Lesis Bärenhöhle", "Mondbrunnen von Anad'Ora" },
    ruRU = { "Часовня Savix", "Охотничий домик Aeythyr", "Медвежья пещера Lesi", "Лунный колодец Anad'Ora" },
    ptBR = { "Capela Savix", "Pavilhão de Aeythyr", "Caverna do Urso de Lesi", "Poço Lunar de Anad'Ora" },
    zhCN = { "Savix 教堂", "Aeythyr 小屋", "Lesi 的熊洞", "Anad'Ora 月亮井" },
}
standaloneOutpostNames.esMX = standaloneOutpostNames.esES
local outpostNames = standaloneOutpostNames[locale] or standaloneOutpostNames.enUS
L.OUTPOST_SILVERPINE_NAME = outpostNames[1]
L.OUTPOST_AEYTHYR_LODGE_NAME = outpostNames[2]
L.OUTPOST_LESI_BEAR_CAVE_NAME = outpostNames[3]
L.OUTPOST_ANADORA_NAME = outpostNames[4]
-- World map display modes: map corner button, Blizzard "Map Filters" and minimap
-- tracking menus, options dropdown and /ov map.
-- { filters title, full, compact, hidden, options tooltip, button click hint, chat/status line,
--   circles only (2.3.2), map button: label, options tooltip, move/hide hint, hidden, shown (2.3.2) }
local mapModeTexts = {
    enUS = { "Overlord zones", "Full", "Compact (name in the circle)", "Hidden",
        "Full: a name banner on every point. Compact: circles and icons, with each point's name written inside its circle; its banner and status show under the mouse and while it is being taken. Circles only: the same without the names in the circles; a point's name shows under the mouse. Hidden: nothing from Overlord on the world map.\nAlso from the Overlord button in the corner of the world map, the map's Filters menu, the minimap tracking menu and /ov map.",
        "Click: %s", "World map display: %s", "Circles only",
        "Overlord button on the world map",
        "The Overlord button in the corner of the world map: a click changes the display. Right-click + drag moves it. The displays stay in the map's Filters menu and /ov map.",
        "Right-click + drag: move.",
        "Map button hidden. To bring it back: the map's Filters menu, the options or /ov map button.", "Map button shown." },
    frFR = { "Zones Overlord", "Complet", "Compact (nom dans le cercle)", "Masqué",
        "Complet : un bandeau avec le nom sur chaque point. Compact : cercles et icônes, avec le nom de chaque point écrit dans son cercle ; son bandeau et son statut apparaissent sous la souris et pendant sa prise. Cercles seuls : pareil, sans les noms dans les cercles ; le nom d'un point apparaît sous la souris. Masqué : rien d'Overlord sur la carte du monde.\nAussi avec le bouton Overlord dans le coin de la carte du monde, le menu Filtres de la carte, le menu de suivi de la minicarte et /ov map.",
        "Clic : %s", "Carte du monde : %s", "Cercles seuls",
        "Bouton Overlord sur la carte du monde",
        "Le bouton Overlord dans le coin de la carte du monde : un clic change l'affichage. Clic droit + glisser le déplace. Les affichages restent dans le menu Filtres de la carte et /ov map.",
        "Clic droit + glisser : déplacer.",
        "Bouton de la carte masqué. Pour le remettre : menu Filtres de la carte, options ou /ov map button.", "Bouton de la carte affiché." },
    esES = { "Zonas de Overlord", "Completo", "Compacto (nombre en el círculo)", "Oculto",
        "Completo: un cartel con el nombre en cada punto. Compacto: círculos e iconos, con el nombre de cada punto escrito dentro de su círculo; su cartel y su estado aparecen bajo el ratón y mientras se está tomando. Solo círculos: lo mismo sin los nombres en los círculos; el nombre de un punto aparece bajo el ratón. Oculto: nada de Overlord en el mapa del mundo.\nTambién con el botón de Overlord en la esquina del mapa del mundo, el menú Filtros del mapa, el menú de seguimiento del minimapa y /ov map.",
        "Clic: %s", "Mapa del mundo: %s", "Solo círculos",
        "Botón de Overlord en el mapa del mundo",
        "El botón de Overlord en la esquina del mapa del mundo: un clic cambia la vista. Clic derecho + arrastrar lo mueve. Las vistas siguen en el menú Filtros del mapa y en /ov map.",
        "Clic derecho + arrastrar: mover.",
        "Botón del mapa oculto. Para recuperarlo: menú Filtros del mapa, opciones o /ov map button.", "Botón del mapa visible." },
    deDE = { "Overlord-Zonen", "Vollständig", "Kompakt (Name im Kreis)", "Ausgeblendet",
        "Vollständig: ein Namensbanner auf jedem Punkt. Kompakt: Kreise und Symbole, der Name jedes Punktes steht in seinem Kreis; Banner und Status erscheinen unter der Maus und während er erobert wird. Nur Kreise: dasselbe ohne die Namen in den Kreisen; der Name eines Punktes erscheint unter der Maus. Ausgeblendet: nichts von Overlord auf der Weltkarte.\nAuch über den Overlord-Knopf in der Ecke der Weltkarte, das Filtermenü der Karte, das Verfolgungsmenü der Minimap und /ov map.",
        "Klick: %s", "Weltkarte: %s", "Nur Kreise",
        "Overlord-Knopf auf der Weltkarte",
        "Der Overlord-Knopf in der Ecke der Weltkarte: ein Klick wechselt die Anzeige. Rechtsklick + Ziehen verschiebt ihn. Die Anzeigen bleiben im Filtermenü der Karte und unter /ov map.",
        "Rechtsklick + Ziehen: verschieben.",
        "Kartenknopf ausgeblendet. Zurückholen: Filtermenü der Karte, Optionen oder /ov map button.", "Kartenknopf eingeblendet." },
    ruRU = { "Зоны Overlord", "Полный", "Компактный (название в круге)", "Скрыт",
        "Полный: лента с названием на каждой точке. Компактный: круги и значки, название каждой точки написано внутри её круга; лента и статус видны под курсором и во время захвата. Только круги: то же самое без названий в кругах; название точки видно под курсором. Скрыт: ничего от Overlord на карте мира.\nТакже кнопкой Overlord в углу карты мира, в меню фильтров карты, в меню отслеживания мини-карты и командой /ov map.",
        "Щелчок: %s", "Карта мира: %s", "Только круги",
        "Кнопка Overlord на карте мира",
        "Кнопка Overlord в углу карты мира: щелчок меняет режим. Перетаскивание правой кнопкой перемещает её. Режимы остаются в меню фильтров карты и в /ov map.",
        "Перетаскивание правой кнопкой: переместить.",
        "Кнопка карты скрыта. Вернуть: меню фильтров карты, настройки или /ov map button.", "Кнопка карты показана." },
    ptBR = { "Zonas do Overlord", "Completo", "Compacto (nome no círculo)", "Oculto",
        "Completo: um banner com o nome em cada ponto. Compacto: círculos e ícones, com o nome de cada ponto escrito dentro do seu círculo; o banner e o estado aparecem sob o mouse e enquanto ele é tomado. Só círculos: o mesmo, sem os nomes nos círculos; o nome de um ponto aparece sob o mouse. Oculto: nada do Overlord no mapa-múndi.\nTambém pelo botão do Overlord no canto do mapa-múndi, no menu Filtros do mapa, no menu de rastreamento do minimapa e com /ov map.",
        "Clique: %s", "Mapa-múndi: %s", "Só círculos",
        "Botão do Overlord no mapa-múndi",
        "O botão do Overlord no canto do mapa-múndi: um clique muda a exibição. Clique direito + arrastar o move. As exibições continuam no menu Filtros do mapa e em /ov map.",
        "Clique direito + arrastar: mover.",
        "Botão do mapa oculto. Para trazê-lo de volta: menu Filtros do mapa, opções ou /ov map button.", "Botão do mapa visível." },
    zhCN = { "Overlord 区域", "完整", "紧凑（名称写在圆圈内）", "隐藏",
        "完整：每个据点都显示名称横幅。紧凑：显示圆圈和图标，据点名称写在圆圈内；鼠标悬停或据点正在被占领时显示横幅和状态。仅圆圈：同上，但圆圈内不写名称；鼠标悬停时显示据点名称。隐藏：世界地图上不显示任何 Overlord 内容。\n也可通过世界地图角落的 Overlord 按钮、地图的过滤菜单、小地图追踪菜单和 /ov map 切换。",
        "点击：%s", "世界地图：%s", "仅圆圈",
        "世界地图上的 Overlord 按钮",
        "世界地图角落的 Overlord 按钮：点击切换显示方式。按住右键拖动可移动它。显示方式仍可在地图的过滤菜单和 /ov map 中切换。",
        "右键拖动：移动。",
        "地图按钮已隐藏。恢复方法：地图的过滤菜单、选项或 /ov map button。", "地图按钮已显示。" },
}
mapModeTexts.esMX = mapModeTexts.esES
local mapMode = mapModeTexts[locale] or mapModeTexts.enUS
L.MAP_FILTER_OVERLORD, L.MAP_MODE_FULL, L.MAP_MODE_COMPACT, L.MAP_MODE_HIDDEN = mapMode[1], mapMode[2], mapMode[3], mapMode[4]
L.MAP_MODE_TOOLTIP, L.MAP_MODE_BUTTON_NEXT, L.MAP_MODE_STATUS = mapMode[5], mapMode[6], mapMode[7]
L.MAP_MODE_CIRCLES = mapMode[8]
L.MAP_BUTTON_LABEL, L.MAP_BUTTON_TOOLTIP, L.MAP_BUTTON_HINT = mapMode[9], mapMode[10], mapMode[11]
L.MAP_BUTTON_HIDDEN, L.MAP_BUTTON_SHOWN = mapMode[12], mapMode[13]
-- Settings texts for the floating next objective (it is always in the Overlord
-- panel; the floating window is opt-in and also carries a capture's timer and bar).
-- { floating objective label, floating objective tooltip }
local settingsTexts = {
    enUS = {
        "Floating next objective",
        "The next objective is always shown in the Overlord panel. Turn on to also show it in a small window in the middle of the screen, with the capture timer and bar while a capture is under way. Off by default.",
    },
    frFR = {
        "Prochain objectif flottant",
        "Le prochain objectif est toujours affiché dans le panneau Overlord. Activez pour l'afficher aussi dans une petite fenêtre au milieu de l'écran, avec le minuteur et la barre de capture pendant une capture. Désactivé par défaut.",
    },
    esES = {
        "Próximo objetivo flotante",
        "El próximo objetivo se muestra siempre en el panel de Overlord. Actívalo para mostrarlo también en una pequeña ventana en el centro de la pantalla, con el temporizador y la barra de captura durante una captura. Desactivado por defecto.",
    },
    deDE = {
        "Schwebendes nächstes Ziel",
        "Das nächste Ziel steht immer im Overlord-Fenster. Aktivieren, um es zusätzlich in einem kleinen Fenster in der Bildschirmmitte zu zeigen, während einer Eroberung mit Timer und Fortschrittsbalken. Standardmäßig aus.",
    },
    ruRU = {
        "Плавающая следующая цель",
        "Следующая цель всегда показана в окне Overlord. Включите, чтобы также показывать её в маленьком окне в центре экрана, а во время захвата — с таймером и полосой захвата. По умолчанию выключено.",
    },
    ptBR = {
        "Próximo objetivo flutuante",
        "O próximo objetivo é sempre mostrado no painel do Overlord. Ative para mostrá-lo também numa pequena janela no meio da tela, com o cronômetro e a barra de captura durante uma captura. Desativado por padrão.",
    },
    zhCN = {
        "浮动下一目标",
        "下一目标始终显示在 Overlord 面板中。开启后，也会在屏幕中央的小窗口中显示，占领进行中时附带占领计时和进度条。默认关闭。",
    },
}
settingsTexts.esMX = settingsTexts.esES
local st = settingsTexts[locale] or settingsTexts.enUS
L.FLOATING_OBJECTIVE_LABEL, L.FLOATING_OBJECTIVE_TOOLTIP = st[1], st[2]
local goldBonusReady = {
    enUS = "Ready", frFR = "Prêt", esES = "Listo", esMX = "Listo",
    deDE = "Bereit", ruRU = "Готово", ptBR = "Pronto", zhCN = "就绪",
}
L.GOLD_BONUS_READY = goldBonusReady[locale] or goldBonusReady.enUS
for index, id in ipairs({ "redridge_lakeshire", "redridge_althers_mill", "redridge_ilgalar",
    "redridge_three_corners", "redridge_lakeridge_highway", "redridge_stonewatch_falls",
    "redridge_renders_valley" }) do
    L.ZONE_NAMES[id] = n[index + 2]
end

if locale == "ptBR" then
    local zones = {
        stromgarde = "Bastilha de Stromgarde", faldir = "Enseada de Faldir",
        witherbark = "Aldeia Cascasseca", goshek = "Fazenda Go'Shek",
        dabyrie = "Fazenda dos Dabyrie", refuge = "Ponta do Refúgio",
        highperch = "Ponte Thandol", newstead = "Muralha de Thoradin",
        hammerfell = "Ruína do Martelo", argorok = "Círculo de União Ocidental",
        loch_alliance_capital = "Thelsamar", loch_horde_capital = "Fortaleza Mo'grosh",
        loch_valley_of_kings = "Vale dos Reis", loch_south_gate_pass = "Desfiladeiro do Portão Sul",
        loch_silver_stream_mine = "Mina da Prata", loch_algaz_post = "Posto Algaz",
        loch_farstrider_lodge = "Refúgio dos Andarilhos", loch_ironband = "Sítio de Escavação de Bandaferro",
        loch_the_loch = "Loch", loch_stonewrought_dam = "Dique Lapidado",
        durotar_tiragarde_keep = "Bastilha Tiragarde", durotar_alliance_fleet = "Penedo de Kolkar",
        durotar_senjin_village = "Aldeia Sen'jin", durotar_razor_hill = "Monte Navalha",
        durotar_deadeye_shore = "Praia do Olho Seco", durotar_southfury = "Rio Furiaustral",
        durotar_spirit_rock = "Vale das Provações", durotar_thunder_ridge = "Desfiladeiro do Trovão",
        durotar_drygulch_ravine = "Barranco da Ravina Seca", durotar_dranosh_blockade = "Acesso a Orgrimmar",
        ash_astranaar = "Astranaar", ash_iris_lake = "Lago Íris",
        ash_raynewood = "Refúgio Bosque Real", ash_night_run = "Trilha da Noite",
        ash_bloodtooth_camp = "Aldeia Dente Sangrento", ash_silverwind = "Refúgio Brisaprata",
        ash_mystral_lake = "Lago Mistral", ash_fallen_sky_lake = "Lago Céu Caído",
        ash_dor_danil = "Covil de Dor'Danil", ash_splintertree = "Posto Machadada",
        ash_maestra = "Entreposto de Maestra", ash_zoram_strand = "Praia de Zoram",
        ash_darkshore_road = "Estrada da Costa Negra", ash_aessina = "Santuário de Aessina",
        ash_stardust = "Ruínas de Poeira Estelar",
    }
    for id, name in pairs(zones) do L.ZONE_NAMES[id] = name end
    local elwynn = { "Guarnição da Ribeira d'Oeste", "Vila d'Ouro", "Torre de Azora",
        "Torre Serrana", "Lago de Cristal", "Mina Vailafundo", "Ancoradouro de Jerod",
        "Lago do Monumento", "Madeireira Vale do Leste", "Avanço Rocha Negra" }
    for index, id in ipairs({ "elwynn_westbrook", "elwynn_goldshire", "elwynn_tower_of_azora",
        "elwynn_ridgepoint", "elwynn_mirror_lake", "elwynn_fargodeep",
        "elwynn_jerods_landing", "elwynn_stone_cairn", "elwynn_eastvale",
        "elwynn_invasion_camp" }) do L.ZONE_NAMES[id] = elwynn[index] end
elseif locale == "zhCN" then
    local zones = {
        stromgarde = "激流堡", faldir = "法迪尔海湾", witherbark = "枯木村",
        goshek = "格沙克农场", dabyrie = "达比雷农场", refuge = "避难谷地",
        highperch = "萨多尔大桥", newstead = "索拉丁之墙", hammerfell = "落锤镇",
        argorok = "西部禁锢法阵", loch_alliance_capital = "塞尔萨玛",
        loch_horde_capital = "莫格罗什要塞", loch_valley_of_kings = "国王谷",
        loch_south_gate_pass = "南门小径", loch_silver_stream_mine = "银泉矿洞",
        loch_algaz_post = "奥加兹岗哨", loch_farstrider_lodge = "远行者小屋",
        loch_ironband = "铁环挖掘场", loch_the_loch = "洛克湖",
        loch_stonewrought_dam = "巨石水坝", durotar_tiragarde_keep = "提拉加德城堡",
        durotar_alliance_fleet = "科卡尔峭壁", durotar_senjin_village = "森金村",
        durotar_razor_hill = "剃刀岭", durotar_deadeye_shore = "死眼海岸",
        durotar_southfury = "怒水河", durotar_spirit_rock = "试炼谷",
        durotar_thunder_ridge = "雷霆山", durotar_drygulch_ravine = "枯水谷",
        durotar_dranosh_blockade = "奥格瑞玛入口", ash_astranaar = "阿斯特兰纳",
        ash_iris_lake = "伊瑞斯湖", ash_raynewood = "林中树居",
        ash_night_run = "夜道谷", ash_bloodtooth_camp = "血牙营地",
        ash_silverwind = "银风避难所", ash_mystral_lake = "密斯特拉湖",
        ash_fallen_sky_lake = "坠星湖", ash_dor_danil = "朵丹尼尔兽穴",
        ash_splintertree = "碎木岗哨", ash_maestra = "迈斯特拉岗哨",
        ash_zoram_strand = "佐拉姆海岸", ash_darkshore_road = "黑海岸之路",
        ash_aessina = "艾森娜神殿", ash_stardust = "星尘废墟",
    }
    for id, name in pairs(zones) do L.ZONE_NAMES[id] = name end
    local elwynn = { "西泉要塞", "闪金镇", "阿祖拉之塔", "山巅之塔", "水晶湖",
        "法戈第矿洞", "杰罗德码头", "石碑湖", "东谷伐木场", "黑石前哨" }
    for index, id in ipairs({ "elwynn_westbrook", "elwynn_goldshire", "elwynn_tower_of_azora",
        "elwynn_ridgepoint", "elwynn_mirror_lake", "elwynn_fargodeep",
        "elwynn_jerods_landing", "elwynn_stone_cairn", "elwynn_eastvale",
        "elwynn_invasion_camp" }) do L.ZONE_NAMES[id] = elwynn[index] end
end

-- Help lines and the domination bar tooltip.
-- { /ov map, /ov network,
--   domination rule, victories header, no victory, "%s ago", reset line }
local uiTexts = {
    enUS = { "|cFFFFFF00/ov map [full||compact||off]|r: World map display (also the Overlord button in the map's corner)",
        "|cFFFFFF00/ov network|r: Network report (|cFFFFFF00/ov relay|r: relay details)",
        "Taking the enemy capital wins a front: +1% for the winning faction.",
        "Front victories this week", "No front victory yet this week.", "%s ago",
        "Resets in %s (every week, on your region's schedule)." },
    frFR = { "|cFFFFFF00/ov map [full||compact||off]|r : affichage de la carte du monde (aussi le bouton Overlord dans le coin de la carte)",
        "|cFFFFFF00/ov network|r : rapport réseau (|cFFFFFF00/ov relay|r : détail du relais)",
        "Prendre la capitale ennemie remporte un front : +1 % pour la faction gagnante.",
        "Victoires de front cette semaine", "Aucune victoire de front cette semaine pour l'instant.", "il y a %s",
        "Remise à zéro dans %s (chaque semaine, à l'heure de votre région)." },
    esES = { "|cFFFFFF00/ov map [full||compact||off]|r: visualización del mapa del mundo (también el botón de Overlord en la esquina del mapa)",
        "|cFFFFFF00/ov network|r: informe de red (|cFFFFFF00/ov relay|r: detalle del relé)",
        "Tomar la capital enemiga gana un frente: +1 % para la facción ganadora.",
        "Victorias de frente esta semana", "Aún no hay victorias de frente esta semana.", "hace %s",
        "Se reinicia en %s (cada semana, según el horario de tu región)." },
    deDE = { "|cFFFFFF00/ov map [full||compact||off]|r: Weltkartenanzeige (auch der Overlord-Knopf in der Kartenecke)",
        "|cFFFFFF00/ov network|r: Netzwerkbericht (|cFFFFFF00/ov relay|r: Relay-Details)",
        "Die Einnahme der feindlichen Hauptstadt gewinnt eine Front: +1 % für die siegreiche Fraktion.",
        "Frontsiege diese Woche", "Diese Woche noch kein Frontsieg.", "vor %s",
        "Zurückgesetzt in %s (jede Woche, nach dem Zeitplan eurer Region)." },
    ruRU = { "|cFFFFFF00/ov map [full||compact||off]|r: отображение карты мира (также кнопка Overlord в углу карты)",
        "|cFFFFFF00/ov network|r: отчёт о сети (|cFFFFFF00/ov relay|r: подробности ретрансляции)",
        "Взятие вражеской столицы приносит победу на фронте: +1 % победившей фракции.",
        "Победы на фронтах на этой неделе", "На этой неделе побед на фронтах пока нет.", "%s назад",
        "Сброс через %s (каждую неделю, по расписанию вашего региона)." },
    ptBR = { "|cFFFFFF00/ov map [full||compact||off]|r: exibição do mapa-múndi (também o botão do Overlord no canto do mapa)",
        "|cFFFFFF00/ov network|r: relatório de rede (|cFFFFFF00/ov relay|r: detalhes do relé)",
        "Tomar a capital inimiga vence uma frente: +1 % para a facção vencedora.",
        "Vitórias de frente nesta semana", "Nenhuma vitória de frente nesta semana ainda.", "há %s",
        "Reinicia em %s (toda semana, no horário da sua região)." },
    zhCN = { "|cFFFFFF00/ov map [full||compact||off]|r：世界地图显示（也可用地图角落的 Overlord 按钮）",
        "|cFFFFFF00/ov network|r：网络报告（|cFFFFFF00/ov relay|r：中继详情）",
        "攻下敌方主城即赢得该战线：获胜阵营 +1%。",
        "本周战线胜利", "本周尚无战线胜利。", "%s前",
        "%s后重置（每周按你所在地区的时间）。" },
}
uiTexts.esMX = uiTexts.esES
local ut = uiTexts[locale] or uiTexts.enUS
L.HELP_MAP, L.HELP_NETWORK = ut[1], ut[2]
L.DOM_TIP_RULE, L.DOM_TIP_VICTORIES, L.DOM_TIP_NONE, L.DOM_TIP_AGO, L.DOM_TIP_RESET =
    ut[3], ut[4], ut[5], ut[6], ut[7]

-- Leaderboard: weekly capturers and rivalries view (keeps and outposts).
-- { button title, button text, back, capturers column, rivalries column,
--   no capturer, no rivalry }
local sitesWeekTexts = {
    enUS = { "Capturers and rivalries",
        "This week's keep and outpost captures: who took the most, and which guild took sites from which.",
        "Back to keeps and outposts", "Capturers this week", "Rivalries (took from)",
        "No keep or outpost taken this week yet.", "No site has changed faction this week yet." },
    frFR = { "Conquérants et rivalités",
        "Les prises de forts et d'avant-postes de la semaine : qui en a pris le plus, et quelle guilde a pris des sites à quelle autre.",
        "Retour aux forts et avant-postes", "Conquérants de la semaine", "Rivalités (a pris à)",
        "Aucun fort ni avant-poste pris cette semaine pour l'instant.", "Aucun site n'a encore changé de faction cette semaine." },
    esES = { "Conquistadores y rivalidades",
        "Las tomas de fortalezas y avanzadas de la semana: quién tomó más y qué hermandad arrebató sitios a cuál.",
        "Volver a fortalezas y avanzadas", "Conquistadores de la semana", "Rivalidades (arrebató a)",
        "Aún no se ha tomado ninguna fortaleza ni avanzada esta semana.", "Ningún sitio ha cambiado de facción esta semana." },
    deDE = { "Eroberer und Rivalitäten",
        "Die Festungs- und Außenposteneroberungen der Woche: wer am meisten erobert hat und welche Gilde wem Orte abgenommen hat.",
        "Zurück zu Festungen und Außenposten", "Eroberer der Woche", "Rivalitäten (nahm ab)",
        "Diese Woche wurde noch keine Festung und kein Außenposten erobert.", "Diese Woche hat noch kein Ort die Fraktion gewechselt." },
    ruRU = { "Захватчики и соперничество",
        "Захваты крепостей и аванпостов за неделю: кто захватил больше всех и какая гильдия отбирала точки у какой.",
        "Назад к крепостям и аванпостам", "Захватчики недели", "Соперничество (отобрал у)",
        "На этой неделе ещё не захвачено ни одной крепости или аванпоста.", "На этой неделе ни одна точка ещё не сменила фракцию." },
    ptBR = { "Conquistadores e rivalidades",
        "As tomadas de fortalezas e postos avançados da semana: quem tomou mais e qual guilda tomou locais de qual.",
        "Voltar a fortalezas e postos avançados", "Conquistadores da semana", "Rivalidades (tomou de)",
        "Nenhuma fortaleza ou posto avançado tomado nesta semana ainda.", "Nenhum local mudou de facção nesta semana ainda." },
    zhCN = { "占领者与宿敌",
        "本周要塞和前哨的占领情况：谁占领得最多，以及哪个公会从哪个公会手中夺走了据点。",
        "返回要塞和前哨", "本周占领者", "宿敌（夺自）",
        "本周尚无要塞或前哨被占领。", "本周尚无据点易主。" },
}
sitesWeekTexts.esMX = sitesWeekTexts.esES
local sw = sitesWeekTexts[locale] or sitesWeekTexts.enUS
L.SITES_WEEK_TIP_TITLE, L.SITES_WEEK_TIP_BODY, L.SITES_WEEK_BACK = sw[1], sw[2], sw[3]
L.SITES_WEEK_COL_CAPTURERS, L.SITES_WEEK_COL_RIVALRIES = sw[4], sw[5]
L.SITES_WEEK_EMPTY_CAPTURERS, L.SITES_WEEK_EMPTY_RIVALRIES = sw[6], sw[7]

-- 2.12.0: one front per day, on trial (Fronts.ONE_FRONT_PER_DAY), and the bar of its kills (KillBar.lua).
local dayFrontTexts = {
    enUS = {
        NEXT_OBJECTIVE_DAY_FRONT = "Front of the day: the only war front open today.",
        DAY_FRONT_ENDS_IN = "Closes in %d min",
        DAY_FRONT_CLOSED = "This front is closed today. Open: %s",
        DAY_FRONT_CLOSED_SHORT = "Closed today. Open: %s",
        UI_CAPTURE_CLOSED = "Closed today: its points cannot be captured until its day comes.",
        FRONT_CLOSED_TAG = "(closed)",
        KILLBAR_TITLE = "Honorable kills today: %s",
        KILLBAR_TIP_RULE = "Honorable kills made on this front today by players with an up-to-date Overlord. During a fight, the other side's count can be a few minutes late.",
        KILLBAR_TIP_SHOW = "For show: it changes neither domination nor ranking.",
        KILLBAR_TIP_NEXT = "Starts again with the next front, in %s.",
        POPUP_ONE_FRONT_TITLE = "One front per day",
        POPUP_ONE_FRONT_BODY = "A one- or two-week trial: a single war front is open each day, the same for everybody. The others are closed: no captures, no victories there.\n\n- The front changes every day at the hour of your region's weekly reset. A capture not finished by then is lost.\n- Next Objective, on the left of the panel, names the front of the day.\n- Under the domination bar, a second bar counts the honorable kills made on it today.\n- Guild Keeps and all outposts stay open, on closed fronts too.\n- Everybody must update: older versions no longer share front captures with you.",
    },
    frFR = {
        NEXT_OBJECTIVE_DAY_FRONT = "Front du jour : le seul front de guerre ouvert aujourd’hui.",
        DAY_FRONT_ENDS_IN = "Ferme dans %d min",
        DAY_FRONT_CLOSED = "Ce front est fermé aujourd’hui. Ouvert : %s",
        DAY_FRONT_CLOSED_SHORT = "Fermé aujourd’hui. Ouvert : %s",
        UI_CAPTURE_CLOSED = "Fermé aujourd’hui : ses points ne se capturent pas avant son jour.",
        FRONT_CLOSED_TAG = "(fermé)",
        KILLBAR_TITLE = "Victoires honorables du jour : %s",
        KILLBAR_TIP_RULE = "Victoires honorables faites aujourd'hui sur ce front par les joueurs dont Overlord est à jour. Pendant un combat, le compte de l'autre camp peut avoir quelques minutes de retard.",
        KILLBAR_TIP_SHOW = "Pour l'affichage seulement : ne change ni la domination ni le classement.",
        KILLBAR_TIP_NEXT = "Repart de zéro avec le prochain front, dans %s.",
        POPUP_ONE_FRONT_TITLE = "Un front par jour",
        POPUP_ONE_FRONT_BODY = "Un essai d’une ou deux semaines : un seul front de guerre est ouvert chaque jour, le même pour tout le monde. Les autres sont fermés : ni capture ni victoire.\n\n- Le front change chaque jour à l’heure du reset hebdomadaire de votre région. Une capture non terminée est alors perdue.\n- Prochain objectif, à gauche du panneau, nomme le front du jour.\n- Sous la barre de domination, une seconde barre compte les victoires honorables du jour sur ce front.\n- Les forts de guilde et tous les avant-postes restent ouverts, même sur les fronts fermés.\n- Mise à jour obligatoire : les anciennes versions ne partagent plus les captures de front.",
    },
    esES = {
        NEXT_OBJECTIVE_DAY_FRONT = "Frente del día: el único frente de guerra abierto hoy.",
        DAY_FRONT_ENDS_IN = "Cierra en %d min",
        DAY_FRONT_CLOSED = "Este frente está cerrado hoy. Abierto: %s",
        DAY_FRONT_CLOSED_SHORT = "Cerrado hoy. Abierto: %s",
        UI_CAPTURE_CLOSED = "Cerrado hoy: sus puntos no se pueden capturar hasta que llegue su día.",
        FRONT_CLOSED_TAG = "(cerrado)",
        KILLBAR_TITLE = "Muertes honorables de hoy: %s",
        KILLBAR_TIP_RULE = "Muertes honorables logradas hoy en este frente por jugadores con Overlord actualizado. Durante un combate, la cuenta del otro bando puede llevar unos minutos de retraso.",
        KILLBAR_TIP_SHOW = "Solo informativo: no cambia ni la dominación ni la clasificación.",
        KILLBAR_TIP_NEXT = "Vuelve a empezar con el próximo frente, en %s.",
        POPUP_ONE_FRONT_TITLE = "Un frente al día",
        POPUP_ONE_FRONT_BODY = "Una prueba de una o dos semanas: cada día se abre un solo frente de guerra, el mismo para todos. Los demás están cerrados: sin capturas ni victorias.\n\n- El frente cambia cada día a la hora del reinicio semanal de tu región. Una captura sin terminar se pierde.\n- Próximo objetivo, a la izquierda del panel, indica el frente del día.\n- Bajo la barra de dominación, otra barra cuenta las muertes honorables de hoy en ese frente.\n- Las fortalezas de hermandad y todas las avanzadas siguen abiertas, también en los frentes cerrados.\n- Hay que actualizar: las versiones antiguas ya no comparten las capturas de los frentes.",
    },
    deDE = {
        NEXT_OBJECTIVE_DAY_FRONT = "Front des Tages: die einzige heute offene Kriegsfront.",
        DAY_FRONT_ENDS_IN = "Schließt in %d Min.",
        DAY_FRONT_CLOSED = "Diese Front ist heute geschlossen. Offen: %s",
        DAY_FRONT_CLOSED_SHORT = "Heute geschlossen. Offen: %s",
        UI_CAPTURE_CLOSED = "Heute geschlossen: ihre Punkte sind bis zu ihrem Tag nicht eroberbar.",
        FRONT_CLOSED_TAG = "(geschlossen)",
        KILLBAR_TITLE = "Ehrenhafte Siege heute: %s",
        KILLBAR_TIP_RULE = "Ehrenhafte Siege, die heute an dieser Front von Spielern mit aktuellem Overlord errungen wurden. Während eines Kampfes kann die Zahl der Gegenseite einige Minuten nachhinken.",
        KILLBAR_TIP_SHOW = "Nur zur Anzeige: ändert weder Dominanz noch Rangliste.",
        KILLBAR_TIP_NEXT = "Beginnt mit der nächsten Front von vorn, in %s.",
        POPUP_ONE_FRONT_TITLE = "Eine Front pro Tag",
        POPUP_ONE_FRONT_BODY = "Ein Test für ein bis zwei Wochen: Jeden Tag ist nur eine Kriegsfront offen, für alle dieselbe. Die anderen sind geschlossen: keine Eroberungen, keine Siege.\n\n- Die Front wechselt täglich zur Uhrzeit des Wochenresets eurer Region. Eine unfertige Eroberung ist dann verloren.\n- Nächstes Ziel, links am Panel, nennt die Front des Tages.\n- Unter der Dominanzleiste zählt eine zweite Leiste die ehrenhaften Siege des Tages an dieser Front.\n- Gildenfestungen und alle Außenposten bleiben offen, auch an geschlossenen Fronten.\n- Alle müssen aktualisieren: Ältere Versionen teilen keine Front-Eroberungen mehr.",
    },
    ruRU = {
        NEXT_OBJECTIVE_DAY_FRONT = "Фронт дня: сегодня открыт только он.",
        DAY_FRONT_ENDS_IN = "Закроется через %d мин.",
        DAY_FRONT_CLOSED = "Этот фронт сегодня закрыт. Открыт: %s",
        DAY_FRONT_CLOSED_SHORT = "Сегодня закрыт. Открыт: %s",
        UI_CAPTURE_CLOSED = "Сегодня закрыт: его точки нельзя захватить до его дня.",
        FRONT_CLOSED_TAG = "(закрыт)",
        KILLBAR_TITLE = "Почётные победы за сегодня: %s",
        KILLBAR_TIP_RULE = "Почётные победы, одержанные сегодня на этом фронте игроками с актуальной версией Overlord. Во время боя счёт другой стороны может отставать на несколько минут.",
        KILLBAR_TIP_SHOW = "Только для показа: не влияет ни на господство, ни на рейтинг.",
        KILLBAR_TIP_NEXT = "Начнётся заново со следующим фронтом, через %s.",
        POPUP_ONE_FRONT_TITLE = "Один фронт в день",
        POPUP_ONE_FRONT_BODY = "Проба на одну-две недели: каждый день открыт только один фронт, общий для всех. Остальные закрыты: ни захватов, ни побед.\n\n- Фронт меняется каждый день в час недельного сброса вашего региона. Незавершённый захват пропадает.\n- «Следующая цель» слева от панели называет фронт дня.\n- Под полосой господства вторая полоса считает почётные победы за сегодня на этом фронте.\n- Крепости гильдий и все аванпосты открыты всегда, даже на закрытых фронтах.\n- Обновление обязательно: старые версии больше не делятся захватами на фронтах.",
    },
    ptBR = {
        NEXT_OBJECTIVE_DAY_FRONT = "Frente do dia: a única frente de guerra aberta hoje.",
        DAY_FRONT_ENDS_IN = "Fecha em %d min",
        DAY_FRONT_CLOSED = "Esta frente está fechada hoje. Aberta: %s",
        DAY_FRONT_CLOSED_SHORT = "Fechada hoje. Aberta: %s",
        UI_CAPTURE_CLOSED = "Fechada hoje: os pontos dela não podem ser capturados até o dia dela.",
        FRONT_CLOSED_TAG = "(fechada)",
        KILLBAR_TITLE = "Vitórias honrosas de hoje: %s",
        KILLBAR_TIP_RULE = "Vitórias honrosas obtidas hoje nesta frente por jogadores com o Overlord atualizado. Durante um combate, a contagem do outro lado pode atrasar alguns minutos.",
        KILLBAR_TIP_SHOW = "Apenas informativo: não altera a dominação nem a classificação.",
        KILLBAR_TIP_NEXT = "Recomeça com a próxima frente, em %s.",
        POPUP_ONE_FRONT_TITLE = "Uma frente por dia",
        POPUP_ONE_FRONT_BODY = "Um teste de uma ou duas semanas: a cada dia só uma frente de guerra fica aberta, a mesma para todos. As outras ficam fechadas: sem capturas nem vitórias.\n\n- A frente muda todos os dias no horário do reinício semanal da sua região. Uma captura não terminada é perdida.\n- Próximo objetivo, à esquerda do painel, mostra a frente do dia.\n- Sob a barra de dominação, uma segunda barra conta as vitórias honrosas do dia nessa frente.\n- As fortalezas de guilda e todos os postos continuam abertos, mesmo nas frentes fechadas.\n- Todos precisam atualizar: versões antigas não compartilham mais as capturas das frentes.",
    },
    zhCN = {
        NEXT_OBJECTIVE_DAY_FRONT = "今天唯一开放的战线",
        DAY_FRONT_ENDS_IN = "%d 分钟后关闭",
        DAY_FRONT_CLOSED = "此战线今天关闭。开放：%s",
        DAY_FRONT_CLOSED_SHORT = "今天关闭。开放：%s",
        UI_CAPTURE_CLOSED = "今天关闭：轮到它之前无法占领其据点。",
        FRONT_CLOSED_TAG = "（关闭）",
        KILLBAR_TITLE = "今日荣誉击杀：%s",
        KILLBAR_TIP_RULE = "今日使用最新版 Overlord 的玩家在此战线取得的荣誉击杀。战斗期间，对方阵营的数字可能延迟几分钟。",
        KILLBAR_TIP_SHOW = "仅供显示：不影响统治度或排名。",
        KILLBAR_TIP_NEXT = "%s后随下一条战线重新开始。",
        POPUP_ONE_FRONT_TITLE = "每天一条战线",
        POPUP_ONE_FRONT_BODY = "为期一到两周的测试：每天只开放一条战线，所有人相同。其他战线关闭：无法占领，也没有胜利。\n\n- 战线每天在你所在地区每周重置的钟点轮换。届时未完成的占领会失效。\n- 面板左侧的“下一个目标”显示每日战线。\n- 统治条下方的第二条显示今天在该战线取得的荣誉击杀。\n- 公会要塞和所有前哨照常开放，关闭的战线上也一样。\n- 所有人都必须更新：旧版本不再与你共享战线占领。",
    },
}
dayFrontTexts.esMX = dayFrontTexts.esES
for key, text in pairs(dayFrontTexts[locale] or dayFrontTexts.enUS) do L[key] = text end
