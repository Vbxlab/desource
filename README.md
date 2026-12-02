# DESource

A WoW Forever addon that helps you find which items to disenchant to obtain specific enchanting materials.

## Requirements

- **Auctionator** must be installed (uses its price database and disenchant probability tables)

## Features

- Adds a tab to the Auction House UI (via Auctionator's tab system)
- Select an enchanting material from the dropdown
- See all disenchantable item sources that can produce it:
  - Item type (Armor / Weapon)
  - Quality (Uncommon / Rare / Epic)
  - Item level range
  - Drop chance (%)
  - Quantity per disenchant
  - Material auction price (from Auctionator scan data)
  - Expected value per disenchant
- Sortable by: Profit, Chance, Item Level, Material Price
- Multilingual: EN / FR / DE / IT / ES (auto-detect from client locale)

## Installation

1. Extract the `DESource` folder into your `Interface/AddOns/` directory
2. Ensure Auctionator is also installed and enabled
3. Open the Auction House — you'll see a new "DESource" tab

## Slash commands

- `/desource` or `/des` — reminds you to open the Auction House to access the tab

## License

MIT
