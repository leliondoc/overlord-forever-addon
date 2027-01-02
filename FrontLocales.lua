-- Names for the Forever Redridge, Hillsbrad, Tanaris, Riverglades, Dun Morogh and Tirisfal fronts.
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
-- Dun Morogh: { zone, Gates of Ironforge, Helm's Bed Lake, Iceflow Lake, The Grizzled Den, The Tundrid
--   Hills, Gol'Bolar Quarry, Ironband's Compound, Misty Pine Refuge, Amberstill Ranch, North Gate
--   Pass }. Client AreaTable names.
local dunMoroghNames = {
    enUS = { "Dun Morogh", "Gates of Ironforge", "Helm's Bed Lake", "Iceflow Lake", "The Grizzled Den",
        "The Tundrid Hills", "Gol'Bolar Quarry", "Ironband's Compound", "Misty Pine Refuge",
        "Amberstill Ranch", "North Gate Pass" },
    frFR = { "Dun Morogh", "Portes de Forgefer", "Lac du Lit d'Helm", "Lac glacial", "L'antre Gris",
        "Les Collines de Tundrid", "Carrière de Gol'Bolar", "Base d'Ironband", "Refuge de Brumepins",
        "Ferme des Amberstill", "Passage de la porte Nord" },
    esES = { "Dun Morogh", "Puertas de Forjaz", "Lago de Helm", "Lago Glacial", "El Cubil Pardo",
        "Las Colinas Tundra", "Cantera de Gol'Bolar", "Complejo Vetaferro", "Refugio Pinobruma",
        "Granja de Semperámbar", "Paso de la Puerta Norte" },
    deDE = { "Dun Morogh", "Tore von Ironforge", "Helmsbedsee", "Iceflowsee", "Der Graufelsbau",
        "Die Tundrid-Hügel", "Steinbruch Gol'Bolar", "Ironbands Truppenlager", "Nebelfichtenzuflucht",
        "Amberstill-Ranch", "Nordtorpass" },
    ruRU = { "Дун Морог", "Врата Стальгорна", "Озеро Хельмово Ложе", "Заледеневшее озеро", "Серая берлога",
        "Холмы Тандрид", "Карьер Гол'Болар", "Мастерская Сталекрута", "Сторожка у заснеженной сосны",
        "Ферма Янтарленов", "Северные врата" },
    ptBR = { "Dun Morogh", "Portões de Altaforja", "Lago Helm", "Lago Nevado", "Covil Cinzento",
        "Montes Túndricos", "Pedreira Gol'Bolar", "Complexo de Bandaferro", "Refúgio Pinhal das Brumas",
        "Rancho Ambarmanso", "Desfiladeiro do Portão Norte" },
    zhCN = { "丹莫罗", "铁炉堡大门", "盔枕湖", "涌冰湖", "灰色洞穴", "冻土岭", "古博拉采掘场", "铁环营地", "雾松避难所",
        "冻石农场", "北门小径" },
}
dunMoroghNames.esMX = dunMoroghNames.esES
local dm = dunMoroghNames[locale] or dunMoroghNames.enUS
L.FRONT_DUN_MOROGH_NAME = dm[1]
L.FRONT_DUN_MOROGH_DROPDOWN = dm[1]
for index, id in ipairs({ "dm_gates", "dm_helmsbed", "dm_iceflow", "dm_grizzled", "dm_tundrid",
    "dm_golbolar", "dm_ironband", "dm_misty", "dm_amberstill", "dm_north_pass" }) do
    L.ZONE_NAMES[id] = dm[index + 1]
end
-- Darkshore: { zone, Auberdine, The Master's Glaive, Ameth'Aran, Twilight Vale, Grove of the
--   Ancients, Blackwood Den, The Long Wash, Twilight Shore, Wildbend River, Remtravel's
--   Excavation }. Client AreaTable names.
local darkshoreNames = {
    enUS = { "Darkshore", "Auberdine", "The Master's Glaive", "Ameth'Aran", "Twilight Vale",
        "Grove of the Ancients", "Blackwood Den", "The Long Wash", "Twilight Shore", "Wildbend River",
        "Remtravel's Excavation" },
    frFR = { "Sombrivage", "Auberdine", "Le Glaive du Maître", "Ameth'Aran", "Vallée du Crépuscule",
        "Bosquet des Anciens", "Tanière des Noirbois", "Le Lent reflux", "Rivage du Crépuscule", "La Sinueuse",
        "Excavations de Remtravel" },
    esES = { "Costa Oscura", "Auberdine", "La Espada del Maestro", "Ameth'Aran", "Vega Crepuscular",
        "Páramo de los Ancianos", "Cubil del Bosque Negro", "Playa del Oleaje", "Orilla Crepuscular", "Río Culebra",
        "Excavación de Tripirrem" },
    deDE = { "Dunkelküste", "Auberdine", "Die Meistergleve", "Ameth'Aran", "Zwielichttal",
        "Der Hain der Uralten", "Bau der Schwarzfelle", "Der lange Strand", "Zwielichtufer", "Der Wildbend",
        "Remtravels Ausgrabung" },
    ruRU = { "Темные берега", "Аубердин", "Меч Властителя", "Амет'Аран", "Сумеречная долина",
        "Роща Древних", "Берлога в Чернолесье", "Длинный пролив", "Сумеречная Излучина", "Петляющая река",
        "Раскопки рассеянного геолога" },
    ptBR = { "Costa Negra", "Auberdine", "Glaive do Mestre", "Ameth'Aran", "Vale do Crepúsculo",
        "Bosque dos Ancientes", "Antro dos Bosqueneros", "Praia da Ressaca", "Costa do Crepúsculo", "Rio Crenado",
        "Escavação de Trilheiro" },
    zhCN = { "黑海岸", "奥伯丁", "主宰之剑", "亚米萨兰", "暮光谷", "古树之林", "黑木洞穴", "长桥码头", "暮光海滩", "急弯河",
        "雷姆塔维尔挖掘场" },
}
darkshoreNames.esMX = darkshoreNames.esES
local dk = darkshoreNames[locale] or darkshoreNames.enUS
L.FRONT_DARKSHORE_NAME = dk[1]
L.FRONT_DARKSHORE_DROPDOWN = dk[1]
for index, id in ipairs({ "dks_auberdine", "dks_glaive", "dks_amethara", "dks_vale", "dks_grove",
    "dks_blackwood", "dks_wash", "dks_shore", "dks_wildbend", "dks_remtravel" }) do
    L.ZONE_NAMES[id] = dk[index + 1]
end

-- Stonetalon Mountains: { zone, Stonetalon Peak, Sun Rock Retreat, north of Mirkfallon Lake (Overlord's
--   own name), Mirkfallon Lake, Charred Vale Pass (own name), The Charred Vale, The Talondeep Path,
--   Blackwolf River, Windshear Crag, Sun Rock Crossroads (own name: the fork below the retreat) }.
local stonetalonNames = {
    enUS = { "Stonetalon Mountains", "Stonetalon Peak", "Sun Rock Retreat", "North of Mirkfallon Lake", "Mirkfallon Lake",
        "Charred Vale Pass", "The Charred Vale", "The Talondeep Path", "Blackwolf River", "Windshear Crag", "Sun Rock Crossroads" },
    frFR = { "Les Serres-Rocheuses", "Pic des Serres-Rocheuses", "Retraite de Roche-Soleil", "Nord du lac Mirkfallon", "Lac Mirkfallon",
        "Col du Val calciné", "Le Val calciné", "La Perce des Serres", "Fleuve Loup-noir", "Combe des Cisailles", "Carrefour de Roche-Soleil" },
    esES = { "Sierra Espolón", "Cima del Espolón", "Refugio Roca del Sol", "Norte del lago Mirkfallon", "Lago Mirkfallon",
        "Paso de la Vega Carbonizada", "La Vega Carbonizada", "El Paso del Espolón", "Río Lobonegro", "Risco Cortaviento", "Cruce de Roca del Sol" },
    deDE = { "Steinkrallengebirge", "Der Steinkrallengipfel", "Sonnenfelsrückzug", "Nördlich des Mirkfallonsees", "Mirkfallonsee",
        "Pass zum Verbrannten Tal", "Das Verbrannte Tal", "Der Steinkrallenpfad", "Schwarzwolfschnellen", "Die Scherwindklippe", "Sonnenfelskreuzung" },
    ruRU = { "Когтистые горы", "Пик Каменного Когтя", "Приют у Солнечного Камня", "К северу от Мутного озера", "Мутное озеро",
        "Перевал Обугленной долины", "Обугленная долина", "Туннель Когтя", "Река Черного Волка", "Утес Ветрорезов", "Перекресток у Солнечного Камня" },
    ptBR = { "Cordilheira das Torres de Pedra", "Pico das Torres de Pedra", "Retiro Rocha do Sol", "Norte do Lago Mirkfallon", "Lago Mirkfallon",
        "Passo do Vale Carbonizado", "Vale Carbonizado", "Túnel Garracava", "Rio Lobo Negro", "Rochedo Cortavento", "Encruzilhada Rocha do Sol" },
    zhCN = { "石爪山脉", "石爪峰", "烈日石居", "暗色湖北岸", "暗色湖",
        "焦炭谷隘口", "焦炭谷", "石爪小径", "黑狼河", "狂风峭壁", "烈日石路口" },
}
stonetalonNames.esMX = stonetalonNames.esES
local st = stonetalonNames[locale] or stonetalonNames.enUS
L.FRONT_STONETALON_NAME = st[1]
L.FRONT_STONETALON_DROPDOWN = st[1]
for index, id in ipairs({ "stm_peak", "stm_sun_rock", "stm_lake_north", "stm_mirkfallon", "stm_vale_pass",
    "stm_charred", "stm_talondeep", "stm_blackwolf", "stm_crag", "stm_sun_rock_road" }) do
    L.ZONE_NAMES[id] = st[index + 1]
end

-- The Barrens: { zone, Honor's Stand, Far Watch Post, The Dry Hills, The Forgotten Pools, Lushwater
--   Oasis, The Stagnant Oasis, Thorn Hill, Gold Road, The Sludge Fen, Grol'dom Farm }. AreaTable names.
local barrensNames = {
    enUS = { "The Barrens", "Honor's Stand", "Far Watch Post", "The Dry Hills",
        "The Forgotten Pools", "Lushwater Oasis", "The Stagnant Oasis", "Thorn Hill",
        "Gold Road", "The Sludge Fen", "Grol'dom Farm" },
    frFR = { "Les Tarides", "Le lieu de l'Honneur", "Poste de garde extérieur", "Les Collines arides",
        "Les Bassins oubliés", "Oasis luxuriante", "L'oasis stagnante", "Colline des épines",
        "Route de l'or", "La Videfange", "Ferme de Grol'dom" },
    esES = { "Los Baldíos", "El Alto del Honor", "Avanzada del Puente", "Las Colinas Áridas",
        "Las Charcas del Olvido", "Oasis Aguaverde", "El Oasis Estancado", "Colina Espinosa",
        "Camino del Oro", "El Fangal", "Granja de Grol'dom" },
    deDE = { "Brachland", "Ehrenmal", "Farwatch-Posten", "Die trockenen Hügel",
        "Die vergessenen Teiche", "Die blühende Oase", "Die brackige Oase", "Dornenhügel",
        "Goldstraße", "Das Schlickermoor", "Grol'doms Hof" },
    ruRU = { "Степи", "Застава Чести", "Дальняя застава", "Сухие холмы",
        "Забытые пруды", "Цветущий оазис", "Застывший оазис", "Тернистый холм",
        "Золотой Путь", "Нефтяное болото", "Ферма Гроль'дома" },
    ptBR = { "Sertões", "Posto da Honra", "Posto Remoto", "Montes Áridos",
        "Os Charcos Esquecidos", "Oásis das Águas Claras", "O Oásis Estagnado", "Morro dos Espinhos",
        "Estrada do Ouro", "Charco de Lodo", "Fazenda Grol'dom" },
    zhCN = { "贫瘠之地", "荣耀岗哨", "前沿哨所", "无水岭",
        "遗忘之池", "甜水绿洲", "死水绿洲", "荆棘岭",
        "黄金之路", "淤泥沼泽", "格罗多姆农场" },
}
barrensNames.esMX = barrensNames.esES
local ba = barrensNames[locale] or barrensNames.enUS
L.FRONT_BARRENS_NAME = ba[1]
L.FRONT_BARRENS_DROPDOWN = ba[1]
for index, id in ipairs({ "bar_honors_stand", "bar_far_watch", "bar_dry_hills", "bar_forgotten_pools", "bar_lushwater",
    "bar_stagnant", "bar_thorn_hill", "bar_gold_road", "bar_sludge_fen", "bar_groldom" }) do
    L.ZONE_NAMES[id] = ba[index + 1]
end

-- Tirisfal Glades: { zone, Crusader Outpost, Ruins of Lordaeron, The North Coast, Garren's Haunt,
--   Agamand Mills, Solliden Farmstead, Nightmare Vale, Brightwater Lake, Brill, Cold Hearth Manor }.
--   Client AreaTable names.
local tirisfalNames = {
    enUS = { "Tirisfal Glades", "Crusader Outpost", "Ruins of Lordaeron", "The North Coast", "Garren's Haunt",
        "Agamand Mills", "Solliden Farmstead", "Nightmare Vale", "Brightwater Lake", "Brill",
        "Cold Hearth Manor" },
    frFR = { "Clairières de Tirisfal", "Avant-poste des Croisés", "Ruines de Lordaeron", "La Côte nord",
        "Antre de Garren", "Moulins d'Agamand", "Ferme des Solliden", "Vallée des cauchemars",
        "Lac Etincelant", "Brill", "Manoir du Foyer froid" },
    esES = { "Claros de Tirisfal", "Avanzada de los Cruzados", "Ruinas de Lordaeron", "La Costa Norte",
        "Granja de Garren", "Molinos de Agamand", "Hacienda Solliden", "Vega Pesadilla", "Lago Aguasclaras",
        "Rémol", "Mansión Friogar" },
    deDE = { "Tirisfal", "Außenposten der Kreuzzügler", "Ruinen von Lordaeron", "Die Nordküste",
        "Garrens Schlupfwinkel", "Agamands Mühlen", "Sollidens Bauernhof", "Alptraumtal", "Blendwassersee",
        "Brill", "Coldhearth-Anwesen" },
    ruRU = { "Тирисфальские леса", "Застава Алого Ордена", "Руины Лордерона", "Северное побережье",
        "Ферма Гаррена", "Мельницы Агамондов", "Ферма Соллидена", "Долина Кошмаров", "Озеро Ясноводное",
        "Брилл", "Поместье \"Остывший Очаг\"" },
    ptBR = { "Clareiras de Tirisfal", "Guarita dos Cruzados", "Ruínas de Lordaeron", "Costa Norte",
        "Sítio dos Garren", "Moinhos dos Agamand", "Fazenda dos Solliden", "Vale do Pesadelo",
        "Lago Águas Claras", "Montalvo", "Casarão Lar Glacial" },
    zhCN = { "提瑞斯法林地", "十字军前哨", "洛丹伦废墟", "北部海岸", "加伦鬼屋", "阿加曼德磨坊", "索利丹农场", "噩梦谷",
        "澈水湖", "布瑞尔", "炉灰庄园" },
}
tirisfalNames.esMX = tirisfalNames.esES
local ti = tirisfalNames[locale] or tirisfalNames.enUS
L.FRONT_TIRISFAL_NAME = ti[1]
L.FRONT_TIRISFAL_DROPDOWN = ti[1]
for index, id in ipairs({ "tir_crusader", "tir_lordaeron", "tir_north_coast", "tir_garren", "tir_agamand",
    "tir_solliden", "tir_nightmare", "tir_brightwater", "tir_brill", "tir_cold_hearth" }) do
    L.ZONE_NAMES[id] = ti[index + 1]
end
if locale == "esMX" then L.ZONE_NAMES.tir_cold_hearth = "Mansión Fríogar" end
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

-- The moving front (Campaign.lua): one front open on each continent, the announcements and banners, and
-- the bar of the kills made on the open fronts (KillBar.lua).
local campaignTexts = {
    enUS = {
        NEXT_OBJECTIVE_DAY_FRONT = "Open front: the only one open on this continent.",
        DAY_FRONT_CLOSED = "This front is not open. Open on this continent: %s",
        DAY_FRONT_CLOSED_SHORT = "Not open. Open: %s",
        UI_CAPTURE_CLOSED = "Not open: its points can be captured when the front line reaches it.",
        UI_CAPTURE_OFF_ROAD = "Not on the road of the war: its points stay closed.",
        FRONT_CLOSED_TAG = "(closed)",
        FRONT_HELD_TAG = "(held: %s)",
        KILLBAR_TITLE = "Honorable kills: %s",
        KILLBAR_TIP_TITLE = "Honorable kills of the open fronts",
        KILLBAR_TIP_RULE = "Honorable kills made since each front opened, by players with an up-to-date Overlord. The bar starts again when the front moves, and follows the siege of a city. During a fight, the other side's count can be a few minutes late.",
        KILLBAR_TIP_SHOW = "For show: it changes neither domination nor ranking.",
        CAMPAIGN_FRONT_MOVED = "%s takes %s. The front moves to %s.",
        CAMPAIGN_CITY_SIEGE = "%s is besieged for %d min: kill %s!",
        CAMPAIGN_CITY_SIEGE_DEFEND = "%s is besieged for %d min: protect %s!",
        CAMPAIGN_CITY_FALLEN = "%s has fallen! %s is slain.",
        CAMPAIGN_CITY_OVER = "%s held out! The front falls back to %s.",
        CAMPAIGN_RESTARTS = "The campaign starts again in %s.",
        CAMPAIGN_LINE_FIXED = "The front line was corrected: the war is in %s.",
        CAMPAIGN_ASSAULT_AT = "Assault on the capital possible at %s",
        CAMPAIGN_CITY_GOAL_ATTACK = "Kill %s in %s: %d min left",
        CAMPAIGN_CITY_GOAL_DEFEND = "Protect %s in %s: %d min left",
        CAMPAIGN_BANNER_HELD = "Held by: %s. Open on this continent: %s",
        CAMPAIGN_TIP_OPEN = "Open for %s",
        CAMPAIGN_TIP_NEXT = "Opens if the %s wins %s",
        CAMPAIGN_EITHER = "%s or %s",
        CAMPAIGN_TIP_CITY = "Vulnerable when %s falls",
        CAMPAIGN_NOTICE_TITLE = "The War Campaign",
        CAMPAIGN_NOTICE_LEAD = "War returns to Azeroth.",
        CAMPAIGN_NOTICE_T1 = "Win the front",
        CAMPAIGN_NOTICE_B1 = "One front is open on each continent, the same for everyone. Take its points, then launch the final assault.",
        CAMPAIGN_NOTICE_T2 = "Push the line",
        CAMPAIGN_NOTICE_B2 = "Each victory opens the next front, two at the fork. The enemy can push you back.",
        CAMPAIGN_NOTICE_T3 = "Storm the capital",
        CAMPAIGN_NOTICE_B3 = "At the end of the road, the city is besieged for 60 minutes. Slay its leader!",
        CAMPAIGN_NOTICE_GO = "To war!",
        PUSH_FELL = "%s has been overrun by %s!",
        PUSH_TIP_OURS = "Our lead in kills on this road: %d/%d. At %d, this point falls to us, even with nobody on it.",
        PUSH_TIP_THEIRS = "Enemy lead in kills on this road: %d/%d. At %d, this point falls to them.",
    },
    frFR = {
        NEXT_OBJECTIVE_DAY_FRONT = "Front ouvert : le seul ouvert sur ce continent.",
        DAY_FRONT_CLOSED = "Ce front n'est pas ouvert. Ouvert sur ce continent : %s",
        DAY_FRONT_CLOSED_SHORT = "Pas ouvert. Ouvert : %s",
        UI_CAPTURE_CLOSED = "Fermé : ses points se capturent quand la ligne de front y arrive.",
        UI_CAPTURE_OFF_ROAD = "Hors des routes de la guerre : ses points restent fermés.",
        FRONT_CLOSED_TAG = "(fermé)",
        FRONT_HELD_TAG = "(tenu : %s)",
        KILLBAR_TITLE = "Victoires honorables : %s",
        KILLBAR_TIP_TITLE = "Victoires honorables des fronts ouverts",
        KILLBAR_TIP_RULE = "Victoires honorables faites depuis l'ouverture de chaque front, par les joueurs dont Overlord est à jour. La barre repart de zéro quand le front se déplace, et suit le siège d'une capitale. Pendant un combat, le compte de l'autre camp peut avoir quelques minutes de retard.",
        KILLBAR_TIP_SHOW = "Pour l'affichage seulement : ne change ni la domination ni le classement.",
        CAMPAIGN_FRONT_MOVED = "%s : victoire sur %s. La guerre se porte sur : %s.",
        CAMPAIGN_CITY_SIEGE = "%s est assiégée pendant %d min : tuez %s !",
        CAMPAIGN_CITY_SIEGE_DEFEND = "%s est assiégée pendant %d min : protégez %s !",
        CAMPAIGN_CITY_FALLEN = "%s est tombée ! %s a succombé.",
        CAMPAIGN_CITY_OVER = "%s a tenu bon ! Le front recule : %s.",
        CAMPAIGN_RESTARTS = "La campagne repart du front du milieu : %s.",
        CAMPAIGN_LINE_FIXED = "La ligne de front a été corrigée. La guerre est sur : %s.",
        CAMPAIGN_ASSAULT_AT = "Assaut de la capitale possible à %s",
        CAMPAIGN_CITY_GOAL_ATTACK = "Tuez %s à %s : encore %d min",
        CAMPAIGN_CITY_GOAL_DEFEND = "Protégez %s à %s : encore %d min",
        CAMPAIGN_BANNER_HELD = "Tenu par : %s. Ouvert sur ce continent : %s",
        CAMPAIGN_TIP_OPEN = "Ouvert depuis %s",
        CAMPAIGN_TIP_NEXT = "S'ouvre après une victoire (%s) : %s",
        CAMPAIGN_EITHER = "%s ou %s",
        CAMPAIGN_TIP_CITY = "Vulnérable quand %s tombe",
        CAMPAIGN_NOTICE_TITLE = "La campagne de guerre",
        CAMPAIGN_NOTICE_LEAD = "La guerre est de retour en Azeroth.",
        CAMPAIGN_NOTICE_T1 = "Gagnez le front",
        CAMPAIGN_NOTICE_B1 = "Un front est ouvert sur chaque continent, le même pour tous. Prenez ses points, puis lancez l'assaut final.",
        CAMPAIGN_NOTICE_T2 = "Repoussez la ligne",
        CAMPAIGN_NOTICE_B2 = "Chaque victoire ouvre la suite, deux fronts à l'embranchement. L'ennemi peut vous faire reculer.",
        CAMPAIGN_NOTICE_T3 = "Prenez la capitale",
        CAMPAIGN_NOTICE_B3 = "Au bout de la route, la ville est assiégée pendant 60 minutes. Abattez son chef !",
        CAMPAIGN_NOTICE_GO = "À la guerre !",
        PUSH_FELL = "%s : point enlevé au combat par %s !",
        PUSH_TIP_OURS = "Notre avance en morts sur cette route : %d/%d. À %d, ce point tombe pour nous, même si personne n'est dessus.",
        PUSH_TIP_THEIRS = "Avance ennemie sur cette route : %d/%d. À %d, ce point tombe pour l'ennemi.",
    },
    esES = {
        NEXT_OBJECTIVE_DAY_FRONT = "Frente abierto: el único abierto en este continente.",
        DAY_FRONT_CLOSED = "Este frente no está abierto. Abierto en este continente: %s",
        DAY_FRONT_CLOSED_SHORT = "No está abierto. Abierto: %s",
        UI_CAPTURE_CLOSED = "Cerrado: sus puntos se pueden capturar cuando la línea de frente llegue a él.",
        UI_CAPTURE_OFF_ROAD = "Fuera de los caminos de la guerra: sus puntos siguen cerrados.",
        FRONT_CLOSED_TAG = "(cerrado)",
        FRONT_HELD_TAG = "(en manos de: %s)",
        KILLBAR_TITLE = "Muertes honorables: %s",
        KILLBAR_TIP_TITLE = "Muertes honorables de los frentes abiertos",
        KILLBAR_TIP_RULE = "Muertes honorables logradas desde la apertura de cada frente por jugadores con Overlord actualizado. La barra vuelve a cero cuando el frente se mueve, y sigue el asedio de una capital. Durante un combate, la cuenta del otro bando puede llevar unos minutos de retraso.",
        KILLBAR_TIP_SHOW = "Solo informativo: no cambia ni la dominación ni la clasificación.",
        CAMPAIGN_FRONT_MOVED = "%s: victoria en %s. El frente pasa a %s.",
        CAMPAIGN_CITY_SIEGE = "%s está sitiada durante %d min: ¡mata a %s!",
        CAMPAIGN_CITY_SIEGE_DEFEND = "%s está sitiada durante %d min: ¡protege a %s!",
        CAMPAIGN_CITY_FALLEN = "¡%s ha caído! %s ha muerto.",
        CAMPAIGN_CITY_OVER = "¡%s ha resistido! El frente retrocede a %s.",
        CAMPAIGN_RESTARTS = "La campaña vuelve a empezar en %s.",
        CAMPAIGN_LINE_FIXED = "Se ha corregido la línea de frente: la guerra está en %s.",
        CAMPAIGN_ASSAULT_AT = "Asalto a la capital posible a las %s",
        CAMPAIGN_CITY_GOAL_ATTACK = "Mata a %s en %s: quedan %d min",
        CAMPAIGN_CITY_GOAL_DEFEND = "Protege a %s en %s: quedan %d min",
        CAMPAIGN_BANNER_HELD = "En manos de: %s. Abierto en este continente: %s",
        CAMPAIGN_TIP_OPEN = "Abierto desde hace %s",
        CAMPAIGN_TIP_NEXT = "Se abre tras una victoria (%s): %s",
        CAMPAIGN_EITHER = "%s o %s",
        CAMPAIGN_TIP_CITY = "Vulnerable cuando caiga %s",
        CAMPAIGN_NOTICE_TITLE = "La campaña de guerra",
        CAMPAIGN_NOTICE_LEAD = "La guerra regresa a Azeroth.",
        CAMPAIGN_NOTICE_T1 = "Gana el frente",
        CAMPAIGN_NOTICE_B1 = "Hay un frente abierto en cada continente, el mismo para todos. Toma sus puntos y lanza el asalto final.",
        CAMPAIGN_NOTICE_T2 = "Empuja la línea",
        CAMPAIGN_NOTICE_B2 = "Cada victoria abre el frente siguiente, dos en la bifurcación. El enemigo puede hacerte retroceder.",
        CAMPAIGN_NOTICE_T3 = "Asalta la capital",
        CAMPAIGN_NOTICE_B3 = "Al final del camino, la ciudad queda sitiada durante 60 minutos. ¡Abate a su líder!",
        CAMPAIGN_NOTICE_GO = "¡A la guerra!",
        PUSH_FELL = "¡%s: punto tomado en combate por %s!",
        PUSH_TIP_OURS = "Nuestra ventaja en muertes en esta ruta: %d/%d. Con %d, este punto cae para nosotros, aunque no haya nadie en él.",
        PUSH_TIP_THEIRS = "Ventaja enemiga en esta ruta: %d/%d. Con %d, este punto cae para ellos.",
    },
    deDE = {
        NEXT_OBJECTIVE_DAY_FRONT = "Offene Front: die einzige offene auf diesem Kontinent.",
        DAY_FRONT_CLOSED = "Diese Front ist nicht offen. Offen auf diesem Kontinent: %s",
        DAY_FRONT_CLOSED_SHORT = "Nicht offen. Offen: %s",
        UI_CAPTURE_CLOSED = "Geschlossen: ihre Punkte sind eroberbar, wenn die Frontlinie sie erreicht.",
        UI_CAPTURE_OFF_ROAD = "Nicht auf den Wegen des Krieges: ihre Punkte bleiben geschlossen.",
        FRONT_CLOSED_TAG = "(geschlossen)",
        FRONT_HELD_TAG = "(gehalten: %s)",
        KILLBAR_TITLE = "Ehrenhafte Siege: %s",
        KILLBAR_TIP_TITLE = "Ehrenhafte Siege der offenen Fronten",
        KILLBAR_TIP_RULE = "Ehrenhafte Siege seit der Öffnung jeder Front, errungen von Spielern mit aktuellem Overlord. Die Leiste beginnt von vorn, wenn die Front wandert, und folgt der Belagerung einer Hauptstadt. Während eines Kampfes kann die Zahl der Gegenseite einige Minuten nachhinken.",
        KILLBAR_TIP_SHOW = "Nur zur Anzeige: ändert weder Dominanz noch Rangliste.",
        CAMPAIGN_FRONT_MOVED = "%s: Sieg an der Front %s. Der Krieg zieht weiter: %s.",
        CAMPAIGN_CITY_SIEGE = "%s wird %d Min. lang belagert: tötet %s!",
        CAMPAIGN_CITY_SIEGE_DEFEND = "%s wird %d Min. lang belagert: beschützt %s!",
        CAMPAIGN_CITY_FALLEN = "%s ist gefallen! %s wurde getötet.",
        CAMPAIGN_CITY_OVER = "%s hat standgehalten! Die Front weicht zurück: %s.",
        CAMPAIGN_RESTARTS = "Der Feldzug beginnt neu: %s.",
        CAMPAIGN_LINE_FIXED = "Die Frontlinie wurde berichtigt: Der Krieg ist jetzt hier: %s.",
        CAMPAIGN_ASSAULT_AT = "Sturm auf Hauptstadt möglich ab %s",
        CAMPAIGN_CITY_GOAL_ATTACK = "Tötet %s in %s: noch %d Min.",
        CAMPAIGN_CITY_GOAL_DEFEND = "Beschützt %s in %s: noch %d Min.",
        CAMPAIGN_BANNER_HELD = "Gehalten von: %s. Offen auf diesem Kontinent: %s",
        CAMPAIGN_TIP_OPEN = "Offen seit %s",
        CAMPAIGN_TIP_NEXT = "Öffnet nach einem Sieg (%s): %s",
        CAMPAIGN_EITHER = "%s oder %s",
        CAMPAIGN_TIP_CITY = "Angreifbar, wenn %s fällt",
        CAMPAIGN_NOTICE_TITLE = "Der Kriegsfeldzug",
        CAMPAIGN_NOTICE_LEAD = "Der Krieg kehrt nach Azeroth zurück.",
        CAMPAIGN_NOTICE_T1 = "Gewinnt die Front",
        CAMPAIGN_NOTICE_B1 = "Auf jedem Kontinent ist eine Front offen, für alle dieselbe. Nehmt ihre Punkte, dann beginnt den letzten Sturm.",
        CAMPAIGN_NOTICE_T2 = "Rückt vor",
        CAMPAIGN_NOTICE_B2 = "Jeder Sieg öffnet die nächste Front, an der Weggabelung zwei. Der Feind kann euch zurückdrängen.",
        CAMPAIGN_NOTICE_T3 = "Stürmt die Hauptstadt",
        CAMPAIGN_NOTICE_B3 = "Am Ende der Straße wird die Stadt 60 Minuten lang belagert. Tötet ihren Anführer!",
        CAMPAIGN_NOTICE_GO = "In den Krieg!",
        PUSH_FELL = "%s im Kampf überrannt durch %s!",
        PUSH_TIP_OURS = "Unser Vorsprung an Tötungen auf diesem Weg: %d/%d. Bei %d fällt dieser Punkt an uns, auch wenn niemand darauf steht.",
        PUSH_TIP_THEIRS = "Vorsprung des Feindes auf diesem Weg: %d/%d. Bei %d fällt dieser Punkt an ihn.",
    },
    ruRU = {
        NEXT_OBJECTIVE_DAY_FRONT = "Открытый фронт: единственный на этом континенте.",
        DAY_FRONT_CLOSED = "Этот фронт не открыт. Открыт на этом континенте: %s",
        DAY_FRONT_CLOSED_SHORT = "Не открыт. Открыт: %s",
        UI_CAPTURE_CLOSED = "Закрыт: его точки можно захватить, когда до него дойдёт линия фронта.",
        UI_CAPTURE_OFF_ROAD = "Не на путях войны: его точки остаются закрыты.",
        FRONT_CLOSED_TAG = "(закрыт)",
        FRONT_HELD_TAG = "(удерживает: %s)",
        KILLBAR_TITLE = "Почётные победы: %s",
        KILLBAR_TIP_TITLE = "Почётные победы на открытых фронтах",
        KILLBAR_TIP_RULE = "Почётные победы с момента открытия каждого фронта, одержанные игроками с актуальной версией Overlord. Счёт начинается заново, когда фронт сдвигается, и следует за осадой столицы. Во время боя счёт другой стороны может отставать на несколько минут.",
        KILLBAR_TIP_SHOW = "Только для показа: не влияет ни на господство, ни на рейтинг.",
        CAMPAIGN_FRONT_MOVED = "%s: победа на фронте «%s». Фронт переходит: %s.",
        CAMPAIGN_CITY_SIEGE = "%s в осаде %d мин.: убейте правителя (%s)!",
        CAMPAIGN_CITY_SIEGE_DEFEND = "%s в осаде %d мин.: защитите правителя (%s)!",
        CAMPAIGN_CITY_FALLEN = "%s: город пал! Правитель повержен: %s.",
        CAMPAIGN_CITY_OVER = "%s: город выстоял! Фронт отступает: %s.",
        CAMPAIGN_RESTARTS = "Кампания начинается заново: %s.",
        CAMPAIGN_LINE_FIXED = "Линия фронта исправлена: война идёт здесь: %s.",
        CAMPAIGN_ASSAULT_AT = "Штурм столицы возможен с %s",
        CAMPAIGN_CITY_GOAL_ATTACK = "Убейте: %s (%s), осталось %d мин.",
        CAMPAIGN_CITY_GOAL_DEFEND = "Защитите: %s (%s), осталось %d мин.",
        CAMPAIGN_BANNER_HELD = "Удерживает: %s. Открыт на этом континенте: %s",
        CAMPAIGN_TIP_OPEN = "Открыт уже %s",
        CAMPAIGN_TIP_NEXT = "Откроется после победы (%s): %s",
        CAMPAIGN_EITHER = "%s или %s",
        CAMPAIGN_TIP_CITY = "Уязвим, когда падёт фронт «%s»",
        CAMPAIGN_NOTICE_TITLE = "Военная кампания",
        CAMPAIGN_NOTICE_LEAD = "Война возвращается в Азерот.",
        CAMPAIGN_NOTICE_T1 = "Выиграйте фронт",
        CAMPAIGN_NOTICE_B1 = "На каждом континенте открыт один фронт, общий для всех. Захватите его точки и начните последний штурм.",
        CAMPAIGN_NOTICE_T2 = "Двигайте линию",
        CAMPAIGN_NOTICE_B2 = "Каждая победа открывает следующий фронт, на развилке — два. Враг может оттеснить вас.",
        CAMPAIGN_NOTICE_T3 = "Штурмуйте столицу",
        CAMPAIGN_NOTICE_B3 = "В конце пути город осаждён 60 минут. Убейте его предводителя!",
        CAMPAIGN_NOTICE_GO = "На войну!",
        PUSH_FELL = "%s: точка взята в бою, фракция %s!",
        PUSH_TIP_OURS = "Наш перевес в убийствах на этом пути: %d/%d. При %d точка переходит к нам, даже если на ней никого нет.",
        PUSH_TIP_THEIRS = "Перевес врага на этом пути: %d/%d. При %d точка переходит к врагу.",
    },
    ptBR = {
        NEXT_OBJECTIVE_DAY_FRONT = "Frente aberta: a única aberta neste continente.",
        DAY_FRONT_CLOSED = "Esta frente não está aberta. Aberta neste continente: %s",
        DAY_FRONT_CLOSED_SHORT = "Não está aberta. Aberta: %s",
        UI_CAPTURE_CLOSED = "Fechada: os pontos dela podem ser capturados quando a linha de frente chegar a ela.",
        UI_CAPTURE_OFF_ROAD = "Fora dos caminhos da guerra: os pontos dela ficam fechados.",
        FRONT_CLOSED_TAG = "(fechada)",
        FRONT_HELD_TAG = "(mantida por: %s)",
        KILLBAR_TITLE = "Vitórias honrosas: %s",
        KILLBAR_TIP_TITLE = "Vitórias honrosas das frentes abertas",
        KILLBAR_TIP_RULE = "Vitórias honrosas obtidas desde a abertura de cada frente por jogadores com o Overlord atualizado. A barra recomeça do zero quando a frente se move, e segue o cerco de uma capital. Durante um combate, a contagem do outro lado pode atrasar alguns minutos.",
        KILLBAR_TIP_SHOW = "Apenas informativo: não altera a dominação nem a classificação.",
        CAMPAIGN_FRONT_MOVED = "%s: vitória em %s. A frente passa para %s.",
        CAMPAIGN_CITY_SIEGE = "%s está sitiada por %d min: mate %s!",
        CAMPAIGN_CITY_SIEGE_DEFEND = "%s está sitiada por %d min: proteja %s!",
        CAMPAIGN_CITY_FALLEN = "%s caiu! %s morreu.",
        CAMPAIGN_CITY_OVER = "%s resistiu! A frente recua para %s.",
        CAMPAIGN_RESTARTS = "A campanha recomeça em %s.",
        CAMPAIGN_LINE_FIXED = "A linha de frente foi corrigida: a guerra está em %s.",
        CAMPAIGN_ASSAULT_AT = "Assalto à capital possível às %s",
        CAMPAIGN_CITY_GOAL_ATTACK = "Mate %s em %s: faltam %d min",
        CAMPAIGN_CITY_GOAL_DEFEND = "Proteja %s em %s: faltam %d min",
        CAMPAIGN_BANNER_HELD = "Mantida por: %s. Aberta neste continente: %s",
        CAMPAIGN_TIP_OPEN = "Aberta há %s",
        CAMPAIGN_TIP_NEXT = "Abre após uma vitória (%s): %s",
        CAMPAIGN_EITHER = "%s ou %s",
        CAMPAIGN_TIP_CITY = "Vulnerável quando %s cair",
        CAMPAIGN_NOTICE_TITLE = "A campanha de guerra",
        CAMPAIGN_NOTICE_LEAD = "A guerra volta a Azeroth.",
        CAMPAIGN_NOTICE_T1 = "Vença a frente",
        CAMPAIGN_NOTICE_B1 = "Há uma frente aberta em cada continente, a mesma para todos. Tome seus pontos e lance o assalto final.",
        CAMPAIGN_NOTICE_T2 = "Avance a linha",
        CAMPAIGN_NOTICE_B2 = "Cada vitória abre a frente seguinte, duas na bifurcação. O inimigo pode fazer você recuar.",
        CAMPAIGN_NOTICE_T3 = "Invada a capital",
        CAMPAIGN_NOTICE_B3 = "No fim da estrada, a cidade fica sitiada por 60 minutos. Abata o líder dela!",
        CAMPAIGN_NOTICE_GO = "À guerra!",
        PUSH_FELL = "%s: ponto tomado em combate pela facção %s!",
        PUSH_TIP_OURS = "Nossa vantagem em mortes nesta rota: %d/%d. Com %d, este ponto cai para nós, mesmo sem ninguém nele.",
        PUSH_TIP_THEIRS = "Vantagem inimiga nesta rota: %d/%d. Com %d, este ponto cai para eles.",
    },
    zhCN = {
        NEXT_OBJECTIVE_DAY_FRONT = "开放战线：本大陆唯一开放的战线",
        DAY_FRONT_CLOSED = "此战线未开放。本大陆开放：%s",
        DAY_FRONT_CLOSED_SHORT = "未开放。开放：%s",
        UI_CAPTURE_CLOSED = "关闭：战线推进到这里时才能占领其据点。",
        UI_CAPTURE_OFF_ROAD = "不在战争路线上：其据点保持关闭。",
        FRONT_CLOSED_TAG = "（关闭）",
        FRONT_HELD_TAG = "（占有：%s）",
        KILLBAR_TITLE = "荣誉击杀：%s",
        KILLBAR_TIP_TITLE = "开放战线的荣誉击杀",
        KILLBAR_TIP_RULE = "自每条战线开放以来，使用最新版 Overlord 的玩家取得的荣誉击杀。战线移动时重新计数，并跟随主城的围攻。战斗期间，对方阵营的数字可能延迟几分钟。",
        KILLBAR_TIP_SHOW = "仅供显示：不影响统治度或排名。",
        CAMPAIGN_FRONT_MOVED = "%s赢得%s，战线推进至%s。",
        CAMPAIGN_CITY_SIEGE = "%s被围攻 %d 分钟：击杀%s！",
        CAMPAIGN_CITY_SIEGE_DEFEND = "%s被围攻%d分钟：保护%s！",
        CAMPAIGN_CITY_FALLEN = "%s陷落！%s已被击杀。",
        CAMPAIGN_CITY_OVER = "%s守住了！战线退回%s。",
        CAMPAIGN_RESTARTS = "战役从%s重新开始。",
        CAMPAIGN_LINE_FIXED = "战线已更正：战争现在在%s。",
        CAMPAIGN_ASSAULT_AT = "%s起可总攻首都",
        CAMPAIGN_CITY_GOAL_ATTACK = "击杀%s（%s）：剩余 %d 分钟",
        CAMPAIGN_CITY_GOAL_DEFEND = "保护%s（%s）：剩余 %d 分钟",
        CAMPAIGN_BANNER_HELD = "占有：%s。本大陆开放：%s",
        CAMPAIGN_TIP_OPEN = "已开放 %s",
        CAMPAIGN_TIP_NEXT = "%s赢得%s后开放",
        CAMPAIGN_EITHER = "%s或%s",
        CAMPAIGN_TIP_CITY = "%s陷落后可进攻",
        CAMPAIGN_NOTICE_TITLE = "战争战役",
        CAMPAIGN_NOTICE_LEAD = "战火重燃艾泽拉斯。",
        CAMPAIGN_NOTICE_T1 = "赢下战线",
        CAMPAIGN_NOTICE_B1 = "每块大陆开放一条战线，所有人相同。夺取据点，然后发起最后的进攻。",
        CAMPAIGN_NOTICE_T2 = "推进战线",
        CAMPAIGN_NOTICE_B2 = "每次胜利开放下一条战线，岔路口则开放两条。敌人也能把你推回去。",
        CAMPAIGN_NOTICE_T3 = "攻破主城",
        CAMPAIGN_NOTICE_B3 = "道路尽头的主城将被围攻 60 分钟。击杀其领袖！",
        CAMPAIGN_NOTICE_GO = "开战！",
        PUSH_FELL = "%s在激战中被%s攻下！",
        PUSH_TIP_OURS = "我方在此路线的击杀优势：%d/%d。达到 %d 时，即使无人站在据点上，该据点也归我方。",
        PUSH_TIP_THEIRS = "敌方在此路线的击杀优势：%d/%d。达到 %d 时，该据点归敌方。",
    },
}
campaignTexts.esMX = campaignTexts.esES
for key, text in pairs(campaignTexts[locale] or campaignTexts.enUS) do L[key] = text end
if locale == "esMX" then -- (its client's name of Riverglades)
end
