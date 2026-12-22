# Energy Meter Reports on a WECON HMI

Daily and shift energy reports for 10 Modbus energy meters on a **WECON PI-series HMI** (PI3070ig, 800 × 480), with a **daily e-mail** of the night-shift consumption.

The project is built in **PIStudio** with two **Lua** scripts. The PIStudio project file (`HMIProject.pi2`) is not stored in this repository.

| Screen | What it shows |
|---|---|
| **6 – Energy Meters** | Live kWh reading of all 10 meters |
| **7 – Energy Data** | One row per day with all 10 readings, saved at 23:59 |
| **9 – Search Energy Data** | Choose a floor and a FROM/TO date: rows for those days, kWh used per floor and a TOTAL |
| **10 – Shift Energy Report** | Choose DAY or NIGHT and a date: START and END reading of all 10 meters, kWh used per meter and a TOTAL |
| **E-mail** | Every day at **09:30**: the NIGHT report (22:00 → 08:00) with kWh per meter and the TOTAL |

---

## Contents

- [Features](#features)
- [Repository layout](#repository-layout)
- [Hardware and meters](#hardware-and-meters)
- [How it works](#how-it-works)
- [Setup](#setup)
- [Using the screens](#using-the-screens)
- [Daily e-mail](#daily-e-mail)
- [Changing settings](#changing-settings)
- [Problems found and fixed](#problems-found-and-fixed)
- [Limits](#limits)

Detailed references:

- [`docs/ADDRESS_MAP.md`](docs/ADDRESS_MAP.md) – every HMI address the scripts use
- [`docs/EMAIL_SETUP.md`](docs/EMAIL_SETUP.md) – PIStudio e-mail, network and time settings
- [`docs/Energy_Meter_HMI_Guide.pdf`](docs/Energy_Meter_HMI_Guide.pdf) – first step-by-step guide (Screens 6–9)
- [`docs/WECON_Energy_HMI_Project.pptx`](docs/WECON_Energy_HMI_Project.pptx) – project presentation

---

## Features

- One row per day at 23:59 with all 10 meter readings (Screen 7)
- Search by date range and floor, with kWh used and a TOTAL (Screen 9)
- Shift report: **DAY = 08:00 → 22:00**, **NIGHT = 22:00 → 08:00 next day** (Screen 10)
- TOTAL never includes **SOLAR** (meter 7)
- Daily e-mail at **09:30** with last night's consumption
- Keeps working after power loss or restart (readings are kept in latched memory and in files on the HMI)

---

## Repository layout

```
README.md                        This file
CHANGELOG.md                     What changed and when
scripts/
  Script_BG.lua                  Background script: triggers at 08:00, 22:00 and 23:59
  Script_Screen.lua              Main script: reads meters, stores readings,
                                 Screen 9 search, Screen 10 shift report, daily e-mail
docs/
  ADDRESS_MAP.md                 All HDW / HDX / HAW addresses used
  EMAIL_SETUP.md                 E-mail, network and time-zone setup in PIStudio
  Energy_Meter_HMI_Guide.pdf     Original setup guide (Screens 6–9)
  WECON_Energy_HMI_Project.pptx  Project presentation
```

---

## Hardware and meters

- WECON PI-series HMI, 800 × 480, with Ethernet
- PIStudio
- 10 energy meters on **COM1, Modbus RTU** (connection `2`, slave IDs 1–10)
- kWh value: **32-bit float**, written in Lua as `@W_2#<id>:3223`
  (in a PIStudio Data Record channel: **Address Type 3, Address No 223**, shown as `2#1:3223`)

| No. | Name | Meter | Lua address |
|---|---|---|---|
| 1 | ACF6 | 6th floor AC | `@W_2#1:3223` |
| 2 | ACF5 | 5th floor AC | `@W_2#2:3223` |
| 3 | ACF4 | 4th floor AC | `@W_2#3:3223` |
| 4 | ACF3 | 3rd floor AC | `@W_2#4:3223` |
| 5 | ACF2 | 2nd floor AC | `@W_2#5:3223` |
| 6 | APFSW | Power factor panel | `@W_2#6:3223` |
| 7 | SLRINV | Solar inverter (not in TOTAL) | `@W_2#7:3223` |
| 8 | ACF1 | 1st floor AC | `@W_2#8:3223` |
| 9 | LFTCMN | Lift and common area | `@W_2#9:3223` |
| 10 | GRDBS | Ground and basement | `@W_2#10:3223` |

---

## How it works

```
             Script_BG.lua (always running)
   23:59 ──► HDX247.0 ──► Data Record "Energy Data" ──► Screen 7 / Screen 9 table
   08:00 ─┐
   22:00 ─┴► HDX248.0 ──► Data Record "Shift Data"  ──► Screen 10 table

             Script_Screen.lua (runs on every screen)
   reads 10 meters ──► own copy of readings
                        ├─ daily : user:energy_days.csv   + HAW3000–3919 (40 days)
                        └─ shift : user:energy_shifts.csv + HAW4000–4999 (20 days)
                     ──► Screen 9 / Screen 10 kWh cards
   09:30 ──► writes last night's kWh to HDW940–969 ──► HDX249.0 ──► PIStudio e-mail
```

1. **Daily row.** At 23:59 `Script_BG.lua` sets `HDX247.0`. The Data Record group **Energy Data** saves one row.
2. **Shift rows.** At 08:00 and 22:00 `Script_BG.lua` sets `HDX248.0`. The Data Record group **Shift Data** saves one row each time.
3. **Own copy.** A Lua script cannot read Data Record rows, so `Script_Screen.lua` keeps its own copy of the daily and shift readings, in a CSV file on the HMI and in latched memory (HAW) as a backup. If the HMI was off at exactly 08:00 or 22:00, the first reading in the next 60 minutes is saved.
4. **kWh used** = `round(END) − round(START)` per meter, in whole kWh. TOTAL = all meters except SOLAR.
5. **E-mail.** At 09:30 the script writes yesterday's date, today's date, and last night's kWh per meter into `HDW940`–`HDW969`, then sets `HDX249.0` 5 s later. PIStudio's e-mail function sends the mail on the rising edge of that bit.

---

## Setup

### 1. Scripts

1. Paste `scripts/Script_BG.lua` into **Script › lua › Script_BG.lua**.
2. Paste `scripts/Script_Screen.lua` into **Script › lua › Script_Screen.lua**.
3. **Compile**. Expect `0 Warning(s), 0 Error(s)`.

### 2. Data Record groups

| Group | Channels | Format | Sampling | Trigger bit |
|---|---|---|---|---|
| **Energy Data** | `2#1:3223` … `2#10:3223` (Type 3, Address 223, slave 1–10) | 32-bit float, 7 digits, 0 decimals | Trigger to record once and reset | `HDX247.0` |
| **Shift Data** | same 10 channels, same order | 32-bit float, 7 integer, 1 decimal | Trigger to record once and reset | `HDX248.0` |

### 3. Screen 9 – Search Energy Data

| Object | Address | Settings |
|---|---|---|
| Floor dropdown | `HDW240` | 0 All, 1–10 = meters in table order |
| FROM day / month / year | `HDW720` / `721` / `722` | Numeric input, 16-bit unsigned |
| TO day / month / year | `HDW723` / `724` / `725` | Numeric input, 16-bit unsigned |
| Search button | `HDX244.0` | Bit switch, Set ON |
| Table | Func address `HDW500` | Group Energy Data, tick **Advance** (uses `HDW500`–`519`), channel control `HDW520` |
| kWh cards 1–10 | `HDW740`, `742` … `758` | 32-bit unsigned, 0 decimals, hide when OFF `HDX711.0`–`.9` |
| TOTAL card | `HDW760` | 32-bit unsigned, hide bit `HDX711.10` |
| Period used | `HDW730`–`735` | 16-bit unsigned, hide bit `HDX711.11` |

### 4. Screen 10 – Shift Energy Report

| Object | Address | Settings |
|---|---|---|
| Shift dropdown | `HDW800` | 0 = DAY, 1 = NIGHT |
| Date day / month / year | `HDW801` / `802` / `803` | Numeric input, 16-bit unsigned (NIGHT: the date the night starts) |
| Show button | `HDX804.0` | Bit switch, Set ON (optional, the screen also refreshes every 2 s) |
| Status | `HDW806` | Word lamp, 7 states (see below) |
| Table | Func address `HDW900` | Group **Shift Data**, tick **Advance** (uses `HDW900`–`919`), **do not** tick *Display in reverse order*, own "one object one screen" setting |
| kWh cards 1–10 | `HDW860`, `862` … `878` | **32-bit unsigned, 0 decimals** (whole kWh), hide when OFF `HDX807.2` |
| TOTAL card | `HDW880` | 32-bit unsigned, 0 decimals, hide when OFF `HDX807.2` |
| File status (optional) | `HDW808` | 1 = file works, 2 = only 20 days in HAW |

Status values (`HDW806`):

| Value | Text |
|---|---|
| 0 | Wrong date |
| 1 | OK |
| 2 | Shift running – END is live |
| 3 | START reading missing |
| 4 | END reading missing |
| 5 | No readings for this shift |
| 6 | Shift not started yet |

### 5. E-mail, network and time zone

See [`docs/EMAIL_SETUP.md`](docs/EMAIL_SETUP.md). In short:

- HMI network: correct **gateway** and **DNS** (otherwise "Could not resolve host").
- Gmail / Google Workspace sender: use an **App Password** (16 characters, no spaces).
- **Project Settings › Time Synchronization/DST › HMI Time Zone = UTC+05:30**.
- Sending settings: trigger **bit `HDX249.0`, send on rising edge**.

### 6. Download

In the download dialog the ticked items are **kept** on the HMI:

| Item | Tick? | Why |
|---|---|---|
| Data Record | ✅ | keeps all saved rows |
| Latched Area | ✅ | keeps HAW readings and the "mail already sent today" marker |
| Custom File | ✅ | keeps `energy_days.csv` and `energy_shifts.csv` |
| Network Configuration | ❌ when IP/DNS/time settings were changed | otherwise the HMI keeps its old network settings |

Avoid downloading between 07:55–08:05, 21:55–22:05 and 23:55–00:05.

---

## Using the screens

**Screen 9:** choose a floor, enter FROM and TO, press **Search**. kWh used = last reading in the range − first reading. FROM and TO must be different days.

**Screen 10:** choose **DAY** or **NIGHT** and enter the date. For NIGHT, enter the date the night starts: **13/12** shows 13 Dec 22:00 → 14 Dec 08:00. The table shows the START and END rows, the cards show kWh used. While a shift is running, END is the live reading.

---

## Daily e-mail

- Sent every day at **09:30** (line 12 of `Script_Screen.lua`, `local MAIL_HM = 930`).
- Content: last night 22:00 → today 08:00, kWh of each meter and the TOTAL (without SOLAR).
- If the HMI is off at 09:30, the mail is sent when the HMI is on again, up to **12:30**.
- Only one mail per day, also after a restart.
- After power-on the script waits 90 s before sending, so the network is ready.
- A **Send mail** bit switch on `HDX250.0` (optional) sends the report at once.
- Values appear in square brackets, for example `[8]`. The HMI adds these brackets and they cannot be removed in PIStudio.

Mail registers written by the script:

| Address | Content |
|---|---|
| `HDW940` / `941` / `942` | Report start date (yesterday) d / m / y |
| `HDW967` / `968` / `969` | Report end date (today) d / m / y |
| `HDW954` … `HDW963` | NIGHT kWh of meter 1 … 10 |
| `HDW964` | NIGHT TOTAL (without SOLAR) |
| `HDW966` | 1 = both night readings found, 0 = missing |
| `HDW943` … `HDW953`, `HDW965` | DAY kWh, DAY TOTAL, DAY readings found (yesterday 08:00 → 22:00) |

---

## Changing settings

| What | Where |
|---|---|
| Mail time | `Script_Screen.lua` line 12: `local MAIL_HM = 930` (hhmm, no colon). Changing it sends one extra mail at the new time, which is useful for testing. |
| Shift times | `DAY_HM` / `NIGHT_HM` in **both** scripts (must match) |
| Recipients | PIStudio **E-mail settings › Recipient** › add, then move into **Group 1** |
| Meters left out of TOTAL | `TOTAL_SKIP` in `Script_Screen.lua` (default: meter 7, SOLAR) |

---

## Problems found and fixed

| Problem | Cause | Fix |
|---|---|---|
| Boxes showed 0, readings not saved | An address built in code (`"@W_HDW" .. 740`) does not work on this HMI | Every address is written out in full, e.g. `"@W_HDW740"` |
| Meter reads failed | Wrong register `33223` | Use `3223` |
| Shift Data timeout `[2#1:43223]` | Channel set as Type 4 / 3223 | Type 3 / Address 223 (shows as `2#1:3223`) |
| Background script stopped | `we_bas_gettickcount` does not work on this HMI | Keep `Script_BG.lua` very small |
| A row was saved every minute | Time-based sampling | Trigger mode with `HDX247.0` / `HDX248.0` |
| FROM date changed by itself | The table's auto refresh rewrites its own dates | Date boxes moved outside the table's address block; script rewrites the table dates when they change |
| Screen 10 rows flickered / vanished on DAY ↔ NIGHT | Table changed its own dates | Self-heal check (`sh_dates_changed`) |
| Cards did not match the table | First test reading was never overwritten | Shift readings always overwrite; file loader takes the last line |
| Mail: "SSL problem" in PIStudio test | PC-side test only | Test from the HMI instead |
| Mail: "Could not resolve host" | Wrong gateway / DNS, and *Network Configuration* was kept on download | Correct gateway and DNS; untick *Network Configuration* once |
| Mail: "535 BadCredentials" | Normal password / App Password with spaces | Google **App Password**, no spaces |
| Mail arrived with zeros | Button set the mail bit without preparing data | Button on `HDX250.0`; script prepares data, then sets `HDX249.0` |
| Timed mail never came | HMI time zone was **UTC+8**; after NTP sync the clock was 2:30 ahead | HMI Time Zone set to **UTC+05:30** |
| Timed mail lost after download | Mail fired at start-up before the network was ready | 90 s start-up delay |

Note: rows saved before the time-zone fix (before 21 Dec 2026, 16:00) display 2:30 earlier (22:00 shows as 19:30). The values are correct; only the time label moved.

---

## Limits

- **Daily history:** no limit while `user:energy_days.csv` works (`HDW726 = 1`); 40 days if only HAW is available.
- **Shift history:** no limit while `user:energy_shifts.csv` works (`HDW808 = 1`); 20 days if only HAW is available.
- **HMI off at 23:59:** that day has no daily row.
- **HMI off for the whole hour after 08:00 or 22:00:** that shift reading is missing.
- **E-mail body:** plain text with values in `[ ]`; bold or larger text depends on whether the HMI sends HTML.

---

## License

Internal Cyntexa project. Add a license before making this repository public.
