Script_BG_limits = 11

-- ===== SHIFT TIMES (hhmm) - must be the same as in Script_Screen.lua =====
-- Normal: DAY_HM = 800 (08:00), NIGHT_HM = 2200 (22:00)
local DAY_HM   = 800
local NIGHT_HM = 2200

-- 23:59            -> HDX247.0 (Energy Data, Screen 7)
-- DAY_HM, NIGHT_HM -> HDX248.0 (Shift Data, Screen 10)
local es_last = 0   -- date (yyyymmdd) of the last 23:59 trigger
local sh_last = 0   -- date and time (yyyymmddhhmm) of the last shift trigger

function we_bg_init()
end

function we_bg_poll()
  local ok, t = pcall(os.date, "*t")
  if not ok then return end
  local code = t.year * 10000 + t.month * 100 + t.day
  if t.hour == 23 and t.min == 59 and es_last ~= code then
    es_last = code
    we_bas_setbit("@B_HDX247.0", 1)
  end
  local hm = t.hour * 100 + t.min
  if hm == DAY_HM or hm == NIGHT_HM then
    local c2 = code * 10000 + hm
    if sh_last ~= c2 then
      sh_last = c2
      we_bas_setbit("@B_HDX248.0", 1)
    end
  end
end
