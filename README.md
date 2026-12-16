
# Market Mule

Market Mule combines Bazaar listing research, Trader’s Satchels, Barter Buy Lines, and market activity in one Hailstone Modern window.

## Install

1. Use Hailstone’s Modern interface. Market Mule supports upstream Hailstone 0.7.3-beta and newer, and Bastion Preview 02 and newer with the Modern market controls.
2. On the login screen, open **Add-ons** and paste the [Market Mule repository URL](https://github.com/fryguy503/Hailstone-Market-Mule). Review the requested permissions and install it.
3. In game, enter `/marketmule` or choose **Market Mule** in the Plugins menu. The server must allow the add-on to run.

For a manual install, extract the [release ZIP](https://github.com/fryguy503/Hailstone-Market-Mule/releases/latest) into `scripts/lua/market-mule/` in Hailstone’s data folder. Older clients may use `scripts/market-mule/`. Check that `init.lua` is immediately inside the market-mule folder, then run `/lua run market-mule` in game.

Market Mule uses Hailstone’s stock market controls. Grant **Window** access for market searches and editing. The `/bazaar`, `/trader`, `/barter`, and `/buyer` commands still open the stock windows.

## Sell from your satchels

1. In the Bazaar, open **Trader Listings**. Filter by item name or choose **Unpriced only**. Choose **Reset** to show all wares. Click a sortable column heading to change the order. Right-click an item to inspect it. Older clients may leave a price unknown until you select the item.
2. Select a ware. Check the bag, quantity, and price **per item** against competing asks. Type whole numbers in the separate coin fields. For example, enter `1` gold, `2` silver and `3` copper for `1 gp 2 sp 3 cp`.
3. **Match lowest** copies a fresh competing ask into the draft. Check the stack value, then choose **Set price** to save or **Undo** to discard. Save before switching items. **Clear price** asks for confirmation when it would withdraw a live listing.
4. Save a price on at least one eligible item, stand on a Trader stall rug and choose **Begin Trader**. Look beside the controls for the start status or a recognized refusal. The stock messages also appear in **Activity**. Ending or switching modes asks you to confirm.

Use **End Trader** before moving wares or using **Refresh satchels**. Sales still update the active list. Clients with exact slot support can refresh automatically after inventory changes when Trader is inactive and the stock window is closed. On earlier clients, close the stock Trader window before refreshing. End Trader to change prices on matching copies separately. This requires a client that exposes individual copies.

### Read the price comparison

- Select an item to load the last quote for that server and name. Missing or stale quotes trigger a lookup. Times are local. **Stale** means at least five minutes old. **Refresh** requests new prices. **Auto refresh** rechecks the selected ware while Trader Listings is open.
- Leave stock Bazaar Search closed during the lookup. Market Mule uses its query channel and restores the filter settings after submission. Refreshing a quote leaves your draft alone.
- Lowest, average, median and highest are per-unit asking prices for matching names. Each listing has equal weight. Identifiable listings from your own character are excluded. Unknown sellers are marked and included.
- **Partial** means some results may be missing. Long search names, incomplete rows and result limits can all affect coverage. The default Bastion search is limited to 200 distinct item IDs, Hailstone keeps up to 4,096 results, and Market Mule caches up to 1,024 listings per quote. There is no next page.

## Create Barter orders

- Choose **Barter Orders** and **New Buy Line**, or select an existing line. Enter the quantity wanted (1–999) and the coins, tradeable goods or both offered **for each item bought**. Check the order total and your available funds.
- Choose **Add trade item** to offer goods. After editing quantities, press Enter or choose **Apply quantities**. A zero removes that item. Then choose **Create Buy Line** or **Save Buy Line**. Save changes before pausing or enabling a line. Selecting the line again discards draft edits.
- **Find Buyers** looks up competing offers. **Match coins** copies only the coin component into your draft. Review any trade goods separately. Offers with goods can be filled only in the buyer’s zone.
- Keep the stock Barter window open behind Market Mule. Closing it saves Buy Lines and ends active Barter. When you close Market Mule it can close an inactive Barter window that it opened itself.

## Sell to a buyer

Search in **Find Buyers**. Leave the stock Barter Search window open to receive replies. Choose an item, then select a specific buyer to see the offered goods. Compare the coin amount per item and read the goods separately. Inspect the item or locate the buyer before trading.

Choose **Sell to buyer…** and check the buyer, item, coins and goods in the review. **Sell 1 item** can send the sale immediately. For larger orders, **Choose quantity…** opens Hailstone’s quantity dialog. Finish or cancel that dialog before searching again in either window. If the offer changes, select it again.

On Hailstone UI API 1.27, Market Mule checks the offer's identity when you select it and confirm the sale. A fresh search or different payment items can require a new selection even if the displayed names and prices match. Older clients check the selected row, displayed terms and compensation.

## Activity and offline trading

Filter **Activity** by player, item, message or source. **Offline only** shows returned receipts on supported clients. Hover over a row for the full message.

**Offline mode** requests that the server keep the active Trader or Buyer online after disconnecting. On the next login, the time shown is when the character received the notice. Bastion receipts may omit goods from a Barter trade.

### Import legacy Trader prices

`/import` reads from Hailstone’s configured game data folder. Choose the old client folder that contains the saved Bazaar prices, select the source character and review **Trader settings** in the import preview. End active Trader mode before importing prices. Hailstone builds with the hidden Trader reload fix apply the new prices immediately and expose all saved satchel prices to Market Mule. On earlier builds, relog after importing and select a ware to read its saved price.

## Client and server support

- Market search, Trader controls and the Barter editor use Hailstone’s stock market windows. The game server validates and completes trades.
- Offline mode and offline Activity require a Hailstone build with the market receipt API (`hailstone.market_activity`) and relog support. Market Mule disables these controls when the API is missing, including on upstream Hailstone `a8600167` and Bastion Production 0.7.6-bastion.3. Session messages remain available. The server must also support offline trading.
- The project tracks Bastion server change `495e953dd` for same-zone settlement with goods and offline notices. Cross-zone coin-only sales to offline buyers were previously reported as a separate server issue. Confirm support on the server you use.

### Quote files

Market Mule keeps two generations of local quotes. This version reads older caches and writes a more compact version 2 format. An older add-on cannot read version 2. The cache holds up to 192 quotes and 4,096 rows in total. Writes run after the UI callback. Exiting immediately or having two clients write at once may lose a recent quote. Refresh the item to get a new comparison. These files contain research results only.

## Local checks

From the add-on root, run each test with Lua 5.4 or newer.

```text
lua tests/activity_test.lua
lua tests/barter_test.lua
lua tests/buyers_test.lua
lua tests/design_test.lua
lua tests/mode_start_test.lua
lua tests/prices_test.lua
lua tests/quotes_test.lua
lua tests/research_test.lua
lua tests/trader_test.lua
lua tests/window_test.lua
```

Run `python tools/package.py --client ../hailstone-client` to prepare the portable ZIP and unsigned manifest in `dist/`.
