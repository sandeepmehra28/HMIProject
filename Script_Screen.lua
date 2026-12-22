Script_Screen_limits = 11

-- =====================================================
-- DAILY MAIL TIME  (hhmm, without ':')
--   900 = 09:00   1645 = 16:45   1705 = 17:05
-- Change only this number, then Compile -> Download.
-- The mail goes once a day at this time (NIGHT report 22:00 -> 08:00).
-- If the HMI is off at that time, it goes when the HMI is on again
-- (up to 3 hours later). If you change the time, it goes once more
-- at the new time (useful for testing).
-- =====================================================
local MAIL_HM = 930

-- =====================================================
-- ENERGY - Screen 9 (table + consumption)
--
-- Small values (dates, flags) are written with 16-bit words (0 - 9999).
-- Consumption values are written as 32-bit numbers.
--
-- Screen 9 table (Data Record Display), Function address = HDW500:
--   HDW500/501/502 = FROM year/month/day   HDW514/515/516 = TO year/month/day
--   HDW503-505 = 0:00:00   HDW517-519 = 23:59:59   HDX513.0 = 1   HDX509.0 = refresh
-- HDW240 = Floor dropdown (0 = All, 1..10)   HDW520 = table channel control
-- HDX244.0 = Search button
--
-- DATE BOXES ON SCREEN: FROM day/month/year = HDW720/721/722
--                       TO   day/month/year = HDW723/724/725
--   (the script copies them into the table's HDW500.. / HDW514..)
-- CONSUMPTION:
--   32-bit unsigned boxes: HDW740,742,...,758 = consumption of floor 1..10
--   HDW760          = TOTAL (without SOLAR)
--   HDW730-735      = period used for consumption (start d/m/y, end d/m/y)
--                     show bit = HDX711.11
--   HDW726          = file status (1 = yearly file works, 2 = not available)
--   HDW711          = show bits: bit0..bit9 = floor cards, bit10 = TOTAL card
--
-- Meter order: 1 ACF6, 2 ACF5, 3 ACF4, 4 ACF3, 5 ACF2, 6 APFSW,
--              7 SLRINV, 8 ACF1, 9 LFTCMN, 10 GRDBS
-- =====================================================
local TOTAL_SKIP = { [7] = true }          -- SOLAR is not added to TOTAL

-- Readings from before this script was running (copied from the Screen 7 table).
-- The 2 Dec line is the last reading of that day (18:06).
local ES_OLD = {
  { 2026, 12, 2, { 751, 18269, 28943, 70449, 45516, 1681, 113411, 4520, 11922, 1144 } },
  { 2026, 12, 3, { 751, 18269, 28946, 70453, 45517, 1686, 113618, 4520, 11977, 1145 } },
  { 2026, 12, 4, { 751, 18270, 28956, 70460, 45518, 1692, 113836, 4521, 12020, 1146 } },
  { 2026, 12, 5, { 751, 18270, 28957, 70461, 45518, 1701, 114046, 4521, 12060, 1147 } },
  { 2026, 12, 6, { 751, 18271, 28958, 70463, 45518, 1710, 114251, 4521, 12078, 1148 } },
  { 2026, 12, 7, { 751, 18271, 28969, 70474, 45518, 1716, 114452, 4521, 12120, 1149 } },
}

-- ON THIS HMI: every address must be written out in full as "...".
-- An address built in code (like "@W_HDW" .. 700) silently fails.

local M_A = { "@W_2#1:3223", "@W_2#2:3223", "@W_2#3:3223", "@W_2#4:3223", "@W_2#5:3223", "@W_2#6:3223", "@W_2#7:3223", "@W_2#8:3223", "@W_2#9:3223", "@W_2#10:3223" }
local M_B = { "@W_2#1:3224", "@W_2#2:3224", "@W_2#3:3224", "@W_2#4:3224", "@W_2#5:3224", "@W_2#6:3224", "@W_2#7:3224", "@W_2#8:3224", "@W_2#9:3224", "@W_2#10:3224" }
local F_A = { "@W_HDW740", "@W_HDW742", "@W_HDW744", "@W_HDW746", "@W_HDW748", "@W_HDW750", "@W_HDW752", "@W_HDW754", "@W_HDW756", "@W_HDW758" }

-- ---------- write a small number (0..9999) ----------
local function w(addr, v)
  v = math.floor(v or 0)
  if v < 0 then v = 0 end
  if v > 9999 then v = 9999 end
  pcall(we_bas_setword, addr, v)
end

-- write a 32-bit number (consumption) with we_bas_setdword
local function wd(addr, v)
  v = math.floor(v or 0)
  if v < 0 then v = 0 end
  pcall(we_bas_setdword, addr, v)
end

local function rw(addr)
  local ok, v = pcall(we_bas_getword, addr)
  if ok and type(v) == "number" then return math.floor(v) end
  return nil
end

-- ---------- read a float from a meter (read only) ----------
local function bits2f(u)
  u = math.floor(u) & 0xFFFFFFFF
  local e = (u >> 23) & 0xFF
  local m = u & 0x7FFFFF
  if e == 0 or e == 255 then return 0.0 end
  local v = (1.0 + m / 8388608) * (2.0 ^ (e - 127))
  if (u >> 31) == 1 then v = -v end
  return v
end

local function swap(u)
  u = math.floor(u) & 0xFFFFFFFF
  return ((u & 0xFFFF) << 16) | (u >> 16)
end

local function pick(list, hint)
  local best = nil
  for _, v in ipairs(list) do
    if v and v == v and v > 0 and v < 1e8 then
      if hint == nil then return v end
      local ok = v >= hint - 1 and v <= hint * 1.5 + 1000
      if ok then
        if best == nil or math.abs(v - hint) < math.abs(best - hint) then best = v end
      end
    end
  end
  return best
end

local function read_meter(i, hint)
  local a1 = M_A[i]
  local a2 = M_B[i]
  local c = {}
  local ok, v = pcall(we_bas_getfloat, a1)
  if ok and type(v) == "number" then c[#c + 1] = v end
  local ok2, u = pcall(we_bas_getdword, a1)
  if ok2 and type(u) == "number" then
    c[#c + 1] = bits2f(u); c[#c + 1] = bits2f(swap(u))
  end
  local w1, w2 = rw(a1), rw(a2)
  if w1 and w2 then
    c[#c + 1] = bits2f((w2 & 0xFFFF) * 65536 + (w1 & 0xFFFF))
    c[#c + 1] = bits2f((w1 & 0xFFFF) * 65536 + (w2 & 0xFFFF))
  end
  return pick(c, hint)
end

-- ---------- store of daily readings ----------
-- ON THIS HMI every address must be written out in full ("@W_HAW3000").
-- An address built in code does not work, so all addresses are listed below.
-- HAW keeps a 40-day ring, 23 words per day (all small numbers):
-- [0]=777  [1]=year-2000  [2]=month*100+day
-- 2 words per meter: x = reading*10 ; x % 10000 , x // 10000
local HAWT = {
  "@W_HAW3000", "@W_HAW3001", "@W_HAW3002", "@W_HAW3003", "@W_HAW3004", "@W_HAW3005", "@W_HAW3006", "@W_HAW3007",
  "@W_HAW3008", "@W_HAW3009", "@W_HAW3010", "@W_HAW3011", "@W_HAW3012", "@W_HAW3013", "@W_HAW3014", "@W_HAW3015",
  "@W_HAW3016", "@W_HAW3017", "@W_HAW3018", "@W_HAW3019", "@W_HAW3020", "@W_HAW3021", "@W_HAW3022", "@W_HAW3023",
  "@W_HAW3024", "@W_HAW3025", "@W_HAW3026", "@W_HAW3027", "@W_HAW3028", "@W_HAW3029", "@W_HAW3030", "@W_HAW3031",
  "@W_HAW3032", "@W_HAW3033", "@W_HAW3034", "@W_HAW3035", "@W_HAW3036", "@W_HAW3037", "@W_HAW3038", "@W_HAW3039",
  "@W_HAW3040", "@W_HAW3041", "@W_HAW3042", "@W_HAW3043", "@W_HAW3044", "@W_HAW3045", "@W_HAW3046", "@W_HAW3047",
  "@W_HAW3048", "@W_HAW3049", "@W_HAW3050", "@W_HAW3051", "@W_HAW3052", "@W_HAW3053", "@W_HAW3054", "@W_HAW3055",
  "@W_HAW3056", "@W_HAW3057", "@W_HAW3058", "@W_HAW3059", "@W_HAW3060", "@W_HAW3061", "@W_HAW3062", "@W_HAW3063",
  "@W_HAW3064", "@W_HAW3065", "@W_HAW3066", "@W_HAW3067", "@W_HAW3068", "@W_HAW3069", "@W_HAW3070", "@W_HAW3071",
  "@W_HAW3072", "@W_HAW3073", "@W_HAW3074", "@W_HAW3075", "@W_HAW3076", "@W_HAW3077", "@W_HAW3078", "@W_HAW3079",
  "@W_HAW3080", "@W_HAW3081", "@W_HAW3082", "@W_HAW3083", "@W_HAW3084", "@W_HAW3085", "@W_HAW3086", "@W_HAW3087",
  "@W_HAW3088", "@W_HAW3089", "@W_HAW3090", "@W_HAW3091", "@W_HAW3092", "@W_HAW3093", "@W_HAW3094", "@W_HAW3095",
  "@W_HAW3096", "@W_HAW3097", "@W_HAW3098", "@W_HAW3099", "@W_HAW3100", "@W_HAW3101", "@W_HAW3102", "@W_HAW3103",
  "@W_HAW3104", "@W_HAW3105", "@W_HAW3106", "@W_HAW3107", "@W_HAW3108", "@W_HAW3109", "@W_HAW3110", "@W_HAW3111",
  "@W_HAW3112", "@W_HAW3113", "@W_HAW3114", "@W_HAW3115", "@W_HAW3116", "@W_HAW3117", "@W_HAW3118", "@W_HAW3119",
  "@W_HAW3120", "@W_HAW3121", "@W_HAW3122", "@W_HAW3123", "@W_HAW3124", "@W_HAW3125", "@W_HAW3126", "@W_HAW3127",
  "@W_HAW3128", "@W_HAW3129", "@W_HAW3130", "@W_HAW3131", "@W_HAW3132", "@W_HAW3133", "@W_HAW3134", "@W_HAW3135",
  "@W_HAW3136", "@W_HAW3137", "@W_HAW3138", "@W_HAW3139", "@W_HAW3140", "@W_HAW3141", "@W_HAW3142", "@W_HAW3143",
  "@W_HAW3144", "@W_HAW3145", "@W_HAW3146", "@W_HAW3147", "@W_HAW3148", "@W_HAW3149", "@W_HAW3150", "@W_HAW3151",
  "@W_HAW3152", "@W_HAW3153", "@W_HAW3154", "@W_HAW3155", "@W_HAW3156", "@W_HAW3157", "@W_HAW3158", "@W_HAW3159",
  "@W_HAW3160", "@W_HAW3161", "@W_HAW3162", "@W_HAW3163", "@W_HAW3164", "@W_HAW3165", "@W_HAW3166", "@W_HAW3167",
  "@W_HAW3168", "@W_HAW3169", "@W_HAW3170", "@W_HAW3171", "@W_HAW3172", "@W_HAW3173", "@W_HAW3174", "@W_HAW3175",
  "@W_HAW3176", "@W_HAW3177", "@W_HAW3178", "@W_HAW3179", "@W_HAW3180", "@W_HAW3181", "@W_HAW3182", "@W_HAW3183",
  "@W_HAW3184", "@W_HAW3185", "@W_HAW3186", "@W_HAW3187", "@W_HAW3188", "@W_HAW3189", "@W_HAW3190", "@W_HAW3191",
  "@W_HAW3192", "@W_HAW3193", "@W_HAW3194", "@W_HAW3195", "@W_HAW3196", "@W_HAW3197", "@W_HAW3198", "@W_HAW3199",
  "@W_HAW3200", "@W_HAW3201", "@W_HAW3202", "@W_HAW3203", "@W_HAW3204", "@W_HAW3205", "@W_HAW3206", "@W_HAW3207",
  "@W_HAW3208", "@W_HAW3209", "@W_HAW3210", "@W_HAW3211", "@W_HAW3212", "@W_HAW3213", "@W_HAW3214", "@W_HAW3215",
  "@W_HAW3216", "@W_HAW3217", "@W_HAW3218", "@W_HAW3219", "@W_HAW3220", "@W_HAW3221", "@W_HAW3222", "@W_HAW3223",
  "@W_HAW3224", "@W_HAW3225", "@W_HAW3226", "@W_HAW3227", "@W_HAW3228", "@W_HAW3229", "@W_HAW3230", "@W_HAW3231",
  "@W_HAW3232", "@W_HAW3233", "@W_HAW3234", "@W_HAW3235", "@W_HAW3236", "@W_HAW3237", "@W_HAW3238", "@W_HAW3239",
  "@W_HAW3240", "@W_HAW3241", "@W_HAW3242", "@W_HAW3243", "@W_HAW3244", "@W_HAW3245", "@W_HAW3246", "@W_HAW3247",
  "@W_HAW3248", "@W_HAW3249", "@W_HAW3250", "@W_HAW3251", "@W_HAW3252", "@W_HAW3253", "@W_HAW3254", "@W_HAW3255",
  "@W_HAW3256", "@W_HAW3257", "@W_HAW3258", "@W_HAW3259", "@W_HAW3260", "@W_HAW3261", "@W_HAW3262", "@W_HAW3263",
  "@W_HAW3264", "@W_HAW3265", "@W_HAW3266", "@W_HAW3267", "@W_HAW3268", "@W_HAW3269", "@W_HAW3270", "@W_HAW3271",
  "@W_HAW3272", "@W_HAW3273", "@W_HAW3274", "@W_HAW3275", "@W_HAW3276", "@W_HAW3277", "@W_HAW3278", "@W_HAW3279",
  "@W_HAW3280", "@W_HAW3281", "@W_HAW3282", "@W_HAW3283", "@W_HAW3284", "@W_HAW3285", "@W_HAW3286", "@W_HAW3287",
  "@W_HAW3288", "@W_HAW3289", "@W_HAW3290", "@W_HAW3291", "@W_HAW3292", "@W_HAW3293", "@W_HAW3294", "@W_HAW3295",
  "@W_HAW3296", "@W_HAW3297", "@W_HAW3298", "@W_HAW3299", "@W_HAW3300", "@W_HAW3301", "@W_HAW3302", "@W_HAW3303",
  "@W_HAW3304", "@W_HAW3305", "@W_HAW3306", "@W_HAW3307", "@W_HAW3308", "@W_HAW3309", "@W_HAW3310", "@W_HAW3311",
  "@W_HAW3312", "@W_HAW3313", "@W_HAW3314", "@W_HAW3315", "@W_HAW3316", "@W_HAW3317", "@W_HAW3318", "@W_HAW3319",
  "@W_HAW3320", "@W_HAW3321", "@W_HAW3322", "@W_HAW3323", "@W_HAW3324", "@W_HAW3325", "@W_HAW3326", "@W_HAW3327",
  "@W_HAW3328", "@W_HAW3329", "@W_HAW3330", "@W_HAW3331", "@W_HAW3332", "@W_HAW3333", "@W_HAW3334", "@W_HAW3335",
  "@W_HAW3336", "@W_HAW3337", "@W_HAW3338", "@W_HAW3339", "@W_HAW3340", "@W_HAW3341", "@W_HAW3342", "@W_HAW3343",
  "@W_HAW3344", "@W_HAW3345", "@W_HAW3346", "@W_HAW3347", "@W_HAW3348", "@W_HAW3349", "@W_HAW3350", "@W_HAW3351",
  "@W_HAW3352", "@W_HAW3353", "@W_HAW3354", "@W_HAW3355", "@W_HAW3356", "@W_HAW3357", "@W_HAW3358", "@W_HAW3359",
  "@W_HAW3360", "@W_HAW3361", "@W_HAW3362", "@W_HAW3363", "@W_HAW3364", "@W_HAW3365", "@W_HAW3366", "@W_HAW3367",
  "@W_HAW3368", "@W_HAW3369", "@W_HAW3370", "@W_HAW3371", "@W_HAW3372", "@W_HAW3373", "@W_HAW3374", "@W_HAW3375",
  "@W_HAW3376", "@W_HAW3377", "@W_HAW3378", "@W_HAW3379", "@W_HAW3380", "@W_HAW3381", "@W_HAW3382", "@W_HAW3383",
  "@W_HAW3384", "@W_HAW3385", "@W_HAW3386", "@W_HAW3387", "@W_HAW3388", "@W_HAW3389", "@W_HAW3390", "@W_HAW3391",
  "@W_HAW3392", "@W_HAW3393", "@W_HAW3394", "@W_HAW3395", "@W_HAW3396", "@W_HAW3397", "@W_HAW3398", "@W_HAW3399",
  "@W_HAW3400", "@W_HAW3401", "@W_HAW3402", "@W_HAW3403", "@W_HAW3404", "@W_HAW3405", "@W_HAW3406", "@W_HAW3407",
  "@W_HAW3408", "@W_HAW3409", "@W_HAW3410", "@W_HAW3411", "@W_HAW3412", "@W_HAW3413", "@W_HAW3414", "@W_HAW3415",
  "@W_HAW3416", "@W_HAW3417", "@W_HAW3418", "@W_HAW3419", "@W_HAW3420", "@W_HAW3421", "@W_HAW3422", "@W_HAW3423",
  "@W_HAW3424", "@W_HAW3425", "@W_HAW3426", "@W_HAW3427", "@W_HAW3428", "@W_HAW3429", "@W_HAW3430", "@W_HAW3431",
  "@W_HAW3432", "@W_HAW3433", "@W_HAW3434", "@W_HAW3435", "@W_HAW3436", "@W_HAW3437", "@W_HAW3438", "@W_HAW3439",
  "@W_HAW3440", "@W_HAW3441", "@W_HAW3442", "@W_HAW3443", "@W_HAW3444", "@W_HAW3445", "@W_HAW3446", "@W_HAW3447",
  "@W_HAW3448", "@W_HAW3449", "@W_HAW3450", "@W_HAW3451", "@W_HAW3452", "@W_HAW3453", "@W_HAW3454", "@W_HAW3455",
  "@W_HAW3456", "@W_HAW3457", "@W_HAW3458", "@W_HAW3459", "@W_HAW3460", "@W_HAW3461", "@W_HAW3462", "@W_HAW3463",
  "@W_HAW3464", "@W_HAW3465", "@W_HAW3466", "@W_HAW3467", "@W_HAW3468", "@W_HAW3469", "@W_HAW3470", "@W_HAW3471",
  "@W_HAW3472", "@W_HAW3473", "@W_HAW3474", "@W_HAW3475", "@W_HAW3476", "@W_HAW3477", "@W_HAW3478", "@W_HAW3479",
  "@W_HAW3480", "@W_HAW3481", "@W_HAW3482", "@W_HAW3483", "@W_HAW3484", "@W_HAW3485", "@W_HAW3486", "@W_HAW3487",
  "@W_HAW3488", "@W_HAW3489", "@W_HAW3490", "@W_HAW3491", "@W_HAW3492", "@W_HAW3493", "@W_HAW3494", "@W_HAW3495",
  "@W_HAW3496", "@W_HAW3497", "@W_HAW3498", "@W_HAW3499", "@W_HAW3500", "@W_HAW3501", "@W_HAW3502", "@W_HAW3503",
  "@W_HAW3504", "@W_HAW3505", "@W_HAW3506", "@W_HAW3507", "@W_HAW3508", "@W_HAW3509", "@W_HAW3510", "@W_HAW3511",
  "@W_HAW3512", "@W_HAW3513", "@W_HAW3514", "@W_HAW3515", "@W_HAW3516", "@W_HAW3517", "@W_HAW3518", "@W_HAW3519",
  "@W_HAW3520", "@W_HAW3521", "@W_HAW3522", "@W_HAW3523", "@W_HAW3524", "@W_HAW3525", "@W_HAW3526", "@W_HAW3527",
  "@W_HAW3528", "@W_HAW3529", "@W_HAW3530", "@W_HAW3531", "@W_HAW3532", "@W_HAW3533", "@W_HAW3534", "@W_HAW3535",
  "@W_HAW3536", "@W_HAW3537", "@W_HAW3538", "@W_HAW3539", "@W_HAW3540", "@W_HAW3541", "@W_HAW3542", "@W_HAW3543",
  "@W_HAW3544", "@W_HAW3545", "@W_HAW3546", "@W_HAW3547", "@W_HAW3548", "@W_HAW3549", "@W_HAW3550", "@W_HAW3551",
  "@W_HAW3552", "@W_HAW3553", "@W_HAW3554", "@W_HAW3555", "@W_HAW3556", "@W_HAW3557", "@W_HAW3558", "@W_HAW3559",
  "@W_HAW3560", "@W_HAW3561", "@W_HAW3562", "@W_HAW3563", "@W_HAW3564", "@W_HAW3565", "@W_HAW3566", "@W_HAW3567",
  "@W_HAW3568", "@W_HAW3569", "@W_HAW3570", "@W_HAW3571", "@W_HAW3572", "@W_HAW3573", "@W_HAW3574", "@W_HAW3575",
  "@W_HAW3576", "@W_HAW3577", "@W_HAW3578", "@W_HAW3579", "@W_HAW3580", "@W_HAW3581", "@W_HAW3582", "@W_HAW3583",
  "@W_HAW3584", "@W_HAW3585", "@W_HAW3586", "@W_HAW3587", "@W_HAW3588", "@W_HAW3589", "@W_HAW3590", "@W_HAW3591",
  "@W_HAW3592", "@W_HAW3593", "@W_HAW3594", "@W_HAW3595", "@W_HAW3596", "@W_HAW3597", "@W_HAW3598", "@W_HAW3599",
  "@W_HAW3600", "@W_HAW3601", "@W_HAW3602", "@W_HAW3603", "@W_HAW3604", "@W_HAW3605", "@W_HAW3606", "@W_HAW3607",
  "@W_HAW3608", "@W_HAW3609", "@W_HAW3610", "@W_HAW3611", "@W_HAW3612", "@W_HAW3613", "@W_HAW3614", "@W_HAW3615",
  "@W_HAW3616", "@W_HAW3617", "@W_HAW3618", "@W_HAW3619", "@W_HAW3620", "@W_HAW3621", "@W_HAW3622", "@W_HAW3623",
  "@W_HAW3624", "@W_HAW3625", "@W_HAW3626", "@W_HAW3627", "@W_HAW3628", "@W_HAW3629", "@W_HAW3630", "@W_HAW3631",
  "@W_HAW3632", "@W_HAW3633", "@W_HAW3634", "@W_HAW3635", "@W_HAW3636", "@W_HAW3637", "@W_HAW3638", "@W_HAW3639",
  "@W_HAW3640", "@W_HAW3641", "@W_HAW3642", "@W_HAW3643", "@W_HAW3644", "@W_HAW3645", "@W_HAW3646", "@W_HAW3647",
  "@W_HAW3648", "@W_HAW3649", "@W_HAW3650", "@W_HAW3651", "@W_HAW3652", "@W_HAW3653", "@W_HAW3654", "@W_HAW3655",
  "@W_HAW3656", "@W_HAW3657", "@W_HAW3658", "@W_HAW3659", "@W_HAW3660", "@W_HAW3661", "@W_HAW3662", "@W_HAW3663",
  "@W_HAW3664", "@W_HAW3665", "@W_HAW3666", "@W_HAW3667", "@W_HAW3668", "@W_HAW3669", "@W_HAW3670", "@W_HAW3671",
  "@W_HAW3672", "@W_HAW3673", "@W_HAW3674", "@W_HAW3675", "@W_HAW3676", "@W_HAW3677", "@W_HAW3678", "@W_HAW3679",
  "@W_HAW3680", "@W_HAW3681", "@W_HAW3682", "@W_HAW3683", "@W_HAW3684", "@W_HAW3685", "@W_HAW3686", "@W_HAW3687",
  "@W_HAW3688", "@W_HAW3689", "@W_HAW3690", "@W_HAW3691", "@W_HAW3692", "@W_HAW3693", "@W_HAW3694", "@W_HAW3695",
  "@W_HAW3696", "@W_HAW3697", "@W_HAW3698", "@W_HAW3699", "@W_HAW3700", "@W_HAW3701", "@W_HAW3702", "@W_HAW3703",
  "@W_HAW3704", "@W_HAW3705", "@W_HAW3706", "@W_HAW3707", "@W_HAW3708", "@W_HAW3709", "@W_HAW3710", "@W_HAW3711",
  "@W_HAW3712", "@W_HAW3713", "@W_HAW3714", "@W_HAW3715", "@W_HAW3716", "@W_HAW3717", "@W_HAW3718", "@W_HAW3719",
  "@W_HAW3720", "@W_HAW3721", "@W_HAW3722", "@W_HAW3723", "@W_HAW3724", "@W_HAW3725", "@W_HAW3726", "@W_HAW3727",
  "@W_HAW3728", "@W_HAW3729", "@W_HAW3730", "@W_HAW3731", "@W_HAW3732", "@W_HAW3733", "@W_HAW3734", "@W_HAW3735",
  "@W_HAW3736", "@W_HAW3737", "@W_HAW3738", "@W_HAW3739", "@W_HAW3740", "@W_HAW3741", "@W_HAW3742", "@W_HAW3743",
  "@W_HAW3744", "@W_HAW3745", "@W_HAW3746", "@W_HAW3747", "@W_HAW3748", "@W_HAW3749", "@W_HAW3750", "@W_HAW3751",
  "@W_HAW3752", "@W_HAW3753", "@W_HAW3754", "@W_HAW3755", "@W_HAW3756", "@W_HAW3757", "@W_HAW3758", "@W_HAW3759",
  "@W_HAW3760", "@W_HAW3761", "@W_HAW3762", "@W_HAW3763", "@W_HAW3764", "@W_HAW3765", "@W_HAW3766", "@W_HAW3767",
  "@W_HAW3768", "@W_HAW3769", "@W_HAW3770", "@W_HAW3771", "@W_HAW3772", "@W_HAW3773", "@W_HAW3774", "@W_HAW3775",
  "@W_HAW3776", "@W_HAW3777", "@W_HAW3778", "@W_HAW3779", "@W_HAW3780", "@W_HAW3781", "@W_HAW3782", "@W_HAW3783",
  "@W_HAW3784", "@W_HAW3785", "@W_HAW3786", "@W_HAW3787", "@W_HAW3788", "@W_HAW3789", "@W_HAW3790", "@W_HAW3791",
  "@W_HAW3792", "@W_HAW3793", "@W_HAW3794", "@W_HAW3795", "@W_HAW3796", "@W_HAW3797", "@W_HAW3798", "@W_HAW3799",
  "@W_HAW3800", "@W_HAW3801", "@W_HAW3802", "@W_HAW3803", "@W_HAW3804", "@W_HAW3805", "@W_HAW3806", "@W_HAW3807",
  "@W_HAW3808", "@W_HAW3809", "@W_HAW3810", "@W_HAW3811", "@W_HAW3812", "@W_HAW3813", "@W_HAW3814", "@W_HAW3815",
  "@W_HAW3816", "@W_HAW3817", "@W_HAW3818", "@W_HAW3819", "@W_HAW3820", "@W_HAW3821", "@W_HAW3822", "@W_HAW3823",
  "@W_HAW3824", "@W_HAW3825", "@W_HAW3826", "@W_HAW3827", "@W_HAW3828", "@W_HAW3829", "@W_HAW3830", "@W_HAW3831",
  "@W_HAW3832", "@W_HAW3833", "@W_HAW3834", "@W_HAW3835", "@W_HAW3836", "@W_HAW3837", "@W_HAW3838", "@W_HAW3839",
  "@W_HAW3840", "@W_HAW3841", "@W_HAW3842", "@W_HAW3843", "@W_HAW3844", "@W_HAW3845", "@W_HAW3846", "@W_HAW3847",
  "@W_HAW3848", "@W_HAW3849", "@W_HAW3850", "@W_HAW3851", "@W_HAW3852", "@W_HAW3853", "@W_HAW3854", "@W_HAW3855",
  "@W_HAW3856", "@W_HAW3857", "@W_HAW3858", "@W_HAW3859", "@W_HAW3860", "@W_HAW3861", "@W_HAW3862", "@W_HAW3863",
  "@W_HAW3864", "@W_HAW3865", "@W_HAW3866", "@W_HAW3867", "@W_HAW3868", "@W_HAW3869", "@W_HAW3870", "@W_HAW3871",
  "@W_HAW3872", "@W_HAW3873", "@W_HAW3874", "@W_HAW3875", "@W_HAW3876", "@W_HAW3877", "@W_HAW3878", "@W_HAW3879",
  "@W_HAW3880", "@W_HAW3881", "@W_HAW3882", "@W_HAW3883", "@W_HAW3884", "@W_HAW3885", "@W_HAW3886", "@W_HAW3887",
  "@W_HAW3888", "@W_HAW3889", "@W_HAW3890", "@W_HAW3891", "@W_HAW3892", "@W_HAW3893", "@W_HAW3894", "@W_HAW3895",
  "@W_HAW3896", "@W_HAW3897", "@W_HAW3898", "@W_HAW3899", "@W_HAW3900", "@W_HAW3901", "@W_HAW3902", "@W_HAW3903",
  "@W_HAW3904", "@W_HAW3905", "@W_HAW3906", "@W_HAW3907", "@W_HAW3908", "@W_HAW3909", "@W_HAW3910", "@W_HAW3911",
  "@W_HAW3912", "@W_HAW3913", "@W_HAW3914", "@W_HAW3915", "@W_HAW3916", "@W_HAW3917", "@W_HAW3918", "@W_HAW3919",
}

local MEM = {}

local function daynum(y, m, d)
  return math.floor(os.time({ year = y, month = m, day = d, hour = 12 }) // 86400)
end

local function key(y, m, d) return math.floor(y * 10000 + m * 100 + d) end

local function slot(y, m, d)
  return math.floor((daynum(y, m, d) % 40) * 23)
end

local function haw(n) return HAWT[math.floor(n) + 1] end

local function haw_read(y, m, d)
  local b = slot(y, m, d)
  if rw(haw(b)) ~= 777 then return nil end
  if rw(haw(b + 1)) ~= y - 2000 then return nil end
  if rw(haw(b + 2)) ~= m * 100 + d then return nil end
  local v = {}
  for i = 1, 10 do
    local p = b + 3 + (i - 1) * 2
    local lo, hi = rw(haw(p)), rw(haw(p + 1))
    if lo == nil or hi == nil then return nil end
    local x = hi * 10000 + lo
    if x > 0 then v[i] = x / 10 else v[i] = -1 end
  end
  return v
end

local function haw_write(y, m, d, vals)
  local b = slot(y, m, d)
  w(haw(b), 0)                         -- first mark the slot as "empty"
  for i = 1, 10 do
    local p = b + 3 + (i - 1) * 2
    local x = 0
    if vals[i] and vals[i] > 0 then x = math.floor(vals[i] * 10 + 0.5) end
    w(haw(p), x % 10000)
    w(haw(p + 1), x // 10000)
  end
  w(haw(b + 1), y - 2000)
  w(haw(b + 2), m * 100 + d)
  w(haw(b), 777)                       -- finally mark the slot as "full"
end

for _, r in ipairs(ES_OLD) do MEM[key(r[1], r[2], r[3])] = r[4] end

-- ---------- long history: HMI file "user:energy_days.csv" ----------
-- One line per day (~80 bytes). WECON rules: write with flash.file_write,
-- read with io.open. HAW (40 days) keeps running as a backup.
local FILE = "user:energy_days.csv"
FILE_STATE = 0                         -- 1 = file works, 2 = not available

local function parse_text(txt)
  local n_ok = 0
  for line in string.gmatch(txt, "[^\r\n]+") do
    local n = {}
    for x in string.gmatch(line, "[^,]+") do n[#n + 1] = tonumber(x) end
    if #n >= 13 and n[1] and n[2] and n[3] then
      local k = key(n[1], n[2], n[3])
      if not MEM[k] then
        local v = {}
        for i = 1, 10 do v[i] = n[3 + i] or -1 end
        MEM[k] = v
      end
      n_ok = n_ok + 1
    end
  end
  return n_ok
end

local function file_load()
  local f = io.open(FILE, "r")
  if not f then return false end
  local ok, txt = pcall(f.read, f, "a")
  if not ok or txt == nil then ok, txt = pcall(f.read, f, "*a") end
  f:close()
  if ok and type(txt) == "string" then parse_text(txt); return true end
  return false
end

local function file_add(y, m, d, vals)
  local t = { tostring(math.floor(y)), tostring(math.floor(m)), tostring(math.floor(d)) }
  for i = 1, 10 do t[#t + 1] = string.format("%.1f", (vals[i] or -1) + 0.0) end
  local line = table.concat(t, ",") .. "\n"
  if type(flash) == "table" and flash.file_write then
    local ok, r = pcall(flash.file_write, FILE, "a", line)
    if ok and r then FILE_STATE = 1; return true end
  end
  local f = io.open(FILE, "a")         -- second way
  if f then f:write(line); f:close(); FILE_STATE = 1; return true end
  FILE_STATE = 2
  return false
end

do
  local ok, r = pcall(file_load)
  if ok and r then
    FILE_STATE = 1
  else
    -- no file yet: write a first line to check that the file can be created
    FILE_STATE = 2
    if type(flash) == "table" and flash.file_write then
      local ok2, r2 = pcall(flash.file_write, FILE, "a", "#energy\n")
      if ok2 and r2 then FILE_STATE = 1 end
    end
  end
end

local MISS = {}

local function day_vals(y, m, d)
  local k = key(y, m, d)
  if MEM[k] then return MEM[k] end
  if MISS[k] then return nil end
  local ok, v = pcall(haw_read, y, m, d)
  if ok and v then MEM[k] = v; return v end
  MISS[k] = true
  return nil
end

local function save_day(y, m, d, vals)
  local k = key(y, m, d)
  if MEM[k] then return end
  local c = {}
  for i = 1, 10 do c[i] = vals[i] or -1 end
  MEM[k] = c
  MISS[k] = nil
  pcall(haw_write, y, m, d, c)
  pcall(file_add, y, m, d, c)
end

-- =====================================================
-- SHIFT READINGS (08:00 and 22:00)  ->  Screen 10
--   DAY   of date D = reading at 08:00 of D  ->  reading at 22:00 of D
--   NIGHT of date D = reading at 22:00 of D  ->  reading at 08:00 of D+1
-- A reading is saved at 08:00 (type 1) and at 22:00 (type 2).
-- If the HMI was off at exactly that minute, the first reading in the
-- next 60 minutes is saved, with its real time (shown on the screen).
-- Stored in: file "user:energy_shifts.csv" (long history)
--            HAW4000-HAW4999 (last 20 days, backup)
-- HAW slot = 25 words: [0]=777 [1]=year-2000 [2]=month*100+day
--   [3]=type (1 = 08:00, 2 = 22:00)  [4]=time hh*100+mm
--   then 2 words per meter: x = reading*10 ; x % 10000 , x // 10000
-- =====================================================
-- ===== SHIFT TIMES (hhmm) - must be the same as in Script_BG.lua =====
-- Normal: DAY_HM = 800 (08:00), NIGHT_HM = 2200 (22:00)
local DAY_HM   = 800
local NIGHT_HM = 2200
local SHIFT_HM = { [1] = DAY_HM, [2] = NIGHT_HM }

-- os.time of date t at the shift time hhmm
local function at_hm(t, hm)
  return os.time({ year = t.year, month = t.month, day = t.day,
                   hour = hm // 100, min = hm % 100, sec = 0 })
end

-- every address written out in full (see note above)
local HAWS = {
  "@W_HAW4000", "@W_HAW4001", "@W_HAW4002", "@W_HAW4003", "@W_HAW4004", "@W_HAW4005", "@W_HAW4006", "@W_HAW4007",
  "@W_HAW4008", "@W_HAW4009", "@W_HAW4010", "@W_HAW4011", "@W_HAW4012", "@W_HAW4013", "@W_HAW4014", "@W_HAW4015",
  "@W_HAW4016", "@W_HAW4017", "@W_HAW4018", "@W_HAW4019", "@W_HAW4020", "@W_HAW4021", "@W_HAW4022", "@W_HAW4023",
  "@W_HAW4024", "@W_HAW4025", "@W_HAW4026", "@W_HAW4027", "@W_HAW4028", "@W_HAW4029", "@W_HAW4030", "@W_HAW4031",
  "@W_HAW4032", "@W_HAW4033", "@W_HAW4034", "@W_HAW4035", "@W_HAW4036", "@W_HAW4037", "@W_HAW4038", "@W_HAW4039",
  "@W_HAW4040", "@W_HAW4041", "@W_HAW4042", "@W_HAW4043", "@W_HAW4044", "@W_HAW4045", "@W_HAW4046", "@W_HAW4047",
  "@W_HAW4048", "@W_HAW4049", "@W_HAW4050", "@W_HAW4051", "@W_HAW4052", "@W_HAW4053", "@W_HAW4054", "@W_HAW4055",
  "@W_HAW4056", "@W_HAW4057", "@W_HAW4058", "@W_HAW4059", "@W_HAW4060", "@W_HAW4061", "@W_HAW4062", "@W_HAW4063",
  "@W_HAW4064", "@W_HAW4065", "@W_HAW4066", "@W_HAW4067", "@W_HAW4068", "@W_HAW4069", "@W_HAW4070", "@W_HAW4071",
  "@W_HAW4072", "@W_HAW4073", "@W_HAW4074", "@W_HAW4075", "@W_HAW4076", "@W_HAW4077", "@W_HAW4078", "@W_HAW4079",
  "@W_HAW4080", "@W_HAW4081", "@W_HAW4082", "@W_HAW4083", "@W_HAW4084", "@W_HAW4085", "@W_HAW4086", "@W_HAW4087",
  "@W_HAW4088", "@W_HAW4089", "@W_HAW4090", "@W_HAW4091", "@W_HAW4092", "@W_HAW4093", "@W_HAW4094", "@W_HAW4095",
  "@W_HAW4096", "@W_HAW4097", "@W_HAW4098", "@W_HAW4099", "@W_HAW4100", "@W_HAW4101", "@W_HAW4102", "@W_HAW4103",
  "@W_HAW4104", "@W_HAW4105", "@W_HAW4106", "@W_HAW4107", "@W_HAW4108", "@W_HAW4109", "@W_HAW4110", "@W_HAW4111",
  "@W_HAW4112", "@W_HAW4113", "@W_HAW4114", "@W_HAW4115", "@W_HAW4116", "@W_HAW4117", "@W_HAW4118", "@W_HAW4119",
  "@W_HAW4120", "@W_HAW4121", "@W_HAW4122", "@W_HAW4123", "@W_HAW4124", "@W_HAW4125", "@W_HAW4126", "@W_HAW4127",
  "@W_HAW4128", "@W_HAW4129", "@W_HAW4130", "@W_HAW4131", "@W_HAW4132", "@W_HAW4133", "@W_HAW4134", "@W_HAW4135",
  "@W_HAW4136", "@W_HAW4137", "@W_HAW4138", "@W_HAW4139", "@W_HAW4140", "@W_HAW4141", "@W_HAW4142", "@W_HAW4143",
  "@W_HAW4144", "@W_HAW4145", "@W_HAW4146", "@W_HAW4147", "@W_HAW4148", "@W_HAW4149", "@W_HAW4150", "@W_HAW4151",
  "@W_HAW4152", "@W_HAW4153", "@W_HAW4154", "@W_HAW4155", "@W_HAW4156", "@W_HAW4157", "@W_HAW4158", "@W_HAW4159",
  "@W_HAW4160", "@W_HAW4161", "@W_HAW4162", "@W_HAW4163", "@W_HAW4164", "@W_HAW4165", "@W_HAW4166", "@W_HAW4167",
  "@W_HAW4168", "@W_HAW4169", "@W_HAW4170", "@W_HAW4171", "@W_HAW4172", "@W_HAW4173", "@W_HAW4174", "@W_HAW4175",
  "@W_HAW4176", "@W_HAW4177", "@W_HAW4178", "@W_HAW4179", "@W_HAW4180", "@W_HAW4181", "@W_HAW4182", "@W_HAW4183",
  "@W_HAW4184", "@W_HAW4185", "@W_HAW4186", "@W_HAW4187", "@W_HAW4188", "@W_HAW4189", "@W_HAW4190", "@W_HAW4191",
  "@W_HAW4192", "@W_HAW4193", "@W_HAW4194", "@W_HAW4195", "@W_HAW4196", "@W_HAW4197", "@W_HAW4198", "@W_HAW4199",
  "@W_HAW4200", "@W_HAW4201", "@W_HAW4202", "@W_HAW4203", "@W_HAW4204", "@W_HAW4205", "@W_HAW4206", "@W_HAW4207",
  "@W_HAW4208", "@W_HAW4209", "@W_HAW4210", "@W_HAW4211", "@W_HAW4212", "@W_HAW4213", "@W_HAW4214", "@W_HAW4215",
  "@W_HAW4216", "@W_HAW4217", "@W_HAW4218", "@W_HAW4219", "@W_HAW4220", "@W_HAW4221", "@W_HAW4222", "@W_HAW4223",
  "@W_HAW4224", "@W_HAW4225", "@W_HAW4226", "@W_HAW4227", "@W_HAW4228", "@W_HAW4229", "@W_HAW4230", "@W_HAW4231",
  "@W_HAW4232", "@W_HAW4233", "@W_HAW4234", "@W_HAW4235", "@W_HAW4236", "@W_HAW4237", "@W_HAW4238", "@W_HAW4239",
  "@W_HAW4240", "@W_HAW4241", "@W_HAW4242", "@W_HAW4243", "@W_HAW4244", "@W_HAW4245", "@W_HAW4246", "@W_HAW4247",
  "@W_HAW4248", "@W_HAW4249", "@W_HAW4250", "@W_HAW4251", "@W_HAW4252", "@W_HAW4253", "@W_HAW4254", "@W_HAW4255",
  "@W_HAW4256", "@W_HAW4257", "@W_HAW4258", "@W_HAW4259", "@W_HAW4260", "@W_HAW4261", "@W_HAW4262", "@W_HAW4263",
  "@W_HAW4264", "@W_HAW4265", "@W_HAW4266", "@W_HAW4267", "@W_HAW4268", "@W_HAW4269", "@W_HAW4270", "@W_HAW4271",
  "@W_HAW4272", "@W_HAW4273", "@W_HAW4274", "@W_HAW4275", "@W_HAW4276", "@W_HAW4277", "@W_HAW4278", "@W_HAW4279",
  "@W_HAW4280", "@W_HAW4281", "@W_HAW4282", "@W_HAW4283", "@W_HAW4284", "@W_HAW4285", "@W_HAW4286", "@W_HAW4287",
  "@W_HAW4288", "@W_HAW4289", "@W_HAW4290", "@W_HAW4291", "@W_HAW4292", "@W_HAW4293", "@W_HAW4294", "@W_HAW4295",
  "@W_HAW4296", "@W_HAW4297", "@W_HAW4298", "@W_HAW4299", "@W_HAW4300", "@W_HAW4301", "@W_HAW4302", "@W_HAW4303",
  "@W_HAW4304", "@W_HAW4305", "@W_HAW4306", "@W_HAW4307", "@W_HAW4308", "@W_HAW4309", "@W_HAW4310", "@W_HAW4311",
  "@W_HAW4312", "@W_HAW4313", "@W_HAW4314", "@W_HAW4315", "@W_HAW4316", "@W_HAW4317", "@W_HAW4318", "@W_HAW4319",
  "@W_HAW4320", "@W_HAW4321", "@W_HAW4322", "@W_HAW4323", "@W_HAW4324", "@W_HAW4325", "@W_HAW4326", "@W_HAW4327",
  "@W_HAW4328", "@W_HAW4329", "@W_HAW4330", "@W_HAW4331", "@W_HAW4332", "@W_HAW4333", "@W_HAW4334", "@W_HAW4335",
  "@W_HAW4336", "@W_HAW4337", "@W_HAW4338", "@W_HAW4339", "@W_HAW4340", "@W_HAW4341", "@W_HAW4342", "@W_HAW4343",
  "@W_HAW4344", "@W_HAW4345", "@W_HAW4346", "@W_HAW4347", "@W_HAW4348", "@W_HAW4349", "@W_HAW4350", "@W_HAW4351",
  "@W_HAW4352", "@W_HAW4353", "@W_HAW4354", "@W_HAW4355", "@W_HAW4356", "@W_HAW4357", "@W_HAW4358", "@W_HAW4359",
  "@W_HAW4360", "@W_HAW4361", "@W_HAW4362", "@W_HAW4363", "@W_HAW4364", "@W_HAW4365", "@W_HAW4366", "@W_HAW4367",
  "@W_HAW4368", "@W_HAW4369", "@W_HAW4370", "@W_HAW4371", "@W_HAW4372", "@W_HAW4373", "@W_HAW4374", "@W_HAW4375",
  "@W_HAW4376", "@W_HAW4377", "@W_HAW4378", "@W_HAW4379", "@W_HAW4380", "@W_HAW4381", "@W_HAW4382", "@W_HAW4383",
  "@W_HAW4384", "@W_HAW4385", "@W_HAW4386", "@W_HAW4387", "@W_HAW4388", "@W_HAW4389", "@W_HAW4390", "@W_HAW4391",
  "@W_HAW4392", "@W_HAW4393", "@W_HAW4394", "@W_HAW4395", "@W_HAW4396", "@W_HAW4397", "@W_HAW4398", "@W_HAW4399",
  "@W_HAW4400", "@W_HAW4401", "@W_HAW4402", "@W_HAW4403", "@W_HAW4404", "@W_HAW4405", "@W_HAW4406", "@W_HAW4407",
  "@W_HAW4408", "@W_HAW4409", "@W_HAW4410", "@W_HAW4411", "@W_HAW4412", "@W_HAW4413", "@W_HAW4414", "@W_HAW4415",
  "@W_HAW4416", "@W_HAW4417", "@W_HAW4418", "@W_HAW4419", "@W_HAW4420", "@W_HAW4421", "@W_HAW4422", "@W_HAW4423",
  "@W_HAW4424", "@W_HAW4425", "@W_HAW4426", "@W_HAW4427", "@W_HAW4428", "@W_HAW4429", "@W_HAW4430", "@W_HAW4431",
  "@W_HAW4432", "@W_HAW4433", "@W_HAW4434", "@W_HAW4435", "@W_HAW4436", "@W_HAW4437", "@W_HAW4438", "@W_HAW4439",
  "@W_HAW4440", "@W_HAW4441", "@W_HAW4442", "@W_HAW4443", "@W_HAW4444", "@W_HAW4445", "@W_HAW4446", "@W_HAW4447",
  "@W_HAW4448", "@W_HAW4449", "@W_HAW4450", "@W_HAW4451", "@W_HAW4452", "@W_HAW4453", "@W_HAW4454", "@W_HAW4455",
  "@W_HAW4456", "@W_HAW4457", "@W_HAW4458", "@W_HAW4459", "@W_HAW4460", "@W_HAW4461", "@W_HAW4462", "@W_HAW4463",
  "@W_HAW4464", "@W_HAW4465", "@W_HAW4466", "@W_HAW4467", "@W_HAW4468", "@W_HAW4469", "@W_HAW4470", "@W_HAW4471",
  "@W_HAW4472", "@W_HAW4473", "@W_HAW4474", "@W_HAW4475", "@W_HAW4476", "@W_HAW4477", "@W_HAW4478", "@W_HAW4479",
  "@W_HAW4480", "@W_HAW4481", "@W_HAW4482", "@W_HAW4483", "@W_HAW4484", "@W_HAW4485", "@W_HAW4486", "@W_HAW4487",
  "@W_HAW4488", "@W_HAW4489", "@W_HAW4490", "@W_HAW4491", "@W_HAW4492", "@W_HAW4493", "@W_HAW4494", "@W_HAW4495",
  "@W_HAW4496", "@W_HAW4497", "@W_HAW4498", "@W_HAW4499", "@W_HAW4500", "@W_HAW4501", "@W_HAW4502", "@W_HAW4503",
  "@W_HAW4504", "@W_HAW4505", "@W_HAW4506", "@W_HAW4507", "@W_HAW4508", "@W_HAW4509", "@W_HAW4510", "@W_HAW4511",
  "@W_HAW4512", "@W_HAW4513", "@W_HAW4514", "@W_HAW4515", "@W_HAW4516", "@W_HAW4517", "@W_HAW4518", "@W_HAW4519",
  "@W_HAW4520", "@W_HAW4521", "@W_HAW4522", "@W_HAW4523", "@W_HAW4524", "@W_HAW4525", "@W_HAW4526", "@W_HAW4527",
  "@W_HAW4528", "@W_HAW4529", "@W_HAW4530", "@W_HAW4531", "@W_HAW4532", "@W_HAW4533", "@W_HAW4534", "@W_HAW4535",
  "@W_HAW4536", "@W_HAW4537", "@W_HAW4538", "@W_HAW4539", "@W_HAW4540", "@W_HAW4541", "@W_HAW4542", "@W_HAW4543",
  "@W_HAW4544", "@W_HAW4545", "@W_HAW4546", "@W_HAW4547", "@W_HAW4548", "@W_HAW4549", "@W_HAW4550", "@W_HAW4551",
  "@W_HAW4552", "@W_HAW4553", "@W_HAW4554", "@W_HAW4555", "@W_HAW4556", "@W_HAW4557", "@W_HAW4558", "@W_HAW4559",
  "@W_HAW4560", "@W_HAW4561", "@W_HAW4562", "@W_HAW4563", "@W_HAW4564", "@W_HAW4565", "@W_HAW4566", "@W_HAW4567",
  "@W_HAW4568", "@W_HAW4569", "@W_HAW4570", "@W_HAW4571", "@W_HAW4572", "@W_HAW4573", "@W_HAW4574", "@W_HAW4575",
  "@W_HAW4576", "@W_HAW4577", "@W_HAW4578", "@W_HAW4579", "@W_HAW4580", "@W_HAW4581", "@W_HAW4582", "@W_HAW4583",
  "@W_HAW4584", "@W_HAW4585", "@W_HAW4586", "@W_HAW4587", "@W_HAW4588", "@W_HAW4589", "@W_HAW4590", "@W_HAW4591",
  "@W_HAW4592", "@W_HAW4593", "@W_HAW4594", "@W_HAW4595", "@W_HAW4596", "@W_HAW4597", "@W_HAW4598", "@W_HAW4599",
  "@W_HAW4600", "@W_HAW4601", "@W_HAW4602", "@W_HAW4603", "@W_HAW4604", "@W_HAW4605", "@W_HAW4606", "@W_HAW4607",
  "@W_HAW4608", "@W_HAW4609", "@W_HAW4610", "@W_HAW4611", "@W_HAW4612", "@W_HAW4613", "@W_HAW4614", "@W_HAW4615",
  "@W_HAW4616", "@W_HAW4617", "@W_HAW4618", "@W_HAW4619", "@W_HAW4620", "@W_HAW4621", "@W_HAW4622", "@W_HAW4623",
  "@W_HAW4624", "@W_HAW4625", "@W_HAW4626", "@W_HAW4627", "@W_HAW4628", "@W_HAW4629", "@W_HAW4630", "@W_HAW4631",
  "@W_HAW4632", "@W_HAW4633", "@W_HAW4634", "@W_HAW4635", "@W_HAW4636", "@W_HAW4637", "@W_HAW4638", "@W_HAW4639",
  "@W_HAW4640", "@W_HAW4641", "@W_HAW4642", "@W_HAW4643", "@W_HAW4644", "@W_HAW4645", "@W_HAW4646", "@W_HAW4647",
  "@W_HAW4648", "@W_HAW4649", "@W_HAW4650", "@W_HAW4651", "@W_HAW4652", "@W_HAW4653", "@W_HAW4654", "@W_HAW4655",
  "@W_HAW4656", "@W_HAW4657", "@W_HAW4658", "@W_HAW4659", "@W_HAW4660", "@W_HAW4661", "@W_HAW4662", "@W_HAW4663",
  "@W_HAW4664", "@W_HAW4665", "@W_HAW4666", "@W_HAW4667", "@W_HAW4668", "@W_HAW4669", "@W_HAW4670", "@W_HAW4671",
  "@W_HAW4672", "@W_HAW4673", "@W_HAW4674", "@W_HAW4675", "@W_HAW4676", "@W_HAW4677", "@W_HAW4678", "@W_HAW4679",
  "@W_HAW4680", "@W_HAW4681", "@W_HAW4682", "@W_HAW4683", "@W_HAW4684", "@W_HAW4685", "@W_HAW4686", "@W_HAW4687",
  "@W_HAW4688", "@W_HAW4689", "@W_HAW4690", "@W_HAW4691", "@W_HAW4692", "@W_HAW4693", "@W_HAW4694", "@W_HAW4695",
  "@W_HAW4696", "@W_HAW4697", "@W_HAW4698", "@W_HAW4699", "@W_HAW4700", "@W_HAW4701", "@W_HAW4702", "@W_HAW4703",
  "@W_HAW4704", "@W_HAW4705", "@W_HAW4706", "@W_HAW4707", "@W_HAW4708", "@W_HAW4709", "@W_HAW4710", "@W_HAW4711",
  "@W_HAW4712", "@W_HAW4713", "@W_HAW4714", "@W_HAW4715", "@W_HAW4716", "@W_HAW4717", "@W_HAW4718", "@W_HAW4719",
  "@W_HAW4720", "@W_HAW4721", "@W_HAW4722", "@W_HAW4723", "@W_HAW4724", "@W_HAW4725", "@W_HAW4726", "@W_HAW4727",
  "@W_HAW4728", "@W_HAW4729", "@W_HAW4730", "@W_HAW4731", "@W_HAW4732", "@W_HAW4733", "@W_HAW4734", "@W_HAW4735",
  "@W_HAW4736", "@W_HAW4737", "@W_HAW4738", "@W_HAW4739", "@W_HAW4740", "@W_HAW4741", "@W_HAW4742", "@W_HAW4743",
  "@W_HAW4744", "@W_HAW4745", "@W_HAW4746", "@W_HAW4747", "@W_HAW4748", "@W_HAW4749", "@W_HAW4750", "@W_HAW4751",
  "@W_HAW4752", "@W_HAW4753", "@W_HAW4754", "@W_HAW4755", "@W_HAW4756", "@W_HAW4757", "@W_HAW4758", "@W_HAW4759",
  "@W_HAW4760", "@W_HAW4761", "@W_HAW4762", "@W_HAW4763", "@W_HAW4764", "@W_HAW4765", "@W_HAW4766", "@W_HAW4767",
  "@W_HAW4768", "@W_HAW4769", "@W_HAW4770", "@W_HAW4771", "@W_HAW4772", "@W_HAW4773", "@W_HAW4774", "@W_HAW4775",
  "@W_HAW4776", "@W_HAW4777", "@W_HAW4778", "@W_HAW4779", "@W_HAW4780", "@W_HAW4781", "@W_HAW4782", "@W_HAW4783",
  "@W_HAW4784", "@W_HAW4785", "@W_HAW4786", "@W_HAW4787", "@W_HAW4788", "@W_HAW4789", "@W_HAW4790", "@W_HAW4791",
  "@W_HAW4792", "@W_HAW4793", "@W_HAW4794", "@W_HAW4795", "@W_HAW4796", "@W_HAW4797", "@W_HAW4798", "@W_HAW4799",
  "@W_HAW4800", "@W_HAW4801", "@W_HAW4802", "@W_HAW4803", "@W_HAW4804", "@W_HAW4805", "@W_HAW4806", "@W_HAW4807",
  "@W_HAW4808", "@W_HAW4809", "@W_HAW4810", "@W_HAW4811", "@W_HAW4812", "@W_HAW4813", "@W_HAW4814", "@W_HAW4815",
  "@W_HAW4816", "@W_HAW4817", "@W_HAW4818", "@W_HAW4819", "@W_HAW4820", "@W_HAW4821", "@W_HAW4822", "@W_HAW4823",
  "@W_HAW4824", "@W_HAW4825", "@W_HAW4826", "@W_HAW4827", "@W_HAW4828", "@W_HAW4829", "@W_HAW4830", "@W_HAW4831",
  "@W_HAW4832", "@W_HAW4833", "@W_HAW4834", "@W_HAW4835", "@W_HAW4836", "@W_HAW4837", "@W_HAW4838", "@W_HAW4839",
  "@W_HAW4840", "@W_HAW4841", "@W_HAW4842", "@W_HAW4843", "@W_HAW4844", "@W_HAW4845", "@W_HAW4846", "@W_HAW4847",
  "@W_HAW4848", "@W_HAW4849", "@W_HAW4850", "@W_HAW4851", "@W_HAW4852", "@W_HAW4853", "@W_HAW4854", "@W_HAW4855",
  "@W_HAW4856", "@W_HAW4857", "@W_HAW4858", "@W_HAW4859", "@W_HAW4860", "@W_HAW4861", "@W_HAW4862", "@W_HAW4863",
  "@W_HAW4864", "@W_HAW4865", "@W_HAW4866", "@W_HAW4867", "@W_HAW4868", "@W_HAW4869", "@W_HAW4870", "@W_HAW4871",
  "@W_HAW4872", "@W_HAW4873", "@W_HAW4874", "@W_HAW4875", "@W_HAW4876", "@W_HAW4877", "@W_HAW4878", "@W_HAW4879",
  "@W_HAW4880", "@W_HAW4881", "@W_HAW4882", "@W_HAW4883", "@W_HAW4884", "@W_HAW4885", "@W_HAW4886", "@W_HAW4887",
  "@W_HAW4888", "@W_HAW4889", "@W_HAW4890", "@W_HAW4891", "@W_HAW4892", "@W_HAW4893", "@W_HAW4894", "@W_HAW4895",
  "@W_HAW4896", "@W_HAW4897", "@W_HAW4898", "@W_HAW4899", "@W_HAW4900", "@W_HAW4901", "@W_HAW4902", "@W_HAW4903",
  "@W_HAW4904", "@W_HAW4905", "@W_HAW4906", "@W_HAW4907", "@W_HAW4908", "@W_HAW4909", "@W_HAW4910", "@W_HAW4911",
  "@W_HAW4912", "@W_HAW4913", "@W_HAW4914", "@W_HAW4915", "@W_HAW4916", "@W_HAW4917", "@W_HAW4918", "@W_HAW4919",
  "@W_HAW4920", "@W_HAW4921", "@W_HAW4922", "@W_HAW4923", "@W_HAW4924", "@W_HAW4925", "@W_HAW4926", "@W_HAW4927",
  "@W_HAW4928", "@W_HAW4929", "@W_HAW4930", "@W_HAW4931", "@W_HAW4932", "@W_HAW4933", "@W_HAW4934", "@W_HAW4935",
  "@W_HAW4936", "@W_HAW4937", "@W_HAW4938", "@W_HAW4939", "@W_HAW4940", "@W_HAW4941", "@W_HAW4942", "@W_HAW4943",
  "@W_HAW4944", "@W_HAW4945", "@W_HAW4946", "@W_HAW4947", "@W_HAW4948", "@W_HAW4949", "@W_HAW4950", "@W_HAW4951",
  "@W_HAW4952", "@W_HAW4953", "@W_HAW4954", "@W_HAW4955", "@W_HAW4956", "@W_HAW4957", "@W_HAW4958", "@W_HAW4959",
  "@W_HAW4960", "@W_HAW4961", "@W_HAW4962", "@W_HAW4963", "@W_HAW4964", "@W_HAW4965", "@W_HAW4966", "@W_HAW4967",
  "@W_HAW4968", "@W_HAW4969", "@W_HAW4970", "@W_HAW4971", "@W_HAW4972", "@W_HAW4973", "@W_HAW4974", "@W_HAW4975",
  "@W_HAW4976", "@W_HAW4977", "@W_HAW4978", "@W_HAW4979", "@W_HAW4980", "@W_HAW4981", "@W_HAW4982", "@W_HAW4983",
  "@W_HAW4984", "@W_HAW4985", "@W_HAW4986", "@W_HAW4987", "@W_HAW4988", "@W_HAW4989", "@W_HAW4990", "@W_HAW4991",
  "@W_HAW4992", "@W_HAW4993", "@W_HAW4994", "@W_HAW4995", "@W_HAW4996", "@W_HAW4997", "@W_HAW4998", "@W_HAW4999",
}

local SH, SHMISS = {}, {}
local SH_FILE = "user:energy_shifts.csv"
SH_FILE_STATE = 0                      -- 1 = file works, 2 = not available

local function skey(y, m, d, ty) return key(y, m, d) * 10 + ty end

local function sslot(y, m, d, ty)
  return math.floor(((daynum(y, m, d) % 20) * 2 + (ty - 1)) * 25)
end

local function hs(n) return HAWS[math.floor(n) + 1] end

local function sh_haw_read(y, m, d, ty)
  local b = sslot(y, m, d, ty)
  if rw(hs(b)) ~= 777 then return nil end
  if rw(hs(b + 1)) ~= y - 2000 then return nil end
  if rw(hs(b + 2)) ~= m * 100 + d then return nil end
  if rw(hs(b + 3)) ~= ty then return nil end
  local hm = rw(hs(b + 4)) or 0
  local v = {}
  for i = 1, 10 do
    local p = b + 5 + (i - 1) * 2
    local lo, hi = rw(hs(p)), rw(hs(p + 1))
    if lo == nil or hi == nil then return nil end
    local x = hi * 10000 + lo
    if x > 0 then v[i] = x / 10 else v[i] = -1 end
  end
  return { v = v, hm = hm }
end

local function sh_haw_write(y, m, d, ty, hm, vals)
  local b = sslot(y, m, d, ty)
  w(hs(b), 0)                          -- first mark the slot as "empty"
  for i = 1, 10 do
    local p = b + 5 + (i - 1) * 2
    local x = 0
    if vals[i] and vals[i] > 0 then x = math.floor(vals[i] * 10 + 0.5) end
    w(hs(p), x % 10000)
    w(hs(p + 1), x // 10000)
  end
  w(hs(b + 1), y - 2000)
  w(hs(b + 2), m * 100 + d)
  w(hs(b + 3), ty)
  w(hs(b + 4), hm)
  w(hs(b), 777)                        -- finally mark the slot as "full"
end

-- file line: year,month,day,type,hhmm,v1..v10
local function sh_file_add(y, m, d, ty, hm, vals)
  local t = { tostring(math.floor(y)), tostring(math.floor(m)), tostring(math.floor(d)),
              tostring(math.floor(ty)), tostring(math.floor(hm)) }
  for i = 1, 10 do t[#t + 1] = string.format("%.1f", (vals[i] or -1) + 0.0) end
  local line = table.concat(t, ",") .. "\n"
  if type(flash) == "table" and flash.file_write then
    local ok, r = pcall(flash.file_write, SH_FILE, "a", line)
    if ok and r then SH_FILE_STATE = 1; return true end
  end
  local f = io.open(SH_FILE, "a")      -- second way
  if f then f:write(line); f:close(); SH_FILE_STATE = 1; return true end
  SH_FILE_STATE = 2
  return false
end

local function sh_file_load()
  local f = io.open(SH_FILE, "r")
  if not f then return false end
  local ok, txt = pcall(f.read, f, "a")
  if not ok or txt == nil then ok, txt = pcall(f.read, f, "*a") end
  f:close()
  if not (ok and type(txt) == "string") then return false end
  for line in string.gmatch(txt, "[^\r\n]+") do
    local n = {}
    for x in string.gmatch(line, "[^,]+") do n[#n + 1] = tonumber(x) end
    if #n >= 15 and n[1] and n[2] and n[3] and (n[4] == 1 or n[4] == 2) then
      local k = skey(n[1], n[2], n[3], n[4])
      local v = {}                     -- a later line replaces an earlier one
      for i = 1, 10 do v[i] = n[5 + i] or -1 end
      SH[k] = { v = v, hm = n[5] or 0 }
    end
  end
  return true
end

do
  local ok, r = pcall(sh_file_load)
  if ok and r then
    SH_FILE_STATE = 1
  else
    SH_FILE_STATE = 2
    if type(flash) == "table" and flash.file_write then
      local ok2, r2 = pcall(flash.file_write, SH_FILE, "a", "#shifts\n")
      if ok2 and r2 then SH_FILE_STATE = 1 end
    end
  end
end

local function sh_get(y, m, d, ty)
  local k = skey(y, m, d, ty)
  if SH[k] then return SH[k] end
  if SHMISS[k] then return nil end
  local ok, r = pcall(sh_haw_read, y, m, d, ty)
  if ok and r then SH[k] = r; return r end
  SHMISS[k] = true
  return nil
end

local function sh_save(y, m, d, ty, hm, vals)
  local k = skey(y, m, d, ty)
  local c = {}
  for i = 1, 10 do c[i] = vals[i] or -1 end
  SH[k] = { v = c, hm = hm }
  SHMISS[k] = nil
  pcall(sh_haw_write, y, m, d, ty, hm, c)
  pcall(sh_file_add, y, m, d, ty, hm, c)
end

-- =====================================================
-- DAILY MAIL (PIStudio E-Mail, Bit trigger HDX249.0, rising edge)
-- At MAIL_HM the script writes yesterday's report into HDW940..HDW966,
-- then 5 s later sets HDX249.0 -> the HMI sends the mail.
--   HDW940/941/942 = report date d/m/y (yesterday)
--   HDW943..952 = DAY   kWh of meter 1..10 (08:00 -> 22:00 of that date)
--   HDW953      = DAY   TOTAL (without SOLAR)
--   HDW954..963 = NIGHT kWh of meter 1..10 (22:00 -> 08:00 next day)
--   HDW964      = NIGHT TOTAL (without SOLAR)
--   HDW965/966  = 1 if the DAY / NIGHT readings were found, else 0
--   HDW967/968/969 = today d/m/y (the NIGHT shift ends at 08:00 today)
--   HAW5000     = month*100+day of the last mail, HAW5001 = its MAIL_HM
--                 (sent once a day; once more if MAIL_HM is changed)
--   HDX250.0    = "Send mail" button: report made and sent at once
-- =====================================================
local MD = { "@W_HDW943", "@W_HDW944", "@W_HDW945", "@W_HDW946", "@W_HDW947",
             "@W_HDW948", "@W_HDW949", "@W_HDW950", "@W_HDW951", "@W_HDW952" }
local MN = { "@W_HDW954", "@W_HDW955", "@W_HDW956", "@W_HDW957", "@W_HDW958",
             "@W_HDW959", "@W_HDW960", "@W_HDW961", "@W_HDW962", "@W_HDW963" }
local mail_fire_t = 0
local mail_done = 0         -- day+time of the last timed mail (also kept in HAW5000/5001)
local mail_boot_t = 0       -- time the script started (wait for network after power-on/download)


local function mail_cons(s, e, A, tot_addr, ok_addr)
  local tot = 0
  for i = 1, 10 do
    local c = 0
    if s and e and s.v[i] and e.v[i] and s.v[i] > 0 and e.v[i] > 0 then
      c = math.floor(e.v[i] + 0.5) - math.floor(s.v[i] + 0.5)
      if c < 0 then c = 0 end
    end
    w(A[i], c)
    if not TOTAL_SKIP[i] then tot = tot + c end
  end
  w(tot_addr, tot)
  w(ok_addr, (s and e) and 1 or 0)
end

local function mail_prepare(t)
  local dn = daynum(t.year, t.month, t.day)
  local y = os.date("*t", (dn - 1) * 86400 + 43200)        -- yesterday
  local d_s = sh_get(y.year, y.month, y.day, 1)            -- yesterday 08:00
  local d_e = sh_get(y.year, y.month, y.day, 2)            -- yesterday 22:00
  local n_e = sh_get(t.year, t.month, t.day, 1)            -- today 08:00
  w("@W_HDW940", y.day); w("@W_HDW941", y.month); w("@W_HDW942", y.year)
  w("@W_HDW967", t.day); w("@W_HDW968", t.month); w("@W_HDW969", t.year)   -- today (night ends 08:00)
  mail_cons(d_s, d_e, MD, "@W_HDW953", "@W_HDW965")
  mail_cons(d_e, n_e, MN, "@W_HDW964", "@W_HDW966")
end

local function mail_check(t, now)
  if mail_boot_t == 0 then mail_boot_t = now end
  if now - mail_boot_t < 90 then return end     -- network/mail not ready yet after start
  local md = t.month * 100 + t.day
  local key = md * 10000 + MAIL_HM
  local sent = (mail_done == key) or
               (rw("@W_HAW5000") == md and rw("@W_HAW5001") == MAIL_HM)
  -- send at MAIL_HM; if the HMI was off then, send when it is on again
  -- (up to 3 hours later), but only once a day
  local now_m  = t.hour * 60 + t.min
  local mail_m = (MAIL_HM // 100) * 60 + (MAIL_HM % 100)
  if now_m >= mail_m and now_m < mail_m + 180 and not sent and mail_fire_t == 0 then
    mail_done = key
    w("@W_HAW5000", md)
    w("@W_HAW5001", MAIL_HM)
    pcall(we_bas_setbit, "@B_HDX249.0", 0)
    pcall(mail_prepare, t)
    mail_fire_t = now
  end
  -- "Send mail" button on the screen (HDX250.0): make the report now and send it
  local okb, bb = pcall(we_bas_getbit, "@B_HDX250.0")
  if okb and bb == 1 and mail_fire_t == 0 then
    pcall(we_bas_setbit, "@B_HDX250.0", 0)
    pcall(we_bas_setbit, "@B_HDX249.0", 0)
    pcall(mail_prepare, t)
    mail_fire_t = now
  end
  if mail_fire_t > 0 and now - mail_fire_t >= 5 then
    pcall(we_bas_setbit, "@B_HDX249.0", 1)                -- send the mail
    mail_fire_t = 0
  end
end

-- ---------- on every screen: read meters, save at 23:59 ----------
local LIVE = {}
local last_s, last_read = 0, 0
local snap, snap_code, saved_code = nil, 0, 0
local snap_t = 0                       -- time of the last snap

local function last_known(i)
  if LIVE[i] then return LIVE[i] end
  local bk, bv = -1, nil
  for k, v in pairs(MEM) do
    if k > bk and v[i] and v[i] > 0 then bk, bv = k, v[i] end
  end
  return bv
end

local function worker_body()
  local now = os.time()
  if now - last_s < 5 then return end
  last_s = now
  local t = os.date("*t", now)
  local code = t.year * 10000 + t.month * 100 + t.day

  -- day changed and yesterday's 23:59 save was missed -> save yesterday's last reading
  if snap and snap_code ~= 0 and snap_code ~= code then
    save_day(snap_code // 10000, (snap_code // 100) % 100, snap_code % 100, snap)
    snap, snap_code = nil, 0
  end

  -- read every 5 s just before 23:59, 08:00 and 22:00
  local hm = t.hour * 100 + t.min
  local late = (t.hour == 23 and t.min >= 55)
  for ty = 1, 2 do                     -- also just before each shift time
    local d = at_hm(t, SHIFT_HM[ty]) - now
    if d >= -60 and d <= 300 then late = true end
  end
  if late or snap == nil or now - last_read >= 60 then
    last_read = now
    local got = 0
    for i = 1, 10 do
      local v = read_meter(i, last_known(i))
      if v then LIVE[i] = v; got = got + 1 end
    end
    if got > 0 then
      local s = {}
      for i = 1, 10 do s[i] = LIVE[i] or -1 end
      snap, snap_code, snap_t = s, code, now
    end
  end

  if t.hour == 23 and t.min == 59 and saved_code ~= code and snap and snap_code == code then
    save_day(t.year, t.month, t.day, snap)
    saved_code = code
  end

  -- shift readings: 08:00 (type 1) and 22:00 (type 2)
  -- saved by the first fresh reading in the 60 minutes after that time
  for ty = 1, 2 do
    local target = at_hm(t, SHIFT_HM[ty])
    local mins = (now - target) // 60
    if mins >= 0 and mins < 60 and snap and snap_code == code then
      local old = sh_get(t.year, t.month, t.day, ty)
      local ok_old = false
      if old and old.hm then             -- already saved for this shift time?
        local th = SHIFT_HM[ty]
        local dm = (old.hm // 100 * 60 + old.hm % 100) - (th // 100 * 60 + th % 100)
        ok_old = (dm >= 0 and dm < 60)
      end
      if snap_t >= target and not ok_old then
        local st = os.date("*t", snap_t)
        sh_save(t.year, t.month, t.day, ty, st.hour * 100 + st.min, snap)
      end
    end
  end
end

function es_worker()
  pcall(worker_body)
  local now = os.time()
  pcall(mail_check, os.date("*t", now), now)
end

function we_scr_poll_0() es_worker() end
function we_scr_poll_1() es_worker() end
function we_scr_poll_2() es_worker() end
function we_scr_poll_3() es_worker() end
function we_scr_poll_4() es_worker() end
function we_scr_poll_5() es_worker() end
function we_scr_poll_6() es_worker() end
function we_scr_poll_7() es_worker() end
function we_scr_poll_8() es_worker() end
-- Screen 10 (Shift Report) has its own poll function at the end of this file
function we_scr_poll_11() es_worker() end
function we_scr_poll_12() es_worker() end
function we_scr_poll_13() es_worker() end
function we_scr_poll_14() es_worker() end
function we_scr_poll_15() es_worker() end
function we_scr_poll_1002() es_worker() end

-- =====================================================
-- Screen 9
-- =====================================================
local function fixed_time()
  w("@W_HDW503", 0); w("@W_HDW504", 0); w("@W_HDW505", 0)
  w("@W_HDW517", 23); w("@W_HDW518", 59); w("@W_HDW519", 59)
  pcall(we_bas_setbit, "@B_HDX513.0", 1)
end

local last_floor = -1
local function floor_mask()
  local f = rw("@W_HDW240") or 0
  if f == last_floor then return end
  last_floor = f
  local mask = 0
  if f >= 1 and f <= 10 then mask = 1023 - (1 << (f - 1)) end
  w("@W_HDW520", mask)
end

-- Same calculation as the table:
--   START = FIRST 23:59 reading between FROM and TO (bottom row of the table)
--   END   = LAST 23:59 reading between FROM and TO (top row of the table)
--   Consumption = END - START
local function find_start(dn1, dn2)
  for dn = dn1, dn2 do
    local t = os.date("*t", dn * 86400 + 43200)
    local v = day_vals(t.year, t.month, t.day)
    if v then return v, dn end
  end
  return nil
end

local function find_end(dn2, dn1)
  for dn = dn2, dn1, -1 do
    local t = os.date("*t", dn * 86400 + 43200)
    local v = day_vals(t.year, t.month, t.day)
    if v then return v, dn end
  end
  return nil
end

local function consumption(fresh)
  local floor = rw("@W_HDW240") or 0
  local d1, m1, y1 = rw("@W_HDW720"), rw("@W_HDW721"), rw("@W_HDW722")
  local d2, m2, y2 = rw("@W_HDW723"), rw("@W_HDW724"), rw("@W_HDW725")
  if not (y1 and m1 and d1 and y2 and m2 and d2) then w("@W_HDW711", 0); return end
  if m1 < 1 or m1 > 12 or m2 < 1 or m2 > 12 or d1 < 1 or d1 > 31 or d2 < 1 or d2 > 31 then w("@W_HDW711", 0); return end
  if y1 < 2020 or y2 < 2020 then w("@W_HDW711", 0); return end
  local now = os.date("*t")
  local today_dn = daynum(now.year, now.month, now.day)
  local dn1, dn2 = daynum(y1, m1, d1), daynum(y2, m2, d2)
  if dn1 > dn2 then dn1, dn2 = dn2, dn1 end
  if dn2 > today_dn then dn2 = today_dn end

  if dn2 - dn1 > 400 then dn1 = dn2 - 400 end

  local s, sdn = find_start(dn1, dn2)
  local e, edn = find_end(dn2, dn1)
  if not s or not e or edn <= sdn then w("@W_HDW711", 0); return end

  local mask, tot, ntot = 0, 0, 0
  for i = 1, 10 do
    if floor == 0 or floor == i then
      local sv, ev = s[i], e[i]
      -- (old readings are whole numbers, live readings have decimals,
      --  so a difference down to -2 is shown as 0)
      if sv and ev and sv > 0 and ev > 0 and ev >= sv - 2 then
        local c = math.floor(ev - sv + 0.5)
        if c < 0 then c = 0 end
        wd(F_A[i], c)
        mask = mask | (1 << (i - 1))
        if not TOTAL_SKIP[i] then tot = tot + c; ntot = ntot + 1 end
      end
    end
  end
  if floor == 0 and ntot > 0 then
    wd("@W_HDW760", tot)
    mask = mask | 1024
  end
  -- period used: HDW730/731/732 = start, HDW733/734/735 = end
  if mask ~= 0 then
    local a = os.date("*t", sdn * 86400 + 43200)
    local b = os.date("*t", edn * 86400 + 43200)
    w("@W_HDW730", a.day); w("@W_HDW731", a.month); w("@W_HDW732", a.year)
    w("@W_HDW733", b.day); w("@W_HDW734", b.month); w("@W_HDW735", b.year)
    mask = mask | 2048                   -- bit 11 = show the period line
  end
  w("@W_HDW711", mask)
end

-- Your FROM/TO boxes (HDW720-725) -> the table's addresses (HDW500.. / HDW514..)
-- If the table changes HDW500.. by itself, your boxes stay unchanged
function copy_dates()
  local d1, m1, y1 = rw("@W_HDW720"), rw("@W_HDW721"), rw("@W_HDW722")
  local d2, m2, y2 = rw("@W_HDW723"), rw("@W_HDW724"), rw("@W_HDW725")
  if d1 then w("@W_HDW502", d1) end
  if m1 then w("@W_HDW501", m1) end
  if y1 then w("@W_HDW500", y1) end
  if d2 then w("@W_HDW516", d2) end
  if m2 then w("@W_HDW515", m2) end
  if y2 then w("@W_HDW514", y2) end
end

-- ---------- table refresh (3 steps) ----------
-- 1) auto refresh OFF, copy dates + times into the table's addresses
-- 2) 1 second later auto refresh ON  -> the table searches with these dates
-- 3) 2 seconds later auto refresh OFF -> the table no longer changes the dates
local phase, phase_t = 0, 0
local last_dates = ""

local function dates_now()
  return tostring(rw("@W_HDW720")) .. "/" .. tostring(rw("@W_HDW721")) .. "/" ..
         tostring(rw("@W_HDW722")) .. "-" .. tostring(rw("@W_HDW723")) .. "/" ..
         tostring(rw("@W_HDW724")) .. "/" .. tostring(rw("@W_HDW725"))
end

local function start_refresh()
  pcall(we_bas_setbit, "@B_HDX509.0", 0)
  copy_dates()
  fixed_time()
  phase, phase_t = 1, os.time()
  last_dates = dates_now()
end

local function run_refresh()
  local now = os.time()
  if phase == 1 and now - phase_t >= 1 then
    copy_dates()
    fixed_time()
    pcall(we_bas_setbit, "@B_HDX509.0", 1)
    phase, phase_t = 2, now
  elseif phase == 2 and now - phase_t >= 2 then
    pcall(we_bas_setbit, "@B_HDX509.0", 0)
    phase = 0
  end
end

function we_scr_init_9()
  local t = os.date("*t")
  local f = os.date("*t", os.time() - 3 * 86400)
  w("@W_HDW720", f.day); w("@W_HDW721", f.month); w("@W_HDW722", f.year)
  w("@W_HDW723", t.day); w("@W_HDW724", t.month); w("@W_HDW725", t.year)
  w("@W_HDW240", 0)
  last_floor = -1
  floor_mask()
  start_refresh()
  pcall(consumption, true)
  w("@W_HDW726", FILE_STATE)
end

local last_calc = 0
function we_scr_poll_9()
  es_worker()
  floor_mask()
  run_refresh()
  if we_bas_getbit("@B_HDX244.0") == 1 then
    pcall(we_bas_setbit, "@B_HDX244.0", 0)
    start_refresh()
    pcall(consumption, true)
    last_calc = os.time()
  elseif os.time() - last_calc >= 2 then
    last_calc = os.time()
    w("@W_HDW726", FILE_STATE)
    -- dates changed -> refresh the table automatically (no need to press Search)
    if phase == 0 and dates_now() ~= last_dates then start_refresh() end
    pcall(consumption)
  end
end

function we_scr_close_9()
  pcall(we_bas_setbit, "@B_HDX509.0", 0)
end

-- =====================================================
-- Screen 10 - Shift Energy Report (DAY / NIGHT)
--
-- HDW800 = dropdown: 0 = DAY (08:00 -> 22:00), 1 = NIGHT (22:00 -> 08:00 next day)
-- HDW801/802/803 = date day/month/year (for NIGHT: the date the night starts)
-- HDX804.0 = Show button (optional, the screen also updates every 2 s)
-- HDW806 = status: 0 = wrong date, 1 = OK, 2 = OK (shift still running, END = live)
--                  3 = START reading missing, 4 = END reading missing,
--                  5 = both missing, 6 = this shift has not started yet
-- HDW807 = show bits: bit0 = START column, bit1 = END column, bit2 = kWh used + TOTAL
-- HDW808 = shift file status (1 = file works, 2 = only 20 days in HAW)
-- HDW810-814 = START reading time  d, m, y, hh, mm
-- HDW815-819 = END reading time    d, m, y, hh, mm
-- 32-bit unsigned, value x10 (box with 1 decimal):
--   HDW820,822..838 = START reading of meter 1..10
--   HDW840,842..858 = END reading of meter 1..10
-- 32-bit unsigned, whole kWh (box with 0 decimals, same as Screen 9 cards):
--   HDW860,862..878 = kWh used of meter 1..10   (END - START)
--   HDW880          = TOTAL kWh used (without SOLAR)
--   Cards hide bit: HDX807.2 (OFF when a reading is missing)
-- =====================================================
local S_A = { "@W_HDW820", "@W_HDW822", "@W_HDW824", "@W_HDW826", "@W_HDW828", "@W_HDW830", "@W_HDW832", "@W_HDW834", "@W_HDW836", "@W_HDW838" }
local E_A = { "@W_HDW840", "@W_HDW842", "@W_HDW844", "@W_HDW846", "@W_HDW848", "@W_HDW850", "@W_HDW852", "@W_HDW854", "@W_HDW856", "@W_HDW858" }
local U_A = { "@W_HDW860", "@W_HDW862", "@W_HDW864", "@W_HDW866", "@W_HDW868", "@W_HDW870", "@W_HDW872", "@W_HDW874", "@W_HDW876", "@W_HDW878" }

local function x10(v)
  if v and v > 0 then return math.floor(v * 10 + 0.5) end
  return 0
end

local function sh_time(t, hm, a1, a2, a3, a4, a5)
  w(a1, t.day); w(a2, t.month); w(a3, t.year)
  w(a4, hm // 100); w(a5, hm % 100)
end

local function shift_calc()
  local mode = rw("@W_HDW800") or 0
  local d, m, y = rw("@W_HDW801"), rw("@W_HDW802"), rw("@W_HDW803")
  if not (d and m and y) or m < 1 or m > 12 or d < 1 or d > 31 or y < 2020 then
    w("@W_HDW806", 0); w("@W_HDW807", 0); return
  end
  local dn = daynum(y, m, d)
  local a = os.date("*t", dn * 86400 + 43200)          -- chosen date
  local b = os.date("*t", (dn + 1) * 86400 + 43200)    -- next date
  local sd, sty, ed, ety
  if mode == 1 then sd, sty, ed, ety = a, 2, b, 1      -- NIGHT 22:00 -> 08:00
  else              sd, sty, ed, ety = a, 1, a, 2 end  -- DAY   08:00 -> 22:00

  local now = os.time()
  local s_t = at_hm(sd, SHIFT_HM[sty])
  local e_t = at_hm(ed, SHIFT_HM[ety])
  if now < s_t then w("@W_HDW806", 6); w("@W_HDW807", 0); return end

  local s = sh_get(sd.year, sd.month, sd.day, sty)
  local e, live = nil, false
  if now < e_t then
    -- shift still running: END = latest live reading
    if snap then
      local st = os.date("*t", snap_t)
      e = { v = snap, hm = st.hour * 100 + st.min, t = st }
      live = true
    end
  else
    e = sh_get(ed.year, ed.month, ed.day, ety)
    if e then e = { v = e.v, hm = e.hm, t = ed } end
  end

  local show = 0
  if s then
    for i = 1, 10 do wd(S_A[i], x10(s.v[i])) end
    sh_time(sd, s.hm, "@W_HDW810", "@W_HDW811", "@W_HDW812", "@W_HDW813", "@W_HDW814")
    show = show | 1
  end
  if e then
    for i = 1, 10 do wd(E_A[i], x10(e.v[i])) end
    sh_time(e.t, e.hm, "@W_HDW815", "@W_HDW816", "@W_HDW817", "@W_HDW818", "@W_HDW819")
    show = show | 2
  end
  if s and e then
    local tot = 0
    for i = 1, 10 do
      local sv, ev = s.v[i], e.v[i]
      local c = 0
      if sv and ev and sv > 0 and ev > 0 and ev >= sv - 2 then
        -- whole kWh, same as the table: END (rounded) - START (rounded)
        c = math.floor(ev + 0.5) - math.floor(sv + 0.5)
        if c < 0 then c = 0 end
      end
      wd(U_A[i], c)
      if not TOTAL_SKIP[i] then tot = tot + c end
    end
    wd("@W_HDW880", tot)
    show = show | 4
  end

  local status = 5
  if s and e then status = live and 2 or 1
  elseif e then status = 3
  elseif s then status = 4 end
  w("@W_HDW806", status)
  w("@W_HDW807", show)
end

-- ---------- Screen 10 table (Data Record Display, group "Shift Data") ----------
-- Function address = HDW900 (same layout as the Screen 9 table at HDW500):
--   HDW900/901/902 = FROM year/month/day   HDW903/904/905 = FROM hh/mm/ss
--   HDW914/915/916 = TO   year/month/day   HDW917/918/919 = TO   hh/mm/ss
--   HDX909.0 = refresh   HDX913.0 = 1
-- DAY   of D: FROM D DAY_HM - 5 min    TO D   NIGHT_HM + 5 min
-- NIGHT of D: FROM D NIGHT_HM - 5 min  TO D+1 DAY_HM + 5 min
-- (normal: DAY 07:55-22:05, NIGHT 21:55-08:05 next day)
local SH_WANT = nil                    -- FROM/TO values the table must have

local function sh_table_dates()
  local mode = rw("@W_HDW800") or 0
  local d, m, y = rw("@W_HDW801"), rw("@W_HDW802"), rw("@W_HDW803")
  if not (d and m and y) or m < 1 or m > 12 or d < 1 or d > 31 or y < 2020 then return end
  local dn = daynum(y, m, d)
  local a = os.date("*t", dn * 86400 + 43200)
  local b = os.date("*t", (dn + 1) * 86400 + 43200)
  local ft, et = at_hm(a, DAY_HM), at_hm(a, NIGHT_HM)
  if mode == 1 then ft, et = at_hm(a, NIGHT_HM), at_hm(b, DAY_HM) end
  local f = os.date("*t", ft - 300)    -- 5 minutes before
  local e = os.date("*t", et + 300)    -- 5 minutes after
  w("@W_HDW900", f.year); w("@W_HDW901", f.month); w("@W_HDW902", f.day)
  w("@W_HDW903", f.hour); w("@W_HDW904", f.min);   w("@W_HDW905", 0)
  w("@W_HDW914", e.year); w("@W_HDW915", e.month); w("@W_HDW916", e.day)
  w("@W_HDW917", e.hour); w("@W_HDW918", e.min);   w("@W_HDW919", 0)
  pcall(we_bas_setbit, "@B_HDX913.0", 1)
  SH_WANT = { f.year, f.month, f.day, f.hour, f.min, e.year, e.month, e.day, e.hour, e.min }
end

-- true if the table changed its own FROM/TO dates
local SH_WA = { "@W_HDW900", "@W_HDW901", "@W_HDW902", "@W_HDW903", "@W_HDW904",
                "@W_HDW914", "@W_HDW915", "@W_HDW916", "@W_HDW917", "@W_HDW918" }
local function sh_dates_changed()
  if not SH_WANT then return false end
  for i = 1, 10 do
    if rw(SH_WA[i]) ~= SH_WANT[i] then return true end
  end
  return false
end

-- same 3-step refresh as Screen 9
local sh_phase, sh_phase_t, sh_last_sel = 0, 0, ""

local function sh_sel()
  return tostring(rw("@W_HDW800")) .. "-" .. tostring(rw("@W_HDW801")) .. "/" ..
         tostring(rw("@W_HDW802")) .. "/" .. tostring(rw("@W_HDW803"))
end

local function sh_start_refresh()
  pcall(we_bas_setbit, "@B_HDX909.0", 0)
  sh_table_dates()
  sh_phase, sh_phase_t = 1, os.time()
  sh_last_sel = sh_sel()
end

local function sh_run_refresh()
  local now = os.time()
  if sh_phase == 1 and now - sh_phase_t >= 1 then
    sh_table_dates()
    pcall(we_bas_setbit, "@B_HDX909.0", 1)
    sh_phase, sh_phase_t = 2, now
  elseif sh_phase == 2 and now - sh_phase_t >= 2 then
    pcall(we_bas_setbit, "@B_HDX909.0", 0)
    sh_phase = 0
  end
end

function we_scr_init_10()
  -- open on the shift that is running now
  local t = os.date("*t")
  local hm = t.hour * 100 + t.min
  local mode, dt = 0, t
  if hm < DAY_HM then
    mode = 1; dt = os.date("*t", os.time() - 86400)   -- night that started yesterday
  elseif hm >= NIGHT_HM then
    mode = 1
  end
  w("@W_HDW800", mode)
  w("@W_HDW801", dt.day); w("@W_HDW802", dt.month); w("@W_HDW803", dt.year)
  w("@W_HDW808", SH_FILE_STATE)
  sh_start_refresh()
  pcall(shift_calc)
end

local sh_last = 0
function we_scr_poll_10()
  es_worker()
  pcall(sh_run_refresh)
  local ok, bit = pcall(we_bas_getbit, "@B_HDX804.0")
  if ok and bit == 1 then
    pcall(we_bas_setbit, "@B_HDX804.0", 0)
    sh_start_refresh()
    pcall(shift_calc)
    sh_last = os.time()
  elseif os.time() - sh_last >= 2 then
    sh_last = os.time()
    w("@W_HDW808", SH_FILE_STATE)
    -- shift or date changed -> refresh the table automatically
    if sh_phase == 0 and sh_sel() ~= sh_last_sel then
      sh_start_refresh()
    elseif sh_phase == 0 and sh_dates_changed() then
      sh_table_dates()                 -- table changed its dates: put ours back
    end
    pcall(shift_calc)
  end
end

function we_scr_close_10()
  pcall(we_bas_setbit, "@B_HDX909.0", 0)
end
