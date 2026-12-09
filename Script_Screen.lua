Script_Screen_limits = 11

-- =====================================================
-- ENERGY - Screen 9 (table + consumption)
--
-- Is HMI par script sirf CHHOTE number (0 - 9999) likhta hai,
-- kyunki bade number likhna yahan kaam nahi karta.
--
-- Screen 9 table (Data Record Display), Function address = HDW500:
--   HDW500/501/502 = FROM saal/mahina/din   HDW514/515/516 = TO saal/mahina/din
--   HDW503-505 = 0:00:00   HDW517-519 = 23:59:59   HDX513.0 = 1   HDX509.0 = refresh
-- HDW240 = Floor dropdown (0 = All, 1..10)   HDW520 = table channel control
-- HDX244.0 = Search button
--
-- AAPKE DATE BOXES: FROM din/mahina/saal = HDW720/721/722
--                    TO   din/mahina/saal = HDW723/724/725
--   (script inhe table ke HDW500.. / HDW514.. mein copy karta hai)
-- CONSUMPTION:
--   32-bit unsigned boxes: HDW740,742,...,758 = floor 1..10 ka consumption
--   HDW760          = TOTAL (SOLAR ke bina)
--   HDW730-735      = consumption kis din se kis din tak (din/mahina/saal x2)
--                     dikhane ka bit = HDX711.11
--   HDW726          = file ki halat (1 = 1 saal wali file chal rahi hai, 2 = nahi)
--   HDW711          = hide bits: bit0..bit9 = floor box dikhao, bit10 = TOTAL dikhao
--
-- Meter order: 1 ACF6, 2 ACF5, 3 ACF4, 4 ACF3, 5 ACF2, 6 APFSW,
--              7 SLRINV, 8 ACF1, 9 LFTCMN, 10 GRDBS
-- =====================================================
local TOTAL_SKIP = { [7] = true }          -- SOLAR total mein nahi

-- Ye din script ke shuru hone se pehle ke hain (Screen 7 table se liye).
-- 2 Dec wali line = 2 Dec 18:06 ki aakhri reading (table se).
local ES_OLD = {
  { 2026, 12, 2, { 751, 18269, 28943, 70449, 45516, 1681, 113411, 4520, 11922, 1144 } },
  { 2026, 12, 3, { 751, 18269, 28946, 70453, 45517, 1686, 113618, 4520, 11977, 1145 } },
  { 2026, 12, 4, { 751, 18270, 28956, 70460, 45518, 1692, 113836, 4521, 12020, 1146 } },
  { 2026, 12, 5, { 751, 18270, 28957, 70461, 45518, 1701, 114046, 4521, 12060, 1147 } },
  { 2026, 12, 6, { 751, 18271, 28958, 70463, 45518, 1710, 114251, 4521, 12078, 1148 } },
  { 2026, 12, 7, { 751, 18271, 28969, 70474, 45518, 1716, 114452, 4521, 12120, 1149 } },
}

-- IS HMI PAR: address hamesha seedha "..." mein likha hona chahiye.
-- Jod ke banaya address (jaise "@W_HDW" .. 700) chupchaap fail hota hai.

local M_A = { "@W_2#1:3223", "@W_2#2:3223", "@W_2#3:3223", "@W_2#4:3223", "@W_2#5:3223", "@W_2#6:3223", "@W_2#7:3223", "@W_2#8:3223", "@W_2#9:3223", "@W_2#10:3223" }
local M_B = { "@W_2#1:3224", "@W_2#2:3224", "@W_2#3:3224", "@W_2#4:3224", "@W_2#5:3224", "@W_2#6:3224", "@W_2#7:3224", "@W_2#8:3224", "@W_2#9:3224", "@W_2#10:3224" }
local F_A = { "@W_HDW740", "@W_HDW742", "@W_HDW744", "@W_HDW746", "@W_HDW748", "@W_HDW750", "@W_HDW752", "@W_HDW754", "@W_HDW756", "@W_HDW758" }

-- ---------- chhota number likhna (0..9999) ----------
local function w(addr, v)
  v = math.floor(v or 0)
  if v < 0 then v = 0 end
  if v > 9999 then v = 9999 end
  pcall(we_bas_setword, addr, v)
end

-- 32-bit number (consumption): seedha we_bas_setdword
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

-- ---------- meter se float padhna (sirf padhna) ----------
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

-- ---------- din ki readings ka store ----------
-- IS HMI PAR address hamesha seedha likha hona chahiye ("@W_HAW3000"),
-- jod ke banaya address kaam nahi karta. Isliye saare address neeche list mein hain.
-- HAW mein 40 din ka chakra, har din 23 word (sab chhote number):
-- [0]=777  [1]=saal-2000  [2]=mahina*100+din
-- har meter 2 word: x = reading*10 ; x % 10000 , x // 10000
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
  w(haw(b), 0)                         -- pehle slot "khaali" mark
  for i = 1, 10 do
    local p = b + 3 + (i - 1) * 2
    local x = 0
    if vals[i] and vals[i] > 0 then x = math.floor(vals[i] * 10 + 0.5) end
    w(haw(p), x % 10000)
    w(haw(p + 1), x // 10000)
  end
  w(haw(b + 1), y - 2000)
  w(haw(b + 2), m * 100 + d)
  w(haw(b), 777)                       -- aakhir mein "bhara hua" mark
end

for _, r in ipairs(ES_OLD) do MEM[key(r[1], r[2], r[3])] = r[4] end

-- ---------- 1 saal+ ke liye: HMI ki file "user:energy_days.csv" ----------
-- Har din ek line (~80 byte). WECON ke niyam: likhna flash.file_write se,
-- padhna io.open se. HAW (40 din) backup ke roop mein chalta rehta hai.
local FILE = "user:energy_days.csv"
FILE_STATE = 0                         -- 1 = file chal rahi hai, 2 = nahi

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
  local f = io.open(FILE, "a")         -- doosra tareeka
  if f then f:write(line); f:close(); FILE_STATE = 1; return true end
  FILE_STATE = 2
  return false
end

do
  local ok, r = pcall(file_load)
  if ok and r then
    FILE_STATE = 1
  else
    -- file abhi nahi hai: ek shuruaati line likh ke dekho ki file ban sakti hai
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

-- ---------- har screen par: meter padho, 23:59 par save ----------
local LIVE = {}
local last_s, last_read = 0, 0
local snap, snap_code, saved_code = nil, 0, 0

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

  -- din badal gaya aur kal ki 23:59 save nahi hui -> kal ki aakhri reading save
  if snap and snap_code ~= 0 and snap_code ~= code then
    save_day(snap_code // 10000, (snap_code // 100) % 100, snap_code % 100, snap)
    snap, snap_code = nil, 0
  end

  local late = (t.hour == 23 and t.min >= 55)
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
      snap, snap_code = s, code
    end
  end

  if t.hour == 23 and t.min == 59 and saved_code ~= code and snap and snap_code == code then
    save_day(t.year, t.month, t.day, snap)
    saved_code = code
  end
end

function es_worker() pcall(worker_body) end

function we_scr_poll_0() es_worker() end
function we_scr_poll_1() es_worker() end
function we_scr_poll_2() es_worker() end
function we_scr_poll_3() es_worker() end
function we_scr_poll_4() es_worker() end
function we_scr_poll_5() es_worker() end
function we_scr_poll_6() es_worker() end
function we_scr_poll_7() es_worker() end
function we_scr_poll_8() es_worker() end
function we_scr_poll_10() es_worker() end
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

-- Table jaisa hisaab:
--   START = FROM se TO ke beech ki PEHLI 23:59 reading (table ki sabse neeche wali row)
--   END   = FROM se TO ke beech ki AAKHRI 23:59 reading (table ki sabse upar wali row)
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
      -- (purani readings poore number mein hain, live reading mein dashamlav,
      --  isliye 2 tak ka ulta farak 0 maana jaata hai)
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
  -- kis din se kis din tak gina: HDW730/731/732 = start, HDW733/734/735 = end
  if mask ~= 0 then
    local a = os.date("*t", sdn * 86400 + 43200)
    local b = os.date("*t", edn * 86400 + 43200)
    w("@W_HDW730", a.day); w("@W_HDW731", a.month); w("@W_HDW732", a.year)
    w("@W_HDW733", b.day); w("@W_HDW734", b.month); w("@W_HDW735", b.year)
    mask = mask | 2048                   -- bit 11 = period line dikhao
  end
  w("@W_HDW711", mask)
end

-- Aapke FROM/TO boxes (HDW720-725) -> table ke address (HDW500.. / HDW514..)
-- Table apni taraf se HDW500.. badal bhi de, to aapke boxes nahi badlenge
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

-- ---------- table refresh (3 kadam) ----------
-- 1) auto refresh OFF, dates + time table ke address mein
-- 2) 1 second baad auto refresh ON  -> table in dates se dhoondhti hai
-- 3) 2 second baad auto refresh OFF -> table apni taraf se date nahi badalti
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
    -- date badli to table bhi apne aap refresh (Search dabane ki zaroorat nahi)
    if phase == 0 and dates_now() ~= last_dates then start_refresh() end
    pcall(consumption)
  end
end

function we_scr_close_9()
  pcall(we_bas_setbit, "@B_HDX509.0", 0)
end
