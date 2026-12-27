# Kyzen: Car Sales 2

Version 1.5.0. Buys cars, parks them on your plot, lists them, sells them to local customers and starts over.

## Run it

Paste this into your executor while you are in the game:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/kyzenlabs/KyzenScripts/main/cs2/kyzen_carsales2.lua"))()
```

Or download [kyzen_carsales2.lua](kyzen_carsales2.lua) and run the file. It was made for Potassium; other executors are not tested.

Then open **Automation** and turn on **Auto play**.

| Key | What it does |
|---|---|
| Right Ctrl | Hides the panel and brings it back |
| End | Panic key: stops and closes the script |

Both keys can be changed under **Interface > Panel**.

## What is in it

- **Auto play**: fills the garage, parks and lists the cars, bargains with customers, repeats
- **Find cars by itself**: looks for the new house cars after every dealership reset
- **Safety break**: rests 1 minute every 15 minutes, then goes on
- **Market**: every car for sale with its likely profit, with sorting and filters
- **Auctions**: live auction and seized cars, alerts, optional bidding with your own limits
- **Missions, Mystery Lot and Tow jobs**: each has its own page
- **Teleports, Player, Visuals, Server, Interface, Profiles**: the rest of the tools and settings

## Good to know

- It only sells cars it bought itself, unless you turn on **Sell my other cars too**.
- **Always keep** sets the cash it never spends.
- It never spends Robux.
- Settings are saved in your executor's workspace folder, in files starting with `carsales2_`.
- After a server change, run it again or put it in your executor's autoexec folder.
