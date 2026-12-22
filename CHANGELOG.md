# Changelog

## 2026-12-22 – Daily e-mail final

- Daily NIGHT report mail at 09:30 (`MAIL_HM = 930`).
- Mail sent once a day; catch-up until 12:30 if the HMI was off at 09:30.
- 90 s start-up delay before a timed mail (network ready).
- Today's date written to `HDW967`–`HDW969` for the mail's first line.
- HMI time zone corrected to UTC+05:30 (was UTC+8, clock ran 2:30 ahead after NTP sync).

## 2026-12-21 – E-mail

- PIStudio e-mail with bit trigger `HDX249.0` (rising edge).
- Report data in `HDW940`–`HDW966` (DAY and NIGHT kWh per meter, totals).
- Optional Send-mail button on `HDX250.0`.
- Network fixed: gateway `192.168.30.1`, office DNS + `8.8.8.8`.
- Gmail App Password for the sender account.

## 2026-12-20 – Screen 10 Shift Energy Report

- New Data Record group **Shift Data** (trigger `HDX248.0` at 08:00 and 22:00).
- Shift readings stored in `user:energy_shifts.csv` and `HAW4000`–`HAW4999`.
- DAY/NIGHT dropdown, date, status lamp, table (func address `HDW900`), kWh cards (`HDW860`–`HDW880`, whole kWh).
- Fixes: table dates self-heal on DAY ↔ NIGHT, shift readings overwrite, cards match the table.

## 2026-12-16 – Screens 6–9

- Daily row at 23:59 (`HDX247.0`), Screen 7 table.
- Screen 9 search by date and floor with kWh cards and TOTAL (without SOLAR).
- Daily readings in `user:energy_days.csv` and `HAW3000`–`HAW3919`.
