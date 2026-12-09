# Energy Meter Reports on WECON HMI

This project saves the reading of 10 energy meters every day and shows reports on a **WECON PI-series HMI**.
It is built with **PIStudio** and two **Lua** scripts.

| Screen | What you see |
|---|---|
| **Screen 6 – Energy Meters** | Live kWh reading of all 10 meters |
| **Screen 7 – Energy Data** | A table with one row per day. The row is saved at 23:59. |
| **Screen 9 – Search Energy Data** | Choose a floor and a FROM and TO date. You see the rows for those days and the kWh used on each floor, with a total. |

---

## What it can do

- Saves **one row per day** at 23:59 with all 10 meter readings.
- **Search by date:** choose FROM and TO.
- **Filter by floor:** All Floors or one floor.
- Shows **kWh used** on each floor and a **TOTAL**. Solar is not added to the total.
- Keeps working after the HMI is restarted.

---

## Files

```
README.md                    This file
Script_BG.lua                Small script that runs all the time. Saves the daily row at 23:59.
Script_Screen.lua            Main script. Reads meters, saves readings, does the Screen 9 search.
Energy_Meter_HMI_Guide.pdf   Full step-by-step guide
```

The PIStudio project file (`HMIProject.pi2`) is not in this repository.

---

## What you need

- WECON PI-series HMI, screen size 800 × 480
- PIStudio
- 10 energy meters on Modbus. The kWh reading is a 32-bit float at register **3223** (4x type).

| No. | Name in table | Meter | Address |
|---|---|---|---|
| 1 | ACF6 | 6th floor AC | `@W_2#1:3223` |
| 2 | ACF5 | 5th floor AC | `@W_2#2:3223` |
| 3 | ACF4 | 4th floor AC | `@W_2#3:3223` |
| 4 | ACF3 | 3rd floor AC | `@W_2#4:3223` |
| 5 | ACF2 | 2nd floor AC | `@W_2#5:3223` |
| 6 | APFSW | Power factor panel | `@W_2#6:3223` |
| 7 | SLRINV | Solar inverter | `@W_2#7:3223` |
| 8 | ACF1 | 1st floor AC | `@W_2#8:3223` |
| 9 | LFTCMN | Lift and common area | `@W_2#9:3223` |
| 10 | GRDBS | Ground and basement | `@W_2#10:3223` |

---

## How it works

1. At **23:59**, `Script_BG.lua` turns on bit `HDX247.0`.
2. The HMI's **Data Record** sees the bit and saves one row with all 10 readings. Screen 7 and Screen 9 show these rows.
3. `Script_Screen.lua` also saves its own copy of the daily reading:
   - in a file in the HMI, `user:energy_days.csv` (many years)
   - in HMI memory HAW (last 40 days, as a backup)
4. When you search on Screen 9, the script sends the dates to the table and works out the kWh used.

**Why the script keeps its own copy:** a Lua script cannot read rows from the Data Record table, so it needs its own copy to work out the kWh used.

---

## Setup

### Step 1 – Daily rows (Screen 7)

1. Go to **Project › Data Record** and make a group called **`Energy Data`**.
2. Add 10 channels: `2#1:3223` to `2#10:3223`, in the order of the meter table.
3. Data format: **32-bit floating**. Number format: **7 digits, 0 decimals**.
4. Sampling mode: **Trigger to record once and reset**. Trigger bit: **`HDX247.0`**.
5. On the Screen 7 table, tick **Display in reverse order** and set Start time to **Forward 365 Day**, **Span 366 Day**.

### Step 2 – Scripts

1. Copy `Script_BG.lua` into **Script › lua › Script_BG.lua**.
2. Copy `Script_Screen.lua` into **Script › lua › Script_Screen.lua**.
3. Click **Compile**. You should see `0 Warning(s), 0 Error(s)`.

### Step 3 – Screen 9 objects

| Object | Address | Settings |
|---|---|---|
| Floor dropdown | `HDW240` | 0 All Floors, 1 6th Flr, 2 5th Flr, 3 4th Flr, 4 3rd Flr, 5 2nd Flr, 6 PWR FACTOR, 7 SOLAR, 8 1st Flr, 9 LFT+CMN, 10 GRD+BS |
| FROM day / month / year | `HDW720` / `721` / `722` | Number input, 16-bit unsigned |
| TO day / month / year | `HDW723` / `724` / `725` | Number input, 16-bit unsigned |
| Search button | `HDX244.0` | Bit switch, Set ON |
| Table | Func Address `HDW500` | Tick *Advance*. It uses `HDW500` to `HDW519`. Channel control: `HDW520` |
| kWh cards, floors 1 to 10 | `HDW740`, `742` … `758` | **32-bit unsigned**. Hide when OFF: `HDX711.0` to `HDX711.9` |
| TOTAL card | `HDW760` | 32-bit unsigned. Hide bit `HDX711.10` |
| Date line (start and end date) | `HDW730` to `HDW735` | 16-bit unsigned. Hide bit `HDX711.11` |
| File status (optional) | `HDW726` | `1` = file works, `2` = file not working (only 40 days) |

> Do not put the FROM and TO boxes inside `HDW500`–`HDW520`. The table changes those addresses by itself.

### Step 4 – Download

In the download window, make sure these are **not ticked**:

- Clear history data / data record
- Clear alarm record
- Clear power-off (HAW) data
- Clear recipe

Do not download between **23:55 and 00:05**.

---

## How to use Screen 9

1. Choose **All Floors** or one floor.
2. Enter the **FROM** and **TO** dates.
3. Press **Search**.

**How the kWh used is worked out**

- **START** = the first daily reading in your date range (bottom row of the table)
- **END** = the last daily reading in your date range (top row of the table)
- **kWh used = END − START**
- **TOTAL** = all floors added together, **without SOLAR**. It shows only for All Floors.

Good to know:

- If FROM and TO are the same day, nothing shows. To see one day, pick two days. For example, 4 to 5 Dec shows the kWh used on 5 Dec.
- FROM must not be later than TO.

**Example:** FROM 4/12/2026, TO 8/12/2026 (END is 7 Dec): ACF5 `18270 → 18271 = 1`, ACF4 `28956 → 28969 = 13`, TOTAL `155`.

---

## Problems we found and how we fixed them

| Problem | Why it happened | Fix |
|---|---|---|
| Boxes showed 0, meters not read, readings not saved | On this HMI, an address made in code (like `"@W_HDW" .. 740`) does not work | Write every address in full, like `"@W_HDW740"` |
| Meter read was slow and failed | Wrong register `33223` | Use `3223` |
| Background script stopped | `we_bas_gettickcount` does not work on this HMI | Keep `Script_BG.lua` very small |
| A row was saved every minute or hour | Time-based saving | Use trigger mode with `HDX247.0` at 23:59 |
| FROM date changed by itself | The table's auto refresh changes its own dates | FROM and TO moved to `HDW720`–`725`. Auto refresh is on for only 2 seconds. |
| A card hid when TO was today | Live reading had decimals and was a little lower | Small differences (up to 2 kWh) show as 0 |
| Card number too big | 16-bit boxes stop at 65,535 | Use 32-bit boxes |

Also:

- To write a file, use `flash.file_write("user:…", "a", text)`.
- The table's Start time settings only change what you see. They never delete data.

---

## Limits

- **Space:** one row is about 50 to 100 bytes, so there is room for many years.
- **kWh history:** no limit while the file works (`HDW726 = 1`). Only 40 days if the file does not work.
- **HMI off at 23:59:** that day has no row. The search still works with the other days.

## Next ideas

- [ ] Taller rows and bigger text in the Screen 9 table
- [ ] Monthly report screen
- [ ] Export to USB as CSV
- [ ] E-mail report

---

## License

Internal Cyntexa project. Add a license before making this repository public.
