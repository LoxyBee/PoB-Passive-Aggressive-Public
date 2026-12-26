# PoE2 trade handoff

Use this when a player pastes an item, shares a trade link, asks for an upgrade or wants to price a craft. The examples use Conquerors of Wraeclast on 25 December 2026. Refresh the league, mechanics and listings for each job. Prices below are historical examples.

**Start with the buyer's next-best option.** If a buyer can get the same useful stats for less, explain why they would still pay extra for this item. If you cannot, lower the estimate. A rare combination of filters can be expensive to search for and still have few buyers.

## 1. Establish the question

| Request | What to deliver |
|---|---|
| Price this | Suggested first listing, faster-sale price, closest alternatives, confidence and a live search link |
| Find an upgrade | Named listings, buyouts, gold fees, what changes after the swap, any requirement lost and a fallback |
| Find a craft base | Cost to reach the intended state, removable affixes, worst outcome and price of buying the finished item |
| What if I change it? | Separate as-is and hypothetical searches. Say whether the change is still possible |

Use the current character, league, budget and intended use when known. Verify softcore versus hardcore and trade mode. Read the actual item text including quality, sockets, runes, corruption, crafted and fractured lines. Distinguish proposed purchases from equipped items. Only ask for missing information that could change the decision.

## 2. Navigate Portal

1. Use the in-app browser (Portal) for live listings. Respect any no-desktop-control request. Preserve the player's existing searches. Use a separate tab for research or for a search they want to keep.
2. Open [official PoE2 trade](https://www.pathofexile.com/trade2/search/poe2) or the supplied search. Check the league and **Instant Buyout** selector. **Search Listed Items** is for gear. For fungible items such as runes and essences, check the relevant exchange as well. A single listed price can differ from an executable exchange rate.
3. Open **Show Filters**. Check the item search box first. A leftover base name, unique name or seller can silently exclude most alternatives. For a rare, start with the category and rarity. Use a specific base only if it matters. The generated rare name helps find a listing again.
4. Set **Equipment Filters** for actual performance, **Requirements** for wearability, **Miscellaneous** for item state and **Trade Filters** for price, currency, seller or listing age. Check the units on Buyout Price. The default equivalent ordering can mix currencies. Verify the current exchange before comparing close prices.
5. Use **Add Stat Filter** to select a specific line. Read its label. Explicit, crafted, fractured, implicit, enchant, augment and pseudo entries can have similar wording. Use a pseudo total for a buyer's overall need. Use the actual affix when a specific roll must survive a craft or rune swap.
6. Click **Search**, wait for the results or an explicit empty state, then reopen filters to verify the values stuck. Distinguish the match count, the number on a page and the rows actually loaded. Scroll or use **Load More** when needed. Inspect tier labels, socket icons, tooltips, item text, seller, age, fee and buyout. Collapse duplicate sellers when judging market depth.
7. Return the URL from the verified result page. If the player wants the search in Portal, leave the useful filtered tab visible and retained. Name the item and give a seller identifier when similar names repeat. Recheck the best candidates before reporting. A disappeared listing may have been withdrawn or repriced.

If sign-in or verification blocks the page, let the player complete it in Portal. Do not bypass it, collect cookies or call a blocked endpoint. A generated link alone proves nothing about availability. Say which checks remain unverified. A price check authorizes research only. Do not whisper, travel, purchase, list, craft or corrupt on the player's behalf.

## 3. Build searches that answer the question

| Control | Practical use | Common trap |
|---|---|---|
| AND | Require every essential property | Requiring every incidental roll makes ordinary items look unique |
| Count, minimum N | Require at least N matching lines from a list | The minimum on the group counts matches. A minimum on an individual row sets its roll |
| Separate Count groups | Require one premium notable and one useful secondary notable | Keep pools disjoint so one line cannot satisfy both. Run a separate two-premium search to catch premium pairs |
| Not | Exclude a disqualifying modifier, such as an Iron Rune's local defence bonus | Excluding the explicit ES affix instead removes the exact bases you want |
| Pseudo totals | Find any combination meeting a requirement | Total elemental resistance can be split, or supplied by a rune that will be removed |
| Min and max | Set a floor or require an exact socket count | A blank maximum allows stronger and potentially much more expensive items |

For a Megalomaniac, put must-have notables in Count 1 A and acceptable extras in Count 1 B/C. Disable B/C to browse everything containing an A. Include an already allocated notable only if refunding it actually saves points without breaking connections. For two good rolls out of three, use Count 2, then verify that the missing roll is legal. Three desired suffixes cannot fit on a normal two-suffix jewel just because it has an empty prefix.

**When results are sparse**, remove one restriction at a time. Try the next lower performance threshold, comparable bases, any interchangeable resistance, or another item state. Record which change moves the cheapest price. If the apparent premium disappears a few ES or DPS below your cutoff, show that cheaper item to the player. For an actual purchase, keep the player's hard requirements intact.

## 4. Generate a search without entering every row

The repository includes [trade_search.py](trade_search.py). It builds a shareable URL locally. It does not fetch prices, log in or validate current trade IDs. From the repository root, use a working Python 3.9+ interpreter. If Windows resolves python to a Store alias, use the installed runtime's full path.

The most reliable template is a working trade search. Add one example of each needed filter in Portal, search, then copy the long URL. The helper accepts the www.pathofexile.com/trade2/search/poe2/ form with a gzip token beginning H4sI. For another host or a short server-side ID, open the link normally and inspect its filters. Recreate the template in the UI if needed.

```powershell
$longUrl = Read-Host 'Paste a working long trade URL'
$filters = python trade_search.py --decode $longUrl | ConvertFrom-Json
$filters.stats | ConvertTo-Json -Depth 30
# Inspect the group and row before changing a value.
# This example assumes the first row already has a numeric minimum.
$filters.stats[0].filters[0].value.min = 20
$league = 'Conquerors of Wraeclast'
$newUrl = $filters | ConvertTo-Json -Depth 30 -Compress | python trade_search.py --league $league
python trade_search.py --decode $newUrl
$newUrl
```

The league is in the URL path and must be supplied again. Use the inner filter object without a query/sort wrapper. The helper compresses UTF-8 JSON with gzip and encodes unpadded URL-safe Base64. The site can re-encode the same filters differently. Compare the visible filters, not the token text. Avoid sharing seller restrictions or other private details accidentally carried over from a template.

### Worked example — single-socket Horror gloves

This is the starting comparison for a finished pair. It includes corrupted and uncorrupted alternatives. The same filter IDs worked in the example league. Validate them on the live site.

```powershell
$json = @'
{
  "status": {"option": "securable"},
  "stats": [{"type": "and", "filters": [
    {"id": "crafted.stat_2081918629", "value": {"min": 60}},
    {"id": "pseudo.pseudo_total_elemental_resistance", "value": {"min": 30}}
  ]}],
  "filters": {
    "type_filters": {"filters": {
      "category": {"option": "armour.gloves"}, "rarity": {"option": "rare"}
    }},
    "equipment_filters": {"filters": {
      "es": {"min": 250}, "rune_sockets": {"min": 1, "max": 1}
    }}
  }
}
'@
$url = $json | python trade_search.py --league 'Conquerors of Wraeclast'
python trade_search.py --decode $url
$url
```

For new IDs, prefer a decoded UI example. The client data in `src/Data/ModItem.lua`, `ModJewel.lua` and `ModRunes.lua` contains candidate `tradeHashes`. The numeric hash alone does not identify the filter category. A crafted modifier can share a hash with a unique modifier. Confirm the full ID, text, roll direction and actual matching items. Use the site's controls for follow-up searches. Avoid hammering the service with generated variations.

## 5. Price against substitutes

Run these comparisons before naming a price. Reuse a broad result set when it already contains the alternatives.

1. **Direct peers.** Match the valuable function, relevant sockets and approximate performance. Inspect several independent sellers. Record the cheapest credible option and where the next few cluster.
2. **Buyer alternatives.** Remove the corruption restriction. Compare uncorrupted equipment, failed corruptions, useful implicits and extra sockets separately. Include weaker bases that meet the same target after socketing. A failed Vaal can screen as more expensive because cheap ones sold and ambitious listings remain. Never add value for the corrupted label alone.
3. **Price sensitivity.** Loosen one threshold or remove one supposed premium stat. Compare the cheaper substitutes against the actual benefit lost. A huge jump on adding a mod is a reason to investigate demand and sample size, not proof of its resale value.
4. **Replacement cost.** Check realistic bases, currency, quality, sockets, runes, gold fees and repeat attempts. Expensive inputs do not guarantee a buyer. Show gold separately. If the chance of success or salvage value is unknown, show the cost of one failed attempt rather than inventing odds.

**Set the price.** For a fast sale, aim near or just below the cheapest genuinely equivalent alternative. For a patient listing, identify the next stronger substitute and stay below it unless you can name a buyer who prefers your item. A single stale listing is weak evidence. A fresh undercut may disappear. Use listing age and seller diversity together. Gear buyouts are asking prices. Exchange trades for currency are a different source of evidence. Report uncertainty and a repricing trigger.

**Worked correction — Honour Talons.** The gloves had 297 displayed ES, about 262 after removing the defence rune, 34 life, 37% lightning resistance and one socket. The 12 corrupted matches alone suggested a 15-divine listing. Including uncorrupted pairs yielded 48 matches. A lower-ES uncorrupted pair with 48 life and 49% combined resistance was 11 divine. A 293 ES corrupted pair with 38% lightning resistance was still listed at 12 divine from the previous day. A 331 ES pair with life was 20 divine. A defensible test was **12 divine initially, then 10–11 if comparable listings remained and the item sat**. No completed sale was verified. These figures should never be reused as current prices.

## 6. Check the item in its intended state

- **Armour and ES.** Record current item ES, the trade site's quality-adjusted figure and the useful ES after the buyer's rune swap separately. Inspect the tooltip beside the equipment filter. A 0% quality base may match a 20% quality threshold. For a conventional local defence rune, estimate rune-free ES as displayed ES × (100 + other local increased ES) ÷ (100 + other local increased ES + effective rune bonus). Honour Talons gives 297 × 212 ÷ 240 ≈ 262. Use the printed effective rune value. Avoid applying Horror twice. Check unusual bases, flat bonuses and rounding in PoB.
- **Weapons.** Average each damage range and multiply by attacks per second. Track physical and total DPS separately. Match skill levels, speed, crit and damage type when relevant. Elemental damage with attacks is a separate build modifier. Do not add it again to displayed weapon DPS. Ordinary martial weapon quality scales physical damage. Price a corrupted 0% weapon as it stands.
- **Jewellery and jewels.** Subtract the item being removed before testing caps, attributes, Spirit and breakpoints. A 20% Glory Ruby replacing a 16% Ruby gains only four percentage points. Check what the socket costs. Verify the allocated nodes in a radius, negative rolls, affix limits and any passive points actually freed.
- **Build upgrades.** Compare the full swap in the intended configuration. Keep required skills, locks and utility. Separate single-hit survival from recovery. Do not count conditional bonuses as permanent or pay for more of a stat that produces no useful change. If a breakpoint is modelled but unconfirmed, state the assumption and the next in-game check.

## 7. Crafting checks before recommending a purchase

For a Horror glove base, switch off the finished-item Horror requirement. Set Corrupted No, Crafted No, rare gloves, pseudo Suffix Modifiers minimum 3, and exclude the augment line for increased Armour, Evasion and Energy Shield. Check for other socket bonuses, mirrored or otherwise restricted items, and confirm the resistance is native. Compare 260, 270 and 280 ES at the same quality. Look for one strong resistance and two acceptable losses. Two useful resistances can also be good if either surviving works.

Inspect advanced item text. One hybrid affix can print multiple lines. Check which side the new modifier occupies, what can be removed, and whether an existing craft, fracture or mod group interferes. Do not promise a targeted removal or equal odds without current evidence. A Divine rerolls values within existing tiers and can lower good rolls. Calculate realistic outcomes separately from the all-perfect ceiling.

Before any irreversible step, check quality, available sockets, finished-item alternatives, cost to replace the base and the value of stopping now. Treat corruption as optional. Never assume a second socket. Avoid socketing an expensive rune solely to advertise a hypothetical build.

## 8. Return a decision the player can use

Lead with one recommendation and name the strongest reason against it. Include the league, time checked, verified link and a short comparison of relevant stats, buyouts and age. Distinguish listings inspected from total matches. For a purchase, include the gold fee and the best fallback. For a sale, give an initial ask, quick-sale estimate and what would make you lower it. For a craft, say what can brick and what the failed outcome would still be worth. State any missing evidence plainly.
