
# Market Mule

Market Mule combines Bazaar listing research, Trader’s Satchels, Barter Buy Lines, and market activity in one Hailstone Modern window.

## Install

1. Use Hailstone’s Modern interface. Market Mule supports upstream Hailstone 0.7.3-beta and newer, and Bastion Preview 02 and newer with the Modern market controls.
2. On the login screen, open **Add-ons** and paste the [Market Mule repository URL](https://github.com/fryguy503/Hailstone-Market-Mule). Review the requested permissions and install it.
3. In game, enter `/marketmule` or choose **Market Mule** in the Plugins menu. The server must allow the add-on to run.

For manual installation, extract the [release ZIP](https://github.com/fryguy503/Hailstone-Market-Mule/releases/latest) into `scripts/market-mule/` in Hailstone’s data folder and run `/lua run market-mule` in game.

Market Mule opens its own window. The `/bazaar`, `/trader`, `/barter`, and `/buyer` commands keep opening the legacy windows. A Buy Orders search can also open the stock Barter Search window, which receives the server’s results.

## Trading

- Market Search uses live Bazaar and Barter queries. Price statistics are per item and use the returned rows with the selected item name. Barter statistics compare the coin part of each offer. Each Buy Order shows its goods separately.
- Trader Listings opens price controls for wares in your Trader’s Satchels. Select a ware to read its saved price. Market comparisons appear when search results are available for that item. Trader and Barter starts use the stock checks. Switching modes stops the current mode first.
- Barter Orders accepts coins, tradeable goods, or both. The quantities in the compensation list are **per item bought**. Offers with goods can be filled only in the buyer’s zone.
- **Go to Offline Mode** leaves the active Trader or Buyer on the server. On the next login, Activity shows the server’s returned transaction notices for that character. The displayed time is when the notice was received. Bastion’s receipt text may omit the goods in a Barter trade.

## Client and server support

- Market search, Trader controls and the Barter editor use Hailstone’s stock market windows. The game server validates and completes trades.
- Offline mode and offline Activity require a Hailstone build with the market receipt and relog support from `e352e722`. Market Mule disables its offline controls on earlier clients. The server must also support offline trading.
- Bastion needs server change `495e953dd` for the revised same-zone item-only and mixed settlement and offline notice fixes. Bastion’s separate cross-zone coin-only flow still needs a fix for offline buyers.

## Local checks

```text
lua tests/prices_test.lua
lua tests/activity_test.lua
```
