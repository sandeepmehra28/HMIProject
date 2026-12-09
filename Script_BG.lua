Script_BG_limits = 11

-- ===== Sirf roz 23:59 par Screen 7 (Data Record) mein ek row =====
-- (reading save karne ka kaam ab Script_Screen.lua ka worker karta hai)
local es_last = 0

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
