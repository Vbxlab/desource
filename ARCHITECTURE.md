# DESource — Architecture & Research Notes

## Comment Auctionator fonctionne en Forever (camelot)

### Modules chargés en Forever
- `Source/` (tous game types) : Objects.lua, AH/Events.lua, AH/Mixins/Queue.lua, Constants, Search, Database, Tooltips, Variables, Shopping, etc.
- `Source_Vanilla/` : Constants, EnchantInfo, Initialize, Utilities
- `Source_Classic/` : Enchant (DE tables), Prospect, Mill
- `Source_Forever/` : Constants, Data/Suffixes
- `Data_Forever/` : Suffixes

### Modules NON chargés en Forever
- `Source_LegacyAH/` : **PAS chargé** (vanilla/tbc/wrath seulement)
  - Contient: AH/Initialize, AH/Wrappers (QueryAuctionItems, PlaceAuctionBid, etc.), AH/Mixins/Scan, AH/Mixins/Throttling, FullScan, Tabs/Buying, Tabs/Selling, Tabs/Cancelling
- `Source_ModernAH/` : **PAS chargé** (cata/mists/mainline)
  - Contient: AH/Wrappers (SendSearchQueryByItemKey, SendSearchQueryByGenerator), Tabs/Buying, etc.

### Conséquence
- `Auctionator.AH` = `{}` (table vide, définie dans Objects.lua)
- `Auctionator.AH.Events` = défini (Ready, ThrottleUpdate)
- `Auctionator.AH.Queue` = mixin défini
- `Auctionator.AH.Internals` = **nil** (jamais crée en Forever)
- `Auctionator.AH.QueryAuctionItems` = **nil**
- `Auctionator.AH.SendSearchQueryByItemKey` = **nil**
- `Auctionator.AH.IsNotThrottled` = **nil**
- `QueryAuctionItems` (Blizzard) = probablement disponible quand AH ouverte, mais à vérifier

### Ce qui fonctionne en Forever
- `Auctionator.Database` : price DB (prix par item ID) — fonctionne
- `Auctionator.Constants.DisenchantingProbability` : tables DE — fonctionne
- `Auctionator.Constants.DisenchantMats` : item IDs des compos — fonctionne
- `Auctionator.Constants.DisenchantingItemName` : noms anglais des compos — fonctionne
- `Auctionator.API.v1.GetAuctionPriceByItemID` : prix par item ID — fonctionne

### Ce qui NE fonctionne PAS en Forever
- Recherche AH en temps réel (QueryAuctionItems non accessible)
- Scan AH (FullScan/IncrementalScan non chargés)
- Achat via AH (PlaceAuctionBid non accessible)
- `GetItemInfo` asynchrone (ne cache jamais les items non vus)

## Collectionator en Forever
- Collectionator utilise `Auctionator.AH.SendSearchQueryByGenerator` (Source_ModernAH) — **PAS disponible en Forever**
- Collectionator affiche les collections (toys, pets, mounts, recipes) mais **ne peut pas acheter** via AH en Forever
- Les boutons d'achat de Collectionator crashent probablement en Forever (functions AH nil)

## Approche viable pour DESource

### Option A : Price database + tables DE (sans items concrets)
1. Utiliser `Auctionator.Database` pour les prix
2. Utiliser `Auctionator.Constants.DisenchantingProbability` inversée
3. Afficher les plages DE (ex: Armure Uncommon 46-50) avec prix du compos et valeur espérée
4. Pas d'items concrets, pas de bouton acheter
5. Avantage : simple, pas de lag, pas d'API AH
6. Inconvénient : pas d'items réels, juste des plages abstraites

### Option B : QueryAuctionItems direct (Blizzard API)
1. Appeler `QueryAuctionItems` directement (fonction Blizzard)
2. Écouter `AUCTION_ITEM_LIST_UPDATE` pour les résultats
3. Afficher les items réels avec prix, bouton acheter
4. Avantage : items concrets, achat direct
5. Inconvénient : dépend de la disponibilité de QueryAuctionItems en Forever (incertain), thrôtling manuel

## État actuel (commit 1df26de)
- Code utilise `QueryAuctionItems` avec retry `C_Timer.After(0.5)`
- Si `QueryAuctionItems` est nil → retry indéfiniment
- Si `QueryAuctionItems` existe → recherche se lance
- Non testé en jeu (résultat incertain)
