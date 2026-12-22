# HMI address map

All addresses used by `Script_BG.lua` and `Script_Screen.lua`. Keep other objects out of these ranges.

> On this HMI every address in Lua must be a full string literal, for example `"@W_HDW740"`. Addresses built in code (`"@W_HDW" .. 740`) fail silently.

## Bits (HDX)

| Address | Used for | Written by |
|---|---|---|
| `HDX244.0` | Screen 9 Search button | Button → script resets |
| `HDX247.0` | Trigger Data Record **Energy Data** (23:59) | Script_BG |
| `HDX248.0` | Trigger Data Record **Shift Data** (08:00, 22:00) | Script_BG |
| `HDX249.0` | E-mail trigger (rising edge) | Script_Screen |
| `HDX250.0` | Optional "Send mail" button | Button → script resets |
| `HDX509.0`, `HDX513.0` | Screen 9 table refresh / advanced mode | Script_Screen |
| `HDX711.0`–`.11` | Screen 9 show bits (cards, TOTAL, period) | Script_Screen |
| `HDX804.0` | Screen 10 Show button | Button → script resets |
| `HDX807.0`–`.2` | Screen 10 show bits | Script_Screen |
| `HDX909.0`, `HDX913.0` | Screen 10 table refresh / advanced mode | Script_Screen |

## Words (HDW)

| Range | Used for |
|---|---|
| `HDW240` | Screen 9 floor dropdown |
| `HDW500`–`HDW520` | Screen 9 table function block (do not use for other objects) |
| `HDW711` | Screen 9 show bits |
| `HDW720`–`HDW725` | Screen 9 FROM / TO date |
| `HDW726` | Daily file status (1 = works, 2 = HAW only) |
| `HDW730`–`HDW735` | Screen 9 period used |
| `HDW740`–`HDW760` | Screen 9 kWh cards (32-bit, step 2) and TOTAL |
| `HDW800`–`HDW803` | Screen 10 shift and date |
| `HDW806` | Screen 10 status |
| `HDW807` | Screen 10 show bits |
| `HDW808` | Shift file status |
| `HDW810`–`HDW819` | Screen 10 START / END time |
| `HDW820`–`HDW858` | Screen 10 START / END readings × 10 (32-bit) |
| `HDW860`–`HDW880` | Screen 10 kWh cards (32-bit, whole kWh) and TOTAL |
| `HDW900`–`HDW919` | Screen 10 table function block (do not use for other objects) |
| `HDW940`–`HDW969` | Daily e-mail data (see README) |
| `HDW970`– | Optional: PIStudio e-mail error message (if enabled) |

## Latched memory (HAW)

| Range | Used for |
|---|---|
| `HAW3000`–`HAW3919` | Daily readings ring (40 days) |
| `HAW4000`–`HAW4999` | Shift readings ring (20 days × 2 × 25 words) |
| `HAW5000` | Month × 100 + day of the last timed mail |
| `HAW5001` | Mail time (`MAIL_HM`) of the last timed mail |

## Files on the HMI

| File | Content |
|---|---|
| `user:energy_days.csv` | One line per day: date + 10 readings |
| `user:energy_shifts.csv` | One line per shift reading: date, type (1 = 08:00, 2 = 22:00), time, 10 readings |
