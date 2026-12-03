# DESource

A WoW Forever addon that helps you find which items to disenchant to obtain specific enchanting materials.

## Requirements

- **Auctionator** must be installed and enabled (uses its price database and disenchant probability tables)

## Features

- Adds a tab to the Auction House UI (via Auctionator's tab system)
- Select an enchanting material from the dropdown (sorted alphabetically)
- See all disenchantable item sources that can produce that material:
  - Item type (Armor / Weapon)
  - Quality (Uncommon / Rare / Epic)
  - Item level range
  - Drop chance (%)
  - Quantity per disenchant
  - Item price (from Auctionator price database)
- Sortable by: Item Price, Chance, Item Level
- **Copy button** on each result line — opens a frame with the item name for easy copy-paste into the AH search bar
- Multilingual: EN / FR / DE / IT / ES (auto-detect from client locale)

## How it works

DESource reads Auctionator's price database and cross-references it with Auctionator's disenchant probability tables. For each material you select, it shows which item types (Armor/Weapon), qualities, and item level ranges can disenchant into that material, along with the chance and quantity.

Since WoW Forever doesn't expose the vanilla AH API (`QueryAuctionItems` and `PlaceAuctionBid` are nil), DESource cannot buy items directly or search the AH in realtime. Instead, it displays the item info from Auctionator's scanned price database, and the Copy button lets you paste the item name into the AH search bar to find and buy it manually.

## Installation

1. Extract the `DESource` folder into your `Interface/AddOns/` directory
2. Ensure Auctionator is also installed and enabled
3. Open the Auction House — you'll see a new "DESource" tab
4. Select a material from the dropdown to see disenchant sources

## Slash commands

- `/desource` or `/des` — opens the DESource tab (if AH is open)

## Limitations

- Cannot buy items directly (no AH buy API in Forever)
- Cannot search AH in realtime (no AH search API in Forever)
- Item prices come from Auctionator's last scan, not realtime

## License

MIT
