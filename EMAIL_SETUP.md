# Daily e-mail setup (PIStudio)

The HMI sends one mail every day at 09:30 with last night's consumption (22:00 → 08:00).

## 1. HMI network

The HMI needs internet access and a working DNS.

| Setting | Value used |
|---|---|
| HMI IP | `192.168.30.66` |
| Gateway | `192.168.30.1` |
| DNS 1 | office DNS (from `ipconfig /all` on a PC in the same network) |
| DNS 2 | `8.8.8.8` |

When you change these, **untick "Network Configuration"** in the download dialog once. If it stays ticked, the HMI keeps its old network settings.

## 2. Time zone

**Project Settings › Time Synchronization/DST**

| Setting | Value |
|---|---|
| HMI Time Zone | **UTC+05:30** |
| Enable Time Synchronization (NTP) | ticked |
| Run time synchronization when HMI starts | ticked |
| Servers | `0.pool.ntp.org` … `3.pool.ntp.org` |
| Update cycle | 3600 s |
| Automatic daylight saving time | not ticked |

The default time zone is UTC+8. With NTP on, the clock then runs 2:30 ahead of India time, and every timed action (mail, 08:00 / 22:00 readings, 23:59 row) happens at the wrong time.

## 3. E-mail settings

| Setting | Value |
|---|---|
| Enable mail | ticked |
| Sender name | `CyntexaHMI` |
| E-mail address | sender account |
| Password | **Google App Password** (16 characters, no spaces) |
| SMTP server | `smtp.gmail.com` |
| Port | `587` with **STARTTLS** (or `465` with SSL) |
| Error message | optional, address `HDW970`, shown in a Character Display (length 64) while testing |
| Manual trigger | **not** ticked (it uses `HDW100`–`HDW301` and clashes with the project) |

Do not store the password in this repository.

## 4. Recipients

**Recipient** › **Add** (name and e-mail) › select it › **>>** into **Group 1**. Everyone in Group 1 gets the mail.

## 5. Sending settings

| Setting | Value |
|---|---|
| Theme (subject) | `Night Energy Consumption Report` (fixed text, variables are not possible here) |
| Sending method | **Bit address trigger transmission** |
| Bit address | `HDX249.0` |
| Triggering condition | **Send on rising edge** |
| Recipient | Group 1 |

### Content items

Text items are fixed text, variable items are **16-bit unsigned** with the digits shown.

| # | Type | Text / address |
|---|---|---|
| 1 | Text | `Night Energy Consumption Report - ` |
| 2 | variable | `HDW940` (2) |
| 3 | Text | `/` |
| 4 | variable | `HDW941` (2) |
| 5 | Text | `/` |
| 6 | variable | `HDW942` (4) |
| 7 | Text | ` (10:00 PM) to ` |
| 8 | variable | `HDW967` (2) |
| 9 | Text | `/` |
| 10 | variable | `HDW968` (2) |
| 11 | Text | `/` |
| 12 | variable | `HDW969` (4) |
| 13 | Text | ` (08:00 AM)<br><br>ACF6 : ` |
| 14 | variable | `HDW954` (5) |
| 15 | Text | ` kWh<br>ACF5 : ` |
| 16 | variable | `HDW955` (5) |
| 17 | Text | ` kWh<br>ACF4 : ` |
| 18 | variable | `HDW956` (5) |
| 19 | Text | ` kWh<br>ACF3 : ` |
| 20 | variable | `HDW957` (5) |
| 21 | Text | ` kWh<br>ACF2 : ` |
| 22 | variable | `HDW958` (5) |
| 23 | Text | ` kWh<br>APFSW : ` |
| 24 | variable | `HDW959` (5) |
| 25 | Text | ` kWh<br>SOLAR : ` |
| 26 | variable | `HDW960` (5) |
| 27 | Text | ` kWh<br>ACF1 : ` |
| 28 | variable | `HDW961` (5) |
| 29 | Text | ` kWh<br>LIFT : ` |
| 30 | variable | `HDW962` (5) |
| 31 | Text | ` kWh<br>GRDBS : ` |
| 32 | variable | `HDW963` (5) |
| 33 | Text | ` kWh<br><br>TOTAL : ` |
| 34 | variable | `HDW964` (5) |
| 35 | Text | ` kWh (Solar excluded)` |

Notes:

- The HMI puts every variable in square brackets, for example `[8]`.
- An Enter inside a text item shows up as `↵` in the mail. Use `<br>` for a new line. If `<br>` shows up as text, the HMI sends plain text: use ` | ` as a separator instead.
- Use `-`, not the long dash `—`.
- PIStudio has no String format for variable items, so the whole body cannot be one text variable.

## 6. Test

1. Set `local MAIL_HM` (line 12 of `Script_Screen.lua`) to a time 5–10 minutes ahead, as shown on the HMI clock.
2. Compile → Download (Data Record, Latched Area, Custom File ticked).
3. The mail comes at that time. Changing the time allows one more mail on the same day.
4. Set `MAIL_HM` back to `930` and download again.

Or add a bit switch on `HDX250.0`: it prepares the report and sends it 5 s later.

## Error messages seen during setup

| Message | Fix |
|---|---|
| `Error: SSL problem!` (PIStudio "Test Sending settings") | PC-side test only; test from the HMI |
| `Could not resolve host: smtp.gmail.com` | Gateway / DNS wrong, or Network Configuration kept on download |
| `smtp-server: 535 5.7.8 BadCredentials` | Use an App Password without spaces |
