-- DESource - English locale (fallback/default)
-- This file must always load first

DESource = DESource or {}

local L = {}
DESource.L = L
DESource.localeKeys = {"enUS", "frFR", "deDE", "itIT", "esES"}

L.enUS = {
    -- UI
    title           = "DESource",
    subtitle        = "Disenchant Source",
    selectMaterial  = "Select Material",
    search          = "Search",
    results         = "Results",
    noResults       = "No items found for this material",
    noAuctionator   = "Auctionator is required but not loaded.",
    noAuctionData   = "No auction data. Run an Auctionator scan first.",
    indexing        = "Indexing",

    -- Column headers
    colItemName     = "Item",
    colItemClass    = "Type",
    colQuality      = "Quality",
    colItemLevel    = "iLvl",
    colChance       = "Chance",
    colQuantity     = "Qty",
    colMatPrice      = "Mat Price",
    colItemPrice     = "Item Price",
    colProfit         = "Profit",
    buy              = "Buy",
    copy             = "Copy",

    -- Item classes
    armor           = "Armor",
    weapon          = "Weapon",

    -- Qualities
    uncommon        = "Uncommon",
    rare            = "Rare",
    epic            = "Epic",

    -- Labels
    openPanel       = "Open DESource",
    closePanel      = "Close",
    sort            = "Sort by",
    sortBy          = {
        profit      = "Profit",
        chance      = "Chance",
        itemLevel   = "Item Level",
        matPrice    = "Material Price",
        itemPrice   = "Item Price",
    },

    -- Chat
    loaded          = "loaded.",
    error           = "Error: ",
}

L.frFR = {
    title           = "DESource",
    subtitle        = "Source de Désenchantement",
    selectMaterial  = "Sélectionner un composant",
    search          = "Rechercher",
    results         = "Résultats",
    noResults       = "Aucun objet trouvé pour ce composant",
    noAuctionator   = "Auctionator est requis mais n'est pas chargé.",
    noAuctionData   = "Pas de données d'hôtel des ventes. Lancez un scan Auctionator d'abord.",
    indexing        = "Indexation…",

    colItemName     = "Objet",
    colItemClass    = "Type",
    colQuality      = "Qualité",
    colItemLevel    = "iLvl",
    colChance       = "Chance",
    colQuantity     = "Qté",
    colMatPrice      = "Prix Compos",
    colItemPrice     = "Prix Objet",
    colProfit         = "Profit",
    buy              = "Acheter",
    copy             = "Copier",

    armor           = "Armure",
    weapon          = "Arme",

    uncommon        = "Inhabituel",
    rare            = "Rare",
    epic            = "Épique",

    openPanel       = "Ouvrir DESource",
    closePanel      = "Fermer",
    sort            = "Trier par",
    sortBy          = {
        profit      = "Profit",
        chance      = "Chance",
        itemLevel   = "Niveau d'objet",
        matPrice    = "Prix du composant",
        itemPrice   = "Prix de l'objet",
    },

    loaded          = "chargé.",
    error           = "Erreur : ",
}

L.deDE = {
    title           = "DESource",
    subtitle        = "Entzauberungsquelle",
    selectMaterial  = "Material auswählen",
    search          = "Suchen",
    results         = "Ergebnisse",
    noResults       = "Keine Gegenstände für dieses Material gefunden",
    noAuctionator   = "Auctionator wird benötigt, ist aber nicht geladen.",
    noAuctionData   = "Keine Auktionsdaten. Führen Sie zuerst einen Auctionator-Scan durch.",
    indexing        = "Indizierung…",

    colItemName     = "Gegenstand",
    colItemClass    = "Typ",
    colQuality      = "Qualität",
    colItemLevel    = "iLvl",
    colChance       = "Chance",
    colQuantity     = "Menge",
    colMatPrice      = "Mat Preis",
    colItemPrice     = "Gegenstand Preis",
    colProfit         = "Gewinn",
    buy              = "Kaufen",
    copy             = "Kopieren",

    armor           = "Rüstung",
    weapon          = "Waffe",

    uncommon        = "Ungewöhnlich",
    rare            = "Selten",
    epic            = "Episch",

    openPanel       = "DESource öffnen",
    closePanel      = "Schließen",
    sort            = "Sortieren nach",
    sortBy          = {
        profit      = "Gewinn",
        chance      = "Chance",
        itemLevel   = "Gegenstandslevel",
        matPrice    = "Materialpreis",
        itemPrice   = "Gegenstandspreis",
    },

    loaded          = "geladen.",
    error           = "Fehler: ",
}

L.itIT = {
    title           = "DESource",
    subtitle        = "Fonte Disincanto",
    selectMaterial  = "Seleziona Materiale",
    search          = "Cerca",
    results         = "Risultati",
    noResults       = "Nessun oggetto trovato per questo materiale",
    noAuctionator   = "Auctionator è richiesto ma non caricato.",
    noAuctionData   = "Nessun dato d'asta. Esegui prima una scansione Auctionator.",
    indexing        = "Indicizzazione…",

    colItemName     = "Oggetto",
    colItemClass    = "Tipo",
    colQuality      = "Qualità",
    colItemLevel    = "iLvl",
    colChance       = "Probabilità",
    colQuantity     = "Qtà",
    colMatPrice      = "Prezzo Mat",
    colItemPrice     = "Prezzo Oggetto",
    colProfit         = "Profitto",
    buy              = "Compra",
    copy             = "Copia",

    armor           = "Armatura",
    weapon          = "Arma",

    uncommon        = "Non Comune",
    rare            = "Raro",
    epic            = "Epico",

    openPanel       = "Apri DESource",
    closePanel      = "Chiudi",
    sort            = "Ordina per",
    sortBy          = {
        profit      = "Profitto",
        chance      = "Probabilità",
        itemLevel   = "Livello Oggetto",
        matPrice    = "Prezzo Materiale",
        itemPrice   = "Prezzo Oggetto",
    },

    loaded          = "caricato.",
    error           = "Errore: ",
}

L.esES = {
    title           = "DESource",
    subtitle        = "Fuente de Desencantamiento",
    selectMaterial  = "Seleccionar Material",
    search          = "Buscar",
    results         = "Resultados",
    noResults       = "No se encontraron objetos para este material",
    noAuctionator   = "Auctionator es necesario pero no está cargado.",
    noAuctionData   = "Sin datos de subasta. Ejecuta un escaneo de Auctionator primero.",
    indexing        = "Indexando…",

    colItemName     = "Objeto",
    colItemClass    = "Tipo",
    colQuality      = "Calidad",
    colItemLevel    = "iLvl",
    colChance       = "Probabilidad",
    colQuantity     = "Cant",
    colMatPrice      = "Precio Mat",
    colItemPrice     = "Precio Objeto",
    colProfit         = "Beneficio",
    buy              = "Comprar",
    copy             = "Copiar",

    armor           = "Armadura",
    weapon          = "Arma",

    uncommon        = "Inusual",
    rare            = "Raro",
    epic            = "Épico",

    openPanel       = "Abrir DESource",
    closePanel      = "Cerrar",
    sort            = "Ordenar por",
    sortBy          = {
        profit      = "Beneficio",
        chance      = "Probabilidad",
        itemLevel   = "Nivel de Objeto",
        matPrice    = "Precio Material",
        itemPrice   = "Precio Objeto",
    },

    loaded          = "cargado.",
    error           = "Error: ",
}
