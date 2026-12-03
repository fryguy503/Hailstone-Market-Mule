
# Market Mule

Market Mule combines Bazaar listing research, Trader’s Satchels, Barter Buy Lines, and market activity in one Hailstone Modern window.

## Install

1. Use Hailstone’s Modern interface. Market Mule supports upstream Hailstone 0.7.3-beta and newer, and Bastion Preview 02 and newer with the Modern market controls.
2. On the login screen, open **Add-ons** and paste the [Market Mule repository URL](https://github.com/fryguy503/Hailstone-Market-Mule). Review the requested permissions and install it.
3. In game, enter `/marketmule` or choose **Market Mule** in the Plugins menu. The server must allow the add-on to run.

For manual installation, extract the [release ZIP](https://github.com/fryguy503/Hailstone-Market-Mule/releases/latest) into `scripts/market-mule/` in Hailstone’s data folder and run `/lua run market-mule` in game.

Market Mule opens its own window. The `/bazaar`, `/trader`, `/barter`, and `/buyer` commands keep opening the legacy windows. **Find Buyers** uses the stock Barter Search window to receive server results.

## Trading

- **Trader Listings** shows your satchel wares and a price editor. Enter platinum, gold, silver, and copper in separate fields. For example, enter `1` gold, `2` silver, and `3` copper to set the price to `1 gp 2 sp 3 cp`. Selecting a ware shows its cached quote immediately and requests a new quote when the cache is missing or at least five minutes old. The comparison shows the lowest, average, median, and highest per-unit asking price, plus the individual listings. The average gives each returned listing equal weight. Your own identifiable listings are excluded and unknown sellers are marked.
- **Refresh satchels** reloads the wares while Trader is inactive. Hailstone builds with exact Trader slot support also refresh automatically when inventory changes and the legacy Trader window is closed. While Trader is active, use **End Trader** before moving items or reloading the satchels. Sales still update the active list. On earlier clients, close the legacy Trader window before using the manual refresh.
- Each quote shows its last completed search in local time. A **Stale** label marks prices at least five minutes old. **Refresh** requests a fresh quote. Enable **Auto refresh** to recheck only the selected ware when the quote becomes stale while Trader Listings is open. Quotes are saved locally by server and item name. Refreshing the comparison leaves your own price alone. **Match lowest** fills the draft for you to review and save.
- A targeted lookup uses the client’s stock Bazaar search. Grant Market Mule the **Window** permission and close the legacy Bazaar Search window before refreshing, since both views share the client’s query channel. Market Mule restores the legacy search filters after submitting. On Bastion the default request selects up to 200 distinct item IDs, Hailstone retains 4,096 listing rows, and the protocol has no pagination. Quotes describe the returned rows. A partial quote may also reflect a long search name or a local cache limit.
- **Find Buyers** compares the coin part of Barter Buy Orders and shows offered goods separately. The page includes the stock inspect, find, and sell actions.
- Barter Orders accepts any combination of the four coin denominations, tradeable goods, or both. The coin offer and the quantities in the compensation list are **per item bought**. Offers with goods can be filled only in the buyer’s zone.
- Trader and Barter starts use the stock checks. Switching modes stops the current mode first.
- **Go to Offline Mode** leaves the active Trader or Buyer on the server. On the next login, Activity shows the server’s returned transaction notices for that character. The displayed time is when the notice was received. Bastion’s receipt text may omit the goods in a Barter trade.

### Import legacy Trader prices

`/import` reads from Hailstone’s configured game data folder. Choose the old client folder that contains the saved Bazaar prices, select the source character and review **Trader settings** in the import preview. End active Trader mode before importing prices. Hailstone builds with the hidden Trader reload fix apply the new prices immediately and expose all saved satchel prices to Market Mule. On earlier builds, relog after importing and select a ware to read its saved price.

## Client and server support

- Market search, Trader controls and the Barter editor use Hailstone’s stock market windows. The game server validates and completes trades.
- Separate prices for identical copies require a Hailstone build with exact Trader slot selection. With that support, select each copy in Trader Listings and set its own price.
- Offline mode and offline Activity require a Hailstone build with the market receipt and relog support from `e352e722`. Market Mule disables its offline controls on earlier clients. The server must also support offline trading.
- Bastion needs server change `495e953dd` for the revised same-zone item-only and mixed settlement and offline notice fixes. Bastion’s separate cross-zone coin-only flow still needs a fix for offline buyers.

## Local checks

```text
lua tests/prices_test.lua
lua tests/activity_test.lua
lua tests/quotes_test.lua
lua tests/research_test.lua
```
