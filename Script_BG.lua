Script_BG_limits = 11

-- ===== Once a day at 23:59: save one row in the Screen 7 Data Record =====
-- Sets trigger bit HDX247.0; the Data Record saves the row and resets the bit.
-- (Script_Screen.lua keeps its own copy of the readings for consumption.)
local es_last = 0   -- date (yyyymmdd) of the last trigger, so it fires only once a day

function we_bg_init()
end

function we_bg_poll()
  local ok, t = pcall(os.date, "*t")
  if ok and t.hour == 23 and t.min == 59 then
    local code = t.year * 10000 + t.month * 100 + t.day
    if es_last ~= code then
      es_last = code
      we_bas_setbit("@B_HDX247.0", 1)
    end
  end
end
