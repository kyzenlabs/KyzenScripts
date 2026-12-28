local GAME = { name = "Car Sales 2", slug = "carsales2", brand = "Kyzen", version = "1.9.0", settings = 3, places = { [112626674737178] = true }, prefix = "[Car Sales 2]" }

--[[ Autofarm built from a client dump. Everything about the game itself is in 05_game.
	Every server call goes through Ctx.fire / Ctx.ask, and what is not on the ALLOW list there is refused:
	no Robux, pass or premium currency purchases, no group / like / favourite checks, no telemetry or admin remotes. ]]

local genv = (getgenv and getgenv()) or _G
if type(genv.ScriptFarm) == "table" then -- a second start replaces the first, also one that is still loading
	genv.ScriptFarm.alive, genv.ScriptFarm.running = false, false
	pcall(genv.ScriptFarm.stop)
end

--<<LOGIC
-- Pure decision code: no Roblox services. Tests and the simulator load this block alone.
local Logic = {}
-- [01_logic.luau]
local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
-- text for an amount given as log10 (Ctx.lg); works for 1e417
function Logic.fmtLg(lg)
	if type(lg) ~= "number" or lg ~= lg then
		return "-"
	elseif lg == -math.huge then
		return "0"
	elseif lg == math.huge then
		return "inf"
	elseif lg < 3 then
		local v = 10 ^ lg
		return v < 10 and (string.gsub(string.format("%.2f", v), "%.?0+$", "")) or tostring(math.floor(v + 0.5))
	end
	local tier = math.floor(lg / 3 + 1e-9)
	if tier < #SUFFIX then
		return (string.gsub(string.format("%.2f%s", 10 ^ (lg - tier * 3), SUFFIX[tier + 1]), "%.?0+(%a)", "%1"))
	end
	local e = math.floor(lg + 1e-9)
	return string.format("%.2fe%d", 10 ^ (lg - e), e)
end
-- an amount written as text: "1.5e404", "12,345", "$1.5M" -> 1.5, 404. nil for what is no amount
local function parse(text): (number?, number)
	text = string.gsub(tostring(text), "[%s,%$%+]", "")
	local m, tail = string.match(text, "^(%-?[%d%.]+)(.*)$")
	local mant = tonumber(m)
	local e = tonumber(string.match(tail or "", "^[eE](%-?%d+)$"))
	if not mant or e then
		return mant, e or 0
	end
	for i, s in SUFFIX do
		if tail == s or #s == 1 and tail == string.lower(s) then
			return mant, (i - 1) * 3
		end
	end
	return nil, 0
end
function Logic.parseNum(text) -- a plain number (math.huge from 1e309 on); nil when it is none
	local m, e = parse(text)
	return m and (m == 0 and 0 or m * 10 ^ e) or nil
end
function Logic.parseLg(text) -- its log10; -math.huge for 0, negatives and junk
	local m, e = parse(text)
	return m and m > 0 and math.log10(m) + e or -math.huge
end
function Logic.lgSub(a, b) -- log10(10^a - 10^b); -math.huge when nothing is left
	if b >= a then
		return -math.huge
	elseif a - b > 15 then
		return a
	end
	return a + math.log10(1 - 10 ^ (b - a))
end
function Logic.clock(s)
	if type(s) ~= "number" or s ~= s or s >= 2 ^ 53 then
		return "-"
	end
	s = math.max(0, math.floor(s))
	if s >= 3600 then
		return string.format("%dh%02dm", s // 3600, (s % 3600) // 60)
	elseif s >= 60 then
		return string.format("%dm%02ds", s // 60, s % 60)
	end
	return s .. "s"
end
function Logic.same(a, b) -- equal by content
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not Logic.same(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end
-- runs the steps between the version of a settings file and the present one, each once
function Logic.migrate(t, version, steps)
	for v = math.max(1, tonumber(t.SettingsVersion) or 1) + 1, version do
		if steps[v] then
			pcall(steps[v], t)
		end
	end
end
-- the tabs of the panel: group, then { id, label, one line under the title }. Ctx.option names a tab by its id
Logic.TABS = {
	{
		"Main",
		{ "Home", "Home", "What the script does right now" },
		{ "Farming", "Automation", "Auto play, rewards and everything they need" },
		{ "Progress", "Progress", "How far you are and what comes next" },
	},
	{
		"Cars",
		{ "Market", "Market", "Every car for sale, with its likely profit", "Car" },
		{ "Auctions", "Auctions", "The live auction and the seized cars", "Gavel" },
	},
	{
		"Earn",
		{ "Missions", "Missions", "Daily missions, season prizes, free rewards", "Rewards" },
		{ "Mystery", "Mystery Lot", "Covered cars and the buggy parts", "Gift" },
		{ "Tow", "Tow jobs", "Open jobs, your job and where to drive", "Truck" },
	},
	{
		"Tools",
		{ "Teleports", "Teleports", "Go anywhere with one click" },
		{ "Player", "Player", "Speed, jump, flying and more" },
		{ "Visuals", "Visuals", "How the game looks on your screen" },
		{ "Server", "Server", "Rejoin, change server, notifications" },
	},
	{
		"Script",
		{ "Interface", "Interface", "This panel, start, pause and files" },
		{ "Profiles", "Profiles", "Save, load and reset your settings" },
		{ "Log", "Log", "Everything the script did" },
		{ "Credits", "Credits", "Who made this", "Gem" },
	},
}

-- [04_intro.luau]
-- the word KYZEN as thin lines: { x1, y1, x2, y2, letter } on a grid that is 1 high. The E is three bars without a stem, like on kyzen7.dev
Logic.KYZEN = {
	{ 0, 0, 0, 1, 1 }, { 0.62, 0, 0, 0.56, 1 }, { 0.2, 0.4, 0.66, 1, 1 },
	{ 1.06, 0, 1.42, 0.5, 2 }, { 1.78, 0, 1.42, 0.5, 2 }, { 1.42, 0.5, 1.42, 1, 2 },
	{ 2.2, 0, 2.84, 0, 3 }, { 2.84, 0, 2.2, 1, 3 }, { 2.2, 1, 2.84, 1, 3 },
	{ 3.3, 0, 3.9, 0, 4 }, { 3.3, 0.5, 3.9, 0.5, 4 }, { 3.3, 1, 3.9, 1, 4 },
	{ 4.36, 0, 4.36, 1, 5 }, { 4.36, 0, 5.04, 1, 5 }, { 5.04, 0, 5.04, 1, 5 },
}
Logic.KYZEN_WIDE = 5.04
-- one line as a turned bar: middle x, middle y, length, angle in degrees
function Logic.bar(l)
	local dx, dy = l[3] - l[1], l[4] - l[2]
	return (l[1] + l[3]) / 2, (l[2] + l[4]) / 2, math.sqrt(dx * dx + dy * dy), math.deg(math.atan2(dy, dx))
end
function Logic.introEase(t) -- 0 to 1, fast first: cubic-bezier(.23, 1, .32, 1) of the website, near enough
	t = math.clamp(t, 0, 1)
	return 1 - (1 - t) ^ 4
end
-- how full the bar is: never ahead of what is really loaded, never faster than the picture needs
function Logic.introShare(t, long, loaded)
	return math.min(1 - (1 - math.clamp(t / long, 0, 1)) ^ 2, loaded)
end

-- [10_core.luau]
-- samples = { { t = seconds, lg = log10 amount }, ... }, oldest first. Keeps about `window` seconds.
-- Starts over after a reset or a big spend (more than 90% gone) and after a pause, so the rate never mixes two runs.
function Logic.addSample(samples, t, lg, window)
	local last = samples[#samples]
	if lg == -math.huge or (last and (lg < last.lg - 1 or t - last.t > window / 2)) then
		table.clear(samples)
	end
	if lg ~= -math.huge then
		table.insert(samples, { t = t, lg = lg })
	end
	while samples[2] and samples[2].t <= t - window do
		table.remove(samples, 1)
	end
end
-- decades (log10) per minute from the oldest to the newest sample; 0 when unknown, too short or shrinking
function Logic.decadesPerMin(samples, minSpan)
	local a, b = samples[1], samples[#samples]
	if not a or b.t - a.t < minSpan then
		return 0
	end
	return math.max(0, (b.lg - a.lg) / (b.t - a.t) * 60)
end
-- The pace now, for texts: like decadesPerMin, but the steep climb back after a reset is left out. A step is climb when it makes more
-- than three decades a minute and three times what the time after it made. nil = too short to tell, also until `tail` seconds after the climb.
function Logic.paceNow(samples, minSpan, tail)
	local from, last = samples[1], samples[#samples]
	if not last or last.t - from.t < minSpan then
		return nil
	end
	for i = 2, #samples - 1 do
		local a, b = samples[i - 1], samples[i]
		local step, rest = (b.lg - a.lg) / (b.t - a.t) * 60, (last.lg - b.lg) / (last.t - b.t) * 60
		if step > 3 and step > 3 * rest then
			from = b
		end
	end
	if last.t - from.t < tail then
		return nil
	end
	return math.max(0, (last.lg - from.lg) / (last.t - from.t) * 60)
end
function Logic.paceText(perMin) -- decades a minute, said as the time the money needs to grow ten times
	if type(perMin) ~= "number" or perMin ~= perMin or math.abs(perMin) == math.huge then
		return "measuring the pace"
	elseif math.abs(perMin) < 0.0005 then
		return "not growing"
	elseif perMin < 0 then
		return "falling"
	elseif perMin >= 60 then
		local e = math.floor(perMin / 60 + 0.5)
		return (e < 4 and "x" .. string.format("%d", 10 ^ e) or "x1e" .. e) .. " per second"
	end
	return "x10 every " .. Logic.clock(math.max(1, 60 / perMin))
end
-- Money earned, spending left out: marks = { { t = seconds, sum = earned so far }, ... }. nil until `minSpan` seconds are measured
function Logic.earnedPerSec(marks, minSpan, key) -- key = "plain": without temporary boosts
	local a, b = marks[1], marks[#marks]
	key = key or "sum"
	if not a or b.t - a.t < minSpan then
		return nil
	end
	return (b[key] - a[key]) / (b.t - a.t)
end

-- [20_farm.luau]
function Logic.cash(v) -- "$1.25M", "-$300"
	v = tonumber(v)
	if not v or v ~= v then
		return "-"
	end
	return (v < 0 and "-$" or "$") .. Logic.fmtLg(v == 0 and -math.huge or math.log10(math.abs(v)))
end
function Logic.commas(v) -- 95000 -> "95,000"
	local s, n = tostring(math.floor((tonumber(v) or 0) + 0.5)), 1
	while n > 0 do
		s, n = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
	end
	return s
end
-- amounts to choose from; 0 stands for `none`
function Logic.cashSteps(none, first)
	local out: any = { { 0, none } }
	for _, v in { 1e3, 5e3, 1e4, 2.5e4, 5e4, 1e5, 2.5e5, 5e5, 1e6, 2.5e6, 5e6, 1e7, 2.5e7, 5e7, 1e8, 5e8, 1e9 } do
		if v >= (first or 0) then
			table.insert(out, { v, Logic.cash(v) })
		end
	end
	return out
end
-- may this much be spent now? limit and keep: 0 = none. -> true, or false and why
function Logic.maySpend(cost, have, spent, limit, keep)
	if type(cost) ~= "number" or cost ~= cost or cost <= 0 then
		return false, "no price"
	elseif cost > have then
		return false, "not enough cash"
	elseif have - cost < keep then
		return false, "it would go below the cash you keep"
	elseif limit > 0 and spent + cost > limit then
		return false, "the spending limit is reached"
	end
	return true
end
-- does the text hold one of the words? words = "supra, m3 ,limited". No words = `empty`
function Logic.wanted(text, words, empty)
	local low, any = string.lower(tostring(text)), false
	for word in string.gmatch(string.lower(tostring(words or "")), "[^,]+") do
		word = string.match(word, "^%s*(.-)%s*$") or ""
		if word ~= "" then
			any = true
			if string.find(low, word, 1, true) then
				return true
			end
		end
	end
	return not any and empty == true
end
function Logic.nextStep(v, steps) -- the first step above v, or nil
	for _, s in steps do
		if s > v then
			return s
		end
	end
	return nil
end

-- [21_names.luau]
-- real makes and models behind the game's invented names, one entry for every car. The make agrees with the game's own brand list (CarBrandsV60),
-- the model is read out of the car's id; "" = the id names only the make. Cars whose id says nothing keep the name of the game.
-- Only for reading: nothing is computed from it
Logic.REAL_CARS = {
	{ "Audi", { RS8 = "RS 8", Rs7 = "RS 7", Rs3 = "RS 3", AudiS4_2025 = "S4", Audi_A4_2013 = "A4", AudiR8V10 = "R8 V10", AuroV10 = "R8 V10" } },
	{ "BMW", { BNW730_Limited = "730", BNW730 = "730", M6_13 = "M6", M3_23 = "M3", M3_10 = "M3", BMWM3E46 = "M3 E46", ["750Li_20"] = "750Li", M440i = "M440i", X7_19 = "X7", N5_25 = "M5", N5_2021 = "M5", BMNM5_18 = "M5", BMW_760_1 = "760", BMW_760 = "760", M8 = "M8", Series3 = "3 Series", M323 = "M2", ["M4-2024"] = "M4", M42015 = "M4", Z4 = "Z4", X8 = "X8", X8_Gold = "X8 Gold", X8_Limited = "X8 Limited", BMN340Demon = "340" } },
	{ "Bentley", { FlyingSpur_2027 = "Flying Spur", Bentley = "", Betely = "", Bacalar2020 = "Bacalar", Bentara27 = "", BentraGT = "Continental GT", Continental = "Continental", Bentayga = "Bentayga", Bentyaga = "Bentayga", Continental_13 = "Continental", BentonGT = "Continental GT" } },
	{ "Mercedes-Benz", { ["190E"] = "190E", SLR_2007 = "SLR McLaren", ["300sl"] = "300 SL", S500_Brabus = "S500 Brabus", Brabus_Class = "G-Class Brabus", AMG_Limited = "AMG", C63_08 = "C63 AMG", C63_14 = "C63 AMG", AMG_18 = "C63 AMG", ZesterV8Turbo = "C63 AMG", A45_20 = "A45 AMG", GLE63 = "GLE 63 AMG", E320 = "E320", AMG_SL = "AMG SL", Merceda21 = "", AmgOne = "AMG ONE", GT63S = "AMG GT 63 S", GL2017 = "GL-Class", VClassa20 = "V-Class", ["G-Class"] = "G-Class", C500_18 = "C500", C500 = "C500", C500_2 = "C500", SLS_14 = "SLS AMG", BenzerShabah_N36 = "S-Class W140", XClassa18_N33 = "X-Class" } },
	{ "Maybach", { MaybachVision = "Vision 6", ["S-Klasse2022_2"] = "S-Class", ["S-Klasse2022"] = "S-Class", Strola = "Exelero", MaybarGLX600_N36 = "GLS 600" } },
	{ "Bugatti", { ChironProfilee = "Chiron Profilee", Bugatti_1992 = "EB110", Chiron = "Chiron", Divo = "Divo", BugattiW16Mistral = "W16 Mistral", Centodisa_N33 = "Centodieci", Tourbilo_N33 = "Tourbillon" } },
	{ "Cadillac", { Escaled22 = "Escalade", ["2024CadillacEscalade"] = "Escalade", CTS_17 = "CTS", CadillacCT4_2024 = "CT4", CaderraBiarra_N34 = "Biarritz", CT5Blackwinga_N33 = "CT5-V Blackwing" } },
	{ "Changan", { UNI_V_2024 = "UNI-V" } },
	{ "Chery", { CheryArrizo8_2023 = "Arrizo 8" } },
	{ "Chevrolet", { LumiraSSUte_N36 = "Lumina SS Ute", Caprice_Police = "Caprice Police", Caprice_Limited = "Caprice", OldCaprice = "Caprice", Caprice_SS = "Caprice SS", Caprice11 = "Caprice", Caprice8 = "Caprice", Malibu_19 = "Malibu", Selvrado_12 = "Silverado", Lumira08 = "Lumina", Tahoe2025 = "Tahoe", ["2019ChevroletTahoeLS"] = "Tahoe LS", Tahoe22 = "Tahoe", Tahoe12 = "Tahoe", Tahoe_2024_Standard = "Tahoe", Cruze25 = "Cruze", Cruze2015 = "Cruze", CorvetteC8 = "Corvette C8", CorvetteC6_ZR1 = "Corvette C6 ZR1", CorverZRX_N34 = "Corvette ZR1X", Impala14 = "Impala", Spark21 = "Spark", Suburbano21 = "Suburban", Camaro2017 = "Camaro", Camaro17 = "Camaro", CavaroZ = "Camaro ZL1" } },
	{ "Chrysler", { Chr_300c = "300C", Chrysler300SRT_2020 = "300 SRT" } },
	{ "Daewoo", { Damas = "Damas" } },
	{ "Dodge", { Demon = "Challenger SRT Demon", Chalenger15 = "Challenger", ViperACR = "Viper ACR", FiperGTSR_N37 = "Viper GTS-R", SuperCharge_1970 = "Charger", ChargerDaytona_24 = "Charger Daytona", DodgeroDaytono_N34 = "Charger Daytona", ["2021BullhornPuebloHellcat"] = "Durango SRT Hellcat", Charger_SRT_2014 = "Charger SRT", Charger_Hellcat_2021 = "Charger Hellcat", Charger_GT_2020 = "Charger GT", Charger_SXT_2020 = "Charger SXT" } },
	{ "RAM", { RamTRX = "TRX" } },
	{ "Ferrari", { Laferrari = "LaFerrari", Ferrari_1962 = "", Enzo = "Enzo", Daytona = "Daytona SP3", F40 = "F40", Cilindri = "12Cilindri", F12tdf = "F12tdf", Ferarri21 = "", Ferrar = "", Faroni488GTB = "488 GTB", F8 = "F8", FaroniPurosangue = "Purosangue", Faroni849_V58 = "849 Testarossa", Faroni80 = "F80", FaroniF50_N33 = "F50", StradaL17 = "SF90 XX" } },
	{ "Fiat", { Puntora99 = "Punto" } },
	{ "Ford", { GT = "GT", Bronco2023 = "Bronco", Taurus26_Limited = "Taurus", Taurus26_3 = "Taurus", Taurus26_2 = "Taurus", Taurus26_1 = "Taurus", Taurus10 = "Taurus", Turuse24_Limited = "Taurus", Turuse24 = "Taurus", Fusion10 = "Fusion", Raptor = "F-150 Raptor", SHILPY14 = "Mustang Shelby", FokusaST19 = "Focus ST", SMaxa20 = "S-Max", DarkHorse = "Mustang Dark Horse", Mostange15 = "Mustang", F150_Raptor_2025 = "F-150 Raptor", ["FordF-150Raptor"] = "F-150 Raptor", F150_2022 = "F-150", CrownVictoria_PI_2008 = "Crown Victoria Police", FordF510_V58 = "F-150" } },
	{ "Shelby", { Shelby_1965 = "Cobra" } },
	{ "GAC", { EMPOW = "Empow" } },
	{ "GMC", { Hammer = "Hummer EV", GMC_Seirra = "Sierra", GMC_Seirra_2 = "Sierra", Serra = "Sierra", Serra21 = "Sierra", Sierra21 = "Sierra", Serra2018 = "Sierra", Yukon1993 = "Yukon", GMC_Y = "Yukon", Yokon24 = "Yukon", DuneX = "Sierra Classic", DuneXTour = "Sierra Classic Camper" } },
	{ "Genesis", { G80_1 = "G80", G80_3 = "G80", G80_2 = "G80 Sport", G80_1_3 = "G80", G90 = "G90", GenesisG80_2015 = "G80", JV702022 = "GV70", J802022 = "G80", ["GenesisG70_2022_2.0T"] = "G70 2.0T" } },
	{ "Honda", { Accord_08 = "Accord", Civic_00 = "Civic", Accord17 = "Accord", Accord17_Limited = "Accord Eid", Accord24 = "Accord", Accord_2024_Standard = "Accord" } },
	{ "Hongqi", { Hongqi = "" } },
	{ "Hyundai", { Sonata24_1_Police = "Sonata Undercover", N_Vision = "N Vision 74", Sonata2016 = "Sonata", Sonata2016_2 = "Sonata", Sonata24_2 = "Sonata", Sonata24_1 = "Sonata", Sonata24_3 = "Sonata", Sonata24_3_Limited = "Sonata Eid", Sonata24 = "Sonata", Sonata13 = "Sonata", Sonata2 = "Sonata", Sonata1 = "Sonata", SoniraWrap_V58 = "Sonata", Accent_1 = "Accent", Accent_2 = "Accent", ["2012HyundaiAccent"] = "Accent", Azera21_3 = "Azera", Azera21_2 = "Azera", Azera21_1 = "Azera", Azira24 = "Azera", Azera18 = "Azera", Elantra18 = "Elantra", Elantra15_1 = "Elantra", Elantra15_2 = "Elantra", Elantra3 = "Elantra", Elantra2 = "Elantra", Elantra1 = "Elantra", Elantra2020 = "Elantra", Elantra2011 = "Elantra", ElentraNLine24 = "Elantra N Line", PALISADE = "Palisade", Sentafe = "Santa Fe", Kona24 = "Kona" } },
	{ "Infiniti", { Infiniti_QX80_2022 = "QX80", InfinitiQX80 = "QX80" } },
	{ "Jaguar", { Jagaro22 = "", Jagaro21 = "" } },
	{ "Jeep", { GrandWagona22 = "Grand Wagoneer", ["2013Wrangler"] = "Wrangler", CherokaTrakhok_N34 = "Grand Cherokee Trackhawk" } },
	{ "Geely", { Emgrand_2023 = "Emgrand" } },
	{ "Jetour", { T2 = "T2" } },
	{ "Kia", { Forte_10 = "Forte", K8_1 = "K8", K8 = "K8", K823 = "K8", Optima16 = "Optima", Optima19 = "Optima", K524_1 = "K5", K524_2 = "K5", ["21K5"] = "K5", K5_2019_GTLine = "K5 GT-Line", K4 = "K4", Telluride21 = "Telluride", Sportage2023 = "Sportage", Cadenza22 = "Cadenza", Cadinza17 = "Cadenza", Cadinza17_2 = "Cadenza", Cadinza15 = "Cadenza", Cadinza15_Limited = "Cadenza Eid" } },
	{ "Koenigsegg", { Konic = "", Gemera = "Gemera", KonicGemaraHV8_N36 = "Gemera HV8", JaskoAttack_V58 = "Jesko Attack" } },
	{ "Lamborghini", { Fenomeno2025 = "Fenomeno", LPI_19 = "LPI 800-4", Reventon = "Reventon", LamboUrus = "Urus", Revuelto = "Revuelto", Centenario = "Centenario", SentarioConvertible_N35 = "Centenario Roadster", Vision19 = "V12 Vision GT", Terzo = "Terzo Millennio", Lambo2 = "Huracan", LamborghiniHuracanEVO = "Huracan Evo", Sieena = "Sian", Aventador2025 = "Aventador", Roadster14 = "Roadster", MorsieloWide_V70 = "Murcielago Widebody" } },
	{ "Lexus", { Lexus_ES = "ES", LexeusEs2022 = "ES", Lexus_Is = "IS", IS350_2023 = "IS 350", LX570 = "LX 570", ["2008LexusLS600h"] = "LS 600h", LexusLc500 = "LC 500", LX600_Tagaled = "LX 600", LX660_Tagaled = "LX 600", LX660 = "LX 600 Sport", LX600 = "LX 600", LX600_2 = "LX 600", LX6002 = "LX 600", LS = "LS", LS420_2001 = "LS 430", Lexus_RX350_2024 = "RX 350", LexiraLFR_N36 = "LFR" } },
	{ "Lucid", { LucidAir = "Air" } },
	{ "MG", { MG7_2025 = "7", MG_GT_2022 = "GT" } },
	{ "Maserati", { Levante_19 = "Levante" } },
	{ "Mazda", { RX7_UD = "RX-7", Mazda3 = "3", ["CX-5"] = "CX-5" } },
	{ "McLaren", { MP4 = "MP4-12C", ["McLaren-P1"] = "P1", Mekleren570 = "570S", ["765LT"] = "765LT", McLarenW1 = "W1", SolaraL17 = "Elva" } },
	{ "Mini", { Mini14 = "Cooper", MiniEV = "Electric" } },
	{ "Mitsubishi", { Lancer_1999 = "Lancer" } },
	{ "Nissan", { SILVIA_98 = "Silvia", S13_13 = "S13", Altima_S_2023_Limited = "Altima S", Altima_S_2023 = "Altima S", Altima_SL_2023 = "Altima SL", Altima08 = "Altima", GTRNismo23 = "GT-R Nismo", GTRR34 = "Skyline GT-R R34", LimitedDDSN = "Datsun", DDSN16 = "Datsun", DddsnMfjor_V58 = "Datsun", Titan_19 = "Titan", Patrol18 = "Patrol", Patrol = "Patrol", PatrolSafariY61 = "Patrol Safari Y61", SuperSafariY61 = "Patrol Super Safari Y61", Patrol25_Platinum = "Patrol Platinum", Patrol25_LE = "Patrol LE", NissanZ2025 = "Z", Maxima2023 = "Maxima", Sunny_2024 = "Sunny", Maxina98_V70 = "Maxima", Zed280_V70 = "280Z" } },
	{ "Pagani", { Huayra = "Huayra", ZondoR_N33 = "Zonda R" } },
	{ "Pininfarina", { PininfarinaTeorema = "Teorema" } },
	{ "Porsche", { Porsche_Spider = "918 Spyder", Porsche_1992 = "", GT3_22 = "911 GT3", GT3RSBody = "911 GT3 RS", Cayman_17 = "Cayman", Cayenne22 = "Cayenne", PanameroTurbo_N33 = "Panamera Turbo" } },
	{ "Rimac", { Concept1 = "Concept One" } },
	{ "Alfa Romeo", { Alfa_16 = "", Romer33S_V58 = "33 Stradale" } },
	{ "Rolls-Royce", { Culinan25 = "Cullinan", Culinan = "Cullinan", Ghost25 = "Ghost", Rolls_Gost = "Ghost", Rolls16 = "Dawn", Specter = "Spectre", Phantom = "Phantom", MarinaL17 = "Boat Tail" } },
	{ "Land Rover", { RoverSport = "Range Rover Sport", RangeRover = "Range Rover", RangeRoverSVAutobiography_2017 = "Range Rover SV Autobiography", ["LandRover-Defender-110"] = "Defender 110", LandRoverDefender90 = "Defender 90", LandRoverDefender90_2 = "Defender 90", RovierUAE = "" } },
	{ "SSC", { ["SSC-Tuatara"] = "Tuatara" } },
	{ "Seat", { SeatraLeona22 = "Leon" } },
	{ "Aston Martin", { Valk = "Valkyrie", Zagato = "Vanquish Zagato", Vantage_19 = "Vantage", Vantage = "Vantage", Aston_22 = "", AstonMartinValhalla = "Valhalla", AstonMartinVictor = "Victor" } },
	{ "Subaru", { Legasira06 = "Legacy", SubiraWRS19 = "WRX STI", Imprezo22B_N33 = "Impreza 22B" } },
	{ "Tesla", { Cybertruck = "Cybertruck" } },
	{ "Toyota", { AE68 = "AE86", Supra = "Supra", SupraMKV = "GR Supra", Land24 = "Land Cruiser", Land_17 = "Land Cruiser", Land15 = "Land Cruiser", Land20 = "Land Cruiser", Land_07_4 = "Land Cruiser", Land_07_3 = "Land Cruiser", Land_07_2 = "Land Cruiser", Land_07_1 = "Land Cruiser", LandCruser = "Land Cruiser", LandCruser2 = "Land Cruiser", Land25_VXR = "Land Cruiser VXR", Land25_GXR = "Land Cruiser GXR", Land98_GXR = "Land Cruiser GXR", RB3_08_1 = "Land Cruiser 70", RB3_08_2 = "Land Cruiser 70", RB3_21_3_Rare = "Land Cruiser 70", RB3_21_1 = "Land Cruiser 70", RB3_21_2 = "Land Cruiser 70", RB3_25_2 = "Land Cruiser 70", RB3 = "Land Cruiser 70", Shas2026_V58 = "Land Cruiser 79", ShasMfjor_V58 = "Land Cruiser 79", Hilux_2005 = "Hilux", Hilux_13 = "Hilux", Hilux13 = "Hilux", Hilux13_2 = "Hilux", Hilux15 = "Hilux", Hilux = "Hilux", Camry_97 = "Camry", Camry_2001 = "Camry", Camry_2001_1 = "Camry", Camry4 = "Camry", Camry6 = "Camry", Camry8 = "Camry", Camry11 = "Camry", Camry16 = "Camry", Camry20 = "Camry", Camry21_2 = "Camry", Camry21_2_Limited = "Camry Eid", Camry21_1 = "Camry", Camry22 = "Camry", Camry23 = "Camry", Camry_2025_Standard = "Camry", NewCamry25_2 = "Camry", NewCamry25_1 = "Camry", Camry_2025 = "Camry", Camry_2018_LE = "Camry LE", Camry25_Limited = "Camry Limited", Camry25_Limited2 = "Camry Limited", Yaris17_2 = "Yaris", Yaris17 = "Yaris", Yaris = "Yaris", Soqoia = "Sequoia", Aurion12 = "Aurion", Aurion7 = "Aurion", Prado24 = "Land Cruiser Prado", Fortuna22 = "Fortuner", FGCruiser17 = "FJ Cruiser", Crown = "Crown", Avalon12 = "Avalon", Avalon_2022_Limited = "Avalon", Avalon_2022 = "Avalon", RAV4_2021 = "RAV4", CresiraGrande_V70 = "Cressida Grande", CrossL17 = "Corolla Cross", MetroRS = "Yaris RS" } },
	{ "Volkswagen", { GTI_16 = "Golf GTI" } },
	{ "Isuzu", { Tow = "Tow Truck", CarCarrier = "Tow Truck Premium" } },
	{ "Ariel", { ArielNomad2016 = "Nomad" } },
	{ "Brabus", { BravonSahra6x6_N34 = "6x6", DaniGCross = "G-Class" } },
	{ "W Motors", { LykanoHyper_N33 = "Lykan HyperSport" } },
	{ "Devel", { Devra16_N33 = "Sixteen" } },
	{ "KTM", { KetorXBolt_V70 = "X-Bow GT-XR" } },
	{ "Artega", { ArgoGT = "GT" } },
	{ "Pontiac", { GranTurismo70 = "GTO" } },
}
local REAL: any = {}
for _, make in Logic.REAL_CARS do
	for key, model in make[2] :: any do
		REAL[key] = make[1] .. (model ~= "" and " " .. model or "")
	end
end
-- the real name behind a car, or nil. key = the game's id (Camry21_2). The shown name does not help: Lexira stands for an ES, an LS and an LX
function Logic.realName(key): string?
	return REAL[tostring(key)]
end

-- [22_market.luau]
-- the listing ceiling of the game: how many percent above the car's highest value a price may be (74061_ComputerController)
function Logic.withYear(name, year) -- many names of the game end with the model year already, the year of the car itself comes behind it
	year = tonumber(year) or 0
	if year <= 0 or string.find(name, tostring(year), 1, true) then
		return name
	end
	return name .. (string.find(name, "%f[%d][12][90]%d%d%f[%D]") and ", built " or " ") .. year
end
function Logic.sellPercent(level, skill)
	level = tonumber(level) or 1
	local p = level < 5 and 5 or math.floor((level - 5) / 5) * 2 + 6
	return math.min(p + (skill and 5 or 0), 30)
end
-- what a car on sale can bring. car = its entry in Settings.Cars, percent = Logic.sellPercent. All of it counts on a sale at the ceiling
function Logic.deal(car, price, percent, broken)
	local top = tonumber(car.MaxPrice) or 0
	local fix = broken and math.floor(top / 16) or 0 -- the workshop's price; the game adds it to the value of the car
	local cost = price + fix
	local resale = math.floor((math.max(top, price) + fix) * (1 + percent / 100))
	return { cost = cost, fix = fix, resale = resale, profit = resale - cost, share = cost > 0 and (resale - cost) / cost or 0 }
end
-- the rarity the game itself shows in its car index: the highest value of the car against these steps (CarIndexConfigV66.Tiers, client 74615 buildCars).
-- RarityRank of a car is something else: 1 for nearly every car, whatever it costs
Logic.RANKS = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Limited" }
Logic.TIERS = { 1e5, 5e5, 1e6, 5e6 }
function Logic.tiersOf(index): any -- the steps out of the live module, nil when it looks different after an update
	local out = {}
	for i, t in type(index) == "table" and type(index.Tiers) == "table" and index.Tiers or {} do
		if type(t) ~= "table" or type(t[1]) ~= "number" or t[3] ~= Logic.RANKS[i] then
			return nil
		end
		out[i] = t[1]
	end
	return #out == #Logic.RANKS - 1 and out or nil
end
function Logic.carRank(car, limited, tiers)
	if limited or car.IsLimited == true then
		return #Logic.RANKS
	end
	local top = tonumber(car.MaxPrice) or 0
	for i, step in tiers or Logic.TIERS do
		if top < step then
			return i
		end
	end
	return #Logic.RANKS - 1
end
Logic.MARKET_SORT = {
	["Best profit"] = function(r) return -r.profit end,
	["Best margin"] = function(r) return -r.share end,
	["Cheapest"] = function(r) return r.price end,
	["Most expensive"] = function(r) return -r.price end,
	["Lowest mileage"] = function(r) return r.mileage end,
	["Rarest"] = function(r) return -r.rank * 1e12 + r.weight end,
	["Newest here"] = function(r) return -r.since end,
}
-- o = { sort, source = "All" | "Dealership" | "Houses", broken, busy, maxPrice (0 = none), minRank, words }
function Logic.marketList(rows, o)
	local out = {}
	for _, r in rows do
		if (o.broken or not r.broken) and (o.busy or not r.busy) and ((o.maxPrice or 0) <= 0 or r.price <= o.maxPrice) and r.rank >= (o.minRank or 1)
			and (o.source == nil or o.source == "All" or (o.source == "Houses") == r.house) and Logic.wanted(r.title .. " " .. r.key .. " " .. (r.real or ""), o.words, true) then
			table.insert(out, r)
		end
	end
	local by = Logic.MARKET_SORT[o.sort] or Logic.MARKET_SORT["Best profit"]
	table.sort(out, function(a, b)
		local x, y = by(a), by(b)
		if x == y then
			return a.name < b.name
		end
		return x < y
	end)
	return out
end
-- the points of a square spiral around 0, 0: the walk that looks for cars
function Logic.spiral(step, count)
	local out, x, z, dx, dz = { { 0, 0 } }, 0, 0, 1, 0
	local leg = 1
	while #out < count do
		for _ = 1, 2 do
			for _ = 1, leg do
				if #out >= count then
					return out
				end
				x, z = x + dx, z + dz
				table.insert(out, { x * step, z * step })
			end
			dx, dz = -dz, dx
		end
		leg += 1
	end
	return out
end
-- the known house with the nearest number: neighbours have neighbouring numbers (88 places of 27.12.). nil = none within 15
function Logic.nextHouse(name, places, skip: string?): string?
	local nr = tonumber(string.match(name, "^HouseH(%d+)$"))
	local best, far = nil, 16
	for other in nr and places or {} do
		local n = tonumber(string.match(other, "^HouseH(%d+)$"))
		local d = n and math.abs(n - nr) or 0
		if d > 0 and other ~= skip and (d < far or d == far and best and other < best) then
			best, far = other, d
		end
	end
	return best
end

-- [22_workshop.luau]
-- the levels that cost cash. The last level of each costs Robux (dump: IsForRobux on engine 3, turbo 4, nitro 4) and is never asked for
Logic.CASH_LEVELS = { EngineLvl = 2, AccelerationLvl = 3, NitroLvl = 3 }
-- what is still to buy for a car. top = its MaxPrice, levels = { section = level now }, costs = Settings.UpgradeLevelCosts,
-- cards = { section = { { level = } } , Wrap = { { name =, price = } } }, owned(name) -> boolean, o = { EngineLvl, AccelerationLvl, NitroLvl, Wrap = on or off, least = cheapest wrap }
function Logic.shopPlan(top, levels, costs, cards, owned, o): any
	local out = {}
	for _, section in { "EngineLvl", "AccelerationLvl", "NitroLvl" } do
		local now = tonumber(levels[section]) or 0
		for level = now + 1, o[section] and Logic.CASH_LEVELS[section] or 0 do
			local card = false
			for _, c in cards[section] or {} do
				card = card or c.level == level
			end
			local part = tonumber(costs and costs[tostring(level)])
			if not card or not part then
				break -- a level is sold only after the one before it
			end
			table.insert(out, { section = section, level = level, price = math.floor(top * part) })
		end
	end
	local wraps = {}
	for _, c in o.Wrap and cards.Wrap or {} do
		if c.price >= (o.least or 0) and not owned(c.name) then
			table.insert(wraps, { section = "Wrap", name = c.name, price = c.price })
		end
	end
	table.sort(wraps, function(a, b) -- the most money first: each one takes the same time
		if a.price == b.price then
			return a.name < b.name
		end
		return a.price > b.price
	end)
	return table.move(wraps, 1, #wraps, #out + 1, out)
end
-- what one dollar of upgrades brings back beyond itself. percent = over the value, sellAt = asking price in percent, share = what customers offer of it
function Logic.shopFactor(percent, sellAt, share): number
	return (1 + percent / 100) * (sellAt / 100) * share - 1
end
-- does a car of w x l studs, turned by look (x, z of its direction, seen from the bay), standing at x, z reach into the bay of hx, hz (half sizes)?
function Logic.touchesBay(x, z, lookX, lookZ, w, l, hx, hz): boolean
	local ex = math.abs(lookX) * l / 2 + math.abs(lookZ) * w / 2
	local ez = math.abs(lookZ) * l / 2 + math.abs(lookX) * w / 2
	return math.abs(x) < hx + ex and math.abs(z) < hz + ez
end

-- [23_flip.luau]
-- the amount in the game's question "Are you sure you want to sell for $95,000?", also with Arabic digits. nil = no amount in it
function Logic.readOffer(text)
	local s = tostring(text or "")
	for d = 0, 9 do
		s = string.gsub(s, utf8.char(0x660 + d), tostring(d))
	end
	s = string.gsub(string.gsub(s, utf8.char(0x66C), ""), ",", "")
	local best = nil
	for n in string.gmatch(s, "%d+") do
		if not best or #n > #best then
			best = n
		end
	end
	return tonumber(best)
end
-- places for a car of wide x long studs on a floor of sx x sz: { x, z, turned }, all inside it. Along the walls first, so the middle stays a way through
function Logic.floorSpots(sx, sz, wide, long): any
	local out = {}
	for _, turned in { false, true } do
		local w, l = turned and long or wide, turned and wide or long
		local rx, rz = (sx - w) / 2, (sz - l) / 2
		if rx >= 0 and rz >= 0 then
			local nx, nz = math.floor(2 * rx / 4), math.floor(2 * rz / 4)
			for i = 0, nx do
				for j = 0, nz do
					local x, z = nx > 0 and -rx + 2 * rx * i / nx or 0, nz > 0 and -rz + 2 * rz * j / nz or 0
					table.insert(out, { x = x, z = z, turned = turned, edge = math.max(rx > 0 and math.abs(x) / rx or 0, rz > 0 and math.abs(z) / rz or 0), n = #out })
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if math.abs(a.edge - b.edge) > 1e-6 then
			return a.edge > b.edge
		end
		return a.n < b.n
	end)
	return out
end
function Logic.onFloor(x, z, sx, sz): boolean -- x, z = seen from the middle of the floor
	return math.abs(x) <= sx / 2 - 1 and math.abs(z) <= sz / 2 - 1
end
function Logic.tellsToWait(text): boolean -- an answer of the server that means "later", not "no"
	return type(text) == "string" and string.find(string.lower(text), "wait", 1, true) ~= nil
end
-- a message of the server that means "no place for another car". Live 27.12.: "You have reached your car limit. Cars stored in your warehouse count too. ..."; the other words are guesses
function Logic.tellsFull(text): boolean
	if type(text) ~= "string" then
		return false
	end
	local s = string.lower(text)
	local function has(...): boolean
		for _, word in { ... } do
			if string.find(s, word, 1, true) then
				return true
			end
		end
		return false
	end
	return has("car limit") or not has("warehouse", "haraj", "مخزن") and has("garage", "vehicle", "car", "plot", "parking", "كراج", "قراج", "سيار", "معرض") and has("full", "space", "maximum", "limit", "too many", "مليان", "ممتلئ", "الحد")
end
-- why this car is not bought, or nil when it fits. o = { maxPrice, minCash, broken }
function Logic.flipNo(r, o)
	if r.busy then
		return "in a deal"
	elseif r.scam then
		return "marked as a scam"
	elseif r.broken and not o.broken then
		return "broken"
	elseif o.maxPrice > 0 and r.price > o.maxPrice then
		return "too expensive"
	elseif (r.total or r.profit) <= 0 or (r.total or r.profit) < o.minCash then -- total = with its upgrades
		return "too little profit"
	end
	return nil
end
-- the lowest offer that is taken: a part of the profit hoped for, less after every offer that was turned down, never below the cost
Logic.LEAST = { 0.5, 0.35, 0.2, 0.1 }
function Logic.leastOffer(asking, cost, refused)
	return math.ceil(cost + math.max(0, (asking or 0) - cost) * (Logic.LEAST[(refused or 0) + 1] or 0))
end
-- asking a customer for more. chance = the one that is still fine when the game shows it, step = how much more is asked for when it does not
Logic.HAGGLE = { Careful = { chance = 85, step = 0.02 }, Normal = { chance = 65, step = 0.04 }, Bold = { chance = 45, step = 0.08 } }
-- luck = what was learned from the customers so far (1 = nothing yet). chanceFor(amount) -> percent, or nil. -> the amount to ask for, or nil
function Logic.askMore(offer, asking, how, luck, chanceFor)
	if chanceFor then
		local low, high = offer, math.ceil(math.max(asking, offer) * 1.5)
		for _ = 1, 12 do -- the chance falls from 100 at the offer to 0 at the most this customer pays
			local mid = math.floor((low + high) / 2)
			if (chanceFor(mid) or 0) >= how.chance then
				low = mid
			else
				high = mid
			end
		end
		return low > offer and low or nil
	end
	local step = math.clamp(how.step * luck, 0.005, 0.2)
	local want = math.floor(offer * (1 + (offer >= asking and step / 2 or step)))
	if offer < asking then
		want = math.min(want, math.floor(asking))
	end
	return want > offer and want or nil
end
function Logic.luck(luck, took, left) -- up after a yes, down after a no, far down when the customer walked away
	return math.clamp(luck * (took and 1.25 or left and 0.5 or 0.75), 0.2, 4)
end
-- customers who never say yes are not asked any more (live 27.12.: 0 of 1,604). luck at its floor = the noes of a version that did not count them
Logic.NOES = 12
function Logic.stopAsking(noes, luck): boolean
	return noes >= Logic.NOES or noes == 0 and luck <= 0.2
end
-- a car that brings much less than usual takes a place and about the same time as a good one
function Logic.smallDeal(profit, typical): boolean
	return typical > 0 and profit < typical * 0.35
end
-- seconds of the way to a seller. far = studs from here, stop = studs from the nearest stop of the phone
function Logic.waySeconds(far, stop): number
	return far <= 40 and 0.3 or far <= 330 and 1.2 or 4 + math.floor((stop or 0) / 250)
end
-- seconds without a customer before the next tour, while cars are still on sale. room = cars that can be bought now, size = places of the garage
function Logic.restockWait(room, size): number
	return room >= math.max(2, math.ceil(size / 4)) and 3 or 20
end
-- sales = { { at, profit } }, now, since = start of the measuring -> cars and money per second of the last half hour, nil = too early to say
function Logic.pace(sales, now, since): (number?, number?)
	local from = math.max(since, now - 1800)
	local n, money = 0, 0
	for _, s in sales do
		if s[1] >= from then
			n, money = n + 1, money + s[2]
		end
	end
	if n < 5 or now - from < 60 then
		return nil, nil
	end
	return n / (now - from), money / (now - from)
end

-- [24_missions.luau]
-- the missions of the day out of the server's state: { text, have, need, claimed, ready, stars, cash, index }. lang = Settings.MissionsL10n.en
function Logic.missionText(m, lang, nameOf)
	local t = lang[m.Type] or {}
	if m.Type == "HuntCar" then
		local car = nameOf(m.TargetCar)
		return (string.gsub(tostring(t[m.SubAction or "Hunt"] or t.Hunt or "Find & buy a %s"), "%%s", (string.gsub(tostring(car), "%%", "%%%%"))))
	elseif m.Type == "TowJobs" and not t.Desc then
		return ("Finish %s tow jobs"):format(tostring(m.Target))
	elseif m.Type == "CarWash" and not t.Desc then
		return ("Wash %s cars"):format(tostring(m.Target))
	end
	return (string.gsub(tostring(t.Desc or tostring(m.Type) .. " %s"), "%%s", tostring(m.Target)))
end
function Logic.missionList(state, lang, nameOf)
	local out: any = {}
	local daily = type(state) == "table" and type(state.Daily) == "table" and state.Daily or {}
	for i, m in type(daily.Missions) == "table" and daily.Missions or {} do
		local need, have = tonumber(m.Target) or 1, tonumber(m.Progress) or 0
		if m.Type == "HuntCar" then
			need = 1
		end
		table.insert(out, { index = i, text = Logic.missionText(m, lang, nameOf), have = math.min(have, need), need = need, claimed = m.Claimed == true, ready = m.Claimed ~= true and have >= need,
			cash = tonumber(m.RewardCash) or 0, xp = tonumber(m.RewardXp) or 0, stars = tonumber(m.Stars) or tonumber(state.StarsPerMission) or 0, car = m.Type == "HuntCar" and m.TargetCar or nil })
	end
	return out
end
-- what can be claimed right now, as payloads of the game's own client
function Logic.missionClaims(state, lang, nameOf)
	local out: any = {}
	local daily = type(state) == "table" and type(state.Daily) == "table" and state.Daily or nil
	if not daily then
		return out
	end
	for _, m in Logic.missionList(state, lang, nameOf) do
		if m.ready then
			table.insert(out, { action = "ClaimDaily", index = m.index, dailyId = daily.ResetTime })
		end
	end
	if type(daily.Sets) == "table" and #daily.Sets > 0 then
		for i, s in daily.Sets do
			if s.AllClaimed == true and s.BonusClaimed ~= true then
				table.insert(out, { action = "ClaimMaster", dailyId = daily.ResetTime, set = s.Id or i })
			end
		end
	elseif daily.AllClaimed == true and daily.MasterClaimed ~= true then
		table.insert(out, { action = "ClaimMaster", dailyId = daily.ResetTime, set = 1 })
	end
	local path = state.Path -- the long list P01 to P48 [74564:690]
	if type(path) == "table" and type(path.Current) == "table" and path.Current.Ready == true and path.Index ~= nil then
		table.insert(out, { action = "ClaimPath", index = path.Index })
	end
	if state.SeasonActive ~= false then
		for _, t in type(state.Tiers) == "table" and state.Tiers or {} do
			if t.Unlocked == true and t.Claimed ~= true and (t.IsPlus ~= true or state.HasPlus == true) then
				table.insert(out, { action = "ClaimAllTiers" })
				break
			end
		end
	end
	return out
end
-- the playtime rewards that are ready. slots = PlaytimeConfigV65.Slots, state = the server's answer, age = seconds since it came
function Logic.playtimeReady(slots, state, age)
	local out, nextAt = {}, nil
	local played = (tonumber(state.played) or 0) + age
	for i, s in slots do
		local claimed = type(state.claimed) == "table" and (state.claimed[i] or state.claimed[tostring(i)])
		if not claimed then
			if played >= s.Minutes * 60 then
				table.insert(out, i)
			else
				nextAt = math.min(nextAt or math.huge, s.Minutes * 60 - played)
			end
		end
	end
	return out, nextAt
end

-- [25_mystery.luau]
-- the parts of the buggy: cfg = BuggyEventConfigV1, state = the server's answer
function Logic.buggyParts(cfg, state)
	local scale, inSet = tonumber(state.Scale) or 1, tonumber(state.InSet) or tonumber(state.Sales) or 0
	local out = {}
	for _, p in cfg.Parts do
		local need = math.ceil(p.Sales * scale)
		table.insert(out, { name = p.En, need = need, have = math.min(inSet, need), done = inSet >= need })
	end
	return out
end
-- which covered car to buy: off = tiers switched off. The dearest one the limits allow, may(price) -> boolean
function Logic.buggyTier(cfg, allowed, may)
	local best, name = nil, nil
	for tier, t in cfg.Tiers do
		if allowed(tier) and may(t.Price) and (not best or t.Price > best) then
			best, name = t.Price, tier
		end
	end
	return name, best
end
Logic.BUGGY_CODES = { money = "not enough cash", garage = "your garage is full", empty = "that bay is empty", far = "too far away", busy = "somebody else is there", ended = "the event is over",
	parts = "parts are missing", later = "try again later", slow = "too fast" }

-- [26_auctions.luau]
-- may this player bid now, and how much? o = { max (0 = no bids), share (percent of the highest value), words }. -> amount, or nil and why
function Logic.auctionBid(a, me, now, o)
	if type(a) ~= "table" or a.status ~= "Active" then
		return nil, "no auction"
	elseif a.sellerUserId == me then
		return nil, "your own car"
	elseif a.highestBidderUserId == me then
		return nil, "you are in front"
	elseif now >= (tonumber(a.endsAt) or 0) then
		return nil, "it has ended"
	end
	local amount, top = tonumber(a.minNextBid), tonumber(a.maxPrice)
	if not amount or not top or (tonumber(a.currentBid) or 0) >= top then
		return nil, "the highest bid is reached"
	elseif amount > o.max then
		return nil, "over your highest bid"
	elseif amount > top * o.share / 100 then
		return nil, "too close to its value"
	elseif not Logic.wanted(o.name or "", o.words, true) then
		return nil, "not on your list"
	end
	return math.ceil(amount)
end
-- the seized cars: open ones first, by the time they end
function Logic.seizedList(list, now)
	local out = {}
	for _, v in type(list) == "table" and list or {} do
		if type(v) == "table" and v.id ~= nil then
			local a = type(v.auc) == "table" and v.auc or {}
			local auction = v.mode == "auction"
			local ends = tonumber(a.ends) or tonumber(v.ends) or 0
			table.insert(out, { id = v.id, key = v.k, name = tostring(v.en or v.k or "?"), year = v.yr, km = tonumber(v.km), auction = auction, top = tonumber(a.top), start = tonumber(a.start) or tonumber(v.start), ends = ends,
				mine = a.mine == true, bids = tonumber(a.n) or 0, over = a.st == "closed" or v.ended ~= nil or auction and ends > 0 and ends <= now })
		end
	end
	table.sort(out, function(x, y)
		if x.over ~= y.over then
			return not x.over
		elseif x.auction ~= y.auction then
			return x.auction
		elseif x.ends ~= y.ends then
			return x.ends < y.ends
		end
		return tostring(x.id) < tostring(y.id)
	end)
	return out
end

-- [27_tow.luau]
Logic.TOW_STEPS = { ToTruck = "Go to the truck", ToPickup = "Drive to the pickup", Loading = "Load the car", Delivering = "Drive to the drop-off", Unloading = "Unload the car", Unloaded = "Unloaded", Done = "Done", Failed = "Failed" }
function Logic.towOffers(state, kinds) -- best pay first
	local out = {}
	for _, o in type(state) == "table" and type(state.Offers) == "table" and state.Offers or {} do
		if type(o) == "table" and o.Id ~= nil then
			local km, pay = tonumber(o.Km) or 0, tonumber(o.Reward) or 0
			table.insert(out, { id = o.Id, kind = kinds[o.Kind] and kinds[o.Kind].En or tostring(o.Kind), from = tostring(o.FromLabel or "?"), to = tostring(o.ToLabel or "?"), km = km, pay = pay, perKm = pay / math.max(km, 0.1), car = o.CarName })
		end
	end
	table.sort(out, function(a, b)
		if a.pay == b.pay then
			return tostring(a.id) < tostring(b.id)
		end
		return a.pay > b.pay
	end)
	return out
end

-- [28_world.luau]
Logic.STUD = 0.28 -- metres, the size Roblox gives a stud. The game's own kilometres may count differently
function Logic.distance(studs, unit) -- "1.24 km", "0.77 mi"
	local km = studs * Logic.STUD / 1000
	return ("%.2f %s"):format(unit == "mi" and km / 1.609344 or km, unit == "mi" and "mi" or "km")
end
-- the saved places of the player's old script file: { savedPositions = { { name, pos = { x, y, z } } } } -> { { name, x, y, z } }
function Logic.oldPlaces(t, most)
	local out = {}
	for _, p in type(t) == "table" and type(t.savedPositions) == "table" and t.savedPositions or {} do
		local at = type(p) == "table" and type(p.pos) == "table" and p.pos or nil
		local x, y, z = nil, nil, nil
		if at then
			x, y, z = tonumber(at.x or at[1]), tonumber(at.y or at[2]), tonumber(at.z or at[3])
		end
		if x and y and z and #out < most and math.max(math.abs(x), math.abs(y), math.abs(z)) < 1e5 then
			table.insert(out, { tostring(p.name or "Place " .. (#out + 1)), x, y, z })
		end
	end
	return out
end

-- [29_challenges.luau]
-- the kinds of work in the challenges. How one counts is told by the game's own text; the words are only for a text that is new after an update
Logic.HUNT_WORDS = { { "gatekeepers? of", "Greet" }, { "another player", "Friend" }, { "with a friend", "Friend" }, { "price tag", "Tag" }, { "photo", "Photo" }, { "tow", "Tow" }, { "wash", "Wash" }, { "sell", "SellCars" }, { "upgrade", "Upgrade" }, { "repair", "Repair" }, { "drive", "Drive" }, { "%d+ km", "Drive" } }
function Logic.huntTexts(config): any -- english text -> kind, out of AbuDhariConfigV1
	local out = {}
	local function walk(t, depth)
		if type(t) ~= "table" or depth > 6 then
			return
		elseif type(t.Kind) == "string" and type(t.En) == "string" and t.Need ~= nil then
			out[t.En] = t.Kind
		end
		for _, v in t do
			walk(v, depth + 1)
		end
	end
	if type(config) == "table" then
		walk(config.Tasks, 1)
		walk(config.Jobs, 1)
		walk(config.Gate, 1)
	end
	return out
end
function Logic.huntKind(text, texts): string?
	if type(text) ~= "string" then
		return nil
	elseif texts[text] then
		return texts[text]
	end
	local s = string.lower(text)
	for _, w in Logic.HUNT_WORDS do
		if string.find(s, w[1]) then
			return w[2]
		end
	end
	return nil
end
Logic.MISSION_KINDS = { DriveKm = "Drive", RoadTrip = "Drive", TowJobs = "Tow", TowMarathon = "Tow", TowClean = "Tow", CarWash = "Wash", CityPhoto = "Photo", AlbumTour = "Photo" }
-- kind -> the switch it hangs on. A kind that is not here is not done by this part
Logic.CHALLENGE_KEYS = { Gate = "ChStory", Clue = "ChStory", Talk = "ChStory", Stamp = "ChStory", Job = "ChStory", Greet = "ChStory", Tag = "ChTags", Photo = "ChPhoto", Wash = "ChWash", Drive = "ChDrive", Tow = "ChTow" }
Logic.CHALLENGE_ORDER = { "Gate", "Clue", "Talk", "Stamp", "Job", "Tag", "Photo", "Wash", "Tow", "Drive", "Greet" }
Logic.CHALLENGE_WHY = { Friend = "needs a second player", Ride = "needs a second player", Trade = "needs a second player", Host = "needs a second player" }
-- everything that is open. h = the state of the event (AbuDhariV1 "state"), missions = Logic.missionList, types = index -> Type of the mission
-- -> { { id, kind, text, have, need, n = chapter or job, from } }
function Logic.challenges(h, texts, missions, types): any
	local out = {}
	local function add(id, kind, text, have, need, from, n, step)
		have, need = tonumber(have) or 0, math.max(tonumber(need) or 1, 1)
		if have < need then
			table.insert(out, { id = id, kind = kind or "Unknown", text = tostring(text or id), have = have, need = need, from = from, n = n, step = step })
		end
	end
	local function rows(list): any
		return type(list) == "table" and list or {}
	end
	if type(h) == "table" and h.Live ~= false then
		local EVENT = "Abu Dhari event"
		for i, c in rows(h.Chapters) do
			if type(c) == "table" and c.Open == true and c.Prev ~= true and c.Passed ~= true and c.Step ~= "done" and (c.Done == nil or c.Done == false) then
				local n = tonumber(c.N) or i
				if c.Step == "job" and type(c.Job) == "table" then
					add("chapter " .. n, Logic.huntKind(c.Job.En, texts) or "Clue", c.Job.En, c.Job.Have, c.Job.Need, EVENT, n)
				else
					local who = type(c.Npc) == "table" and c.Npc.En
					add("chapter " .. n, c.Step == "talk" and "Talk" or "Clue", ("Chapter %d: %s"):format(n, c.Step == "talk" and "talk to " .. tostring(who or "somebody") or "find the clue"), 0, 1, EVENT, n)
				end
			end
		end
		local s = h.Stamp
		if type(s) == "table" and s.Open == true and s.Ready == true and (s.Done == nil or s.Done == false) then
			add("stamp", "Stamp", "Get the stamp", 0, 1, EVENT)
		end
		for i, t in rows(h.Tasks) do
			if type(t) == "table" and t.Done ~= true then
				add("task " .. i, Logic.huntKind(t.En, texts), t.En, t.Have, t.Need, EVENT)
			end
		end
		local j = h.Jobs
		if type(j) == "table" and j.Open == true and j.Done ~= true then
			for i, r in rows(j.Rows) do
				if type(r) == "table" and r.Step ~= "done" then
					if r.Kind == "Errand" then
						add("job " .. i, Logic.huntKind(r.En, texts), r.En, r.Have, r.Need, EVENT, i)
					else
						add("job " .. i, "Job", r.Kind == "Long" and "Long delivery" or "Short delivery", 0, 1, EVENT, i, r.Step)
					end
				end
			end
		end
		local g = h.Gate
		if type(g) == "table" and g.Open == true then
			if g.New == true then
				add("gate", "Gate", "Talk to your gatekeeper", 0, 1, EVENT)
			end
			for i, r in rows(g.Rows) do
				if type(r) == "table" and r.Done ~= true then
					add("gate " .. i, Logic.huntKind(r.En, texts), r.En, r.Have, r.Need, EVENT)
				end
			end
		end
		local left = type(h.Tags) == "table" and tonumber(h.Tags.Left) or 0
		if left > 0 then
			add("tags", "Tag", "Find old price tags", 0, left, EVENT)
		end
	end
	for _, m in missions or {} do
		if not m.claimed and not m.ready then
			add("mission " .. m.index, Logic.MISSION_KINDS[types[m.index]] or "Other", m.text, m.have, m.need, "Daily missions")
		end
	end
	return out
end
-- the kind to do now: the first of the order that is open, switched on and not resting. open = Logic.challenges, allowed(kind), resting(kind)
function Logic.nextChallenge(open, allowed, resting): string?
	local has = {}
	for _, c in open do
		has[c.kind] = true
	end
	for _, kind in Logic.CHALLENGE_ORDER do
		if has[kind] and allowed(kind) and not resting(kind) then
			return kind
		end
	end
	return nil
end
function Logic.challengeMark(open, kind): string -- what has to change when work of this kind counted
	local out = {}
	for _, c in open do
		if c.kind == kind then
			table.insert(out, c.id .. "=" .. c.have .. "/" .. c.need .. c.text .. tostring(c.step or ""))
		end
	end
	return table.concat(out, ";")
end
function Logic.challengeSum(open, kind): (number, number) -- what is reached together, and how many there are
	local n, count = 0, 0
	for _, c in open do
		if c.kind == kind then
			n, count = n + c.have, count + 1
		end
	end
	return n, count
end
-- speed of the next step: speeds up slowly and brakes in time. left = studs to the goal
function Logic.driveSpeed(now, top, left, dt): number
	return math.max(math.min(now + 60 * dt, top, math.sqrt(2 * 60 * math.max(left, 0))), 4)
end
-- where the truck's chassis stands to load: x, z and the way it looks. GUESS, the check runs on the server: BackMin to BackMax are counted from
-- the hinge of the bed (Bed.HingeZ), which lies behind the middle of the chassis. lookX, lookZ = the way the car looks, side = 1 or -1
function Logic.towStand(x, z, lookX, lookZ, side, hinge, back): (number, number, number, number)
	local lx, lz = lookX * side, lookZ * side
	return x + lx * (hinge + back), z + lz * (hinge + back), lx, lz
end
function Logic.said(t): string? -- what the server wrote into an answer
	if type(t) ~= "table" then
		return type(t) == "string" and t or nil
	end
	for _, key in { "En", "Error", "error", "Notice", "message", "code", "Code" } do
		if type(t[key]) == "string" and t[key] ~= "" then
			return t[key]
		end
	end
	return nil
end

-- [80_brain.luau]
--[[ What to buy, where to stand, when to reset. Everything the farm could do next has one shape, { id, cost, gain, rate, slow }:
	         something to buy                             a place to stand at
	cost     price                                        amount still missing there (nil = no end, it always pays)
	gain     income a second it adds, by the formula      worth of being done there (nil = 1)
	rate     income a second of the money it costs        amount a second that comes in there, measured (nil = nobody knows yet)
	slow     promise / what really came in (nil = 1)      time over all / time at full speed: a place that runs dry is slow, not dead (nil = 1)
	One list = one kind of money, plain numbers. Beyond 1e300: divide by the income (Logic.inSeconds) and give rate = 1 ]]
Logic.PLAN = {
	most = 86400, -- what pays back later than this waits until nothing better is left. No hard limit: with one of 4 h Realty Empire grew x1.15 in 6 h, without x2.64 (calc)
	stay = 30, -- seconds a place is kept at least. Live without it: 229 changes of place in 120 s
	factor = 2, -- and then only left for one that is done in half the time
	travel = 3, -- seconds a change of place costs
	look = 10, -- a place nobody has measured is tried when the best known one needs more than so many stays
}
function Logic.inSeconds(lgAmount, lgRate) -- log10 amount and income -> the amount in seconds of income
	return lgAmount == -math.huge and 0 or 10 ^ math.clamp(lgAmount - lgRate, -300, 300)
end
-- Seconds until `need` is held. An income that grows gets there much sooner than need / rate says: grow = growth of the income a second
-- (0.01 = 1 %), seen = seconds it has grown like that. It is trusted for as long again, not longer
function Logic.eta(have, need, rate, grow, seen)
	if have >= need then
		return 0
	elseif rate == nil or not (rate > 0) then
		return math.huge
	end
	local t = (need - have) / rate
	if grow and grow > 1e-9 and t < math.huge then
		local quick, last = math.log(1 + grow * t) / grow, seen or math.huge
		if quick <= last then
			return quick
		end
		local up = math.exp(math.min(grow * last, 300))
		return last + (t - (up - 1) / grow) / up
	end
	return t
end
-- seconds until a buy has earned its price, with what it really brings, not with what it promises
function Logic.payback(c)
	return c.gain > 0 and math.max(0, c.cost) * (c.slow or 1) / c.gain or math.huge
end
--[[ The next buy. have = money that may be spent, o = { goal = amount saved for anyway (the price of the reset), rate = income for it,
	till = seconds until another reset takes this money, most = payback from which on a buy waits for better ones }
	The smallest (seconds until it can be paid + payback) wins, affordable or not. So nothing small that pays back late keeps the big one away,
	and whatever pays back before the big one can be paid still goes first: it brings that day closer. The same holds for the goal:
	a buy that has not paid back by then only delays it, or is wiped by it.
	Money that lies there earns nothing: when all that is left pays back later than `most`, it is bought all the same.
	returns buy or nil, why ("buy", "save", "goal", "none"), what is saved for, seconds until then, the best one that was refused (for the text) ]]
function Logic.nextBuy(list, have, o)
	o = o or {}
	local goalIn = math.min(o.goal and Logic.eta(have, o.goal, o.rate) or math.huge, o.till or math.huge)
	local best, score, wait, slow = nil, math.huge, math.huge, false
	local skip, skipScore = nil, math.huge
	for _, c in list do
		local back, w = Logic.payback(c), Logic.eta(have, c.cost, c.rate)
		local long = back > (o.most or Logic.PLAN.most)
		if w + back < goalIn then
			if best == nil or slow and not long or slow == long and w + back < score then
				best, score, wait, slow = c, w + back, w, long
			end
		elseif back < math.huge and (skip == nil or w + back < skipScore or w + back == skipScore and c.cost < skip.cost) then
			skip, skipScore = c, w + back
		end
	end
	if best and wait <= 0 then
		return best, "buy", nil, 0, nil
	elseif best then
		return nil, "save", best, wait, nil
	elseif goalIn < math.huge then
		return nil, "goal", nil, goalIn, skip
	end
	return nil, "none", skip, skip and Logic.eta(have, skip.cost, skip.rate) or math.huge, skip -- no income: say at least what comes next
end
-- Several resets paid with the same money, all of them worth it: list = { { mult, regain, eta = seconds until it can be paid }, ... }
-- The most growth a second wins, the waiting and the climb included. One without mult was decided by its section and goes first. returns the index
function Logic.pickReset(list)
	local at, best = 0, -1
	for i, r in list do
		local score = r.mult and math.log(r.mult) / math.max((r.regain or 0) + r.eta, 1) or 1e9 / (1 + r.eta)
		if score > best then
			at, best = i, score
		end
	end
	return at
end
-- The plan of one money in words. When nothing is bought it names the true reason: "no income" for a payback of 25 hours sent us looking in the wrong place
function Logic.planText(p)
	local function name(c)
		return tostring(c.label or c.id)
	end
	local s = p.skip
	if p.buy then
		local back = Logic.payback(p.buy)
		return name(p.buy) .. " now" .. (back > Logic.PLAN.most and ", pays back only in " .. Logic.clock(back) or "")
	elseif p.why == "premium" then
		return "never spent, it is sold for Robux"
	elseif p.why == "reset" then
		return "waiting for the game's reset"
	elseif p.why == "save" then
		return ("saving for %s, %s"):format(name(p.target), Logic.clock(p.wait))
	elseif s == nil then
		return p.left > 0 and "what is left brings nothing" or p.why == "goal" and "nothing left before the reset" or "nothing left"
	elseif p.why == "goal" and p.skipIn < math.huge then
		return ("%s pays back only in %s, the reset comes %s"):format(name(s), Logic.clock(p.skipIn), p.wait > 0 and "in " .. Logic.clock(p.wait) or "now")
	elseif s.late then
		return ("saving for %s took too long, trying again later"):format(name(s))
	end
	return s.rate == nil and "waiting for the money for " .. name(s) or "no income for " .. name(s)
end
--[[ Is a reset worth it now? s = { mult = income after it / income now (both with everything bought back), regain = seconds until the income is back
	where it is now, left = seconds the better income gets used (end of play, a bigger reset that wipes it; nil = no end),
	idle = true when the money buys nothing any more, later = { { mult, wait } } = what the reset gives when it waits so many seconds, for a gain that grows }
	Nothing comes in for `regain` seconds, then mult times as much: even after regain * mult / (mult - 1).
	A growing gain: the cycle with the most growth a second wins, ln(mult) / (regain + wait). Too early wastes the climbs, too late the time.
	returns yes, seconds until it has paid, why ("worth it", "no gain", "too early", "wait"), seconds to wait ]]
function Logic.resetWorth(s)
	if not (s.mult > 1) then
		return false, math.huge, "no gain", nil
	end
	local even = s.regain * s.mult / (s.mult - 1)
	if even > (s.left or math.huge) and not s.idle then
		return false, even, "too early", nil
	end
	local pace, wait = math.log(s.mult) / math.max(s.regain, 1), nil
	for _, l in s.later or {} do
		local p = math.log(l.mult) / math.max(s.regain + l.wait, 1)
		if p > pace then
			pace, wait = p, l.wait
		end
	end
	if wait then
		return false, even, "wait", wait
	end
	return true, even, "worth it", nil
end
-- how good a place is. With an end: worth / seconds until done, the way there included. Without: worth a second over one stay
local function standScore(c, travel, stay)
	if c.rate == nil then
		return nil, math.huge
	elseif c.rate <= 0 then
		return 0, math.huge
	elseif c.cost == nil then
		return (c.gain or 1) * c.rate / (c.slow or 1) * stay / (stay + travel), math.huge
	end
	local secs = c.cost * (c.slow or 1) / c.rate
	return (c.gain or 1) / math.max(secs + travel, 0.1), secs
end
--[[ One character, one place at a time. list = the places that are open, cur = where we stand, stood = seconds there, o = { stay, factor, travel }.
	Real times count, slow phases and the way included. A place is kept for `stay` seconds even when nothing comes in for a moment, and after that
	left only for one that is `factor` times as good. Done (cost <= 0) or closed (not in the list) = left at once.
	A place without a rate is tried once. The caller must write down rate = 0 when a stay brought nothing, or it is tried for ever.
	returns id (nil = nowhere), why, seconds until done there ]]
function Logic.pickStand(list, cur, stood, o)
	o = o or {}
	local stay, travel = o.stay or Logic.PLAN.stay, o.travel or Logic.PLAN.travel
	local best, bestScore, bestSecs, now, nowScore, nowSecs, new = nil, 0, math.huge, nil, 0, math.huge, nil
	for _, c in list do
		if c.cost == nil or c.cost > 0 then
			local score, secs = standScore(c, c.id == cur and 0 or travel, stay)
			if c.id == cur then
				now, nowScore, nowSecs = c, score or 0, secs
			elseif score == nil then
				new = new or c
			end
			if score and score > bestScore then
				best, bestScore, bestSecs = c, score, secs
			end
		end
	end
	if now and stood < stay then
		return now.id, now.rate == nil and "measuring" or "minimum stay", nowSecs
	elseif new and (best == nil or bestSecs > stay * Logic.PLAN.look) then
		return new.id, "measuring", math.huge
	elseif now and nowScore > 0 and bestScore < nowScore * (o.factor or Logic.PLAN.factor) then
		return now.id, "still the best", nowSecs
	elseif best then
		return best.id, best.id == cur and "still the best" or "better place", bestSecs
	end
	return nil, "nothing to do", math.huge
end

-- [90_report.luau]
do
	-- "how path [wanted value]", alternatives split by "|". In the path {1} is the first argument, {name} is a field of the first argument.
	-- how: up / down = the amount grows / shrinks, is = becomes the wanted value, count = more entries, change = anything else.
	-- -> list of { how, path = { parts }, want }, nil when there is nothing to watch
	function Logic.repWatch(text, args)
		if type(text) ~= "string" or text == "-" or text == "" then
			return nil
		end
		local function fill(s)
			return (string.gsub(s, "{(%w*)}", function(name)
				local i, first = tonumber(name), args[1]
				if name == "" or i then
					return tostring(args[i or 1])
				end
				return tostring(type(first) == "table" and first[name] or nil)
			end))
		end
		local out = {}
		for _, one in string.split(text, "|") do
			local words = string.split(one, " ")
			local path = {}
			for _, part in string.split(words[2] or "", "/") do
				table.insert(path, fill(part))
			end
			table.insert(out, { how = words[1], path = path, want = words[3] and fill(words[3]) or nil })
		end
		return out
	end
	function Logic.repChanged(w, before, after)
		if w.how == "up" or w.how == "count" then
			return after > before
		elseif w.how == "down" then
			return after < before
		elseif w.how == "is" then
			return tostring(after) == w.want
		end
		return after ~= before
	end
	function Logic.repCount(v) -- entries that are true, a text or not zero, also in nested tables
		if type(v) ~= "table" then
			return (v and v ~= 0) and 1 or 0
		end
		local n = 0
		for _, x in v do
			n += Logic.repCount(x)
		end
		return n
	end
	function Logic.repPayload(args) -- { "Speed", { max = true } } -> "Speed max=true"
		local out = {}
		for i = 1, args.n or #args do
			local a = args[i]
			if type(a) == "table" then
				local fields = {}
				for k, v in a do
					if v ~= false then
						table.insert(fields, tostring(k) .. "=" .. tostring(v))
					end
				end
				table.sort(fields)
				table.insert(out, table.concat(fields, " "))
			elseif a ~= nil then
				table.insert(out, tostring(a))
			end
		end
		return string.sub(table.concat(out, " "), 1, 120)
	end
	-- did it take its price? log10 of: money before, money right after, the price
	function Logic.repCharged(before, low, price)
		if before == -math.huge or price == -math.huge or before == math.huge or price == math.huge then
			return "unknown"
		end
		local share, left = math.min(1, 10 ^ (price - before)), 10 ^ (low - before)
		if share < 0.02 then
			return "unknown" -- too small to see
		elseif left <= 1 - share * 0.5 then
			return "yes"
		end
		return left >= 1 - share * 0.1 and "no" or "unknown"
	end
	-- yes = stays with a second gain, no = stays where the price was in hand for 5 s after the first gain and nothing came
	function Logic.repRepeats(yes, no)
		if yes > 0 then
			return no > 0 and ("yes in %d stays, no in %d"):format(yes, no) or ("yes (%d stays)"):format(yes)
		end
		return no > 0 and ("no (%d stays)"):format(no) or "unknown"
	end
	function Logic.repWrap(head, items, width) -- texts joined to lines of about `width` characters, the first one starts with `head`
		local out, line = {}, head
		for i, s in items do
			local piece = s .. (i < #items and "," or "")
			if #line + #piece + 1 > width and line ~= head then
				table.insert(out, line)
				line = "     " .. piece
			else
				line ..= " " .. piece
			end
		end
		table.insert(out, line)
		return out
	end
	function Logic.repTake(lines, max) -- the first `max` lines, the last of them says how many are missing
		if #lines <= max then
			return lines
		end
		local out = table.move(lines, 1, max - 1, 1, {})
		table.insert(out, ("  ... %d more lines"):format(#lines - max + 1))
		return out
	end
	function Logic.repClean(text, names) -- server message without markup, player names and long numbers
		text = string.gsub(text, "<[^>]*>", "")
		for _, name in names do
			if #name > 0 then
				text = string.gsub(text, (string.gsub(name, "%p", "%%%0")), "(player)")
			end
		end
		text = string.gsub(text, "@[%w_]+", "(player)")
		text = string.gsub(text, "%d%d%d%d%d%d%d+", "(number)")
		return string.sub((string.gsub(text, "%s+", " ")), 1, 90)
	end
	-- growth ---------------------------------------------------------------------------------
	-- samples = { { t, lg } }, oldest first, about `window` seconds. Starts over when more than 90% is gone: a reset must not count as a loss
	function Logic.repSample(samples, t, lg, window)
		local last = samples[#samples]
		if lg == -math.huge or (last and (lg < last.lg - 1 or t - last.t > window / 2)) then
			table.clear(samples)
		end
		if lg ~= -math.huge then
			table.insert(samples, { t = t, lg = lg })
		end
		while samples[2] and samples[2].t <= t - window do
			table.remove(samples, 1)
		end
	end
	-- log10 of the gain per minute, decades (x10) per minute; nil = too short to tell
	function Logic.repPace(samples, least): (number?, number?)
		local a, b = samples[1], samples[#samples]
		if not a or b.t - a.t < least then
			return nil, nil
		end
		return Logic.lgSub(b.lg, a.lg) + math.log10(60 / (b.t - a.t)), (b.lg - a.lg) / (b.t - a.t) * 60
	end
	function Logic.repPaceText(gain, decades)
		if not gain then
			return "measuring"
		elseif gain == -math.huge then
			return decades < -0.0005 and "falling" or "not growing"
		end
		local text = "+" .. Logic.fmtLg(gain) .. " a minute"
		return decades >= 0.01 and text .. ", x10 every " .. Logic.clock(60 / decades) or text
	end
	-- seconds until `have` (log10) is `need`: the smaller one of steady and of growing income. nil = unknown
	function Logic.repLeft(have, need, gain, decades): number?
		if have >= need then
			return 0
		elseif not gain or gain == -math.huge then
			return nil
		end
		local steady = 60 * 10 ^ math.min(12, Logic.lgSub(need, have) - gain)
		local growing = decades > 0.01 and (need - have) / decades * 60 or math.huge
		return math.min(steady, growing)
	end

	-- time line ------------------------------------------------------------------------------
	-- a mark as the time line wants it: a number (cut to its step) or { [name] = 0 or 1 }
	function Logic.repMark(v, step)
		if type(v) == "table" then
			local out = {}
			for name, x in v do
				out[tostring(name)] = (x == true or (type(x) == "number" and x > 0)) and 1 or 0
			end
			return out
		elseif type(v) == "boolean" then
			return v and 1 or 0
		end
		v = tonumber(v) or 0
		step = step or 1
		return v == v and v < 1e15 and math.floor(v / step + 1e-9) * step or 0
	end
	-- snap = { run = n, clock = "04:30:32", marks = { [name] = Logic.repMark } }, order = { { name, step } }.
	-- line = { last, start, runs = { { run, at, seen, items = { [mark] = { text } } } } }: one block per run, each milestone once per block
	function Logic.repTimeline(line, t, snap, order)
		local last = line.last
		line.last = snap
		if not last then
			line.start = snap
			line.runs = { { run = snap.run, at = t, clock = snap.clock, seen = {}, items = {} } }
			return
		end
		if snap.run > last.run then
			table.insert(line.runs, { run = snap.run, at = t, clock = snap.clock, seen = {}, items = {} })
			if #line.runs > 30 then -- a night of quick resets
				table.remove(line.runs, 1)
			end
		end
		local run = line.runs[#line.runs]
		local function add(cat, name)
			local list = run.items[cat] or {}
			run.items[cat] = list
			if not run.seen[cat .. " " .. name] and #list < 40 then
				run.seen[cat .. " " .. name] = true
				table.insert(list, name .. " " .. Logic.clock(t))
			end
		end
		for _, m in order do
			local new, old = snap.marks[m.name], last.marks[m.name]
			if type(new) == "number" then
				local step = m.step or 1
				for n = math.max((type(old) == "number" and old or 0) + step, new - 40 * step), new, step do
					add(m.name, tostring(n))
				end
			elseif type(new) == "table" then
				local names = {}
				for name, v in new do
					if v > (type(old) == "table" and old[name] or 0) then
						table.insert(names, name)
					end
				end
				table.sort(names)
				for _, name in names do
					add(m.name, name)
				end
			end
		end
	end
	function Logic.repTimelineText(line, order, runName, width)
		local out = {}
		if not line.start then
			return out
		end
		local first = { ("%s %d"):format(runName, line.start.run) }
		for _, m in order do
			local v = line.start.marks[m.name]
			if type(v) == "table" then
				local names = {}
				for name, n in v do
					if n > 0 then
						table.insert(names, name)
					end
				end
				table.sort(names)
				v = #names > 0 and table.concat(names, " ") or "none"
			end
			table.insert(first, m.name .. " " .. tostring(v))
		end
		for _, l in Logic.repWrap("  at the start:", first, width) do
			table.insert(out, l)
		end
		for _, run in line.runs do
			table.insert(out, ("  %s %d from %s"):format(runName, run.run, Logic.clock(run.at)) .. (run.clock and " (" .. run.clock .. ")" or ""))
			for _, m in order do
				if run.items[m.name] then
					for _, l in Logic.repWrap("    " .. m.name .. ":", run.items[m.name], width) do
						table.insert(out, l)
					end
				end
			end
		end
		return out
	end

	-- history --------------------------------------------------------------------------------
	-- one line per milestone, kept over restarts: "2026-12-23 04:30:32 | rebirth 4 | Speed 20 + zone Desert | Cash 1.04e340"
	function Logic.repHistoryLine(date, runName, run, what, money)
		return ("%s | %s %d | %s | %s"):format(date, runName, run, what, money)
	end
	-- what the lines at the end of the file already say about this run: { run, seen = { ["Speed 20"] = true }, best = { Speed = 20 } }
	function Logic.repKnown(text, run)
		local known = { run = run, seen = {}, best = {} }
		local lines = string.split(text, "\n")
		for i = #lines, 1, -1 do
			local cells = string.split(lines[i], " | ")
			local n = cells[4] and tonumber(string.match(cells[2], " (%d+)$"))
			if n and n ~= run then
				break
			elseif n then
				for _, one in string.split(cells[3], " + ") do
					known.seen[one] = true
					local name, best = string.match(one, "^(.+) (%d+)$")
					if name then
						known.best[name] = math.max(known.best[name] or 0, tonumber(best) or 0)
					end
				end
			end
		end
		return known
	end
	-- what is new between two looks. A milestone counts once per run: many games give levels and zones back after each reset
	function Logic.repNews(last, snap, known, order, runName)
		local news = {}
		if snap.run ~= known.run then
			known.run, known.seen, known.best = snap.run, {}, {}
			if snap.run > last.run then
				table.insert(news, ("%s %d"):format(runName, snap.run))
			end
		end
		for _, m in order do
			local new, old = snap.marks[m.name], last.marks[m.name]
			if type(new) == "number" then
				local best = known.best[m.name] or 0
				if new > best then
					if new > (type(old) == "number" and old or 0) or snap.run > last.run then
						table.insert(news, ("%s %d"):format(m.name, new))
					end
					known.best[m.name] = new
				end
			elseif type(new) == "table" then
				local names = {}
				for name, v in new do
					if v > (type(old) == "table" and old[name] or 0) then
						table.insert(names, m.name .. " " .. name)
					end
				end
				table.sort(names)
				for _, what in names do
					if not known.seen[what] then
						known.seen[what] = true
						table.insert(news, what)
					end
				end
			end
		end
		return news
	end
	function Logic.repAppend(text, line, max) -- the file text with one more line, only the last `max` lines
		local lines = {}
		for _, l in string.split(text, "\n") do
			l = string.gsub(l, "\r$", "")
			if l ~= "" then
				table.insert(lines, l)
			end
		end
		table.insert(lines, line)
		return table.concat(lines, "\n", math.max(1, #lines - max + 1)) .. "\n"
	end

	-- which waiting request does a server message belong to? waiting = { { key, label, said } }, oldest first.
	-- A text with one of the words goes to that request only, any other text only when a single kind is waiting. nil = nobody knows
	function Logic.repAddressee(text, waiting, words)
		local keys, named = {}, false
		for word, key in words do
			if string.find(text, "%f[%a]" .. word .. "%f[%A]") then
				keys[key], named = true, true
			end
		end
		local first, label = nil, nil
		for _, note in waiting do
			if not named or keys[note.key] then
				if label and label ~= note.label then
					return nil
				end
				label = note.label
				first = first or (not note.said and note or nil)
			end
		end
		return first
	end

	-- { stats = { cash = 5 } } -> { ["stats/cash"] = 5 }. Only what JSON can carry: no functions, instances, nan or inf.
	-- plain(t) -> text for a big-number object, nil for an ordinary table
	function Logic.repFlat(source, plain)
		local out, n, seen = {}, 0, {}
		local function walk(v, path, deep)
			local kind = type(v)
			if kind == "table" then
				local big = plain and path ~= "" and plain(v)
				if big ~= nil and big ~= false then
					out[path] = big
					n += 1
				elseif deep <= 8 and not seen[v] then
					seen[v] = true -- on the way down only: the same table may stand in two places
					for k, x in v do
						walk(x, path == "" and tostring(k) or path .. "/" .. tostring(k), deep + 1)
					end
					seen[v] = nil
				end
			elseif kind == "string" or kind == "boolean" or (kind == "number" and v == v and math.abs(v) ~= math.huge) then
				out[path] = v
				n += 1
			end
		end
		walk(source, "", 0)
		return out, n
	end
end

-- [91_player.luau]
do
	-- one entry of Ctx.PLACES in any of its spellings -> { id, title, card, at, pad, lock, exact, far }, or nil and what is wrong with it
	function Logic.placeRead(p): (any, string?)
		if type(p) ~= "table" then
			return nil, "not a table"
		end
		local title, at = p.title or p[1], p.at or p.position or p[2]
		if type(title) ~= "string" or title == "" then
			return nil, "no title"
		elseif at == nil and p.pad == nil then
			return nil, title .. " has no position"
		end
		local card = p.card or "Places"
		return { id = card .. "/" .. title, title = title, card = card, at = at, pad = p.pad, lock = p.lock, exact = p.exact == true, far = p.far }, nil
	end
	function Logic.placeWait(s) -- "60 s", "2m30s"
		s = math.max(0, math.ceil(s))
		return s < 120 and s .. " s" or ("%dm%02ds"):format(s // 60, s % 60)
	end
	-- the player's own place as text for the settings file: "x y z"
	function Logic.spotText(x, y, z)
		return ("%.1f %.1f %.1f"):format(x, y, z)
	end
	function Logic.spotRead(text): (number?, number?, number?)
		local a, b, c = string.match(tostring(text or ""), "^(%-?%d+%.?%d*) (%-?%d+%.?%d*) (%-?%d+%.?%d*)$")
		local x, y, z = tonumber(a), tonumber(b), tonumber(c)
		if x and y and z and math.max(math.abs(x), math.abs(y), math.abs(z)) < 1e5 then
			return x, y, z
		end
		return nil, nil, nil
	end
	-- the other key setting that uses the same key right now, or nil. options = Ctx.options, cfg = Ctx.CFG
	function Logic.keyTwin(key, options, cfg): any
		local name = cfg[key]
		for _, o in options do
			if o.kind == "key" and o.key ~= key and name ~= nil and name ~= "" and cfg[o.key] == name and not (o.needs and cfg[o.needs] ~= true) then
				return o
			end
		end
		return nil
	end
end

-- [92_visuals.luau]
-- does this input come from the player? The anti AFK of the farm presses F15, or as a fallback the right mouse button at 0, 0
function Logic.visReal(key, kind, x, y)
	if key == "F15" or kind == "Focus" or kind == "None" then
		return false
	end
	if string.sub(tostring(kind), 1, 5) == "Mouse" and x == 0 and y == 0 then
		return false
	end
	return true
end
-- does it end the black screen? Moving the mouse over the window does not, a click, a tap or a key does
function Logic.visWakes(key, kind, x, y)
	return Logic.visReal(key, kind, x, y) and (kind == "MouseButton1" or kind == "Touch" or kind == "Keyboard" or string.sub(tostring(kind), 1, 7) == "Gamepad")
end
-- the FPS limit to set now, nil = the one the player had before
function Logic.visCap(limit, black, blackLimit)
	return black and tonumber(blackLimit) or tonumber(limit)
end
function Logic.visMeter(fps, ping)
	return (fps and ("%d FPS"):format(math.floor(fps + 0.5)) or "- FPS") .. "   " .. (ping and ("%d ms"):format(math.floor(ping + 0.5)) or "- ms")
end
function Logic.visTime(s)
	s = math.max(0, math.floor(s))
	return s >= 3600 and ("%dh%02dm"):format(s // 3600, s % 3600 // 60) or s >= 60 and ("%dm%02ds"):format(s // 60, s % 60) or s .. "s"
end
-- everything "Set up for AFK" switches on
Logic.VIS_AFK = { "VisLow", "VisNoEffects", "VisNoPlayers", "VisMute", "VisBlack" }

-- [93_looks.luau]
Logic.LOOK_COLORS = { "Blue", "Green", "Yellow", "Orange", "Red", "Pink", "Purple", "White", "Rainbow" }
-- what each picture does at full strength: colour strength, contrast, brightness and the tint
Logic.LOOKS = {
	Vivid = { 0.6, 0.2, 0, { 255, 255, 255 } },
	Warm = { 0.1, 0.05, 0, { 255, 222, 180 } },
	Cold = { 0, 0.05, 0, { 185, 215, 255 } },
	Cinema = { -0.3, 0.3, 0, { 255, 240, 220 } },
	["Black and white"] = { -1, 0.15, 0, { 255, 255, 255 } },
	["Night vision"] = { -0.8, 0.25, 0.25, { 120, 255, 140 } },
}
-- the picture at a strength of 0 to 100 % plus the player's own brightness of -50 to 50 %
function Logic.lookMix(name, power, gain)
	local x = Logic.LOOKS[name]
	local s = x and power / 100 or 0
	local o = { sat = 0, con = 0, bright = gain / 100, tint = { 255, 255, 255 } }
	if x then
		o.sat, o.con, o.bright = x[1] * s, x[2] * s, x[3] * s + gain / 100
		for i = 1, 3 do
			o.tint[i] = math.floor(255 + (x[4][i] - 255) * s + 0.5)
		end
	end
	return o
end
-- the frames of a crosshair: x, y from the middle, width, height
function Logic.lookCross(style, size)
	local thick = math.max(2, math.floor(size / 10))
	if style == "Dot" then
		local d = math.max(4, math.floor(size / 4))
		return { { 0, 0, d, d } }
	elseif style == "Cross" then
		return { { 0, 0, size, thick }, { 0, 0, thick, size } }
	end
	local arm = math.floor(size * 0.35)
	local off = (size - arm) / 2
	local o = { { -off, 0, arm, thick }, { off, 0, arm, thick }, { 0, -off, thick, arm }, { 0, off, thick, arm } }
	if style == "Gap and dot" then
		table.insert(o, { 0, 0, thick + 1, thick + 1 })
	end
	return o
end
-- seen from above: how far a point is to the right and ahead of somebody who looks along lookX, lookZ
function Logic.espTurn(lookX, lookZ, dx, dz)
	local n = math.sqrt(lookX * lookX + lookZ * lookZ)
	local fx, fz = 0, -1 -- straight down or up: north
	if n > 1e-3 then
		fx, fz = lookX / n, lookZ / n
	end
	return dx * -fz + dz * fx, dx * fx + dz * fz
end
-- a dot on the radar from its middle, up = ahead. Further away than the reach: on the rim, and true
function Logic.espRadar(side, ahead, reach, radius)
	local x, y = side / reach * radius, -ahead / reach * radius
	local n = math.sqrt(x * x + y * y)
	if n > radius then
		return x / n * radius, y / n * radius, true
	end
	return x, y, false
end
-- an arrow near the edge of the screen: x, y and its turn, 0 = up
function Logic.espArrow(side, ahead, w, h)
	local n = math.sqrt(side * side + ahead * ahead)
	local x, y = 0, 1 -- right on top of us: behind
	if n > 1e-3 then
		x, y = side / n, -ahead / n
	end
	return w / 2 + x * w * 0.42, h / 2 + y * h * 0.38, math.deg(math.atan2(y, x)) + 90
end
-- "Best Rarity 61, Runes 388T" from the game's own board, the main number first
function Logic.espStats(list, most)
	local o = {}
	for _, first in { true, false } do
		for _, x in list do
			if (x.main == true) == first and #o < most then
				local v = x.value
				if type(v) == "number" then
					v = v >= 1e4 and Logic.fmtLg(math.log10(v)) or tostring(math.floor(v * 100 + 0.5) / 100)
				end
				table.insert(o, x.name .. " " .. tostring(v))
			end
		end
	end
	return table.concat(o, ", ")
end
Logic.ESP_COLORS = { "Blue", "Green", "Yellow", "Orange", "Red", "Pink", "Purple", "White", "Rainbow", "By distance" }
Logic.ESP_BONES = {
	R15 = { { "Head", "UpperTorso" }, { "UpperTorso", "LowerTorso" }, { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" }, { "UpperTorso", "RightUpperArm" },
		{ "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" }, { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" }, { "LowerTorso", "RightUpperLeg" },
		{ "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" } },
	R6 = { { "Head", "Torso" }, { "Torso", "Left Arm" }, { "Torso", "Right Arm" }, { "Torso", "Left Leg" }, { "Torso", "Right Leg" } },
}
-- the next name after this one in a sorted list, round and round. nil = nobody there
function Logic.lookNext(names, now)
	local i = table.find(names, now)
	return names[(i or 0) % math.max(#names, 1) + 1]
end

-- [93_server.luau]
-- waits: seconds before the 1st, 2nd ... rejoin of an hour. A server that is down or keeps throwing the player out is asked less and less often
Logic.SERVER = { waits = { 10, 20, 40, 80, 160 }, span = 3600, gap = 5, queue = 20 }
do
	-- lost connections that must not be answered with a rejoin: the player left or plays on another device, screen time is over, moderation, a client that Roblox
	-- found odd (268), an outdated client, a private server without access (numbers of Enum.ConnectionError)
	local STAY = { [264] = true, [265] = true, [268] = true, [270] = true, [273] = true, [280] = true, [281] = true, [282] = true, [285] = true, [286] = true, [287] = true,
		[291] = true, [292] = true, [294] = true, [295] = true }
	-- what Roblox's error window means. "kick" = the connection is gone, joining again makes sense; "stay" = gone, but leave it alone;
	-- nil = still connected (a teleport that failed opens the same window). linked = the client still has its connection object,
	-- kicks = how often the game itself threw the player out within the last hour, before this: the second time it means it
	function Logic.dropKind(code, linked, kicks)
		if type(code) == "number" then
			if STAY[code] or (code >= 304 and code <= 321) or (code == 267 and (kicks or 0) > 0) then
				return "stay"
			elseif (code >= 256 and code < 512) or (code >= 1024 and code < 1280) then
				return "kick"
			end
		end
		return linked == false and "kick" or nil
	end
	-- the times of the last hour, oldest first
	function Logic.lastHour(list, now)
		local out = {}
		for _, t in type(list) == "table" and list or {} do
			t = tonumber(t)
			if t and t <= now and now - t < Logic.SERVER.span then
				table.insert(out, t)
			end
		end
		table.sort(out)
		return out
	end
	-- list = "data" of Roblox's public server list. how = "small": fewest players first, only servers that end up emptier than this one;
	-- "other": any server with room, in random order. random(n) -> 1..n
	function Logic.pickServers(list, jobId, here, how, random)
		local out = {}
		for _, s in type(list) == "table" and list or {} do
			if type(s) == "table" and type(s.id) == "string" and s.id ~= jobId then
				local playing, most = tonumber(s.playing), tonumber(s.maxPlayers)
				if playing and most and playing >= 1 and playing < most and (how ~= "small" or playing + 1 < here) then
					table.insert(out, { id = s.id, playing = playing })
				end
			end
		end
		if how == "small" then
			table.sort(out, function(a, b)
				if a.playing ~= b.playing then
					return a.playing < b.playing
				end
				return a.id < b.id
			end)
		else
			for i = #out, 2, -1 do
				local j = random(i)
				out[i], out[j] = out[j], out[i]
			end
		end
		return out
	end

	-- Discord ------------------------------------------------------------------------------
	Logic.HOOK_MASK = "discord.com/********"
	-- text typed into the address field -> "keep" (the mask, nothing new), "clear", "bad", or "set" and the clean address
	function Logic.hookInput(text)
		text = string.match(tostring(text), "^%s*(.-)%s*$") or ""
		if text == Logic.HOOK_MASK then
			return "keep"
		end
		local at = string.find(text, Logic.HOOK_MASK, 1, true) -- typed behind or in front of the mask
		if at then
			text = string.sub(text, 1, at - 1) .. string.sub(text, at + #Logic.HOOK_MASK)
		end
		if text == "" then
			return "clear"
		end
		for _, start in { "https://discord.com/api/webhooks/", "https://discordapp.com/api/webhooks/" } do
			if string.sub(text, 1, #start) == start and string.match(string.sub(text, #start + 1), "^%d+/[%w_%-]+$") then
				return "set", text
			end
		end
		return "bad"
	end
	-- with the version in the address the waiting time of a 429 is always in seconds
	function Logic.hookTarget(address)
		return (string.gsub(address, "/api/webhooks/", "/api/v10/webhooks/", 1))
	end
	-- seconds Discord asks to wait after a 429. body = its decoded answer or nil
	function Logic.retryAfter(body, headers)
		local s = type(body) == "table" and tonumber(body.retry_after) or nil
		if not s then
			for k, v in type(headers) == "table" and headers or {} do
				if string.lower(tostring(k)) == "retry-after" then
					s = tonumber(v)
				end
			end
		end
		if not s or s ~= s then
			return 30
		end
		return math.clamp(s, 1, 3600)
	end
	function Logic.capital(text)
		text = tostring(text)
		return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
	end
	-- What is new since the best values so far. best and now = { [mark] = number or { [name] = number } }, marks = Ctx.REPORT.marks.
	-- A reset takes levels and zones away: getting them back is no news. A value seen for the first time is no news either
	function Logic.serverNews(best, now, marks)
		local out = {}
		local function add(m, value, name)
			local kind = m.record and "record" or m.run and "run" or "step"
			local text = nil
			if m.say then
				text = m.say(name or value, value)
			elseif name then
				text = m.record and ("New record: %s %s"):format(name, tostring(value)) or ("%s: %s"):format(Logic.capital(m.name), name)
			else
				text = m.record and ("New record: %s %s"):format(m.name, tostring(value)) or ("%s %s reached"):format(Logic.capital(m.name), tostring(value))
			end
			table.insert(out, { kind = kind, text = text })
		end
		for _, m in marks do
			local v, old = now[m.name], best[m.name]
			if type(v) == "number" then
				if type(old) == "number" and v > old then
					add(m, v, nil)
				end
				best[m.name] = math.max(type(old) == "number" and old or v, v)
			elseif type(v) == "table" then
				local names, first = {}, type(old) ~= "table"
				old = first and {} or old
				best[m.name] = old
				for name, x in v do
					if not first and x > (old[name] or 0) and (old[name] or not m.record) then
						table.insert(names, name)
					end
					old[name] = math.max(old[name] or x, x)
				end
				table.sort(names)
				for _, name in names do
					add(m, v[name], name)
				end
			end
		end
		return out
	end
	local COLORS = { run = 0xE8B84A, step = 0x5B8DEF, record = 0x4CB782, problem = 0xE5604D, report = 0x8A93A6, test = 0x8A93A6 }
	-- the message for one or more events. s = { name = who sends, facts = "Rebirth 3, Cash 1.5M", goal (text or nil), running (text or nil) }
	function Logic.hookBody(events, s)
		local lines, kind = {}, events[1].kind
		for _, e in events do
			table.insert(lines, "**" .. e.text .. "**")
			if e.more then
				table.insert(lines, e.more)
			end
			if e.kind == "problem" or (e.kind == "run" and kind ~= "problem") then
				kind = e.kind
			end
		end
		table.insert(lines, "")
		if s.facts ~= "" then
			table.insert(lines, s.facts)
		end
		if s.goal and s.goal ~= "" then
			table.insert(lines, "Goal: " .. string.sub(s.goal, 1, 200))
		end
		table.insert(lines, s.running and "Running for " .. s.running or "The farm is stopped")
		return { username = s.name, embeds = { { description = table.concat(lines, "\n"), color = COLORS[kind] or COLORS.report } } }
	end
	-- takes names, ids and webhook addresses out of a text that is meant for other people
	function Logic.cleanText(text, private)
		text = string.gsub(text, "https?://[%w%.]*discord[%w%.]*/api/%S+", "(address)")
		for _, word in private do
			word = tostring(word)
			if #word >= 3 then
				local plain = string.gsub(word, "%p", "%%%0")
				text = string.gsub(text, "%f[%w_]" .. plain .. "%f[^%w_]", "(hidden)")
			end
		end
		return text
	end
end

-- [95_hub.luau]
-- the look: name -> colours as { r, g, b }. Everything else (hover, press, soft backs) is worked out in Logic.hubPalette.
-- A new theme has to pass the contrast checks of tests/test_hub.luau
Logic.HUB_THEMES = { -- to = the partner of the accent: fills run from one to the other
	{ "Kyzen", { bg = { 24, 15, 9 }, side = { 16, 10, 6 }, card = { 39, 27, 17 }, raised = { 62, 45, 30 }, line = { 76, 56, 37 }, text = { 247, 236, 216 }, soft = { 211, 191, 159 }, accent = { 246, 223, 180 }, to = { 220, 179, 119 } } },
	{ "Midnight", { bg = { 13, 15, 24 }, side = { 8, 9, 16 }, card = { 23, 26, 40 }, raised = { 38, 43, 63 }, line = { 46, 52, 76 }, text = { 238, 242, 251 }, soft = { 168, 176, 202 }, accent = { 92, 190, 255 }, to = { 92, 104, 255 } } },
	{ "Volt", { bg = { 14, 16, 14 }, side = { 8, 9, 8 }, card = { 24, 27, 24 }, raised = { 41, 46, 41 }, line = { 50, 57, 49 }, text = { 241, 245, 238 }, soft = { 174, 184, 170 }, accent = { 200, 250, 92 }, to = { 60, 214, 92 } } },
	{ "Graphite", { bg = { 18, 18, 20 }, side = { 11, 11, 12 }, card = { 28, 28, 31 }, raised = { 48, 48, 52 }, line = { 58, 58, 63 }, text = { 242, 242, 244 }, soft = { 180, 180, 186 }, accent = { 230, 232, 238 }, to = { 128, 134, 150 } } },
	{ "Crimson", { bg = { 21, 12, 16 }, side = { 13, 7, 10 }, card = { 34, 21, 27 }, raised = { 56, 36, 45 }, line = { 68, 43, 54 }, text = { 248, 239, 242 }, soft = { 204, 176, 186 }, accent = { 255, 106, 128 }, to = { 196, 62, 128 } } },
	{ "Ocean", { bg = { 9, 18, 24 }, side = { 5, 11, 16 }, card = { 16, 30, 39 }, raised = { 29, 49, 62 }, line = { 34, 58, 73 }, text = { 234, 245, 249 }, soft = { 158, 188, 202 }, accent = { 66, 220, 236 }, to = { 44, 128, 236 } } },
	{ "Forest", { bg = { 11, 18, 15 }, side = { 6, 11, 9 }, card = { 19, 30, 25 }, raised = { 34, 52, 43 }, line = { 40, 62, 51 }, text = { 236, 245, 239 }, soft = { 164, 189, 175 }, accent = { 96, 226, 146 }, to = { 30, 168, 146 } } },
	{ "Amethyst", { bg = { 18, 14, 27 }, side = { 11, 8, 17 }, card = { 29, 23, 43 }, raised = { 49, 40, 70 }, line = { 60, 49, 85 }, text = { 242, 238, 249 }, soft = { 188, 177, 211 }, accent = { 190, 146, 255 }, to = { 112, 92, 255 } } },
}
Logic.HUB_ACCENTS = { -- name, colour, its partner. "Theme" = the accent of the theme
	{ "Blue", { 126, 164, 255 }, { 84, 96, 255 } },
	{ "Teal", { 78, 216, 200 }, { 40, 136, 200 } },
	{ "Green", { 112, 220, 116 }, { 40, 168, 116 } },
	{ "Yellow", { 244, 206, 84 }, { 236, 132, 60 } },
	{ "Orange", { 250, 152, 82 }, { 236, 78, 82 } },
	{ "Red", { 250, 104, 108 }, { 188, 48, 108 } },
	{ "Pink", { 250, 130, 186 }, { 168, 84, 186 } },
	{ "Violet", { 184, 146, 255 }, { 104, 92, 255 } },
}
function Logic.uiLuminance(r, g, b)
	local function lin(c)
		return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
	end
	return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
end
function Logic.uiContrast(a, b) -- two luminances
	return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05)
end
-- theme and accent name -> every colour of the panel as { r, g, b } 0..255. Unknown names give the default look
function Logic.hubPalette(theme, accent)
	local base: any = Logic.HUB_THEMES[1][2]
	for _, t in Logic.HUB_THEMES do
		if t[1] == theme then
			base = t[2]
		end
	end
	local p: any = table.clone(base)
	for _, a in Logic.HUB_ACCENTS do
		if a[1] == accent then
			p.accent, p.to = a[2], a[3]
		end
	end
	p.good, p.warn, p.bad = { 98, 208, 142 }, { 255, 210, 96 }, { 255, 122, 122 }
	local function mix(a, b, t)
		return { math.round(a[1] + (b[1] - a[1]) * t), math.round(a[2] + (b[2] - a[2]) * t), math.round(a[3] + (b[3] - a[3]) * t) }
	end
	local dark = mix(p.side, { 0, 0, 0 }, 0.3)
	local function light(c)
		return Logic.uiLuminance(c[1] / 255, c[2] / 255, c[3] / 255)
	end
	p.onAccent = Logic.uiContrast(light(dark), light(p.accent)) >= Logic.uiContrast(1, light(p.accent)) and dark or { 255, 255, 255 }
	p.cardHover, p.cardPress = mix(p.card, p.text, 0.05), mix(p.card, p.text, 0.09) -- a row under the pointer
	p.raisedHover, p.raisedPress = mix(p.raised, p.text, 0.1), mix(p.raised, p.text, 0.03)
	p.accentHover, p.accentPress = mix(p.accent, { 255, 255, 255 }, 0.16), mix(p.accent, p.bg, 0.16)
	p.danger, p.dangerHover, p.dangerPress = mix(p.card, p.bad, 0.2), mix(p.card, p.bad, 0.32), mix(p.card, p.bad, 0.14)
	p.tint = mix(p.card, p.accent, 0.2) -- a quiet accent area: the chosen line in a list
	p.dim = mix(p.card, p.accent, 0.5) -- bars that are not finished
	p.float = mix(p.card, p.raised, 0.4) -- lists that open above everything
	p.warnBack = mix(p.bg, p.warn, 0.14)
	p.off = mix(p.raised, p.text, 0.06) -- the track of a switch that is off
	p.faint = mix(p.soft, p.card, 0.5) -- text of something that cannot be used now
	p.edge = mix(p.line, p.text, 0.22) -- the lit upper edge of a card
	p.knob = Logic.uiContrast(light(p.text), light(p.accent)) >= 1.7 and p.text or p.onAccent -- the knob of a switch that is on
	p.shift = {} -- times the accent = its partner; a gradient can only make a colour darker
	for i = 1, 3 do
		p.shift[i] = math.floor(math.min(1, p.to[i] / math.max(p.accent[i], 1)) * 255)
	end
	return p
end
-- "RightControl" -> "Right Ctrl"
function Logic.keyName(name)
	if type(name) ~= "string" or name == "" or name == "Unknown" then
		return "None"
	end
	local s = string.gsub(string.gsub(name, "Control", "Ctrl"), "(%l)(%u)", "%1 %2")
	return (string.gsub(s, "(%a)(%d)", "%1 %2"))
end
-- true when every word of the search text appears in the haystack
function Logic.uiMatch(query, haystack)
	haystack = string.lower(haystack)
	for word in string.gmatch(string.lower(query), "%S+") do
		if not string.find(haystack, word, 1, true) then
			return false
		end
	end
	return true
end
-- a list of names, or of { value, label } -> { { value, label }, ... }
function Logic.hubValues(values)
	local out = {}
	for _, v in type(values) == "table" and values or {} do
		if type(v) == "table" then
			table.insert(out, { v[1], tostring(v[2] ~= nil and v[2] or v[1]) })
		else
			table.insert(out, { v, tostring(v) })
		end
	end
	return out
end
function Logic.hubLabel(values, value) -- text of the chosen value
	for _, v in values do
		if v[1] == value then
			return v[2]
		end
	end
	return (value == nil or value == "") and "Automatic" or tostring(value)
end
function Logic.hubMulti(values, off): (string, number) -- what a "multi" shows: "All", "None" or "5 of 7 on"
	local n = 0
	for _, v in values do
		if not (type(off) == "table" and off[v[1]] == true) then
			n += 1
		end
	end
	return n == #values and "All" or n == 0 and "None" or ("%d of %d on"):format(n, #values), n
end
-- about how wide a text of the "body" style gets (px); 16/18 of it for a hint
function Logic.hubTextWidth(s)
	local w = 0
	for c in string.gmatch(tostring(s), ".") do
		w += string.find("iljtfrI.,:;'!|()", c, 1, true) and 4.9 or c == " " and 4.2 or string.find("mwMW%", c, 1, true) and 12 or string.find(c, "[%u%d]") and 9 or 8.1
	end
	return w
end
-- a live value the way the panel writes it: "opens at level 3" -> "Opens at level 3", "1.00e255" -> "1e255"
function Logic.hubSaid(v)
	local s = string.gsub(tostring(v), "(%d)%.00e(%d)", "%1e%2")
	return (string.gsub(s, "^(%l)(%l)", function(a, b)
		return string.upper(a) .. b
	end))
end
-- shares cards of these heights between two columns -> { 1, 2, 1, ... }. The columns end close to each other, and a card that comes
-- later in the list does not stand higher than an earlier one. base = what the columns hold already, gap = px between cards
function Logic.hubSplit(heights, base, gap)
	local n = #heights
	local best, cost = {}, math.huge
	for code = 0, n <= 11 and 2 ^ n - 1 or 0 do
		local tall, at, tops, wrong = { base[1], base[2] }, {}, {}, 0
		for i, h in heights do
			local c = n <= 11 and bit32.extract(code, n - i) + 1 or tall[1] <= tall[2] and 1 or 2
			at[i], tops[i] = c, tall[c]
			tall[c] += h + gap
			for k = 1, i - 1 do
				wrong += math.max(0, tops[k] - tops[i] - 8)
			end
		end
		local now = math.max(tall[1], tall[2]) + wrong * 0.25
		if now < cost - 0.01 then
			best, cost = at, now
		end
	end
	return best
end
-- a number on the grid of a slider: min, min + step, ... max
function Logic.hubSnap(v, min, max, step): number?
	local x = tonumber(v)
	if not x or x ~= x then
		return nil
	end
	step = step or 1
	x = math.clamp(min + math.floor((x - min) / step + 0.5) * step, min, max)
	return math.floor(x * 1e6 + 0.5) / 1e6
end
function Logic.hubNumber(v, unit) -- 0.5, "s" -> "0.5 s", 15, "%" -> "15%"
	local s = v == math.floor(v) and string.format("%d", v) or (string.gsub(string.format("%.2f", v), "0+$", ""))
	unit = unit or ""
	return s .. ((unit == "" or unit == "%" or unit == "x") and unit or " " .. unit)
end
Logic.HUB_VERBS = {}
for v in string.gmatch("Add Apply Buy Change Claim Clear Collect Copy Craft Create Delete Equip Export Find Forget Go Hatch Hide Import Join Leave Load Open Paste Pause Prestige Rebirth Redeem Refresh Rejoin Remove Rename Reset Respawn Restart Restore Return Roll Save Sell Send Set Show Skip Start Stop Switch Teleport Test Try Undo Unequip Unload Unlock Update Upgrade Use Visit Walk", "%a+") do
	Logic.HUB_VERBS[v] = true
end
function Logic.hubVerb(title, tab) -- the word on the button of a row
	title = tostring(title or "")
	if string.find(title, "^Set up") then
		return "Set up"
	end
	local first = string.match(title, "^%a+") or ""
	return Logic.HUB_VERBS[first] and first or tab == "Teleports" and "Go" or "Run"
end
-- the name of a game without its tags and signs: "[UPD 3] Toy Tycoon! (x2)" -> "Toy Tycoon!"
function Logic.hubName(name)
	local s = string.gsub(string.gsub(string.gsub(tostring(name or ""), "%b[]", " "), "%b()", " "), "[^ -~]", "")
	s = string.gsub(string.gsub(s, "%s+", " "), "^%s*(.-)%s*$", "%1")
	return string.find(s, "%w") and s or tostring(name or "")
end
function Logic.hubLetter(name) -- the letter of the logo
	return string.upper(string.match(Logic.hubName(name), "%w") or "S")
end

-- [96_pages.luau]
-- the texts and numbers behind the pages Home, Progress and Log
-- three digits are enough to read: 1e207, 1.38T, 12.3Qa, 123Qa
function Logic.pageAmount(lg)
	local s = Logic.fmtLg(lg)
	local whole, part, tail = string.match(s, "^(%d+)%.(%d+)(%a.*)$")
	if not whole then
		return s
	end
	part = string.gsub(string.sub(part, 1, math.max(0, 3 - #whole)), "0+$", "")
	return whole .. (part ~= "" and "." .. part or "") .. tail
end
function Logic.pageCapital(text)
	text = tostring(text)
	return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end
-- progress 0..1 from two log10 amounts, never 1 before it is met. An amount that grows by powers of ten (powers, or more than 1e30) gets the share
-- of its exponent, else its bar stays empty until the last minute; everything else is plain: 1.4T of 10T is 14%
function Logic.pageShare(haveLg, reqLg, powers)
	if type(haveLg) ~= "number" or type(reqLg) ~= "number" or haveLg ~= haveLg or reqLg ~= reqLg or math.abs(reqLg) == math.huge then
		return 0
	elseif haveLg >= reqLg then
		return 1
	end
	local share = 0
	if powers or reqLg > 30 then
		share = reqLg > 0 and math.clamp(haveLg / reqLg, 0, 1) or 0
	else
		share = 10 ^ (haveLg - reqLg)
	end
	return share == share and math.min(math.floor(share * 256 + 1e-6), 255) / 256 or 0
end
-- Is a time worth showing? points = { { t, eta } } of one goal, shown = it is on the page now. A short one is; a long one has to run down like a
-- clock. Right after a reset the estimate starts at a day and falls to minutes, because the income still doubles again and again.
function Logic.pageCalm(points, shown)
	local first, last = points[1], points[#points]
	if not last or last.eta >= 86400 * 30 then
		return false
	elseif last.eta < 1800 then
		return true
	elseif last.t - first.t < 20 then
		return shown == true
	end
	local fell = first.eta - last.eta - (last.t - first.t) -- more than the time that went by
	return fell < first.eta * (shown and 0.25 or 0.1)
end
-- the goal as texts: { big, under, name, detail, share, timed }. big = the time or the percentage, under = the word below it.
-- g = { label, key, have, req, eta, note, wall, stops, powers }, have and req as log10; text = Ctx.goal() or nil;
-- calm = false while the time is not worth showing
function Logic.pageGoal(g, text, running, calm): any
	if type(g) ~= "table" and text == "everything done" then
		return { big = "Done", under = "", name = "Everything done", detail = "", share = 1 }
	elseif type(g) ~= "table" or type(g.label) ~= "string" then
		return {
			big = running and "Running" or "Stopped",
			under = "",
			name = text and Logic.pageCapital(text) or "No goal yet",
			detail = (text or running) and "" or "Press START and the farm picks one",
			share = 0,
		}
	elseif g.note == "ready" then
		return { big = "Ready", under = "", name = g.label, detail = "Everything is met", share = 1 }
	elseif g.note then -- everything is met, only this is missing
		return { big = "Waiting", under = "", name = g.label, detail = Logic.pageCapital(g.note), share = 0.9 }
	elseif type(g.req) ~= "number" then
		return { big = running and "Running" or "Stopped", under = "", name = g.label, detail = "", share = 0 }
	end
	local function named(key)
		return Logic.pageCapital(((Logic :: any).BRAIN_NAMES and (Logic :: any).BRAIN_NAMES[key]) or key or "")
	end
	local share = Logic.pageShare(g.have, g.req, g.powers)
	local what = named(g.key)
	local out: any = {
		big = math.floor(share * 100) .. "%",
		under = "done",
		name = g.label,
		detail = ("%s%s of %s"):format(what ~= "" and what .. " " or "", Logic.pageAmount(g.have), Logic.pageAmount(g.req)),
		share = share,
	}
	local w = g.wall
	if g.stops then -- this is where the farm would go next, but the player wants it to stay
		out.detail ..= ", " .. g.stops
		return out
	elseif not running or share >= 1 then
		return out
	elseif type(w) == "table" then -- the money alone would take too long
		out.detail ..= w.key and (". %s first, %s of %s"):format(w.label or named(w.key), Logic.pageAmount(w.have), Logic.pageAmount(w.req)) or ", other boosts come first"
		return out
	end
	local known = type(g.eta) == "number"
	if known and g.eta < 86400 * 30 and calm ~= false then
		out.big, out.under, out.timed = Logic.clock(g.eta), "to go", true
	else
		out.detail ..= known and (g.eta < 86400 * 30 and ", getting faster" or ", not growing right now") or ", time not known yet"
	end
	return out
end
-- heights 0..1 for a chart from log10 values (false = no data). A flat line sits in the middle.
-- A reset wipes the money for a moment. Up to a fifth of the columns may drop off the scale, so the rest still shows how it grew; they stay as notches.
function Logic.pageChart(values)
	local sorted = {}
	for _, v in values do
		if v and v > -math.huge then
			table.insert(sorted, v)
		end
	end
	table.sort(sorted)
	local lo, hi = sorted[1] or 0, sorted[#sorted] or 0
	for i = 2, math.floor(#sorted / 5) + 1 do
		if hi - sorted[i] < (hi - lo) / 2 then
			lo = sorted[i]
		end
	end
	local span = math.max(hi - lo, 0.2)
	local base = (hi + lo) / 2 - span / 2
	local out = {}
	for i, v in values do
		out[i] = (v and v > -math.huge) and math.floor((0.12 + 0.88 * math.clamp((v - base) / span, 0, 1)) * 64 + 0.5) / 64 or 0
	end
	return out
end
-- one more value for the chart of the whole session: list = { step = seconds of a column, at = time of the last one, ... }.
-- A full chart joins its columns two by two and goes on half as fast, so it always shows everything since the start
function Logic.pageRecord(list, t, lg, max)
	if list.at and t - list.at < list.step - 0.5 then
		return
	end
	list.at = t
	table.insert(list, lg)
	if #list >= max then
		local half = #list // 2
		for i = 1, half do
			list[i] = math.max(list[2 * i - 1], list[2 * i])
		end
		for i = #list, half + 1, -1 do
			list[i] = nil
		end
		list.step *= 2
	end
end

-- the log ----------------------------------------------------------------------------------
-- what stays of a line when only its numbers differ: such lines in a row are shown once, with a count
function Logic.pageLogKey(text)
	return (string.gsub(string.gsub(text, "%d[%w%.]*", "#"), "[+-]#", "#"))
end
-- Patterns for lower case text. A game part adds its own: table.insert(Logic.LOG_MILESTONE, "^zone %d+ ")
Logic.LOG_PROBLEM = { "error", "failed", "could not", "did not", "does not", "do not", "not found", "not confirmed", "not loaded", "refused", "ignored", "changed nothing", "changes nothing",
	"nothing changed", "gives nothing", "opens nothing", "missing", "unknown", "pulled back", "switched off", "no longer", "^stuck ", "is stuck", "stays stopped" }
Logic.LOG_QUIET = { "^stand at ", "^loaded ", "^used ", " on$", " off$" }
Logic.LOG_MILESTONE = { "^rebirth", "^prestige", "^ascen", "^evol", "unlocked", " reached", "new record" }
-- log line -> time, text, kind: "problem", "milestone", "quiet" or "info", and how often Ctx.log says it came
function Logic.pageLogLine(line)
	local at, text = string.match(line, "^(%d%d:%d%d:%d%d) (.*)$")
	text = text or line
	local said, times = string.match(text, "^(.*) %((%d+) times%)$")
	text = said or text
	local low = string.lower(text)
	local function has(patterns)
		for _, p in patterns do
			if string.find(low, p) then
				return true
			end
		end
		return false
	end
	return at or "", text, has(Logic.LOG_PROBLEM) and "problem" or has(Logic.LOG_QUIET) and "quiet" or has(Logic.LOG_MILESTONE) and "milestone" or "info", tonumber(times) or 1
end
-- the lines to show, newest first: { { at, text, kind, same } }, and how many there are of each kind. want = nil or one kind.
-- Equal lines that follow each other in the list are one entry; milestones always stay on their own
function Logic.pageLog(lines, want, max): (any, any)
	local out, count: any = {}, { all = #lines, milestone = 0, problem = 0 }
	local last: any, lastKey = nil, nil
	for i = #lines, 1, -1 do
		local at, text, kind, times = Logic.pageLogLine(lines[i])
		if count[kind] then
			count[kind] += 1
		end
		if want == nil or want == kind then
			local key = Logic.pageLogKey(text)
			if last and kind ~= "milestone" and key == lastKey then
				last.same += times
			elseif #out < max then
				last, lastKey = { at = at, text = text, kind = kind, same = times }, key
				table.insert(out, last)
			else
				last = nil
			end
		end
	end
	return out, count
end
local MONTHS: any = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
-- the milestones in the text of the history file (90_report), newest first: { { at = "04:30", title, sub } }. today = "2026-12-23".
-- A line: "2026-12-23 04:30:32 | rebirth 4 | Speed 20 + zone Desert | Cash 1.04e340"
function Logic.pageHistory(text, max, today)
	local out = {}
	local lines = string.split(text, "\n")
	for i = #lines, 1, -1 do
		if #out >= max then
			break
		end
		local cells = string.split((string.gsub(lines[i], "%s+$", "")), " | ")
		local day, month, date, at = string.match(cells[1], "^(%d+%-(%d+)%-(%d+)) (%d%d:%d%d)")
		if day and cells[4] and not string.find(cells[3], "^farm st") then -- "farm started" and "farm stopped" are no milestones
			local called = MONTHS[tonumber(month) or 0]
			local when = day ~= today and called and ("%d %s, "):format(tonumber(date) or 0, called) or ""
			local names = string.split(cells[3], " + ")
			for n, name in names do
				names[n] = Logic.pageCapital(name)
			end
			local sub = cells[2] .. ", " .. cells[4]
			table.insert(out, { at = at, title = table.concat(names, ", "), sub = when ~= "" and when .. sub or Logic.pageCapital(sub) })
		end
	end
	return out
end

-- [96_profiles.luau]
do
	-- what the player can switch off under "Notify about". The panel asks Ctx.allowed("HubNotifyOff", kind) before Ctx.news(kind, ...) shows something
	Logic.HUB_NOTIFY = { "Milestones", "Problems" }

	local PROF = { version = 1, name = 24, most = 30, text = 500, list = 200, paste = 60000 }
	Logic.PROF = PROF

	function Logic.profCopy(v)
		return type(v) == "table" and table.clone(v) or v
	end
	-- never saved in a profile, never copied, never changed by one: the time of the last STOP, where the window stands, addresses (whoever has the
	-- address of a webhook can write into that channel)
	function Logic.profPrivate(key, option, value)
		local kind = option and option.kind
		if key == "StoppedAt" or key == "Ui" or (option and option.private) then
			return true
		elseif kind == nil or kind == "text" then -- a switch called WebhookResets is fine, the address is not
			local low = string.lower(tostring(key))
			if string.find(low, "webhook", 1, true) or string.find(low, "url", 1, true) or string.find(low, "token$") or (option and option.tab == "Server") then
				return true
			end
		end
		if type(value) == "string" then
			local text = string.lower(value)
			return string.find(text, "://", 1, true) ~= nil or string.find(text, "webhook", 1, true) ~= nil or string.find(text, "discord", 1, true) ~= nil
		end
		return false
	end
	-- the value as this option can take it, or nil. isKey(name) = a real key of the keyboard
	function Logic.profFit(option, now, value, isKey)
		if type(value) ~= type(now) then
			return nil
		elseif type(value) == "boolean" then
			return value
		elseif type(value) == "number" then
			if value ~= value or math.abs(value) == math.huge then
				return nil
			end
			local low, high, step = option.min, option.max, option.step
			if low and step and step > 0 then
				value = low + math.floor((value - low) / step + 0.5) * step
			end
			return math.clamp(value, low or -math.huge, high or math.huge)
		elseif type(value) == "table" then
			if option.kind ~= "multi" then
				return nil
			end
			local out, n = {}, 0
			for k, v in value do
				if type(k) == "string" and v == true and #k <= 100 and n < PROF.list then
					out[k] = true
					n += 1
				end
			end
			return out
		elseif type(value) ~= "string" or #value > PROF.text or string.find(value, "%c") then
			return nil
		end
		if option.kind == "key" then
			if value == "" and option.default == "" then -- no key chosen is a choice too
				return value
			end
			return isKey(value) and value or nil
		elseif option.kind == "choice" and type(option.values) == "table" then -- a list made while playing can be short of a name right now
			for _, v in option.values do
				if (type(v) == "table" and v[1] or v) == value then
					return value
				end
			end
			return nil
		end
		return value
	end
	-- a name for a profile: one line, no odd spaces, short. "" when nothing is left
	function Logic.profName(text)
		if type(text) ~= "string" then
			return ""
		end
		text = string.gsub(string.gsub(text, "%c", " "), "%s+", " ")
		text = string.match(text, "^ ?(.-) ?$") or ""
		local stop = utf8.len(text) and utf8.offset(text, PROF.name + 1)
		if stop then
			text = string.sub(text, 1, stop - 1)
		elseif not utf8.len(text) then -- broken letters: keep the plain ones
			text = string.sub(string.gsub(text, "[\128-\255]", ""), 1, PROF.name)
		end
		return (string.gsub(text, " $", ""))
	end
	function Logic.profFind(list, name)
		local low = string.lower(name)
		for i, p in list do
			if string.lower(p.name) == low then
				return i, p
			end
		end
		return nil
	end
	function Logic.profFree(list) -- "Profile 3": the first number not in use
		local n = 1
		while Logic.profFind(list, "Profile " .. n) do
			n += 1
		end
		return "Profile " .. n
	end
	-- the decoded file -> the profiles in it that can be used, and how many entries were damaged
	function Logic.profList(data)
		local out, bad = {}, 0
		if type(data) ~= "table" or type(data.profiles) ~= "table" then
			return out, 1
		end
		for _, p in data.profiles do
			local name = type(p) == "table" and Logic.profName(p.name) or ""
			if name == "" or type(p.settings) ~= "table" or Logic.profFind(out, name) or #out >= PROF.most then
				bad += 1
			else
				table.insert(out, { name = name, at = type(p.at) == "number" and p.at == p.at and p.at or 0, settings = p.settings })
			end
		end
		return out, bad
	end
	-- the settings inside a pasted text. A chat may have put quotes, a code block or words around it
	function Logic.profCut(text)
		if type(text) ~= "string" or #text > PROF.paste then
			return nil
		end
		-- from the first { to the last }. Not with "{.*}": that starts over at every brace, and 40,000 of them hold the whole game for most of a minute
		local a, b = string.find(text, "{", 1, true), #text
		while b > 0 and string.byte(text, b) ~= 125 do
			b -= 1
		end
		return a and b > a and string.sub(text, a, b) or nil
	end
	function Logic.profAgo(seconds)
		if type(seconds) ~= "number" or seconds ~= seconds or seconds < 0 or seconds > 86400 * 3650 then
			return "Saved"
		elseif seconds < 60 then
			return "Saved just now"
		elseif seconds < 3600 then
			return ("Saved %d min ago"):format(seconds // 60)
		elseif seconds < 86400 then
			return ("Saved %d h ago"):format(seconds // 3600)
		end
		local days = seconds // 86400
		return days == 1 and "Saved yesterday" or ("Saved %d days ago"):format(days)
	end
end

-- [97_ui.luau]
-- section of the script -> its name for the player, for the line about sections that could not start. A game adds its own in 01_logic:
-- Logic.UI_PARTS = { pets = "pets" }
Logic.UI_PARTS = Logic.UI_PARTS or {}
for part, name in {
	core = "the pace", farm = "farming", brain = "planning", report = "the report", player = "player extras", visuals = "visuals", server = "server tools",
	pages = "Home and Log", profiles = "profiles", ui = "the panel", main = "the main loop",
} do
	Logic.UI_PARTS[part] = Logic.UI_PARTS[part] or name
end
-- panel geometry. In: screen size, wished size (nil = default), size chosen by the player (1 = normal).
-- Out: UIScale, width, height, sidebar beside the page or not, phone or not
function Logic.uiFit(vw, vh, wantW, wantH, zoom)
	-- text never gets smaller than designed unless the player wants that; it grows on 1440p and 4K screens
	local scale = (vh >= 1300 and math.min(math.floor(vh / 1080 * 20) / 20, 2) or 1) * (zoom or 1)
	scale = math.max(0.5, math.min(scale, (vw - 16) / 320, (vh - 16) / 280))
	local maxW, maxH = math.floor((vw - 16) / scale), math.floor((vh - 16) / scale)
	local phone = maxW < 620 or maxH < 380 -- nearly the whole screen
	local w = phone and maxW or math.clamp(wantW or 780, 520, maxW)
	local h = phone and maxH or math.clamp(wantH or 520, 360, maxH)
	return scale, math.floor(w), math.floor(h), w >= 520, phone
end
-- the left part of the title bar for a window of width w. buttons, search = room taken on the right, name, version = widths of the texts.
-- The status pill keeps 150 px, so the version goes first and then the end of a long name. Out: width of the name, version shown or not, x and widest size of the pill
function Logic.uiHead(w, buttons, search, name, version)
	local room = w - buttons - search - 178 - 54
	local title = math.min(name, math.max(60, room))
	local both = w >= 640 and title + version <= room
	local x = 54 + title + (both and version or 0)
	return title, both, x, w - x - buttons - search - 28
end
-- a running time in words: 45s, 12m, 1h 12m, 2d 3h
function Logic.uiSpan(s)
	s = math.max(0, math.floor(tonumber(s) or 0))
	if s < 60 then
		return s .. "s"
	elseif s < 3600 then
		return s // 60 .. "m"
	elseif s < 86400 then
		return ("%dh %dm"):format(s // 3600, s % 3600 // 60)
	end
	return ("%dd %dh"):format(s // 86400, s % 86400 // 3600)
end
-- about how high a card of options gets (px), to share the cards between two columns
function Logic.hubCardHeight(options, width)
	local h = 46
	for _, o in options do
		local tall = o.kind ~= "toggle" and o.kind ~= "info" and o.kind ~= "text"
		local inner = width - 28 - (o.needs and 14 or 0)
		local lines = o.hint and math.ceil(Logic.hubTextWidth(o.hint) * 0.92 / math.max(inner - (o.kind == "toggle" and 52 or 0), 60)) or 0
		h += (tall and 44 or 42) + (lines > 0 and 16 * lines + (tall and 9 or 0) or 0) + ((o.kind == "slider" or o.kind == "text" or o.swatches ~= nil) and 30 or 0)
	end
	return h
end
-- one look at a milestone. record = what was seen before: a number, { [name] = true } or nil, v = now. -> the new record and what is news.
-- The first look is no news, and neither is getting back what a reset took away
function Logic.uiRecord(record, v, step): (any, any)
	if type(v) == "table" then
		local out: any, new = type(record) == "table" and table.clone(record) or {}, nil
		for name, x in v do
			local key = tostring(name)
			if (x == true or type(x) == "number" and x > 0) and not out[key] then
				out[key] = true
				new = (new == nil or key < new) and key or new
			end
		end
		return out, type(record) == "table" and new or nil
	end
	local n = v == true and 1 or v == false and 0 or tonumber(v)
	if not n or n ~= n then
		return record, nil
	end
	step = step or 1
	n = math.floor(n / step + 1e-9) * step
	if type(record) ~= "number" then
		return n, nil
	elseif n > record then
		return n, n
	end
	return record, nil
end
function Logic.uiMilestone(name, new) -- "rebirth", 4 -> "Rebirth 4 reached"; "zone", "Desert" -> "New zone: Desert"
	name = tostring(name)
	if type(new) == "string" then
		return "New " .. name .. ": " .. new
	end
	return string.upper(string.sub(name, 1, 1)) .. string.sub(name, 2) .. " " .. (new < 1e6 and tostring(new) or Logic.shortLg(math.log10(new))) .. " reached"
end
-- the place with the least cover over rects = { { x0, y0, x1, y1, weight } }; the first (top left) one wins a tie
function Logic.uiPlace(vw, vh, w, h, rects)
	local bx, by, best = 8, 8, math.huge
	local function steps(max)
		local o = {}
		for v = 8, max, 16 do
			table.insert(o, v)
		end
		if o[#o] ~= max then
			table.insert(o, max)
		end
		return o
	end
	local xs = steps(math.max(8, vw - w - 8))
	for _, y in steps(math.max(8, vh - h - 8)) do
		for _, x in xs do
			local cost = 0
			for _, r in rects do
				cost += math.max(0, math.min(x + w, r[3]) - math.max(x, r[1])) * math.max(0, math.min(y + h, r[4]) - math.max(y, r[2])) * r[5]
			end
			if cost < best then
				bx, by, best = x, y, cost
			end
		end
	end
	return bx, by, best
end
-- the nearest screen edge for a box
function Logic.uiSnap(vw, vh, x, y, w, h)
	local right, bottom = vw - w - 8, vh - h - 8
	local d = { x - 8, right - x, y - 8, bottom - y }
	local near = math.min(d[1], d[2], d[3], d[4])
	if near == d[3] then
		return x, 8
	elseif near == d[4] then
		return x, bottom
	elseif near == d[1] then
		return 8, y
	end
	return right, y
end

-- texts ---------------------------------------------------------------------------------
-- progress 0..1 of a requirement from two log10 amounts. Steps of 1/256 and never 1 before it is met.
function Logic.goalShare(haveLg, reqLg)
	if type(haveLg) ~= "number" or type(reqLg) ~= "number" or haveLg ~= haveLg or reqLg ~= reqLg or math.abs(reqLg) == math.huge then
		return 0
	elseif haveLg >= reqLg then
		return 1
	elseif reqLg <= 0 then
		return 0
	end
	return math.floor(math.clamp(haveLg / reqLg, 0, 1) * 255) / 256
end
-- progress to show. An amount that grows by powers of ten gets the share of its exponent (powers = true, or anything above 1e30);
-- everything else grows steadily: 1.4T of 10T is 14%
function Logic.uiShare(haveLg, reqLg, powers)
	if type(haveLg) ~= "number" or type(reqLg) ~= "number" or powers == true or reqLg > 30 or haveLg >= reqLg then
		return Logic.goalShare(haveLg, reqLg)
	end
	local share = 10 ^ (haveLg - reqLg)
	return share == share and math.floor(share * 255) / 256 or 0
end
function Logic.shortLg(lg) -- fmtLg without empty decimals: 1e207, not 1.00e207
	return (string.gsub(Logic.fmtLg(lg), "%.?0+e", "e"))
end
-- Is a time worth showing? points = { { t, eta } } of one goal, shown = it is on the panel now. A short one is; a long one has to run down like a clock.
-- Right after a reset the estimate starts at a day and falls to minutes, because the income still doubles again and again.
function Logic.uiCalm(points, shown)
	local first, last = points[1], points[#points]
	if not last or last.eta >= 86400 * 30 then
		return false
	elseif last.eta < 1800 then
		return true
	elseif last.t - first.t < 20 then
		return shown == true
	end
	local fell = first.eta - last.eta - (last.t - first.t) -- more than the time that went by
	return fell < first.eta * (shown and 0.25 or 0.1)
end
-- the goal as hero texts: big line, line below, detail, share 0..1.
-- g = { label, key, have, req (log10), eta (s), note, wall, powers } from 80_brain or nil, text = Ctx.goal() or nil, calm = false while the time is not worth showing
function Logic.goalTexts(g, text, running, calm)
	if type(g) ~= "table" or type(g.label) ~= "string" then
		return running and "Running" or "Stopped", text or "No goal yet", "", 0
	elseif g.note == "ready" then
		return "Ready", "for " .. g.label, "", 1
	elseif g.note then -- everything is met, only this is missing
		return "Waiting", "for " .. g.label, string.upper(string.sub(g.note, 1, 1)) .. string.sub(g.note, 2), 0.9
	end
	local function named(key)
		local what = tostring(((Logic :: any).BRAIN_NAMES and (Logic :: any).BRAIN_NAMES[key]) or key or "")
		return string.upper(string.sub(what, 1, 1)) .. string.sub(what, 2)
	end
	local share = Logic.uiShare(g.have, g.req, g.powers)
	local percent = math.floor(share * 100) .. "%"
	local detail = ("%s %s of %s"):format(named(g.key), Logic.shortLg(g.have), Logic.shortLg(g.req))
	local w = g.wall
	if running and type(w) == "table" then -- waiting for this amount alone would take too long
		if not w.key then
			return percent, "to " .. g.label, detail .. ", other boosts come first", share
		end
		return percent, "to " .. g.label, ("%s. %s first, %s of %s"):format(detail, w.label or named(w.key), Logic.shortLg(w.have), Logic.shortLg(w.req)), share
	end
	local known = running and type(g.eta) == "number"
	if known and g.eta < 86400 * 30 and calm ~= false then
		return Logic.clock(g.eta), "to " .. g.label, detail .. ", " .. percent, share
	end
	return percent, "to " .. g.label, detail .. (not running and "" or known and (g.eta < 86400 * 30 and ", getting faster" or ", not growing right now") or ", time not known yet"), share
end
-- what stays of a log line when only its numbers differ: such lines in a row are shown once, with a count
function Logic.logKey(text)
	return (string.gsub(string.gsub(text, "%d[%w%.]*", "#"), "[+-]#", "#"))
end

--LOGIC>>

--[[ How a section (parts/NN_name.luau) looks: an optional --<<PURE ... --PURE>> block (functions on Logic, no Roblox, no Ctx),
	then one do ... end block that uses Ctx. The assembler moves PURE blocks into LOGIC in part order. See references/architecture.md ]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

if not GAME.places[game.PlaceId] then
	warn(GAME.prefix .. " wrong game: place " .. tostring(game.PlaceId))
	return
end

local Farm: any = { alive = true, running = false, phase = "idle", job = "-", started = os.clock() }
genv.ScriptFarm = Farm

local Ctx: any = {
	GAME = GAME,
	VERSION = GAME.version,
	Farm = Farm,
	Logic = Logic,
	Players = Players,
	ReplicatedStorage = ReplicatedStorage,
	CollectionService = CollectionService,
	HttpService = HttpService,
	UserInputService = UserInputService,
	TweenService = TweenService,
	RunService = RunService,
	Workspace = Workspace,
	LocalPlayer = LocalPlayer,
	Game = {}, -- the game's own modules by name, filled by 05_game: Ctx.Game.Config
	busy = false, -- true while a round of jobs runs
}
Farm.ctx = Ctx
Ctx.conns = {}
function Farm.stop() -- unload: ends every loop, disconnects everything, removes the panel
	Farm.alive, Farm.running = false, false
	for i = #Ctx.conns, 1, -1 do -- newest first, so a section can still use what an older one set up
		pcall(function()
			Ctx.conns[i]:Disconnect()
		end)
	end
	table.clear(Ctx.conns)
	pcall(Ctx.uiDestroy)
end
function Ctx.bind(signal, fn)
	local c = signal:Connect(fn)
	table.insert(Ctx.conns, c)
	return c
end
function Ctx.cleanup(fn) -- fn runs at unload: put back what a section changed (walk speed, camera, hidden parts)
	local c = { Disconnect = fn }
	table.insert(Ctx.conns, c)
	return c
end

-- settings -------------------------------------------------------------------------------
Ctx.SETTINGS_FILE = GAME.slug .. "_settings.json"
Ctx.STATUS_FILE = GAME.slug .. "_status.txt"
local saved: { [string]: any } = {}
pcall(function()
	if isfile and isfile(Ctx.SETTINGS_FILE) then
		local t = HttpService:JSONDecode(readfile(Ctx.SETTINGS_FILE))
		if type(t) == "table" then
			saved = t
		end
	end
end)
-- The file holds only what differs from its default, so a better default in a new version reaches everybody.
-- When a key gets another meaning: raise the version and drop or convert the old value here, once.
local SETTINGS_VERSION = (GAME :: any).settings or 1
local MIGRATE: { [number]: (any) -> () } = {
	[2] = function(t) -- 1.1.0: one switch for buying, listing and selling. The old rules of the Auto flip page kept it from buying anything
		t.AutoPlay = t.Mode == "Auto" and t.AutoBuy == true or nil
		t.SellAll = t.SellWhat == "All" or nil
		for _, key in { "Mode", "AutoBuy", "BuyShare", "BuyCash", "BuyRank", "BuySource", "BuyWords", "BuyRoom", "AutoList", "AutoServe", "SellWhat", "SellAt", "SellLeast", "SellNoLoss", "StayHome" } do
			t[key] = nil
		end
	end,
	[3] = function(t) -- 1.9.0: the game's five rarities, "Uncommon" is new behind "Common"
		for old, new in { AlertRank = "AlertTier", MarketRank = "MarketTier" } do
			local v = tonumber(t[old])
			t[new] = v and (v > 1 and v + 1 or v) or nil
			t[old] = nil
		end
	end,
}
Logic.migrate(saved, SETTINGS_VERSION, MIGRATE)
local CFG: { [string]: any } = {}
Ctx.CFG = CFG
local defaults = {} -- copies: the panel changes a list in place
function Ctx.setting(key, default)
	local v = saved[key]
	if defaults[key] == nil then
		defaults[key] = type(default) == "table" and table.clone(default) or default
	end
	if CFG[key] == nil then
		if v ~= nil and type(v) == type(default) then -- a saved "false" must win over a default of true
			CFG[key] = v
		else
			CFG[key] = default
		end
	end
	return CFG[key]
end
function Ctx.saveSettings()
	pcall(function()
		if writefile then
			local out = table.clone(saved) -- a section that could not start has no keys in CFG: keep what the player chose for it
			for k, v in CFG do
				out[k] = if defaults[k] ~= nil and Logic.same(v, defaults[k]) then nil else v
			end
			out.SettingsVersion = SETTINGS_VERSION
			writefile(Ctx.SETTINGS_FILE, HttpService:JSONEncode(out))
		end
	end)
end
Ctx.setting("StoppedAt", 0) -- when the player pressed STOP (os.time), 0 = not stopped by hand

-- log ------------------------------------------------------------------------------------
Ctx.LOG = {}
Ctx.stats = { sent = {}, refused = {}, early = {}, ignored = {}, errors = 0, missing = {} }
local lastText, lastTimes = nil, 0
function Ctx.log(...) -- the same text again only raises the number behind the last line
	local parts = {}
	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end
	local text = table.concat(parts, " ")
	local line = os.date("%H:%M:%S ") .. text
	if text == lastText and #Ctx.LOG > 0 then
		lastTimes += 1
		Ctx.LOG[#Ctx.LOG] = ("%s (%d times)"):format(line, lastTimes)
		return
	end
	lastText, lastTimes = text, 1
	table.insert(Ctx.LOG, line)
	if #Ctx.LOG > 100 then
		table.remove(Ctx.LOG, 1)
	end
	print(GAME.prefix .. " " .. line)
end
-- The farm cannot work at all (the game was updated, a module is gone): say why where a run is checked from outside, and unload.
function Ctx.giveUp(why)
	Farm.phase = "not started: " .. tostring(why)
	Ctx.log(Farm.phase)
	warn(GAME.prefix .. " " .. Farm.phase)
	pcall(function()
		writefile(Ctx.STATUS_FILE, ("%s autofarm v%s, written %s, NOT running\nphase: %s"):format(GAME.name, GAME.version, os.date("%Y-%m-%d %H:%M:%S"), Farm.phase))
	end)
	Farm.stop()
end
function Ctx.need(parent, name, seconds) -- WaitForChild that ends, with an error that names the path
	local x = parent:WaitForChild(name, seconds or 30)
	if not x then
		error("missing " .. parent:GetFullName() .. "." .. name)
	end
	return x
end

-- amounts --------------------------------------------------------------------------------
-- v = number, text like "1.5e404" or "1.5M", or what the game's big-number module uses (05_game fills Ctx.Big then).
-- A path works too: { "stats", "cash" } or "stats/cash".
Ctx.Big = {} -- { lg = fn(v) -> log10, num = fn(v) -> number, gte = fn(a, b) -> boolean }, all optional
function Ctx.val(_path, default) -- 05_game replaces this
	return default
end
function Ctx.key(path) -- { "stats", "cash" } -> "stats/cash"
	return type(path) == "table" and table.concat(path, "/") or tostring(path)
end
local function amount(v)
	if type(v) == "table" and type(rawget(v, 1)) == "string" or type(v) == "string" and string.find(v, "/", 1, true) then
		return Ctx.val(v)
	end
	return v
end
function Ctx.num(v, default) -- as a plain number, never NaN; too big for one becomes math.huge
	v = amount(v)
	if type(v) == "number" then
		return v == v and v or (default or 0)
	elseif v == nil then
		return default or 0
	end
	if Ctx.Big.num then
		local ok, n = pcall(Ctx.Big.num, v)
		if ok and type(n) == "number" and n == n then
			return n
		end
	end
	return type(v) == "string" and Logic.parseNum(v) or default or 0
end
function Ctx.lg(v) -- log10 of any amount; -math.huge for 0, negatives and junk. The safe way to compare growth
	v = amount(v)
	if type(v) == "number" then
		return v > 0 and math.log10(v) or -math.huge
	elseif v == nil then
		return -math.huge
	end
	if Ctx.Big.lg then
		local ok, r = pcall(Ctx.Big.lg, v)
		if ok and type(r) == "number" and r == r then
			return r
		end
	end
	return type(v) == "string" and Logic.parseLg(v) or -math.huge
end
function Ctx.gte(a, b)
	a, b = amount(a), amount(b)
	if a == nil or b == nil then
		return false
	elseif type(a) == "number" and type(b) == "number" then
		return a >= b
	end
	if Ctx.Big.gte then
		local ok, r = pcall(Ctx.Big.gte, a, b)
		if ok and type(r) == "boolean" then
			return r
		end
	end
	return a == b or Ctx.lg(a) >= Ctx.lg(b)
end
-- money kept back for the next big goal. fn() -> amount or nil
Ctx.reserves = {}
Ctx.premium = {} -- 05_game: { ["stats/gems"] = true }. A currency that is bought with Robux is never spent
function Ctx.reserve(name, path, fn)
	Ctx.reserves[name] = { path = Ctx.key(path), fn = fn }
end
function Ctx.reserved(path)
	local best, who = nil, nil
	for name, r in table.clone(Ctx.reserves) do -- a copy: a planner that is asked here may add one for a money it has just met
		if r.path == Ctx.key(path) then
			local ok, v = pcall(r.fn)
			if ok and v ~= nil and (best == nil or Ctx.gte(v, best)) then
				best, who = v, name
			end
		end
	end
	return best, who
end
-- Every buyer asks this right before it pays, also when the planner chose: it is the only place that knows premium money, all reserves and a running reset.
-- Yes when affordable, and either tiny (<= 1% of the balance) or above the reserve
function Ctx.canSpend(path, cost)
	if Ctx.premium[Ctx.key(path)] or Ctx.resetting() then
		return false
	end
	local have = Ctx.val(path)
	if have == nil or cost == nil or not Ctx.gte(have, cost) then
		return false
	end
	if Ctx.lg(cost) <= Ctx.lg(have) - 2 then
		return true
	end
	local keep = Ctx.reserved(path)
	if keep == nil then
		return true
	end
	if type(have) == "number" and type(cost) == "number" and type(keep) == "number" then
		return have - cost >= keep
	end
	return Logic.lgSub(Ctx.lg(have), Ctx.lg(cost)) >= Ctx.lg(keep)
end

-- A boost that ends (potion, event hour), told by the section that starts or sees it: Ctx.boost("potion", 5, endsAt). endsAt = server time, nil = until it
-- is told again, factor nil or 1 = over. Everything that is planned with is divided by it: a planner that takes ten minutes of x5 for the normal income
-- saves for things that never get paid. Leave it out when the formula of the income holds the boost already
local boosts = {}
function Ctx.boost(name, factor, endsAt)
	boosts[name] = factor and factor > 0 and factor ~= 1 and { factor = factor, endsAt = endsAt or math.huge } or nil
end
function Ctx.boosted() -- the product of the boosts that run now, 1 = none
	local all = 1
	for _, b in boosts do
		if Ctx.srvNow() < b.endsAt then
			all *= b.factor
		end
	end
	return all
end

-- server calls ---------------------------------------------------------------------------
-- 05_game hands over the list and how a call leaves this client. Fields of an entry:
--   ask = true       a function with an answer (Ctx.ask), else an event (Ctx.fire)
--   gap = 0.2        seconds between two calls, or a function that returns them
--   check = fn(...)  returns a text when these arguments would cost Robux or premium currency: the call is refused
--   proof = path     what changes when the server accepts it; still the same after `within` (3) seconds = counted as ignored
--   timeout = 5      seconds to wait for an answer
Ctx.ALLOW = {}
local how: any = {} -- { fire = fn(name, ...), ask = fn(name, ...) }
function Ctx.allow(list, transport)
	Ctx.ALLOW, how = list, transport
end
local function add(kind, name)
	local t = Ctx.stats[kind]
	t[name] = (t[name] or 0) + 1
	return t[name]
end
local broken, failsInRow, lastAt, ignoredRow, watching, refusalSaid = {}, 0, {}, {}, {}, {}
local function answered(name, good) -- good = the server did something
	if good then
		ignoredRow[name] = 0
		return
	end
	add("ignored", name)
	ignoredRow[name] = (ignoredRow[name] or 0) + 1
	if ignoredRow[name] == 5 then
		Ctx.log("the server ignores " .. name .. ": 5 times in a row")
	end
end
local function look(proof)
	local ok, v = pcall(function()
		return if type(proof) == "function" then proof() else Ctx.val(proof)
	end)
	return ok and v or nil
end
local function gate(name, ask, ...)
	local spec = Ctx.ALLOW[name]
	local why = not spec and "not on the ALLOW list" or (spec.ask == true) ~= ask and "wrong kind of call" or nil
	if not why and spec.check then
		local ok, r = pcall(spec.check, ...)
		why = not ok and "its check failed" or type(r) == "string" and r or nil
	end
	if why then
		add("refused", tostring(name))
		local text = "refused " .. tostring(name) .. ": " .. why
		if not refusalSaid[text] then
			refusalSaid[text] = true
			Ctx.log(text)
		end
		return nil, "refused"
	elseif not Farm.running then -- stopped or paused while a job was still on its way
		return nil, "stopped"
	elseif broken[name] then
		return nil, "broken"
	end
	local now = os.clock()
	local gap = type(spec.gap) == "function" and spec.gap() or spec.gap or 0
	if lastAt[name] and now - lastAt[name] < gap - 1e-3 then
		add("early", name)
		return nil, "early"
	end
	lastAt[name] = now
	return spec
end
function Ctx.fire(name, ...) -- true when it went out, else false and why: "refused", "stopped", "early", "broken"
	local spec, why = gate(name, false, ...)
	if not spec then
		return false, why
	end
	local watch = spec.proof ~= nil and not watching[name] -- one look at a time: ten clicks a second must not start ten timers
	local before = watch and look(spec.proof) or nil
	local ok, err = pcall(how.fire, name, ...)
	if not ok then
		-- A packet library that fails while writing can be left unable to send anything, the player's own clicks included (Rarity RNG).
		-- So never send this kind again, and after two different kinds failed in a row stop and say what helps.
		broken[name] = true
		failsInRow += 1
		Ctx.stats.errors += 1
		Ctx.log("send " .. name .. " failed, not sending it again: " .. tostring(err))
		if failsInRow >= 2 and Farm.running then
			Farm.running = false
			Farm.phase = "stopped: the game can no longer send, please rejoin"
			Farm.halt = Farm.phase -- a job on its way may still write over the phase: 99_main puts this back until the next START
			Ctx.log(Farm.phase)
		end
		return false, "broken"
	end
	failsInRow = 0
	add("sent", name)
	if watch then
		watching[name] = true
		task.delay(spec.within or 3, function()
			watching[name] = nil
			if Farm.running then
				answered(name, look(spec.proof) ~= before)
			end
		end)
	end
	return true
end
function Ctx.ask(name, ...) -- what the server answered; nil and why when nothing came: also "timeout", "error"
	local spec, why = gate(name, true, ...)
	if not spec then
		return nil, why
	end
	add("sent", name)
	local args, res = table.pack(...), nil :: any
	task.spawn(function() -- a server that never answers would hold the caller for good
		res = table.pack(pcall(how.ask, name, table.unpack(args, 1, args.n)))
	end)
	if not Ctx.waitFor(function()
		return res ~= nil
	end, spec.timeout or 5) then
		answered(name, false)
		return nil, "timeout"
	elseif not res[1] then
		Ctx.stats.errors += 1
		answered(name, false)
		Ctx.log("ask " .. name .. " failed: " .. tostring(res[2]))
		return nil, "error"
	end
	answered(name, res[2] ~= false)
	return table.unpack(res, 2, res.n)
end

-- helpers --------------------------------------------------------------------------------
function Ctx.srvNow()
	return Workspace:GetServerTimeNow()
end
function Ctx.character() -- character, root, humanoid; nil while dead or loading. Ask again after every wait: a respawn makes new ones
	local c = LocalPlayer.Character
	local root = c and c:FindFirstChild("HumanoidRootPart")
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	if root and hum and hum.Health > 0 then
		return c, root, hum
	end
	return nil
end
function Ctx.waitFor(fn, timeout, step)
	local t0 = os.clock()
	while os.clock() - t0 < timeout do
		if fn() then
			return true
		end
		task.wait(step or 0.05)
	end
	return fn() and true or false
end
function Ctx.rnd(a, b)
	return a + math.random() * (b - a)
end

-- movement -------------------------------------------------------------------------------
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
function Ctx.ground(pos)
	local ignore = {}
	local c = LocalPlayer.Character
	if c then
		table.insert(ignore, c)
	end
	for _, p in Players:GetPlayers() do
		if p.Character and p.Character ~= c then
			table.insert(ignore, p.Character)
		end
	end
	for _ = 1, 4 do
		rayParams.FilterDescendantsInstances = ignore
		local hit = Workspace:Raycast(pos + Vector3.new(0, 8, 0), Vector3.new(0, -40, 0), rayParams)
		if not hit then
			return pos
		end
		local inst = hit.Instance
		if not inst.CanCollide then
			table.insert(ignore, inst)
		else
			return hit.Position
		end
	end
	return pos
end

local function hipOffset(root, hum)
	if hum.RigType == Enum.HumanoidRigType.R15 then
		return hum.HipHeight + root.Size.Y / 2
	end
	return 3
end
local function flat(a, b)
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- Teleports that do not stick: three misses spread over 20 s or more, with no good one in between, mean walking for 5 minutes.
-- A character held for a few seconds is not enough, and the saved setting is left alone.
local misses, firstMiss, walkUntil, trip = 0, 0, 0, 0
function Ctx.moveMode()
	return (CFG.Move == "Walk" or os.clock() < walkUntil) and "Walk" or "Teleport"
end
local function missed()
	local now = os.clock()
	if Ctx.neverWalk then -- a map of many thousand studs: 05_game says so
		return
	end
	if misses == 0 or now - firstMiss > 300 then
		misses, firstMiss = 0, now
	end
	misses += 1
	if misses >= 3 and now - firstMiss >= 20 then
		misses, walkUntil = 0, now + 300
		Ctx.log("teleports do not stick: walking for 5 minutes")
	end
end
-- The server can put a character back after a jump. So the body is kept at its place for Ctx.HOLD seconds, set there once more when it was
-- moved, and only a body that is still there counts as arrived. 0 = no such look (05_game sets it)
Ctx.HOLD = 0
Ctx.neverWalk = false
function Ctx.settle(root, spot, going): boolean -- spot = CFrame of the root part
	local ends, again = os.clock() + Ctx.HOLD, 0
	while os.clock() < ends and root.Parent and going() do
		if (root.Position - spot.Position).Magnitude > 8 then
			again += 1
			if again > 2 then
				return false
			end
			ends = os.clock() + Ctx.HOLD
		end
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		root.CFrame = spot
		task.wait()
	end
	task.wait(0.15)
	return root.Parent ~= nil and flat(root.Position, spot.Position) <= 8
end
function Ctx.goTo(feet, opts) -- opts.exact: no search for the ground below
	local c, root, hum = Ctx.character()
	if not c or root.Anchored or not Farm.running then -- not running: STOP came while a job was on its way
		return false
	end
	local target = (opts and opts.exact) and feet or Ctx.ground(feet)
	trip += 1
	local mine, from = trip, root.Position
	if Ctx.moveMode() == "Walk" then
		local deadline = os.clock() + flat(root.Position, target) / math.max(hum.WalkSpeed, 8) + 3
		repeat
			hum:MoveTo(target)
			Ctx.waitFor(function()
				return not Farm.running
			end, 0.25)
		until flat(root.Position, target) < 2.5 or os.clock() > deadline or not Farm.running
		if not Farm.running then
			hum:MoveTo(root.Position) -- or the character walks on for up to 8 s
		end
		return flat(root.Position, target) < 4
	end
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.CFrame = CFrame.new(target + Vector3.new(0, hipOffset(root, hum), 0)) * root.CFrame.Rotation
	task.wait(0.12)
	if Ctx.HOLD > 0 and flat(from, target) > 40 then
		local function going()
			return Farm.running
		end
		local there = Ctx.settle(root, CFrame.new(target + Vector3.new(0, hipOffset(root, hum), 0)) * root.CFrame.Rotation, going)
		if there and going() and not (opts and opts.exact) then -- the floor there may have loaded only now
			local floor = Ctx.ground(feet)
			if math.abs(floor.Y - target.Y) > 1 then
				target = floor
				root.CFrame = CFrame.new(floor + Vector3.new(0, hipOffset(root, hum), 0)) * root.CFrame.Rotation
			end
		end
	end
	if flat(root.Position, target) > 8 then
		missed()
		return false
	end
	if flat(from, target) > 12 then
		task.delay(1, function() -- the way back can also come late
			local c2, root2 = Ctx.character()
			if mine ~= trip or c2 ~= c or not Farm.running then
				return
			elseif flat(root2.Position, target) > 8 and flat(root2.Position, from) < 6 then
				missed()
			elseif flat(root2.Position, target) <= 8 then
				misses = 0
			end
		end)
	end
	return true
end
function Ctx.touch(part) -- stand on / inside a part
	if not part or not part.Parent then
		return false
	end
	return Ctx.goTo(Vector3.new(part.Position.X, part.Position.Y + part.Size.Y / 2, part.Position.Z), { exact = part.Size.Y < 2 })
end
function Ctx.nudge() -- step off and back so Touched/region checks fire again
	local c, root = Ctx.character()
	if not c then
		return
	end
	local home = root.CFrame
	local a = math.random() * math.pi * 2
	Ctx.goTo(root.Position + Vector3.new(math.cos(a) * 14, -3, math.sin(a) * 14))
	task.wait(0.2)
	if not root.Parent or not Farm.running then
		return
	elseif Ctx.moveMode() == "Walk" then
		Ctx.goTo(home.Position - Vector3.new(0, 3, 0))
	else
		trip += 1 -- we go back on purpose: the 1 s later check of goTo must not take this for an undone teleport
		root.CFrame = home
	end
end

-- Far targets. Measured in Rarity RNG: one hop of up to 438 studs holds. A game with its own zone teleport gets it in 05_game as
-- Ctx.zoneTeleport(zone, location) -> true once the server moved the character; it is used first when a zone is named.
Ctx.FAR, Ctx.HOP = 700, 400
Ctx.zoneTeleport = nil
Ctx.carry = nil -- optional, from 05_game: carry(feet) lets the game itself bring the player near that point
local nextTeleport = 0
function Ctx.goZone(zone, location)
	if not Ctx.zoneTeleport or not Ctx.character() then
		return false
	end
	if os.clock() < nextTeleport then -- another job just used it: wait for the next slot instead of failing the trip
		Ctx.waitFor(function()
			return not Farm.running or os.clock() >= nextTeleport
		end, 2)
	end
	if not Farm.running or os.clock() < nextTeleport or not Ctx.character() then
		return false
	end
	nextTeleport = os.clock() + 1.5
	trip += 1 -- the server moves the character: not an undone teleport of ours
	return Ctx.zoneTeleport(zone, location) == true
end
function Ctx.travel(feet, zone, location, opts)
	local c, root = Ctx.character()
	if not c then
		return false
	end
	if (root.Position - feet).Magnitude > Ctx.FAR then
		if zone and Ctx.zoneTeleport then
			if not Ctx.goZone(zone, location) then
				return false
			end
		elseif Ctx.carry then
			Ctx.carry(feet)
			trip += 1 -- the server moved the character: not an undone teleport of ours
			if not Farm.running then
				return false
			end
		elseif Ctx.moveMode() == "Teleport" then -- hops: longer jumps in one piece are not verified live
			for _ = 1, 50 do
				local way = feet - root.Position
				if way.Magnitude <= Ctx.HOP then
					break
				elseif not Ctx.goTo(root.Position + way.Unit * Ctx.HOP, { exact = true }) or not root.Parent then
					return false
				end
			end
		end
	end
	if Ctx.goTo(feet, opts) then
		return true
	elseif not Ctx.carry or not Farm.running or not root.Parent or (root.Position - feet).Magnitude < 250 then
		return false
	end
	for _ = 1, 12 do -- the long jump was undone: the same way in short steps
		local way = feet - root.Position
		if way.Magnitude <= 250 then
			break
		elseif not Ctx.goTo(root.Position + way.Unit * 250, { exact = true }) or not root.Parent then
			return false
		end
	end
	return (root.Position - feet).Magnitude <= 260 and Ctx.goTo(feet, opts)
end

-- pads: parts the character stands on, by the game's own id. 05_game says how to find one (Ctx.findPad) and, when the server asks for
-- a distance instead of a touch, how far away still counts (Ctx.padReach, studs).
function Ctx.findPad(_id): any
	return nil
end
Ctx.padReach = nil
local padCache = {}
function Ctx.pad(id) -- nil while it is locked: many games keep a locked pad outside of Workspace
	local p = padCache[id]
	if p and p.Parent and p:IsDescendantOf(Workspace) then
		return p
	end
	p = Ctx.findPad(id)
	padCache[id] = p and p:IsDescendantOf(Workspace) and p or nil
	return padCache[id]
end
function Ctx.onPad(id)
	local p = Ctx.pad(id)
	local c, root = Ctx.character()
	if not p or not c then
		return false
	end
	local at, q = root.Position, p.Position
	if Ctx.padReach then
		return (at - q).Magnitude < Ctx.padReach - 1 -- one stud kept back for the lag between client and server
	end
	-- a turned box, not a circle: on a 15 x 10 pad the circle was wrong at the corners
	local dx, dz = at.X - q.X, at.Z - q.Z
	local right, front = p.CFrame.RightVector, p.CFrame.LookVector
	return math.abs(at.Y - q.Y) < 8 and math.abs(dx * right.X + dz * right.Z) < p.Size.X / 2 and math.abs(dx * front.X + dz * front.Z) < p.Size.Z / 2
end
function Ctx.stand(id, zone) -- be on the pad; cheap when already there
	if Ctx.onPad(id) then
		return true
	end
	local p = Ctx.pad(id)
	if not p then
		return false
	end
	return Ctx.travel(Vector3.new(p.Position.X, p.Position.Y + p.Size.Y / 2, p.Position.Z), zone, nil, { exact = true })
end
function Ctx.press(id, done, timeout, zone) -- one-shot pads: stand until done() is true, stepping off and on once halfway
	if not Ctx.stand(id, zone) then
		return false
	end
	local half, ok = (timeout or 3) / 2, false
	local function over()
		ok = done() and true or false
		return ok or not Farm.running
	end
	if Ctx.waitFor(over, half) then
		return ok
	end
	Ctx.nudge()
	Ctx.stand(id, zone)
	Ctx.waitFor(over, half)
	return ok
end

-- jobs, tickers, panel registry ----------------------------------------------------------
Ctx.jobs = {}
function Ctx.job(name, prio, fn) -- small prio first. fn() -> true when it did something: the round starts again at the top
	table.insert(Ctx.jobs, { name = name, prio = prio, fn = fn, nr = #Ctx.jobs })
	table.sort(Ctx.jobs, function(a, b)
		if a.prio == b.prio then
			return a.nr < b.nr -- table.sort alone does not keep the order of equals
		end
		return a.prio < b.prio
	end)
end
-- Runs a job or ticker. One that keeps failing rests 5 s, 30 s, then 5 min, and its error is logged once in 10 minutes.
local faults = {}
function Ctx.try(name, fn)
	local f, now = faults[name], os.clock()
	if f and now < f.untilT then
		return false
	end
	local ok, res = pcall(fn)
	if ok then
		return true, res
	end
	now = os.clock()
	Ctx.stats.errors += 1
	if not f or now - f.last > 600 then
		f = { row = 0, last = now, said = {} }
		faults[name] = f
	end
	f.row = now - f.last > 60 + (f.rest or 0) and 1 or f.row + 1
	f.last, f.rest = now, f.row == 1 and 5 or f.row == 2 and 30 or 300
	f.untilT = now + f.rest
	local text = tostring(res)
	local s = f.said[text] or { at = -600, n = 0 }
	f.said[text] = s
	s.n += 1
	if now - s.at >= 600 then
		s.at = now
		Ctx.log(name .. " error: " .. text .. (s.n > 1 and (" (%d times)"):format(s.n) or ""))
	end
	return false
end
-- one section of the script (the assembler wraps every parts/ file in this): a section that cannot start is left out, the rest goes on.
-- Without the adapter nothing works, so there the whole script stops and says so.
Ctx.off = {}
function Ctx.part(name, fn)
	if not Farm.alive then
		return
	end
	local ok, err = xpcall(fn, function(e)
		return tostring(e)
	end)
	if ok then
		return
	end
	Ctx.stats.errors += 1
	if name == "05_game" then
		Ctx.giveUp("the game changed: " .. tostring(err))
		return
	end
	if #Ctx.off == 0 then
		Ctx.row("Switched off", function()
			return table.concat(Ctx.off, ", ")
		end)
	end
	table.insert(Ctx.off, (string.gsub(name, "^%d+_", "")))
	Ctx.log("section " .. name .. " is switched off: " .. tostring(err))
	warn(GAME.prefix .. " section " .. name .. " is switched off: " .. tostring(err))
end
-- the game's own "a reset is running" flag (05_game may set Ctx.resetFlag = fn() -> boolean), not trusted when it stays on for over a minute.
-- While it is on half of the state is wiped already: Ctx.canSpend says no and 80_brain plans no purchase and no reset
Ctx.resetFlag = nil
local resetSince, resetSaid = nil, false
function Ctx.resetting()
	if not Ctx.resetFlag or Ctx.resetFlag() ~= true then
		resetSince = nil
		return false
	end
	resetSince = resetSince or os.clock()
	if os.clock() - resetSince < 60 then
		return true
	end
	if not resetSaid then
		resetSaid = true
		Ctx.log("the game's reset flag is stuck on: ignoring it")
	end
	return false
end
function Ctx.ticker(name, every, fn) -- runs beside the jobs, only while the farm runs. It must never move the character
	task.spawn(function()
		while Farm.alive do
			task.wait(every)
			if Farm.running then
				Ctx.try(name .. " ticker", fn) -- own name: a job and a ticker called the same must not share one error pause
			end
		end
	end)
end
Ctx.rows = {} -- live lines of the panel and the status file
function Ctx.row(label, fn)
	table.insert(Ctx.rows, { label = label, fn = fn })
end
Ctx.toggles = {}
function Ctx.toggle(key, label)
	table.insert(Ctx.toggles, { key = key, label = label })
end
-- One thing the player can change or press. Sections only describe it, the panel draws it. Fields: tab (id from Logic.TABS), section,
-- kind (toggle choice multi slider text button key info), key, default, title, hint, values, min, max, step, unit, fn, changed, needs, confirm (true, or a function that says whether to ask), order,
-- front (its card is the first of the page)
Ctx.options = {}
Ctx.sectionTab = {} :: any -- section of the tab Farming -> the tab it is shown on instead, set by 05_game
-- a saved value nobody can pick any more would act unseen: a number goes back onto its slider, a choice that is gone becomes the default.
-- A list made while playing (values = function) can be short of a name right now, so there the saved one stays
local function fitting(o, v)
	if o.kind == "slider" and type(v) == "number" then
		return v == v and math.clamp(v, o.min or -math.huge, o.max or math.huge) or o.default
	elseif o.kind == "choice" and type(o.values) == "table" then
		for _, x in o.values do
			if (type(x) == "table" and x[1] or x) == v then
				return v
			end
		end
		return o.default
	end
	return v
end
function Ctx.option(o)
	if o.key and o.default ~= nil then
		CFG[o.key] = fitting(o, Ctx.setting(o.key, o.default))
	end
	if o.kind == "toggle" and o.key then
		Ctx.toggle(o.key, o.title)
	end
	if o.tab == "Farming" and Ctx.sectionTab[o.section] then
		o.tab = Ctx.sectionTab[o.section]
	end
	table.insert(Ctx.options, o)
	return o
end
-- kind "multi" stores what is switched OFF, so a name the game adds later is on by itself
function Ctx.allowed(key, name)
	local off = CFG[key]
	return not (type(off) == "table" and off[name] == true)
end
-- the panel, the profiles and the search change a value through this, so that it is saved and the section hears about it
function Ctx.set(key, value)
	if CFG[key] == nil or type(value) ~= type(CFG[key]) or value ~= value then -- no NaN: the settings file could not be read again
		return false
	end
	CFG[key] = value
	for _, o in Ctx.options do
		if o.key == key and o.changed then
			Ctx.try("option " .. key, function()
				o.changed(value)
			end)
		end
	end
	Ctx.saveSettings()
	return true
end
Ctx.option({ tab = "Farming", section = "General", kind = "toggle", key = "AutoStart", default = false, title = "Start by itself",
	hint = "The farm starts with the script, unless you pressed STOP", order = 1 })
Ctx.option({ tab = "Farming", section = "General", kind = "toggle", key = "AntiAfk", default = true, title = "Anti AFK",
	hint = "Once started, you are not kicked for idling, even after STOP", order = 2 })
Ctx.option({ tab = "Farming", section = "General", kind = "choice", key = "Move", default = "Teleport", values = { "Teleport", "Walk" }, title = "Movement",
	hint = "Teleport is much faster, Walk goes on foot", order = 3 })
-- places worth standing at when no job needs the character. 80_brain picks one, its comment lists the fields: { name, id = pad, zone, ready = fn, gain, count = fn, need = fn }
Ctx.spots = {}
function Ctx.spot(spec)
	table.insert(Ctx.spots, spec)
	return spec
end
-- what a section can buy or reset. fn() -> { list, path, have, rate, goal, reset }, the fields stand in 80_brain, which chooses from all of them
Ctx.sources = {}
function Ctx.offer(name, fn)
	for _, s in Ctx.sources do
		if s.name == name then
			s.fn = fn
			return
		end
	end
	table.insert(Ctx.sources, { name = name, fn = fn })
end
function Ctx.inRun() -- true while the character is in a run that must not be left (dungeon, raid, round). The section that starts runs replaces this
	return false
end
function Ctx.holdStill() -- true while a long stay must not be broken by trips that can wait; 80_brain replaces this
	return false
end
function Ctx.setRunning(on)
	if on and not Farm.running then
		Farm.started = os.clock()
	end
	Farm.running = on and true or false
end
-- the START / STOP button. STOP has to last: a game may move an idle player to a new server, and there AutoStart would start again
function Ctx.pressStart()
	Ctx.setRunning(not Farm.running)
	CFG.StoppedAt = Farm.running and 0 or os.time()
	Ctx.saveSettings()
end
function Ctx.stoppedByHand() -- asked once while loading. 99_main keeps the time fresh while the player stays, 30 min are for the way to the next server
	local at = tonumber(CFG.StoppedAt) or 0
	if at <= 0 or os.time() - at >= 1800 then
		return false
	end
	CFG.StoppedAt = os.time()
	Ctx.saveSettings()
	return true
end
function Ctx.uiDestroy() end -- the panel replaces this

-- ==================== 04_intro.luau ====================
Ctx.part("04_intro", function()
do
	-- the loading screen: a desert at dusk, the word KYZEN drawing itself, and how far the script really is. Only on this player's screen
	local api = Ctx :: any
	local GAME = Ctx.GAME :: any
	Ctx.setting("IntroOn", true)
	Ctx.setting("IntroSize", "Full")
	Ctx.setting("IntroLong", 4)
	local GOLD, CREAM, NIGHT = Color3.fromRGB(220, 179, 119), Color3.fromRGB(246, 223, 180), Color3.fromRGB(18, 12, 7)
	local function make(class, props, parent): any
		local o: any = Instance.new(class)
		if class == "Frame" or class == "TextLabel" or class == "TextButton" then
			o.BorderSizePixel = 0
		end
		for k, v in props do
			o[k] = v
		end
		o.Parent = parent
		return o
	end
	local function round(parent, scale, px)
		return make("UICorner", { CornerRadius = UDim.new(scale, px or 0) }, parent)
	end
	-- the word, height px high, its middle at the middle of parent. Returns the bars: { frame, length }
	function api.kyzenMark(parent, height): any
		local thick = math.max(2, math.round(height * 0.055))
		local hold = make("Frame", { Name = "Kyzen", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(Logic.KYZEN_WIDE * height, height), BackgroundTransparency = 1 }, parent)
		local bars = {}
		for i, l in Logic.KYZEN do
			local x, y, long, turn = Logic.bar(l)
			local f = make("Frame", { Name = "Bar" .. i, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x * height, y * height), Size = UDim2.fromOffset(long * height + thick, thick), Rotation = turn, BackgroundColor3 = Color3.new(1, 1, 1) }, hold)
			round(f, 1)
			make("UIGradient", { Color = ColorSequence.new(CREAM:Lerp(GOLD, l[2]), CREAM:Lerp(GOLD, l[4])) }, f)
			bars[i] = { f, long * height + thick, l[5], thick }
		end
		return bars, hold
	end

	local loaded, now = 0, "Starting" -- the parts of the script report themselves: Ctx.part runs them in the order of their numbers
	local SAY = { { 5, "Reading the game" }, { 20, "Getting the tools ready" }, { 22, "Looking at the market" }, { 24, "Checking missions and events" }, { 90, "Opening the garage" }, { 95, "Setting up the panel" }, { 99, "Ready" } }
	local done = false
	local part = Ctx.part
	function Ctx.part(name, fn)
		loaded = math.max(loaded, math.clamp((tonumber(string.match(name, "^(%d+)")) or 0) / 100, 0, 0.98))
		return part(name, fn)
	end
	local showing = false
	function api.intro(preview): boolean
		if showing then
			return false
		end
		showing = true
		local full = CFG.IntroSize ~= "Card"
		local long = math.clamp(tonumber(CFG.IntroLong) or 4, 1, 12)
		local gui = make("ScreenGui", { Name = "KyzenIntro", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 1000 }, nil)
		local ok = pcall(function()
			gui.Parent = gethui and gethui() or game:GetService("CoreGui")
		end)
		if not ok or not gui.Parent then
			gui.Parent = LocalPlayer:FindFirstChild("PlayerGui")
		end
		local gone = false
		local function close()
			if not gone then
				gone, showing = true, false
				gui:Destroy()
			end
		end
		Ctx.cleanup(close)
		local cam = Workspace.CurrentCamera
		local view = cam and cam.ViewportSize or Vector2.new(1280, 720)
		if view.X < 100 or view.Y < 100 then
			view = Vector2.new(1280, 720)
		end
		local w, h = full and view.X or math.min(460, view.X - 24), full and view.Y or 260
		local root = make("Frame", { Name = "Dusk", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = full and UDim2.fromScale(1, 1) or UDim2.fromOffset(w, h), BackgroundColor3 = Color3.new(1, 1, 1), ClipsDescendants = true, Active = full }, gui)
		make("UIGradient", { Rotation = 90, Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, NIGHT), ColorSequenceKeypoint.new(0.45, Color3.fromRGB(44, 28, 17)), ColorSequenceKeypoint.new(0.72, Color3.fromRGB(116, 72, 40)), ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 98, 56)) }) }, root)
		if not full then
			round(root, 0, 6)
			make("UIStroke", { Color = GOLD, Transparency = 0.6, Thickness = 1.5 }, root)
		end
		local moving: any = {} -- { frame, x, y, way }
		local rnd = Random.new(7) -- the same sky every time
		local stars = {}
		for i = 1, full and 46 or 18 do
			local size = rnd:NextNumber() < 0.2 and 3 or 2
			local s = make("Frame", { Name = "Star", Position = UDim2.fromOffset(rnd:NextNumber() * w, rnd:NextNumber() * h * 0.5), Size = UDim2.fromOffset(size, size), BackgroundColor3 = CREAM, BackgroundTransparency = 1 }, root)
			round(s, 1)
			stars[i] = { s, rnd:NextNumber() * 6, 0.35 + rnd:NextNumber() * 0.4 }
		end
		local r = math.min(w, h) * 0.2
		local glow = make("Frame", { Name = "Glow", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(r * 2.1, r * 2.1), BackgroundColor3 = CREAM, BackgroundTransparency = 0.93 }, root)
		round(glow, 1)
		local sun = make("Frame", { Name = "Sun", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(r, r), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.12 }, root)
		round(sun, 1)
		make("UIGradient", { Rotation = 90, Color = ColorSequence.new(CREAM, GOLD) }, sun)
		-- dunes from far to near: middle x, top y as a share of the height, size as a share of the longer side, colour, drift in px
		local side = math.max(w, h)
		for i, d in { { 0.24, 0.66, 1.5, { 124, 80, 46 }, 10 }, { 0.82, 0.69, 1.7, { 96, 60, 34 }, 18 }, { 0.44, 0.77, 2.1, { 66, 41, 24 }, 28 }, { 0.95, 0.85, 1.9, { 40, 25, 14 }, 40 }, { 0.12, 0.89, 1.8, { 24, 15, 9 }, 54 } } do
			local size = side * d[3]
			local f = make("Frame", { Name = "Dune" .. i, AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(size, size), BackgroundColor3 = Color3.fromRGB(d[4][1], d[4][2], d[4][3]) }, root)
			round(f, 1)
			table.insert(moving, { f, d[1] * w, d[2] * h, d[5] })
		end
		local high = math.clamp(w * 0.085, 26, full and 104 or 40)
		local word = make("Frame", { Name = "Word", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, full and 0.4 or 0.34), Size = UDim2.fromOffset(Logic.KYZEN_WIDE * high, high), BackgroundTransparency = 1 }, root)
		local bars = api.kyzenMark(word, high)
		local function label(name, text, size, y, color): any
			return make("TextLabel", { Name = name, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, full and 0.4 or 0.34, high / 2 + y), Size = UDim2.fromOffset(math.min(w - 24, 420), size + 6), BackgroundTransparency = 1, Font = Enum.Font.BuilderSansMedium, TextSize = size,
				TextColor3 = color, Text = text, TextTransparency = 1 }, root)
		end
		local title = label("Game", GAME.name, full and 24 or 18, full and 26 or 14, Color3.fromRGB(241, 226, 200))
		local barY = full and 82 or 52
		local wide = math.min(w - 60, full and 320 or 240)
		local track = make("Frame", { Name = "Track", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, full and 0.4 or 0.34, high / 2 + barY), Size = UDim2.fromOffset(wide, 6), BackgroundColor3 = NIGHT, BackgroundTransparency = 1 }, root)
		round(track, 1)
		local fill = make("Frame", { Name = "Fill", Size = UDim2.fromOffset(6, 6), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1 }, track)
		round(fill, 1)
		make("UIGradient", { Color = ColorSequence.new(GOLD, CREAM) }, fill)
		local status = label("Status", now, full and 18 or 16, barY + 14, Color3.fromRGB(241, 226, 200))
		local site = make("TextLabel", { Name = "Site", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, full and -26 or -10), Size = UDim2.fromOffset(200, 22), BackgroundTransparency = 1, Font = Enum.Font.BuilderSansMedium, TextSize = 16, TextColor3 = CREAM, TextTransparency = 1, Text = "kyzen7.dev" }, root)
		local skip = make("TextButton", { Name = "Skip", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, full and -24 or -10, 0, full and 60 or 10), Size = UDim2.fromOffset(76, 36), AutoButtonColor = true, BackgroundColor3 = CREAM, BackgroundTransparency = 1, Font = Enum.Font.BuilderSansBold, TextSize = 16, TextColor3 = Color3.fromRGB(35, 21, 10), TextTransparency = 1, Text = "Skip" }, root)
		round(skip, 1)
		local leave = false
		Ctx.bind(skip.Activated, function()
			leave = true
		end)
		local calm = CFG.ReduceMotion == true
		local function draw(t, share)
			for _, m in moving do
				m[1].Position = UDim2.fromOffset(m[2] + (calm and 0 or m[4] * (1 - Logic.introEase(t / long)) - m[4] / 2), m[3])
			end
			local rise = calm and 0 or (1 - Logic.introEase(t / long)) * h * 0.08
			sun.Position = UDim2.fromOffset(w * 0.78, h * 0.5 + rise)
			glow.Position = sun.Position
			for _, s in stars do
				s[1].BackgroundTransparency = 1 - math.clamp(t * 1.4, 0, 1) * (s[3] + (calm and 0 or 0.25 * math.sin(t * 1.6 + s[2])))
			end
			for i, b in bars do -- letter after letter, stroke after stroke
				local e = calm and 1 or Logic.introEase((t - 0.15 - (b[3] - 1) * 0.16 - (i % 3) * 0.06) / 0.9)
				b[1].Size = UDim2.fromOffset(math.max(b[4], b[2] * e), b[4])
				b[1].BackgroundTransparency = e <= 0 and 1 or 0
			end
			local seen = 1 - math.clamp((t - 0.5) / 0.5, 0, 1)
			title.TextTransparency, status.TextTransparency, site.TextTransparency = seen, seen, 0.25 + 0.75 * seen
			track.BackgroundTransparency, fill.BackgroundTransparency = 0.45 + 0.55 * seen, seen
			skip.BackgroundTransparency, skip.TextTransparency = 0.1 + 0.9 * seen, seen
			fill.Size = UDim2.fromOffset(math.max(6, wide * share), 6)
			for _, s in SAY do
				if share * 100 >= s[1] - 4 or s[1] == SAY[1][1] then
					now = s[2]
				end
			end
			status.Text = now
		end
		api.introDraw = draw
		task.spawn(function()
			local good, err = pcall(function()
				local t0 = os.clock()
				repeat
					local t = os.clock() - t0
					draw(t, Logic.introShare(t, long * 0.9, (done or preview) and 1 or loaded))
					task.wait()
				until leave or gone or not Farm.alive or (done or preview) and t >= long or t >= long + 15 -- never longer, whatever the script waits for
				local parts: any = {}
				for _, d in root:GetDescendants() do
					if d:IsA("GuiObject") then
						table.insert(parts, { d, d.BackgroundTransparency, d:IsA("TextLabel") or d:IsA("TextButton") })
					end
				end
				local from = os.clock()
				while not gone and not calm and os.clock() - from < 0.5 and Farm.alive do
					local k = (os.clock() - from) / 0.5
					root.BackgroundTransparency = k
					for _, p in parts do
						p[1].BackgroundTransparency = p[2] + (1 - p[2]) * k
						if p[3] then
							p[1].TextTransparency = math.max(p[1].TextTransparency, k)
						end
					end
					task.wait()
				end
			end)
			close()
			if not good then
				Ctx.log("loading screen error: " .. tostring(err))
			end
		end)
		return true
	end
	local before = Ctx.uiDestroy
	task.spawn(function() -- the panel is the last part and puts its own function here
		while Farm.alive and Ctx.uiDestroy == before do
			task.wait(0.05)
		end
		task.wait()
		done = true
	end)
	if GAME.brand and CFG.IntroOn then
		local fine, why = pcall(api.intro)
		if not fine then -- a picture must never keep the script from starting
			showing = false
			Ctx.log("loading screen error: " .. tostring(why))
		end
	end
end
end)

-- ==================== 05_game.luau ====================
Ctx.part("05_game", function()
--[[ The adapter for Car Sales 2: the only file that knows where the game keeps its data and which calls its client sends.
	Every path and payload was read from the dump of PlaceVersion 4554 (2026-12-27), sources in FACTS.md. ]]
do
	local api = Ctx :: any
	Ctx.BUILD = { placeVersion = 4554, dumped = "2026-12-27" }

	-- the page Automation shows only what Auto play needs
	Ctx.sectionTab = { General = "Interface", Files = "Interface", Pause = "Interface" }
	for _, o in Ctx.options do
		if o.tab == "Farming" then
			o.tab = Ctx.sectionTab[o.section] or o.tab
		end
	end

	-- 1. the game's own modules: prices and formulas stay right after an update
	local Global = Ctx.need(ReplicatedStorage, "Global")
	Ctx.Game.Settings = require(Ctx.need(Global, "Settings"))
	for key, name in { Resale = "ResaleEconomyV33", Buggy = "BuggyEventConfigV1", Tow = "TowJobConfigV40", Playtime = "PlaytimeConfigV65", Index = "CarIndexConfigV66", Hunt = "AbuDhariConfigV1", Season = "SeasonMissionConfigV40" } do
		local inst = Global:FindFirstChild(name)
		local ok, m = pcall(function()
			return require(inst :: any)
		end)
		if ok and type(m) == "table" then
			Ctx.Game[key] = m
		else -- an event that ended: only its own section goes without it
			Ctx.log("without " .. name)
		end
	end

	-- 2. reading
	Ctx.need(LocalPlayer, "leaderstats")
	-- the folder Skills (Level, CarsSold, MaxSellSlots) is a leftover: level 1, 0 and 2 for all nine players of the dump, whatever their level
	local ATTRIBUTES = { -- path -> folder below the player ("" = the player), attribute
		["stats/level"] = { "", "Level" }, ["stats/xp"] = { "", "Xp" }, ["land/max"] = { "LandData", "MaxVehicles" },
	}
	local function source(path): (any, string?)
		local key = Ctx.key(path)
		if key == "stats/money" then
			local folder = LocalPlayer:FindFirstChild("leaderstats")
			return folder and folder:FindFirstChild("Money"), nil
		end
		local a = ATTRIBUTES[key]
		return a and (a[1] == "" and LocalPlayer or LocalPlayer:FindFirstChild(a[1])), a and a[2]
	end
	function Ctx.val(path, default)
		local inst, attribute = source(path)
		local v = nil
		if inst then
			v = if attribute then inst:GetAttribute(attribute) else inst.Value
		end
		if v == nil then
			return default
		end
		return v
	end
	function Ctx.watch(path, fn)
		local inst, attribute = source(path)
		if not inst then
			return nil
		end
		return Ctx.bind(if attribute then inst:GetAttributeChangedSignal(attribute) else inst.Changed, function()
			Ctx.try("watch " .. Ctx.key(path), function()
				fn(Ctx.val(path))
			end)
		end)
	end
	Ctx.MONEY = { path = { "stats", "money" }, label = "Cash", resets = { "stats", "resets" } } -- this game has no reset: a big purchase must not look like one
	function api.cars(): any -- the player's own cars: { serial = Folder }
		local folder = LocalPlayer:FindFirstChild("Cars")
		return folder and folder:GetChildren() or {}
	end
	function api.pass(name): boolean
		local folder = LocalPlayer:FindFirstChild("Passes")
		return folder ~= nil and folder:GetAttribute(name) == true
	end

	-- 3. server calls. One remote of this game carries many actions, so each allowed action has a name of its own here. What is not listed
	--    cannot be sent: everything for Robux, trades, gifts, the seized shop's Buy and Bid
	local function isSlot(x)
		return typeof(x) == "Instance" and x.Parent ~= nil
	end
	local function price(x)
		return type(x) == "number" and x == x and x >= 1 and x < 1e12 and x % 1 == 0
	end
	-- the workshop's own price cards. What costs Robux, is off sale or has no price is left out, so it can never be asked for
	function api.cashCards(section): any
		local out, root = {}, ReplicatedStorage:FindFirstChild("Assets_Client")
		root = root and root:FindFirstChild("Uis")
		root = root and root:FindFirstChild("GarageUi")
		for _, f in root and root:GetChildren() or {} do
			if f:IsA("Folder") and f.Name == section then -- a button has the same name
				for _, c in f:GetChildren() do
					if c:IsA("GuiButton") and c:GetAttribute("IsForRobux") ~= true and (tonumber(c:GetAttribute("PriceInRobux")) or 0) <= 0 and c:GetAttribute("IsOffsale") ~= true then
						local level, cash = tonumber(c:GetAttribute("Level")), tonumber(c:GetAttribute("Price")) or 0
						if section == "Wrap" and cash > 0 then
							table.insert(out, { name = c.Name, price = cash })
						elseif section ~= "Wrap" and level and level >= 1 and level <= (Logic.CASH_LEVELS[section] or 0) then
							table.insert(out, { level = level })
						end
					end
				end
			end
		end
		return out
	end
	local MISSION = { ClaimDaily = true, ClaimMaster = true, ClaimAllTiers = true, ClaimPath = true }
	api.STOPS = { PlayerPlot = true } -- where the phone goes, filled below
	local CALLS: any = { -- name -> remote, first argument
		["Buy.Auth"] = { "PromptSale", "Auth", gap = 3, check = function(slot)
			return not isSlot(slot) and "no slot" or nil
		end },
		["Buy.Cancel"] = { "PromptSale", "Cancel", gap = 1, check = function(slot)
			return not isSlot(slot) and "no slot" or nil
		end },
		["Buy.Bargain"] = { "Baragin", gap = 5, check = function(offer, slot)
			return (not price(offer) or not isSlot(slot)) and "no offer" or nil
		end },
		["Car.Return"] = { "ReturnCarToDealerV136", gap = 2, check = function(serial)
			local folder = LocalPlayer:FindFirstChild("Cars")
			return not (type(serial) == "string" and folder and folder:FindFirstChild(serial)) and "not your car" or nil
		end },
		["Sell.List"] = { "PromptSell", "ListVehicle", ask = true, gap = function() -- learned from "Please wait a bit."
			return tonumber(Ctx.CFG.ListGap) or 2
		end, timeout = 8, check = function(car, amount, everywhere)
			return (not isSlot(car) or not price(amount) or everywhere ~= false) and "no car or price" or nil
		end },
		["Sell.Unlist"] = { "PromptSell", "CancelListing", ask = true, gap = 2, timeout = 8, check = function(car)
			return not isSlot(car) and "no car" or nil
		end },
		["Workshop.Install"] = { "RequestUpgrade", "Install", ask = true, gap = function()
			return tonumber(Ctx.CFG.ShopGap) or 0
		end, timeout = 8, check = function(t) -- the payload of the game's own window [12735:3458]
			local mine = LocalPlayer:FindFirstChild("Cars")
			if type(t) ~= "table" or type(t.carSerial) ~= "string" or not mine or not mine:FindFirstChild(t.carSerial) then
				return "not your car"
			end
			for _, c in api.cashCards(t.section) do
				if t.section == "Wrap" and c.name == t.upgradeName or t.section ~= "Wrap" and c.level == t.level then
					return nil
				end
			end
			return "not for cash"
		end },
		["Workshop.Fix"] = { "RequestFix", ask = true, gap = 0.5, timeout = 8 },
		["Workshop.Leave"] = { "PromptGarage", gap = 0.5, check = function(...)
			return select("#", ...) > 0 and "leaving has no arguments" or nil
		end },
		["Pc.Shutdown"] = { "PcStartup", "Shutdown", gap = 2 },
		["Phone.Travel"] = { "RequestTeleport", gap = 2, check = function(name) -- the destinations of the phone, 100 of the game's cash each
			return not (type(name) == "string" and api.STOPS[name]) and "no destination" or nil
		end },
		["Missions.Get"] = { "Missions_Get", ask = true, gap = 2 },
		["Missions.Claim"] = { "Missions_Action", gap = 1.5, check = function(t)
			return not (type(t) == "table" and MISSION[t.action]) and "not a claim" or nil
		end },
		["Daily.State"] = { "DailyLoginV61", "State", ask = true, gap = 2 },
		["Daily.Claim"] = { "DailyLoginV61", "Claim", ask = true, gap = 5 },
		["Playtime.State"] = { "PlaytimeV65", "State", ask = true, gap = 2 },
		["Playtime.Claim"] = { "PlaytimeV65", "Claim", ask = true, gap = 1.5, check = function(i)
			return type(i) ~= "number" and "no slot" or nil
		end },
		["Mystery.State"] = { "BuggyEventV1", "state", ask = true, gap = 1 },
		["Mystery.Buy"] = { "BuggyEventV1", "buy", ask = true, gap = 3, timeout = 10, check = function(bay)
			return bay == nil and "no bay" or nil
		end },
		["Mystery.Build"] = { "BuggyEventV1", "build", ask = true, gap = 5, timeout = 10 },
		["Auction.State"] = { "AuctionRequest", "GetState", ask = true, gap = 2 },
		["Auction.Bid"] = { "AuctionRequest", "Bid", ask = true, gap = 2, check = function(t)
			return not (type(t) == "table" and t.auctionId ~= nil and price(t.amount)) and "no bid" or nil
		end },
		["Seized.List"] = { "SeizedShopV130", "List", ask = true, gap = 2 },
		["Tow.State"] = { "TowJobs_ActionV40", "State", ask = true, gap = 1.5 },
		["Tow.Accept"] = { "TowJobs_ActionV40", "Accept", ask = true, gap = 2, check = function(id)
			return id == nil and "no job" or nil
		end },
		["City.Photo"] = { "TowJobs_ActionV40", "Photo", ask = true, gap = 2, timeout = 8, check = function(id)
			return type(id) ~= "string" and "no place" or nil
		end },
		["Hunt.State"] = { "AbuDhariV1", "state", ask = true, gap = 0.6, timeout = 10 }, -- the event "Where's Abu Dhari's Sera?" [12523:1165]
		["Hunt.Hint"] = { "AbuDhariV1", "hint", ask = true, gap = 0.6, timeout = 10, check = function(n)
			return n ~= nil and (type(n) ~= "number" or n < 1 or n > 5) and "no chapter" or nil
		end },
		["Hunt.Job"] = { "AbuDhariV1", "job", ask = true, gap = 0.6, timeout = 10, check = function(n)
			return (type(n) ~= "number" or n < 1 or n > 3) and "no job" or nil
		end },
		["Hunt.Gate"] = { "AbuDhariV1", "gate", ask = true, gap = 0.6, timeout = 10 },
	}
	for _, action in { "Load", "Unload", "Claim", "Cancel" } do -- [74563:1771] Request(action, Active.Id). "Reroll" and the rest are left out
		CALLS["Tow." .. action] = { "TowJobs_ActionV40", action, ask = true, gap = 1, timeout = 10, check = function(id)
			return id == nil and "no job" or nil
		end }
	end
	local Remotes = Ctx.need(ReplicatedStorage, "Remotes")
	local found: any, absent = {}, {}
	local deadline = os.clock() + 10
	local function remote(name): any -- events come and go with updates: a remote that is missing takes only its own calls away
		if found[name] == nil and not absent[name] then
			found[name] = Remotes:WaitForChild(name, math.max(0.1, deadline - os.clock()))
			if not found[name] then
				absent[name] = true
				table.insert(Ctx.stats.missing, name)
			end
		end
		return found[name]
	end
	local ALLOW: any = {}
	for name, c in CALLS do
		if remote(c[1]) then
			ALLOW[name] = { ask = c.ask, gap = c.gap, check = c.check, timeout = c.timeout }
		end
	end
	if #Ctx.stats.missing > 0 then
		Ctx.log("the game changed, missing: " .. table.concat(Ctx.stats.missing, ", "))
	end
	Ctx.allow(ALLOW, {
		fire = function(name, ...)
			local c = CALLS[name]
			if c[2] then
				found[c[1]]:FireServer(c[2], ...)
			else
				found[c[1]]:FireServer(...)
			end
		end,
		ask = function(name, ...)
			local c = CALLS[name]
			if c[2] then
				return found[c[1]]:InvokeServer(c[2], ...)
			end
			return found[c[1]]:InvokeServer(...)
		end,
	})
	function api.can(name): boolean
		return ALLOW[name] ~= nil
	end
	function api.heard(name, fn) -- what the server sends by itself; needs no START
		local r = Remotes:FindFirstChild(name)
		if r and r:IsA("RemoteEvent") then
			Ctx.bind(r.OnClientEvent, function(...)
				local args = table.pack(...)
				Ctx.try("event " .. name, function()
					fn(table.unpack(args, 1, args.n))
				end)
			end)
		end
	end
	-- a click of the player, also while the script stands still. The gate is passed before the first wait, so no job sees the switch
	function api.askNow(...): any
		local was, args, res = Farm.running, table.pack(...), nil :: any
		Farm.running = true
		task.spawn(function()
			res = table.pack(pcall(Ctx.ask, table.unpack(args, 1, args.n)))
		end)
		Farm.running = was
		Ctx.waitFor(function()
			return res ~= nil
		end, 12)
		if res and res[1] then
			return table.unpack(res, 2, res.n)
		end
		return nil, "timeout"
	end
	function api.fireNow(...): any
		local was = Farm.running
		Farm.running = true
		local ok, sent, why = pcall(Ctx.fire, ...)
		Farm.running = was
		return ok and sent, why
	end

	-- 4. places. The parts are read live; the numbers are where they stood in the measured build (4554), for a part that is not streamed in.
	--    The names in the middle are what the phone sends (73815_PhoneController), with its own words as title
	local MARKS = {
		{ "Dealership", "Dealership", Vector3.new(-415.5, 1.26, 1325.5) },
		{ "Limited stand", "LimitedStand", Vector3.new(-415.2, 1.47, 1376.5) },
		{ "Central Villas", "Neighborhood", Vector3.new(-2165.2, 1.68, -344.4) },
		{ "Seized vehicles", "SeizedVehicles", Vector3.new(2350.5, 1.49, 1659.5) },
		{ "License plates", "LicensePlates", Vector3.new(2611.4, 1.49, 1649.0) },
		{ "Old town", "OldTown", Vector3.new(620.0, 2.73, -3795.6) },
		{ "Mystery Lot", "BuggyEvent", Vector3.new(-4451.1, 2.29, 2437.6) },
		{ "Cheap warehouse", "CheapWarehouse1", Vector3.new(1591.6, 1.15, 994.9) },
		{ "Warehouse 1", "ExpensiveWarehouse1", Vector3.new(944.6, 1.38, -1781.4) },
		{ "Warehouse 2", "ExpensiveWarehouse2", Vector3.new(2504.1, 1.73, 896.6) },
		{ "Warehouse 3", "ExpensiveWarehouse3", Vector3.new(-1633.1, 1.24, 2725.5) },
		{ "Corniche Villas", "District_NW2", Vector3.new(-3117.7, 1.51, 2686.4) },
		{ "West Corniche", "District_NW1", Vector3.new(-3741.7, 1.51, 2684.1) },
		{ "West Villas", "District_W1", Vector3.new(-3361.1, 1.51, 2002.9) },
		{ "East Villas", "District_NE1", Vector3.new(4596.9, 1.51, 2655.0) },
		{ "South Villas", "District_S1", Vector3.new(693.6, 1.51, -4816.4) },
		{ "Southwest Villas", "District_SW1", Vector3.new(-3606.5, 1.51, -3121.6) },
		{ "West Dunes", "District_S2", Vector3.new(-2237.3, 1.51, -4585.8) },
		{ "Central Dunes", "District_S3", Vector3.new(125.5, 1.51, -4800.1) },
		{ "East Dunes", "District_S4", Vector3.new(1700.3, 1.51, -4667.2) },
	}
	for _, m in MARKS do
		api.STOPS[m[2]] = true
	end
	function api.markPos(name): any
		local folder = Workspace:FindFirstChild("TeleportLocations")
		local part = folder and folder:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part.Position
		end
		for _, m in MARKS do
			if m[2] == name then
				return m[3]
			end
		end
		return nil
	end
	function api.myPlot(): any
		local plots, mine = Workspace:FindFirstChild("Plots"), LocalPlayer:FindFirstChild("Plot")
		return plots and mine and mine.Value ~= "" and plots:FindFirstChild(mine.Value) or nil
	end
	function api.plotPos(): any
		local plot = api.myPlot()
		local part = plot and (plot:FindFirstChild("TpPart") or plot:FindFirstChild("Center") or plot:FindFirstChildWhichIsA("BasePart", true))
		return part and part:IsA("BasePart") and part.Position or nil
	end
	function api.homes(stop): boolean -- a part of the town with houses
		return stop == "Neighborhood" or stop == "OldTown" or string.sub(stop, 1, 9) == "District_"
	end
	function api.stops(): any -- { name, pos } of every destination of the phone
		local out, own = {}, api.plotPos()
		if own then
			table.insert(out, { name = "PlayerPlot", pos = own })
		end
		for _, m in MARKS do
			table.insert(out, { name = m[2], pos = api.markPos(m[2]) })
		end
		return out
	end
	-- Long ways. The server puts a character back that jumps far by itself (live 27.12.: hops of 400 studs ended 2,400 to 4,800 studs off, one of
	-- 332 held). The phone's teleport is made by the server, so the player goes to the stop nearest to the target that way and jumps the rest
	Ctx.FAR, Ctx.HOLD, Ctx.neverWalk = 330, 0.8, true
	local nextRide, noRide, badRides = 0, 0, 0
	api.rides = { good = 0, bad = 0 }
	function Ctx.carry(feet): boolean
		local c, root, hum = Ctx.character()
		if not c or not api.can("Phone.Travel") or os.clock() < noRide then
			return false
		end
		local best, near = nil :: any, (root.Position - feet).Magnitude * 0.75
		for _, s in api.stops() do
			local d = (s.pos - feet).Magnitude
			if d < near then
				best, near = s, d
			end
		end
		if not best then
			return false -- no stop is much nearer than the player
		end
		if hum.SeatPart then
			hum.Sit = false
			Ctx.waitFor(function()
				return hum.SeatPart == nil
			end, 1)
		end
		for _ = 1, 2 do
			Ctx.waitFor(function()
				return os.clock() >= nextRide
			end, 4)
			nextRide = os.clock() + 2.5
			local from = root.Position
			if not api.fireNow("Phone.Travel", best.name) then
				break
			end
			local there = Ctx.waitFor(function()
				local c2, now = Ctx.character()
				return c2 ~= nil and (now.Position - from).Magnitude > 100 and (now.Position - best.pos).Magnitude < 250
			end, 6, 0.1)
			if there then
				api.rides.good += 1
				badRides = 0
				task.wait(0.5) -- the map around loads
				return true
			end
		end
		api.rides.bad += 1
		badRides += 1
		if badRides >= 3 then
			badRides, noRide = 0, os.clock() + 120
			Ctx.log("the phone's teleport does not answer: direct jumps for 2 minutes")
		end
		return false
	end
	Ctx.PLACES = { { title = "My dealership", card = "Places", at = api.plotPos } }
	for _, m in MARKS do
		table.insert(Ctx.PLACES, { title = m[1], card = string.find(m[1], "arehouse") and "Warehouses" or api.homes(m[2]) and "Neighborhoods" or "Places", at = function()
			return api.markPos(m[2])
		end })
	end

	-- what a dealer takes from this player: the pass Elite Seller and sales of the game lower it (74572_PriceRangeClientV41 BuyerPrice)
	function api.buyerPrice(price): number
		local set = Ctx.Game.Settings.EliteSellerV41
		if api.pass("EliteSeller") then
			price = math.floor(price * (1 - math.clamp(type(set) == "table" and tonumber(set.DealerDiscount) or 0.1, 0, 0.5)))
		end
		local off, ends = tonumber(ReplicatedStorage:GetAttribute("AdminEventDiscountV134")) or 0, tonumber(ReplicatedStorage:GetAttribute("AdminEventDiscountUntilV134")) or 0
		if off > 0 and ends > math.floor(Workspace:GetServerTimeNow()) then
			price = math.floor(price * (1 - math.clamp(off, 0, 50) / 100))
		end
		return price
	end

	-- 5. report
	Ctx.REPORT = {
		money = { { name = "Cash", path = { "stats", "money" } } },
		marks = { { name = "Level", path = { "stats", "level" }, step = 5 } },
		requests = {
			["Buy.Auth"] = "down stats/money", ["Buy.Cancel"] = "-", ["Buy.Bargain"] = "-", ["Car.Return"] = "-", ["Sell.List"] = "-", ["Sell.Unlist"] = "-", ["Pc.Shutdown"] = "-", ["Workshop.Install"] = "-", ["Workshop.Fix"] = "-", ["Workshop.Leave"] = "-", ["Phone.Travel"] = "-",
			["Missions.Get"] = "-", ["Missions.Claim"] = "change stats/money | change stats/xp", ["Daily.State"] = "-", ["Daily.Claim"] = "-", ["Playtime.State"] = "-", ["Playtime.Claim"] = "-",
			["Mystery.State"] = "-", ["Mystery.Buy"] = "down stats/money", ["Mystery.Build"] = "-", ["Auction.State"] = "-", ["Auction.Bid"] = "-", ["Seized.List"] = "-", ["Tow.State"] = "-", ["Tow.Accept"] = "-", ["Tow.Load"] = "-", ["Tow.Unload"] = "-", ["Tow.Claim"] = "-", ["Tow.Cancel"] = "-", ["City.Photo"] = "-", ["Hunt.State"] = "-", ["Hunt.Hint"] = "-", ["Hunt.Job"] = "-", ["Hunt.Gate"] = "-",
		},
		record = { { "stats", "money" }, { "stats", "level" }, { "stats", "xp" }, { "land", "max" } },
		quiet = 86400, -- cash of a car dealer stands still for hours when nobody sells
	}
end
end)

-- ==================== 10_core.luau ====================
Ctx.part("10_core", function()
do
	local MONEY = Ctx.MONEY
	if not MONEY then -- a game without one main currency, or an adapter that is not finished: no pace and no money line, the rest goes on
		return
	end
	-- growth in decades: right for games whose numbers explode, where "per second" says nothing after a minute -----------------
	local samples = {}
	local resetAt = -math.huge -- the last real reset
	-- income per second: right for games with plain numbers, and what a payback time is computed from. Only the rises count: a purchase that
	-- takes all the money is no reset. (It was one here once: a farm that buys every few seconds never got a number.)
	local marks, sum, plain, before = {}, 0, 0, nil
	local spentAt = -math.huge -- the last time the money went down without a reset
	local function note() -- on every change, and by the clock where the game gives no signal
		local now = Ctx.num(MONEY.path)
		if before and now > before and now ~= math.huge then
			sum += now - before
			plain += (now - before) / Ctx.boosted()
		elseif before and now < before then
			spentAt = os.clock()
		end
		before = now
	end
	if Ctx.watch then
		Ctx.watch(MONEY.path, note)
	end
	Ctx.ticker("income", 0.5, note)
	local resets = MONEY.resets and Ctx.val(MONEY.resets)
	local function wasReset(fell) -- the game's own counter says it. Without one: more than 90% of the money is gone
		if not MONEY.resets then
			return fell
		end
		local n = Ctx.val(MONEY.resets)
		local changed = n ~= resets
		resets = n
		return changed
	end
	Ctx.ticker("cashRate", 5, function()
		local now, last, lg = os.clock(), samples[#samples], Ctx.lg(MONEY.path)
		local reset = wasReset(last ~= nil and lg < last.lg - 1)
		if reset then
			resetAt, spentAt = now, -math.huge
			table.clear(samples) -- the new life can have more money at the first look than the old one had after a purchase
		end
		Logic.addSample(samples, now, lg, 60)
		if reset and MONEY.resets or marks[1] and now - marks[#marks].t > 20 then -- another life, or the farm stood still
			table.clear(marks)
		end
		table.insert(marks, { t = now, sum = sum, plain = plain })
		while marks[2] and marks[2].t <= now - 60 do
			table.remove(marks, 1)
		end
	end)
	local function fresh(list)
		local last = list[#list]
		return last ~= nil and os.clock() - last.t <= 20
	end
	function Ctx.cashRate() -- decades a minute over the last minute, 0 when unknown
		return fresh(samples) and Logic.decadesPerMin(samples, 15) or 0
	end
	-- money per second over the last minute, spending left out; nil while nobody can tell (also for amounts beyond 1e308).
	-- withoutBoosts = true: what comes in when potions and events (Ctx.boost) are over, the number to plan with
	function Ctx.income(withoutBoosts)
		return before ~= math.huge and fresh(marks) and Logic.earnedPerSec(marks, 10, withoutBoosts and "plain" or "sum") or nil
	end
	-- for the panel: decades per minute without the climb back after a reset. nil while nobody can tell: too few samples or still climbing
	local CLIMB = 60 -- x10 per second
	local function paceRaw()
		return fresh(samples) and Logic.paceNow(samples, 15, 9.5) or nil -- samples come every 5 s
	end
	local function justSpent() -- the balance climbs back after a purchase, which is no growth: Ctx.income() says the truth then
		return Ctx.income() ~= nil and os.clock() - spentAt <= 60
	end
	function Ctx.cashPace()
		local r = paceRaw()
		return r and r < CLIMB and not justSpent() and r or nil
	end
	function Ctx.cashPaceText()
		local r = paceRaw()
		if r and r >= CLIMB or not r and os.clock() - resetAt < 60 then
			return "catching up after a reset"
		end
		local perSec = Ctx.income()
		-- slower than x10 a minute: an amount per second says more. After a purchase the balance climbs back from the bottom, which is no growth:
		-- the panel said "x10 every 26s" next to "18h22m to go"
		local spent = justSpent()
		if perSec and perSec > 0 and (spent or not r or r < 1) then
			return Logic.fmtLg(Ctx.lg(perSec)) .. " a second"
		elseif r and not spent then
			return Logic.paceText(r)
		end
		return perSec and "not growing" or "measuring the pace"
	end
	Ctx.row(MONEY.label, function()
		return Logic.fmtLg(Ctx.lg(MONEY.path)) .. (Farm.running and ", " .. Ctx.cashPaceText() or "")
	end)
end
end)

-- ==================== 20_farm.luau ====================
Ctx.part("20_farm", function()
do
	-- Spending, the pages' common list, home page. Every section has a switch of its own; what costs cash is off by default
	local api = Ctx :: any
	local MONEY = Ctx.MONEY.path
	if Logic.HUB_NOTIFY then
		for i, kind in { "Cars", "Auctions", "Events" } do
			table.insert(Logic.HUB_NOTIFY, i, kind)
		end
	end
	Ctx.option({ tab = "Farming", section = "Buying and selling", kind = "choice", key = "KeepCash", default = 25000, title = "Always keep", order = 1,
		hint = "Your cash never goes below this", values = Logic.cashSteps("Nothing", 1e3) })
	local L = "Spending limit"
	Ctx.option({ tab = "Auctions", section = L, kind = "choice", key = "SpendLimit", default = 100000, title = "Spend at most", order = 1,
		hint = "Bids and covered cars, not Auto play", values = Logic.cashSteps("No limit", 1e4) })
	Ctx.setting("SoldEver", 0) -- the game keeps no count that a player can see
	Ctx.setting("SpentSoFar", 0)
	Ctx.option({ tab = "Auctions", section = L, kind = "info", title = "Spent so far", order = 3, fn = function()
		return Logic.cash(CFG.SpentSoFar) .. (CFG.SpendLimit > 0 and " of " .. Logic.cash(CFG.SpendLimit) or "")
	end })
	Ctx.option({ tab = "Auctions", section = L, kind = "button", title = "Count from zero", verb = "Reset", hint = "Starts the spending limit again", order = 4, fn = function()
		CFG.SpentSoFar = 0
		Ctx.saveSettings()
		return "The limit starts again", "good"
	end })

	function api.may(key): boolean -- the switch of the section, while START is on
		return Farm.running and (key == nil or CFG[key] == true)
	end
	function api.maySpend(cost): (boolean, string?)
		return Logic.maySpend(cost, Ctx.num(MONEY), CFG.SpentSoFar, CFG.SpendLimit, CFG.KeepCash)
	end
	function api.spent(cost) -- kept in the settings: a change of server does not start the limit again
		CFG.SpentSoFar += math.max(0, cost)
		Ctx.saveSettings()
	end
	-- runs beside everything, also without START; for what only looks
	function api.always(name, every, fn)
		task.spawn(function()
			while Farm.alive do
				Ctx.try(name, fn)
				task.wait(type(every) == "function" and every() or every)
			end
		end)
	end
	-- a state the server is asked for: at once after START, then every `every` seconds. api.ask(name) for a click
	function api.poll(name, every, call, take)
		local at, silent = -math.huge, 0
		Ctx.ticker(name, 1, function()
			if api.may() and api.can(call) and os.clock() - at >= math.min(every * 2 ^ silent, math.max(every, 900)) then
				at = os.clock()
				local t = Ctx.ask(call)
				if type(t) == "table" then
					silent = 0
					take(t)
				elseif Farm.running then -- no answer: it is asked less and less often
					silent = math.min(silent + 1, 6)
				end
			end
		end)
		return function(): (string, string) -- the button "Refresh"
			local t, why = api.askNow(call)
			if type(t) == "table" then
				take(t)
				return "Up to date", "good"
			end
			return why == "early" and "One moment, that was just asked" or "The server did not answer", "warn"
		end
	end
	local pinged = 0
	function api.alert(kind, text, tone) -- a message, a line in the log and, if wanted, a sound
		Ctx.log(text)
		if Ctx.news then -- the panel loads last
			Ctx.news(kind, text, tone or "good", 8)
		end
		if CFG.AlertSound and Ctx.allowed("HubNotifyOff", kind) and os.clock() - pinged > 1 then
			pinged = os.clock()
			pcall(function()
				local s: any = Instance.new("Sound")
				s.SoundId = "rbxasset://sounds/electronicpingshort.wav" -- comes with every Roblox client
				s.Volume = 0.6
				game:GetService("SoundService"):PlayLocalSound(s)
				task.delay(3, function()
					s:Destroy()
				end)
			end)
		end
	end
	Ctx.option({ tab = "Interface", section = "Notifications", kind = "toggle", key = "AlertSound", default = true, title = "Sound with alerts", hint = "For rare cars, auctions and events" })

	-- a list on a page. o = { title, order, max, empty, buttons = { { "Go" }, { "Buy", confirm = true, style = "accent" } }, note = fn, rows = fn }
	-- a row = { title, sub, value, under, tone, valueTone, share, act = { fn, fn } }; without fn that button is not there
	function api.table(p, o): any
		local H = api.Hub
		local put, text, box = H.put, H.text, H.box
		local INNER, HIGH, VALUE, BUTTON = 14, 58, 104, 58
		local body = H.card(o.below and p.below or p.wide, o.title, o.order or 1)
		local note = o.note and text(body.Parent.Title, "small", { Name = "Note", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0.6, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right })
		local pick, picked = nil :: any, nil :: any -- o.pick = key of a choice: a dropdown above the list
		for _, x in o.pick and Ctx.options or {} do
			picked = x.key == o.pick and x or picked
		end
		if picked then
			local bar = box({ Name = "Pick", LayoutOrder = 0, Size = UDim2.new(1, 0, 0, 48), Parent = body })
			text(bar, "small", { Name = "By", Text = picked.title, Position = UDim2.fromOffset(INNER - 4, 0), Size = UDim2.fromOffset(60, 44), TextYAlignment = Enum.TextYAlignment.Center })
			pick = H.dropdown(bar, picked, { Position = UDim2.fromOffset(INNER + 58, 4), Size = UDim2.new(1, -2 * INNER - 54, 0, 36) })
		end
		local none = text(body, "small", { Name = "None", LayoutOrder = 9999 })
		H.pad(INNER - 4, 0, INNER, 14).Parent = none
		local pool: any = {}
		local function make(i): any
			local w: any = { buttons = {} }
			local f = box({ Name = "R" .. i, LayoutOrder = i, Size = UDim2.new(1, 0, 0, HIGH), Parent = body })
			w.frame = f
			H.new("Frame", { Name = "Hairline", Position = UDim2.fromOffset(INNER - 4, 0), Size = UDim2.new(1, -2 * (INNER - 4), 0, 1), BackgroundColor3 = "line", Parent = f })
			w.mark = H.new("Frame", { Name = "Mark", Position = UDim2.fromOffset(INNER - 4, 14), Size = UDim2.fromOffset(4, HIGH - 28), BackgroundColor3 = "faint", Parent = f }, { H.corner(2) })
			w.title = text(f, "body", { Name = "Title", Font = H.BOLD, Position = UDim2.fromOffset(INNER + 8, 10), Size = UDim2.new(1, -200, 0, 18) })
			w.sub = text(f, "small", { Name = "Sub", Position = UDim2.fromOffset(INNER + 8, 30), Size = UDim2.new(1, -200, 0, 18) })
			w.value = text(f, "body", { Name = "Value", Font = H.BOLD, AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(VALUE, 18), TextXAlignment = Enum.TextXAlignment.Right })
			w.under = text(f, "small", { Name = "Under", AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(VALUE, 16), TextXAlignment = Enum.TextXAlignment.Right })
			for n, b in o.buttons or {} do
				w.buttons[n] = H.button(f, { Name = "B" .. n, name = b[1], text = b[1], style = b.style or "plain", confirm = b.confirm, AnchorPoint = Vector2.new(1, 0.5), Size = UDim2.fromOffset(BUTTON, 32), TextSize = 16, fn = function()
					local act = w.row and w.row.act and w.row.act[n]
					if act then
						return act()
					end
					return nil
				end })
			end
			if o.bars then
				w.set, w.bar = H.bar(f, { Name = "Bar", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, INNER + 8, 1, -4), Size = UDim2.new(1, -2 * INNER - 4, 0, 4) })
			end
			pool[i] = w
			return w
		end
		local function paint()
			local list = o.rows() or {}
			if pick then
				pick()
			end
			local slim = (p.narrow() and p.width() or p.width() * 2 + 12) < 470 -- a phone: names take the whole width, value and buttons get a line of their own
			local most = math.min(#list, type(o.max) == "function" and o.max() or o.max or 12)
			for i = 1, most do
				local r, w = list[i], pool[i] or make(i)
				w.row = r
				local right = INNER - 4
				local low = slim and (r.value ~= nil or r.act ~= nil)
				put(w.frame, "Size", UDim2.new(1, 0, 0, low and 102 or HIGH))
				put(w.mark, "Size", UDim2.fromOffset(4, (low and 102 or HIGH) - 28))
				for n = #w.buttons, 1, -1 do
					local b = w.buttons[n]
					local there = r.act ~= nil and r.act[n] ~= nil
					put(b, "Visible", there)
					if there then
						put(b, "Size", UDim2.fromOffset(BUTTON, low and 36 or 32))
						put(b, "Position", low and UDim2.new(1, -right, 0, 74) or UDim2.new(1, -right, 0.5, 0))
						right += BUTTON + 6
					end
				end
				local sub = tostring(r.sub or "")
				put(w.value, "Visible", r.value ~= nil)
				put(w.under, "Visible", r.value ~= nil)
				if r.value ~= nil then
					local side = low and Enum.TextXAlignment.Left or Enum.TextXAlignment.Right
					put(w.value, "TextXAlignment", side)
					put(w.under, "TextXAlignment", side)
					put(w.value, "AnchorPoint", Vector2.new(low and 0 or 1, 0))
					put(w.under, "AnchorPoint", Vector2.new(low and 0 or 1, 0))
					put(w.value, "Size", low and UDim2.new(1, -right - INNER - 12, 0, 18) or UDim2.fromOffset(VALUE, 18))
					put(w.under, "Size", low and UDim2.new(1, -right - INNER - 12, 0, 16) or UDim2.fromOffset(VALUE, 16))
					put(w.value, "Position", low and UDim2.fromOffset(INNER + 8, 56) or UDim2.new(1, -right - 4, 0, 10))
					put(w.under, "Position", low and UDim2.fromOffset(INNER + 8, 76) or UDim2.new(1, -right - 4, 0, 31))
					put(w.value, "Text", tostring(r.value))
					put(w.under, "Text", tostring(r.under or ""))
					H.color(w.value, "TextColor3", "text")
					H.color(w.under, "TextColor3", r.valueTone or "soft")
					right += VALUE + 10
				end
				if low then
					right = INNER - 4
				end
				put(w.title, "Text", tostring(r.title))
				put(w.title, "Size", UDim2.new(1, -right - INNER - 12, 0, 18))
				put(w.sub, "Text", sub)
				put(w.sub, "Size", UDim2.new(1, -right - INNER - 12, 0, 18))
				if r.color then
					put(w.mark, "BackgroundColor3", r.color)
				else
					H.color(w.mark, "BackgroundColor3", r.tone or "faint")
				end
				if w.set then
					put(w.bar, "Visible", r.share ~= nil)
					w.set(r.share or 0, (r.share or 0) >= 1 and "good" or "accent")
				end
				put(w.frame, "Visible", true)
			end
			for i = most + 1, #pool do
				pool[i].row = nil
				put(pool[i].frame, "Visible", false)
			end
			put(none, "Visible", #list == 0)
			put(none, "Text", type(o.empty) == "function" and o.empty() or o.empty or "Nothing here right now.")
			if note then
				put(note, "Text", tostring(o.note(#list, most) or ""))
			end
		end
		return paint
	end
	-- a page made of such lists. build = fn(p) -> list of paint functions
	api.pageList = {}
	function api.page(id, build) -- the panel library loads later (95): 96_lists hands these over
		table.insert(api.pageList, { id = id, build = build })
	end

	-- Home and Progress: each section adds its own goals and numbers
	local goalFns, tileFns = {}, {}
	function api.addGoals(fn)
		table.insert(goalFns, fn)
	end
	function api.addTiles(fn)
		table.insert(tileFns, fn)
	end
	local function gather(fns): any
		local out: any = {}
		for _, fn in fns do
			local ok, list = pcall(fn)
			for _, x in ok and list or {} do
				table.insert(out, x)
			end
		end
		return out
	end
	local CASH_STEPS = { 1e4, 5e4, 1e5, 2.5e5, 5e5, 1e6, 2.5e6, 5e6, 1e7, 2.5e7, 5e7, 1e8, 2.5e8, 5e8, 1e9, 1e10, 1e11, 1e12 }
	local SOLD_STEPS = { 1, 5, 10, 25, 50, 100, 200, 350, 600, 1000, 2500, 5000, 10000, 50000 }
	api.addGoals(function()
		local out: any = {}
		local cash, sold = Ctx.num(MONEY), CFG.SoldEver
		local a, b = Logic.nextStep(cash, CASH_STEPS), Logic.nextStep(sold, SOLD_STEPS)
		if a then
			table.insert(out, { name = "Reach " .. Logic.cash(a), what = "Cash", have = cash, need = a, group = "Trading" })
		end
		if b then
			table.insert(out, { name = ("Sell %s cars"):format(Logic.commas(b)), what = "Cars sold", have = sold, need = b, group = "Trading" })
		end
		return out
	end)
	api.addTiles(function()
		return { { "Level", Ctx.num({ "stats", "level" }) }, { "Your cars", ("%d of %d"):format(#api.cars(), Ctx.num({ "land", "max" })) } }
	end)
	api.home = {
		goals = function()
			return gather(goalFns)
		end,
		tiles = function()
			return gather(tileFns)
		end,
	}
	Ctx.job("watching", 950, function()
		Farm.phase = CFG.AutoPlay and "looking for deals: " .. (api.flip and api.flip.why and api.flip.why() or "reading the market") or "free rewards only, Auto play is off"
		return true
	end)
end
end)

-- ==================== 22_market.luau ====================
Ctx.part("22_market", function()
do
	-- every car for sale: list, filters, alerts, where they stand, tags through walls. Reads only what the game shows this client anyway
	local api = Ctx :: any
	local Cars = Ctx.Game.Settings.Cars
	local CollectionService = game:GetService("CollectionService")
	local market: any = { list = {}, by = {}, places = {}, first = true, restocks = 0 }
	api.market = market

	-- where the cars stand: known only near the player, so every place that was seen once is remembered
	local FILE = GAME.slug .. "_slots.json"
	local dirty, savedAt = false, os.clock()
	pcall(function()
		if isfile(FILE) then
			for name, v in Ctx.HttpService:JSONDecode(readfile(FILE)) do
				if type(name) == "string" and type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" and type(v[3]) == "number" then
					market.places[name] = Vector3.new(v[1], v[2], v[3])
				end
			end
		end
	end)
	local function savePlaces()
		if dirty and writefile then
			dirty, savedAt = false, os.clock()
			local t = {}
			for name, v in market.places do
				t[name] = { math.round(v.X * 10) / 10, math.round(v.Y * 10) / 10, math.round(v.Z * 10) / 10 }
			end
			pcall(function()
				writefile(FILE, Ctx.HttpService:JSONEncode(t))
			end)
		end
	end
	Ctx.cleanup(savePlaces)
	local function posOf(inst): any
		if inst == nil then
			return nil
		elseif inst:IsA("BasePart") then
			return inst.Position
		elseif inst:IsA("Model") then
			return inst:GetPivot().Position
		end
		return nil
	end
	local function learn(name, at)
		if at and at.Magnitude < 1e5 then
			local old = market.places[name]
			if not old or (old - at).Magnitude > 3 then
				market.places[name] = at
				dirty = true
			end
		end
	end
	function api.slotPos(name): any
		local r = market.by[name]
		return r and posOf(r.slot:FindFirstChild("NpcSlot") or r.slot:FindFirstChild("CarSlot")) or market.places[name]
	end

	function api.percent(): number
		return Logic.sellPercent(Ctx.num({ "stats", "level" }, 1), api.pass("BargainSkill"))
	end
	function api.carName(key, car): (string, string?)
		local shown = tostring(car and car.engName or key)
		local real = Logic.realName and Logic.realName(key) or nil
		return CFG.RealNames and real or shown, real
	end
	local tiers = Logic.tiersOf(Ctx.Game.Index)
	if Ctx.Game.Index and not tiers then
		Ctx.log("the rarity steps of the game changed: using those of build 4554")
	end
	local function read(slot): any
		local key, price = slot:GetAttribute("CarName"), tonumber(slot:GetAttribute("Price"))
		if type(key) ~= "string" or key == "" or not price or price <= 0 or price ~= price or price == math.huge then
			return nil
		end
		local car = Cars[key]
		if type(car) ~= "table" then
			return nil
		end
		local broken = slot:GetAttribute("IsBroken")
		broken = broken == true or broken == "Broken"
		local user = tostring(slot:GetAttribute("CurrentUser") or "")
		price = api.buyerPrice(price) -- with the player's own discount
		local r: any = Logic.deal(car, price, api.percent(), broken)
		local title, real = api.carName(key, car)
		r.slot, r.name, r.key, r.car, r.price, r.broken = slot, slot.Name, key, car, price, broken
		r.scam = slot:GetAttribute("isScammer") == true -- never seen true, the client does not read it
		r.title, r.real, r.year = title, real, tonumber(slot:GetAttribute("Year")) or tonumber(car.Year) or 0
		r.mileage = tonumber(slot:GetAttribute("Mileage")) or 0
		r.house = slot:GetAttribute("HouseCarV42") == true
		r.busy = user ~= "" and user ~= LocalPlayer.Name and user ~= tostring(LocalPlayer.UserId) or slot:GetAttribute("IsLoaded") == false
		r.rank = Logic.carRank(car, slot:GetAttribute("IsForceSpawnLimited") == true, tiers)
		r.weight = tonumber(car.Rarity) or 0
		r.id = key .. "/" .. tostring(slot:GetAttribute("Serial") or "") .. "/" .. price
		return r
	end
	function api.slotNow(name): any -- the same slot, read again right now
		local r = market.by[name]
		return r and r.slot.Parent and read(r.slot) or nil
	end
	local function folder(): any
		return Workspace:FindFirstChild("CarSlots") or Workspace:FindFirstChild("Slots")
	end

	-- alerts
	local T = "Market"
	local FROM = {}
	for i, name in Logic.RANKS do
		FROM[i] = { i, name }
	end
	Ctx.option({ tab = T, section = "Alerts", kind = "toggle", key = "AlertRare", default = true, title = "Rare cars", tells = true, hint = "A message when one comes up for sale", order = 1 })
	Ctx.option({ tab = T, section = "Alerts", kind = "choice", key = "AlertTier", default = 3, title = "From", needs = "AlertRare", order = 2,
		values = table.move(FROM, 2, #FROM, 1, {}) })
	Ctx.option({ tab = T, section = "Alerts", kind = "toggle", key = "AlertDeal", default = true, title = "Good deals", tells = true, hint = "When the likely profit is high", order = 3 })
	Ctx.option({ tab = T, section = "Alerts", kind = "slider", key = "AlertShare", default = 25, min = 5, max = 80, step = 1, unit = "%", title = "Profit from", needs = "AlertDeal", order = 4 })
	Ctx.option({ tab = T, section = "Alerts", kind = "text", key = "AlertWords", default = "", title = "Cars I look for", placeholder = "supra, m3, patrol", hint = "Names with commas between them", order = 5 })
	Ctx.option({ tab = T, section = "Alerts", kind = "toggle", key = "AlertRestock", default = true, title = "New cars at the dealership", tells = true, order = 6 })
	Ctx.option({ tab = T, section = "List", kind = "choice", key = "MarketSort", default = "Best profit", title = "Sort by", order = 1,
		values = { { "Best profit", "Most profit" }, { "Cheapest", "Price: low to high" }, { "Most expensive", "Price: high to low" }, { "Best margin", "Cheap for its value" }, { "Lowest mileage", "Lowest mileage" }, { "Rarest", "Rarest" }, { "Newest here", "Newest here" } } })
	Ctx.option({ tab = T, section = "List", kind = "choice", key = "MarketSource", default = "All", title = "Where", values = { "All", "Dealership", "Houses" }, order = 2 })
	Ctx.option({ tab = T, section = "List", kind = "choice", key = "MarketTier", default = 1, title = "Rarity from", order = 3,
		values = FROM })
	Ctx.option({ tab = T, section = "List", kind = "choice", key = "MarketMax", default = 0, title = "Price up to", values = Logic.cashSteps("Any price", 1e4), order = 4 })
	Ctx.option({ tab = T, section = "List", kind = "text", key = "MarketWords", default = "", title = "Search", placeholder = "Name of a car", order = 5 })
	Ctx.option({ tab = T, section = "List", kind = "toggle", key = "MarketBroken", default = true, title = "Show broken cars", order = 6 })
	Ctx.option({ tab = T, section = "List", kind = "toggle", key = "MarketBusy", default = false, title = "Show cars in a deal", hint = "Another player talks to that seller", order = 7 })
	Ctx.option({ tab = T, section = "List", kind = "toggle", key = "RealNames", default = true, title = "Real car names", hint = "Off shows the names of the game", order = 8 })
	Ctx.option({ tab = T, section = "List", kind = "slider", key = "MarketRows", default = 15, min = 5, max = 50, step = 1, title = "Cars in the list", order = 9 })

	local told: any = {} -- id -> true
	local function news(r): any -- the message about a car nobody was told about yet
		if told[r.id] or r.busy then
			return nil
		end
		local why = nil
		if Logic.wanted(r.title .. " " .. r.key .. " " .. (r.real or ""), CFG.AlertWords, false) then
			why = "you look for it"
		elseif CFG.AlertRare and r.rank >= CFG.AlertTier then
			why = Logic.RANKS[r.rank]
		elseif CFG.AlertDeal and r.share * 100 >= CFG.AlertShare then
			why = ("about %s profit"):format(Logic.cash(r.profit))
		end
		if why then
			told[r.id] = true
			return ("%s for %s, %s"):format(r.title, Logic.cash(r.price), why)
		end
		return nil
	end
	local function scan()
		local f = folder()
		local list, by, now = {}, {}, os.clock()
		for _, slot in f and f:GetChildren() or {} do
			local r = read(slot)
			if r then
				local old = market.by[r.name]
				r.since = old and old.id == r.id and old.since or now
				r.fresh = not market.first and r.since == now
				table.insert(list, r)
				by[r.name] = r
				learn(r.name, posOf(slot:FindFirstChild("NpcSlot") or slot:FindFirstChild("CarSlot")))
			end
		end
		market.list, market.by = list, by
		for _, model in CollectionService:GetTagged("4Sale") do -- the car itself, when the seller is not loaded yet
			local name = string.gsub(model.Name, "Car", "", 1)
			if by[name] then
				by[name].model = model
				if not market.places[name] then
					learn(name, posOf(model))
				end
			end
		end
		if #list > 0 and Ctx.news then -- the panel loads last; before that nobody would see it
			local found = {}
			for _, r in list do -- at the first look too: a rare car that is already there is news as well
				local line = news(r)
				if line then
					table.insert(found, { line, r })
				end
			end
			if #found > 3 then -- the first look or a restock: one message, the rest is in the list and in the log
				table.sort(found, function(a, b)
					return a[2].profit > b[2].profit
				end)
				for i = 2, #found do
					Ctx.log(found[i][1])
				end
				api.alert("Cars", ("%s. %d more on the Market page"):format(found[1][1], #found - 1))
			else
				for _, x in found do
					api.alert("Cars", x[1])
				end
			end
			market.first = false
		end
		if dirty and now - savedAt > 30 then
			savePlaces()
		end
	end
	market.scan = scan
	api.always("market", 1, scan)

	-- houses nobody was near yet. Every restock puts cars at other houses, so each is looked for again, twice at most until the next one
	local tried: any, toured = {}, false
	function market.again()
		table.clear(tried)
		toured = false
	end
	function market.findable(r): boolean
		return CFG.AutoFind == true and (tried[r.name] or 0) < 2
	end
	function market.lost(): (any, number) -- the best car at a house not known yet, and how many there are
		local best, n = nil :: any, 0
		for _, r in market.list do
			if r.house and not api.slotPos(r.name) and market.findable(r) then
				n += 1
				if not best or r.profit > best.profit then
					best = r
				end
			end
		end
		return best, n
	end
	-- the way around a point: every step stays below the 330 studs that hold (live 27.12.: 400 were undone)
	local RING = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }
	function market.look(r, going): boolean -- goes there and looks around until this house is loaded. The others on the way are learned, too
		tried[r.name] = (tried[r.name] or 0) + 1
		local function seen(): boolean
			return api.slotPos(r.name) ~= nil
		end
		local function done(): boolean
			return seen() or not going()
		end
		local function around(pos, far)
			for _, d in RING do
				local _, root = Ctx.character()
				if done() or not root then
					return
				end
				Ctx.settle(root, CFrame.new(pos + Vector3.new(d[1] * far, 45, d[2] * far)), going)
				Ctx.waitFor(done, 0.5, 0.1)
			end
		end
		local beside = Logic.nextHouse(r.name, market.places)
		if beside and tried[r.name] > 1 then -- from another side this time
			beside = Logic.nextHouse(r.name, market.places, beside) or beside
		end
		if beside then
			local pos = market.places[beside]
			if Ctx.travel(pos + Vector3.new(3, 0, 3)) then
				Ctx.waitFor(done, 2, 0.1)
				around(pos, 200)
			end
		elseif not toured then
			toured = true
			for _, stop in api.stops() do
				if done() then
					break
				elseif api.homes(stop.name) and Ctx.travel(Ctx.ground(stop.pos)) then
					Ctx.waitFor(done, 1.5, 0.1)
					around(stop.pos, 280)
				end
			end
		end
		scan()
		return seen()
	end
	function market.forget(name) -- nobody stands at the remembered place
		local r = market.by[name]
		if r and not posOf(r.slot:FindFirstChild("NpcSlot") or r.slot:FindFirstChild("CarSlot")) and market.places[name] then
			market.places[name] = nil
			dirty = true
		end
	end

	-- restock: the flag of the game; the label with the countdown exists only in some places of the map
	local function resetting(): any
		local g = ReplicatedStorage:FindFirstChild("Global")
		local v = g and g:FindFirstChild("GameValues")
		return v and v:FindFirstChild("ShopResetting") or nil
	end
	local flag = resetting()
	if flag then
		Ctx.bind(flag.Changed, function()
			market.resetAt = flag.Value == true and os.clock() or nil
			if flag.Value == false then
				market.again()
				market.restocks += 1
				market.restockAt = os.clock()
				if CFG.AlertRestock then
					api.alert("Cars", "The dealership has new cars", "info")
				end
			end
		end)
	end
	function market.refilling(): boolean -- 2 minutes at most, should the flag ever hang
		return market.resetAt ~= nil and os.clock() - market.resetAt < 120
	end
	local function restockText(): string
		if flag and flag.Value == true then
			return "refreshing now"
		end
		local timer = Workspace:FindFirstChild("DealershipResetTimer")
		local label = timer and timer:FindFirstChildWhichIsA("TextLabel", true)
		local left = label and string.match(label.Text, "%d+:%d+")
		if left then
			return "in " .. left
		end
		return market.restockAt and Logic.clock(os.clock() - market.restockAt) .. " ago" or "not seen yet"
	end

	-- going there
	local function near(r): any
		local at = api.slotPos(r.name)
		return at and at + Vector3.new(3, 0, 3) or nil
	end
	function api.goSlot(r): (string, string)
		local feet = near(r)
		if not feet then
			if r.house then
				return "This house was not seen yet. Use Find the houses once", "warn"
			end
			local mark = api.markPos("Dealership")
			local ok, text = api.quietTrip("the dealership", mark and Ctx.ground(mark))
			if not ok then
				return text, "warn"
			end
			Ctx.waitFor(function()
				feet = near(r)
				return feet ~= nil
			end, 4, 0.2)
			if not feet then
				return "The car is not loaded yet, try again", "warn"
			end
		end
		local ok, text = api.quietTrip(r.title, Ctx.ground(feet))
		return text, ok and "good" or "warn"
	end
	local surveying = false
	Ctx.option({ tab = T, section = "Houses", kind = "button", title = "Find the houses", verb = "Find", order = 2,
		hint = "Visits every neighborhood once, about 1 minute", fn = function()
			if surveying then
				surveying = false
				return "Stopped", "info"
			elseif Farm.running then
				return "Press STOP first", "warn"
			end
			local c, root = Ctx.character()
			if not c then
				return "Wait until your character is back", "warn"
			end
			surveying = true
			local home, missing = root.Position - Vector3.new(0, 3, 0), 1
			local function look(): boolean -- true = go on
				missing = 0
				for _, r in market.list do
					missing += r.house and not market.places[r.name] and 1 or 0
				end
				return missing > 0 and surveying and Farm.alive and root.Parent ~= nil and not Farm.running
			end
			local function going(): boolean
				return surveying and Farm.alive and not Farm.running
			end
			for _, stop in api.stops() do
				if api.homes(stop.name) and look() then
					api.quietTrip(stop.name, stop.pos)
					task.wait(1.5)
					for _, d in RING do -- a look around, in the air
						if not look() then
							break
						end
						Ctx.settle(root, CFrame.new(stop.pos + Vector3.new(d[1] * 280, 45, d[2] * 280)), going)
						task.wait(0.3)
					end
				end
			end
			look()
			surveying = false
			if not Farm.running and Farm.alive then
				api.quietTrip("where you were", home)
			end
			savePlaces()
			return missing == 0 and "Every house with a car is known now" or ("%d houses are still unknown"):format(missing), missing == 0 and "good" or "info"
		end })
	Ctx.option({ tab = T, section = "Houses", kind = "info", title = "Known places", order = 1, fn = function()
		local n = 0
		for _, r in market.list do
			n += market.places[r.name] and 1 or 0
		end
		return ("%d of %d cars"):format(n, #market.list)
	end })

	-- the page
	local function shown(): any
		return Logic.marketList(market.list, { sort = CFG.MarketSort, source = CFG.MarketSource, broken = CFG.MarketBroken, busy = CFG.MarketBusy,
			maxPrice = CFG.MarketMax, minRank = CFG.MarketTier, words = CFG.MarketWords })
	end
	local function best(sort): any
		return Logic.marketList(market.list, { sort = sort, broken = true })[1]
	end
	local function said(r, v): string
		return r and r.title .. ", " .. v or "-"
	end
	local S = "Market now"
	Ctx.option({ tab = T, section = S, kind = "info", title = "For sale", order = 1, fn = function()
		return tostring(#market.list) .. " cars"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Best profit", order = 2, fn = function()
		local r = best("Best profit")
		return said(r, r and Logic.cash(r.profit))
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Cheapest", order = 3, fn = function()
		local r = best("Cheapest")
		return said(r, r and Logic.cash(r.price))
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Priciest", order = 4, fn = function()
		local r = best("Most expensive")
		return said(r, r and Logic.cash(r.price))
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Least driven", order = 5, fn = function()
		local r = best("Lowest mileage")
		return said(r, r and Logic.commas(r.mileage) .. " km")
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "New cars", order = 6, fn = restockText })
	local TONES = { "faint", "faint", "accent", "warn", "bad", "good" }
	function api.marketRow(r): any
		local bits = { Logic.RANKS[r.rank], Logic.commas(r.mileage) .. " km", r.house and "House" or "Dealership" }
		if r.broken then
			table.insert(bits, 2, "broken")
		end
		if r.busy then
			table.insert(bits, 1, "in a deal")
		end
		return {
			title = Logic.withYear(r.title, r.year), sub = table.concat(bits, ", "), value = "$" .. Logic.commas(r.price),
			under = (r.profit >= 0 and "+" or "") .. Logic.cash(r.profit), valueTone = r.profit > 0 and "good" or "bad", tone = TONES[r.rank],
			act = { function()
				return api.goSlot(r)
			end, not r.busy and api.buyNow and function()
				return api.buyNow(r)
			end or nil },
		}
	end
	api.page(T, function(p)
		return { api.table(p, { title = "Cars for sale", pick = "MarketSort", empty = "No car fits your filters.", max = function()
			return CFG.MarketRows
		end, buttons = { { "Go" }, { "Buy", confirm = true, style = "accent" } }, note = function(all, seen)
			return ("%d of %d cars"):format(seen, all)
		end, rows = function()
			local out = {}
			for i, r in shown() do
				if i > CFG.MarketRows then
					out[i] = r -- only counted
				else
					out[i] = api.marketRow(r)
				end
			end
			return out
		end }) }
	end)
	api.addTiles(function()
		local r = best("Best profit")
		return { { "Cars for sale", #market.list, "For sale" }, { "Best profit", r and Logic.cash(r.profit) or "-", "Profit" } }
	end)

	-- tags through walls
	local V = "Visuals"
	local E = "Cars for sale"
	local tagOn = false
	Ctx.option({ tab = V, section = E, kind = "toggle", key = "CarEsp", default = false, title = "Show cars", hint = "Name and price above every known car", order = 1, changed = function()
		tagOn = CFG.CarEsp == true
	end })
	Ctx.option({ tab = V, section = E, kind = "multi", key = "CarEspShow", default = { Outline = true }, title = "Show", needs = "CarEsp", values = { "Name", "Price", "Profit", "Mileage", "Distance", "Outline" }, order = 2 })
	Ctx.option({ tab = V, section = E, kind = "slider", key = "CarEspFar", default = 600, min = 100, max = 5000, step = 50, title = "Up to", hint = "Studs away from you", needs = "CarEsp", order = 3 })
	Ctx.option({ tab = V, section = E, kind = "toggle", key = "CarEspList", default = false, title = "Only my filter", hint = "The cars your Market list shows", needs = "CarEsp", order = 4 })
	Ctx.option({ tab = V, section = E, kind = "slider", key = "CarEspSize", default = 15, min = 10, max = 28, step = 1, title = "Text size", needs = "CarEsp", order = 5 })
	tagOn = CFG.CarEsp == true
	local COLORS = { Color3.fromRGB(211, 191, 159), Color3.fromRGB(140, 215, 150), Color3.fromRGB(110, 200, 255), Color3.fromRGB(214, 120, 240), Color3.fromRGB(255, 176, 60), Color3.fromRGB(255, 226, 120) }
	local BUSY = Color3.fromRGB(255, 110, 100)
	local gui: any, tags = nil, {} :: any
	local function clear()
		if gui then
			gui:Destroy()
		end
		gui = nil
		table.clear(tags)
	end
	Ctx.cleanup(clear)
	local function screen(): any
		local g: any = Instance.new("ScreenGui")
		g.Name, g.ResetOnSpawn, g.IgnoreGuiInset, g.DisplayOrder = "KyzenCars", false, true, 3
		local ok = pcall(function()
			g.Parent = gethui and gethui() or game:GetService("CoreGui")
		end)
		if not ok or not g.Parent then
			g.Parent = LocalPlayer:FindFirstChild("PlayerGui")
		end
		return g
	end
	local function tagFor(r): any
		local t = tags[r.name]
		if t and t.board.Parent then
			return t
		end
		local at = Instance.new("Attachment")
		local board: any = Instance.new("BillboardGui")
		board.Name, board.AlwaysOnTop, board.LightInfluence, board.Size = "Tag", true, 0, UDim2.fromOffset(260, 60)
		local label: any = Instance.new("TextLabel")
		label.Size, label.BackgroundTransparency, label.Font = UDim2.fromScale(1, 1), 1, Enum.Font.BuilderSansBold
		label.TextStrokeTransparency, label.TextYAlignment = 0.35, Enum.TextYAlignment.Bottom
		label.Parent = board
		at.Name = "KyzenCar"
		at.Parent = Workspace.Terrain -- an own point: the seller and the car come and go while the player moves
		board.Adornee = at
		board.Parent = gui
		t = { board = board, label = label, at = at }
		tags[r.name] = t
		return t
	end
	local function drop(name)
		local t = tags[name]
		if t then
			tags[name] = nil
			t.board:Destroy()
			t.at:Destroy()
			if t.light then
				t.light:Destroy()
			end
		end
	end
	Ctx.cleanup(function()
		for name in table.clone(tags) do
			drop(name)
		end
	end)
	local function draw()
		if not tagOn then
			if gui then
				for name in table.clone(tags) do
					drop(name)
				end
				clear()
			end
			return
		end
		gui = gui or screen()
		local cam = Workspace.CurrentCamera
		local here = cam and cam.CFrame.Position
		local still: any = {}
		for _, r in here and (CFG.CarEspList and shown() or market.list) or {} do
			local pos = r.model and posOf(r.model) or api.slotPos(r.name)
			local far = pos and (pos - here).Magnitude
			if far and far <= CFG.CarEspFar then
				still[r.name] = true
				local t = tagFor(r)
				t.at.WorldPosition = pos + Vector3.new(0, 6, 0)
				local a, b = {}, {}
				if Ctx.allowed("CarEspShow", "Name") then
					table.insert(a, r.title)
				end
				if Ctx.allowed("CarEspShow", "Price") then
					table.insert(b, Logic.cash(r.price))
				end
				if Ctx.allowed("CarEspShow", "Profit") then
					table.insert(b, (r.profit >= 0 and "+" or "") .. Logic.cash(r.profit))
				end
				if Ctx.allowed("CarEspShow", "Mileage") then
					table.insert(b, Logic.fmtLg(math.log10(math.max(1, r.mileage))) .. " km")
				end
				if Ctx.allowed("CarEspShow", "Distance") then
					table.insert(b, math.floor(far) .. " studs")
				end
				t.label.Text = table.concat(a, "") .. (#a > 0 and #b > 0 and "\n" or "") .. table.concat(b, "  ")
				t.label.TextSize = CFG.CarEspSize
				local tint = r.busy and BUSY or COLORS[r.rank]
				t.label.TextColor3 = tint
				if Ctx.allowed("CarEspShow", "Outline") and r.model then
					if not t.light then
						t.light = Instance.new("Highlight")
						t.light.FillTransparency = 0.8
						t.light.Parent = gui
					end
					t.light.Adornee, t.light.OutlineColor, t.light.FillColor = r.model, tint, tint
				elseif t.light then
					t.light:Destroy()
					t.light = nil
				end
			end
		end
		for name in table.clone(tags) do
			if not still[name] then
				drop(name)
			end
		end
	end
	market.draw = draw
	api.always("car tags", 0.3, draw)
end
end)

-- ==================== 22_workshop.luau ====================
Ctx.part("22_workshop", function()
do
	-- the workshop on the player's own plot: repairs a bought car and buys what costs cash, because the game adds that money to the car's value
	local api = Ctx :: any
	local MONEY = Ctx.MONEY.path
	local Settings = Ctx.Game.Settings
	local shop: any = { cars = 0, spent = 0, raised = 0, seconds = 0, done = {}, rest = 0, fails = 0, last = "nothing yet", tries = {}, sold = { up = { 0, 0 }, plain = { 0, 0 } } }
	api.shop = shop
	Ctx.setting("ShopPaid", {}) -- serial -> cash that really went into a car. The game's own count is twice the price on some cars of the dump
	Ctx.setting("ShopShare", 0.95) -- offers of customers for upgraded cars against the asking price
	Ctx.setting("ShopSeen", 0) -- such offers so far
	Ctx.setting("ShopGap", 0) -- seconds between two upgrades, longer when the server wants it

	function shop.options(tab, section)
		Ctx.option({ tab = tab, section = section, kind = "toggle", key = "AutoUpgrade", default = true, title = "Upgrade before selling", hint = "Uses the workshop on your plot. Only cars the script bought", order = 1, changed = function()
			CFG.ShopShare, CFG.ShopSeen = 0.95, 0 -- a new chance
			shop.rest, shop.fails = 0, 0
		end })
		for i, o in { { "UpFix", "Repair" }, { "UpEngine", "Engine to level 2" }, { "UpTurbo", "Turbo to level 3" }, { "UpNitro", "Nitro to level 3" }, { "UpWraps", "All wraps for cash" } } do
			Ctx.option({ tab = tab, section = section, kind = "toggle", key = o[1], default = true, title = o[2], needs = "AutoUpgrade", order = 1 + i })
		end
		Ctx.option({ tab = tab, section = section, kind = "choice", key = "WrapLeast", default = 0, title = "Wraps from", hint = "Cheap wraps add little and take as long", needs = "AutoUpgrade", order = 7,
			values = { { 0, "Every price" }, { 10000, "$10K" }, { 25000, "$25K" }, { 50000, "$50K" }, { 100000, "$100K" } } })
		Ctx.option({ tab = tab, section = section, kind = "choice", key = "UpMost", default = 0, title = "Most money per car", needs = "AutoUpgrade", order = 8, values = Logic.cashSteps("No limit", 1e5) })
		Ctx.option({ tab = tab, section = section, kind = "info", title = "Workshop", order = 9, fn = shop.state })
	end

	-- where it is: a model of the plot with the attribute DLWorkshopStation; BayCenter and BayHalf say where the car has to stand
	local function station(): (any, any)
		local plot = api.myPlot()
		local objects = plot and plot:FindFirstChild("Objects")
		for _, m in objects and objects:GetChildren() or {} do
			if m:IsA("Model") and m:GetAttribute("DLWorkshopStation") == true then
				local p = m:FindFirstChild("WorkshopPrompt", true) or m:FindFirstChildWhichIsA("ProximityPrompt", true)
				if p then
					return m, p
				end
			end
		end
		return nil, nil
	end
	local function bay(): (any, any, number) -- middle of the bay on its floor, half size, the floor's height
		local m = station()
		if not m then
			return nil, nil, 0
		end
		local center, half = m:GetAttribute("BayCenter"), m:GetAttribute("BayHalf")
		if typeof(center) ~= "Vector3" or typeof(half) ~= "Vector3" then
			return nil, nil, 0
		end
		local body = m.PrimaryPart
		local from = body and body.CFrame or m:GetPivot()
		local floor = body and body.Position.Y - body.Size.Y / 2 + 0.15 or (from * center).Y - half.Y
		local at = from * CFrame.new(center)
		return at + Vector3.new(0, floor - at.Position.Y, 0), half, floor
	end
	function shop.taken(at, wide, long): boolean -- would a car there stand in the workshop?
		local mid, half = bay()
		if not mid then
			return false
		end
		local rel = mid:ToObjectSpace(at)
		return Logic.touchesBay(rel.Position.X, rel.Position.Z, rel.LookVector.X, rel.LookVector.Z, wide, long, half.X, half.Z)
	end
	function shop.holds(m): boolean -- this car stands in the workshop
		local mid, half = bay()
		if not mid then
			return false
		end
		local p = mid:PointToObjectSpace(m:GetPivot().Position)
		return math.abs(p.X) <= half.X and math.abs(p.Z) <= half.Z
	end
	-- CFrame for a car whose pivot stands `high` above its floor. The middle of its body goes to the middle of the bay: the lines leave
	-- only a stud or two before and behind a long car, and the pivot of some cars is more than a stud off. back = facing the other way
	function shop.place(m, high, back): any
		local mid, half = bay()
		if not mid then
			return nil
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { Workspace:FindFirstChild("PlayersCars"), LocalPlayer.Character }
		params.RespectCanCollide = true
		local hit = Workspace:Raycast(mid.Position + Vector3.new(0, 3, 0), Vector3.new(0, -5, 0), params) -- the real surface
		local up = hit and math.clamp(hit.Position.Y - mid.Position.Y, -1, 1.5) or 0
		local turn = (half.X > half.Z and math.pi / 2 or 0) + (back and math.pi or 0)
		return mid * CFrame.new(0, up + high + 0.2, 0) * CFrame.Angles(0, turn, 0) * CFrame.new(-(tonumber(m:GetAttribute("DLHullX")) or 0), 0, -(tonumber(m:GetAttribute("DLHullZ")) or 0))
	end
	-- where the car stands in the bay, for the report
	local function whereabouts(m): string
		local mid = bay()
		if not mid then
			return "no bay"
		end
		local rel = mid:ToObjectSpace(m:GetPivot())
		local body = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
		return ("%.1f / %.1f studs off the middle, %.1f high, speed %.2f, tilt %d"):format(rel.Position.X, rel.Position.Z, rel.Position.Y, body and body.AssemblyLinearVelocity.Magnitude or 0,
			math.floor(math.deg(math.acos(math.clamp(rel.UpVector.Y, -1, 1)))))
	end

	local function cards(): any
		local t: any = { Wrap = api.cashCards("Wrap") }
		for section in Logic.CASH_LEVELS do
			t[section] = api.cashCards(section)
		end
		return t
	end
	local function wishes(): any
		return { EngineLvl = CFG.UpEngine, AccelerationLvl = CFG.UpTurbo, NitroLvl = CFG.UpNitro, Wrap = CFG.UpWraps, least = CFG.WrapLeast }
	end
	local function broken(folder): boolean -- the game offers a repair only for these
		return folder:FindFirstChild("BrokenParts") ~= nil
	end
	local function plan(folder): any
		local car = Settings.Cars[folder:GetAttribute("CarName")]
		local top = car and tonumber(car.MaxPrice) or 0
		if top <= 0 then
			return {}
		end
		local up = folder:FindFirstChild("Upgrades")
		local owned = up and up:FindFirstChild("OwnedUpgrades")
		local out = Logic.shopPlan(top, up and up:GetAttributes() or {}, Settings.UpgradeLevelCosts, cards(), function(name)
			return owned ~= nil and owned:HasTag(name)
		end, wishes())
		if CFG.UpFix and broken(folder) then
			table.insert(out, 1, { section = "Fix", price = math.floor(top / 16) })
		end
		return out
	end
	local function factor(): number
		return Logic.shopFactor(api.percent(), CFG.SellAt, CFG.ShopShare)
	end
	local function off(): string? -- why nothing is upgraded now
		if not CFG.AutoUpgrade then
			return "off"
		elseif not api.can("Workshop.Install") then
			return "the game changed, no upgrades"
		elseif not station() then
			return "no workshop found on your plot"
		elseif not bay() then
			return "this workshop does not say where the car goes"
		elseif factor() <= 0 then
			return CFG.ShopSeen >= 5 and "customers do not pay for upgrades: stopped. Switch it off and on to try again" or "your asking price is too low for upgrades"
		elseif os.clock() < shop.rest then
			return ("next try in %d s: %s"):format(math.ceil(shop.rest - os.clock()), shop.last)
		end
		return nil
	end
	-- The first three cars are a test: nobody has measured yet what customers pay for upgrades. The others are sold as they are until offers came
	local function testing(): boolean
		if CFG.ShopSeen >= 3 then
			return false
		end
		local n = 0
		for _, c in api.cars() do
			n += CFG.ShopPaid[c.Name] and 1 or 0
		end
		return n >= 3
	end
	function shop.state(): string
		return off() or testing() and "testing: waiting for offers for the first 3 cars" or shop.last
	end
	local function limit(folder): number
		local spent = folder and CFG.ShopPaid[folder.Name] or 0
		return CFG.UpMost > 0 and math.max(0, CFG.UpMost - spent) or math.huge
	end
	function shop.wants(folder): boolean
		if off() or shop.done[folder.Name] or not CFG.BoughtSerials[folder.Name] or not CFG.ShopPaid[folder.Name] and testing() then
			return false
		end
		local most = limit(folder)
		for _, s in plan(folder) do
			if s.price <= most and Logic.maySpend(s.price, Ctx.num(MONEY), 0, 0, CFG.KeepCash) then
				return true
			end
		end
		return false
	end
	-- expected profit of the upgrades of a car on the market, counted once customers have shown what they pay
	function shop.gain(car, price): number
		if CFG.ShopSeen < 3 or off() then
			return 0
		end
		local sum = 0
		for _, s in Logic.shopPlan(tonumber(car.MaxPrice) or 0, {}, Settings.UpgradeLevelCosts, cards(), function()
			return false
		end, wishes()) do
			sum += s.price
		end
		return math.floor(math.clamp(Ctx.num(MONEY) - CFG.KeepCash - price, 0, math.min(sum, limit(nil))) * factor())
	end
	function shop.offered(serial, offer, asking) -- the first offer of a customer
		if CFG.ShopPaid[serial] and asking > 0 then
			CFG.ShopShare = CFG.ShopShare * 0.8 + math.clamp(offer / asking, 0, 1.2) * 0.2
			CFG.ShopSeen += 1
			Ctx.saveSettings()
		end
	end
	function shop.wasSold(serial, profit)
		local t = CFG.ShopPaid[serial] and shop.sold.up or shop.sold.plain
		t[1], t[2] = t[1] + 1, t[2] + profit
	end

	-- the session: the server opens it with PromptGarage({ CarName = serial, ... }) and ends it with CancelGarageRe
	local session, said = nil :: string?, nil :: string?
	api.heard("PromptGarage", function(t)
		if type(t) == "table" and type(t.CarName) == "string" then
			session = t.CarName
		end
	end)
	api.heard("CancelGarageRe", function()
		session = nil
	end)
	for _, name in { "ShowroomWorkshopNotice", "DisplayNotification_Garage" } do
		api.heard(name, function(text)
			if type(text) == "string" then -- the game sends this one in Arabic only
				said = string.find(text, "\u{0648}\u{0642}\u{0641} \u{0627}\u{0644}\u{0633}\u{064A}\u{0627}\u{0631}\u{0629}", 1, true) and "Park the car inside the lit lines and stop completely" or text
			end
		end)
	end
	local function screen(): boolean
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		local ui = pg and pg:FindFirstChild("GarageScreen")
		return ui ~= nil and ui.Enabled == true
	end
	local function leave() -- the game's own Exit sends this call; the server's answer closes the window and gives the controls back
		for _ = 1, 3 do
			if session == nil and not screen() then
				return
			end
			api.fireNow("Workshop.Leave")
			Ctx.waitFor(function()
				return session == nil and not screen()
			end, 2)
		end
		if screen() then
			Ctx.log("the workshop window did not close: press its Exit button")
		end
	end
	shop.leave = leave
	local function send(name, ...): (any, any)
		local a, b
		for _ = 1, 40 do
			a, b = Ctx.ask(name, ...)
			if b ~= "early" then
				break
			end
			task.wait(0.05)
		end
		return a, b
	end
	local function has(folder, s): boolean
		if s.section == "Fix" then
			return not broken(folder)
		end
		local up = folder:FindFirstChild("Upgrades")
		if s.level then
			return up ~= nil and (tonumber(up:GetAttribute(s.section)) or 0) >= s.level
		end
		local owned = up and up:FindFirstChild("OwnedUpgrades")
		return owned ~= nil and owned:HasTag(s.name)
	end
	local function buy(folder, s): boolean
		local function once(): any
			if s.section == "Fix" then
				return (send("Workshop.Fix"))
			elseif s.level then
				return (send("Workshop.Install", { section = s.section, level = s.level, carSerial = folder.Name }))
			end
			return (send("Workshop.Install", { section = "Wrap", upgradeName = s.name, requestedColors = { Finish = "Stock" }, carSerial = folder.Name }))
		end
		if once() == true or has(folder, s) then
			return true
		end
		task.wait(0.8) -- too fast for the server, or a real no. An answer that got lost shows in the car's own data by now
		if has(folder, s) then
			return true
		elseif not session or not Farm.running then
			return false
		elseif once() == true or has(folder, s) then
			CFG.ShopGap = math.min(CFG.ShopGap + 0.2, 1.5)
			return true
		end
		return false
	end
	-- The server opens the workshop only for a car that has come to a full stop inside the lines (live 28.12.), and a car that was just
	-- put there still rocks on its springs. true = it has not moved for `calm` seconds
	local function stands(m, calm, going): boolean
		local began = os.clock()
		local ends, since, was = began + 6, began, m:GetPivot().Position
		while os.clock() < ends and going() do
			task.wait(0.1)
			local body = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
			local at = m:GetPivot().Position
			if (at - was).Magnitude > 0.03 or body and body.AssemblyLinearVelocity.Magnitude > 0.2 then
				since = os.clock()
				if since - began > 1.5 then -- it does not come to rest by itself
					for _, p in m:GetDescendants() do
						if p:IsA("BasePart") then
							p.AssemblyLinearVelocity, p.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
						end
					end
				end
			elseif os.clock() - since >= calm then
				return true
			end
			was = at
		end
		return false
	end
	shop.stands = stands
	-- the car stands in the bay with the player in its seat. again() = puts it there once more, outside() = gets out and stands beside the
	-- console, last = no other round follows. -> true when it got something, nil when the workshop did not open
	function shop.work(folder, m, prompt, again, outside, going, last): boolean?
		local began, cash, before = os.clock(), Ctx.num(MONEY), api.ceiling(folder) or 0
		local title = (api.carName(folder:GetAttribute("CarName"), Settings.Cars[folder:GetAttribute("CarName")]))
		session, said = nil, nil
		local function failed(text): boolean
			leave()
			if going() then
				shop.fails += 1
				if shop.fails > 1 then -- one bad try must not send the next cars off without upgrades
					shop.rest = os.clock() + math.min(30 * 2 ^ (shop.fails - 2), 600)
				end
				shop.last = text .. (said and (", the game says: " .. said) or "")
				Ctx.log("workshop: " .. shop.last)
			end
			return false
		end
		for try = 1, 4 do -- twice from the seat, twice from beside the console
			if not going() or try == 2 and not again() or try == 3 and not outside() then
				break
			end
			Farm.phase = "waiting until " .. title .. " stands still in the workshop"
			local still = stands(m, try == 1 and 0.5 or 1, going)
			said = nil
			api.usePrompt(prompt, try == 4)
			Ctx.waitFor(function() -- a message instead of the window is a no
				return session ~= nil or said ~= nil or not going()
			end, 4)
			if session or Ctx.waitFor(function()
				return session ~= nil
			end, 0.5) then
				shop.tries[try] = (shop.tries[try] or 0) + 1
				break
			elseif going() then
				Ctx.log(("workshop: try %d for %s did not open it: %s, %s; %s"):format(try, title, still and "standing still" or "still moving", whereabouts(m), said or "no answer"))
			end
		end
		if not session then
			if last then
				failed("it did not open")
			end
			return nil
		elseif session ~= folder.Name then
			return failed("it opened for another car")
		end
		local count, price, noes, most, short = 0, 0, 0, limit(folder), false
		for _, s in plan(folder) do
			if not going() or not session or noes >= 3 then
				break
			elseif s.price > most - price or not Logic.maySpend(s.price, Ctx.num(MONEY), 0, 0, CFG.KeepCash) then
				short = true
			else
				Farm.phase = ("upgrading %s: %s"):format(title, s.section == "Fix" and "repair" or s.section == "Wrap" and "wrap " .. s.name or ({ EngineLvl = "engine ", AccelerationLvl = "turbo ", NitroLvl = "nitro " })[s.section] .. s.level)
				if buy(folder, s) then
					count, price, noes = count + 1, price + s.price, 0
				else
					noes += 1
					Ctx.log(("workshop: no %s %s for %s%s"):format(s.section, tostring(s.name or s.level or ""), title, said and ": " .. said or ""))
				end
			end
		end
		if count > 0 then
			Ctx.waitFor(function() -- the last payments arrive
				return cash - Ctx.num(MONEY) >= price * 0.99
			end, 1)
			local paid = cash - Ctx.num(MONEY)
			paid = paid > 0 and paid or price
			local all = {}
			for _, c in api.cars() do -- sold cars are forgotten here
				all[c.Name] = CFG.ShopPaid[c.Name]
			end
			all[folder.Name] = (all[folder.Name] or 0) + paid
			CFG.ShopPaid = all
			Ctx.saveSettings()
			local more = (api.ceiling(folder) or 0) - before
			local took = os.clock() - began
			shop.cars, shop.spent, shop.raised, shop.seconds, shop.fails = shop.cars + 1, shop.spent + paid, shop.raised + more, shop.seconds + took, 0
			shop.last = ("%s: %d upgrades for %s, listing price %s higher"):format(title, count, Logic.cash(paid), Logic.cash(more))
			Ctx.log(shop.last .. (" (%d s, by the price list %s)"):format(took, Logic.cash(price)))
		end
		if noes >= 3 and count == 0 then
			return failed("the server refused the upgrades")
		elseif count == 0 and not session then
			return failed("the server closed it")
		end
		if going() and session then
			shop.done[folder.Name] = not short or nil
		end
		leave()
		return count > 0
	end
	function shop.prompt(): any
		return (select(2, station()))
	end
	Ctx.row("Upgrades", function()
		local function each(t): string
			return t[1] > 0 and ("%d sold with %s each"):format(t[1], Logic.cash(t[2] / t[1])) or "none sold"
		end
		return ("%s; %d cars, %.1f s each, %s spent, listing prices %s higher; upgraded: %s, not upgraded: %s; customers offer %d%% (%d offers); opened at try 1: %d, 2: %d, 3: %d, 4: %d"):format(shop.state(), shop.cars, shop.cars > 0 and shop.seconds / shop.cars or 0,
			Logic.cash(shop.spent), Logic.cash(shop.raised), each(shop.sold.up), each(shop.sold.plain), math.floor(CFG.ShopShare * 100 + 0.5), CFG.ShopSeen, shop.tries[1] or 0, shop.tries[2] or 0, shop.tries[3] or 0, shop.tries[4] or 0)
	end)
end
end)

-- ==================== 23_flip.luau ====================
Ctx.part("23_flip", function()
do
	-- buys cars that are worth more than they cost, lists them at the player's dealership and answers the customers
	local api = Ctx :: any
	local MONEY = Ctx.MONEY.path
	local Settings, Resale = Ctx.Game.Settings, Ctx.Game.Resale
	local T = "Farming"
	local CollectionService = game:GetService("CollectionService")
	local flip: any = { workAt = -math.huge, sold = 0, bought = 0, earned = 0, rest = {}, tries = {}, refused = {}, asked = 0, raised = 0, last = "nothing yet" }
	api.flip = flip

	local O = "Sell all cars"
	Ctx.option({ tab = T, section = O, kind = "choice", key = "SellOut", default = "Bought by script", title = "Which cars", front = true, values = { "All", "Bought by script" }, order = 1 })
	Ctx.option({ tab = T, section = O, kind = "button", title = "Sell all cars", verb = "Sell all", style = "accent", hint = "Parks them on your plot and lists them. Press again to stop", order = 2,
		confirm = function(): boolean -- the own cars are asked for twice
			return CFG.SellOut == "All" and flip.out == nil
		end, fn = function(): (string, string)
			return flip.sellOut()
		end })
	Ctx.option({ tab = T, section = O, kind = "info", title = "Progress", order = 3, fn = function()
		return flip.outText()
	end })
	Ctx.option({ tab = T, section = "Auto play", kind = "toggle", key = "AutoPlay", default = false, title = "Auto play", style = "big", front = true,
		hint = "Buys, lists and sells cars again and again", order = 1, changed = function(on)
			if on and Farm.alive and not Farm.running then
				Ctx.setRunning(true)
			end
		end })
	local B = "Buying and selling"
	Ctx.option({ tab = T, section = B, kind = "choice", key = "BuyMax", default = 0, title = "Highest price per car", values = Logic.cashSteps("Any price", 1e4), order = 2 })
	Ctx.option({ tab = T, section = B, kind = "choice", key = "BuyLeast", default = 0, title = "Least profit per car", hint = "The best profit is always bought first", values = Logic.cashSteps("Any profit", 1e3), order = 3 })
	Ctx.option({ tab = T, section = B, kind = "toggle", key = "BuyBroken", default = true, title = "Broken cars too", hint = "Most dealer cars are broken. Repaired when upgrades are on", order = 4 })
	Ctx.option({ tab = T, section = B, kind = "toggle", key = "BuyBargain", default = true, title = "Bargain when buying", hint = "Asks the dealer once for a lower price", order = 5 })
	Ctx.option({ tab = T, section = B, kind = "slider", key = "SellAt", default = 100, min = 50, max = 100, step = 1, unit = "%", title = "Asking price", hint = "100 is the most the game allows", order = 6 })
	Ctx.option({ tab = T, section = B, kind = "choice", key = "Haggle", default = "Normal", title = "Ask customers for more", hint = "Stops by itself when they never say yes", order = 7,
		values = { "Off", "Careful", "Normal", "Bold" }, changed = function() -- a new choice gets a new chance
			CFG.HaggleNo, CFG.HaggleLuck = 0, 1
		end })
	Ctx.option({ tab = T, section = B, kind = "toggle", key = "GoodFirst", default = true, title = "Good deals first", hint = "Small deals only while there is nothing better to do", order = 3.5 })
	Ctx.setting("HaggleNo", 0) -- customers in a row who did not pay more
	Ctx.setting("TypicalProfit", 0) -- of the cars bought lately
	Ctx.setting("ListGap", 1.2) -- seconds between two cars at the computer, longer after each "Please wait a bit."
	Ctx.option({ tab = T, section = B, kind = "toggle", key = "SellAll", default = false, title = "Sell my other cars too", hint = "Off sells only what the script bought", order = 8 })
	Ctx.option({ tab = T, section = B, kind = "text", key = "SellNever", default = "", title = "Never sell", placeholder = "supra, m3", order = 9 })
	Ctx.option({ tab = T, section = B, kind = "toggle", key = "SafetyBreak", default = true, title = "Safety break", hint = "Rests 1 minute every 15 minutes, then goes on by itself", order = 10 })
	Ctx.option({ tab = T, section = B, kind = "toggle", key = "AutoFind", default = true, title = "Find cars by itself", hint = "Looks for new house cars after every dealership reset", order = 5.5 })
	api.shop.options(T, "Upgrades")
	Ctx.setting("HaggleLuck", 1)
	Ctx.setting("BoughtSerials", {})

	-- where the time goes: step -> { times, seconds }
	flip.time, flip.sales = {}, {}
	local function spent(what, from)
		local t = flip.time[what] or { 0, 0 }
		t[1], t[2] = t[1] + 1, t[2] + os.clock() - from
		flip.time[what] = t
	end
	local function pace(): (number?, number?)
		return Logic.pace(flip.sales, os.clock(), flip.since or os.clock())
	end
	local press1, conns, trigger = firesignal, getconnections, fireproximityprompt -- of the executor, each may be missing
	local canPress = type(press1) == "function" or type(conns) == "function"
	function api.pressButton(b): boolean -- what the game does when this button of its own window is clicked
		if not b then
			return false
		end
		return (pcall(function()
			if type(press1) == "function" then
				press1(b.Activated)
			else
				for _, c in conns(b.Activated) do
					c:Fire()
				end
			end
		end))
	end
	local function usePrompt(p, slowly: boolean?): boolean
		return (pcall(function()
			if type(trigger) == "function" and not slowly then
				trigger(p)
			else
				p:InputHoldBegin()
				task.wait((p.HoldDuration or 0) + 0.1)
				p:InputHoldEnd()
			end
		end))
	end
	api.usePrompt = usePrompt
	local function window(name): any
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		return pg and pg:FindFirstChild(name)
	end
	local function at(root, path): any
		for _, name in string.split(path, ".") do
			root = root and root:FindFirstChild(name)
		end
		return root
	end
	local function getUp()
		local _, _, hum = Ctx.character()
		if hum and hum.SeatPart then
			hum.Sit = false
			Ctx.waitFor(function()
				return hum.SeatPart == nil
			end, 1)
		end
	end
	api.getUp = getUp

	-- the prompts the game shows around the player: the seller's own one is found among them whatever it is called
	local shown: any = {}
	pcall(function()
		local service = game:GetService("ProximityPromptService")
		Ctx.bind(service.PromptShown, function(p)
			shown[p] = true
		end)
		Ctx.bind(service.PromptHidden, function(p)
			shown[p] = nil
		end)
	end)
	local function patient(send, ...): (any, any) -- the calls keep a distance of their own: "early" means not sent yet
		local a, b
		local busy = 0
		for _ = 1, 80 do
			a, b = send(...)
			if b == "early" then
				task.wait(0.1)
			elseif a == false and Logic.tellsToWait(b) and busy < 4 and (Farm.running or flip.out) then -- "Please wait a bit."
				busy += 1
				if (...) == "Sell.List" then
					CFG.ListGap = math.min(CFG.ListGap + 0.4, 3)
				end
				task.wait(3)
			else
				break
			end
		end
		return a, b
	end
	local function placeOf(inst): any
		local p = inst
		while p do
			if p:IsA("BasePart") or p:IsA("Attachment") then
				return p:IsA("Attachment") and p.WorldPosition or p.Position
			end
			p = p.Parent
		end
		return nil
	end
	local function sellerPrompt(slot, spot): any
		for _, d in slot:GetDescendants() do
			if d:IsA("ProximityPrompt") and d.Enabled ~= false then
				return d
			end
		end
		local best, far = nil, 8 -- studs around the seller. Further away it could belong to something else
		for p in shown do
			local pos = p.Parent and placeOf(p.Parent)
			local d = pos and spot and (pos - spot).Magnitude
			if d and d < far then
				best, far = p, d
			end
		end
		return best
	end

	-- the deal window of the seller ------------------------------------------------------------------------------------------
	local deal: any = nil -- { slot, open, over, sold }
	api.heard("PromptSale", function(first, second, third, _, extra)
		if not deal then
			return
		elseif first == true then
			deal.over = true
			deal.sold = type(extra) == "table" and extra.Sold == true or nil
			return
		end
		local id = typeof(second) == "table" and second.slotId ~= nil and tostring(second.slotId) or nil
		if second == deal.slot or id ~= nil and (id == deal.slot.Name or id == tostring(deal.slot:GetAttribute("Id"))) then
			deal.open = true
			deal.price = tonumber(typeof(second) == "table" and second.price or third)
		end
	end)
	api.heard("Baragin", function(how, price)
		if deal then
			deal.answer = how
			deal.lower = tonumber(price)
		end
	end)
	local notice: any = { text = nil, at = -math.huge } -- the last message the server put on the screen
	api.heard("DisplayNotification", function(a, b)
		local text = type(a) == "string" and a or type(b) == "string" and b or nil
		if text then
			notice = { text = text, at = os.clock() }
		end
	end)
	local function saidSince(at): string?
		return notice.at >= at and notice.text or nil
	end
	local function leave(slot, send)
		local ui = window("SaleUI")
		if not (canPress and ui and ui.Enabled and api.pressButton(at(ui, "Main.Cancel"))) then
			send("Buy.Cancel", slot)
		end
	end
	local byHand = false -- a click of the player is on its way
	function flip.hand(on: boolean?): boolean -- the challenges button takes and frees it, too
		if on ~= nil then
			byHand = on
		end
		return byHand
	end
	local function serials(): any
		local t = {}
		for _, c in api.cars() do
			t[c.Name] = true
		end
		return t
	end
	local function mineNow(serial) -- a car the script bought: only those are sold
		flip.bought += 1
		local list = table.clone(CFG.BoughtSerials)
		list[serial] = true
		CFG.BoughtSerials = list
		Ctx.saveSettings()
	end
	flip.late = {} -- purchases whose car did not arrive in time (live 27.12.: 8.4 s): it still belongs to the script
	local function adopt()
		for i = #flip.late, 1, -1 do
			local late = flip.late[i]
			local came = nil
			for _, c in api.cars() do
				if not came and not late.before[c.Name] and not CFG.BoughtSerials[c.Name] and c:GetAttribute("CarName") == late.key then
					came = c.Name
				end
			end
			if came then
				mineNow(came)
				Ctx.log("a car bought before arrived late: " .. late.title)
			end
			if came or os.clock() > late.ends then
				table.remove(flip.late, i)
			end
		end
	end
	-- stands at the seller already. allowed(price) -> true or false, why. -> bought, text
	local function buyHere(r, send, allowed, going): (boolean, string)
		local slot = r.slot
		local now = api.slotNow(r.name)
		if not now or now.key ~= r.key then
			return false, "That car is gone"
		elseif now.busy then
			return false, "Another player talks to this seller"
		end
		local spot = api.slotPos(r.name)
		local prompt: any = nil
		Ctx.waitFor(function()
			prompt = sellerPrompt(slot, spot)
			return prompt ~= nil or not going()
		end, 4, 0.1)
		if not prompt then
			return false, "No seller to talk to here"
		end
		deal = { slot = slot }
		local mine = deal
		local began = os.clock()
		flip.saidNo = false
		usePrompt(prompt)
		Ctx.waitFor(function()
			return mine.open or mine.over or not going()
		end, 5)
		local function stop(text): (boolean, string)
			if mine.open and not mine.over then
				leave(slot, send)
			end
			deal = nil
			return false, text
		end
		if not mine.open then
			flip.saidNo = going()
			local said = saidSince(began)
			return stop("The seller did not answer" .. (said and ": " .. said or ""))
		end
		task.wait(0.4) -- the game turns the camera to the seller and fills its window
		local price = api.buyerPrice(tonumber(slot:GetAttribute("Price")) or 0)
		if CFG.BuyBargain and (tonumber(slot:GetAttribute("BaraginTries")) or 0) >= 1 and slot:GetAttribute("CanBaragin") == true and going() then
			local percent = Logic.sellPercent(Ctx.num({ "stats", "level" }, 1), api.pass("BargainSkill"))
			if send("Buy.Bargain", math.floor(price * (1 - percent / 100)), slot) then
				Ctx.waitFor(function()
					return mine.answer ~= nil or mine.over
				end, 6)
				local full = price
				if mine.answer ~= "Fail" then
					Ctx.waitFor(function() -- the new price
						return mine.over or mine.answer == "Success" and mine.lower ~= nil or api.buyerPrice(tonumber(slot:GetAttribute("Price")) or 0) < full
					end, 0.5)
				end
				price = api.buyerPrice(tonumber(slot:GetAttribute("Price")) or 0)
				if mine.answer == "Success" and mine.lower and mine.lower < price then
					price = mine.lower
				end
				flip.bargains = (flip.bargains or 0) + 1
				flip.lower = (flip.lower or 0) + (price < full and 1 or 0)
				flip.off = (flip.off or 0) + math.max(0, full - price)
			end
		end
		if mine.over then
			return stop("The seller ended the talk")
		elseif not going() then
			return stop("Stopped")
		elseif slot:GetAttribute("CarName") ~= r.key or price <= 0 or price > r.price then
			return stop("The car or its price changed")
		end
		local ok, why = allowed(price)
		if not ok then
			return stop("Not bought: " .. tostring(why))
		end
		local before, cash, fresh = serials(), Ctx.num(MONEY), nil :: string?
		if not patient(send, "Buy.Auth", slot) then
			return stop("The purchase was not sent")
		end
		Ctx.waitFor(function() -- also after STOP: the purchase is on its way, and its car has to be known
			for _, c in api.cars() do
				local key = c:GetAttribute("CarName")
				local other = false -- another model that is still on its way from an earlier purchase. Of the same model either one will do, adopt() takes the second
				for _, late in key ~= r.key and flip.late or {} do
					other = other or late.key == key
				end
				if not before[c.Name] and not other then
					fresh = c.Name
				end
			end
			return fresh ~= nil or not mine.sold and Logic.tellsFull(saidSince(began))
		end, 15)
		if not fresh then
			table.insert(flip.late, { before = before, key = r.key, title = r.title, ends = os.clock() + 180 })
			flip.saidNo = not mine.sold
			local said = saidSince(began)
			return stop(mine.sold and "Sold, but the car did not arrive yet" or "The seller did not sell it" .. (said and ": " .. said or ""))
		end
		deal = nil
		local paid = cash - Ctx.num(MONEY)
		paid = paid > 0 and paid or price
		mineNow(fresh :: string)
		if not mine.over then
			Ctx.waitFor(function()
				return mine.over
			end, 2)
		end
		patient(send, "Car.Return", fresh) -- the phone's "Return to dealer": no driving
		flip.last = ("bought %s for %s"):format(r.title, Logic.cash(paid))
		Ctx.log(flip.last)
		flip.paid = paid
		return true, ("Bought %s for %s. It waits at your dealership"):format(r.title, Logic.cash(paid))
	end

	function api.buyNow(r): (string, string) -- the button of the Market list, after its question
		if byHand then
			return "One purchase at a time", "warn"
		end
		byHand = true
		local ok, good, text = pcall(function(): (boolean, string)
			getUp()
			local there, tone = api.goSlot(r)
			if tone ~= "good" then
				return false, there
			end
			return buyHere(r, api.fireNow, function(price)
				return price <= Ctx.num(MONEY), "not enough cash"
			end, function()
				return Farm.alive
			end)
		end)
		byHand = false
		deal = nil
		if not ok then
			Ctx.log("buying by hand error: " .. tostring(good))
			return "That did not work, see the Log", "bad"
		end
		return text, good and "good" or "warn"
	end

	-- What does not work rests for a while, longer each time, and is tried again. Nothing here switches anything off
	local function resting(key): boolean
		local t = flip.rest[key]
		return t ~= nil and os.clock() < t
	end
	local function rest(key, seconds) -- 3 minutes at most: there is always a next try
		flip.tries[key] = (flip.tries[key] or 0) + 1
		flip.rest[key] = os.clock() + math.min(seconds * 2 ^ (flip.tries[key] - 1), 180)
	end
	local function calm(key)
		flip.tries[key], flip.rest[key] = nil, nil
	end
	local function cost(folder): number
		local n = CFG.ShopPaid[folder.Name] or 0 -- what the script really paid in the workshop counts instead of the game's own sums
		for _, a in n > 0 and { "BoughtPrice", "CheckPrice" } or { "BoughtPrice", "CheckPrice", "FixPrice", "MoneySpent" } do
			n += tonumber(folder:GetAttribute(a)) or 0
		end
		return n
	end
	local function model(folder): any
		local o = folder:FindFirstChild("CarObject")
		return o and o.Value or nil
	end
	local function listed(folder): boolean
		return folder:GetAttribute("Listed") == true
	end
	local function titleOf(folder): string
		local key = folder:GetAttribute("CarName")
		return (api.carName(key, Settings.Cars[key]))
	end
	local function listCount(): number
		local n = 0
		for _, c in api.cars() do
			n += listed(c) and 1 or 0
		end
		return n
	end
	local function sellable(folder): boolean -- the game lets it go and the player did not name it under "Never sell"
		local key = tostring(folder:GetAttribute("CarName"))
		local car = Settings.Cars[key]
		return folder:GetAttribute("CarLockedMirror") ~= true and folder:GetAttribute("GloballyListedID") == nil and car ~= nil
			and not Logic.wanted(table.concat({ key, tostring(car.engName), Logic.realName(key) or "" }, " "), CFG.SellNever, false)
	end
	local function forSale(folder): boolean -- a car the script may sell, listed or not
		return not (api.challenges and api.challenges.holds(folder)) and (CFG.SellAll or CFG.BoughtSerials[folder.Name] == true) and sellable(folder)
	end
	local function stock(): number -- cars that wait for a free place
		local n = 0
		for _, c in api.cars() do
			n += not listed(c) and forSale(c) and 1 or 0
		end
		return n
	end

	-- How many cars may be on sale at once stands nowhere in the client. So cars are listed until the server refuses one, and that number counts
	-- for ten minutes
	local function limit(): number?
		return flip.limit and os.clock() < flip.limitEnds and flip.limit or nil
	end
	local function onSale(): string
		local n = limit()
		return n and ("%d of %d on sale"):format(listCount(), n) or listCount() .. " on sale"
	end
	-- The garage: the player's attribute says how many cars fit, but the server has the last word. So one more is tried, and what it refuses counts
	local function noRoom(): boolean
		local f = flip.full
		return f ~= nil and #api.cars() >= f.count and Ctx.num({ "land", "max" }) == f.max and os.clock() < f.ends
	end
	local function toList(): boolean -- a car waits at home and may be put on sale now
		if limit() and listCount() >= (limit() :: number) then
			return false
		end
		for _, c in api.cars() do
			if not listed(c) and forSale(c) and not resting("list " .. c.Name) then
				return true
			end
		end
		return false
	end
	-- Small deals fill what is left: when there is nothing to sell or no customer comes, a few at a time
	local small = 0 -- bought in this tour
	local function smallOk(): boolean
		if not CFG.GoodFirst then
			return true
		elseif small > 0 then
			return small < 4
		end
		return not toList() and (listCount() == 0 or os.clock() - flip.workAt >= 20)
	end
	local function way(r): number -- seconds
		local spot = api.slotPos(r.name)
		local _, root = Ctx.character()
		if not spot or not root then
			return r.house and 20 or 4
		end
		local far, stop = (root.Position - spot).Magnitude, math.huge
		if far > 330 then
			for _, s in api.stops() do
				stop = math.min(stop, (s.pos - spot).Magnitude)
			end
		end
		return Logic.waySeconds(far, stop < 1e5 and stop or 0)
	end
	-- the best car now: its profit less what the way there costs at the pace of the last half hour. The third: how many cars fit
	local function nextBuy(): (any, string?, number?)
		if noRoom() then
			local n = 0
			for _, c in api.cars() do
				n += forSale(c) and 1 or 0
			end
			return nil, ("garage full, %d cars"):format(#api.cars()) .. (n == 0 and ', all of them your own. Turn on "Sell my other cars too" or make room' or "")
		end
		if api.market.refilling() then
			return nil, "the dealerships get new cars right now"
		end
		local o, why = { maxPrice = CFG.BuyMax, minCash = CFG.BuyLeast, broken = CFG.BuyBroken }, "no car on the market fits your rules"
		local _, money = pace()
		local best, top, fits = nil :: any, -math.huge, 0
		local little = smallOk()
		local rows = Logic.marketList(api.market.list, { sort = "Best profit", broken = true })
		for _, r in rows do
			r.total = r.profit + api.shop.gain(r.car, r.price)
		end
		table.sort(rows, function(a, b)
			if a.total == b.total then
				return a.name < b.name
			end
			return a.total > b.total
		end)
		for _, r in rows do
			if best and r.total <= top then
				fits += not Logic.flipNo(r, o) and (little or not Logic.smallDeal(r.total, CFG.TypicalProfit)) and 1 or 0
			elseif not Logic.flipNo(r, o) then
				local ok, no = Logic.maySpend(r.price, Ctx.num(MONEY), 0, 0, CFG.KeepCash)
				if resting(r.id) then
					why = "trying the next sellers again in a moment"
				elseif not ok then
					why = tostring(no)
				elseif r.house and not api.slotPos(r.name) and not api.market.findable(r) then
					why = CFG.AutoFind and "some houses were not found, next try soon" or 'cars at unknown houses. Turn on "Find cars by itself"'
				elseif not little and Logic.smallDeal(r.total, CFG.TypicalProfit) then
					why = best and why or "only small deals left, selling comes first"
				else
					fits += 1
					local score = r.total - (money or 0) * way(r)
					if Logic.smallDeal(r.total, CFG.TypicalProfit) and CFG.GoodFirst then
						score -= 2e12
					elseif r.house and not api.slotPos(r.name) then -- a search takes a minute or more: cars at known places first
						score -= 1e12
					end
					if score > top then
						best, top = r, score
					end
				end
			end
		end
		return best, not best and why or nil, fits
	end
	flip.next = nextBuy
	local talkSince: number? = nil
	local function talking(): boolean -- the player is in a window of the game; one that never ends does not hold the farm for good
		if LocalPlayer:GetAttribute("IsInConvo") ~= true then
			talkSince = nil
			return false
		end
		talkSince = talkSince or os.clock()
		return os.clock() - (talkSince :: number) < 60
	end
	-- The loop: buy until the garage is full or nothing fits, park and list all of them, sell. The next tour does not wait until all are sold: with
	-- a quarter of the places free it starts as soon as no customer is there, so the others stay on sale meanwhile. For less room it waits longer
	local shopping = true
	local function tour(): any -- the next car to buy, nil = the cars at home come first
		if resting("buying") or not shopping and toList() and not resting("computer") then
			return nil
		end
		local r, _, fits = nextBuy()
		if r and not shopping and listCount() > 0 then
			local size = Ctx.num({ "land", "max" })
			local free = (flip.full and math.min(flip.full.count, size) or size) - #api.cars()
			if os.clock() - flip.workAt < Logic.restockWait(math.min(free, fits or 0), size) then
				return nil
			end
		end
		shopping = r ~= nil
		if not r then
			small = 0
		end
		return r
	end
	function flip.why(): string -- shown when there is really nothing to do
		if resting("buying") then
			return ("next try in %d s"):format(math.ceil(flip.rest.buying - os.clock()))
		end
		local r, why = nextBuy()
		return r and "going for " .. r.title or tostring(why)
	end
	flip.talking = talking
	local breakAt, breakEnds = nil :: number?, nil :: number?
	Ctx.job("safety break", 10, function() -- between two jobs, never in the middle of a deal. Afterwards everything that failed gets a new chance
		if not api.may("AutoPlay") or not CFG.SafetyBreak or byHand then
			breakAt, breakEnds = nil, nil
			return false
		end
		local now = os.clock()
		if breakEnds then
			if now < breakEnds then
				Farm.phase = ("safety break, goes on in %d s"):format(math.ceil(breakEnds - now))
				return true
			end
			breakAt, breakEnds = now + 900, nil
			table.clear(flip.rest)
			table.clear(flip.tries)
			flip.limit, flip.fails, shopping, small = nil, 0, true, 0
			api.market.again()
			Ctx.log("the safety break is over")
			return false
		end
		breakAt = breakAt or now + 900
		if now < (breakAt :: number) or talking() then
			return false
		end
		breakEnds = now + 60
		Ctx.log("safety break: 1 minute")
		getUp()
		return true
	end)
	Ctx.job("buy a car", 400, function()
		if not api.may("AutoPlay") or not api.can("Buy.Auth") or byHand or talking() then
			return false
		end
		adopt()
		local r = tour()
		if not r then
			return false
		end
		local began = os.clock()
		flip.since = flip.since or began
		local lost, left = nil :: any, 0
		if r.house and not api.slotPos(r.name) then
			lost, left = r, select(2, api.market.lost())
		end
		if lost then
			Farm.phase = ("looking for the %s, %d houses to find"):format(lost.title, left)
			getUp()
			local found = api.market.look(lost, function()
				return Farm.running and api.may("AutoPlay")
			end)
			flip.found = (flip.found or 0) + (found and 1 or 0)
			spent("house search", began)
			return true
		end
		Farm.phase = ("buying %s for %s"):format(r.title, Logic.cash(r.price))
		getUp()
		local spot = api.slotPos(r.name)
		if not spot then
			local mark = api.markPos("Dealership")
			if not mark or not Ctx.travel(Ctx.ground(mark)) then
				rest(r.id, 30)
				return true
			end
			Ctx.waitFor(function()
				spot = api.slotPos(r.name)
				return spot ~= nil
			end, 4, 0.2)
		end
		local feet = spot and spot + Vector3.new(3, 0, 3)
		if not feet or not Ctx.travel(feet) then
			if Farm.running then
				rest(r.id, 30)
				flip.last = "could not get to " .. r.title
				Ctx.log(flip.last)
			end
			return true
		end
		task.wait(0.15) -- after a long way the seller loads now; buyHere waits for its prompt
		if Farm.running then
			local near = api.slotPos(r.name)
			if near and (near - spot).Magnitude > 4 then
				Ctx.goTo(near + Vector3.new(3, 0, 3))
			end
		end
		local ok, text = buyHere(r, Ctx.fire, function(price)
			if not api.may("AutoPlay") then
				return false, "switched off"
			end
			return Logic.maySpend(price, Ctx.num(MONEY), 0, 0, CFG.KeepCash)
		end, function()
			return Farm.running
		end)
		if ok then
			calm("buying")
			calm(r.id)
			flip.fails = 0
			small += Logic.smallDeal(r.total or r.profit, CFG.TypicalProfit) and 1 or 0
			CFG.TypicalProfit = CFG.TypicalProfit > 0 and math.floor(CFG.TypicalProfit * 0.9 + (r.total or r.profit) * 0.1) or r.total or r.profit
			spent("buy", began)
			flip.rest[r.id] = os.clock() + 10 -- the list still shows it for a moment
			api.alert("Cars", text)
		elseif Farm.running and flip.saidNo and (Logic.tellsFull(text) or #api.cars() >= Ctx.num({ "land", "max" })) then
			flip.full = { count = #api.cars(), max = Ctx.num({ "land", "max" }), ends = os.clock() + 1800 }
			flip.last = ("garage full with %d cars"):format(#api.cars())
			Ctx.log(flip.last .. ", the server said: " .. text)
		elseif Farm.running then
			api.market.forget(r.name)
			rest(r.id, 45)
			flip.last = r.title .. ": " .. text
			Ctx.log("not bought, " .. flip.last)
			flip.fails = (flip.fails or 0) + 1
			if flip.fails % 4 == 0 then -- something is wrong with all of them: a short break, then on
				rest("buying", 20)
			end
		end
		return true
	end)

	-- selling --------------------------------------------------------------------------------------------------------------------
	function api.ceiling(folder): number? -- the highest price the game lets this car be listed for
		local car = Settings.Cars[folder:GetAttribute("CarName")]
		if not car or not Resale then
			return nil
		end
		local ok, v = pcall(function()
			return Resale.Ceiling(Resale.FromFolder(car, folder, Settings.UpgradeLevelCosts, Settings.ResaleRecoveryV41), api.percent())
		end)
		return ok and type(v) == "number" and v > 0 and v or nil
	end
	local function listIt(folder, ask): (boolean, string, boolean?) -- the third: the server said no
		local m, top = model(folder), api.ceiling(folder)
		if not m or not top then
			return false, "The car is not at your dealership yet"
		end
		local price = math.floor(top * CFG.SellAt / 100)
		local ok, text
		for try = 1, 3 do -- the server counts the computer as open a moment after its screen is there
			ok, text = patient(ask, "Sell.List", m, price, false)
			if ok == true or try == 3 or type(text) ~= "string" or not string.find(string.lower(text), "computer", 1, true) then
				break
			end
			task.wait(2.2)
		end
		if ok == true then
			flip.last = ("listed %s for %s"):format(titleOf(folder), Logic.cash(price))
			Ctx.log(flip.last)
			return true, ("Listed %s for %s"):format(titleOf(folder), Logic.cash(price))
		end
		return false, type(text) == "string" and text or "The game did not list it", ok == false
	end
	local function home(phase): boolean -- at the own dealership; true when standing there
		local spot = api.plotPos()
		local _, root = Ctx.character()
		if not spot or not root then
			return false
		elseif (root.Position - spot).Magnitude <= 60 then
			return true
		end
		Farm.phase = phase
		getUp()
		return Ctx.travel(Ctx.ground(spot))
	end

	-- the computer: the server lists cars only for a player who sits at it (live 27.12.: "You have to be on a Computer to sell.").
	-- It is a desk of the own dealership with the tag PcDesk; its prompt makes the server open the window PlayerGui.Desktop
	local function desk(): (any, any) -- prompt, where to stand
		local plot = api.myPlot()
		local objects = plot and plot:FindFirstChild("Objects")
		for _, m in objects and objects:GetChildren() or {} do
			if CollectionService:HasTag(m, "PcDesk") then
				local seat, prompt = m:FindFirstChildWhichIsA("Seat", true), m:FindFirstChildWhichIsA("ProximityPrompt", true)
				local pos = prompt and prompt.Parent and placeOf(prompt.Parent)
				if prompt and pos then
					return prompt, seat and pos - seat.CFrame.LookVector * 3 or pos + Vector3.new(3, 0, 0)
				end
			end
		end
		return nil, nil
	end
	local function screenOn(): boolean
		local ui = window("Desktop")
		return ui ~= nil and ui.Enabled == true
	end
	local function closePc()
		local ui = window("Desktop")
		if ui and ui.Enabled then
			api.pressButton(at(ui, "MenuStart.LowerFrame.Shutdown")) -- the game's own way out: tells the server, gives the camera back
			if not Ctx.waitFor(function()
				return not ui.Enabled
			end, 2) then
				api.fireNow("Pc.Shutdown")
				ui.Enabled = false
				local cam, _, _, hum = Workspace.CurrentCamera, Ctx.character()
				cam.CameraType = Enum.CameraType.Custom
				if hum then
					cam.CameraSubject = hum
				end
			end
		end
		getUp()
	end
	-- move(feet) brings the player there. -> true, or false and why
	local function openPc(move, going): (boolean, string)
		if screenOn() then
			return true, ""
		end
		local building = window("BuildingUI")
		if building and building:GetAttribute("InBuild") == true then
			return false, "Leave the building mode first"
		end
		local prompt, feet
		Ctx.waitFor(function()
			prompt, feet = desk()
			return prompt ~= nil or not going()
		end, 5, 0.2)
		if not prompt then
			return false, "No computer found at your dealership. Place a desk with a computer"
		elseif not going() or not move(Ctx.ground(feet)) then
			return false, "Could not get to the computer"
		end
		task.wait(0.4)
		for try = 1, 2 do
			usePrompt(prompt, try == 2)
			if Ctx.waitFor(function()
				return screenOn() or not going()
			end, 5) and screenOn() then
				break
			end
		end
		if not screenOn() then
			return false, going() and "The computer did not start" or "Stopped"
		end
		local ui = window("Desktop")
		Ctx.waitFor(function() -- its start picture
			local cover = ui:FindFirstChild("Loading")
			return not going() or not ui.Enabled or not cover or cover.Visible == false
		end, 10)
		return ui.Enabled == true, "The computer went off again"
	end
	local function freeSlots(): number
		return (limit() or math.huge) - listCount()
	end

	-- The server lists only cars that stand on the floor of the dealership (live 27.12.: "The vehicle must be on your plot to be listed."). A bought car
	-- arrives on a ParkingSpawn in front of it. So the player sits down in it, it moves to a free place inside, the player gets out
	flip.move, flip.moved, flip.high = {}, 0, {}
	local function floors(): any -- the plot itself and the tiles the player added, the same parts the game's own builder asks for
		local plot, out = api.myPlot(), {}
		local ground = plot and plot:FindFirstChild("Ground")
		if ground and ground:IsA("BasePart") then
			table.insert(out, ground)
		end
		local more = plot and plot:FindFirstChild("Expansions")
		for _, p in more and more:GetChildren() or {} do
			if p:IsA("BasePart") then
				table.insert(out, p)
			end
		end
		return out
	end
	local function inside(m): boolean
		for _, f in floors() do
			local p = f.CFrame:PointToObjectSpace(m:GetPivot().Position)
			if Logic.onFloor(p.X, p.Z, f.Size.X, f.Size.Z) then
				return true
			end
		end
		return false
	end
	local function freeSpot(m): any -- CFrame on the floor (its height is the surface), nil = no room
		local wide = math.clamp(tonumber(m:GetAttribute("DLHullSizeX")) or 9, 6, 13) + 2
		local long = math.clamp(tonumber(m:GetAttribute("DLHullSizeZ")) or 23, 12, 32) + 2
		local cars = Workspace:FindFirstChild("PlayersCars")
		local _, pc = desk()
		local land = api.plotPos()
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { m, LocalPlayer.Character }
		for pass = 1, 2 do -- the second one minds only other cars: a building can be one big part
			for _, f in floors() do
				for _, s in Logic.floorSpots(f.Size.X, f.Size.Z, wide, long) do
					local at = f.CFrame * CFrame.new(s.x, f.Size.Y / 2, s.z) * CFrame.Angles(0, s.turned and math.pi / 2 or 0, 0)
					local function near(p, d): boolean
						return p ~= nil and Vector3.new(p.X - at.Position.X, 0, p.Z - at.Position.Z).Magnitude < d
					end
					if not near(pc, 18) and not near(land, 14) and not api.shop.taken(at, wide, long) then
						local free = true
						for _, part in Workspace:GetPartBoundsInBox(at * CFrame.new(0, 3.7, 0), Vector3.new(wide, 5, long), params) do
							if cars and part:IsDescendantOf(cars) or pass == 1 and part.CanCollide then
								free = false
								break
							end
						end
						if free then
							return at
						end
					end
				end
			end
		end
		return nil
	end
	-- the player into the driver's seat of a car. -> its seat, or nil and why
	local function sitDown(m, top, move, going): (any, string)
		local _, _, hum = Ctx.character()
		local seat, prompt = m:FindFirstChild("DriverSeat", true), m:FindFirstChild("DrivePrompt", true)
		local slow = flip.slow == true
		if not hum or not seat or not prompt then
			return nil, "The car is not loaded yet"
		elseif seat.Occupant and seat.Occupant ~= hum then
			return nil, "Somebody sits in it"
		elseif hum.SeatPart ~= seat then
			getUp()
			local door = placeOf(prompt.Parent) or seat.Position
			local out = Vector3.new(door.X - seat.Position.X, 0, door.Z - seat.Position.Z)
			out = out.Magnitude > 0.5 and out.Unit or -seat.CFrame.RightVector
			if not move(Vector3.new(door.X, top, door.Z) + out * 3) then
				return nil, "Could not get to the car"
			end
			task.wait(slow and 0.3 or 0.1)
			for try = 1, 3 do
				usePrompt(prompt, try == 2)
				if Ctx.waitFor(function()
					return hum.SeatPart == seat or not going()
				end, 2.5) then
					break
				end
			end
			if hum.SeatPart ~= seat then
				return nil, going() and "Could not get into the car" or "Stopped"
			end
			task.wait(slow and 0.5 or 0.25) -- from now on this PC moves the car
		end
		return seat, ""
	end
	flip.sitDown, flip.model = sitDown, model
	-- moves the car the player sits in. fits() = is it where it should be
	local function shift(m, seat, to, going, fits): boolean
		local _, _, hum = Ctx.character()
		for try = 1, 3 do
			if not going() or not hum or hum.SeatPart ~= seat then
				break
			end
			for _, p in m:GetDescendants() do
				if p:IsA("BasePart") then
					p.AssemblyLinearVelocity, p.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
				end
			end
			m:PivotTo(to)
			task.wait((flip.slow or try > 1) and 1 or 0.4) -- to see the server put it back. What comes later is seen before the car is listed
			if fits() and (m:GetPivot().Position - to.Position).Magnitude < 10 then
				return true
			end
		end
		return false
	end
	local function toFloor(folder, move, going): (boolean, string)
		local m = model(folder)
		if not m then
			return false, "The car is not at your dealership yet"
		elseif inside(m) and not flip.move[folder.Name] and not api.shop.holds(m) then
			return true, ""
		end
		local ground = floors()[1]
		if not ground then
			return false, "The floor of your dealership is not loaded"
		end
		local spot = freeSpot(m)
		if not spot then
			return false, "No free place on your dealership floor"
		end
		local top = ground.Position.Y + ground.Size.Y / 2
		local seat, why = sitDown(m, top, move, going)
		if not seat then
			return false, why
		end
		local high = flip.high[folder.Name] or math.clamp(m:GetPivot().Position.Y - top, 1.5, 6) -- how high it stands on its wheels
		local good = shift(m, seat, spot * CFrame.new(0, high + 0.3, 0), going, function()
			return inside(m) and not api.shop.holds(m)
		end)
		getUp()
		if not good then
			return false, "The car did not stay on the floor"
		end
		flip.move[folder.Name] = nil
		flip.moved += 1
		task.wait(flip.slow and 0.3 or 0.1)
		return true, ""
	end
	-- brings a car to the dealership that is not there or only half loaded
	local function fetch(folder, going, send): boolean
		local function whole(): boolean
			local m = model(folder)
			return m ~= nil and (inside(m) or m:FindFirstChild("DriverSeat", true) ~= nil and m:FindFirstChild("DrivePrompt", true) ~= nil)
		end
		local function done(): boolean
			return whole() or not going()
		end
		if not Ctx.waitFor(done, 4, 0.2) then
			patient(send, "Car.Return", folder.Name)
			Ctx.waitFor(done, 8, 0.2)
		end
		return whole()
	end
	-- into the workshop on the plot, upgrades, and out again with toFloor. Whatever goes wrong here: the car is sold as it is
	local function upgrade(folder, going)
		local shop = api.shop
		local m, ground = model(folder), floors()[1]
		local prompt = shop.prompt()
		if not m or not ground or not prompt then
			return
		end
		for _, c in api.cars() do -- another car of the player stands there
			local other = c ~= folder and model(c)
			if other and shop.holds(other) then
				Farm.phase = "making room in the workshop"
				if not toFloor(c, Ctx.travel, going) then
					shop.rest, shop.last = os.clock() + 60, titleOf(c) .. " stands in the workshop"
					Ctx.log("workshop: " .. shop.last)
					return
				end
			end
		end
		local top = ground.Position.Y + ground.Size.Y / 2
		for round = 1, 2 do -- the second time all the way out and in again, facing the other way
			Farm.phase = ("bringing %s to your workshop"):format(titleOf(folder))
			local seat, why = sitDown(m, top, Ctx.travel, going)
			if seat and round == 1 and not shop.holds(m) then -- how high it stands on its wheels: only true once it has landed
				shop.stands(m, 0.2, going)
				flip.high[folder.Name] = math.clamp(m:GetPivot().Position.Y - top, 1.2, 4)
			end
			local high = flip.high[folder.Name] or 2
			local turned = round == 2
			local function park(): boolean
				local to = seat and shop.place(m, high, turned)
				return to ~= nil and shift(m, seat, to, going, function()
					return shop.holds(m)
				end)
			end
			if not park() then
				if going() then
					shop.rest, shop.last = os.clock() + 30, seat and "the car did not stay in the workshop" or why
					Ctx.log("workshop: " .. shop.last)
				end
				return
			end
			local began = os.clock()
			local got = shop.work(folder, m, prompt, function(): boolean
				turned = not turned
				return park()
			end, function(): boolean
				getUp()
				local p = placeOf(prompt.Parent)
				local mid = m:GetPivot().Position
				local back = Vector3.new(mid.X - p.X, 0, mid.Z - p.Z)
				return Ctx.travel(Vector3.new(p.X, top, p.Z) + (back.Magnitude > 1 and back.Unit * 2 or Vector3.zero))
			end, going, round == 2)
			if got then
				spent("upgrade", began)
			end
			if got ~= nil or not going() or round == 2 or not toFloor(folder, Ctx.travel, going) then
				return
			end
		end
	end
	local function wantsFloor(text): boolean
		return type(text) == "string" and string.find(string.lower(text), "plot", 1, true) ~= nil
	end

	Ctx.job("list a car", 300, function()
		adopt()
		if not api.may("AutoPlay") or not api.can("Sell.List") or byHand or talking() or freeSlots() <= 0 or resting("computer") then
			return false
		end
		local list: any = {}
		for _, c in api.cars() do
			if not listed(c) and forSale(c) and not resting("list " .. c.Name) then
				table.insert(list, c)
			end
		end
		if #list == 0 or tour() then -- the shopping tour is not over yet
			return false
		elseif not home("going to your dealership to list cars") then
			rest("computer", 20)
			return true
		end
		table.sort(list, function(a, b) -- the most money first
			return (api.ceiling(a) or 0) - cost(a) > (api.ceiling(b) or 0) - cost(b)
		end)
		local function going(): boolean
			return Farm.running and api.may("AutoPlay")
		end
		local ready: any = {}
		local slowOnes = false
		for _, c in list do
			if not going() or #ready >= freeSlots() then
				break
			elseif #ready > 0 and listCount() > 0 and canPress and flip.customer() then
				return true -- a customer for a car on sale comes first, the rest is parked after that
			elseif slowOnes and #ready >= 4 then
				break -- upgrades take a while: these four go on sale first
			end
			local began, moved = os.clock(), flip.moved
			Farm.phase = "parking " .. titleOf(c) .. " on your floor"
			local ok, text = false, "The car did not come to your dealership"
			if fetch(c, going, Ctx.fire) then
				if api.shop.wants(c) then
					slowOnes = true
					upgrade(c, going)
					began = os.clock()
					Farm.phase = "parking " .. titleOf(c) .. " on your floor"
				end
				ok, text = toFloor(c, Ctx.travel, going)
			end
			if ok then
				table.insert(ready, c)
				if flip.moved > moved then
					spent("park", began)
				end
			elseif going() then
				rest("list " .. c.Name, 30)
				flip.last = titleOf(c) .. " not listed: " .. text
				Ctx.log(flip.last)
			end
		end
		list = ready
		if #list == 0 or not going() then
			return true
		end
		Farm.phase = "starting your computer"
		local began = os.clock()
		local on, why = openPc(Ctx.travel, going)
		spent("computer", began)
		if on then
			calm("computer")
			local free = freeSlots()
			for _, c in list do
				if free <= 0 or not going() or not screenOn() then
					break
				end
				Farm.phase = "listing " .. titleOf(c)
				began = os.clock()
				local ok, text, no = false, "", false
				local m = model(c)
				if m and not inside(m) then -- the server put it back after all
					text = "the server put it back, parking slower from now on"
					flip.slow = true
				else
					ok, text, no = listIt(c, Ctx.ask)
				end
				if ok then
					free -= 1
					spent("list", began)
					calm("list " .. c.Name)
					flip.rest["list " .. c.Name] = os.clock() + 20 -- the attribute follows a moment later
				elseif going() and wantsFloor(text) then
					flip.move[c.Name] = true -- next time to another place, also when it seems to stand inside
					rest("list " .. c.Name, 10)
					flip.last = titleOf(c) .. " not listed: " .. text
					Ctx.log(flip.last)
				elseif going() and no and listCount() > 0 and not Logic.tellsToWait(text) and not string.find(string.lower(text), "computer", 1, true) then
					flip.limit, flip.limitEnds = listCount(), os.clock() + 600
					Ctx.log(("%d cars on sale is the most right now: %s"):format(flip.limit, text))
					break
				elseif going() then
					rest("list " .. c.Name, 30)
					flip.last = titleOf(c) .. " not listed: " .. text
					Ctx.log(flip.last)
				end
			end
		elseif going() then
			rest("computer", 20)
			flip.last = why
			Ctx.log("not listed: " .. why)
		end
		closePc()
		flip.workAt = os.clock()
		return true
	end)
	-- The button "Sell all cars": every chosen car goes onto the floor and on sale. While the farm runs it is a job, otherwise a trip by hand;
	-- START in the middle hands it over. q = { want, done, no = serial -> why not, tries, good, count, fails, stopped }
	local function outChoice(): (any, number) -- the cars the button would take now, and how many of the chosen ones stay out
		local out, kept = {}, 0
		for _, c in api.cars() do
			if not listed(c) and (CFG.SellOut == "All" or CFG.BoughtSerials[c.Name] == true) then
				if sellable(c) then
					table.insert(out, c)
				else
					kept += 1
				end
			end
		end
		return out, kept
	end
	local function outLeft(q): any
		local out = {}
		for _, c in api.cars() do
			if q.want[c.Name] and not q.done[c.Name] and not q.no[c.Name] and not listed(c) and sellable(c) then
				table.insert(out, c)
			end
		end
		return out
	end
	local function outEnd(q, why: string?): string
		if flip.out == q then
			flip.out = nil
			local text = ("%d of %d cars listed"):format(q.good, q.count)
			local _, no = next(q.no)
			why = why or no
			flip.outSaid = text .. (why and q.good < q.count and ". " .. why or "")
			Ctx.log("sell all cars: " .. flip.outSaid)
			for serial, reason in q.no do
				for _, c in api.cars() do
					if c.Name == serial then
						Ctx.log(("sell all cars: %s not listed: %s"):format(titleOf(c), reason))
					end
				end
			end
		end
		return flip.outSaid
	end
	local function outStopped(q): boolean -- STOP was pressed after the button
		return CFG.StoppedAt ~= 0 and CFG.StoppedAt ~= q.stopped
	end
	local function outSay(q, text)
		q.now = text
		if Farm.running then
			Farm.phase = text
		end
	end
	local function outRound(q, move, send, ask, going)
		local function selling(): boolean -- customers make room meanwhile
			return api.may("AutoPlay") and canPress and listCount() > 0
		end
		local function trouble(why) -- not the fault of one car
			if going() then
				q.fails += 1
				q.wait = os.clock() + 5
				if q.fails >= 3 then
					outEnd(q, why)
				end
			end
		end
		local function refuse(c, why)
			q.tries[c.Name] = (q.tries[c.Name] or 0) + 1
			if q.tries[c.Name] >= 2 then
				q.no[c.Name] = why
			end
		end
		local list = outLeft(q)
		if #list == 0 then
			outEnd(q)
			return
		elseif freeSlots() <= 0 then
			if selling() then
				q.wait = os.clock() + 5
			else
				outEnd(q, ("The game allows %d cars on sale right now"):format(limit() or 0))
			end
			return
		end
		local spot = api.plotPos()
		local _, root = Ctx.character()
		if not spot or not root then
			trouble("Your dealership is not there yet")
			return
		elseif (root.Position - spot).Magnitude > 60 and not screenOn() then
			outSay(q, "going to your dealership")
			getUp()
			if not move(Ctx.ground(spot)) then
				trouble("Could not get to your dealership")
				return
			end
		end
		local ready: any = {}
		for i, c in list do
			if not going() then
				return
			elseif #ready >= freeSlots() then
				break
			elseif #ready > 0 and selling() and flip.customer() then
				return -- the customer first. What is parked stays parked
			end
			outSay(q, ("parking %s, %d of %d"):format(titleOf(c), i, #list))
			local ok, text = false, "The car did not come to your dealership"
			if fetch(c, going, send) then
				if api.may("AutoPlay") and api.shop.wants(c) then
					upgrade(c, going)
				end
				ok, text = toFloor(c, move, going)
			end
			if ok then
				table.insert(ready, c)
			elseif going() then
				if text == "No free place on your dealership floor" and selling() then -- sold cars make room
					q.wait = os.clock() + 20
					break
				end
				refuse(c, text)
			end
		end
		if #ready == 0 or not going() then
			return
		end
		outSay(q, "starting your computer")
		local on, why = openPc(move, going)
		if not on then
			closePc()
			trouble(why)
			return
		end
		q.fails = 0
		local said, row = nil :: string?, 0 -- the same no for two cars in a row is about the places, not about the cars
		for i, c in ready do
			if not going() or not screenOn() then
				break
			end
			outSay(q, ("listing %s, %d of %d"):format(titleOf(c), i, #ready))
			local m = model(c)
			if not m or not inside(m) then
				flip.slow = true
				refuse(c, "The car did not stay on the floor")
			else
				local ok, text, no = listIt(c, ask)
				if ok then
					q.done[c.Name] = true
					q.good += 1
					said, row = nil, 0
					calm("list " .. c.Name)
					flip.rest["list " .. c.Name] = os.clock() + 20 -- the attribute follows a moment later
				elseif going() then
					if wantsFloor(text) then
						flip.move[c.Name] = true
					end
					refuse(c, text)
					if no and not wantsFloor(text) and not Logic.tellsToWait(text) and not string.find(string.lower(text), "computer", 1, true) then
						row = text == said and row + 1 or 1
						said = text
						if row >= 2 and listCount() > 0 then
							for _, x in ready do -- it was not their fault
								if q.no[x.Name] == text then
									q.no[x.Name] = nil
								end
								q.tries[x.Name] = nil
							end
							flip.limit, flip.limitEnds = listCount(), os.clock() + 600
							Ctx.log(("%d cars on sale is the most right now: %s"):format(flip.limit, text))
							break
						end
					end
				end
			end
		end
		closePc()
		flip.workAt = os.clock()
	end
	api.always("sell all cars stop", 0.2, function() -- no job runs after STOP, and the next START must not go on with it
		if flip.out and outStopped(flip.out) then
			outEnd(flip.out, "Stopped")
		end
	end)
	Ctx.job("sell all cars", 200, function()
		local q = flip.out
		if not q or byHand then
			return false
		elseif talking() or q.wait and os.clock() < q.wait then
			return false
		end
		q.wait = nil
		outRound(q, Ctx.travel, Ctx.fire, Ctx.ask, function()
			return Farm.running and flip.out == q
		end)
		return q.wait == nil
	end)
	function flip.outText(): string
		local q = flip.out
		if q then
			return ("%d of %d listed, %s"):format(q.good, q.count, q.now or "starting")
		end
		local n, kept = outChoice()
		return (flip.outSaid and flip.outSaid .. ". " or "") .. ("%d cars to list"):format(#n) .. (kept > 0 and (", %d stay: locked or on your never sell list"):format(kept) or "")
	end
	function flip.sellOut(): (string, string)
		if flip.out then
			return "Stopped. " .. outEnd(flip.out, "Stopped"), "info"
		elseif not api.can("Sell.List") then
			return "This version of the game has no way to list cars", "warn"
		elseif byHand then
			return "One thing at a time", "warn"
		end
		local list = outChoice()
		if #list == 0 then
			return "There is no car to list", "info"
		end
		local q: any = { want = {}, done = {}, no = {}, tries = {}, good = 0, count = #list, fails = 0, stopped = CFG.StoppedAt }
		for _, c in list do
			q.want[c.Name] = true
		end
		flip.out, flip.outSaid = q, nil
		Ctx.log(("sell all cars: %d cars, %s"):format(#list, CFG.SellOut))
		if Farm.running then
			return ("Selling %d cars"):format(#list), "good"
		end
		byHand = true
		local function going(): boolean
			return Farm.alive and not Farm.running and flip.out == q and not outStopped(q)
		end
		local ok, err = pcall(function()
			while going() do
				if q.wait and os.clock() < q.wait then
					task.wait(0.2)
				else
					q.wait = nil
					outRound(q, function(feet): boolean
						return (api.quietTrip("your dealership", feet))
					end, api.fireNow, api.askNow, going)
					task.wait()
				end
			end
		end)
		if Farm.alive then
			pcall(closePc)
		end
		byHand = false
		if not ok then
			Ctx.log("sell all cars error: " .. tostring(err))
			outEnd(q, "Something went wrong, see the Log")
			return flip.outSaid, "bad"
		elseif flip.out == q and Farm.running then
			return "The farm goes on with it", "info"
		elseif flip.out == q then
			outEnd(q, "Stopped")
		end
		return flip.outSaid, q.good == q.count and "good" or "warn"
	end
	-- List and Unlist of the page, after a click
	local function byComputer(what, before: any?): (string, string)
		if byHand then
			return "One thing at a time", "warn"
		end
		byHand = true
		local ok, good, text = pcall(function(): (boolean, string)
			local spot = api.plotPos()
			local _, root = Ctx.character()
			local function move(feet): boolean
				return (api.quietTrip("your computer", feet))
			end
			if not spot or not root then
				return false, "Your dealership is not there yet"
			elseif not screenOn() and (root.Position - spot).Magnitude > 60 then
				getUp()
				if not api.quietTrip("your dealership", Ctx.ground(spot)) then
					return false, "Could not get to your dealership"
				end
			end
			local function alive(): boolean
				return Farm.alive
			end
			if before then
				local ready, no = before(move, alive)
				if not ready then
					return false, no
				end
			end
			local on, why = openPc(move, alive)
			if not on then
				return false, why
			end
			return what()
		end)
		pcall(closePc)
		byHand = false
		if not ok then
			Ctx.log("the computer by hand error: " .. tostring(good))
			return "That did not work, see the Log", "bad"
		end
		return text, good and "good" or "warn"
	end

	-- customers: the game's own window, read and answered like a player would ----------------------------------------------------
	function flip.customer(): any
		local folder, spot = Workspace:FindFirstChild("Characters"), api.plotPos()
		local best, far = nil, 140
		for _, m in folder and spot and folder:GetChildren() or {} do
			local p = m:FindFirstChild("BotInteractionPrompt", true)
			if p and p.Enabled ~= false and not resting(m) then
				local pos = m:IsA("Model") and m:GetPivot().Position or placeOf(p.Parent)
				local d = pos and (pos - spot).Magnitude
				if d and d < far then
					best, far = { model = m, prompt = p, pos = pos }, d
				end
			end
		end
		return best
	end
	local function asked(ui): (number?, number, string) -- asking price, what that car cost, its serial. A car that cannot be told apart counts as the dearest one
		local asking = Logic.readOffer(at(ui, "CarInfo.Details.SellPrice") and at(ui, "CarInfo.Details.SellPrice").Text)
		local label, built = at(ui, "CarInfo.CarName.TextLabel"), at(ui, "CarInfo.Details.Model") -- the label Mileage is never filled by the game
		local year, most, one, id = built and Logic.readOffer(built.Text), 0, nil :: number?, "?"
		local sure: any = false
		for _, c in api.cars() do
			if listed(c) then
				local car = Settings.Cars[c:GetAttribute("CarName")] or {}
				most = math.max(most, cost(c))
				local fits = asking ~= nil and math.abs(math.floor((api.ceiling(c) or 0) * CFG.SellAt / 100) - asking) <= asking * 0.01 -- tells an upgraded car from the same model without
				if label and (label.Text == car.engName or label.Text == car.FakeName) and (year == nil or tonumber(c:GetAttribute("Year")) == year) then
					if fits and not sure or fits == sure and cost(c) >= (one or 0) then
						one, id, sure = cost(c), c.Name, fits
					end
				end
			end
		end
		return asking, one or most, id
	end
	-- the chance the game itself shows beside the amount, only with the pass Convince Skill. nil = not shown
	local function chanceOf(ui): any
		local lock, box, said = at(ui, "Main.BaraginUI.Percentage.Lock"), at(ui, "Main.BaraginUI.TextBox"), at(ui, "Main.BaraginUI.Percentage.ChancePercentage")
		if not lock or lock.Visible ~= false or not box or not said then
			return nil
		end
		return function(amount): number?
			box.Text = tostring(amount)
			task.wait(0.05)
			return Logic.readOffer(said.Text)
		end
	end
	local function question(ui, msg): number? -- presses Sell: the game writes the offer that counts now into its question
		local sure = at(ui, "ConfirmationFrame")
		for _ = 1, 3 do -- a press that came too early is lost
			api.pressButton(at(ui, "Main.Sell"))
			if Ctx.waitFor(function()
				return sure.Visible or not Farm.running or not ui.Enabled
			end, 1) then
				break
			end
		end
		task.wait(0.1)
		return ui.Enabled and sure.Visible and Logic.readOffer(msg.Text) or nil
	end
	-- asks for more, at most twice. -> the offer that counts now, nil when the customer left
	local function haggle(ui, msg, offer, asking, least): number?
		local how = Logic.HAGGLE[CFG.Haggle]
		local box, send = at(ui, "Main.BaraginUI.TextBox"), at(ui, "Main.BaraginUI.PromptBaragin")
		if not how or not box or not send then
			return offer
		end
		local chance = chanceOf(ui)
		if not chance and Logic.stopAsking(CFG.HaggleNo, CFG.HaggleLuck) then
			return offer
		end
		for _ = 1, 2 do
			local want = Logic.askMore(offer, asking, how, CFG.HaggleLuck, chance)
			if not want or want <= offer or not Farm.running then
				break
			end
			if offer < least and want < least and least <= offer * 1.2 then
				want = least
			end
			Farm.phase = ("asking for %s instead of %s"):format(Logic.cash(want), Logic.cash(offer))
			box.Text = tostring(want)
			task.wait(0.15)
			api.pressButton(send)
			Ctx.waitFor(function()
				return not ui.Enabled or not Farm.running
			end, 2.5) -- the answer of the server
			local now = Farm.running and question(ui, msg)
			local took = now and now >= want
			if not chance then
				Ctx.set("HaggleLuck", Logic.luck(CFG.HaggleLuck, took, not ui.Enabled))
				CFG.HaggleNo = took and 0 or CFG.HaggleNo + 1
				if CFG.HaggleNo == Logic.NOES then
					Ctx.log("customers do not pay more when asked: their offers are taken as they are from now on")
				end
			end
			flip.asked += 1
			flip.raised += took and 1 or 0
			if not now then
				if Farm.running then
					return nil
				end
				return offer
			end
			offer = now
			if not took then
				break
			end
		end
		return offer
	end
	local openSince = nil :: number?
	Ctx.job("answer a customer", 100, function()
		local began = os.clock()
		if not api.may("AutoPlay") or not canPress or byHand then
			return false
		end
		local ui = window("SaleUI2")
		local msg = ui and at(ui, "ConfirmationFrame.Main.Msg")
		if not msg then
			return false
		end
		openSince = ui.Enabled and (openSince or os.clock()) or nil
		local c = nil :: any
		if openSince then -- the player is talking, or the window came after the wait below. Nobody answers for 20 s: the script does
			if os.clock() - openSince < 20 then
				return false
			end
		else
			c = flip.customer()
			if not c or talking() then
				return false
			end
			local _, root = Ctx.character()
			if shopping and root and (root.Position - c.pos).Magnitude > 200 and tour() then -- they wait, the tour goes on
				return false
			end
			began = os.clock()
			Farm.phase = "a customer is here"
			getUp()
			if not Ctx.travel(c.pos + Vector3.new(3, 0, 3)) or not Farm.running then
				flip.rest[c.model] = os.clock() + 20
				return true
			end
			msg.Text = "" -- the offer of the last customer stands there until this one has spoken
			usePrompt(c.prompt)
			if not Ctx.waitFor(function()
				return ui.Enabled or not Farm.running
			end, 6) or not ui.Enabled then
				flip.rest[c.model] = os.clock() + 20
				return true
			end
		end
		openSince = nil
		flip.workAt = os.clock()
		Farm.phase = "listening to the customer"
		Ctx.waitFor(function()
			return Logic.readOffer(msg.Text) ~= nil or not ui.Enabled or not Farm.running
		end, 15)
		task.wait(0.2) -- the buttons work a moment after the offer
		local offer = Logic.readOffer(msg.Text)
		if not ui.Enabled or not Farm.running then
			return true -- after STOP the window stays open for the player
		end
		if c then
			flip.rest[c.model] = os.clock() + 30
		end
		local asking, paid, id = asked(ui)
		local least = Logic.leastOffer(asking, paid, flip.refused[id] or 0)
		local first = offer
		if offer and asking then
			api.shop.offered(id, offer, asking)
		end
		if offer and asking then
			offer = haggle(ui, msg, offer, asking, least)
			if not offer then
				flip.last = ("a customer left when asked for more than %s"):format(Logic.cash(first))
				Ctx.log(flip.last)
				return true
			elseif not Farm.running then
				return true
			end
		end
		local cash = Ctx.num(MONEY)
		if offer and asking and offer >= least then
			local now = question(ui, msg)
			if not Farm.running then
				return true
			elseif not now or now < least then -- it changed while we looked
				api.pressButton(at(ui, "Main.Cancel"))
				return true
			end
			offer = now
			Farm.phase = "selling for " .. Logic.cash(offer)
			api.pressButton(at(ui, "ConfirmationFrame.Main.Accept"))
			Ctx.waitFor(function()
				return Ctx.num(MONEY) > cash
			end, 8)
			if Ctx.num(MONEY) > cash then
				flip.sold += 1
				CFG.SoldEver += 1
				Ctx.saveSettings()
				flip.earned += offer - paid
				flip.since = flip.since or began
				table.insert(flip.sales, { os.clock(), offer - paid })
				if #flip.sales > 600 then
					table.remove(flip.sales, 1)
				end
				api.shop.wasSold(id, offer - paid)
				spent("sell", began)
				flip.refused[id] = nil
				flip.last = ("sold for %s, %s profit"):format(Logic.cash(offer), Logic.cash(offer - paid)) .. (offer > (first or offer) and (", %s more than offered"):format(Logic.cash(offer - (first :: number))) or "")
				api.alert("Cars", "Car " .. flip.last)
			else
				Ctx.log("a sale for " .. Logic.cash(offer) .. " did not go through")
			end
		else
			flip.refused[id] = (flip.refused[id] or 0) + 1
			flip.last = ("offer of %s declined, %s is the least"):format(Logic.cash(offer), Logic.cash(least))
			Ctx.log(flip.last)
			api.pressButton(at(ui, "Main.Cancel"))
		end
		Ctx.waitFor(function()
			return not ui.Enabled
		end, 5)
		flip.workAt = os.clock()
		return true
	end)
	Ctx.job("wait for customers", 800, function()
		if not api.may("AutoPlay") or listCount() == 0 or byHand or talking() then
			return false
		end
		if home("going to your dealership") then
			local now = os.clock()
			if flip.waitAt and now - flip.waitAt < 2 then
				local t = flip.time.wait or { 1, 0 }
				t[2] += now - flip.waitAt
				flip.time.wait = t
			end
			flip.waitAt = now
			Farm.phase = "waiting for customers, " .. onSale()
			return true
		end
		return false
	end)

	-- the page
	local S = "Auto play"
	Ctx.option({ tab = T, section = S, kind = "info", title = "Now", order = 2, fn = function()
		return not CFG.AutoPlay and "auto play is off" or not Farm.running and "press START" or tostring(Farm.phase)
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Next purchase", order = 3, fn = function()
		local r, why = nextBuy()
		return r and ("%s, %s profit"):format(r.title, Logic.cash(r.total)) or tostring(why)
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "On sale", order = 4, fn = function()
		return onSale() .. (stock() > 0 and (", %d waiting"):format(stock()) or "")
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Bought / sold", order = 5, fn = function()
		return flip.bought .. " / " .. flip.sold
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Profit", order = 6, fn = function()
		return Logic.cash(flip.earned)
	end })
	local function speed(): string
		local cars, money = pace()
		return cars and money and ("%s and %d cars an hour"):format(Logic.cash(money * 3600), math.floor(cars * 3600 + 0.5)) or "measuring"
	end
	Ctx.option({ tab = T, section = S, kind = "info", title = "Pace", order = 6.5, fn = speed })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Last", order = 7, fn = function()
		return flip.last
	end })
	if not canPress then
		Ctx.option({ tab = T, section = S, kind = "info", title = "Customers", order = 8, fn = function()
			return "your executor cannot press buttons"
		end })
	end
	api.page(T, function(p)
		return { api.table(p, { title = "My cars", below = true, empty = "You own no car yet.", max = 30, buttons = { { "List" }, { "Unlist" } }, note = function(all)
			return ("%d of %d places"):format(all, Ctx.num({ "land", "max" }))
		end, rows = function()
			local out = {}
			for _, c in api.cars() do
				local top, paid = api.ceiling(c), cost(c)
				local on, broken = listed(c), c:GetAttribute("IsBroken")
				local bits = { on and "listed" or "not listed", "cost " .. Logic.cash(paid) }
				if broken == true or broken == "Broken" then
					table.insert(bits, 1, "broken")
				end
				if CFG.BoughtSerials[c.Name] then
					table.insert(bits, "bought by the script")
				end
				table.insert(out, { title = titleOf(c), sub = table.concat(bits, ", "), value = top and "$" .. Logic.commas(top) or "-", under = top and (top >= paid and "+" or "") .. Logic.cash(top - paid) or "",
					valueTone = top and top >= paid and "good" or "bad", tone = on and "good" or "faint", order = tostring(on) .. c.Name, act = {
						not on and api.can("Sell.List") and function()
							return byComputer(function()
								return listIt(c, api.askNow)
							end, function(move, alive)
								return toFloor(c, move, alive)
							end)
						end or nil,
						on and api.can("Sell.Unlist") and function()
							return byComputer(function()
								local ok, text = api.askNow("Sell.Unlist", model(c))
								return ok == true, ok == true and "Taken down" or type(text) == "string" and text or "The game did not take it down"
							end)
						end or nil } })
			end
			table.sort(out, function(a, b)
				return a.order > b.order
			end)
			return out
		end }) }
	end)
	Ctx.row("Trips", function()
		return ("%d by the game's teleport, %d of those failed"):format(api.rides.good, api.rides.bad)
	end)
	Ctx.row("Pace", function() -- the last half hour, and where the time went since the start
		local out = {}
		for _, k in { "buy", "house search", "upgrade", "park", "computer", "list", "sell" } do
			local t = flip.time[k]
			if t then
				table.insert(out, ("%s %d x %.1f s"):format(k, t[1], t[2] / t[1]))
			end
		end
		table.insert(out, ("waited for customers %d s"):format(flip.time.wait and flip.time.wait[2] or 0))
		table.insert(out, ("dealers went down %d of %d times, %s saved"):format(flip.lower or 0, flip.bargains or 0, Logic.cash(flip.off or 0)))
		return speed() .. "; " .. table.concat(out, ", ") .. (flip.slow and ", parking slowly" or "")
	end)
	Ctx.row("Sell all", function()
		return flip.out and flip.outText() or flip.outSaid or "not used"
	end)
	Ctx.row("Flips", function()
		return ("%d houses found, %d bought, %d parked on the floor, %d sold, %s profit, asked for more %d times, %d said yes, last: %s"):format(flip.found or 0, flip.bought, flip.moved, flip.sold, Logic.cash(flip.earned), flip.asked, flip.raised, flip.last)
	end)
end
end)

-- ==================== 24_missions.luau ====================
Ctx.part("24_missions", function()
do
	-- daily missions, season prizes, daily login and playtime rewards: all of it free, all of it claimed the way the game's own buttons do
	local api = Ctx :: any
	local T = "Missions"
	local Settings = Ctx.Game.Settings
	local lang = Settings.MissionsL10n and Settings.MissionsL10n.en or {}
	local got: any = { claims = 0, asked = {} }
	local state: any, daily: any, play: any, playAt = nil, nil, nil, 0
	local function nameOf(key): string
		return (api.carName(key, Settings.Cars[key]))
	end
	local function list(): any
		return Logic.missionList(state, lang, nameOf)
	end
	local function took(t)
		state = t.Daily and t or type(t.state) == "table" and t.state or state
	end
	api.heard("Missions_Sync", function(t)
		if type(t) == "table" then
			took(t)
		end
	end)
	Ctx.option({ tab = "Farming", section = "Free rewards", kind = "toggle", key = "AutoMissions", default = true, title = "Claim missions", hint = "Also the bonus and the season prizes", order = 1 })
	Ctx.option({ tab = "Farming", section = "Free rewards", kind = "toggle", key = "AutoDaily", default = true, title = "Daily login", hint = "Claims the reward of the day", order = 2 })
	Ctx.option({ tab = "Farming", section = "Free rewards", kind = "toggle", key = "AutoPlaytime", default = true, title = "Playtime rewards", hint = "Claims each one when it is ready", order = 3 })
	local refresh = api.poll("missions", 90, "Missions.Get", took)
	api.missions = { list = list, known = function(): boolean
		return state ~= nil
	end, refresh = function(ask)
		local t = ask("Missions.Get")
		if type(t) == "table" then
			took(t)
		end
	end, types = function(): any -- index -> Type
		local out = {}
		for i, m in state and state.Daily and type(state.Daily.Missions) == "table" and state.Daily.Missions or {} do
			out[i] = m.Type
		end
		return out
	end }
	local function daySays(t)
		daily = type(t.state) == "table" and t.state or t
	end
	api.poll("daily login", 600, "Daily.State", daySays)
	local function playSays(t)
		play, playAt = type(t.state) == "table" and t.state or t, os.clock()
	end
	api.poll("playtime", 120, "Playtime.State", playSays)
	local function resting(key): boolean -- one try for each claim, the next one after two minutes
		local t = got.asked[key]
		if t and os.clock() - t < 120 then
			return true
		end
		got.asked[key] = os.clock()
		return false
	end
	Ctx.ticker("claim missions", 2, function()
		if state and api.may("AutoMissions") and api.can("Missions.Claim") then
			for _, c in Logic.missionClaims(state, lang, nameOf) do
				if not resting(table.concat({ c.action, tostring(c.index or c.set or ""), tostring(c.dailyId) }, "/")) then
					if Ctx.fire("Missions.Claim", c) then
						got.claims += 1
						Ctx.log("claimed: " .. (c.action == "ClaimDaily" and "a daily mission" or c.action == "ClaimMaster" and "the bonus of the day" or c.action == "ClaimPath" and "a step of the mission path" or "season prizes"))
					end
					return
				end
			end
		end
	end)
	Ctx.ticker("claim daily login", 5, function()
		if daily and daily.claimable == true and daily.claimedToday ~= true and api.may("AutoDaily") and api.can("Daily.Claim") and not resting("daily") then
			local t = Ctx.ask("Daily.Claim")
			if type(t) == "table" and t.ok ~= false then
				daySays(t)
				daily.claimedToday = true
				got.claims += 1
				api.alert("Events", "Daily login claimed", "good")
			end
		end
	end)
	local slots: any = Ctx.Game.Playtime and Ctx.Game.Playtime.Slots or {}
	Ctx.ticker("claim playtime", 5, function()
		if play and api.may("AutoPlaytime") and api.can("Playtime.Claim") then
			for _, i in Logic.playtimeReady(slots, play, os.clock() - playAt) do
				if not resting("play " .. i) then
					local t = Ctx.ask("Playtime.Claim", i)
					if type(t) == "table" and t.ok ~= false then
						playSays(t)
						got.claims += 1
						Ctx.log("claimed: playtime reward " .. tostring(slots[i].Label and slots[i].Label[1] or i))
					end
					return
				end
			end
		end
	end)

	local S = "Today"
	Ctx.option({ tab = T, section = S, kind = "info", title = "Season level", order = 1, fn = function()
		return state and ("%s of %s"):format(tostring(state.Level or 0), tostring(state.MaxLevel or "?")) or "press START"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Stars", order = 2, fn = function()
		return state and ("%s of %s"):format(tostring(state.Stars or 0), tostring(state.StarsPerLevel or "?")) or "-"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Season ends", order = 3, fn = function()
		local s = Settings.Season
		local ends = s and tonumber(s.SeasonStartUnix) and s.SeasonStartUnix + (tonumber(s.SeasonDurationSeconds) or 0)
		local left = ends and ends - Ctx.srvNow()
		return left and (left <= 0 and "over" or left > 86400 and "in " .. math.floor(left / 86400) .. " days" or "in " .. Logic.clock(left)) or "-"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Daily login", order = 4, fn = function()
		return daily and (daily.claimedToday and "claimed" or daily.claimable and "ready" or "waiting") .. (daily.streak and ", day " .. tostring(daily.streak) or "") or "-"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Next playtime", order = 5, fn = function()
		if not play then
			return "-"
		end
		local ready, nextAt = Logic.playtimeReady(slots, play, os.clock() - playAt)
		return #ready > 0 and "ready" or nextAt and "in " .. Logic.clock(nextAt) or "all claimed"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Claimed", order = 6, fn = function()
		return tostring(got.claims)
	end })
	Ctx.option({ tab = T, section = S, kind = "button", title = "Look again", verb = "Refresh", order = 7, fn = refresh })
	api.page(T, function(p)
		return { api.table(p, { title = "Daily missions", bars = true, max = 12, buttons = { { "Find" } }, empty = function()
			return state and "No missions right now." or "Press START or Refresh to see your missions."
		end, note = function()
			local reset = state and state.Daily and tonumber(state.Daily.ResetTime)
			local left = reset and reset - Ctx.srvNow()
			return left and left > 0 and left < 90000 and "New ones in " .. Logic.clock(left) or ""
		end, rows = function()
			local out = {}
			for _, m in list() do
				local pay = {}
				if m.cash > 0 then
					table.insert(pay, Logic.cash(m.cash))
				end
				if m.xp > 0 then
					table.insert(pay, m.xp .. " XP")
				end
				if m.stars > 0 then
					table.insert(pay, m.stars .. " stars")
				end
				local sale = nil -- the wanted car stands on the market right now?
				for _, r in m.car and api.market.list or {} do
					if r.key == m.car and (not sale or r.price < sale.price) then
						sale = r
					end
				end
				table.insert(out, { title = m.text, sub = table.concat(pay, ", ") .. (sale and ", for sale at " .. Logic.cash(sale.price) or ""), value = m.claimed and "Claimed" or m.ready and "Ready" or ("%s / %s"):format(Logic.commas(m.have), Logic.commas(m.need)),
					share = m.claimed and 1 or m.have / math.max(1, m.need), tone = m.claimed and "good" or m.ready and "accent" or "faint", act = { sale and function()
						return api.goSlot(sale)
					end or nil } })
			end
			return out
		end }) }
	end)
	api.addGoals(function()
		local out = {}
		for _, m in list() do
			if not m.claimed then
				table.insert(out, { name = (string.gsub(m.text, "^Find & buy", "Buy")), what = "Mission", have = m.have, need = m.need, group = "Daily missions" })
			end
		end
		if state and tonumber(state.Level) and tonumber(state.MaxLevel) and state.Level < state.MaxLevel then
			table.insert(out, { name = "Season level " .. state.MaxLevel, what = "Level", have = state.Level, need = state.MaxLevel, group = "Season" })
		end
		return out
	end)
	Ctx.row("Free rewards", function()
		return got.claims .. " claimed"
	end)
end
end)

-- ==================== 25_mystery.luau ====================
Ctx.part("25_mystery", function()
do
	-- the Mystery Lot: parts, time left, covered cars. Buying is a gamble and has its own switch, off by default
	local api = Ctx :: any
	local cfg = Ctx.Game.Buggy
	if not cfg then -- the event left the game: no page, no switch
		return
	end
	local T = "Mystery"
	local state: any, my: any = nil, { bought = 0, spent = 0, rest = {}, last = "nothing yet" }
	local function took(t)
		if t.Sales ~= nil or t.Ready ~= nil or t.Live ~= nil then
			state = t
		end
	end
	api.heard("BuggyEventEventV1", function(kind, t)
		if kind == "state" and type(t) == "table" then
			took(t)
		elseif kind == "part" and CFG.MysteryAlert then
			api.alert("Events", "New buggy part unlocked")
		end
	end)
	local refresh = api.poll("mystery lot", 60, "Mystery.State", took)
	local function left(): number
		return (tonumber(state and state.EndUnix) or tonumber(cfg.EndUnix) or 0) - Ctx.srvNow()
	end
	local tiers: any = {}
	for name, t in cfg.Tiers do
		table.insert(tiers, { name = name, t = t })
	end
	table.sort(tiers, function(a, b)
		return a.t.Order < b.t.Order
	end)
	local names, unwanted = {}, {}
	for _, t in tiers do
		table.insert(names, t.name)
		unwanted[t.name] = t.t.Order > 1 or nil -- by itself only the cheapest one
	end
	Ctx.option({ tab = T, section = "By itself", kind = "toggle", key = "AutoBuild", default = true, title = "Build the buggy", hint = "As soon as all parts are there", order = 1 })
	Ctx.option({ tab = T, section = "By itself", kind = "toggle", key = "AutoMystery", default = false, title = "Buy covered cars", style = "big", hint = "A gamble with your cash", order = 2 })
	Ctx.option({ tab = T, section = "By itself", kind = "multi", key = "MysteryTiers", default = unwanted, title = "Which ones", values = names, needs = "AutoMystery", order = 3 })
	Ctx.option({ tab = T, section = "By itself", kind = "slider", key = "MysteryMost", default = 3, min = 1, max = 50, step = 1, title = "At most", hint = "Cars in one session", needs = "AutoMystery", order = 4 })
	Ctx.option({ tab = T, section = "By itself", kind = "toggle", key = "MysteryAlert", default = true, title = "Tell me about parts", tells = true, order = 5 })

	local function bays(): any -- the prompts at the covered cars, by bay
		local out = {}
		for _, d in Workspace:GetDescendants() do
			if d:IsA("ProximityPrompt") and d:GetAttribute("BuggyBay") ~= nil and d:GetAttribute("Tier") ~= nil and d.Enabled ~= false then
				table.insert(out, { bay = d:GetAttribute("BuggyBay"), tier = d:GetAttribute("Tier"), part = d.Parent })
			end
		end
		return out
	end
	local lookAt = -math.huge
	Ctx.job("mystery lot", 500, function()
		if not api.may() or not state or left() <= 0 then
			return false
		end
		if CFG.AutoBuild and state.Ready == true and api.can("Mystery.Build") and #api.cars() < Ctx.num({ "land", "max" }) and os.clock() > (my.rest.build or 0) then
			my.rest.build = os.clock() + 300
			Farm.phase = "building the buggy"
			local t = Ctx.ask("Mystery.Build")
			if type(t) == "table" and t.ok then
				api.alert("Events", "The " .. cfg.CarEn .. " is built and yours")
			else
				Ctx.log("the buggy was not built: " .. (type(t) == "table" and (Logic.BUGGY_CODES[t.code] or tostring(t.code)) or "no answer"))
			end
			return true
		end
		if not CFG.AutoMystery or not api.can("Mystery.Buy") or my.bought >= CFG.MysteryMost or #api.cars() >= Ctx.num({ "land", "max" }) or os.clock() < lookAt then
			return false
		end
		local tier, price = Logic.buggyTier(cfg, function(name)
			return Ctx.allowed("MysteryTiers", name)
		end, function(cost)
			return (api.maySpend(cost))
		end)
		local mark = api.markPos("BuggyEvent")
		if not tier or not mark then
			return false
		end
		Farm.phase = "going to the Mystery Lot"
		api.getUp()
		if not Ctx.travel(Ctx.ground(mark)) then
			lookAt = os.clock() + 120
			return true
		end
		task.wait(2)
		for _, b in Farm.running and bays() or {} do
			local pos = b.tier == tier and b.part and (b.part:IsA("Attachment") and b.part.WorldPosition or b.part:IsA("BasePart") and b.part.Position)
			if pos and os.clock() > (my.rest[b.bay] or 0) and api.may("AutoMystery") and Ctx.travel(pos + Vector3.new(4, 0, 0)) and (api.maySpend(price)) then
				task.wait(0.4)
				Farm.phase = "buying a covered car"
				local cash = Ctx.num(Ctx.MONEY.path)
				local t, why = Ctx.ask("Mystery.Buy", b.bay)
				if type(t) == "table" and t.ok then
					my.bought += 1
					api.spent(price)
					my.spent += price
					local car = Ctx.Game.Settings.Cars[t.car]
					my.last = ("%s for %s"):format(api.carName(t.car, car), Logic.cash(price)) .. (car and ", worth " .. Logic.cash(car.MaxPrice) or "")
					api.alert("Events", "Covered car: " .. my.last)
				elseif t == nil and why ~= "timeout" and why ~= "error" then -- not sent at all
					task.wait(1)
				elseif t == nil then -- no answer: the money tells whether it went through, and it must not be sent again blindly
					task.wait(2)
					if Ctx.num(Ctx.MONEY.path) <= cash - price then
						my.bought += 1
						api.spent(price)
					end
					my.rest[b.bay] = os.clock() + 600
				else
					my.last = Logic.BUGGY_CODES[t.code] or tostring(t.code)
					my.rest[b.bay] = os.clock() + (t.code == "empty" and cfg.RestockSeconds or 120)
				end
				return true
			end
		end
		lookAt = os.clock() + 180 -- nothing there that fits: the lot fills up every ten minutes
		return true
	end)

	local S = "The event"
	Ctx.option({ tab = T, section = S, kind = "info", title = "Ends", order = 1, fn = function()
		local s = left()
		return s <= 0 and "it is over" or s > 86400 and ("in %d days"):format(s // 86400) or "in " .. Logic.clock(s)
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Cars sold", order = 2, fn = function()
		return state and Logic.commas(state.Sales) or "press START"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Buggies built", order = 3, fn = function()
		return state and tostring(state.Builds or 0) or "-"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Bought here", order = 4, fn = function()
		return my.bought .. (my.spent > 0 and ", " .. Logic.cash(my.spent) or "")
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Last", order = 5, fn = function()
		return my.last
	end })
	Ctx.option({ tab = T, section = "Ways", kind = "button", title = "To the Mystery Lot", verb = "Go", order = 1, fn = function()
		local mark = api.markPos("BuggyEvent")
		local ok, text = api.quietTrip("the Mystery Lot", mark and Ctx.ground(mark))
		return text, ok and "good" or "warn"
	end })
	Ctx.option({ tab = T, section = "Ways", kind = "button", title = "Look again", verb = "Refresh", order = 2, fn = refresh })
	api.page(T, function(p)
		return { api.table(p, { title = "Parts of the " .. cfg.CarEn, order = 1, bars = true, max = 10, empty = "Press START or Refresh to see your parts.", note = function()
			return state and state.Ready and "Ready to build" or "From sold cars"
		end, rows = function()
			local out = {}
			for _, x in state and Logic.buggyParts(cfg, state) or {} do
				table.insert(out, { title = x.name, sub = ("Sell %s cars"):format(Logic.commas(x.need)), value = x.done and "Unlocked" or ("%s / %s"):format(Logic.commas(x.have), Logic.commas(x.need)), share = x.have / math.max(1, x.need), tone = x.done and "good" or "faint" })
			end
			return out
		end }), api.table(p, { title = "Covered cars", order = 2, max = 6, rows = function()
			local out = {}
			for _, x in tiers do
				local t = x.t
				table.insert(out, { title = t.En, sub = ("Car worth %s to %s, wrap %s%%"):format(Logic.cash(t.Min), Logic.cash(t.Max), tostring(t.WrapOdds)), value = Logic.cash(t.Price),
					under = "fair " .. Logic.cash((t.Min + t.Max) / 2), color = t.Color })
			end
			return out
		end }) }
	end)
	api.addGoals(function()
		for _, x in state and left() > 0 and Logic.buggyParts(cfg, state) or {} do
			if not x.done then
				return { { name = "Buggy: " .. x.name, what = "Cars sold", have = x.have, need = x.need, group = "Mystery Lot" } }
			end
		end
		return {}
	end)
end
end)

-- ==================== 26_auctions.luau ====================
Ctx.part("26_auctions", function()
do
	-- the live auction and the seized cars: both are watched, bids go out only with the switch on and never above the player's own limit
	local api = Ctx :: any
	local T = "Auctions"
	local Cars = Ctx.Game.Settings.Cars
	local live: any, seized: any, told, my = nil, {}, {} :: any, { bids = 0, last = "nothing yet", paid = {} } :: any
	Ctx.option({ tab = T, section = "Alerts", kind = "toggle", key = "AuctionAlert", default = true, title = "New auctions", tells = true, order = 1 })
	Ctx.option({ tab = T, section = "Alerts", kind = "toggle", key = "SeizedAlert", default = true, title = "New seized cars", tells = true, order = 2 })
	Ctx.option({ tab = T, section = "Alerts", kind = "text", key = "AuctionWords", default = "", title = "Only these cars", placeholder = "Empty = every car", hint = "For alerts and bids", order = 3 })
	Ctx.option({ tab = T, section = "Alerts", kind = "slider", key = "AuctionSoon", default = 30, min = 0, max = 110, step = 5, unit = "s", title = "Remind me before the end", hint = "0 = no reminder", order = 4 })
	Ctx.option({ tab = T, section = "Bidding", kind = "toggle", key = "AutoBid", default = false, title = "Bid by itself", style = "big", hint = "Live auction only", order = 1 })
	Ctx.option({ tab = T, section = "Bidding", kind = "choice", key = "BidMax", default = 1000000, title = "Highest bid", values = (function()
		local v = Logic.cashSteps("No bids", 1e6)
		return v
	end)(), order = 2 })
	Ctx.option({ tab = T, section = "Bidding", kind = "slider", key = "BidShare", default = 85, min = 30, max = 100, step = 1, unit = "%", title = "Of its value at most", hint = "Value = the game's highest price", order = 3 })

	local function carOf(a): (string, string)
		local c = type(a.car) == "table" and a.car or {}
		local key = tostring(c.carName or "")
		local title, real = api.carName(key, Cars[key] or { engName = c.displayName or key })
		return title, table.concat({ title, key, tostring(c.displayName or ""), real or "" }, " ")
	end
	local function took(t)
		if type(t.state) == "table" then
			t = t.state
		end
		if t.status == nil then
			return
		end
		live = t
		local title, words = carOf(t)
		if t.status == "Active" and t.id ~= nil and not told[t.id] then
			told[t.id] = true
			if CFG.AuctionAlert and Logic.wanted(words, CFG.AuctionWords, true) then
				api.alert("Auctions", ("Auction: %s, starts at %s"):format(title, Logic.cash(t.startingPrice)))
			end
		elseif t.status == "Sold" and t.highestBidderUserId == LocalPlayer.UserId and my.paid[t.id] then
			my.paid[t.id] = nil
			api.spent(tonumber(t.currentBid) or 0)
			api.alert("Auctions", ("You won %s for %s"):format(title, Logic.cash(t.currentBid)))
		end
	end
	api.heard("AuctionState", function(t)
		if type(t) == "table" then
			took(t)
		end
	end)
	local refreshLive = api.poll("auction", 20, "Auction.State", took)
	local first = true
	local function shop(t)
		if type(t.list) ~= "table" then
			return
		end
		seized = t.list
		for _, v in Logic.seizedList(seized, Ctx.srvNow()) do
			if not told[v.id] then
				told[v.id] = true
				if not first and CFG.SeizedAlert and v.auction and not v.over and Logic.wanted(v.name .. " " .. tostring(v.key), CFG.AuctionWords, true) then
					api.alert("Auctions", "Seized car up for auction: " .. v.name)
				end
			end
		end
		first = false
	end
	local refreshShop = api.poll("seized cars", 60, "Seized.List", shop)
	api.always("auction reminder", 1, function()
		local a = live
		if a and a.status == "Active" and CFG.AuctionSoon > 0 and a.id ~= nil and not told["soon " .. tostring(a.id)] then
			local left = (tonumber(a.endsAt) or 0) - Ctx.srvNow()
			if left > 0 and left <= CFG.AuctionSoon then
				told["soon " .. tostring(a.id)] = true
				local title, words = carOf(a)
				if CFG.AuctionAlert and Logic.wanted(words, CFG.AuctionWords, true) then
					api.alert("Auctions", ("%s ends in %s, now at %s"):format(title, Logic.clock(left), Logic.cash(a.currentBid)), "info")
				end
			end
		end
	end)
	local restAt = 0
	local function offer(): (number?, string?)
		local _, words = carOf(live or {})
		return Logic.auctionBid(live, LocalPlayer.UserId, Ctx.srvNow(), { max = CFG.BidMax, share = CFG.BidShare, words = CFG.AuctionWords, name = words })
	end
	Ctx.ticker("bid", 1, function()
		if not api.may("AutoBid") or not api.can("Auction.Bid") or os.clock() < restAt then
			return
		end
		local amount = offer()
		if not amount or not api.maySpend(amount) or #api.cars() >= Ctx.num({ "land", "max" }) then
			return
		end
		restAt = os.clock() + 4
		local a = live
		-- the game lets a player set a limit of their own; it is left in force: not acknowledged means the server refuses above it
		local t = Ctx.ask("Auction.Bid", { auctionId = a.id, amount = amount, expectedBidCount = tonumber(a.bidCount) or 0, expectedCurrentBid = tonumber(a.currentBid) or 0, expectedMinNextBid = a.minNextBid, bidLimitAcknowledged = false })
		if type(t) == "table" then
			if t.ok then
				my.bids += 1
				my.paid[a.id] = true
				my.last = "bid " .. Logic.cash(amount)
				Ctx.log(("bid %s for %s"):format(Logic.cash(amount), (carOf(a))))
			else
				my.last = tostring(t.message or "refused")
				restAt = os.clock() + 15
			end
			took(t)
		end
	end)

	local S = "Live auction"
	Ctx.option({ tab = T, section = S, kind = "info", title = "Car", order = 1, fn = function()
		return live and live.status == "Active" and (carOf(live)) or live and "none right now" or "press START"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Highest bid", order = 2, fn = function()
		if not live or live.status ~= "Active" then
			return "-"
		end
		return (tonumber(live.currentBid) or 0) > 0 and Logic.cash(live.currentBid) .. (live.highestBidderUserId == LocalPlayer.UserId and ", yours" or "") or "no bid yet"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Next bid", order = 3, fn = function()
		return live and live.status == "Active" and live.minNextBid and Logic.cash(live.minNextBid) or "-"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Worth", order = 4, fn = function()
		return live and live.status == "Active" and live.maxPrice and Logic.cash(live.maxPrice) or "-"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Ends", order = 5, fn = function()
		local left = live and live.status == "Active" and (tonumber(live.endsAt) or 0) - Ctx.srvNow()
		return left and left > 0 and "in " .. Logic.clock(left) or "-"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "My bids", order = 6, fn = function()
		return my.bids .. ", " .. my.last
	end })
	Ctx.option({ tab = T, section = "Ways", kind = "button", title = "To the seized cars", verb = "Go", order = 1, fn = function()
		local mark = api.markPos("SeizedVehicles")
		local ok, text = api.quietTrip("the seized cars", mark and Ctx.ground(mark))
		return text, ok and "good" or "warn"
	end })
	Ctx.option({ tab = T, section = "Ways", kind = "button", title = "Look again", verb = "Refresh", order = 2, fn = function()
		local text, tone = refreshLive()
		local text2, tone2 = refreshShop()
		if tone == "good" then
			return text2, tone2
		end
		return text, tone
	end })
	api.page(T, function(p)
		return { api.table(p, { title = "Seized cars", max = 25, empty = function()
			return first and "Press START or Refresh to see them." or "No seized cars right now."
		end, note = function()
			return "Watching only"
		end, rows = function()
			local out, now = {}, Ctx.srvNow()
			for _, v in Logic.seizedList(seized, now) do
				local bits = { v.auction and (v.over and "auction over" or v.ends > 0 and "ends in " .. Logic.clock(v.ends - now) or "auction") or "for sale in the game's shop" }
				if v.km then
					table.insert(bits, Logic.commas(v.km) .. " km")
				end
				if v.auction then
					table.insert(bits, v.bids .. (v.bids == 1 and " bid" or " bids"))
				end
				table.insert(out, { title = Logic.withYear(v.name, v.year), sub = table.concat(bits, ", "), value = v.auction and (v.top or v.start) and Logic.cash(v.top or v.start) or nil,
					under = v.mine and "you lead" or v.auction and (v.top and "highest bid" or "start") or nil, valueTone = v.mine and "good" or "soft", tone = v.over and "faint" or v.auction and "accent" or "soft" })
			end
			return out
		end }) }
	end)
end
end)

-- ==================== 27_tow.luau ====================
Ctx.part("27_tow", function()
do
	-- tow jobs: what is offered, what is running, and the way to the truck, the pickup and the drop-off. Jobs are taken by a click only
	local api = Ctx :: any
	local T = "Tow"
	local Tow = Ctx.Game.Tow or {}
	local state: any, changedAt, stage, seenJobs = nil, os.clock(), nil :: any, {} :: any
	Ctx.option({ tab = T, section = "Settings", kind = "toggle", key = "TowWatch", default = true, title = "Keep the list fresh", hint = "Asks every 30 seconds while START is on", order = 1 })
	Ctx.option({ tab = T, section = "Settings", kind = "toggle", key = "TowAlert", default = false, title = "Tell me about jobs", tells = true, order = 2 })
	Ctx.option({ tab = T, section = "Settings", kind = "choice", key = "TowPay", default = 10000, title = "That pay from", values = Logic.cashSteps("Any pay", 1e3), needs = "TowAlert", order = 3 })
	local function took(t)
		if type(t.state) == "table" then
			t = t.state
		end
		if t.Offers == nil and t.Active == nil and t.Level == nil then
			return
		end
		state = t
		local a = type(t.Active) == "table" and t.Active or nil
		local now = a and tostring(a.Id) .. tostring(a.Stage) or nil
		if now ~= stage then
			stage, changedAt = now, os.clock()
		end
		for _, o in Logic.towOffers(t, Tow.Kinds or {}) do
			if not seenJobs[o.id] then
				seenJobs[o.id] = true
				if CFG.TowAlert and o.pay >= CFG.TowPay then
					api.alert("Events", ("Tow job for %s: %s"):format(Logic.cash(o.pay), o.kind))
				end
			end
		end
	end
	api.heard("TowJobs_SyncV40", function(t)
		if type(t) == "table" then
			took(t)
		end
	end)
	local at = -math.huge
	Ctx.ticker("tow jobs", 1, function()
		if CFG.TowWatch and api.may() and api.can("Tow.State") and os.clock() - at >= 30 then
			at = os.clock()
			local t = Ctx.ask("Tow.State")
			if type(t) == "table" then
				took(t)
			end
		end
	end)
	local function active(): any
		return state and type(state.Active) == "table" and state.Active or nil
	end
	api.tow = { took = took, active = active, state = function(): any
		return state
	end }
	local function go(title, field, other)
		return function()
			local a = active()
			local pos = a and (a[field] or other and a[other])
			if typeof(pos) == "CFrame" then
				pos = pos.Position
			end
			if typeof(pos) ~= "Vector3" then
				return a and "The game has not told that place yet" or "You have no tow job", "warn"
			end
			local ok, text = api.quietTrip(title, Ctx.ground(pos + Vector3.new(6, 0, 6)))
			return text, ok and "good" or "warn"
		end
	end
	local J = "Your job"
	Ctx.option({ tab = T, section = J, kind = "info", title = "Now", order = 1, fn = function()
		local a = active()
		return a and (Logic.TOW_STEPS[a.Stage] or tostring(a.Stage)) or state and "no job" or "press START"
	end })
	Ctx.option({ tab = T, section = J, kind = "info", title = "Pay", order = 2, fn = function()
		local a = active()
		return a and Logic.cash(a.Reward) or "-"
	end })
	Ctx.option({ tab = T, section = J, kind = "info", title = "This step since", order = 3, fn = function() -- the game shows no deadline
		return active() and Logic.clock(os.clock() - changedAt) or "-"
	end })
	Ctx.option({ tab = T, section = J, kind = "info", title = "Level", order = 4, fn = function()
		return state and state.Level and tostring(state.Level) .. (state.NextLevelAt and (", %s of %s jobs"):format(tostring(state.Completed or 0), tostring(state.NextLevelAt)) or "") or "-"
	end })
	local W = "Ways"
	Ctx.option({ tab = T, section = W, kind = "button", title = "To the truck", verb = "Go", order = 1, fn = go("the truck", "TruckPos") })
	Ctx.option({ tab = T, section = W, kind = "button", title = "To the pickup", verb = "Go", order = 2, fn = go("the pickup", "CargoPos", "Pickup") })
	Ctx.option({ tab = T, section = W, kind = "button", title = "To the drop-off", verb = "Go", order = 3, fn = go("the drop-off", "Drop") })
	Ctx.option({ tab = T, section = W, kind = "button", title = "Look again", verb = "Refresh", order = 4, fn = function()
		local t, why = api.askNow("Tow.State")
		if type(t) == "table" then
			took(t)
			return "Up to date", "good"
		end
		return why == "early" and "One moment, that was just asked" or "The server did not answer", "warn"
	end })
	api.page(T, function(p)
		return { api.table(p, { title = "Open jobs", max = 12, buttons = { { "Take", confirm = true, style = "accent" } }, empty = function()
			return not state and "Press START or Refresh to see the jobs." or state.DayFull and "You did all jobs of today." or "No open jobs right now."
		end, note = function(all)
			return all > 0 and all .. " jobs" or ""
		end, rows = function()
			local out = {}
			for _, o in Logic.towOffers(state, Tow.Kinds or {}) do
				table.insert(out, { title = o.kind, sub = o.from .. " to " .. o.to .. (o.car and ", " .. api.carName(o.car, Ctx.Game.Settings.Cars[o.car]) or ""), value = Logic.cash(o.pay), under = ("%.1f km"):format(o.km), tone = "accent",
					act = { not active() and api.can("Tow.Accept") and function()
						local t, why = api.askNow("Tow.Accept", o.id)
						if type(t) == "table" then
							took(t)
						end
						local ok = t == true or type(t) == "table" and t.ok ~= false
						return ok and "Job taken" or "The game did not give you the job" .. (type(why) == "string" and ": " .. why or ""), ok and "good" or "warn"
					end or nil } })
			end
			return out
		end }) }
	end)
end
end)

-- ==================== 28_world.luau ====================
Ctx.part("28_world", function()
do
	-- small tools around the map: own places, travelling with the car, the distance counter, the credits
	local api = Ctx :: any

	-- own places: a name and "x y z" for each. The panel's text field is the name
	local P = "Teleports"
	local MOST = 5
	for i = 1, MOST do
		Ctx.setting("Spot" .. i, "")
	end
	local target = 1
	Ctx.option({ tab = P, section = "My places", kind = "choice", key = "SpotPick", default = 1, title = "Place", order = 1, values = { 1, 2, 3, 4, 5 }, changed = function()
		target = CFG.SpotPick
	end })
	target = CFG.SpotPick
	Ctx.option({ tab = P, section = "My places", kind = "button", title = "Save here", verb = "Save", hint = "Writes where you stand into this place", order = 2, fn = function()
		local c, root, hum = Ctx.character()
		if not c then
			return "Wait until your character is back", "warn"
		end
		local low = hum.RigType == Enum.HumanoidRigType.R15 and hum.HipHeight + root.Size.Y / 2 or 3
		Ctx.set("Spot" .. target, Logic.spotText(root.Position.X, root.Position.Y - low, root.Position.Z))
		return ("Place %d saved"):format(target), "good"
	end })
	for i = 1, MOST do
		Ctx.option({ tab = P, section = "My places", kind = "text", key = "SpotName" .. i, default = "Place " .. i, title = "Name of place " .. i, order = 10 + i * 2 })
		Ctx.option({ tab = P, section = "My places", kind = "button", title = "Go to place " .. i, verb = "Go", order = 11 + i * 2, fn = function()
			local x, y, z = Logic.spotRead(CFG["Spot" .. i])
			if not x then
				return "Nothing is saved there yet", "warn"
			end
			local ok, text = api.quietTrip(CFG["SpotName" .. i], Vector3.new(x, y, z))
			return text, ok and "good" or "warn"
		end })
	end
	local OLD = "LSX_CS2_Config.json" -- the file of the script this one replaces; it is only read
	local function old(): any
		local ok, t = pcall(function()
			return isfile(OLD) and HttpService:JSONDecode(readfile(OLD)) or nil
		end)
		return ok and type(t) == "table" and t or nil
	end
	if old() then
		Ctx.option({ tab = P, section = "My places", kind = "button", title = "Take over old places", verb = "Import", hint = "From the script you used before", confirm = true, order = 3, fn = function()
			local list = Logic.oldPlaces(old(), MOST)
			for i, p in list do
				Ctx.set("SpotName" .. i, p[1])
				Ctx.set("Spot" .. i, Logic.spotText(p[2], p[3], p[4]))
			end
			return #list .. " places taken over", #list > 0 and "good" or "warn"
		end })
	end

	-- the car comes along: 91_player asks for it before a trip
	Ctx.option({ tab = P, section = "Right now", kind = "toggle", key = "TpCar", default = true, title = "Take my car along", hint = "When you sit at the wheel", order = 6 })
	function api.rideOf(hum): any
		local seat = CFG.TpCar and hum.SeatPart
		local cars = Workspace:FindFirstChild("PlayersCars")
		if not seat or not cars or not seat:IsA("VehicleSeat") then
			return nil
		end
		local m: any = seat
		while m and m.Parent ~= cars do
			m = m.Parent
		end
		return m and m:IsA("Model") and m or nil
	end

	-- distance: steps of a teleport are left out
	local D = "Distance"
	local unit = "km"
	Ctx.option({ tab = "Player", section = D, kind = "choice", key = "DistanceUnit", default = "km", title = "Unit", values = { { "km", "Kilometres" }, { "mi", "Miles" } }, order = 1, changed = function()
		unit = CFG.DistanceUnit
	end })
	unit = CFG.DistanceUnit
	Ctx.setting("DistanceAll", 0)
	local here, driven, walked, savedAt = nil :: any, 0, 0, os.clock()
	api.always("distance", 0.25, function()
		local c, root, hum = Ctx.character()
		if not c then
			here = nil
			return
		end
		local pos = root.Position
		if here then
			local d = Vector3.new(pos.X - here.X, 0, pos.Z - here.Z).Magnitude
			if d < 150 then -- 600 studs a second: no car is that fast
				if hum.SeatPart then
					driven += d
				else
					walked += d
				end
				CFG.DistanceAll += d
			end
		end
		here = pos
		if os.clock() - savedAt > 120 then
			savedAt = os.clock()
			Ctx.saveSettings()
		end
	end)
	Ctx.option({ tab = "Player", section = D, kind = "info", title = "Driven", order = 2, fn = function()
		return Logic.distance(driven, unit)
	end })
	Ctx.option({ tab = "Player", section = D, kind = "info", title = "On foot", order = 3, fn = function()
		return Logic.distance(walked, unit)
	end })
	Ctx.option({ tab = "Player", section = D, kind = "info", title = "All sessions", order = 4, fn = function()
		return Logic.distance(CFG.DistanceAll, unit)
	end })
	Ctx.option({ tab = "Player", section = D, kind = "button", title = "Count from zero", verb = "Reset", order = 5, fn = function()
		driven, walked, CFG.DistanceAll = 0, 0, 0
		Ctx.saveSettings()
		return "The counter starts again", "good"
	end })
	Ctx.option({ tab = "Server", section = "This server", kind = "button", title = "Leave the game", verb = "Leave", confirm = true, order = 90, fn = function()
		Ctx.saveSettings()
		game:Shutdown()
		return "Leaving"
	end })

	-- the loading screen of 04_intro
	local I, L = "Interface", "Loading screen"
	Ctx.option({ tab = I, section = L, kind = "toggle", key = "IntroOn", default = true, title = "Show it", hint = "When the script starts", order = 1 })
	Ctx.option({ tab = I, section = L, kind = "choice", key = "IntroSize", default = "Full", title = "Size", needs = "IntroOn", values = { { "Full", "Whole screen" }, { "Card", "Small card" } }, order = 2 })
	Ctx.option({ tab = I, section = L, kind = "slider", key = "IntroLong", default = 4, min = 1, max = 12, step = 1, unit = "s", title = "Length", needs = "IntroOn", order = 3 })
	Ctx.option({ tab = I, section = L, kind = "button", title = "Watch it now", verb = "Play", order = 4, fn = function()
		if not api.intro or not api.intro(true) then
			return "It is playing already", "info"
		end
		return nil
	end })

	-- credits: the word on a card of its own
	api.page("Credits", function(p)
		local H = api.Hub
		local card = H.new("Frame", { Name = "Word", LayoutOrder = 0, Size = UDim2.new(1, 0, 0, 170), BackgroundColor3 = "card", Parent = p.wide }, { H.corner(18), H.rim() })
		local high = 34
		if api.kyzenMark then
			local _, hold = api.kyzenMark(card, high)
			hold.Position = UDim2.new(0.5, 0, 0, 68)
		end
		H.text(card, "body", { Name = "Line", Text = "Scripts, tools and websites", TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, 112), Size = UDim2.new(1, 0, 0, 22) })
		return {}
	end)
	-- credits
	local SITE = "https://kyzen7.dev"
	local C = "Credits"
	Ctx.option({ tab = C, section = "Kyzen", kind = "info", title = "Made by", order = 1, fn = function()
		return "Kyzen"
	end })
	Ctx.option({ tab = C, section = "Kyzen", kind = "info", title = "Version", order = 3, fn = function()
		return Ctx.VERSION
	end })
	Ctx.option({ tab = C, section = "Kyzen", kind = "info", title = "Game build", order = 4, fn = function()
		return game.PlaceVersion == api.BUILD.placeVersion and "the measured one" or ("%s, measured on %d"):format(tostring(game.PlaceVersion), api.BUILD.placeVersion)
	end })
	Ctx.option({ tab = C, section = "Links", kind = "button", title = "kyzen7.dev", verb = "Copy", hint = "Puts the address into your clipboard", order = 1, fn = function()
		local ok = pcall(function()
			setclipboard(SITE)
		end)
		return ok and "Copied. Paste it into your browser" or SITE, ok and "good" or "info"
	end })
end
end)

-- ==================== 29_challenges.luau ====================
Ctx.part("29_challenges", function()
do
	-- the challenges: the Abu Dhari event (clues, people, price tags, haraj jobs, gatekeepers) and the daily missions that need driving, photos, a
	-- wash or tow jobs. By a button once, or by itself while START is on. Buying, selling, upgrading and repairing are the work of Auto play
	local api = Ctx :: any
	local flip = api.flip
	local T, S = "Farming", "Challenges"
	local Hunt = Ctx.Game.Hunt
	local Tow = Ctx.Game.Tow or {}
	local texts = Logic.huntTexts(Hunt)
	local ch: any = { rest = {}, why = {}, fails = {}, count = 0, now = "nothing yet", photoAt = {}, greeted = {}, noTags = 0 }
	api.challenges = ch
	Ctx.setting("TagSpots", {}) -- key of a price tag -> "x y z" where it stood

	-- the state of the event
	local state: any, stateAt = nil, -math.huge
	local function took(t)
		if type(t) == "table" and (t.Chapters ~= nil or t.Tasks ~= nil or t.Show ~= nil) then
			state, stateAt = t, os.clock()
		end
	end
	api.heard("AbuDhariEventV1", function(kind, data)
		if kind == "state" then
			took(data)
		end
	end)
	local function live(): boolean
		if not Hunt or not api.can("Hunt.State") then
			return false
		end
		local ok, on = pcall(function()
			return type(Hunt.Live) ~= "function" or Hunt.Live(math.floor(Ctx.srvNow()))
		end)
		return ok and on == true
	end
	local huntAt = -math.huge
	local function hunt(E, name, ...): any -- the server wants 0.6 s between two calls, whichever they are
		local a, b
		for _ = 1, 60 do
			Ctx.waitFor(function()
				return os.clock() - huntAt >= 0.75
			end, 2)
			a, b = E.ask(name, ...)
			huntAt = os.clock()
			if b ~= "early" then
				break
			end
		end
		return a
	end
	local function open(): any
		local types, list = {}, {}
		if api.missions then
			list = api.missions.list()
			for i, t in api.missions.types() do
				types[i] = t
			end
		end
		return Logic.challenges(live() and state or nil, texts, list, types)
	end
	local function refresh(E, now)
		if live() and (now or os.clock() - stateAt > 45) then
			took(hunt(E, "Hunt.State"))
		end
		if api.missions and (now or not api.missions.known()) then
			api.missions.refresh(E.ask)
		end
	end
	local function say(text)
		ch.now = text
		if Farm.running then
			Farm.phase = text
		end
	end
	local function flat(a, b): number
		return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
	end

	-- the things of the event in the map --------------------------------------------------------------------------------
	local function shownKeys(): any
		local out = {}
		for _, key in state and type(state.Show) == "table" and state.Show or {} do
			out[key] = true
		end
		return out
	end
	local function things(kinds): any -- { { key, prompt, pos, owner } } that are loaded and meant for this player
		local out, keys = {}, shownKeys()
		local folder = Workspace:FindFirstChild("AbuDhariEventV1")
		for _, m in folder and folder:GetChildren() or {} do
			local key = m:GetAttribute("AbuDhariKey")
			local p = key and m:FindFirstChild("AbuDhariPrompt", true)
			local kind = p and p:GetAttribute("AbuDhariKind")
			if p and kinds[kind] and (kind == "gate" or keys[key]) then
				local holder = p.Parent
				local pos = holder and (holder:IsA("Attachment") and holder.WorldPosition or holder:IsA("BasePart") and holder.Position)
				if pos then
					table.insert(out, { key = key, prompt = p, pos = pos, owner = m:GetAttribute("AbuDhariOwner") })
				end
			end
		end
		return out
	end
	local function nearest(list, pos, far): any
		local best = nil
		for _, t in list do
			local d = (t.pos - pos).Magnitude
			if d < far then
				best, far = t, d
			end
		end
		return best
	end
	local function use(E, t): boolean -- goes to a thing and holds its prompt
		local _, root = Ctx.character()
		if not root then
			return false
		end
		if (root.Position - t.pos).Magnitude > 8 then
			local from = Vector3.new(root.Position.X - t.pos.X, 0, root.Position.Z - t.pos.Z)
			local off = from.Magnitude > 1 and from.Unit * 3 or Vector3.new(3, 0, 0)
			if not E.move(Ctx.ground(t.pos + off)) then
				return false
			end
			task.wait(0.4)
		end
		if not E.going() or not t.prompt.Parent then
			return false
		end
		api.usePrompt(t.prompt)
		task.wait(0.8)
		if t.prompt.Parent and t.prompt.Enabled and shownKeys()[t.key] then
			api.usePrompt(t.prompt, true)
			task.wait(0.8)
		end
		return true
	end
	-- pos = where the game says it is; area = only roughly: then it looks around there
	local function find(E, pos, kinds, area): (boolean, string)
		api.getUp()
		local _, root = Ctx.character()
		if not root or (root.Position - pos).Magnitude > 60 and not E.move(Ctx.ground(pos)) then
			return false, "could not get there"
		end
		local reach = area and 400 or 80
		local function look(seconds): any
			local t = nil
			Ctx.waitFor(function()
				t = nearest(things(kinds), pos, reach)
				return t ~= nil or not E.going()
			end, seconds, 0.2)
			return t
		end
		local t = look(5)
		for i, s in area and not t and Logic.spiral(130, 9) or {} do
			if i > 1 and E.going() and E.move(Ctx.ground(pos + Vector3.new(s[1], 0, s[2]))) then
				t = look(1.2)
			end
			if t or not E.going() then
				break
			end
		end
		if not t then
			return false, "nothing to use there"
		end
		return use(E, t), "could not get to it"
	end
	local function hinted(E, t, kinds): (boolean, string, number?) -- t = the answer to hint, job or gate
		if type(t) ~= "table" then
			return false, "the server did not answer"
		end
		if t.ok and typeof(t.Pos) == "Vector3" then
			return find(E, t.Pos, kinds, t.Area == true)
		end
		local left = tonumber(t.Left or t.Wait)
		if left and left > 0 then
			return false, "the hint opens in " .. Logic.clock(left), left + 1
		end
		return false, "no hint: " .. (Logic.said(t) or "no reason given")
	end

	-- driving ------------------------------------------------------------------------------------------------------------
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local function floorAt(x, y, z, skip): any
		local ignore = { Workspace:FindFirstChild("PlayersCars"), Workspace:FindFirstChild("CustomerVehiclesV33"), Workspace:FindFirstChild("Characters") }
		for _, p in Players:GetPlayers() do
			if p.Character then
				table.insert(ignore, p.Character)
			end
		end
		table.insert(ignore, skip)
		params.FilterDescendantsInstances = ignore
		return Workspace:Raycast(Vector3.new(x, y + 6, z), Vector3.new(0, -60, 0), params)
	end
	local function still(m)
		for _, p in m:GetDescendants() do
			if p:IsA("BasePart") then
				p.AssemblyLinearVelocity, p.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
			end
		end
	end
	-- Drives the car the player sits in along the ground, at a speed a car can have: no jump, so nothing the server has to undo.
	-- goal(at) -> the next point (and true = no stop there) or nil = there. going() ends it early. -> true when it arrived, studs driven, why not
	local function drive(m, seat, goal, top, going): (boolean, number, string?)
		local _, _, hum = Ctx.character()
		local at = m:GetPivot()
		local floor = floorAt(at.X, at.Y, at.Z, m)
		local high = floor and math.clamp(at.Y - floor.Position.Y, 1, 7) or 3
		local solid = {}
		for _, p in m:GetDescendants() do
			if p:IsA("BasePart") and p.CanCollide then
				table.insert(solid, p)
				p.CanCollide = false
			end
		end
		local pos, look = at.Position, at.LookVector
		local speed, gone, lost, why, there = 0, 0, 0, nil :: string?, false
		local last = os.clock()
		while true do
			task.wait()
			local dt = math.clamp(os.clock() - last, 0, 0.1)
			last = os.clock()
			if not going() then
				why = "stopped"
				break
			elseif not hum or hum.SeatPart ~= seat or not m.Parent then
				why = "you left the car"
				break
			elseif (m:GetPivot().Position - pos).Magnitude > 60 then
				why = "the server put the car back"
				break
			end
			local to, on = goal(pos)
			if not to then
				there = true
				break
			end
			local way = Vector3.new(to.X - pos.X, 0, to.Z - pos.Z)
			local left = way.Magnitude
			speed = Logic.driveSpeed(speed, top, on and 1e4 or left, dt)
			local step = math.min(speed * dt, left)
			local nx = left > 0.01 and way.Unit or Vector3.new(look.X, 0, look.Z).Unit
			local aim = pos + nx * step
			local hit = LocalPlayer.GameplayPaused ~= true and floorAt(aim.X, pos.Y - high, aim.Z, m)
			if hit then
				lost = 0
				pos = Vector3.new(aim.X, hit.Position.Y + high, aim.Z)
				gone += step
				look = nx
			else -- the map there is not loaded yet
				lost += dt
				speed = 0
				if lost > 10 then
					why = "no road there"
					break
				end
			end
			m:PivotTo(CFrame.lookAt(pos, pos + look))
			local v = look * speed
			for _, p in solid do
				p.AssemblyLinearVelocity, p.AssemblyAngularVelocity = v, Vector3.zero
			end
		end
		still(m)
		for _, p in solid do
			if p.Parent then
				p.CanCollide = true
			end
		end
		if there then
			task.wait(0.4)
			if m.Parent and flat(m:GetPivot().Position, pos) > 20 then
				return false, gone, "the server put the car back"
			end
		end
		return there, gone, why
	end
	local function to(point, near): any -- a goal for drive()
		return function(at)
			return flat(at, point) > (near or 1) and point or nil
		end
	end
	local function round(at, look): any -- circles of 150 studs beside the way the car looks
		local side = Vector3.new(-look.Z, 0, look.X)
		side = side.Magnitude > 0.1 and side.Unit or Vector3.new(1, 0, 0)
		local mid = at + side * 150
		return function(pos)
			local out = Vector3.new(pos.X - mid.X, 0, pos.Z - mid.Z)
			local a = (out.Magnitude > 1 and math.atan2(out.Z, out.X) or 0) + 0.35
			return mid + Vector3.new(math.cos(a) * 150, 0, math.sin(a) * 150), true
		end
	end
	local used: any = nil -- the folder of the car that is taken for the challenges
	function ch.holds(folder): boolean -- Auto play does not sell it meanwhile
		return used ~= nil and used == folder
	end
	local function dust(folder): number
		local m = flip.model(folder)
		return m and tonumber(m:GetAttribute("DLDustLevel")) or 0
	end
	local function pick(dirty): any
		if used and used.Parent and flip.model(used) and used:GetAttribute("Listed") ~= true then
			return used
		end
		local best, points = nil, -math.huge
		for _, c in api.cars() do
			if flip.model(c) and c:GetAttribute("Listed") ~= true then
				local p = (CFG.BoughtSerials[c.Name] and 0 or 10) + (c:GetAttribute("IsBroken") == true and 0 or 5) + (dirty and dust(c) * 4 or 0)
				if p > points then
					best, points = c, p
				end
			end
		end
		return best
	end
	local function home(E) -- the car that was used goes back to the dealership
		if not used then
			return
		end
		local c = used
		used = nil
		api.getUp()
		local m, own = flip.model(c), api.plotPos()
		if m and own and flat(m:GetPivot().Position, own) > 200 then
			for _ = 1, 30 do
				local _, why = E.fire("Car.Return", c.Name)
				if why ~= "early" then
					break
				end
				task.wait(0.1)
			end
		end
	end
	ch.home = home
	local function board(E, dirty): (any, any, string) -- sits in an own car. -> its model, its seat, why not
		local c = pick(dirty)
		if not c then
			return nil, nil, "needs one of your cars that is not on sale"
		end
		used = c
		local m = flip.model(c)
		local _, _, hum = Ctx.character()
		local seat = m:FindFirstChild("DriverSeat", true)
		if hum and seat and hum.SeatPart == seat then
			return m, seat, ""
		end
		say("getting into your car")
		local spot = m:GetPivot().Position
		if (Ctx.character() and select(2, Ctx.character()).Position - spot).Magnitude > 200 then -- it loads only near the player
			api.getUp()
			if not E.move(Ctx.ground(spot + Vector3.new(12, 0, 0))) then
				return nil, nil, "could not get to your car"
			end
			Ctx.waitFor(function()
				return m:FindFirstChild("DriverSeat", true) ~= nil or not E.going()
			end, 5)
		end
		local floor = floorAt(spot.X, spot.Y, spot.Z, m)
		local s, why = flip.sitDown(m, floor and floor.Position.Y or spot.Y - 3, E.move, E.going)
		return s and m or nil, s, why
	end
	local function speed(): number
		return math.clamp(CFG.ChSpeed, 60, 250)
	end

	-- the work: fn(E, list) -> did it work, why not, seconds until the next try (nil = longer after every miss) ----------
	local DO: any = {}
	local THING = { clue = true, npc = true, load = true, drop = true }
	function DO.Gate(E)
		say("going to your gatekeeper")
		local t = hunt(E, "Hunt.Gate")
		for _, g in things({ gate = true }) do
			if g.owner == LocalPlayer.UserId then
				api.getUp()
				return use(E, g), "could not get to your gatekeeper"
			end
		end
		return hinted(E, t, { gate = true })
	end
	local function step(E, list): (boolean, string, number?)
		say(list[1].text)
		return hinted(E, hunt(E, "Hunt.Hint", list[1].n), THING)
	end
	DO.Clue, DO.Talk, DO.Stamp = step, step, step
	function DO.Job(E, list)
		say("haraj job: " .. list[1].text)
		return hinted(E, hunt(E, "Hunt.Job", list[1].n), { load = true, drop = true })
	end
	local tour: any = nil
	function DO.Tag(E)
		api.getUp()
		local _, root = Ctx.character()
		if not root then
			return false, "no character"
		end
		local keys = shownKeys()
		local function take(): boolean -- everything that is loaded around here
			local got = false
			for _ = 1, 12 do
				local _, body = Ctx.character()
				local t = body and E.going() and nearest(things({ tag = true }), body.Position, 700)
				if not t or keys[t.key] == "used" then
					break
				end
				local spots, n = CFG.TagSpots, 0
				for _ in spots do
					n += 1
				end
				if n < 400 then
					spots[t.key] = Logic.spotText(t.pos.X, t.pos.Y, t.pos.Z)
					Ctx.saveSettings()
				end
				say("picking up a price tag")
				if not use(E, t) then
					break
				end
				got = true
				keys[t.key] = "used"
				refresh(E, true)
				if shownKeys()[t.key] then -- it did not count
					break
				end
			end
			return got
		end
		if take() then
			return true, ""
		end
		for key, text in CFG.TagSpots do -- one that is there again
			local x, y, z = Logic.spotRead(text)
			if keys[key] == true and x and flat(root.Position, Vector3.new(x, y, z)) > 60 and not (tour and tour.tried[key]) then
				tour = tour or { at = 0, tried = {}, list = nil }
				tour.tried[key] = true
				say("going to a price tag from before")
				if E.move(Ctx.ground(Vector3.new(x, y, z))) then
					task.wait(1)
					return take() or nil, "still looking"
				end
			end
		end
		tour = tour or { at = 0, tried = {}, list = nil }
		if not tour.list then
			tour.list = {}
			for _, s in api.stops() do
				table.insert(tour.list, s.pos)
			end
			for _, s in ch.sites() do
				table.insert(tour.list, s.pos)
			end
		end
		tour.at += 1
		local stop = tour.list[tour.at]
		if not stop then
			tour = nil
			return false, "looked everywhere, no more price tags seen", 900
		end
		say(("looking for price tags, place %d of %d"):format(tour.at, #tour.list))
		if E.move(Ctx.ground(stop)) then
			Ctx.waitFor(function() -- the map around loads
				return #things({ tag = true }) > 0 or not E.going()
			end, 2.5, 0.2)
			take()
		end
		return nil, "still looking" -- nil: neither a success nor a miss
	end
	function DO.Greet(E)
		local plots = Workspace:FindFirstChild("Plots")
		local own = api.myPlot()
		local day = math.floor(Ctx.srvNow() / 86400)
		for _, plot in plots and plots:GetChildren() or {} do
			local key = day .. plot.Name
			local part = plot:FindFirstChild("TpPart")
			local owner = plot:GetAttribute("CurrentOwner")
			local o = plot:FindFirstChild("CurrentOwner")
			owner = owner or o and o:IsA("ValueBase") and (o :: any).Value
			if plot ~= own and part and not ch.greeted[key] and owner ~= nil and owner ~= "" and owner ~= 0 then
				ch.greeted[key] = true
				say("visiting the gatekeeper of another player")
				api.getUp()
				if E.move(Ctx.ground(part.Position)) then
					local t = nil
					Ctx.waitFor(function()
						t = nearest(things({ gate = true }), part.Position, 250)
						return t ~= nil or not E.going()
					end, 4, 0.2)
					if t and t.owner ~= LocalPlayer.UserId then
						use(E, t)
						return true, "it did not count"
					end
				end
				return nil, "no gatekeeper there"
			end
		end
		return false, "no other gatekeeper on this server", 900
	end
	-- the photo places: the live list, or the client's own spare list (74052_MissionCenterV33)
	local SITES = { { "north_mall", Vector3.new(-1070, 0.29, -1705) }, { "central_east", Vector3.new(2101, 0.84, -1080) }, { "laysen_side", Vector3.new(2500, 0.25, 1500) },
		{ "roshn_west", Vector3.new(-2906.528, 0.84, -172.859) }, { "jax_side", Vector3.new(2209, 0.84, -122.875) }, { "najd_side", Vector3.new(-129.2, 0.25, -280) } }
	function ch.sites(): any
		local out = {}
		local s = api.tow.state()
		for _, a in s and type(s.AlbumSites) == "table" and s.AlbumSites or {} do
			if type(a) == "table" and type(a.Id) == "string" and typeof(a.Position) == "Vector3" then
				table.insert(out, { id = a.Id, pos = a.Position })
			end
		end
		if #out == 0 then
			for _, a in SITES do
				table.insert(out, { id = a[1], pos = a[2] })
			end
		end
		return out
	end
	function DO.Photo(E)
		local wait = (tonumber(Tow.PhotoCooldown) or 600) + 5
		local m, seat, why = board(E)
		if not m then
			return false, why
		end
		local here = m:GetPivot().Position
		local best, points, soon = nil, math.huge, math.huge
		for _, s in ch.sites() do
			local at = ch.photoAt[s.id]
			if at and os.clock() - at < wait then
				soon = math.min(soon, wait - (os.clock() - at))
			else
				local p = flat(s.pos, here) + (at and 1e5 or 0) -- a new place first
				if p < points then
					best, points = s, p
				end
			end
		end
		if not best then
			return false, "every photo place has to rest", soon
		end
		say("driving to a photo place")
		local there, _, no = drive(m, seat, to(best.pos, 10), speed(), E.going)
		if not there then
			return false, no or "did not get there"
		end
		task.wait(0.6)
		say("taking the photo")
		local t, late = E.ask("City.Photo", best.id)
		if type(t) == "table" and not t.Error then
			api.tow.took(t)
			ch.photoAt[best.id] = os.clock()
			task.wait(0.5)
			return true, "it did not count"
		end
		ch.photoAt[best.id] = os.clock() - wait + 120
		return false, "no photo: " .. tostring(Logic.said(t) or late or "no answer")
	end
	function DO.Drive(E, list)
		local m, seat, why = board(E)
		if not m then
			return false, why
		end
		local before, count = Logic.challengeSum(list, "Drive")
		local ends = os.clock() + 45
		local at = m:GetPivot()
		say(("driving: %s, %s of %s km"):format(list[1].from, tostring(list[1].have), tostring(list[1].need)))
		local _, studs, no = drive(m, seat, round(at.Position, at.LookVector), speed(), function()
			return os.clock() < ends and E.going()
		end)
		if no ~= "stopped" then
			return false, no or "the drive ended"
		elseif os.clock() < ends then
			return nil, "stopped"
		end
		ch.driven = (ch.driven or 0) + studs
		refresh(E, true)
		local now, left = Logic.challengeSum(open(), "Drive")
		if now > before or left < count then -- fewer: one is done and off the list
			Ctx.log(("challenges: %d studs driven, the game counted %s"):format(math.floor(ch.driven), now > before and Logic.commas(now - before) .. " km more" or "it"))
			ch.driven = 0
			return true, ""
		elseif ch.driven > 12000 then -- 3.4 km of the smallest scale the game uses (0.28 m a stud)
			ch.driven = 0
			return false, "the game does not count this driving", 1800
		end
		return nil, "driving"
	end

	-- the car wash. What starts it stands nowhere in the client: the car goes into a bay, then the script waits and tries the prompts there
	local WASH = Vector3.new(1775, 0, -185) -- LocationIcons.CarWash of build 4554
	local function bay(): any
		local icons = Workspace:FindFirstChild("LocationIcons")
		local icon = icons and icons:FindFirstChild("CarWash")
		local pos = icon and icon:IsA("BasePart") and icon.Position or WASH
		local model = Workspace:FindFirstChild("Combined_Carwash_PhotoBay", true)
		local floor = model and model:FindFirstChild("CW01_WashFloors_WetFloor", true)
		return floor and floor:IsA("BasePart") and floor or nil, pos
	end
	function DO.Wash(E)
		local m, seat, why = board(E, true)
		if not m then
			return false, why
		end
		if dust(used) < 1 then
			say("getting your car dirty on sand")
			local ends, sand = os.clock() + 60, nil :: any
			local at = m:GetPivot().Position
			for _, s in Logic.spiral(60, 49) do -- sand around here
				local hit = floorAt(at.X + s[1], at.Y, at.Z + s[2], m)
				if hit and (hit.Material == Enum.Material.Sand or hit.Material == Enum.Material.Ground or hit.Material == Enum.Material.Sandstone) then
					sand = hit.Position
					break
				end
			end
			if not sand then
				for _, s in api.stops() do
					if string.find(s.name, "District_S", 1, true) and (not sand or flat(s.pos, at) < flat(sand, at)) then
						sand = s.pos
					end
				end
			end
			local ok, _, no = drive(m, seat, to(sand, 5), speed(), E.going)
			if not ok then
				return false, no or "did not get to the sand"
			end
			at = m:GetPivot().Position
			local side = true
			drive(m, seat, function(pos)
				local goal = at + Vector3.new(side and 90 or -90, 0, 0)
				if flat(pos, goal) < 25 then
					side = not side
				end
				return dust(used) < 1 and goal or nil
			end, math.max(speed(), 120), function()
				return os.clock() < ends and E.going()
			end)
			if dust(used) < 1 then
				return false, "the car did not get dirty"
			end
		end
		say("driving to the car wash")
		local _, pos = bay()
		local there, _, no = drive(m, seat, to(pos, 60), speed(), E.going)
		if not there then
			return false, no or "did not get to the car wash"
		end
		local floor = nil
		Ctx.waitFor(function()
			floor = bay()
			return floor ~= nil or not E.going()
		end, 5, 0.2)
		if not floor then
			return false, "the car wash was not found"
		end
		there, _, no = drive(m, seat, to(floor.Position, 1), 40, E.going)
		if not there then
			return false, no or "did not get into the bay"
		end
		local wide = floor.Size.X > floor.Size.Z -- the car stands along the bay, three bays side by side
		m:PivotTo(CFrame.lookAt(m:GetPivot().Position, m:GetPivot().Position + (wide and floor.CFrame.LookVector or floor.CFrame.RightVector) * Vector3.new(1, 0, 1)))
		still(m)
		say("washing the car")
		local was = dust(used)
		local function begun(): boolean
			return m:GetAttribute("DLWashStarted") ~= nil or dust(used) < was
		end
		local function started(seconds): boolean
			return Ctx.waitFor(function()
				return begun() or not E.going()
			end, seconds, 0.2) and begun()
		end
		if not started(5) then
			local names = {}
			for _, p in Workspace:GetDescendants() do
				if p:IsA("ProximityPrompt") and p.Enabled and p.Parent then
					local holder = p.Parent
					local spot = holder:IsA("Attachment") and holder.WorldPosition or holder:IsA("BasePart") and holder.Position
					local what = string.lower(holder:GetFullName() .. " " .. p.Name .. " " .. p.ActionText .. " " .. p.ObjectText)
					if spot and (spot - m:GetPivot().Position).Magnitude < 60 and not p:IsDescendantOf(m) then
						table.insert(names, p.Name .. " / " .. p.ActionText)
						if string.find(what, "wash", 1, true) and not begun() then
							api.usePrompt(p)
							started(4)
						end
					end
				end
			end
			if not begun() then
				Ctx.log("challenges: the car wash did not start. Prompts there: " .. (#names > 0 and table.concat(names, ", ", 1, math.min(#names, 8)) or "none"))
				return false, "the car wash did not start", 1800
			end
		end
		Ctx.waitFor(function()
			return dust(used) < 1 and m:GetAttribute("DLWashStarted") == nil or not E.going()
		end, (tonumber(m:GetAttribute("DLWashDuration")) or 78) + 15, 0.5)
		return true, "it did not count"
	end

	-- a tow job from the list to the pay ------------------------------------------------------------------------------------
	local TOW_STOP = { Done = true, Failed = true }
	local function towAsk(E, name, ...): any
		local a, b
		for _ = 1, 40 do
			a, b = E.ask(name, ...)
			if b ~= "early" then
				break
			end
			task.wait(0.1)
		end
		if type(a) == "table" then
			api.tow.took(a)
		end
		return a, b
	end
	local function towJob(): any
		local a = api.tow.active()
		return a and not TOW_STOP[a.Stage] and a or nil
	end
	local function truckOf(a): any
		for _, m in CollectionService:GetTagged("TowJobTruckV40") do
			if m:IsA("Model") and (m:GetAttribute("TowJobIdV40") == a.Id or tostring(m:GetAttribute("TowOwnerV40")) == tostring(LocalPlayer.UserId)) then
				return m
			end
		end
		local folder = Workspace:FindFirstChild("CustomerVehiclesV33")
		return folder and type(a.TruckName) == "string" and folder:FindFirstChild(a.TruckName) or nil
	end
	local function vec(v): any
		return typeof(v) == "CFrame" and v.Position or typeof(v) == "Vector3" and v or nil
	end
	local function sitTruck(E, m): (any, string)
		local seat = m:FindFirstChild("DriverSeat", true) or m:FindFirstChildWhichIsA("VehicleSeat", true)
		local _, _, hum = Ctx.character()
		if not seat or not hum then
			return nil, "the truck is not loaded"
		elseif hum.SeatPart == seat then
			return seat, ""
		end
		if m:FindFirstChild("DrivePrompt", true) and seat.Name == "DriverSeat" then
			return flip.sitDown(m, Ctx.ground(seat.Position + seat.CFrame.RightVector * 8).Y, E.move, E.going)
		end
		api.getUp()
		if not E.move(Ctx.ground(seat.Position - seat.CFrame.RightVector * 7)) then
			return nil, "could not get to the truck"
		end
		for _, p in m:GetDescendants() do
			if p:IsA("ProximityPrompt") and p.Enabled then
				api.usePrompt(p)
				if Ctx.waitFor(function()
					return hum.SeatPart == seat
				end, 1.5) then
					return seat, ""
				end
			end
		end
		return nil, "could not get into the truck"
	end
	local function towWork(E): (boolean, string)
		local a = towJob()
		if not a then
			towAsk(E, "Tow.State")
			a = towJob()
		end
		if not a then
			local best = nil
			for _, o in Logic.towOffers(api.tow.state(), Tow.Kinds or {}) do
				if not best or o.km < best.km then -- each one counts the same, so the shortest
					best = o
				end
			end
			if not best then
				return false, "no tow job is offered right now"
			end
			say("taking a tow job")
			local home = api.plotPos()
			local t, why = towAsk(E, "Tow.Accept", best.id)
			Ctx.waitFor(function()
				return towJob() ~= nil or not E.going()
			end, 4)
			if not towJob() and home and type(t) == "table" and t.Error and E.move(Ctx.ground(home)) then -- "the street beside you is full": from another place
				task.wait(0.5)
				t, why = towAsk(E, "Tow.Accept", best.id)
				Ctx.waitFor(function()
					return towJob() ~= nil or not E.going()
				end, 4)
			end
			a = towJob()
			if not a then
				return false, "no tow job: " .. tostring(Logic.said(t) or why or "no answer")
			end
		end
		local id = a.Id
		local function job(): any
			local now = api.tow.active()
			return now and now.Id == id and now or nil
		end
		local function stage(...): boolean
			local j = job()
			return j ~= nil and table.find({ ... }, j.Stage) ~= nil
		end
		-- the truck
		local truck = nil
		local pos = vec(a.TruckPos)
		if not truckOf(a) and pos then
			api.getUp()
			E.move(Ctx.ground(pos + Vector3.new(8, 0, 0)))
		end
		Ctx.waitFor(function()
			local j = job()
			truck = j and truckOf(j)
			return truck ~= nil and truck:FindFirstChildWhichIsA("VehicleSeat", true) ~= nil or not E.going()
		end, 10, 0.2)
		if not truck then
			return false, "the tow truck was not found"
		end
		say("getting into the tow truck")
		local seat, why = sitTruck(E, truck)
		if not seat then
			return false, why
		end
		local top = math.min(speed(), 0.8 * (type(Tow.Unload) == "table" and tonumber(Tow.Unload.MaxStudsPerSecond) or 190))
		local chassis = truck:FindFirstChild("Chassis")
		if not chassis or not chassis:IsA("BasePart") then
			return false, "the tow truck looks different"
		end
		-- the customer's car
		if stage("ToTruck", "ToPickup") then
			local cargo = vec(job().CargoPos) or vec(job().Pickup)
			if not cargo then
				return false, "the game did not say where the car is"
			end
			say("driving to the car to pick up")
			local ok, _, no = drive(truck, seat, to(cargo, 45), top, E.going)
			if not ok then
				return false, no or "did not get to the car"
			end
			task.wait(1)
			local folder, car, near = Workspace:FindFirstChild("CustomerVehiclesV33"), nil :: any, 20
			for _, m in folder and folder:GetChildren() or {} do
				local d = m ~= truck and m:IsA("Model") and flat(m:GetPivot().Position, cargo)
				if d and d < near then
					car, near = m, d
				end
			end
			local at = car and car:GetPivot() or CFrame.new(cargo)
			local bed = type(Tow.Bed) == "table" and tonumber(Tow.Bed.HingeZ) or 15.6
			local load = type(Tow.Load) == "table" and Tow.Load or {}
			local middle = ((tonumber(load.BackMin) or -4) + (tonumber(load.BackMax) or 16)) / 2
			local look = at.LookVector * Vector3.new(1, 0, 1)
			look = look.Magnitude > 0.1 and look.Unit or Vector3.new(0, 0, -1)
			local answer: any = nil
			for try = 1, 4 do -- in front of the car, behind it, then both a little nearer
				if not E.going() or not stage("ToTruck", "ToPickup") then
					break
				end
				say("loading the car")
				local x, z, lx, lz = Logic.towStand(at.X, at.Z, look.X, look.Z, try % 2 == 1 and 1 or -1, bed, try <= 2 and middle or middle - 4)
				ok, _, no = drive(truck, seat, to(Vector3.new(x, 0, z), 0.5), 30, E.going)
				if not ok then
					return false, no or "did not get to the car"
				end
				local y = truck:GetPivot().Y
				local turn = CFrame.lookAt(Vector3.new(x, chassis.Position.Y, z), Vector3.new(x + lx, chassis.Position.Y, z + lz))
				local goal = turn * chassis.CFrame:ToObjectSpace(truck:GetPivot())
				truck:PivotTo(goal + Vector3.new(0, y - goal.Y, 0))
				still(truck)
				task.wait(1.2)
				answer = towAsk(E, "Tow.Load", id)
				if Ctx.waitFor(function()
					return not stage("ToTruck", "ToPickup") or not E.going()
				end, 2.5) then
					break
				end
			end
			if stage("ToTruck", "ToPickup") then
				return false, "the car was not loaded: " .. tostring(Logic.said(answer) or "no answer")
			end
		end
		Ctx.waitFor(function()
			return not stage("Loading") or not E.going()
		end, 20, 0.2)
		if stage("Delivering", "Loading") then
			local began = os.clock()
			local drop = vec(job().Drop)
			if not drop then
				return false, "the game did not say where the car goes"
			end
			say("bringing the car to its place")
			local ok, _, no = drive(truck, seat, to(drop, 2), top, E.going)
			if not ok then
				return false, no or "did not get to the drop-off"
			end
			Ctx.waitFor(function()
				return os.clock() - began >= (type(Tow.Unload) == "table" and tonumber(Tow.Unload.MinSeconds) or 8) + 1 or not E.going()
			end, 12)
			local answer: any = nil
			for _ = 1, 3 do
				if not stage("Delivering", "Loading") or not E.going() then
					break
				end
				still(truck)
				task.wait(1)
				answer = towAsk(E, "Tow.Unload", id)
				Ctx.waitFor(function()
					return not stage("Delivering", "Loading") or not E.going()
				end, 2.5)
			end
			if stage("Delivering") then
				return false, "the car was not unloaded: " .. tostring(Logic.said(answer) or "no answer")
			end
		end
		say("taking the pay of the tow job")
		Ctx.waitFor(function()
			local j = job()
			return not j or j.ClaimPending == true or TOW_STOP[j.Stage] or not E.going()
		end, 20, 0.2)
		if job() and job().ClaimPending then
			towAsk(E, "Tow.Claim", id)
			Ctx.waitFor(function()
				return not job() or not job().ClaimPending
			end, 4)
		end
		local j = job()
		if j and (j.Stage == "Failed" or j.ClaimPending) then
			return false, "the tow job was not counted"
		end
		return true, "it did not count"
	end
	function DO.Tow(E)
		home(E)
		local ok, why = towWork(E)
		api.getUp()
		if ok then
			return true, why, nil
		elseif not E.going() then
			return nil, why
		end
		local a = towJob()
		if a and (ch.fails.Tow or 0) >= 1 then -- twice the same job without success: another one next time
			towAsk(E, "Tow.Cancel", a.Id)
		end
		return false, why, 100
	end

	-- one step after the other ------------------------------------------------------------------------------------------------
	local function allowed(kind): boolean
		local key = Logic.CHALLENGE_KEYS[kind]
		return key ~= nil and DO[kind] ~= nil and CFG[key] == true
	end
	local function resting(kind): boolean
		return ch.rest[kind] ~= nil and os.clock() < ch.rest[kind]
	end
	local function work(E): (boolean, number?) -- one step. false = nothing to do now; then the seconds until a short rest ends
		refresh(E)
		local list = open()
		local kind = Logic.nextChallenge(list, allowed, resting)
		if not kind then
			local soon = nil
			for _, c in list do
				if allowed(c.kind) and ch.rest[c.kind] and ch.soft == c.kind then
					soon = math.max(0, ch.rest[c.kind] - os.clock())
				end
			end
			return false, soon
		end
		local mine = {}
		for _, c in list do
			if c.kind == kind then
				table.insert(mine, c)
			end
		end
		local mark = Logic.challengeMark(list, kind)
		local fine, ok, why, wait = pcall(DO[kind], E, mine)
		if not fine then
			Ctx.log("challenges, " .. kind .. " error: " .. tostring(ok))
			ok, why, wait = false, "something went wrong, see the Log", nil
		end
		if not E.going() then
			return true
		end
		if ok == true and kind ~= "Drive" then -- the server's own state decides whether it counted
			for _ = 1, 3 do
				refresh(E, true)
				if Logic.challengeMark(open(), kind) ~= mark then
					break
				end
				task.wait(1)
			end
			ok = Logic.challengeMark(open(), kind) ~= mark
			why = "it did not count"
		end
		if ok == true then
			ch.count += 1
			ch.fails[kind], ch.why[kind], ch.rest[kind] = nil, nil, nil
			if kind ~= "Drive" then
				Ctx.log("challenges: done, " .. mine[1].text)
			end
		elseif ok == false then
			local n = (ch.fails[kind] or 0) + 1
			ch.fails[kind], ch.why[kind] = n, why ~= "" and why or "it did not count"
			ch.rest[kind] = os.clock() + (wait or math.min(120 * 2 ^ (n - 1), 1800))
			ch.soft = wait and wait <= 180 and kind ~= "Tow" and kind or nil
			if ch.told ~= kind .. ch.why[kind] then
				ch.told = kind .. ch.why[kind]
				Ctx.log(("challenges: %s: %s"):format(mine[1].text, ch.why[kind]))
			end
		end
		return true
	end
	local function summary(): string
		local n, why, seen = 0, {}, {}
		for _, c in open() do
			n += 1
			local w = Logic.CHALLENGE_WHY[c.kind] or ch.why[c.kind] or DO[c.kind] == nil and "Auto play does buying and selling" or not allowed(c.kind) and "switched off"
			if w and not seen[w] then
				seen[w] = true
				table.insert(why, c.text .. ": " .. w)
			end
		end
		return n == 0 and "All challenges are done" or ("%d open. %s"):format(n, table.concat(why, "; ", 1, math.min(#why, 3)))
	end

	-- the button and the switch. run = { stopped } while the button's round goes on
	local function stopped(run): boolean
		return CFG.StoppedAt ~= 0 and CFG.StoppedAt ~= run.stopped
	end
	local function finish(run, why: string?)
		if ch.run == run then
			ch.run, ch.now = nil, "nothing right now"
			ch.said = ("%d steps done. %s"):format(ch.count - run.from, why or summary())
			Ctx.log("challenges: " .. ch.said)
		end
	end
	api.always("challenges stop", 0.2, function()
		if ch.run and stopped(ch.run) then
			finish(ch.run, "Stopped")
		end
	end)
	local shift, yieldTo = nil :: number?, 0
	Ctx.job("challenges", 350, function()
		local run = ch.run
		if not run and not CFG.ChAuto or flip.hand() or flip.talking() then
			return false
		end
		local function customer(): boolean
			return CFG.AutoPlay and flip.customer() ~= nil
		end
		if customer() then
			return false
		end
		local now = os.clock()
		if not run and CFG.AutoPlay and not towJob() then -- both by themselves: two minutes of challenges, then three for the cars
			if now < yieldTo then
				return false
			elseif shift and now - shift > 120 then
				shift, yieldTo = nil, now + 180
				home({ fire = Ctx.fire })
				return false
			end
		end
		local E = { move = Ctx.travel, ask = Ctx.ask, fire = Ctx.fire, going = function()
			return Farm.running and (ch.run == run) and (run ~= nil or CFG.ChAuto) and (towJob() ~= nil or not customer())
		end }
		local did, soon = work(E)
		if did then
			shift = shift or now
			return true
		end
		shift = nil
		if run and soon then
			say(("challenges: the next hint in %d s"):format(math.ceil(soon)))
			return false
		end
		home(E)
		if run then
			finish(run)
		elseif not run then
			ch.now = "nothing right now"
		end
		return false
	end)
	local function press(): (string, string)
		if ch.run then
			finish(ch.run, "Stopped")
			return "Stopped", "info"
		elseif flip.hand() then
			return "One thing at a time", "warn"
		end
		local run = { stopped = CFG.StoppedAt, from = ch.count }
		ch.run, ch.said = run, nil
		table.clear(ch.rest)
		table.clear(ch.fails)
		table.clear(ch.why)
		tour, ch.told, ch.driven = nil, nil, 0
		if Farm.running then
			return "Doing the challenges", "good"
		end
		flip.hand(true)
		local E = { ask = api.askNow, fire = api.fireNow, move = function(feet): boolean
			return (api.quietTrip("a challenge", feet))
		end, going = function(): boolean
			return Farm.alive and not Farm.running and ch.run == run and not stopped(run)
		end }
		local ok, err = pcall(function()
			while E.going() do
				local did, soon = work(E)
				if not did then
					if not soon then
						home(E)
						finish(run)
						return
					end
					ch.now = ("the next hint in %d s"):format(math.ceil(soon))
					task.wait(1)
				end
				task.wait()
			end
		end)
		flip.hand(false)
		if not ok then
			Ctx.log("challenges error: " .. tostring(err))
			finish(run, "Something went wrong, see the Log")
			return ch.said, "bad"
		elseif ch.run == run and Farm.running then
			return "The farm goes on with them", "info"
		elseif ch.run == run then
			finish(run, "Stopped")
		end
		return ch.said or "Stopped", "good"
	end

	Ctx.option({ tab = T, section = S, kind = "toggle", key = "ChAuto", default = false, title = "Do them automatically", hint = "While START is on. Takes turns with Auto play", order = 1, front = true })
	Ctx.option({ tab = T, section = S, kind = "button", title = "Do challenges now", verb = "Start", style = "accent", hint = "Does everything that is open once. Press again to stop", order = 2, fn = press })
	for i, o in { { "ChStory", "Story, haraj jobs and gatekeepers" }, { "ChTags", "Find price tags" }, { "ChPhoto", "City photos" }, { "ChDrive", "Drive the kilometres" }, { "ChWash", "Wash a car" }, { "ChTow", "Tow jobs" } } do
		Ctx.option({ tab = T, section = S, kind = "toggle", key = o[1], default = true, title = o[2], order = 4 + i })
	end
	Ctx.option({ tab = T, section = S, kind = "slider", key = "ChSpeed", default = 150, min = 60, max = 250, step = 10, title = "Driving speed", hint = "In studs a second", order = 12 })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Now", order = 3, fn = function()
		return (ch.run or CFG.ChAuto and Farm.running) and ch.now or "off"
	end })
	Ctx.option({ tab = T, section = S, kind = "info", title = "Open", order = 4, fn = function()
		if ch.said and not ch.run then
			return ch.said
		elseif not state and not (api.missions and api.missions.known()) then
			return "press Start to see them"
		end
		return summary()
	end })
	api.addGoals(function()
		local out = {}
		for _, c in open() do
			if c.from ~= "Daily missions" then
				table.insert(out, { name = c.text, what = Logic.CHALLENGE_WHY[c.kind] or "Challenge", have = c.have, need = c.need, group = c.from })
			end
		end
		return out
	end)
	Ctx.row("Challenges", function()
		return ("%s; %d steps done; %s"):format((ch.run or CFG.ChAuto) and ch.now or "off", ch.count, summary())
	end)
end
end)

-- ==================== 80_brain.luau ====================
Ctx.part("80_brain", function()
do
	--[[ Asks the sections what there is and decides. It never buys, moves for a buy or resets by itself: the section does, after asking here.
		Ctx.offer(name, fn) (as many as there are sections), fn() -> {
			list = candidates, path = the money they cost (nil = Ctx.MONEY.path), have = amount of it (nil = read from path), rate = measured income of it without boosts,
			goal = { label, key, cost, eta, wipes = { paths of other money this reset takes } } or nil, reset = what Logic.resetWorth needs }
		Sources with the same money are planned together: one list, and of their resets the one that brings the most growth a second. Every other money
		has its own plan. Ctx.offers = fn is the short form for one source, its name is "offers".
		In the section:  local c = Ctx.brain.buy("farm")  if c and Ctx.canSpend(path, c.cost) then ... end       if Ctx.brain.due("farm") then ... end
		Ctx.brain.refresh(path) (nil = the main money) -> { buy, why, target, wait, skip, reset = true when it is time, resetIn = seconds until then
			(nil = none planned), resetWhy, goal = { label, key, have, req (log10), eta } for the panel } ]]
	local api = Ctx :: any
	local MONEY = Ctx.MONEY
	local MAIN = MONEY and Ctx.key(MONEY.path) or nil
	local B: any = { why = "", cur = nil }
	api.brain = B
	local plans: any, order: any, planAt = {}, {}, -math.huge
	local EMPTY = { why = "none", wait = math.huge, reset = false, left = 0 }
	function B.again() -- something was bought or changed: look anew at once
		planAt = -math.huge
	end

	-- Saving for ever: somebody else spends the money, or the income is not what was measured. After twice the time that was thought nothing is
	-- saved for it for 15 minutes (it is still bought when the money is there) and the next best one gets its turn
	local saving: any, late: any = {}, {} -- late = { ["source/id"] = time until which nothing is saved for it }
	local function tag(c)
		return c.from .. "/" .. tostring(c.id)
	end
	local function overdue(key, target, wait, now)
		local s = saving[key]
		if not target or wait == math.huge then
			saving[key] = nil
		elseif not s or s.id ~= tag(target) or s.cost ~= target.cost then
			saving[key] = { id = tag(target), cost = target.cost, since = now, wait = wait }
		elseif now - s.since > 2 * s.wait + 30 then
			late[tag(target)], saving[key] = now + 900, nil
			Ctx.log(("saving for %s takes too long, looking at the rest again"):format(tostring(target.id)))
		end
	end

	local guarded = {}
	local function guard(key, path) -- the other way round: whoever asks Ctx.canSpend leaves alone what is being saved
		if not guarded[key] then
			guarded[key] = true
			Ctx.reserve(key == MAIN and "planner" or "planner " .. key, path, function()
				return Farm.running and B.refresh(path).save or nil
			end)
		end
	end
	local function take(all, seen, name, fn, now) -- one source into the plan of its money. Runs in Ctx.try: a source that fails does not stop the others
		local o = fn()
		local path = o and (o.path or MONEY and MONEY.path)
		if not path then
			return
		end
		local key, list, have = Ctx.key(path), {}, o.have or Ctx.num(path)
		local rate = o.rate or key == MAIN and Ctx.income and Ctx.income(true) or nil -- 10_core measures the main money only
		for _, c in o.list or {} do
			assert(type(c.cost) == "number" and type(c.gain) == "number", "an offer needs a cost and a gain: " .. tostring(c.id))
			c = table.clone(c)
			c.from = name
			if c.rate == nil then
				c.rate = rate
			end
			if late[tag(c)] and now < late[tag(c)] then
				c.rate, c.late = 0, true
			end
			table.insert(list, c)
		end
		local m = all[key]
		if not m then
			m = { key = key, path = path, list = {}, goals = {}, have = have }
			all[key] = m
			table.insert(seen, key)
		end
		table.move(list, 1, #list, #m.list + 1, m.list)
		m.rate = rate and math.max(rate, m.rate or 0) or m.rate
		if o.goal then
			local yes, _, why = true, 0, nil
			if o.reset then
				yes, _, why = Logic.resetWorth(o.reset)
			end
			m.resetWhy = m.resetWhy or why
			if yes then
				local g = table.clone(o.goal)
				g.from, g.why, g.eta = name, why, g.eta or Logic.eta(have, g.cost, rate)
				g.mult, g.regain = o.reset and o.reset.mult, o.reset and o.reset.regain
				table.insert(m.goals, g)
			end
		end
	end
	local function short(key): string -- "stats/gems" -> "gems"
		return string.match(key, "[^/]+$") or key
	end
	local function planOf(m, now)
		if Ctx.premium[m.key] then -- sold for Robux: no purchase, no reset, whatever a section offers
			return { why = "premium", wait = math.huge, reset = false, left = #m.list }
		elseif Ctx.resetting() then -- half of the state is wiped already: every number is wrong now
			return { why = "reset", wait = math.huge, reset = false, left = #m.list, goal = plans[m.key] and plans[m.key].goal }
		end
		local goal, keep = m.goal, 0
		for name, r in Ctx.reserves do -- what other sections keep back is not ours to spend
			if r.path == m.key and string.sub(name, 1, 7) ~= "planner" then
				local ok, v = pcall(r.fn)
				keep = math.max(keep, ok and Ctx.num(v) or 0)
			end
		end
		local buy, why, target, wait, skip = Logic.nextBuy(m.list, math.max(0, m.have - keep), { goal = goal and goal.cost, rate = m.rate, till = m.till })
		overdue(m.key, target, wait, now)
		local name, show = short(m.key), nil
		if goal then
			show = { label = goal.label, key = goal.key or name, have = Ctx.lg(m.have), req = Ctx.lg(goal.cost), eta = goal.eta }
		elseif target then
			show = { label = target.label or tostring(target.id), key = name, have = Ctx.lg(m.have), req = Ctx.lg(target.cost), eta = wait, unknown = target.rate == nil }
		end
		return {
			buy = buy, why = why, target = target, wait = wait, skip = skip, left = #m.list, goal = show,
			skipIn = skip and Logic.eta(m.have - keep, skip.cost, skip.rate) + Logic.payback(skip) or nil,
			save = why == "save" and target.cost or why == "goal" and goal and goal.cost or nil,
			reset = goal ~= nil and m.have >= goal.cost, resetFrom = goal and goal.from, resetIn = goal and goal.eta, resetWhy = goal and goal.why or m.resetWhy,
		}
	end
	local function look(now)
		local all, seen, new = {}, {}, {}
		if api.offers then
			Ctx.try("offers", function()
				take(all, seen, "offers", api.offers, now)
			end)
		end
		for _, s in Ctx.sources do
			Ctx.try("offers of " .. s.name, function()
				take(all, seen, s.name, s.fn, now)
			end)
		end
		for _, m in all do
			m.goal = not Ctx.premium[m.key] and m.goals[Logic.pickReset(m.goals)] or nil
		end
		for _, m in all do -- a reset paid with one money can take another one: there only what pays back before it is bought
			for _, path in m.goal and m.goal.wipes or {} do
				local other = all[Ctx.key(path)]
				if other and other ~= m then
					other.till = math.min(other.till or math.huge, m.goal.eta)
				end
			end
		end
		for _, key in seen do
			new[key] = planOf(all[key], now)
			guard(key, all[key].path)
		end
		plans, order = new, seen
	end
	function B.refresh(path)
		local now = os.clock()
		if now - planAt >= 0.5 then
			planAt = now -- first: a source may ask for the plan itself and gets the last one
			look(now)
		end
		return plans[path and Ctx.key(path) or MAIN or order[1]] or EMPTY
	end
	function B.buy(name) -- what this source is to buy now, or nil. The caller asks Ctx.canSpend and pays
		B.refresh()
		for _, p in plans do
			if p.buy and p.buy.from == name then
				return p.buy
			end
		end
		return nil
	end
	function B.due(name) -- true when the reset of this source is worth it and can be paid
		B.refresh()
		for _, p in plans do
			if p.reset and p.resetFrom == name then
				return true
			end
		end
		return false
	end
	local function each(fn) -- the main money first
		local out = { MAIN and plans[MAIN] and fn(plans[MAIN], MAIN) or nil }
		for _, key in order do
			table.insert(out, key ~= MAIN and fn(plans[key], key) or nil)
		end
		return out
	end
	function api.goal() -- one line for the panel, the status file and Discord
		B.refresh()
		local g = each(function(p)
			return p.goal
		end)[1]
		if not g then
			return "everything done"
		end
		local when = g.unknown and "time not known" or g.eta == math.huge and "not growing" or g.eta <= 0 and "ready" or "about " .. Logic.clock(g.eta)
		return ("%s: %s of %s (%s)"):format(g.label, Logic.fmtLg(g.have), Logic.fmtLg(g.req), when)
	end
	Ctx.row("Goal", api.goal)
	Ctx.row("Buying", function()
		B.refresh()
		local out = each(function(p, key)
			return (key == MAIN and "" or short(key) .. ": ") .. Logic.planText(p)
		end)
		return #out > 0 and table.concat(out, "; ") or "nothing left"
	end)

	--[[ Where to stand. A section registers a place with Ctx.spot{ name, id = pad (or go = fn() -> true when there), zone, ready = fn, gain = worth,
		count = fn() -> the number that must grow while standing there, need = fn() -> how much of it is still missing (nil = no end), slow = fn, tick = fn }.
		The rate is measured over whole stays, so the slow phases of a place are in it ]]
	if #Ctx.spots > 0 then
		Ctx.option({ tab = "Farming", section = "Where to stand", kind = "toggle", key = "AutoStand", default = true, title = "Pick the best place",
			hint = "Stands where the next goal is reached first", changed = B.again })
	end
	local seen = {} -- [name] = { got, secs, last (count), dead (brought nothing: try again at that time), lows (how often) }
	local arrived, lastOn, fails, blocked = nil, -math.huge, 0, {}
	local ENOUGH = Logic.PLAN.stay * 0.8 -- the way there and the first look are not measured, so a stay has less than its full time
	local function rateOf(m, now)
		if m and m.dead and now >= m.dead then
			m.got, m.secs, m.dead = 0, 0, nil
		end
		return m and (m.got > 0 and m.secs >= 10 or m.secs >= ENOUGH) and m.got / m.secs or nil
	end
	local function measure(s, now)
		local m = seen[s.name] or { got = 0, secs = 0 }
		seen[s.name] = m
		local v = s.count and Ctx.num(s.count()) or nil
		if v and m.last and now - lastOn <= 1 then
			m.got += math.max(0, v - m.last) -- spending is not a loss of pace
			m.secs += now - lastOn
			if m.secs > 1200 then -- old measurements fade
				m.got, m.secs = m.got / 2, m.secs / 2
			end
			if m.got == 0 and m.secs >= ENOUGH and not m.dead then
				m.lows = math.min((m.lows or 0) + 1, 4)
				local rest = 300 * 2 ^ (m.lows - 1)
				m.dead = now + rest
				Ctx.log(("%s brings nothing: not used for %s"):format(s.name, Logic.clock(rest)))
			end
		end
		m.last = v
	end
	function Ctx.holdStill() -- true during the minimum stay: trips that can wait do
		return B.cur ~= nil and arrived ~= nil and os.clock() - arrived < Logic.PLAN.stay
	end
	Ctx.job("stand", 900, function() -- last of all jobs: only when nothing else needs the character
		if #Ctx.spots == 0 or CFG.AutoStand == false then
			B.cur = nil
			return false
		end
		local now = os.clock()
		local list, byName = {}, {}
		for _, s in Ctx.spots do
			if (blocked[s.name] or 0) <= now and (s.ready == nil or s.ready()) then
				byName[s.name] = s
				table.insert(list, { id = s.name, cost = s.need and s.need() or nil, gain = s.gain, rate = rateOf(seen[s.name], now), slow = s.slow and s.slow() or nil })
			end
		end
		local name, why = Logic.pickStand(list, B.cur, arrived and now - arrived or 0)
		if name ~= B.cur then
			Ctx.log(name and ("stand at %s (%s)"):format(name, why) or "no place to stand")
			arrived, fails = nil, 0
		end
		B.cur, B.why = name, why
		local s = name and byName[name]
		if not s then
			return false
		end
		Farm.phase = "standing at " .. name
		if not (if s.go then s.go() else Ctx.stand(s.id, s.zone)) then
			fails += 1
			if fails >= 3 then
				blocked[name], fails, B.cur, arrived = now + 120, 0, nil, nil
				Ctx.log("could not reach " .. name .. ", trying again in 2 minutes")
			end
			return true
		end
		fails = 0
		now = os.clock()
		arrived = arrived or now
		measure(s, now)
		lastOn = now
		if s.tick then
			s.tick()
		end
		return true
	end)
end
end)

-- ==================== 90_report.luau ====================
Ctx.part("90_report", function()
--[[ Report: what script and game really do, in files, so that somebody outside the game can judge a run. <slug>_ is GAME.slug
	_status.txt    every 10 s, also while stopped. _status_last.txt = the last one of the session before
	_report.txt    every 60 s of running and at the end: what worked, what was ignored. _report_last.txt = the session before
	_history.txt   one line per milestone with date and time, all sessions
	_state.json    the player's data as flat paths, first after 40 s, then every 5 min: a start state for the simulator. _state_prev.json = the one before
	_ask.txt       write "status", "report" or "state" into it from outside: done within 10 s, then the file is empty again
	Watches only: sends nothing, moves nothing. Every entry point runs in guard(), a mistake here never reaches the farm.

	Everything it knows about the game comes from one table, set in 05_game.luau. Every field may be missing, it is read when it is needed:
	Ctx.REPORT = {
		money = { { name = "Cash", path = { "stats", "cash" } } },          -- the first one is the main currency
		marks = {                                                           -- milestones: time line, history, news, Discord
			{ name = "rebirth", path = { "stats", "rebirths" }, run = true }, -- run: the reset that takes most away, starts a new block. At most one
			{ name = "Speed", path = { "upgrades", "Speed" }, step = 10 },    -- every 10th level is one
			{ name = "zone", get = function() return { Desert = true } end }, -- a list: every name that becomes true (or more than 0) is one
			-- the panel and Discord read this list too, with more fields: best, say, kind (97_ui), record (93_server; not in the files here)
		},
		requests = {                                                        -- what a request changes when it worked, see Logic.repWatch
			Click = "change stats/cash",                                      -- "-" = count only
			BuyUpgrade = { change = "up upgrades/{1}", by = 1,                -- by: count separately for each value of this argument
				price = function(name) return 100, { "stats", "cash" } end,     -- price and where the money is
				at = function(name) return Vector3.zero, "board" end,           -- where the game's own button is
				secret = false, moves = false },                                -- secret: never write the arguments. moves: it moves the character
		},
		spots = { { name = "Daily pad", at = function() return Vector3.zero end, radius = 10, gives = "daily/at", patience = 20 } },
		words = { Rebirth = "Rebirth" },                                    -- a server text with this word belongs to this request
		record = { { "stats", "cash" } },                                   -- paths, or a function that returns a (nested) table
		plain = function(t) return "1.5e404" end,                           -- a big-number object as text, nil = an ordinary table
		quiet = 600,                                                        -- seconds without any growth that count as a problem
	}
	Ctx.statusLines: the game's own lines for the status file, { label, fn } or fn() -> text. Ctx.row() lines are in it as well.
	Ctx.heard(text): hand every message the server shows the player to this, it goes to the request it answers. ]]
do
	local GAME: any = Ctx.GAME or { name = "Farm", slug = "farm", version = "?" }
	local SLUG = tostring(GAME.slug)
	local VERSION = tostring(GAME.version or Ctx.VERSION)
	local api: any = Ctx -- fields that other parts may or may not set
	local genv: any = (getgenv and getgenv()) or _G
	local FILE = {
		status = Ctx.STATUS_FILE or SLUG .. "_status.txt", statusOld = SLUG .. "_status_last.txt",
		report = SLUG .. "_report.txt", reportOld = SLUG .. "_report_last.txt",
		history = SLUG .. "_history.txt", state = SLUG .. "_state.json", stateOld = SLUG .. "_state_prev.json", ask = SLUG .. "_ask.txt",
	}
	local END = "== end" -- last line of a text file: writing is not atomic, a reader that does not see it reads again
	local KEEP = 300 -- lines of the history
	local JUDGE, FORGET = 3, 10 -- s until a request counts as ignored, s until a late change no longer counts
	local WAITING = 3 -- requests of one kind that wait for their change at the same time; the rest is only counted (a clicker sends 20 a second)
	local ROW = 3 -- ignored this often in a row = a problem
	local OFF = 8 -- studs from the target that count as pulled back
	local IDLE = 5 -- s on a spot, ready, and no second gain = it does not repeat
	local RECENT = 600 -- s that a problem stays in the list after it was last seen
	local WIDTH = 170

	-- the switch CFG.StatusFile is made in 99_main, which writes a short status itself when there is no Ctx.statusText
	Ctx.option({ tab = "Farming", section = "Files", kind = "toggle", key = "Report", default = true, title = "Run report", hint = "Saves to a file what worked and what did not", order = 2 })
	Ctx.option({ tab = "Farming", section = "Files", kind = "toggle", key = "ReportHistory", default = true, title = "Milestone history",
		hint = "Keeps the time of every milestone", needs = "Report", order = 3 })
	Ctx.option({ tab = "Farming", section = "Files", kind = "toggle", key = "StateFile", default = true, title = "State file", hint = "Saves your game values every 5 minutes", order = 4 })

	local own = { errors = 0, last = "" }
	local function guard(fn, ...): any
		local ok, r = pcall(fn, ...)
		if ok then
			return r
		end
		own.errors += 1
		own.last = string.sub(tostring(r), 1, 150)
		return nil
	end
	local function spec(): any
		return type(api.REPORT) == "table" and api.REPORT or {}
	end
	local loaded, loadedAt = os.clock(), os.date("%Y-%m-%d %H:%M:%S")
	local ran = 0 -- s with the farm running

	-- files ----------------------------------------------------------------------------------
	local cannot = {} -- file -> true: said once. A full disk must not fill the log as well
	local function put(file, text)
		if not writefile then
			return false
		end
		local ok, err = pcall(writefile, file, text)
		if not ok and not cannot[file] then
			cannot[file] = true
			Ctx.log("cannot write " .. file .. ": " .. string.sub(tostring(err), 1, 100))
		end
		return ok
	end
	local function take(file): string?
		local ok, text = pcall(function()
			return isfile and readfile and isfile(file) and readfile(file) or nil
		end)
		return ok and type(text) == "string" and text or nil
	end
	local moved = {}
	local function keepOld(file, old) -- the first save of a session puts the file of the session before aside: after a crash it is the only witness
		if not moved[file] then
			moved[file] = true
			local text = take(file)
			if text and text ~= "" then
				put(old, text)
			end
		end
	end

	-- values ---------------------------------------------------------------------------------
	local function val(path)
		return Ctx.val(type(path) == "table" and path or string.split(tostring(path), "/"))
	end
	local function lgOf(path): number
		local v = val(path)
		if type(v) == "number" then
			return v > 0 and math.log10(v) or -math.huge
		end
		return v ~= nil and Ctx.lg(v) or -math.huge
	end
	local function fmt(lg)
		return Logic.fmtLg(lg)
	end
	local function read(w)
		local v = nil
		if type(w.path) == "function" then
			v = w.path()
		else
			v = val(w.path)
		end
		if w.how == "up" or w.how == "down" then
			return type(v) == "number" and v or lgOf(w.path)
		elseif w.how == "count" or type(v) == "table" then
			return Logic.repCount(v)
		end
		return v == nil and "nil" or v
	end
	local function marks(): { any }
		return spec().marks or {}
	end
	local function runMark(): any
		for _, m in marks() do
			if m.run then
				return m
			end
		end
		return nil
	end
	local function runName()
		local m = runMark()
		return m and m.name or "run"
	end
	local function order() -- the marks of the time line: the run itself is its heading
		local out = {}
		for _, m in marks() do
			if not m.run and not m.record then
				table.insert(out, m)
			end
		end
		return out
	end
	local function mark(m): any
		return Logic.repMark(guard(function()
			if m.get then
				return m.get()
			end
			return val(m.path)
		end), m.step)
	end
	local function snapshot()
		local snap: any = { clock = os.date("%H:%M:%S"), run = 0, marks = {} }
		for _, m in marks() do
			local v = mark(m)
			if m.run then
				snap.run = type(v) == "number" and v or 0
			else
				snap.marks[m.name] = v
			end
		end
		return snap
	end

	-- money ----------------------------------------------------------------------------------
	local flow: any = {} -- name -> { short, long } samples
	local peak, peakAt = -math.huge, 0 -- most money within the last 3 s: a reset has taken it by the time its milestone is seen
	local grown: any = { lg = nil, at = os.clock() } -- when anything last moved: the main money by 1% or a mark
	local function money(): { any }
		return spec().money or api.MONEY and { { name = api.MONEY.label or "Money", path = api.MONEY.path } } or {}
	end
	local function sampleMoney()
		local now = os.clock()
		for i, m in money() do
			local f = flow[m.name] or { short = {}, long = {} }
			flow[m.name] = f
			local lg = lgOf(m.path)
			Logic.repSample(f.short, now, lg, 60)
			Logic.repSample(f.long, now, lg, 600)
			if i == 1 and lg ~= grown.lg and (grown.lg == nil or not (math.abs(lg - grown.lg) < 0.0043)) then
				grown.lg, grown.at = lg, now
			end
		end
	end
	local function pace(name): (number?, number?)
		local f = flow[name]
		if not f then
			return nil, nil
		end
		local gain, decades = Logic.repPace(f.short, 20)
		if gain == -math.huge then -- a purchase in the last minute: the longer look still shows the income
			local g2, d2 = Logic.repPace(f.long, 60)
			if g2 and g2 ~= -math.huge then
				return g2, d2
			end
		end
		return gain, decades
	end

	-- problems -------------------------------------------------------------------------------
	local found: any = {} -- key -> { text, at, since, said }
	local function problem(key, text, known) -- known = somebody else has logged it
		local p = found[key]
		if not p then
			p = { since = os.clock(), said = -math.huge }
			found[key] = p
		end
		p.text, p.at = text, os.clock()
		if not known and os.clock() - p.said >= RECENT then
			p.said = os.clock()
			Ctx.log("noticed: " .. text)
		end
	end
	function api.problems(): { string } -- for the status file, the panel and Discord, the oldest first
		local list, out, now = {}, {}, os.clock()
		for key, p in table.clone(found) do
			if now - p.at < RECENT then
				table.insert(list, p)
			else
				found[key] = nil
			end
		end
		table.sort(list, function(a, b)
			return a.since < b.since
		end)
		for _, p in list do
			table.insert(out, p.text)
		end
		return out
	end

	-- news: history file, events for other parts -------------------------------------------------
	api.newsLog = {} -- the last 20: { at = os.time(), text }
	local known: any = nil -- what the file already says about this run
	local function history(run, what, lg)
		if not CFG.ReportHistory or not writefile then
			return
		end
		-- a file that is there but cannot be read is left alone, never replaced by a short one
		local text = isfile and isfile(FILE.history) and readfile(FILE.history) or ""
		if type(text) == "string" then
			local m = money()[1]
			put(FILE.history, Logic.repAppend(text, Logic.repHistoryLine(os.date("%Y-%m-%d %H:%M:%S"), runName(), run, what, m and m.name .. " " .. fmt(lg) or "-"), KEEP))
		end
	end
	local function milestones(last, snap)
		if not known then
			known = Logic.repKnown(take(FILE.history) or "", last.run)
			for name, v in last.marks do -- what is there at the start is no news
				if type(v) == "number" then
					known.best[name] = math.max(known.best[name] or 0, v)
				end
			end
		end
		local news = Logic.repNews(last, snap, known, order(), runName())
		if #news > 0 then
			grown.at = os.clock()
			local text = table.concat(news, " + ")
			table.insert(api.newsLog, { at = os.time(), text = text })
			if #api.newsLog > 20 then
				table.remove(api.newsLog, 1)
			end
			history(snap.run, text, peak)
		end
	end
	local noted = false -- the file says that the farm is running
	local function noteRun()
		local on = Farm.running == true
		if not CFG.Report then
			noted = false
			return
		elseif on == noted then
			return
		end
		noted = on
		local m, first = runMark(), money()[1]
		local v = m and mark(m) or 0
		history(type(v) == "number" and v or 0, on and "farm started" or "farm stopped", first and lgOf(first.path) or -math.huge)
	end
	local line: any = {}
	local function scan()
		local snap = snapshot()
		local last = line.last
		Logic.repTimeline(line, ran, snap, order())
		if last then
			guard(milestones, last, snap)
		end
	end

	-- requests -------------------------------------------------------------------------------
	local function playerNames()
		local names = {}
		for _, p in Players:GetPlayers() do
			table.insert(names, tostring(p.Name))
			table.insert(names, tostring(p.DisplayName or ""))
		end
		return names
	end
	local kinds: any = {} -- label -> counts
	local pending: any = {} -- requests waiting for their change
	local messages: any = { raw = {}, list = {}, n = 0 }
	local moveId = 0 -- counts everything that moves the character on purpose
	local function rule(name): any
		local r, allowed = (spec().requests or {})[name], Ctx.ALLOW[name] or {}
		r = type(r) == "string" and { change = r } or r or {}
		return r, allowed
	end
	local function watched(r, allowed, args): any -- what must change: from the table, else the proof of the ALLOW list
		if r.change ~= nil or allowed.proof == nil then
			return Logic.repWatch(r.change, args)
		end
		return { { how = "change", path = type(allowed.proof) == "string" and string.split(allowed.proof, "/") or allowed.proof } }
	end
	local function noteSend(name, ...)
		local args = table.pack(...)
		local r, allowed = rule(name)
		if r.moves then
			moveId += 1
		end
		local label = r.by and args[r.by] ~= nil and name .. " " .. tostring(args[r.by]) or tostring(name)
		local note: any = { key = name, label = label, args = args, at = os.clock(), run = ran, rule = r, judge = allowed.within or JUDGE }
		local k = kinds[label]
		if k and k.waiting >= WAITING then
			note.skip = true -- counted, not followed: nothing is read for it
			return note
		end
		note.watch = watched(r, allowed, args)
		for _, w in note.watch or {} do
			w.before = read(w)
		end
		local m = money()[1]
		note.cash = m and lgOf(m.path) or -math.huge
		if r.price then
			local ok, cost, path = pcall(r.price, ...)
			if ok and cost ~= nil then
				path = path or (m and m.path)
				note.cost, note.path = type(cost) == "number" and (cost > 0 and math.log10(cost) or -math.huge) or Ctx.lg(cost), path
				note.have = path and lgOf(path) or -math.huge
				note.money = type(path) == "table" and tostring(path[#path]) or tostring(path)
			end
		end
		local c, root = Ctx.character()
		note.pos = c and root.Position or nil
		return note
	end
	local function distance(note): (any, any)
		if not note.rule.at or not note.pos then
			return nil, nil
		end
		local ok, pos, name = pcall(note.rule.at, table.unpack(note.args, 1, note.args.n))
		if ok and pos then
			return (note.pos - pos).Magnitude, name or "place"
		end
		return nil, nil
	end
	local function drop(i) -- no answer within FORGET, or the same request was sent again
		local note = table.remove(pending, i)
		local k = kinds[note.label]
		k.waiting -= note.late and 0 or 1
		if note.late and note.dist then
			k.nearIgnored = math.min(k.nearIgnored or math.huge, note.dist)
		end
	end
	local function works(k, note, age)
		k.worked += 1
		k.sum += age
		k.max = math.max(k.max, age)
		k.row = 0
		found["ignored " .. note.label] = nil
	end
	local function fails(k, note)
		k.ignored += 1
		k.row += 1
		note.dist, note.name = distance(note)
		if k.row >= ROW then
			problem("ignored " .. note.label, ("%s was ignored %d times in a row%s"):format(note.label, k.row, note.said and ' ("' .. note.said .. '")' or ""))
		end
		table.insert(k.examples, note)
		if #k.examples > 3 then
			table.remove(k.examples, 1)
		end
	end
	local NOT_SENT = { refused = true, stopped = true, early = true, broken = true } -- the script itself kept it back, Ctx.stats counts those
	local function sent(note, answer, why)
		if not answer and NOT_SENT[why] then
			return
		end
		local judged = note.asked and not note.watch -- a RemoteFunction without a value to watch: its answer decides
		local k = kinds[note.label]
		if not k then
			k = { sent = 0, worked = 0, ignored = 0, late = 0, unseen = 0, row = 0, waiting = 0, sum = 0, max = 0, took = 0, free = 0, examples = {}, known = judged or note.watch ~= nil }
			kinds[note.label] = k
		end
		k.sent += 1
		if note.skip then
			k.unseen += 1
			return
		end
		if note.asked and (answer == nil or answer == false) then
			note.said = why ~= nil and Logic.repClean(why == "timeout" and "no answer" or tostring(why), playerNames()) or nil
		end
		if judged then
			if answer == false or (answer == nil and (why == "timeout" or why == "error")) then
				fails(k, note)
			else
				works(k, note, os.clock() - note.at)
			end
			return
		elseif not note.watch then
			return
		end
		note.id = note.label .. " " .. Logic.repPayload(note.args)
		for i = #pending, 1, -1 do
			if pending[i].late and pending[i].id == note.id then
				drop(i) -- a change from here on belongs to the new request
			end
		end
		k.waiting += 1
		table.insert(pending, note)
	end
	local function example(note)
		local out = { "at " .. Logic.clock(note.run) }
		local args = Logic.repPayload(note.args)
		if args ~= "" then
			table.insert(out, note.rule.secret and "(not shown)" or args)
		end
		if note.cash ~= -math.huge then
			table.insert(out, money()[1].name .. " " .. fmt(note.cash))
		end
		if note.cost then
			table.insert(out, ("cost %s of %s %s"):format(fmt(note.cost), fmt(note.have), note.money))
		end
		if note.dist then
			table.insert(out, ("%.0f studs from the %s"):format(note.dist, note.name))
		elseif note.pos then
			table.insert(out, ("standing at %.0f, %.0f, %.0f"):format(note.pos.X, note.pos.Y, note.pos.Z))
		end
		if note.said then
			table.insert(out, 'server: "' .. note.said .. '"')
		end
		if note.lateBy then
			table.insert(out, ("changed after %.1f s"):format(note.lateBy))
		end
		return table.concat(out, " | ")
	end
	local function judge()
		local now = os.clock()
		for i = #pending, 1, -1 do
			local note = pending[i]
			local k, age, changed = kinds[note.label], now - note.at, false
			for _, w in note.watch do
				changed = changed or guard(function()
					local v = read(w)
					if (w.how == "up" and v < w.before) or (w.how == "down" and v > w.before) then
						w.before = v -- something else moved it the other way, a purchase while clicking: count from there
					end
					return Logic.repChanged(w, w.before, v)
				end) == true
			end
			if changed then
				if note.late then
					k.late += 1
					k.ignored -= 1
					k.row = 0
					note.lateBy = age
					found["ignored " .. note.label] = nil
				else
					works(k, note, age)
				end
				if note.cost and note.path then
					local took = Logic.repCharged(note.have, lgOf(note.path), note.cost)
					k.took += took == "yes" and 1 or 0
					k.free += took == "no" and 1 or 0
				end
				local d = distance(note)
				k.farWorked = d and math.max(k.farWorked or 0, d) or k.farWorked
				k.waiting -= note.late and 0 or 1
				table.remove(pending, i)
			elseif age >= math.max(FORGET, note.judge * 2) then
				drop(i)
			elseif age >= note.judge and not note.late then
				note.late = true
				k.waiting -= 1
				fails(k, note)
			end
		end
	end
	-- the game's popups say why something was refused. Only stored here (this can run in the game's own thread), names are removed in the loop
	function api.heard(text)
		if CFG.Report and Farm.running and text ~= nil and #messages.raw < 20 then
			table.insert(messages.raw, { text = tostring(text), at = os.clock() })
		end
	end
	local function readMessages()
		if #messages.raw == 0 then
			return
		end
		local names = playerNames()
		local raw = messages.raw
		messages.raw = {}
		for _, m in raw do
			local text = Logic.repClean(m.text, names)
			if messages.list[text] then
				messages.list[text] += 1
			elseif messages.n < 30 then
				messages.n += 1
				messages.list[text] = 1
			end
			local waiting = {}
			for _, note in pending do
				if m.at >= note.at and m.at - note.at < note.judge then
					table.insert(waiting, note)
				end
			end
			local note = Logic.repAddressee(text, waiting, spec().words or {})
			if note then
				note.said = text
			end
		end
	end

	-- spots: places where standing gives something ---------------------------------------------
	-- { name, at = () -> Vector3, radius = 10, gives = path, count = the value is a plain counter, ready = () -> could it work now,
	--   patience = s without a gain until it is a problem (20) }
	local spots: any = {} -- name -> counts
	local function leave(p, now)
		local s = p.open
		p.time += now - s.t0
		if s.gains == 0 and s.readyAt and now - s.readyAt >= 3 then
			p.silent += 1
		end
		p.open, p.last = nil, s.value
	end
	local function leaveAll()
		for _, p in spots do
			if p.open then
				leave(p, os.clock())
			end
		end
	end
	local setOut: any = {} -- spot -> its value when the running goTo began: a pad can give before goTo is back
	local function worth(spot): number
		local v = val(spot.gives)
		return type(v) == "number" and v or type(v) == "boolean" and (v and 1 or 0) or lgOf(spot.gives)
	end
	local function stand(p, spot, now)
		local s, value = p.open, worth(spot)
		if not s then
			local first = setOut[spot.name] or value
			s = { t0 = now, value = first, gains = 0, gainAt = now, readyAt = nil, idle = 0, seen = now }
			p.open = s
			p.stays += 1
			p.alone += p.last ~= nil and first > p.last and 1 or 0 -- it also rises while nobody stands here
		end
		local ready = spot.ready == nil or guard(spot.ready) == true
		s.readyAt = ready and (s.readyAt or now) or nil
		if value > s.value then
			local step = spot.count and value - s.value or 1
			p.gains += 1
			p.sum += step
			s.gains += 1
			if s.gains == 1 then
				p.waits += 1
				p.waitSum += now - s.t0
				p.waitMax = math.max(p.waitMax, now - s.t0)
			else
				p.activeTime += now - s.gainAt
				p.activeN += step
				if s.gains == 2 then
					p.yes += 1
					p.no -= s.saidNo and 1 or 0
				end
			end
			s.gainAt, s.idle = now, 0
			found["spot " .. spot.name] = nil
		elseif ready and s.gains == 1 then
			s.idle += now - s.seen
			if s.idle >= IDLE and not s.saidNo then
				s.saidNo = true
				p.no += 1
			end
		end
		if now - s.gainAt >= (spot.patience or 20) then
			problem("spot " .. spot.name, ("standing at %s for %s without getting anything"):format(spot.name, Logic.clock(now - s.gainAt)))
		end
		s.value, s.seen = value, now -- also downwards: a reset takes it away
	end
	local function look()
		local now = os.clock()
		local c, root = Ctx.character()
		local pos = c and root.Position
		for _, spot in spec().spots or {} do
			local at = pos and guard(spot.at)
			local p = spots[spot.name]
			if at and (pos - at).Magnitude <= (spot.radius or 10) then
				if not p then
					p = { count = spot.count, stays = 0, time = 0, gains = 0, sum = 0, activeTime = 0, activeN = 0, waits = 0, waitSum = 0, waitMax = 0, silent = 0, yes = 0, no = 0, alone = 0 }
					spots[spot.name] = p
				end
				guard(stand, p, spot, now)
			elseif p and p.open then
				leave(p, now)
			end
		end
	end

	-- movement -------------------------------------------------------------------------------
	local trips: any = {} -- mode -> counts
	local tripNotes = {}
	local check: any = nil -- the last goTo, looked at again after 1 s
	local function flat(a, b)
		return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
	end
	local function pulled(t, when, dist)
		table.insert(tripNotes, ("  %s at %s: trip of %.0f studs to %.0f, %.0f, %.0f, %s %.0f studs off"):format(t.mode, Logic.clock(t.run), t.trip, t.feet.X, t.feet.Y, t.feet.Z, when, dist))
		if #tripNotes > 3 then
			table.remove(tripNotes, 1)
		end
	end
	local function goStart(feet)
		moveId += 1
		local c, root = Ctx.character()
		if not c or root.Anchored then
			return nil
		end
		leaveAll()
		setOut = {}
		for _, spot in spec().spots or {} do
			setOut[spot.name] = worth(spot)
		end
		return { feet = feet, trip = flat(root.Position, feet), mode = api.moveMode and tostring(api.moveMode()) or "Teleport", run = ran, char = c, id = moveId }
	end
	local function goEnd(t)
		local c, root = Ctx.character()
		if c ~= t.char or t.id ~= moveId then
			return
		end
		local s = trips[t.mode] or { n = 0, atOnce = 0, later = 0, held = 0, longest = 0 }
		trips[t.mode] = s
		s.n += 1
		local off = flat(root.Position, t.feet)
		if off > OFF then
			s.atOnce += 1
			pulled(t, "ended", off)
		else
			t.at = os.clock()
			check = t
		end
		look()
		setOut = {}
	end
	local function checkTrip()
		local t = check
		if not t or os.clock() - t.at < 1 then
			return
		end
		check = nil
		local c, root = Ctx.character()
		if c ~= t.char or t.id ~= moveId then
			return -- moved on or died
		end
		local s, off = trips[t.mode], flat(root.Position, t.feet)
		if off > OFF then
			s.later += 1
			pulled(t, "1 s later", off)
		else
			s.held += 1
			s.longest = math.max(s.longest, t.trip)
		end
	end

	-- wrappers: same arguments, same results. Other parts must call Ctx.fire(...) through the table, a copy in a local is not seen here
	local function pass(after, note, ...)
		if note ~= nil then
			guard(after, note, ...)
		end
		return ...
	end
	local function wrap(name, before, after)
		local old = api[name]
		if type(old) ~= "function" then
			return
		end
		api[name] = function(...)
			local note = nil
			if CFG.Report then
				note = guard(before, ...)
			end
			return pass(after, note, old(...))
		end
	end
	wrap("fire", noteSend, sent)
	wrap("ask", function(...)
		local note = noteSend(...)
		note.asked = true
		return note
	end, sent)
	wrap("goTo", goStart, goEnd)
	wrap("nudge", function()
		return true
	end, function() -- it ends with a jump back that is not a goTo
		moveId += 1
		leaveAll()
		look()
	end)
	do -- jobs and tickers that throw: Ctx.try rests them longer and longer and logs once in 10 minutes, so the count is only known here
		local try = api.try
		local faults: any = {}
		if type(try) == "function" then
			api.try = function(name, fn, ...)
				return try(name, function(...)
					local r = table.pack(pcall(fn, ...))
					if not r[1] then
						faults[name] = (faults[name] or 0) + 1
						guard(problem, "job " .. tostring(name), ("%s failed %d times: %s"):format(tostring(name), faults[name], string.sub(tostring(r[2]), 1, 140)), true)
						error(r[2], 0)
					end
					return table.unpack(r, 2, r.n)
				end, ...)
			end
		end
	end

	-- self-diagnosis ---------------------------------------------------------------------------
	local freeAt, bodyAt = os.clock(), os.clock() -- when the farm was last between two jobs, when there was last a character
	local function diagnose()
		local now = os.clock()
		if Ctx.character() then
			bodyAt = now
		elseif now - bodyAt > 30 then
			problem("body", "no character for " .. Logic.clock(now - bodyAt))
		end
		if now - freeAt > 120 then
			problem("stuck", ("the job %s has been busy for %s"):format(tostring(Farm.job), Logic.clock(now - freeAt)))
		else
			found.stuck = nil
		end
		if money()[1] == nil then
			grown.at = now
		elseif now - grown.at >= (spec().quiet or 600) then
			problem("quiet", "nothing grew for " .. Logic.clock(now - grown.at))
		else
			found.quiet = nil
		end
	end

	-- status file --------------------------------------------------------------------------------
	local function requestText()
		if not CFG.Report then
			return "off"
		end
		local all, worked, ignored, late, unseen = 0, 0, 0, 0, 0
		for _, k in kinds do
			all += k.sent
			worked += k.worked
			ignored += k.ignored
			late += k.late
			unseen += k.known and k.unseen or k.sent
		end
		return ("%d sent, %d worked, %d ignored"):format(all, worked, ignored) .. (late > 0 and (", %d answered late"):format(late) or "") .. (unseen > 0 and (", %d only counted"):format(unseen) or "")
	end
	Ctx.row("Requests", requestText)
	-- Ctx.goal() -> text, or text, the amount it needs, the path of the money: then the time left is worked out here.
	-- A table { text or label, need or req, path, eta } is fine too
	function api.goalText(): string?
		local fn = api.goal
		if type(fn) ~= "function" then
			return nil
		end
		local ok, text, need, path = pcall(fn)
		if ok and type(text) == "table" then
			local g = text
			text, need, path = g.text or g.label, g.need or g.req, g.path
			if type(g.eta) == "number" and text then
				return tostring(text) .. ", about " .. Logic.clock(g.eta)
			end
		end
		if not ok or type(text) ~= "string" or text == "" then
			return nil
		end
		local m = money()[1]
		if type(need) == "number" or type(need) == "string" then
			local want = type(path) == "table" and table.concat(path, "/") or path
			for _, x in money() do
				m = want == (type(x.path) == "table" and table.concat(x.path, "/") or x.path) and x or m
			end
			if m then
				local lg = if type(need) == "string" then Ctx.lg(need) elseif need > 0 then math.log10(need) else -math.huge
				local left = Logic.repLeft(lgOf(m.path), lg, pace(m.name))
				text ..= left == 0 and ", ready" or left and ", about " .. Logic.clock(left) or ", time unknown"
			end
		end
		return text
	end
	function api.statusText(): string -- also for the clipboard
		local since = Farm.running and ", running for " .. Logic.clock(os.clock() - (tonumber(Farm.started) or loaded)) or ", NOT running"
		local out = {
			("%s autofarm v%s, written %s%s"):format(tostring(GAME.name), VERSION, os.date("%Y-%m-%d %H:%M:%S"), since),
			"phase: " .. tostring(Farm.phase),
			"job: " .. tostring(Farm.job),
		}
		local have = {} -- a part that shows such a line itself knows it better
		for _, r in Ctx.rows do
			have[r.label] = true
		end
		for _, m in money() do
			if not have[m.name] then
				table.insert(out, ("%s: %s, %s"):format(m.name, fmt(lgOf(m.path)), Logic.repPaceText(pace(m.name))))
			end
		end
		local goal = not have.Goal and guard(api.goalText)
		if goal then
			table.insert(out, "Goal: " .. goal)
		end
		local function add(label, fn)
			local ok, v = pcall(fn)
			if not ok or v ~= nil then
				table.insert(out, string.sub((label and label .. ": " or "") .. (ok and tostring(v) or "error"), 1, 400))
			end
		end
		for _, r in Ctx.rows do
			add(r.label, r.fn)
		end
		for _, l in api.statusLines or {} do
			if type(l) == "function" then
				add(nil, l)
			elseif type(l) == "table" then
				add(l[1] or l.label, l[2] or l.fn)
			end
		end
		local last = api.newsLog[#api.newsLog]
		if last then
			table.insert(out, "Last news: " .. os.date("%H:%M:%S ", last.at) .. last.text)
		end
		local wrong, refused = {}, {}
		if Ctx.stats.errors > 0 then
			table.insert(wrong, "errors: " .. Ctx.stats.errors)
		end
		for _, text in api.problems() do
			table.insert(wrong, text)
		end
		for name, n in Ctx.stats.refused do
			table.insert(refused, name .. " refused " .. tostring(n) .. "x")
		end
		table.sort(refused)
		table.move(refused, 1, #refused, #wrong + 1, wrong)
		if api.off and #api.off > 0 then
			table.insert(wrong, "switched off: " .. table.concat(api.off, ", "))
		end
		if own.errors > 0 then
			table.insert(wrong, ("errors in the report itself: %d (%s)"):format(own.errors, own.last))
		end
		local calls = {}
		for name, n in Ctx.stats.sent do
			local no = Ctx.stats.ignored[name]
			table.insert(calls, name .. " " .. n .. (no and (" (%d ignored)"):format(no) or ""))
		end
		table.sort(calls)
		table.insert(out, "Calls: " .. (#calls > 0 and table.concat(calls, ", ") or "none"))
		table.insert(out, "Problems: " .. (#wrong > 0 and table.concat(wrong, ", ") or "none"))
		table.insert(out, "")
		for i = math.max(1, #Ctx.LOG - 39), #Ctx.LOG do
			table.insert(out, string.sub(Ctx.LOG[i], 1, 400))
		end
		table.insert(out, END)
		return table.concat(out, "\n")
	end
	local function saveStatus()
		if CFG.StatusFile and writefile then
			keepOld(FILE.status, FILE.statusOld)
			put(FILE.status, api.statusText())
		end
	end

	-- report file --------------------------------------------------------------------------------
	local function kindLines()
		local names, out, ex = {}, {}, {}
		for name in kinds do
			table.insert(names, name)
		end
		table.sort(names, function(a, b)
			if kinds[a].ignored ~= kinds[b].ignored then
				return kinds[a].ignored > kinds[b].ignored
			end
			return a < b
		end)
		for _, name in names do
			local k = kinds[name]
			local text = k.known and ("  %s: sent %d, worked %d, ignored %d"):format(name, k.sent, k.worked, k.ignored) or ("  %s: sent %d, no value to watch"):format(name, k.sent)
			if k.unseen > 0 and k.known then
				text ..= (", only counted %d"):format(k.unseen)
			end
			if k.late > 0 then
				text ..= (", answered late %d"):format(k.late)
			end
			if k.worked > 0 then
				text ..= (", answer after %.1f s, slowest %.1f s"):format(k.sum / k.worked, k.max)
			end
			if k.took + k.free > 0 then
				text ..= (", took its price %d of %d times"):format(k.took, k.took + k.free)
			end
			if k.farWorked then
				text ..= (", worked up to %.0f studs away"):format(k.farWorked)
			end
			if k.nearIgnored then
				text ..= (", ignored from %.0f studs"):format(k.nearIgnored)
			end
			table.insert(out, text)
			for _, note in k.examples do
				table.insert(ex, "  " .. name .. " " .. example(note))
			end
		end
		return out, ex
	end
	local function spotLines()
		local names, out = {}, {}
		for name in spots do
			table.insert(names, name)
		end
		table.sort(names)
		for _, name in names do
			local p = spots[name]
			local text = ("  %s: %d stays, %s, %d gains"):format(name, p.stays, Logic.clock(p.time + (p.open and os.clock() - p.open.t0 or 0)), p.gains)
			if p.count then
				text ..= (", %d in all"):format(p.sum)
			end
			if p.activeTime > 0 then
				text ..= (", %.2f per s while it worked"):format(p.activeN / p.activeTime)
			end
			if p.waits > 0 then
				text ..= (", first after %.1f s (slowest %.1f s)"):format(p.waitSum / p.waits, p.waitMax)
			end
			text ..= ", repeats while standing: " .. Logic.repRepeats(p.yes, p.no)
			if p.silent > 0 then
				text ..= (", nothing in %d stays of 3 s or more"):format(p.silent)
			end
			if p.alone > 0 then
				text ..= (", rose %d times while nobody stood there"):format(p.alone)
			end
			table.insert(out, text)
		end
		return out
	end
	function api.reportText(): string
		local out = {}
		local function part(title, lines, max)
			table.insert(out, "")
			table.insert(out, "== " .. title)
			for _, l in #lines > 0 and Logic.repTake(lines, max) or { "  nothing yet" } do
				table.insert(out, string.sub(l, 1, 400))
			end
		end
		table.insert(out, ("%s run report, script v%s"):format(tostring(GAME.name), VERSION))
		table.insert(out, ("written %s, place %s, game version %s"):format(os.date("%Y-%m-%d %H:%M:%S"), tostring(game.PlaceId), tostring(guard(function()
			return game.PlaceVersion
		end))))
		table.insert(out, ("ran %s of %s since it was loaded at %s, older milestones: %s"):format(Logic.clock(ran), Logic.clock(os.clock() - loaded), loadedAt, FILE.history))
		local now = {}
		for _, m in marks() do
			local v = mark(m)
			if type(v) == "number" then
				table.insert(now, m.name .. " " .. v)
			end
		end
		for _, m in money() do
			table.insert(now, m.name .. " " .. fmt(lgOf(m.path)))
		end
		table.insert(out, "now: " .. (#now > 0 and table.concat(now, ", ") or "nothing to show, Ctx.REPORT is not filled in"))
		if own.errors > 0 then
			table.insert(out, ("errors in this report %d, last: %s"):format(own.errors, own.last))
		end

		-- the limits below add up to less than 200 lines with the headings
		local faults = {}
		for _, text in api.problems() do
			table.insert(faults, "  " .. text)
		end
		part("Problems", faults, 12)
		part("Milestones (time the farm was running)", #marks() > 0 and Logic.repTimelineText(line, order(), runName(), WIDTH) or { "  Ctx.REPORT.marks is not filled in" }, 50)
		local list, examples = kindLines()
		part(("Requests: %s (worked = a change within %d s)"):format(requestText(), JUDGE), list, 42)
		part("Ignored or late requests, last examples", examples, 36)
		part("Spots", spotLines(), 16)
		local go = {}
		for name, s in trips do
			table.insert(go, ("  %s: %d trips, %d ended more than %d studs off, %d were pulled back within 1 s, %d held (longest %.0f studs), %d not checked, moved on first"):format(name, s.n, s.atOnce, OFF, s.later, s.held, s.longest, s.n - s.atOnce - s.later - s.held))
		end
		table.sort(go)
		for _, l in tripNotes do
			table.insert(go, l)
		end
		part("Movement", go, 9)
		local said = {}
		for text, n in messages.list do
			table.insert(said, ("  %dx %s"):format(n, text))
		end
		table.sort(said)
		part("Messages the server showed", said, 10)
		table.insert(out, END)
		return table.concat(out, "\n")
	end
	local function saveReport()
		if writefile and CFG.Report and ran > 0 then
			keepOld(FILE.report, FILE.reportOld)
			return put(FILE.report, api.reportText())
		end
		return false
	end

	-- state recording for the simulator ------------------------------------------------------------
	-- Keys are the paths of Ctx.val, so the simulator can set them one by one. _written = server time: every timer in the recording counts against it
	local function source()
		local record = spec().record
		if type(record) == "function" then
			return record()
		end
		local out, paths = {}, record or {}
		if not record then -- nothing said: what this file watches anyway
			paths = {}
			for _, list in { money(), marks() } do
				for _, m in list do
					table.insert(paths, m.path)
				end
			end
			for _, r in spec().requests or {} do
				for _, w in Logic.repWatch(type(r) == "table" and r.change or r, {}) or {} do
					if not table.find(w.path, "nil") then -- a path with an argument in it
						table.insert(paths, w.path)
					end
				end
			end
		end
		for _, path in paths do
			out[type(path) == "table" and table.concat(path, "/") or path] = val(path)
		end
		return out
	end
	local lastState: string? = nil
	function api.recordState(): number? -- how many values were written, nil = it did not work
		if not writefile then
			return nil
		end
		local values, n = Logic.repFlat(source(), spec().plain)
		values._written = math.floor(api.srvNow and api.srvNow() or os.time())
		local text = HttpService:JSONEncode(values)
		if lastState then
			put(FILE.stateOld, lastState)
		end
		lastState = text
		return put(FILE.state, text) and n or nil
	end
	if CFG.StateFile then -- the recorder of the autostart file (live/state_tail.luau) writes the same file with raw names: it stops when this is not its own token
		genv.ScriptFarmRecorder = own
	end

	-- buttons ----------------------------------------------------------------------------------------
	local function button(order, title, hint, fn)
		Ctx.option({ tab = "Farming", section = "Files", kind = "button", title = title, hint = hint, order = order, fn = function()
			local tone: any = nil
			local said = guard(function()
				local answer, kind = fn()
				tone = kind
				return answer
			end)
			return said or "That did not work", said and tone or "warn"
		end })
	end
	button(5, "Save report now", "Otherwise it is saved once a minute", function()
		if not CFG.Report then
			return "The run report is switched off"
		elseif ran <= 0 then
			return "Nothing to report yet, press START first"
		elseif not saveReport() then
			return "Files cannot be written here"
		end
		return "Saved as " .. FILE.report, "good"
	end)
	button(6, "Copy report", "To paste it into a chat or a text file", function()
		local copy = setclipboard or toclipboard
		if not CFG.Report then
			return "The run report is switched off"
		elseif not copy then
			return "Copying does not work here"
		end
		copy(api.reportText())
		return "Copied", "good"
	end)
	button(7, "Save state now", "Your game values, a start for the simulator", function()
		local n = api.recordState()
		if not n then
			return "Files cannot be written here"
		end
		return ("%d values saved as %s"):format(n, FILE.state), "good"
	end)

	-- loop ---------------------------------------------------------------------------------------------
	local lastTick = os.clock()
	local due: any = { scan = 0, look = 0, money = 0, diagnose = 0, report = 60, ask = lastTick + 10, status = lastTick + 10, state = lastTick + 40 }
	local function every(name, seconds, fn)
		if os.clock() >= due[name] then
			due[name] = os.clock() + seconds
			guard(fn)
		end
	end
	local function askedFor() -- a wish from outside
		local text = take(FILE.ask)
		if not text or not string.find(text, "%a") then
			return
		end
		put(FILE.ask, "")
		if string.find(text, "state", 1, true) then
			api.recordState()
		end
		if string.find(text, "report", 1, true) then
			saveReport()
		end
		if string.find(text, "status", 1, true) then
			saveStatus()
		end
	end
	local function tick()
		local now = os.clock()
		local dt = math.min(now - lastTick, 1)
		lastTick = now
		if not api.busy then
			freeAt = now
		end
		if CFG.Report then
			guard(judge) -- first: a request that worked is no longer waiting when the messages look for theirs
			guard(readMessages)
		end
		guard(noteRun)
		every("money", 5, sampleMoney)
		every("ask", 10, askedFor)
		every("status", 10, saveStatus)
		if CFG.StateFile then
			every("state", 300, api.recordState)
		end
		if not Farm.running then
			check, bodyAt, grown.at = nil, now, now
		end
		if not Farm.running or not CFG.Report then
			leaveAll()
			return
		end
		ran += dt
		local first = money()[1]
		local cash = first and lgOf(first.path) or -math.huge
		if cash >= peak or now - peakAt > 3 then
			peak, peakAt = cash, now
		end
		every("scan", 1, scan)
		guard(checkTrip)
		every("look", 0.5, look)
		every("diagnose", 2, diagnose)
		if ran >= due.report then
			due.report = ran + 60
			guard(saveReport)
		end
	end
	task.spawn(function()
		while Farm.alive do
			task.wait(0.25)
			guard(tick)
		end
	end)

	local farm: any = Farm
	local stop, over = farm.stop, false
	farm.stop = function(...)
		if not over then
			over = true
			guard(leaveAll)
			guard(saveReport)
			farm.running = false
			farm.phase = "the script was unloaded"
			guard(noteRun)
			guard(saveStatus) -- or the last text says "running" for ever
		end
		return stop(...)
	end
end
end)

-- ==================== 91_player.luau ====================
Ctx.part("91_player", function()
-- Tabs Teleports (go to the places of the game) and Player (speed, jump, flying, camera). Client side only, everything is off by default.
-- The game fills the list in 05_game, Ctx.PLACES = { { title = "Spawn", at = position }, { title = "Shop pad", pad = "Shop" } }, or later with
-- Ctx.place({ ... }). Fields: title, and at = Vector3 on or above the floor or function() -> Vector3, nil while that part of the map is not there,
-- or pad = id for Ctx.pad: you land beside it, because standing on a pad can already use it (a reset). { "Spawn", position } works too.
-- Optional: card = title of its card, lock = function() -> what is missing or nil, exact = true: at is where the feet go, no search for the floor,
-- far = function(fire) -> boolean: the game's own teleport for a place whose part of the map is not loaded; fire is Ctx.fire while the farm rests
do
	local FAR = 400 -- studs. Direct moves held up to 438 live. Further away the floor may not be loaded: place.far first
	local api = Ctx :: any
	local over = false -- the script was stopped: nothing may be switched on again
	local function say(what, kind): any -- a notification, or the text itself for a panel without them
		local H = api.Hub
		if H and H.notify then
			(H.answer or H.notify)(what, kind or "info")
			return nil
		end
		return what
	end
	local function flat(a, b)
		return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
	end
	local function standing(root, hum): number -- from the feet to the middle of the root part
		return hum.RigType == Enum.HumanoidRigType.R15 and hum.HipHeight + root.Size.Y / 2 or 3
	end
	local function notNow(): string? -- Ctx.inRun is set by the section that starts runs, rounds or raids
		local ok, busy = pcall(Ctx.inRun)
		return ok and busy and "You are in a run. Leaving now would end it" or nil
	end

	-- moving ---------------------------------------------------------------------------------------------------
	local moving = false -- a trip is on its way: a frozen character has to let go for it
	local frozen: any = nil -- the root part we anchored
	local frame: any = function() end -- below: brings fly, walls and freeze in line with the switches
	local function hop(feet): boolean
		local c, root, hum = Ctx.character()
		if not c or root.Anchored then -- anchored by the game, a scene of its own
			return false
		end
		local ride = api.rideOf and api.rideOf(hum) or nil -- the player's own car, when they sit at its wheel
		if Ctx.carry and (root.Position - feet).Magnitude > Ctx.FAR then
			ride = nil -- the game's own teleport takes the player only
			if hum.SeatPart then
				hum.Sit = false
				task.wait(0.3)
			end
			Ctx.carry(feet)
			c, root, hum = Ctx.character()
			if not c or over then
				return false
			end
		end
		if ride then
			local up = Vector3.new(0, 4, 0)
			for _ = 1, 50 do
				local at = ride:GetPivot()
				local way = feet + up - at.Position
				local last = way.Magnitude <= FAR
				root.AssemblyLinearVelocity = Vector3.zero -- seat, car and driver are one body
				root.AssemblyAngularVelocity = Vector3.zero
				local _, turn = at:ToOrientation()
				ride:PivotTo(CFrame.new(last and feet + up or at.Position + way.Unit * FAR) * CFrame.Angles(0, turn, 0))
				task.wait(last and 0.3 or 0.12)
				if last or over or not root.Parent or not ride.Parent then
					break
				end
			end
			local c2, now = Ctx.character()
			return c2 ~= nil and flat(now.Position, feet) < 25
		end
		if Ctx.carry then
			local function going()
				return not over
			end
			local up, turn = Vector3.new(0, standing(root, hum), 0), root.CFrame.Rotation
			if not Ctx.settle(root, CFrame.new(feet + up) * turn, going) then
				return false
			end
			return flat(root.Position, feet) < 12
		end
		local from, target = root.Position, feet + Vector3.new(0, standing(root, hum), 0)
		for _ = 1, 50 do -- longer jumps in one piece are not verified live
			local way = target - root.Position
			local last = way.Magnitude <= FAR
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			root.CFrame = CFrame.new(last and target or root.Position + way.Unit * FAR) * root.CFrame.Rotation
			task.wait(last and 0.3 or 0.12)
			if last or over or not root.Parent then
				break
			end
		end
		local c2, now = Ctx.character()
		return c2 ~= nil and (flat(now.Position, feet) < 12 or flat(now.Position, feet) < flat(now.Position, from))
	end
	-- Ctx.fire is closed while the farm stands still, and this click comes from the player. No wait in between, so no job sees it
	local function fireNow(...): any
		local was = Farm.running
		Farm.running = true
		local ok, sent = pcall(Ctx.fire, ...)
		Farm.running = was
		return ok and sent
	end
	local function near(feet): boolean
		local c, root = Ctx.character()
		return c ~= nil and (root.Position - feet).Magnitude <= FAR
	end
	local function feetOf(p): any -- where to stand, or nil while that part of the map is not there
		if p.pad ~= nil then
			local pad = Ctx.pad(p.pad)
			return pad and Ctx.ground((pad.CFrame * CFrame.new(0, 0, pad.Size.Z / 2 + 4)).Position) or nil
		end
		local at = p.at
		if type(at) == "function" then
			local ok, v = pcall(at)
			at = ok and v or nil
		end
		return at and (p.exact and at or Ctx.ground(at)) or nil
	end
	local function goPlace(p): boolean
		local feet = feetOf(p)
		if feet and near(feet) then
			return hop(feet)
		elseif p.far then
			if p.far(fireNow) == false then
				return false
			end
		elseif not feet then
			return false
		end
		Ctx.waitFor(function() -- that part of the map loads now
			feet = feetOf(p)
			return feet ~= nil and (near(feet) or not p.far)
		end, 4, 0.2)
		return feet ~= nil and hop(feet)
	end

	-- a click sends the farm on a break, so that it does not take the character back at once ------------------------
	local stay: any = nil -- { title, at, since = Farm.started, stopped = CFG.StoppedAt }
	local function goOn(since)
		stay = nil
		if Farm.alive and not over then
			Ctx.setRunning(true)
			Farm.started = since -- the break does not restart the clock of the run
		end
	end
	local function left(s): number
		return math.max(0, s.at + CFG.TpStay - os.clock())
	end
	local function watch(mine)
		task.spawn(function()
			while Farm.alive and stay == mine do
				if Farm.running then -- START was pressed
					stay = nil
					Farm.started = mine.since
				elseif CFG.StoppedAt ~= mine.stopped then -- START and then STOP: it stays stopped
					stay = nil
				elseif left(mine) <= 0 then
					goOn(mine.since)
				else
					task.wait(0.2)
				end
			end
		end)
	end
	function api.stayLeft(): (number?, string?) -- seconds until the farm goes on and where the player is, or nil
		if stay then
			return left(stay), stay.title
		end
		return nil, nil
	end
	function api.stayEnd(on) -- true = the farm goes on now, false = it stays stopped
		local s = stay
		if not s then
			return
		elseif on then
			goOn(s.since)
		else
			stay = nil
			CFG.StoppedAt = os.time()
			Farm.phase = "stopped"
			Ctx.saveSettings()
		end
	end
	local function trip(title, go): (boolean, string) -- arrived, message
		local why = notNow()
		if moving then
			return false, "Still on the way"
		elseif over or not Farm.alive then
			return false, "The script was stopped"
		elseif why then
			return false, why
		elseif not Ctx.character() then
			return false, "Wait until your character is back"
		end
		moving = true
		local before = stay
		local was, since, stopped = Farm.running or before ~= nil, before and before.since or Farm.started, CFG.StoppedAt
		stay = nil
		if Farm.running then
			Ctx.setRunning(false)
			Farm.phase = "on a break for a teleport"
			Ctx.waitFor(function() -- the job that is on its way gives up as soon as it sees the break
				return not Ctx.busy
			end, 5)
		end
		frame()
		local ok, there = pcall(go)
		moving = false
		if not ok then
			Ctx.log("teleport to " .. title .. " error: " .. tostring(there))
			there = false
		end
		if over then
			return false, "The script was stopped"
		end
		local rest = ""
		if was and not Farm.running and CFG.StoppedAt == stopped then
			if there and CFG.TpStay > 0 then
				stay = { title = title, at = os.clock(), since = since, stopped = stopped }
				Farm.phase = "on a break: you are at " .. title -- 99_main leaves a phase that begins like this alone
				watch(stay)
				rest = ". The farm goes on in " .. Logic.placeWait(CFG.TpStay)
			else
				goOn(since)
			end
		end
		frame()
		if not there then
			return false, "Could not get to " .. title .. ". Try again in a moment"
		end
		return true, "You are at " .. title .. rest
	end
	local function visit(title, go): any
		local ok, text = trip(title, go)
		return say(text, ok and "good" or "warn")
	end
	function api.visitPoint(title, feet): any -- for other sections: any point of the map, for example next to a player
		return visit(title, function()
			return hop(feet)
		end)
	end

	function api.quietTrip(title, feet): (boolean, string) -- the same without a message: for a button that says more itself. feet nil = no such place
		return trip(title, function()
			return feet ~= nil and hop(feet)
		end)
	end

	local T = "Teleports"
	Ctx.option({ tab = T, section = "Right now", kind = "info", title = "Farm", order = 1, fn = function()
		local rest, where = api.stayLeft()
		return moving and "on the way" or rest and ("at %s, goes on in %s"):format(tostring(where), Logic.placeWait(rest)) or Farm.running and "running" or "stopped"
	end })
	Ctx.option({ tab = T, section = "Right now", kind = "button", title = "Continue now", hint = "Ends the break after a teleport", order = 2, fn = function()
		if not stay then
			return say("There is no break right now", "info")
		end
		api.stayEnd(true)
		return say("The farm goes on", "good")
	end })
	Ctx.option({ tab = T, section = "Right now", kind = "button", title = "Stay stopped", hint = "The farm waits until you press START", order = 3, fn = function()
		if not stay then
			return say("There is no break right now", "info")
		end
		api.stayEnd(false)
		return say("The farm stays stopped", "good")
	end })
	Ctx.option({ tab = T, section = "Right now", kind = "slider", key = "TpStay", default = 60, min = 0, max = 300, step = 5, unit = "s", order = 4,
		title = "Stay there for", hint = "The farm waits this long, then it goes on by itself" })
	Ctx.option({ tab = T, section = "Right now", kind = "toggle", key = "ClickTp", default = false, order = 5,
		title = "Click teleport", hint = "Left Ctrl + click on the ground brings you there", changed = function()
			api.playerApply()
		end })

	-- every place is one button, so the panel and its search know it. Ctx.goPlace(id) goes there
	local byId: any = {}
	function api.goPlace(id): any
		local p = byId[id]
		if not p then
			return nil
		end
		local ok, why = pcall(p.lock or function() end)
		if ok and type(why) == "string" then
			return say(p.title .. " is locked. " .. why, "warn")
		end
		return visit(p.title, function()
			return goPlace(p)
		end)
	end
	local function add(raw)
		local p, wrong = Logic.placeRead(raw)
		if not p then
			Ctx.log("a place is left out: " .. tostring(wrong))
		elseif not byId[p.id] then
			byId[p.id] = p
			Ctx.option({ tab = T, section = p.card, kind = "button", title = p.title, fn = function()
				return api.goPlace(p.id)
			end })
		end
	end
	for _, p in api.PLACES or {} do
		add(p)
	end
	api.place = add -- for a part that loads later or finds its places while playing

	Ctx.setting("MyPlace", "")
	Ctx.option({ tab = T, section = "My place", kind = "button", title = "Save this place", hint = "Remembers where you stand now", fn = function()
		local c, root, hum = Ctx.character()
		if not c then
			return say("Wait until your character is back", "warn")
		end
		Ctx.set("MyPlace", Logic.spotText(root.Position.X, root.Position.Y - standing(root, hum), root.Position.Z))
		return say("Saved. Go back to it whenever you like", "good")
	end })
	Ctx.option({ tab = T, section = "My place", kind = "button", title = "Go back to it", hint = "Brings you to the place you saved", fn = function()
		local x, y, z = Logic.spotRead(CFG.MyPlace)
		if not x then
			return say("Save a place first", "warn")
		end
		return visit("your place", function()
			return hop(Vector3.new(x, y, z)) -- the exact height: a look for the floor from above would find a roof
		end)
	end })

	-- Player: values the game owns ------------------------------------------------------------------------------------
	-- The game writes these too: speed boosts, sprinting, windows that move the field of view. So a value is only held: whatever the game
	-- writes in the meantime is remembered, and that is what comes back at the end, not the number from before the switch
	local held: any = {}
	local function same(a, b): boolean
		if type(a) == "number" and type(b) == "number" then
			return math.abs(a - b) < 0.01 -- Roblox keeps 32 bit numbers
		end
		return a == b
	end
	local function letGo(name)
		local h = held[name]
		if h then
			held[name] = nil
			pcall(function()
				h.conn:Disconnect()
			end)
			pcall(function()
				if same(h.inst[h.prop], h.ours) then
					h.inst[h.prop] = h.base
				end
			end)
		end
	end
	local function hold(name, inst: any, prop, want: any, skip: any?) -- want(value of the game) -> value to hold; nil or false = give it back
		if not inst or not want then
			letGo(name)
			return
		end
		local h = held[name]
		if h and h.inst ~= inst then
			letGo(name)
			h = nil
		end
		if not h then
			h = { inst = inst, prop = prop, base = inst[prop] }
			held[name] = h
			h.ours = h.base
			h.conn = inst:GetPropertyChangedSignal(prop):Connect(function()
				if held[name] == h then
					h.check()
				end
			end)
		end
		h.check = function()
			if skip and skip() then
				return
			end
			local now = inst[prop]
			if not same(now, h.ours) then
				h.base = now
			end
			local v = want(h.base)
			h.ours = v
			if not same(now, v) then
				inst[prop] = v
			end
		end
		h.check()
	end

	-- fly, walls, freeze: looked at every frame, and only while the farm stands still. The farm wins ----------------------------
	local flying = true -- the key lands and takes off again while the switch stays on
	local rig: any = nil
	local lift: any = { up = false, down = false } -- the two buttons of a touch screen
	local function liftButtons(): any -- a phone has no Space and no Q
		if not UserInputService.TouchEnabled then
			return nil
		end
		local gui: any = nil
		local ok = pcall(function()
			gui = Instance.new("ScreenGui")
			gui.Name = "PanelLift"
			gui.ResetOnSpawn = false
			for i, way in { "up", "down" } do
				local b: any = Instance.new("TextButton")
				b.Name = way
				b.Text = way == "up" and "Up" or "Down"
				b.TextSize = 18
				b.Font = Enum.Font.BuilderSansBold
				b.TextColor3 = Color3.fromRGB(236, 238, 243)
				b.BackgroundColor3 = Color3.fromRGB(12, 13, 17)
				b.BackgroundTransparency = 0.25
				b.AnchorPoint = Vector2.new(1, 0.5)
				b.Position = UDim2.new(1, -16, 0.4, i == 1 and -34 or 34) -- above the jump button of Roblox
				b.Size = UDim2.fromOffset(64, 60)
				b.Parent = gui
				local corner = Instance.new("UICorner")
				corner.CornerRadius = UDim.new(0, 10)
				corner.Parent = b
				b.InputBegan:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.Touch then
						lift[way] = true
					end
				end)
				b.InputEnded:Connect(function(input) -- also when the finger slides off the button
					if input.UserInputType == Enum.UserInputType.Touch then
						lift[way] = false
					end
				end)
			end
			gui.Parent = (gethui and gethui()) or LocalPlayer:FindFirstChild("PlayerGui")
		end)
		if not ok and gui then
			pcall(gui.Destroy, gui)
			return nil
		end
		return gui
	end
	local function dropRig()
		local r = rig
		rig = nil
		if r then
			letGo("limp")
			lift.up, lift.down = false, false
			for _, x in r.parts do
				pcall(x.Destroy, x)
			end
			pcall(function() -- or the character shoots on with the speed of the flight
				r.root.AssemblyLinearVelocity = Vector3.zero
			end)
		end
	end
	local function makeRig(root, hum)
		local at = Instance.new("Attachment")
		at.Name = "PanelFly"
		at.Parent = root
		local push = Instance.new("LinearVelocity")
		push.Attachment0 = at
		push.RelativeTo = Enum.ActuatorRelativeTo.World
		push.MaxForce = math.huge
		push.VectorVelocity = Vector3.zero
		push.Parent = root
		local turn = Instance.new("AlignOrientation")
		turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
		turn.Attachment0 = at
		turn.MaxTorque = math.huge
		turn.Responsiveness = 60
		turn.CFrame = root.CFrame.Rotation
		turn.Parent = root
		rig = { root = root, push = push, turn = turn, parts = { push, turn, at } }
		local buttons = liftButtons()
		if buttons then
			table.insert(rig.parts, buttons)
		end
		hold("limp", hum, "PlatformStand", function()
			return true
		end)
	end
	local function steer(hum)
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		elseif api.freeCam and api.freeCam() then -- the same keys move the free camera (92_visuals): hang still
			rig.push.VectorVelocity = Vector3.zero
			return
		end
		local ahead, right = camera.CFrame.LookVector, camera.CFrame.RightVector
		local level = Vector3.new(ahead.X, 0, ahead.Z)
		if level.Magnitude > 0.01 then
			level = level.Unit
			rig.turn.CFrame = CFrame.lookAt(Vector3.zero, level)
		end
		local function down(key)
			return UserInputService:IsKeyDown(key) and 1 or 0
		end
		local typing = UserInputService:GetFocusedTextBox() ~= nil
		-- MoveDirection is the game's own reading of keys, thumbstick and gamepad: level, and turned with the camera
		local go = hum.MoveDirection
		local along, across = go:Dot(level), go:Dot(right)
		if go.Magnitude < 0.05 and not typing then -- a game with controls of its own does not fill it
			along, across = down(Enum.KeyCode.W) - down(Enum.KeyCode.S), down(Enum.KeyCode.D) - down(Enum.KeyCode.A)
		end
		local way = ahead * along + right * across
		if lift.up or not typing and down(Enum.KeyCode.Space) == 1 then
			way += Vector3.new(0, 1, 0)
		end
		if lift.down or not typing and down(Enum.KeyCode.Q) == 1 then
			way -= Vector3.new(0, 1, 0)
		end
		rig.push.VectorVelocity = way.Magnitude > 0.05 and way.Unit * (CFG.FlySpeed * math.min(1, way.Magnitude)) or Vector3.zero
	end
	local ghost: any = { parts = {}, off = {}, at = -1, body = nil }
	local function solid() -- everything we switched off collides again
		for p in ghost.off do
			pcall(function()
				p.CanCollide = true
			end)
		end
		ghost.off = {}
		ghost.body = nil
	end
	local function passThrough(body)
		if ghost.body ~= body or os.clock() - ghost.at > 1 then -- hats and tools come later
			if ghost.body and ghost.body ~= body then
				solid()
			end
			ghost.body, ghost.at, ghost.parts = body, os.clock(), {}
			for _, p in body:GetDescendants() do
				if p:IsA("BasePart") then
					table.insert(ghost.parts, p)
				end
			end
		end
		for _, p in ghost.parts do
			if p.CanCollide then -- the Humanoid switches some of them on again every frame
				p.CanCollide = false
				ghost.off[p] = true
			end
		end
	end
	frame = function()
		local body, root, hum = Ctx.character()
		local free = body ~= nil and not Farm.running and not over
		local ice = free and CFG.Freeze and not moving
		if frozen and (not ice or frozen ~= root) then
			pcall(function()
				frozen.Anchored = false
			end)
			frozen = nil
		end
		if ice and not frozen and not root.Anchored then -- anchored by the game (a scene): leave it alone
			root.Anchored = true
			frozen = root
		end
		if free and CFG.Fly and flying and not CFG.Freeze and not moving then
			if rig and rig.root ~= root then
				dropRig()
			end
			if not rig then
				makeRig(root, hum)
			end
			steer(hum)
		elseif rig then
			dropRig()
		end
		if free and CFG.NoClip then
			passThrough(body)
		elseif ghost.body then
			solid()
		end
	end

	-- listeners exist only while something needs them ----------------------------------------------------------------
	local wires: any = {}
	local function wire(name, on, signal, fn)
		if on and not over then
			if not wires[name] then
				wires[name] = signal():Connect(fn)
			end
		elseif wires[name] then
			local c = wires[name]
			wires[name] = nil
			pcall(function()
				c:Disconnect()
			end)
		end
	end
	local jumpAt = 0
	local function airJump()
		local c, _, hum = Ctx.character()
		if c and not rig and os.clock() - jumpAt >= 0.25 then -- the request repeats while the key is held
			jumpAt = os.clock()
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local function clickTo()
		local camera, c = Workspace.CurrentCamera, LocalPlayer.Character
		if not camera or not c then
			return
		end
		local at = UserInputService:GetMouseLocation()
		local ray = camera:ViewportPointToRay(at.X, at.Y)
		rayParams.FilterDescendantsInstances = { c }
		local hit = Workspace:Raycast(ray.Origin, ray.Direction * FAR, rayParams)
		if not hit then
			say("Nothing to stand on there", "warn")
			return
		end
		visit("the spot you clicked", function()
			return hop(hit.Position)
		end)
	end
	local toldKey = false
	local function onInput(input, processed)
		if processed then -- a click on a button or a letter in the chat
			return
		elseif CFG.ClickTp and input.UserInputType == Enum.UserInputType.MouseButton1 and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
			task.spawn(clickTo)
		elseif CFG.Fly and input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode.Name == CFG.FlyKey then
			local H = api.Hub
			if H and H.picking and H.picking() then -- the press that chooses the key
				return
			end
			-- one press must not land and start the farm (or hide the panel) at once: the other key wins, and the player hears it once
			local twin = Logic.keyTwin("FlyKey", Ctx.options, CFG)
			if twin then
				if not toldKey then
					toldKey = true
					say(CFG.FlyKey .. " is also: " .. tostring(twin.title) .. ". Choose another fly key", "warn")
				end
				return
			end
			flying = not flying
			frame()
		end
	end
	local NAMES: any = {
		WalkFast = "faster walking", JumpHigh = "higher jumps", JumpAir = "infinite jump", Fly = "fly", NoClip = "walk through walls", Freeze = "freeze",
		LowGravity = "low gravity", ZoomOut = "zoom", WideView = "field of view", ClickTp = "click teleport",
	}
	local function atLeast(key): any -- never below what the game itself gives
		return function(base)
			return math.max(base, CFG[key])
		end
	end
	local apply: any = nil
	local function reborn(char) -- a new character: everything that belongs to it once more
		task.spawn(function()
			if Ctx.waitFor(function() -- it comes in pieces
				return over or (LocalPlayer.Character == char and Ctx.character() ~= nil)
			end, 20, 0.1) and not over then
				apply()
			end
		end)
	end
	apply = function()
		local on = not over
		local _, _, hum = Ctx.character()
		hold("walk", hum, "WalkSpeed", on and CFG.WalkFast and atLeast("WalkFastTo"))
		hold("jump", hum, "JumpHeight", on and CFG.JumpHigh and atLeast("JumpHighTo"))
		hold("jumpMode", hum, "UseJumpPower", on and CFG.JumpHigh and function()
			return false
		end)
		hold("gravity", Workspace, "Gravity", on and CFG.LowGravity and function(base)
			return base * CFG.LowGravityTo / 100
		end)
		hold("zoom", LocalPlayer, "CameraMaxZoomDistance", on and CFG.ZoomOut and atLeast("ZoomOutTo"))
		local camera: any = Workspace.CurrentCamera
		hold("view", camera, "FieldOfView", on and CFG.WideView and function()
			return CFG.WideViewTo
		end, function() -- a scene of the game has the camera: it saves, animates and restores the value itself
			return on and camera.CameraType == Enum.CameraType.Scriptable
		end)
		wire("camera", CFG.WideView, function()
			return Workspace:GetPropertyChangedSignal("CurrentCamera")
		end, function()
			apply()
		end)
		wire("jump", CFG.JumpAir, function()
			return UserInputService.JumpRequest
		end, airJump)
		wire("input", CFG.ClickTp or CFG.Fly, function()
			return UserInputService.InputBegan
		end, onInput)
		wire("body", CFG.WalkFast or CFG.JumpHigh or CFG.Fly or CFG.NoClip or CFG.Freeze, function()
			return LocalPlayer.CharacterAdded
		end, reborn)
		wire("frame", CFG.Fly or CFG.NoClip or CFG.Freeze, function()
			return RunService.Stepped -- before the physics step, so walls are open in time
		end, function()
			Ctx.try("player", frame)
		end)
		frame()
	end
	api.playerApply = apply
	table.insert(Ctx.conns, { Disconnect = function() -- Farm.stop: give everything back at once, a new copy may start right after
		over = true
		stay = nil
		apply()
	end } :: any)

	local P = "Player"
	local function changed()
		apply()
	end
	local function resting(what): any -- these three wait while the farm works: say so when one is switched on
		return function(on)
			flying = true
			apply()
			if on and Farm.running then
				say(what .. " starts when the farm is stopped", "info")
			end
		end
	end
	local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	Ctx.option({ tab = P, section = "Walking", kind = "toggle", key = "WalkFast", default = false, title = "Faster walking", hint = "Never slower than the game", changed = changed })
	Ctx.option({ tab = P, section = "Walking", kind = "slider", key = "WalkFastTo", default = 50, min = 20, max = 200, step = 5, title = "Walk speed", needs = "WalkFast", changed = changed })
	Ctx.option({ tab = P, section = "Walking", kind = "toggle", key = "JumpHigh", default = false, title = "Higher jumps", changed = changed })
	Ctx.option({ tab = P, section = "Walking", kind = "slider", key = "JumpHighTo", default = 25, min = 10, max = 100, step = 5, title = "Jump height", needs = "JumpHigh", changed = changed })
	Ctx.option({ tab = P, section = "Walking", kind = "toggle", key = "JumpAir", default = false, title = "Infinite jump", hint = "Jump again in the air", changed = changed })

	Ctx.option({ tab = P, section = "Flying", kind = "toggle", key = "Fly", default = false, title = "Fly",
		hint = touch and "Two buttons for up and down. Only while stopped" or "Space up, Q down. Only while the farm is stopped", changed = resting("Flying") })
	Ctx.option({ tab = P, section = "Flying", kind = "slider", key = "FlySpeed", default = 80, min = 20, max = 300, step = 10, title = "Fly speed", needs = "Fly" })
	Ctx.option({ tab = P, section = "Flying", kind = "key", key = "FlyKey", default = "F", title = "Fly key", hint = "Press it to land and to take off again", needs = "Fly", changed = function()
		toldKey = false
	end })

	Ctx.option({ tab = P, section = "Body", kind = "toggle", key = "NoClip", default = false, title = "Walk through walls", hint = "Only while the farm is stopped", changed = resting("Walking through walls") })
	Ctx.option({ tab = P, section = "Body", kind = "toggle", key = "Freeze", default = false, title = "Freeze character", hint = "Hold still. Only while the farm is stopped", changed = resting("Freezing") })
	Ctx.option({ tab = P, section = "Body", kind = "toggle", key = "LowGravity", default = false, title = "Low gravity", hint = "You fall slower and jump further", changed = changed })
	Ctx.option({ tab = P, section = "Body", kind = "slider", key = "LowGravityTo", default = 40, min = 10, max = 90, step = 5, unit = "%", title = "Gravity", needs = "LowGravity", changed = changed })

	Ctx.option({ tab = P, section = "View", kind = "toggle", key = "ZoomOut", default = false, title = "Zoom out further", changed = changed })
	Ctx.option({ tab = P, section = "View", kind = "slider", key = "ZoomOutTo", default = 500, min = 100, max = 2000, step = 50, title = "Furthest zoom", needs = "ZoomOut", changed = changed })
	Ctx.option({ tab = P, section = "View", kind = "toggle", key = "WideView", default = false, title = "Own field of view", hint = "Higher shows more to the left and right", changed = changed })
	Ctx.option({ tab = P, section = "View", kind = "slider", key = "WideViewTo", default = 90, min = 40, max = 120, step = 5, title = "Field of view", needs = "WideView", changed = changed })

	Ctx.option({ tab = P, section = "Character", kind = "button", title = "Reset character", hint = "You start again at the spawn", confirm = true, fn = function()
		local c, _, hum = Ctx.character()
		local why = notNow()
		if not c or why then
			return say(why or "Your character is on its way already", "warn")
		end
		hum.Health = 0
		return say("Your character starts again", "good")
	end })
	Ctx.row("Player extras", function()
		local on = {}
		for k, name in NAMES do
			if CFG[k] then
				table.insert(on, name)
			end
		end
		table.sort(on)
		return #on > 0 and table.concat(on, ", ") or "none"
	end)
	for k in NAMES do
		if CFG[k] then -- left on last time
			apply()
			reborn(LocalPlayer.Character)
			break
		end
	end
end
end)

-- ==================== 92_visuals.luau ====================
Ctx.part("92_visuals", function()
-- Tab Visuals (more FPS, less on the screen, black screen while AFK) and the free camera (tab Player).
-- Nothing here sends anything and nothing of the game is deleted. Everything is off by default.
-- The game's parts may fill Ctx.POPUPS = { { gui = function() -> window or label } or { module = function() -> table, name = "showPopUp" }, ... }:
-- then there is a switch "Hide pop-ups" for them
do
	local Lighting: any = game:GetService("Lighting")
	local genv: any = (getgenv and getgenv()) or _G
	local WS: any = Workspace
	local UIS: any = UserInputService
	local Run: any = RunService
	local api: any = Ctx

	local function rights() -- the game's own functions can leave this thread without the right to create windows (seen live)
		local set = setthreadidentity or genv.setthreadidentity
		if type(set) == "function" then
			pcall(set, 8)
		end
	end
	local function say(text, kind: string?)
		local hub = api.Hub
		if hub and hub.notify then
			pcall(hub.notify, text, kind or "info")
		end
	end

	-- switches: every one is a list of undo steps, off = run them backwards ------------------------------
	local features: any = {} -- key -> start(undo, alive)
	local live: any = {} -- key -> its undo steps while it is on
	local function stop(key)
		local steps = live[key]
		if not steps then
			return
		end
		live[key] = nil
		rights()
		for i = #steps, 1, -1 do
			local ok, err = pcall(steps[i])
			if not ok then
				Ctx.log("visuals " .. key .. " could not undo a step: " .. tostring(err))
			end
		end
	end
	local function start(key): boolean -- false when it failed at once
		if live[key] or not Farm.alive or not features[key] then
			return false
		end
		local steps, good = {}, true
		live[key] = steps
		local function alive()
			return live[key] == steps and Farm.alive
		end
		local function undo(fn) -- switched off while the start was still waiting for something: undo at once
			if live[key] == steps then
				table.insert(steps, fn)
			else
				pcall(fn)
			end
		end
		task.spawn(function()
			rights()
			local ok, err = pcall(features[key], undo, alive)
			if not ok then
				good = false
				Ctx.log("visuals " .. key .. " error: " .. tostring(err))
				if live[key] == steps then
					stop(key)
				end
			end
		end)
		return good
	end
	local ready = false -- saved switches wait until the game has loaded
	local wants: any = {} -- key -> is it on? For what is more than one plain switch
	local normal: any = {} -- setting -> its value in the normal view, for the settings that are no switches
	local function apply(key)
		local on = CFG[key] == true
		if wants[key] then
			on = wants[key]()
		end
		if ready and on then
			start(key)
		else
			stop(key)
		end
	end
	local function loop(alive, seconds, name, fn)
		task.spawn(function()
			while alive() do
				rights()
				Ctx.try("visuals " .. name, fn)
				task.wait(seconds)
			end
		end)
	end

	-- one property of one instance, held by any number of switches: the last one wins, and only the last one to go gives the value of the game
	-- back. So "Hide effects" and "Hide other players" can go off in any order. watched = the game writes it too while we hold it: what it
	-- wants is remembered. Without that the value only comes back if nobody has changed it since
	local held: any = setmetatable({}, { __mode = "k" })
	local OWN = "PanelView" -- the name of everything made here and in 93_looks
	local NIL = {}
	local function write(r, inst, prop, value)
		r.busy = true -- the change event comes at once or at the end of the frame, depending on the game
		if value == NIL then
			inst[prop] = nil
		else
			inst[prop] = value
		end
		r.busy = false
		r.wrote = inst[prop] -- read back: Roblox may round a number
	end
	local function grip(inst, prop, me, value, watched)
		held[inst] = held[inst] or {}
		local r = held[inst][prop]
		if not r then
			local v = inst[prop]
			r = { orig = if v == nil then NIL else v, owners = {} }
			held[inst][prop] = r
		end
		if watched and not r.conn then
			r.conn = inst:GetPropertyChangedSignal(prop):Connect(function()
				local v = inst[prop]
				if r.busy or #r.owners == 0 or v == r.wrote then
					return
				end
				r.orig = if v == nil then NIL else v
				write(r, inst, prop, r.owners[#r.owners].value)
			end)
		end
		table.insert(r.owners, { me = me, value = value })
		write(r, inst, prop, value)
	end
	local function release(inst, prop, me)
		local r = held[inst] and held[inst][prop]
		if not r then
			return
		end
		for i, o in r.owners do
			if o.me == me then
				table.remove(r.owners, i)
				break
			end
		end
		local last = r.owners[#r.owners]
		if last then
			write(r, inst, prop, last.value)
			return
		end
		held[inst][prop] = nil
		if next(held[inst]) == nil then
			held[inst] = nil
		end
		if r.conn then
			r.conn:Disconnect()
		elseif inst[prop] ~= r.wrote then
			return
		end
		write(r, inst, prop, r.orig)
	end
	local function hold(undo, inst, prop, value) -- something the game writes too
		if inst then
			local me = {}
			grip(inst, prop, me, value, true)
			undo(function()
				release(inst, prop, me)
			end)
		end
	end
	-- a set of changes that go on many instances: take(inst, prop, value), back(inst), all of it goes back at the end
	local function memo(undo): any
		local me: any = {}
		local took: any = {}
		function me.take(inst, prop, value)
			local mine = took[inst]
			if not (mine and mine[prop]) and (inst[prop] ~= value or held[inst] and held[inst][prop]) then
				mine = mine or {}
				mine[prop] = true
				took[inst] = mine
				grip(inst, prop, me, value, false)
			end
		end
		function me.back(inst)
			local mine = took[inst]
			if mine then
				took[inst] = nil
				for prop in mine do
					pcall(release, inst, prop, me)
				end
			end
		end
		undo(function()
			for inst in table.clone(took) do
				me.back(inst)
			end
		end)
		return me
	end

	-- the same change for every instance of some classes. One engine query for what is there, then only events for what comes and goes
	local rules: any = {} -- class -> list of rules
	local seen: any = nil
	local function watch()
		if next(rules) == nil then
			for _, c in seen or {} do
				c:Disconnect()
			end
			seen = nil
		elseif not seen then
			seen = {
				WS.DescendantAdded:Connect(function(inst)
					for _, r in rules[inst.ClassName] or {} do
						r.take(inst)
					end
				end),
				WS.DescendantRemoving:Connect(function(inst) -- parked, not only destroyed: it leaves the way the game made it
					for _, r in rules[inst.ClassName] or {} do
						r.back(inst)
					end
				end),
			}
		end
	end
	local function every(class): any
		local ok, list = pcall(function()
			return WS:QueryDescendants(class)
		end)
		return ok and type(list) == "table" and list or WS:GetDescendants()
	end
	local function rule(undo, alive, classes, prop, value, skip: any?): any
		local m = memo(undo)
		local r: any = { back = m.back }
		function r.take(inst)
			if inst.Name ~= OWN and not (skip and skip(inst)) then
				m.take(inst, prop, value)
			end
		end
		undo(function() -- runs before the memo gives the values back
			for _, class in classes do
				local list = rules[class]
				local i = list and table.find(list, r)
				if i then
					table.remove(list, i)
					if #list == 0 then
						rules[class] = nil
					end
				end
			end
			watch()
		end)
		if not alive() then
			return r
		end
		for _, class in classes do
			rules[class] = rules[class] or {}
			table.insert(rules[class], r)
		end
		watch()
		local n = 0
		for _, class in classes do
			for _, inst in every(class) do
				if inst.ClassName == class then
					r.take(inst)
				end
				n += 1
				if n % 3000 == 0 then -- thousands of parts: spread over some frames
					task.wait()
					if not alive() then
						return r
					end
				end
			end
		end
		return r
	end

	-- own windows --------------------------------------------------------------------------------
	local FONT, BOLD = Enum.Font.BuilderSansMedium, Enum.Font.BuilderSansBold
	local TEXT, SOFT, BACK = Color3.fromRGB(236, 238, 243), Color3.fromRGB(168, 174, 186), Color3.fromRGB(12, 13, 17)
	local function new(class, props, parent): any
		local o: any = Instance.new(class)
		for k, v in props do
			o[k] = v
		end
		o.Parent = parent
		return o
	end
	local function label(parent, props): any
		local all: any = { BackgroundTransparency = 1, BorderSizePixel = 0, Font = FONT, TextSize = 18, TextColor3 = TEXT, Text = "" }
		for k, v in props do
			all[k] = v
		end
		return new("TextLabel", all, parent)
	end
	local function screen(undo, order): any
		rights()
		local roots: any = {}
		pcall(function()
			table.insert(roots, (gethui and gethui()) or nil)
		end)
		pcall(function()
			table.insert(roots, game:GetService("CoreGui"))
		end)
		table.insert(roots, LocalPlayer:FindFirstChild("PlayerGui"))
		local s = new("ScreenGui", { Name = OWN, ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = order, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, nil)
		undo(function()
			s:Destroy()
		end)
		for _, root in roots do
			if pcall(function()
				s.Parent = root
			end) and s.Parent then
				return s
			end
		end
		error("no place for a window")
	end
	local function put(inst, prop, v)
		if inst[prop] ~= v then
			inst[prop] = v
		end
	end

	-- frames and ping: counted only while somebody looks ------------------------------------------
	local meter: any = { asked = 0, frames = 0, from = 0, fps = nil, conn = nil }
	local function fpsNow(): any
		meter.asked = os.clock()
		if not meter.conn then
			meter.frames, meter.from, meter.fps = 0, os.clock(), nil
			meter.conn = Run.Heartbeat:Connect(function()
				meter.frames += 1
				local now = os.clock()
				if now - meter.from >= 1 then
					meter.fps = meter.frames / (now - meter.from)
					meter.frames, meter.from = 0, now
					if now - meter.asked > 3 and meter.conn then
						meter.conn:Disconnect()
						meter.conn = nil
					end
				end
			end)
		end
		return meter.fps
	end
	local function pingNow(): any
		local ok, ms = pcall(function(): any
			return (game:GetService("Stats") :: any).Network.ServerStatsItem["Data Ping"]:GetValue()
		end)
		if ok and type(ms) == "number" then
			return ms
		end
		ok, ms = pcall(function(): any
			return (LocalPlayer :: any):GetNetworkPing() * 1000
		end)
		return ok and type(ms) == "number" and ms or nil
	end

	-- FPS limit ------------------------------------------------------------------------------------
	local setCap: any = setfpscap or genv.setfpscap
	local getCap: any = getfpscap or genv.getfpscap
	local canCap = type(setCap) == "function"
	local black: any = { on = false }
	local before: any = nil -- the limit from before the first change
	local function readCap(): number
		local ok, v = pcall(function(): any
			return getCap()
		end)
		if ok and type(v) == "number" then
			return v
		end
		ok, v = pcall(function(): any
			return ((UserSettings :: any)():GetService("UserGameSettings") :: any).FramerateCap
		end)
		return ok and type(v) == "number" and v > 0 and v or 60 -- Roblox's own standard
	end
	-- the limit may stay in the executor on the way to the next server, this copy does not: so the settings file knows the one from before.
	-- Without this the next copy takes our 15 for the player's own limit and keeps it for good
	local kept: any = Ctx.setting("FpsKept", {}) -- { was, now } while a limit is set, else empty
	if canCap and type(kept.was) == "number" and type(kept.now) == "number" and (type(getCap) ~= "function" or math.abs(readCap() - kept.now) < 1) then
		before = kept.was
	end
	local function cap()
		if not canCap then
			return
		end
		local want: any = Farm.alive and Logic.visCap(ready and CFG.VisFps, black.on, CFG.VisBlackFps) or nil
		if want then
			before = before or readCap()
			pcall(setCap, want)
		elseif before then
			pcall(setCap, before)
			before = nil
		end
		local note: any = before and { was = math.min(before, 1e4), now = want } or {} -- JSON has no "endless"
		if note.was ~= CFG.FpsKept.was or note.now ~= CFG.FpsKept.now then
			CFG.FpsKept = note
			Ctx.saveSettings()
		end
	end

	-- black screen -----------------------------------------------------------------------------------
	local lastInput = os.clock()
	local function render(on)
		pcall(function()
			Run:Set3dRenderingEnabled(on)
		end)
	end
	local function read(input: any): (any, any, any, any)
		local p = input.Position
		return input.KeyCode and input.KeyCode.Name, input.UserInputType and input.UserInputType.Name, p and p.X, p and p.Y
	end
	features.black = function(undo, alive)
		black.on = true
		undo(function()
			black.on = false
			lastInput = os.clock()
			render(true)
			cap()
		end)
		local s = screen(undo, 100000)
		local cover = new("TextButton", { Name = "Cover", Text = "", AutoButtonColor = false, BorderSizePixel = 0, BackgroundColor3 = BACK, Size = UDim2.fromScale(1, 1), Active = true }, s)
		local box = new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -48, 0, 256) }, cover)
		new("UISizeConstraint", { MaxSize = Vector2.new(460, 256) }, box)
		label(box, { Font = BOLD, TextSize = 30, Size = UDim2.new(1, 0, 0, 36), Text = api.GAME and api.GAME.name or "Farm" })
		local rows: any = {
			{ (api.goal or not Ctx.MONEY) and "Goal" or Ctx.MONEY.label, 60, function() -- 80_brain or the game's part sets Ctx.goal, 90_report adds the time left
				return api.goal and (api.goalText or api.goal)() or Ctx.MONEY and Logic.fmtLg(Ctx.lg(Ctx.MONEY.path)) or "-"
			end },
			{ "Now", 40, function()
				return tostring(Farm.phase or "-")
			end },
			{ "Running for", 40, function()
				return Farm.running and Logic.visTime(os.clock() - (Farm.started or os.clock())) or "The farm is stopped"
			end },
		}
		local y = 60
		for _, row in rows do
			new("Frame", { BorderSizePixel = 0, BackgroundColor3 = Color3.fromRGB(32, 35, 43), Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 1) }, box)
			label(box, { TextColor3 = SOFT, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(0, y), Size = UDim2.new(0.3, 0, 0, row[2]), Text = row[1] })
			row.text = label(box, { TextXAlignment = Enum.TextXAlignment.Right, TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.new(0.3, 0, 0, y), Size = UDim2.new(0.7, 0, 0, row[2]) })
			y += row[2]
		end
		label(box, { TextColor3 = SOFT, TextSize = 17, Position = UDim2.new(0, 0, 1, -28), Size = UDim2.new(1, 0, 0, 28), Text = "Click to come back" })
		local function back()
			stop("black")
		end
		local a = cover.Activated:Connect(back)
		local b = UIS.InputBegan:Connect(function(input: any)
			if Logic.visWakes(read(input)) then
				task.defer(back)
			end
		end)
		undo(function()
			a:Disconnect()
			b:Disconnect()
		end)
		render(false) -- last: when a part above fails the player still sees the game
		cap()
		loop(alive, 1, "black screen", function()
			for _, row in rows do
				local ok, v = pcall(row[3])
				put(row.text, "Text", ok and v or "-")
			end
		end)
	end
	features.VisBlack = function(undo, alive)
		lastInput = os.clock()
		local function felt(input: any)
			if Logic.visReal(read(input)) then
				lastInput = os.clock()
			end
		end
		local a, b = UIS.InputBegan:Connect(felt), UIS.InputChanged:Connect(felt)
		undo(function()
			a:Disconnect()
			b:Disconnect()
			stop("black")
		end)
		loop(alive, 2, "AFK timer", function()
			if not black.on and os.clock() - lastInput >= CFG.VisBlackAfter * 60 then
				start("black")
			end
		end)
	end

	-- low graphics, effects, other players ----------------------------------------------------------------
	features.VisLow = function(undo, alive)
		hold(undo, Lighting, "GlobalShadows", false)
		local function effect(inst)
			if inst:IsA("PostEffect") then
				hold(undo, inst, "Enabled", false)
			end
		end
		for _, inst in Lighting:GetChildren() do
			effect(inst)
		end
		local c = Lighting.ChildAdded:Connect(effect)
		undo(function()
			c:Disconnect()
		end)
		pcall(function()
			local r = (settings :: any)().Rendering
			local old = r.QualityLevel
			r.QualityLevel = Enum.QualityLevel.Level01
			undo(function()
				r.QualityLevel = old
			end)
		end)
		local ground = WS:FindFirstChildOfClass("Terrain")
		if ground then
			for prop, v in { WaterWaveSize = 0, WaterWaveSpeed = 0, WaterReflectance = 0 } do
				pcall(hold, undo, ground, prop, v)
			end
			pcall(function() -- scripts cannot reach the grass of the terrain, the executor can
				local get: any, set: any = gethiddenproperty or genv.gethiddenproperty, sethiddenproperty or genv.sethiddenproperty
				if get(ground, "Decoration") == true then
					set(ground, "Decoration", false)
					undo(function()
						set(ground, "Decoration", true)
					end)
				end
			end)
		end
		local PLASTIC = Enum.Material.Plastic
		rule(undo, alive, { "MeshPart", "Part", "UnionOperation" }, "Material", Enum.Material.SmoothPlastic, function(inst)
			return inst.Material == PLASTIC -- looks the same, thousands of writes less
		end)
		rule(undo, alive, { "Texture" }, "Transparency", 1)
		rule(undo, alive, { "PointLight", "SpotLight", "SurfaceLight" }, "Enabled", false)
	end
	local EMITTERS: any = { "ParticleEmitter", "Trail", "Beam", "Fire", "Smoke", "Sparkles" }
	features.VisNoEffects = function(undo, alive)
		rule(undo, alive, EMITTERS, "Enabled", false)
	end
	features.VisNoPlayers = function(undo, alive)
		-- only made see-through: a character taken out of the Workspace breaks the game's own scripts that look for it
		local m = memo(undo)
		local wires: any = {} -- player -> { own = connections, body = connections of the character }
		local function dress(inst)
			if inst:IsA("BasePart") or inst:IsA("Decal") then
				m.take(inst, "LocalTransparencyModifier", 1) -- only this client, and Transparency itself stays what the game wrote
			elseif inst:IsA("BillboardGui") or inst:IsA("Light") or inst:IsA("Highlight") or table.find(EMITTERS, inst.ClassName) then
				m.take(inst, "Enabled", false)
			elseif inst:IsA("Humanoid") then
				m.take(inst, "DisplayDistanceType", Enum.HumanoidDisplayDistanceType.None) -- the name over the head
			end
		end
		local function cut(list)
			for _, c in list do
				c:Disconnect()
			end
			table.clear(list)
		end
		undo(function()
			for _, w in wires do
				cut(w.own)
				cut(w.body)
			end
		end)
		local function follow(p)
			if p == LocalPlayer or wires[p] or not alive() then
				return
			end
			local w: any = { own = {}, body = {} }
			wires[p] = w
			local function body(char)
				cut(w.body)
				if char and alive() then
					table.insert(w.body, char.DescendantAdded:Connect(dress)) -- clothes and tools come later
					for _, inst in char:GetDescendants() do
						dress(inst)
					end
				end
			end
			table.insert(w.own, p.CharacterAdded:Connect(body))
			table.insert(w.own, p.CharacterRemoving:Connect(function(char)
				cut(w.body)
				for _, inst in char:GetDescendants() do
					m.back(inst)
				end
			end))
			body(p.Character)
		end
		local a = Players.PlayerAdded:Connect(follow)
		local b = Players.PlayerRemoving:Connect(function(p)
			local w = wires[p]
			wires[p] = nil
			if w then
				cut(w.own)
				cut(w.body)
			end
		end)
		undo(function()
			a:Disconnect()
			b:Disconnect()
		end)
		for _, p in Players:GetPlayers() do
			follow(p)
		end
	end

	-- less on the screen --------------------------------------------------------------------------------------
	features.VisNoGui = function(undo)
		local place: any = LocalPlayer:FindFirstChild("PlayerGui")
		local function take(inst)
			-- TouchGui holds the thumbstick and the jump button of a phone. The panel and our own windows stand here when gethui is missing
			if inst:IsA("ScreenGui") and inst.Name ~= "TouchGui" and not string.find(inst.Name, "Panel", 1, true) then
				hold(undo, inst, "Enabled", false)
			end
		end
		for _, inst in place:GetChildren() do
			take(inst)
		end
		local c = place.ChildAdded:Connect(take) -- windows with ResetOnSpawn are made new after every death
		undo(function()
			c:Disconnect()
		end)
	end
	-- the game looks its functions up at every call, so another one can stand in for a while. Only for drawing: a function that also sends the
	-- next request (an auto roll that rolls on when its animation ends) must keep running, or the feature stops with its picture
	local function swap(undo, m, name, instead: any?): boolean
		local old = type(m) == "table" and rawget(m, name)
		local stand = instead or function() end
		if type(old) ~= "function" or not pcall(function()
			m[name] = stand
		end) then
			return false -- renamed, or a frozen table
		end
		undo(function()
			if rawget(m, name) == stand then
				m[name] = old
			end
		end)
		return true
	end
	features.VisNoPopups = function(undo)
		for _, p: any in api.POPUPS or {} do
			local ok, x = pcall(p.gui or p.module)
			rights()
			if ok and x and p.gui then
				hold(undo, x, x:IsA("LayerCollector") and "Enabled" or "Visible", false)
			elseif not (ok and swap(undo, x, p.name, p.instead)) then
				Ctx.log("a pop-up of the game was not found: " .. tostring(p.name or x))
			end
		end
	end
	-- sounds: all of them go into one silent group. A volume would be written again by Roblox's own falling and landing sounds
	features.VisMute = function(undo, alive)
		local place: any = game:GetService("SoundService")
		local quiet = new("SoundGroup", { Name = "Quiet", Volume = 0 }, place)
		undo(function()
			quiet:Destroy()
		end)
		local r = rule(undo, alive, { "Sound" }, "SoundGroup", quiet)
		if not alive() then
			return
		end
		local function take(inst)
			if inst:IsA("Sound") then
				r.take(inst)
			end
		end
		for _, root: any in { place, LocalPlayer:FindFirstChild("PlayerGui") } do
			for _, inst in root:GetDescendants() do
				take(inst)
			end
			local a, b = root.DescendantAdded:Connect(take), root.DescendantRemoving:Connect(r.back)
			undo(function()
				a:Disconnect()
				b:Disconnect()
			end)
		end
	end

	-- extra view -------------------------------------------------------------------------------------------
	features.VisBright = function(undo)
		local white = Color3.new(1, 1, 1)
		local day: any = { Ambient = white, OutdoorAmbient = white, Brightness = 2, ClockTime = 14, FogEnd = 100000, ExposureCompensation = 0, GlobalShadows = false }
		for prop, v in day do
			hold(undo, Lighting, prop, v) -- a day and night cycle writes ClockTime all the time
		end
		local air = Lighting:FindFirstChildOfClass("Atmosphere")
		hold(undo, air, "Density", 0)
		hold(undo, air, "Haze", 0)
	end
	local CORNERS: any = { ["Bottom left"] = { 0, 1, 12, -12 }, ["Bottom right"] = { 1, 1, -12, -12 }, ["Top left"] = { 0, 0, 12, 64 }, ["Top right"] = { 1, 0, -12, 64 } }
	features.VisStats = function(undo, alive)
		local s = screen(undo, 50)
		local at = CORNERS[CFG.VisStatsCorner] or CORNERS["Bottom left"]
		local plate = new("Frame", { BorderSizePixel = 0, BackgroundColor3 = BACK, BackgroundTransparency = 0.2, AnchorPoint = Vector2.new(at[1], at[2]), Position = UDim2.new(at[1], at[3], at[2], at[4]), AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(144, 30) }, s)
		new("UICorner", { CornerRadius = UDim.new(0, 8) }, plate)
		new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, plate)
		local t = label(plate, { AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromScale(1, 1) })
		loop(alive, 1, "ping and FPS", function()
			local line = { Logic.visMeter(fpsNow(), pingNow()) }
			if Ctx.allowed("VisStatsMore", "Players") then
				table.insert(line, #Players:GetPlayers() .. " players")
			end
			local _, root = Ctx.character()
			if root and Ctx.allowed("VisStatsMore", "Position") then
				local at = root.Position
				table.insert(line, ("%d, %d, %d"):format(math.floor(at.X + 0.5), math.floor(at.Y + 0.5), math.floor(at.Z + 0.5)))
			end
			if Ctx.allowed("VisStatsMore", "Clock") then
				table.insert(line, tostring(os.date("%H:%M")))
			end
			put(t, "Text", table.concat(line, "   "))
		end)
	end

	-- free camera ------------------------------------------------------------------------------------------------
	-- The farm moves the character directly, never through the camera, so it goes on. One list of undo steps gives everything back, also after an error
	local SCRIPTED, CUSTOM = Enum.CameraType.Scriptable, Enum.CameraType.Custom
	local KEYS: any = Enum.KeyCode
	function api.freeCam(): boolean -- 91_player: a flying character hangs still, the keys belong to the camera
		return live.free ~= nil
	end
	local function everyFrame(undo, step)
		local failed = false
		Run:BindToRenderStep("PanelCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
			if failed then
				return
			end
			local ok, err = pcall(step, dt)
			if not ok then
				failed = true
				Ctx.log("camera error: " .. tostring(err))
				task.defer(function()
					if Farm.alive then
						say("The camera is back to normal", "warn")
						Ctx.set("CamMode", "Normal")
					end
				end)
			end
		end)
		undo(function()
			Run:UnbindFromRenderStep("PanelCamera")
		end)
	end
	features.free = function(undo)
		local now = WS.CurrentCamera
		local was = now.CameraType == SCRIPTED and CUSTOM or now.CameraType -- a scene of the game runs: never end stuck in it
		undo(function()
			local cam = WS.CurrentCamera
			local _, _, hum = Ctx.character()
			if hum and not (cam.CameraSubject and cam.CameraSubject:IsDescendantOf(WS)) then -- a new character came in the meantime
				cam.CameraSubject = hum
			end
			cam.CameraType = was
			if Farm.alive and api.playerApply then -- the own field of view (91_player) waits while another camera is on
				pcall(api.playerApply)
			end
		end)
		local pos = now.CFrame.Position
		local MOST = math.rad(80)
		local pitch, yaw = now.CFrame:ToEulerAnglesYXZ()
		pitch = math.clamp(pitch, -MOST, MOST)
		-- the character does not walk with the keys of the camera
		local actions: any = game:GetService("ContextActionService")
		actions:BindActionAtPriority("PanelCameraKeys", function()
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value + 100, KEYS.W, KEYS.A, KEYS.S, KEYS.D, KEYS.Q, KEYS.E, KEYS.Space, KEYS.LeftShift, KEYS.Up, KEYS.Down, KEYS.Left, KEYS.Right)
		undo(function()
			actions:UnbindAction("PanelCameraKeys")
		end)
		local RIGHT = Enum.UserInputType.MouseButton2
		local mouse: any = nil -- how the mouse was before the right button went down
		local function letMouse()
			if mouse then
				UIS.MouseBehavior = mouse
				mouse = nil
			end
		end
		undo(letMouse)
		local a = UIS.InputBegan:Connect(function(input: any, processed)
			local p = input.Position
			if not processed and not mouse and input.UserInputType == RIGHT and Logic.visReal("Unknown", "MouseButton2", p and p.X, p and p.Y) then
				mouse = UIS.MouseBehavior
				UIS.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
			end
		end)
		local b = UIS.InputEnded:Connect(function(input: any)
			if input.UserInputType == RIGHT then
				letMouse()
			end
		end)
		undo(function()
			a:Disconnect()
			b:Disconnect()
		end)
		local function down(key): number
			return UIS:IsKeyDown(key) and 1 or 0
		end
		everyFrame(undo, function(dt)
			now = WS.CurrentCamera
			if not now then
				return
			elseif now.CameraType ~= SCRIPTED then -- the first frame, or a new character or the end of a scene gave it back
				was = now.CameraType
				now.CameraType = SCRIPTED
			end
			if mouse then
				if UIS:IsMouseButtonPressed(RIGHT) then
					local d = UIS:GetMouseDelta()
					yaw -= d.X * 0.005
					pitch = math.clamp(pitch - d.Y * 0.005, -MOST, MOST)
				else -- let go outside the window
					letMouse()
				end
			end
			local turn = CFrame.fromEulerAnglesYXZ(pitch, yaw, 0)
			if not UIS:GetFocusedTextBox() then
				local way = turn.RightVector * (down(KEYS.D) - down(KEYS.A)) + turn.LookVector * (down(KEYS.W) - down(KEYS.S)) + Vector3.new(0, down(KEYS.E) - down(KEYS.Q), 0)
				if way.Magnitude > 0.01 then
					pos += way.Unit * (CFG.CamSpeed * (1 + 2 * down(KEYS.LeftShift)) * dt)
				end
			end
			now.CFrame = CFrame.new(pos) * turn
			now.Focus = now.CFrame * CFrame.new(0, 0, -10) -- Roblox draws the map finer around this point
		end)
		say('Free camera is on. Choose "Normal" to get back')
	end
	local function camera()
		stop("free")
		if not ready or CFG.CamMode ~= "Free" then
			return
		elseif UIS.KeyboardEnabled == false then -- a profile from a PC
			say("The free camera needs a keyboard", "warn")
			Ctx.set("CamMode", "Normal")
		elseif not start("free") and Farm.alive then
			say("The camera could not be moved, it stays normal", "warn")
			Ctx.set("CamMode", "Normal")
		end
	end

	-- the options ---------------------------------------------------------------------------------------------
	local count: any = {}
	local function option(section, o)
		count[section] = (count[section] or 0) + 1
		o.tab, o.section, o.order = o.tab or "Visuals", section, count[section]
		return Ctx.option(o)
	end
	local function toggle(section, key, title, hint: string?)
		option(section, { kind = "toggle", key = key, default = false, title = title, hint = hint, changed = function()
			apply(key)
		end })
	end
	local function again(key) -- a detail changed: build it new
		return function()
			stop(key)
			apply(key)
		end
	end
	option("Quick setup", { kind = "info", title = "Right now", fn = function()
		return Logic.visMeter(fpsNow(), pingNow())
	end })
	option("Quick setup", { kind = "button", title = "Set up for AFK", hint = "Everything that saves power, black screen included", fn = function()
		for _, key in Logic.VIS_AFK do
			Ctx.set(key, true)
		end
		return ("Done. The screen turns black after %d min without you"):format(CFG.VisBlackAfter)
	end })
	option("Quick setup", { kind = "button", title = "Restore normal view", hint = "Switches everything on this tab off", fn = function()
		stop("watch")
		for key, v in normal do
			Ctx.set(key, v)
		end
		for key in features do
			if CFG[key] == true then
				Ctx.set(key, false)
			end
		end
		if canCap then
			Ctx.set("VisFps", "Off")
		end
		return "The game looks normal again"
	end })

	if canCap then
		option("More FPS", { kind = "choice", key = "VisFps", default = "Off", title = "FPS limit", hint = "Low saves power, high is smoother", values = { "Off", "15", "30", "60", "120", "240" }, changed = cap })
	end
	toggle("More FPS", "VisLow", "Low graphics", "No shadows, glow, textures and lamps")
	toggle("More FPS", "VisNoEffects", "Hide effects", "No particles, trails and beams")
	toggle("More FPS", "VisNoPlayers", "Hide other players", "Their names too, only for you")

	toggle("AFK screen", "VisBlack", "Black screen while AFK", "Stops drawing the world, the farm goes on")
	option("AFK screen", { kind = "slider", key = "VisBlackAfter", default = 5, min = 1, max = 30, step = 1, unit = "min", title = "Turn black after", hint = "Minutes without mouse or keyboard", needs = "VisBlack" })
	if canCap then
		option("AFK screen", { kind = "choice", key = "VisBlackFps", default = "Same", title = "FPS while black", hint = "Very low can slow the farm a little", values = { { "Same", "No change" }, "15", "30", "60" }, needs = "VisBlack", changed = cap })
	end
	option("AFK screen", { kind = "button", title = "Show it now", hint = "Click anywhere to come back", fn = function()
		task.wait(0.3) -- the click on the button must not wake it at once
		start("black")
	end })

	toggle("Less clutter", "VisNoGui", "Hide game windows", "Buttons and numbers of the game, not this panel")
	if api.POPUPS and #api.POPUPS > 0 then
		toggle("Less clutter", "VisNoPopups", "Hide pop-ups", "Windows that open by themselves")
	end
	toggle("Less clutter", "VisMute", "Mute game sounds", "Music, clicks and steps")

	toggle("Extra view", "VisBright", "Full bright", "Always day, no fog and no shadows")
	toggle("Extra view", "VisStats", "Show ping and FPS")
	option("Extra view", { kind = "choice", key = "VisStatsCorner", default = "Bottom left", title = "Corner", values = { "Bottom left", "Bottom right", "Top left", "Top right" }, needs = "VisStats", changed = again("VisStats") })
	option("Extra view", { kind = "multi", key = "VisStatsMore", default = { Players = true, Position = true, Clock = true }, title = "Also show", values = { "Players", "Position", "Clock" }, needs = "VisStats", changed = again("VisStats") })

	option("Free camera", { tab = "Player", kind = "choice", key = "CamMode", default = "Normal", title = "Camera", hint = "Look around while the farm goes on", values = { "Normal", "Free" }, changed = camera })
	option("Free camera", { tab = "Player", kind = "slider", key = "CamSpeed", default = 60, min = 10, max = 300, step = 10, title = "Free camera speed", hint = "WASD, E up, Q down, Shift faster, right mouse to look" })
	CFG.CamMode = "Normal" -- never after a new start: the player would come back to a camera that does not follow

	-- for 93_looks and for the parts of a game
	;(Ctx :: any).Vis = { features = features, wants = wants, normal = normal, start = start, stop = stop, apply = apply, again = again, loop = loop, hold = hold, rule = rule, screen = screen,
		new = new, label = label, put = put, option = option, toggle = toggle, say = say, black = black, own = OWN, bold = BOLD }

	-- Farm.stop() disconnects everything in Ctx.conns, so this puts the game back as it was
	table.insert(Ctx.conns, { Disconnect = function()
		ready = false
		local keys = {}
		for key in live do
			table.insert(keys, key)
		end
		for _, key in keys do
			stop(key)
		end
		cap()
		if meter.conn then
			meter.conn:Disconnect()
			meter.conn = nil
		end
	end } :: any)
	task.spawn(function() -- what was on last time: once the game has built its map and windows
		Ctx.waitFor(function()
			local ok, loaded = pcall(function(): any
				return (game :: any):IsLoaded()
			end)
			return not Farm.alive or (not ok or loaded == true) and Ctx.character() ~= nil
		end, 30, 0.5)
		if not Farm.alive then
			return
		end
		ready = true
		cap()
		for key in features do
			if key ~= "black" and key ~= "free" then
				apply(key)
			end
		end
	end)
end
end)

-- ==================== 93_looks.luau ====================
Ctx.part("93_looks", function()
-- Tab Visuals, second half: what a general script hub brings along. Players through walls, watch a player, picture colours, fog, shadows,
-- a see-through map, the look of the own character, a crosshair, chat and player list. Built on the switches of 92_visuals (Ctx.Vis).
-- Only this screen changes: nothing is sent, nothing of the game is deleted, everything is off by default.
do
	local V: any = (Ctx :: any).Vis
	local Lighting: any = game:GetService("Lighting")
	local WS: any = Workspace
	local Run: any = RunService
	local all: any = Players
	local new, put, features = V.new, V.put, V.features
	local older = table.clone(features)
	local COLORS: any = {
		Blue = Color3.fromRGB(92, 170, 255),
		Green = Color3.fromRGB(95, 214, 139),
		Yellow = Color3.fromRGB(250, 214, 90),
		Orange = Color3.fromRGB(255, 160, 80),
		Red = Color3.fromRGB(255, 95, 105),
		Pink = Color3.fromRGB(255, 130, 200),
		Purple = Color3.fromRGB(175, 135, 255),
		White = Color3.fromRGB(245, 246, 250),
	}
	local function color(key): any
		return COLORS[CFG[key]] or Color3.fromHSV(os.clock() * 0.15 % 1, 0.65, 1)
	end
	local function paint(alive, key, name, fn) -- colours that move are painted ten times a second, the others once
		fn(color(key))
		if CFG[key] == "Rainbow" then
			V.loop(alive, 0.1, name, function()
				if not V.black.on then
					fn(color(key))
				end
			end)
		end
	end

	-- other players ------------------------------------------------------------------------------------
	local function bodyOf(p): (any, any, any)
		local char = p.Character
		local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head"))
		return char, root, char and char:FindFirstChildOfClass("Humanoid")
	end
	local friends: any = {} -- player -> true, false, or nil while Roblox is still asked
	local function friend(p): boolean
		if CFG.VisEspFriends ~= true then
			return false
		elseif friends[p] == nil then
			friends[p] = false
			task.spawn(function()
				local ok, yes = pcall(function(): any
					return (LocalPlayer :: any):IsFriendsWith(p.UserId)
				end)
				friends[p] = ok and yes == true
			end)
		end
		return friends[p]
	end
	local function colorOf(p, far): any -- far in studs
		if friend(p) then
			return COLORS.Green
		elseif CFG.VisEspColor == "By distance" then -- red = next to you, green = 500 studs and more
			return Color3.fromHSV(math.clamp(far / 500, 0, 1) * 0.33, 0.7, 1)
		end
		return color("VisEspColor")
	end
	local function numbers(p): string -- the board of the game (leaderstats)
		local board = p:FindFirstChild("leaderstats")
		local list = {}
		for _, v in board and board:GetChildren() or {} do
			if v:IsA("ValueBase") then
				table.insert(list, { name = v.Name, value = v.Value, main = v:FindFirstChild("IsPrimary") ~= nil })
			end
		end
		return Logic.espStats(list, 3)
	end
	local function join2(line, from, to, thick) -- a frame as a line between two points of the screen
		local d = to - from
		line.Position = UDim2.fromOffset((from.X + to.X) / 2, (from.Y + to.Y) / 2)
		line.Size = UDim2.fromOffset(d.Magnitude, thick)
		line.Rotation = math.deg(math.atan2(d.Y, d.X))
	end
	features.VisEsp = function(undo, alive)
		local s = V.screen(undo, 4)
		local tags: any = {} -- player -> what is drawn for them
		local function shows(name): boolean
			return Ctx.allowed("VisEspShow", name)
		end
		local function drop(p)
			local t = tags[p]
			if t then
				tags[p] = nil
				for _, inst in t.own do
					inst:Destroy()
				end
			end
		end
		undo(function()
			for p in table.clone(tags) do
				drop(p)
			end
		end)
		local function make(p, char, root)
			local t: any = { char = char, root = root, own = {}, tint = {}, bones = {} }
			tags[p] = t
			local function keep(inst, prop: string?): any
				table.insert(t.own, inst)
				if prop then
					table.insert(t.tint, { inst, prop })
				end
				return inst
			end
			local function stroke(name): any
				return keep(new("Frame", { Name = name, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Visible = false }, s), "BackgroundColor3")
			end
			if shows("Outline") then
				local h = keep(new("Highlight", { Name = V.own, FillTransparency = 0.75, OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, Adornee = char }, s), "OutlineColor")
				table.insert(t.tint, { h, "FillColor" })
			end
			if shows("Name") or shows("Stats") or shows("Distance") or shows("Health") then
				local g = keep(new("BillboardGui", { Name = "Tag", AlwaysOnTop = true, LightInfluence = 0, Size = UDim2.fromOffset(300, 64), StudsOffsetWorldSpace = Vector3.new(0, 4.6, 0), Adornee = root }, s))
				local list: any = { SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Bottom, Padding = UDim.new(0, 2) }
				new("UIListLayout", list, g)
				if shows("Name") then
					local name = p.DisplayName
					local l = V.label(g, { LayoutOrder = 1, TextSize = 16, Font = V.bold, Size = UDim2.new(1, 0, 0, 18), TextStrokeTransparency = 0.4, Text = type(name) == "string" and name ~= "" and name or p.Name })
					table.insert(t.tint, { l, "TextColor3" })
				end
				if shows("Stats") then
					t.stats = V.label(g, { LayoutOrder = 2, TextSize = 13, Size = UDim2.new(1, 0, 0, 15), TextStrokeTransparency = 0.4 })
				end
				if shows("Distance") then
					t.far = V.label(g, { LayoutOrder = 3, TextSize = 13, Size = UDim2.new(1, 0, 0, 15), TextStrokeTransparency = 0.4 })
				end
				if shows("Health") then
					local back = new("Frame", { LayoutOrder = 4, BorderSizePixel = 0, BackgroundColor3 = Color3.fromRGB(12, 13, 17), BackgroundTransparency = 0.3, Size = UDim2.fromOffset(64, 5) }, g)
					t.life = new("Frame", { BorderSizePixel = 0, BackgroundColor3 = COLORS.Green, Size = UDim2.fromScale(1, 1) }, back)
				end
			end
			if shows("Box") then -- its size is in studs, so it grows and shrinks by itself
				local g = keep(new("BillboardGui", { Name = "Box", AlwaysOnTop = true, LightInfluence = 0, Size = UDim2.fromScale(4.4, 6.2), Adornee = root }, s))
				local f = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(2, 2), Size = UDim2.new(1, -4, 1, -4) }, g)
				table.insert(t.tint, { new("UIStroke", { Thickness = 1.5 }, f), "Color" })
			end
			if shows("Line") then
				t.line = stroke("Line")
			end
			if shows("Skeleton") then
				for _, pair in Logic.ESP_BONES[char:FindFirstChild("UpperTorso") and "R15" or "R6"] do
					local a, b = char:FindFirstChild(pair[1]), char:FindFirstChild(pair[2])
					if a and b then
						table.insert(t.bones, { a, b, stroke("Bone") })
					end
				end
			end
			if shows("Arrow") then
				t.arrow = keep(new("Frame", { Name = "Arrow", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(20, 20), Visible = false }, s))
				for _, side in { -1, 1 } do
					local bar = new("Frame", { BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, side * 4, 0.5, 0), Size = UDim2.fromOffset(13, 4), Rotation = side * 45 }, t.arrow)
					new("UICorner", { CornerRadius = UDim.new(1, 0) }, bar)
					table.insert(t.tint, { bar, "BackgroundColor3" })
				end
			end
			return t
		end
		V.loop(alive, 0.25, "players", function()
			if V.black.on then
				return
			end
			local cam = WS.CurrentCamera
			local here = cam and cam.CFrame.Position
			local still = {}
			for _, p in all:GetPlayers() do
				local char, root, hum = bodyOf(p)
				local far = p ~= LocalPlayer and root and here and (root.Position - here).Magnitude
				if far and far <= CFG.VisEspFar then
					still[p] = true
					local t = tags[p]
					if t and (t.char ~= char or t.root ~= root) then -- a new body after a respawn
						drop(p)
						t = nil
					end
					t = t or make(p, char, root)
					if t.far then
						put(t.far, "Text", ("%d studs"):format(math.floor(far + 0.5)))
					end
					if t.stats then
						local text = numbers(p)
						put(t.stats, "Text", text)
						put(t.stats, "Visible", text ~= "")
					end
					if t.life then
						local share = hum and hum.MaxHealth > 0 and math.clamp(hum.Health / hum.MaxHealth, 0, 1) or 1
						put(t.life, "Size", UDim2.fromScale(share, 1))
						put(t.life, "BackgroundColor3", share > 0.6 and COLORS.Green or share > 0.3 and COLORS.Yellow or COLORS.Red)
					end
					local c = colorOf(p, far)
					for _, x in t.tint do
						put(x[1], x[2], c)
					end
				end
			end
			for p in table.clone(tags) do
				if not still[p] then
					drop(p)
				end
			end
		end)
		if not (shows("Line") or shows("Skeleton") or shows("Arrow")) then
			return
		end
		local c = Run.RenderStepped:Connect(function() -- these follow the camera, so on every frame
			local cam = WS.CurrentCamera
			if V.black.on or not cam then
				return
			end
			local size, eye = cam.ViewportSize, cam.CFrame
			local low = Vector2.new(size.X / 2, size.Y)
			for _, t in tags do
				if t.root.Parent then
					local at, seen = cam:WorldToViewportPoint(t.root.Position - Vector3.new(0, 3, 0))
					if t.line then
						put(t.line, "Visible", seen)
						if seen then
							join2(t.line, low, Vector2.new(at.X, at.Y), 1.5)
						end
					end
					for _, bone in t.bones do
						local ok = seen and bone[1].Parent ~= nil and bone[2].Parent ~= nil
						if ok then
							local a, seenA = cam:WorldToViewportPoint(bone[1].Position)
							local b, seenB = cam:WorldToViewportPoint(bone[2].Position)
							ok = seenA and seenB
							if ok then
								join2(bone[3], Vector2.new(a.X, a.Y), Vector2.new(b.X, b.Y), 2)
							end
						end
						put(bone[3], "Visible", ok)
					end
					if t.arrow then
						put(t.arrow, "Visible", not seen)
						if not seen then
							local way = t.root.Position - eye.Position
							local side, ahead = Logic.espTurn(eye.LookVector.X, eye.LookVector.Z, way.X, way.Z)
							local x, y, turn = Logic.espArrow(side, ahead, size.X, size.Y)
							t.arrow.Position = UDim2.fromOffset(x, y)
							t.arrow.Rotation = turn
						end
					end
				end
			end
		end)
		undo(function()
			c:Disconnect()
		end)
	end

	-- radar: seen from above, up = where the camera looks -------------------------------------------------
	local CORNERS: any = { ["Bottom left"] = { 0, 1, 12, -52 }, ["Bottom right"] = { 1, 1, -12, -52 }, ["Top left"] = { 0, 0, 12, 104 }, ["Top right"] = { 1, 0, -12, 104 } } -- room for ping and FPS
	features.VisRadar = function(undo, alive)
		local s = V.screen(undo, 45)
		local at = CORNERS[CFG.VisRadarCorner] or CORNERS["Bottom right"]
		local px = CFG.VisRadarSize
		local round = UDim.new(1, 0)
		local plate = new("Frame", { Name = "Radar", BorderSizePixel = 0, BackgroundColor3 = Color3.fromRGB(12, 13, 17), BackgroundTransparency = 0.25, AnchorPoint = Vector2.new(at[1], at[2]), Position = UDim2.new(at[1], at[3], at[2], at[4]), Size = UDim2.fromOffset(px, px) }, s)
		new("UICorner", { CornerRadius = round }, plate)
		new("UIStroke", { Color = COLORS.White, Transparency = 0.7, Thickness = 1.5 }, plate)
		local ring = new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.5, 0.5) }, plate)
		new("UICorner", { CornerRadius = round }, ring)
		new("UIStroke", { Color = COLORS.White, Transparency = 0.88, Thickness = 1 }, ring)
		local function dot(d, c): any
			local f = new("Frame", { Name = "Dot", BorderSizePixel = 0, BackgroundColor3 = c, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(d, d) }, plate)
			new("UICorner", { CornerRadius = round }, f)
			return f
		end
		dot(8, COLORS.White)
		local nose = dot(3, COLORS.White) -- where I look
		nose.Position = UDim2.new(0.5, 0, 0.5, -9)
		local dots: any = {}
		V.loop(alive, 0.1, "radar", function()
			local cam = WS.CurrentCamera
			local _, root = Ctx.character()
			if V.black.on or not cam or not root then
				return
			end
			local look, still = cam.CFrame.LookVector, {}
			for _, p in all:GetPlayers() do
				local _, there = bodyOf(p)
				if p ~= LocalPlayer and there then
					still[p] = true
					local way = there.Position - root.Position
					local side, ahead = Logic.espTurn(look.X, look.Z, way.X, way.Z)
					local x, y, out = Logic.espRadar(side, ahead, CFG.VisRadarFar, px / 2 - 8)
					local f = dots[p] or dot(9, COLORS.White)
					dots[p] = f
					f.Position = UDim2.new(0.5, x, 0.5, y)
					put(f, "BackgroundColor3", colorOf(p, way.Magnitude))
					put(f, "BackgroundTransparency", out and 0.55 or 0)
				end
			end
			for p, f in table.clone(dots) do
				if not still[p] then
					dots[p] = nil
					f:Destroy()
				end
			end
		end)
	end

	-- the camera on somebody else: the farm moves the character directly, so it goes on
	local watched: any = nil
	features.watch = function(undo, alive)
		local cam = WS.CurrentCamera
		undo(function()
			watched = nil
			local _, _, hum = Ctx.character()
			local now = WS.CurrentCamera
			if now and hum then
				now.CameraSubject = hum
			end
		end)
		if (CFG :: any).CamMode ~= nil and (CFG :: any).CamMode ~= "Normal" then -- a moving camera has no subject
			Ctx.set("CamMode", "Normal")
		end
		V.loop(alive, 0.3, "watch", function()
			local _, _, hum = bodyOf(watched)
			if watched.Parent ~= all or not hum then
				V.say(("%s is gone, back to you"):format(watched.Name), "info")
				task.defer(V.stop, "watch")
				return
			end
			cam = WS.CurrentCamera
			if cam then
				put(cam, "CameraSubject", hum) -- Roblox sets it back after our own respawn
			end
		end)
	end
	local function nobody(): string
		return "Nobody else is close enough to be seen"
	end
	local function watchNext(): string
		local names, by = {}, {}
		for _, p in all:GetPlayers() do
			local _, root, hum = bodyOf(p)
			if p ~= LocalPlayer and root and hum then
				table.insert(names, p.Name)
				by[p.Name] = p
			end
		end
		table.sort(names)
		local name = Logic.lookNext(names, watched and watched.Name)
		V.stop("watch")
		if not name then
			return nobody()
		end
		watched = by[name]
		V.start("watch")
		return "You are watching " .. name
	end
	local function goThere(): any
		local _, root = nil :: any, nil :: any
		if watched then
			_, root = bodyOf(watched)
		end
		local go = (Ctx :: any).visitPoint -- 91_player: jumps there and gives the farm a break
		if not watched or not root then
			return "Watch a player first"
		elseif not go then
			return "Teleports are not there"
		end
		local name = watched.Name
		local feet = root.Position + Vector3.new(4, -3, 0)
		V.stop("watch")
		return go(name, feet)
	end

	-- picture: own effects at the camera, so the effects of the game stay as they are ----------------------
	local function lens(undo, alive, class, props): any
		local e = new(class, props, WS.CurrentCamera)
		undo(function()
			e:Destroy()
		end)
		V.loop(alive, 1, "picture", function() -- the game may make a new camera
			if WS.CurrentCamera and e.Parent ~= WS.CurrentCamera then
				e.Parent = WS.CurrentCamera
			end
		end)
		return e
	end
	features.look = function(undo, alive)
		local m = Logic.lookMix(CFG.VisLook, CFG.VisLookPower, CFG.VisGain)
		lens(undo, alive, "ColorCorrectionEffect", { Name = V.own, Saturation = m.sat, Contrast = m.con, Brightness = m.bright, TintColor = Color3.fromRGB(m.tint[1], m.tint[2], m.tint[3]) })
	end
	V.wants.look = function()
		return CFG.VisLook ~= "Normal" or CFG.VisGain ~= 0
	end
	features.VisGlow = function(undo, alive)
		lens(undo, alive, "BloomEffect", { Name = V.own, Intensity = 0.7, Size = 30, Threshold = 1.1 })
	end
	features.VisBlur = function(undo, alive)
		lens(undo, alive, "DepthOfFieldEffect", { Name = V.own, FocusDistance = 25, InFocusRadius = 40, NearIntensity = 0, FarIntensity = 0.45 })
	end

	-- world ------------------------------------------------------------------------------------------------
	features.VisNoFog = function(undo)
		V.hold(undo, Lighting, "FogEnd", 100000)
		V.hold(undo, Lighting:FindFirstChildOfClass("Atmosphere"), "Density", 0)
	end
	features.VisNoShadow = function(undo)
		V.hold(undo, Lighting, "GlobalShadows", false)
	end
	features.VisXray = function(undo, alive)
		-- only the modifier of this client: Transparency itself stays what the game wrote
		V.rule(undo, alive, { "MeshPart", "Part", "UnionOperation", "WedgePart" }, "LocalTransparencyModifier", CFG.VisXrayPower / 100, function(inst)
			local m = inst:FindFirstAncestorOfClass("Model")
			while m do
				if m:FindFirstChildOfClass("Humanoid") then -- players and figures stay solid
					return true
				end
				m = m:FindFirstAncestorOfClass("Model")
			end
			return false
		end)
	end

	-- own character: made again after every respawn --------------------------------------------------------
	local function wear(undo, alive, name, make)
		local at: any, made: any = nil, {}
		local function off()
			for _, inst in made do
				inst:Destroy()
			end
			made = {}
		end
		undo(off)
		V.loop(alive, 0.5, name, function()
			local body, root = Ctx.character()
			if body == at and (not body or made[1] and made[1].Parent) then
				return
			end
			off()
			at = body
			if body then
				make(body, root, function(class, props, parent)
					local inst = new(class, props, parent)
					table.insert(made, inst)
					return inst
				end)
			end
		end)
		return function(fn) -- for every piece that is worn now
			for _, inst in made do
				fn(inst)
			end
		end
	end
	features.VisMeGlow = function(undo, alive)
		local s = V.screen(undo, 3)
		local each = wear(undo, alive, "glow", function(body, _, add)
			add("Highlight", { Name = V.own, FillTransparency = 0.6, OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.Occluded, Adornee = body, FillColor = color("VisMeColor"), OutlineColor = color("VisMeColor") }, s)
		end)
		paint(alive, "VisMeColor", "glow colour", function(c)
			each(function(h)
				h.FillColor, h.OutlineColor = c, c
			end)
		end)
	end
	features.VisTrail = function(undo, alive)
		local each = wear(undo, alive, "trail", function(_, root, add)
			local a = add("Attachment", { Name = V.own, Position = Vector3.new(0, 1.6, 0) }, root)
			local b = add("Attachment", { Name = V.own, Position = Vector3.new(0, -2.4, 0) }, root)
			-- MaxLength: the farm teleports, without it a line would cross the whole map
			add("Trail", { Name = V.own, Attachment0 = a, Attachment1 = b, Lifetime = 0.9, MaxLength = 60, FaceCamera = true, LightEmission = 0.7, Transparency = NumberSequence.new(0.25, 1), Color = ColorSequence.new(color("VisMeColor")) }, root)
		end)
		paint(alive, "VisMeColor", "trail colour", function(c)
			each(function(t)
				if t:IsA("Trail") then
					t.Color = ColorSequence.new(c)
				end
			end)
		end)
	end
	features.VisLamp = function(undo, alive)
		wear(undo, alive, "light", function(_, root, add)
			add("PointLight", { Name = V.own, Range = 45, Brightness = 2, Shadows = false }, root)
		end)
	end

	-- screen -------------------------------------------------------------------------------------------------
	features.VisCross = function(undo, alive)
		local s = V.screen(undo, 60)
		local bars = {}
		for _, b in Logic.lookCross(CFG.VisCrossStyle, CFG.VisCrossSize) do
			local f = new("Frame", { BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, b[1], 0.5, b[2]), Size = UDim2.fromOffset(b[3], b[4]) }, s)
			new("UIStroke", { Color = Color3.new(0, 0, 0), Transparency = 0.5, Thickness = 1 }, f) -- to be seen on a white floor too
			if CFG.VisCrossStyle == "Dot" then
				new("UICorner", { CornerRadius = UDim.new(1, 0) }, f)
			end
			table.insert(bars, f)
		end
		paint(alive, "VisCrossColor", "crosshair", function(c)
			for _, f in bars do
				f.BackgroundColor3 = c
			end
		end)
	end
	local function core(kind)
		return function(undo, alive)
			local place: any = game:GetService("StarterGui")
			local was = place:GetCoreGuiEnabled(kind)
			if was then -- else the game hides it itself and it stays hidden
				undo(function()
					place:SetCoreGuiEnabled(kind, true)
				end)
			end
			V.loop(alive, 2, "Roblox windows", function()
				if place:GetCoreGuiEnabled(kind) then
					place:SetCoreGuiEnabled(kind, false)
				end
			end)
		end
	end
	if not V.noCore then -- set when another part of this game has these two switches already
		features.VisNoChat = core(Enum.CoreGuiType.Chat)
		features.VisNoList = core(Enum.CoreGuiType.PlayerList)
	end

	-- the options ----------------------------------------------------------------------------------------------
	local option, toggle, again = V.option, V.toggle, V.again
	local function both(...) -- one colour for two switches
		local keys = { ... }
		return function()
			for _, key in keys do
				again(key)()
			end
		end
	end
	local P = "Players through walls"
	toggle(P, "VisEsp", "See other players", "Through every wall, only on your screen")
	option(P, { kind = "multi", key = "VisEspShow", default = { Box = true, Line = true, Skeleton = true }, title = "Show", values = { "Name", "Stats", "Distance", "Health", "Outline", "Arrow", "Skeleton", "Box", "Line" }, needs = "VisEsp", changed = again("VisEsp") })
	option(P, { kind = "choice", key = "VisEspColor", default = "Blue", title = "Colour", hint = "By distance: red is close, green is far", values = Logic.ESP_COLORS, needs = "VisEsp" })
	option(P, { kind = "toggle", key = "VisEspFriends", default = true, title = "Friends in green", needs = "VisEsp" })
	option(P, { kind = "slider", key = "VisEspFar", default = 2000, min = 100, max = 10000, step = 100, title = "Up to", hint = "Studs away from you", needs = "VisEsp" })

	local R = "Player radar"
	toggle(R, "VisRadar", "Radar", "Everybody around you, seen from above")
	option(R, { kind = "slider", key = "VisRadarFar", default = 400, min = 50, max = 3000, step = 50, title = "Reach", hint = "Studs to its rim", needs = "VisRadar" })
	option(R, { kind = "slider", key = "VisRadarSize", default = 160, min = 100, max = 300, step = 10, unit = "px", title = "Size", needs = "VisRadar", changed = again("VisRadar") })
	option(R, { kind = "choice", key = "VisRadarCorner", default = V.radarCorner or "Bottom right", title = "Corner", values = { "Bottom left", "Bottom right", "Top left", "Top right" }, needs = "VisRadar", changed = again("VisRadar") })

	local G = "Watch a player"
	option(G, { kind = "info", title = "You see", fn = function()
		return watched and watched.Name or "yourself"
	end })
	option(G, { kind = "button", title = "Next player", hint = "Your farm goes on meanwhile", fn = watchNext })
	option(G, { kind = "button", title = "Go to that player", hint = "The farm takes a break, then goes on", fn = goThere })
	option(G, { kind = "button", title = "Back to me", fn = function()
		V.stop("watch")
		return "The camera is on you"
	end })

	local C = "Picture"
	option(C, { kind = "choice", key = "VisLook", default = "Normal", title = "Colours", values = { "Normal", "Vivid", "Warm", "Cold", "Cinema", "Black and white", "Night vision" }, changed = again("look") })
	option(C, { kind = "slider", key = "VisLookPower", default = 70, min = 10, max = 100, step = 5, unit = "%", title = "Strength", hint = "Of the colours above", changed = again("look") })
	option(C, { kind = "slider", key = "VisGain", default = 0, min = -50, max = 50, step = 5, unit = "%", title = "Brightness", hint = "0 is the game's own", changed = again("look") })
	toggle(C, "VisGlow", "Soft glow", "Bright things shine")
	toggle(C, "VisBlur", "Blur the distance", "Sharp close to you, soft far away")

	local W = "World"
	toggle(W, "VisNoFog", "No fog", "Look as far as the map goes")
	toggle(W, "VisNoShadow", "No shadows")
	toggle(W, "VisXray", "See-through map", "Walls and floors like glass, players stay solid")
	option(W, { kind = "slider", key = "VisXrayPower", default = 60, min = 20, max = 95, step = 5, unit = "%", title = "How clear", needs = "VisXray", changed = again("VisXray") })

	local M = "My character"
	toggle(M, "VisMeGlow", "Coloured outline")
	toggle(M, "VisTrail", "Trail behind me")
	option(M, { kind = "choice", key = "VisMeColor", default = "Rainbow", title = "Colour", hint = "Of outline and trail", values = Logic.LOOK_COLORS, changed = both("VisMeGlow", "VisTrail") })
	toggle(M, "VisLamp", "Light around me", "For dark places")

	local S = "Crosshair"
	toggle(S, "VisCross", "Crosshair", "In the middle of the screen")
	option(S, { kind = "choice", key = "VisCrossStyle", default = "Gap", title = "Shape", values = { "Gap", "Gap and dot", "Cross", "Dot" }, needs = "VisCross", changed = again("VisCross") })
	option(S, { kind = "slider", key = "VisCrossSize", default = 24, min = 8, max = 80, step = 2, unit = "px", title = "Size", needs = "VisCross", changed = again("VisCross") })
	option(S, { kind = "choice", key = "VisCrossColor", default = "Green", title = "Colour", values = Logic.LOOK_COLORS, needs = "VisCross", changed = again("VisCross") })

	if not V.noCore then
		toggle("Less clutter", "VisNoChat", "Hide the chat")
		toggle("Less clutter", "VisNoList", "Hide the player list")
	end

	do -- the cards stand in the order of the options: other players come right after the quick setup
		local list, mine, at = Ctx.options :: any, {}, 0
		for i = #list, 1, -1 do
			local x = list[i]
			if x.tab == "Visuals" and (x.section == P or x.section == R or x.section == G) then
				table.insert(mine, 1, table.remove(list, i))
			end
		end
		for i, x in list do
			if x.tab == "Visuals" and x.section == "Quick setup" then
				at = i
			end
		end
		for i, x in mine do
			table.insert(list, at + i, x)
		end
	end

	V.normal.VisLook, V.normal.VisGain = "Normal", 0 -- what "Restore normal view" sets back besides the switches
	-- a script loaded into a running game: 92_visuals has already switched on what was saved, before the switches of this part were there
	for key in features do
		if not older[key] then
			V.apply(key)
		end
	end
end
end)

-- ==================== 93_server.luau ====================
Ctx.part("93_server", function()
--[[ Tab Server: rejoin, change server, join again after a lost connection, messages to the player's own Discord webhook, status text, unload.
	Nothing here runs by itself: rejoin is off, reports are off, and without an address nothing is sent.
	Tested on the bench only, not verified live: teleports by button, rejoin after a kick, Discord. Tell the player that until it was seen once.

	What the messages say comes from Ctx.REPORT (see 90_report): marks = milestones, money = the first one is in every message. Fields of a mark for this part:
	run = true      the big reset. Switch "Resets"
	record = true   only a better number is news, and nothing is said during a run (Ctx.inRun): a dungeon room, a wave. Switch "Records"
	best = path or function   the highest ever, when the game keeps it: getting levels back after a reset is no news, also right after a start
	say = function(what, value) return "Rebirth 3 reached" end   what = the number, or the name in a list. Without it "<Name> <number> reached"
	Files: <slug>_webhook.json (the address, nowhere else), <slug>_rejoins.json (so that "5 an hour" holds over a change of the server) ]]
do
	local TeleportService = game:GetService("TeleportService") :: any
	local GuiService = game:GetService("GuiService") :: any
	local GAME: any = Ctx.GAME
	local SLUG = tostring(GAME.slug)
	local api: any = Ctx -- fields that other parts may or may not set
	local rules = Logic.SERVER
	local most = #rules.waits -- rejoins an hour
	local genv: any = (getgenv and getgenv()) or _G
	local loadedAt = os.clock()

	-- an executor function by any of its names, looked up when it is needed
	local function tool(...): any
		for _, name in { ... } do
			local ok, f = pcall(function()
				return genv[name]
			end)
			if ok and type(f) == "function" then
				return f
			end
		end
		return nil
	end
	-- the game's own functions can leave this thread without the right to touch Roblox's windows (seen live)
	local function rights()
		local set = setthreadidentity or tool("setthreadidentity", "setidentity")
		if set then
			pcall(set, 8)
		end
	end
	local function say(text, kind: string?)
		local hub = api.Hub
		if hub and hub.notify then
			pcall(hub.notify, text, kind or "info")
		end
	end
	local function readTable(file): any
		local ok, t = pcall(function()
			return isfile and isfile(file) and HttpService:JSONDecode(readfile(file)) or nil
		end)
		return ok and type(t) == "table" and t or {}
	end
	local function writeTable(file, t)
		pcall(function()
			if writefile then
				writefile(file, HttpService:JSONEncode(t))
			end
		end)
	end
	-- One web request in its own thread, given up after `seconds`: nothing here may hold up the farm. nil = no answer.
	-- The error text is dropped on purpose, it can contain the address
	local function fetch(o, seconds): any
		local done, res = false, nil :: any
		task.spawn(function()
			local ok, r = pcall(function(): any
				local send = request or http_request or tool("request", "http_request") or (syn and syn.request)
				if send then
					return send(o)
				elseif o.Method == "GET" then
					return { StatusCode = 200, Body = (game :: any):HttpGet(o.Url) }
				end
				return nil
			end)
			res = ok and type(r) == "table" and r or nil
			done = true
		end)
		Ctx.waitFor(function()
			return done or not Farm.alive
		end, seconds, 0.1)
		return res
	end
	local function decode(body): any
		local ok, t = pcall(function()
			return HttpService:JSONDecode(body)
		end)
		return ok and type(t) == "table" and t or nil
	end
	local function private()
		return { LocalPlayer.Name, LocalPlayer.DisplayName or "", LocalPlayer.UserId, game.JobId } :: { any }
	end
	local function privateServer()
		local ok, id = pcall(function()
			return (game :: any).PrivateServerId
		end)
		return ok and type(id) == "string" and id ~= ""
	end
	local function playersHere()
		return #Players:GetPlayers()
	end

	-- teleports ------------------------------------------------------------------------------
	local move: any = { busy = false, startedAt = nil, failed = false }
	pcall(function()
		Ctx.bind(TeleportService.TeleportInitFailed, function(player)
			if player == nil or player == LocalPlayer then
				move.failed, move.startedAt = true, nil
			end
		end)
	end)
	pcall(function()
		Ctx.bind((LocalPlayer :: any).OnTeleport, function(state)
			if state == Enum.TeleportState.Failed then
				move.failed, move.startedAt = true, nil
			else -- ours or one of the game's own
				move.startedAt = os.clock()
			end
		end)
	end)
	local function onTheWay()
		return move.startedAt ~= nil and os.clock() - move.startedAt < 40
	end
	-- The script comes along to the next server the same way as after the game's own reconnects: the autostart file (live/boot_head.luau) queues itself
	-- once per server. When this copy was started by hand, the same line is queued here. Two of them do no harm, that file runs once per server.
	local AUTOSTART = SLUG .. "_autostart.luau"
	local queued = false
	local function comeAlong() -- true when the script will be there on the next server
		local boot = genv.ScriptFarmBoot
		if queued or (type(boot) == "table" and boot.slug == SLUG and (boot.game == game or (game.JobId ~= "" and boot.job == game.JobId))) then
			return true
		end
		queued = pcall(function()
			local queueNext = queue_on_teleport or queueonteleport or tool("queue_on_teleport", "queueonteleport") or (syn and syn.queue_on_teleport)
			assert(queueNext and isfile(AUTOSTART))
			queueNext(('pcall(function() assert(loadstring(readfile("%s")))("teleport queue") end)'):format(AUTOSTART))
		end)
		return queued
	end
	-- one try; false when Roblox refused it. Success ends this script together with the server
	local function travel(fn)
		move.failed, move.startedAt = false, nil
		if not pcall(fn) then
			return false
		end
		Ctx.waitFor(function()
			return move.failed or not Farm.alive
		end, 25, 0.1)
		return not move.failed
	end
	local function anyServer()
		return travel(function()
			TeleportService:Teleport(game.PlaceId, LocalPlayer)
		end)
	end
	local function oneServer(id)
		return travel(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, id, LocalPlayer)
		end)
	end
	local function closeError() -- the "teleport failed" window of a try that is followed by another one
		rights()
		pcall(function()
			GuiService:ClearError()
		end)
	end
	-- runs one of the buttons: a single teleport at a time. fn returns a text when the player stays here
	local function leave(fn): (string?, string?)
		if move.busy or onTheWay() then
			return "Already on the way", "info"
		end
		move.busy = true
		Ctx.saveSettings()
		local ok, text = pcall(fn)
		move.busy = false
		if not ok then
			return "That did not work, try again", "bad"
		end
		return text, "bad"
	end
	local function announce(text)
		local again = comeAlong()
		say(text .. (again and "" or ". Start the script again there"), again and "info" or "warn")
	end
	local FULL = "Roblox refused the teleport. Try again in a minute"

	local function serverList(): any -- the public servers of this place, the emptiest first, or nil
		local r = fetch({
			Url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&excludeFullGames=true&limit=100"):format(game.PlaceId),
			Method = "GET",
		}, 15)
		local t = r and type(r.Body) == "string" and decode(r.Body)
		return t and type(t.data) == "table" and t.data or nil
	end
	local function tryServers(list)
		for i = 1, math.min(#list, 3) do -- a server can fill up or close between the list and the teleport
			if i > 1 then
				closeError()
			end
			if oneServer(list[i].id) then
				return true
			end
		end
		return false
	end

	local function rejoin(): string?
		if privateServer() then
			return "Private server: join it again from the game's page"
		end
		announce("Joining this server again")
		if playersHere() > 1 then -- alone, the server closes as soon as we leave
			if oneServer(game.JobId) then
				return nil
			end
			closeError()
		end
		return not anyServer() and FULL or nil
	end
	local function change(): string?
		announce("Looking for another server")
		local list = Logic.pickServers(serverList(), game.JobId, playersHere(), "other", math.random)
		if #list > 0 then
			if tryServers(list) then
				return nil
			end
			closeError()
		end
		return not anyServer() and FULL or nil
	end
	local function smallest(): string?
		say("Looking for the smallest server")
		local all = serverList()
		if not all then
			return "The server list did not load. Try again in a minute"
		end
		local list = Logic.pickServers(all, game.JobId, playersHere(), "small", math.random)
		if #list == 0 then
			return "No emptier server found, you stay here"
		end
		announce(("Joining a server with %d player%s"):format(list[1].playing, list[1].playing == 1 and "" or "s"))
		return not tryServers(list) and FULL or nil
	end
	local function copy(text, done): (string, string)
		local put = setclipboard or toclipboard or tool("setclipboard", "toclipboard")
		if put and pcall(put, text) then
			return done, "good"
		end
		return "This executor cannot copy text", "bad"
	end

	-- join again after a lost connection ---------------------------------------------------------
	local REJOINS = SLUG .. "_rejoins.json" -- survives the change of the server
	local saved = readTable(REJOINS)
	local times, kicks = Logic.lastHour(saved.times, os.time()), Logic.lastHour(saved.kicks, os.time())
	local function keepTimes()
		writeTable(REJOINS, { times = times, kicks = kicks })
	end
	if #times > 0 and os.time() - times[#times] < 180 then
		Ctx.log("joined again after a lost connection")
	end
	local drop: any = { kind = nil, running = false, watching = false }
	local hookProblem: any = nil -- the Discord part below fills it
	local function errorCode(): number?
		rights()
		local ok, code = pcall(function()
			local c = GuiService:GetErrorCode()
			return type(c) == "number" and c or c.Value
		end)
		return ok and type(code) == "number" and code or nil
	end
	local function linked()
		local ok, there = pcall(function()
			return (game:GetService("NetworkClient") :: any):FindFirstChild("ClientReplicator") ~= nil
		end)
		return not ok or there == true
	end
	local function nextWait()
		times = Logic.lastHour(times, os.time())
		return rules.waits[#times + 1]
	end
	local function comeBack()
		if drop.running then
			return
		end
		drop.running = true
		local told = false
		while Farm.alive and CFG.RejoinKick do
			local wait = nextWait()
			if not wait and not told then
				told = true
				Ctx.log(("joined again %d times within an hour: waiting"):format(most))
			end
			local t0 = os.clock()
			repeat
				task.wait(0.25)
			until os.clock() - t0 >= (wait or 10) or not Farm.alive or not CFG.RejoinKick
			if not Farm.alive or not CFG.RejoinKick then
				break
			end
			if not wait or onTheWay() or move.busy then
				continue -- on the way: the game reconnects by itself after some losses, a second teleport would only break that one
			end
			told = false
			table.insert(times, os.time())
			keepTimes()
			comeAlong()
			Ctx.log(("joining again, %d of %d this hour"):format(#times, most))
			move.busy = true
			anyServer()
			move.busy = false
		end
		drop.running = false
	end
	local function look()
		if drop.kind or onTheWay() or not Farm.alive then
			return
		end
		local code = errorCode()
		kicks = Logic.lastHour(kicks, os.time())
		local kind = Logic.dropKind(code, linked(), #kicks)
		if not kind then
			return
		end
		drop.kind = kind
		if code == 267 then
			table.insert(kicks, os.time())
			keepTimes()
		end
		local wait = kind == "kick" and CFG.RejoinKick and nextWait()
		Ctx.log("lost the connection to the server" .. (code and (" (code %d)"):format(code) or "") .. (kind == "stay" and ", not joining again for this reason" or ""))
		local soon = wait and ("Joining again in %d seconds"):format(wait) or nil
		if hookProblem then
			hookProblem("The connection to the server was lost", soon)
		end
		if soon then
			say("Disconnected. " .. soon, "warn")
		end
		if kind == "kick" and CFG.RejoinKick then
			task.spawn(comeBack)
		end
	end
	local function watch() -- only once something needs it
		if drop.watching then
			return
		end
		drop.watching = true
		rights()
		pcall(function()
			Ctx.bind(GuiService.ErrorMessageChanged, function()
				task.delay(0.2, look)
			end)
		end)
		pcall(function()
			local gui = (game:GetService("CoreGui") :: any):FindFirstChild("RobloxPromptGui")
			local overlay = gui and gui:FindFirstChild("promptOverlay")
			if overlay then
				Ctx.bind(overlay.ChildAdded, function(child)
					if child.Name == "ErrorPrompt" then
						task.delay(0.2, look)
					end
				end)
			end
		end)
		task.spawn(function() -- in case neither of them can be heard here
			while Farm.alive do
				task.wait(2)
				if not linked() then
					look()
				end
				if drop.kind == "kick" and CFG.RejoinKick and not drop.running then -- switched on after the connection was lost
					task.spawn(comeBack)
				end
			end
		end)
	end

	-- Discord ----------------------------------------------------------------------------------
	-- The address lives in its own file. CFG.WebhookUrl only ever holds the mask, so settings, profiles, status and report cannot show it
	local HOOK = SLUG .. "_webhook.json"
	local hook: any = { address = "", queue = {}, freeAt = 0, sent = 0, sentAt = 0, tries = 0, dead = false, reported = nil }
	do
		local t = readTable(HOOK)
		local what, address = Logic.hookInput(t.address or "")
		if what == "set" then
			hook.address = address
		end
		hook.reported = tonumber(t.reported)
	end
	local function keepHook()
		writeTable(HOOK, { address = hook.address, reported = hook.reported })
	end
	local function shown()
		return hook.address ~= "" and Logic.HOOK_MASK or ""
	end
	-- the game's numbers
	local function marks(): { any }
		return type(api.REPORT) == "table" and api.REPORT.marks or {}
	end
	local function runMark(): any
		for _, m in marks() do
			if m.run then
				return m
			end
		end
		return nil
	end
	local function value(m): any -- a number (cut to the step of the mark) or { [name] = number }
		local ok, v = pcall(function()
			if m.get then
				return m.get()
			end
			return Ctx.val(m.path)
		end)
		if not ok then
			return nil
		elseif type(v) == "table" then
			local out = {}
			for name, x in v do
				out[tostring(name)] = x == true and 1 or tonumber(x) or 0
			end
			return out
		end
		v = type(v) == "boolean" and (v and 1 or 0) or tonumber(v)
		local step = m.step or 1
		return v and v == v and math.floor(v / step + 1e-9) * step or nil
	end
	local function snapshot()
		local facts, more = {}, 0
		local first = runMark()
		if first then
			table.insert(facts, Logic.capital(first.name) .. " " .. tostring(value(first) or 0))
		end
		for _, m in marks() do
			local v = not m.run and not m.record and more < 3 and value(m)
			if type(v) == "number" then
				more += 1
				table.insert(facts, Logic.capital(m.name) .. " " .. tostring(v))
			end
		end
		local money = type(api.REPORT) == "table" and api.REPORT.money and api.REPORT.money[1] or api.MONEY
		if money then
			table.insert(facts, ("%s %s"):format(tostring(money.name or money.label or "Money"), Logic.fmtLg(Ctx.lg(money.path))))
		end
		local ok, goal = pcall(function()
			return (api.goalText or api.goal)()
		end)
		return {
			name = tostring(GAME.name) .. " farm",
			facts = table.concat(facts, ", "),
			goal = ok and type(goal) == "string" and goal or nil,
			running = Farm.running and Logic.clock(os.clock() - Farm.started) or nil,
		}
	end
	local function push(kind, text, more: string?): any
		if hook.address == "" or hook.dead then
			return nil
		end
		local event = { kind = kind, text = text, more = more }
		table.insert(hook.queue, event)
		if #hook.queue > rules.queue then
			table.remove(hook.queue, 1)
		end
		return event
	end
	local REST = { 10, 60, 300 }
	local SENT = "Sent, look into your Discord channel"
	local function sendNext()
		local address, events = hook.address, {} :: { any }
		while hook.queue[1] and #events < 8 do -- what came up while waiting goes out as one message
			table.insert(events, table.remove(hook.queue, 1))
		end
		local function result(text)
			for _, e in events do
				e.result = text
			end
		end
		local function again(seconds)
			for i = #events, 1, -1 do
				table.insert(hook.queue, 1, events[i])
			end
			hook.freeAt = os.clock() + seconds
		end
		local body = Logic.hookBody(events, snapshot())
		body.embeds[1].description = Logic.cleanText(body.embeds[1].description, private())
		local r = fetch({
			Url = Logic.hookTarget(address),
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode(body),
		}, 20)
		hook.freeAt = os.clock() + rules.gap
		if address ~= hook.address then -- changed while this one was under way
			result("The address was changed")
			return
		end
		local code = r and tonumber(r.StatusCode) or 0
		if code >= 200 and code < 300 then
			hook.sent += 1
			hook.sentAt, hook.tries = os.clock(), 0
			result(SENT)
		elseif code == 429 then
			local wait = Logic.retryAfter(decode(r.Body), r.Headers)
			result(("Discord wants a pause of %s, then it is sent"):format(Logic.clock(math.ceil(wait))))
			again(math.max(wait + 0.5, rules.gap))
		elseif code == 401 or code == 403 or code == 404 then
			hook.dead = true
			table.clear(hook.queue)
			Ctx.log("Discord does not know the webhook address: no more messages")
			say("Discord does not know this webhook address", "bad")
			result("Discord does not know this webhook address")
		elseif code >= 400 and code < 500 then
			result("Discord did not accept the message")
		else
			hook.tries += 1
			local rest = REST[hook.tries]
			if rest then
				result("No answer from Discord, trying again")
				again(rest)
			else -- old news is worth little: drop it and start fresh with the next one
				hook.tries = 0
				result("No answer from Discord")
			end
		end
	end
	task.spawn(function()
		while Farm.alive do
			task.wait(0.5)
			if #hook.queue > 0 and hook.address ~= "" and os.clock() >= hook.freeAt then
				if not pcall(sendNext) then -- never the error text: it could carry the address
					hook.freeAt = os.clock() + 60
				end
			end
		end
	end)

	-- the field: whatever is typed is checked, stored in the own file and replaced by the mask at once
	local function typed(text)
		local what, address = Logic.hookInput(text)
		if what == "set" then
			if address ~= hook.address then
				hook.address, hook.dead, hook.tries, hook.freeAt = address, false, 0, math.min(hook.freeAt, os.clock() + rules.gap)
				table.clear(hook.queue)
				keepHook()
			end
			watch()
			say("Webhook saved. Press Send a test to check it", "good")
		elseif what == "clear" then
			if hook.address ~= "" then
				hook.address, hook.dead = "", false
				table.clear(hook.queue)
				keepHook()
				say("Webhook removed, nothing is sent any more")
			end
		elseif what == "bad" then
			say("That is not a Discord webhook address", "bad")
		end
		CFG.WebhookUrl = shown()
	end

	local lastProblem = {}
	local function kindOf(text) -- the same problem with another number is the same problem
		return (string.gsub(text, "[%d%.]+", "#"))
	end
	local function problem(text, more: string?)
		local key = kindOf(text)
		if CFG.DiscordProblems and os.clock() - (lastProblem[key] or -math.huge) >= 1800 and push("problem", text, more) then
			lastProblem[key] = os.clock()
		end
	end
	hookProblem = problem
	local EVERY = { ["30 min"] = 1800, ["1 h"] = 3600, ["3 h"] = 10800 }
	local best: any = {}
	local since: any = nil -- the big reset's number at the last report
	local freeAt = os.clock() -- when the farm was last seen between two jobs
	local WISH = { run = "DiscordRuns", step = "DiscordSteps", record = "DiscordRecords" }
	local function news()
		local now, busy = {}, Ctx.inRun()
		for _, m in marks() do
			if not (m.record and busy) then -- during a run every further room would be a new record
				now[m.name] = value(m)
			end
		end
		for _, m in marks() do
			if m.best and best[m.name] == nil then
				best[m.name] = value({ path = m.best, get = type(m.best) == "function" and m.best or nil, step = m.step })
			end
		end
		for _, e in Logic.serverNews(best, now, marks()) do
			if CFG[WISH[e.kind]] then
				push(e.kind, e.text)
			end
		end
	end
	local firstSeen = {}
	local function problems()
		local why = not Farm.running and string.match(tostring(Farm.phase), "^stopped: (.+)$")
		if why then
			problem("The farm stopped", Logic.capital(why))
		end
		if #Ctx.off > 0 then
			problem(#Ctx.off == 1 and "One part of the farm could not start" or #Ctx.off .. " parts of the farm could not start", "Maybe the game was updated")
		end
		if not Farm.running or not Ctx.busy then
			freeAt = os.clock()
		elseif os.clock() - freeAt > 900 then -- 99_main stops the key taps then, and a game that moves idle players brings a fresh start
			problem("The farm has been stuck for 15 minutes", "It starts fresh when the game reconnects")
		end
		-- what 90_report found, once it lasted a minute: a single refusal is not worth a message
		local seen = {}
		for _, text in api.problems and Farm.running and api.problems() or {} do
			local key = kindOf(text)
			seen[key] = firstSeen[key] or os.clock()
			if os.clock() - seen[key] >= 60 and not string.find(text, "has been busy for", 1, true) then
				problem(string.sub(Logic.capital(text), 1, 200))
			end
		end
		firstSeen = seen
	end
	local function report()
		local every = EVERY[CFG.DiscordReport]
		if not every or not Farm.running then
			return
		end
		local now, m = os.time(), runMark()
		local run = m and value(m) or 0
		if not hook.reported or hook.reported > now then
			hook.reported, since = now, run
			keepHook()
		elseif now - hook.reported >= every and os.clock() - loadedAt > 60 then
			local n = since and run - since or 0
			push("report", "Report", m and n > 0 and ("%s +%d since the last report"):format(Logic.capital(m.name), n) or nil)
			hook.reported, since = now, run
			keepHook()
		end
	end
	task.spawn(function()
		while Farm.alive do
			if CFG.WebhookUrl ~= nil and CFG.WebhookUrl ~= shown() then -- changed past Ctx.set
				typed(CFG.WebhookUrl)
			end
			Ctx.try("server news", news) -- also without an address: news from before it was typed is not sent later
			if hook.address ~= "" and not hook.dead then
				Ctx.try("server problems", problems)
				Ctx.try("server report", report)
			end
			task.wait(2)
		end
	end)
	local function test(): (string, string)
		if hook.address == "" then
			return "Type your webhook address first", "bad"
		end
		hook.dead = false
		local event = push("test", "Test message: the connection works")
		Ctx.waitFor(function()
			return event.result ~= nil or not Farm.alive
		end, 30, 0.1)
		local text = event.result or "It waits for its turn and is sent soon"
		return text, text == SENT and "good" or "bad"
	end
	local function hookState()
		if hook.address == "" then
			return "No address yet"
		elseif hook.dead then
			return "Discord does not know this address"
		elseif #hook.queue > 0 and hook.freeAt - os.clock() > rules.gap then
			return "Next message in " .. Logic.clock(math.ceil(hook.freeAt - os.clock()))
		elseif hook.sent == 0 then
			return "Ready"
		end
		return ("%d sent, last %s ago"):format(hook.sent, Logic.clock(os.clock() - hook.sentAt))
	end

	-- status text for asking somebody for help: without names, ids and addresses -------------------
	local function statusText()
		local text = nil
		if api.statusText then
			text = string.gsub(api.statusText(), "\n== end$", "")
		else
			local out = {
				("%s autofarm v%s, %s"):format(tostring(GAME.name), tostring(Ctx.VERSION), tostring(os.date("%Y-%m-%d %H:%M"))),
				(Farm.running and "Running for " .. Logic.clock(os.clock() - Farm.started) or "Not running") .. ": " .. tostring(Farm.phase),
			}
			for _, r in Ctx.rows do
				local ok, v = pcall(r.fn)
				table.insert(out, r.label .. ": " .. (ok and tostring(v) or "error"))
			end
			table.insert(out, "Errors: " .. Ctx.stats.errors)
			table.insert(out, "")
			for i = math.max(1, #Ctx.LOG - 14), #Ctx.LOG do
				table.insert(out, Ctx.LOG[i])
			end
			text = table.concat(out, "\n")
		end
		return Logic.cleanText(text, private())
	end

	-- the tab ----------------------------------------------------------------------------------
	local function option(section, o)
		o.tab, o.section = "Server", section
		return Ctx.option(o)
	end
	option("Server", { kind = "info", title = "Players", fn = function()
		local room = tonumber((Players :: any).MaxPlayers)
		return playersHere() .. (room and " of " .. room or "")
	end })
	option("Server", { kind = "info", title = "Time here", fn = function()
		local t = tonumber((Workspace :: any).DistributedGameTime) -- on a client: seconds since it joined
		return Logic.clock(t and t > 0 and t or os.clock() - loadedAt)
	end })
	option("Server", { kind = "info", title = "Ping", fn = function()
		local ok, ms = pcall(function(): any
			return (game:GetService("Stats") :: any).Network.ServerStatsItem["Data Ping"]:GetValue()
		end)
		if not ok or type(ms) ~= "number" then
			ok, ms = pcall(function(): any
				return (LocalPlayer :: any):GetNetworkPing() * 1000
			end)
		end
		return ok and type(ms) == "number" and ("%d ms"):format(math.floor(ms + 0.5)) or "-"
	end })
	option("Server", { kind = "button", title = "Rejoin", hint = "Leaves and joins this server again", fn = function()
		return leave(rejoin)
	end })
	option("Server", { kind = "button", title = "Change server", verb = "Change", hint = "Joins another public server", fn = function()
		return leave(change)
	end })
	option("Server", { kind = "button", title = "Smallest server", verb = "Join", hint = "Joins the emptiest public server", fn = function()
		return leave(smallest)
	end })
	option("Server", { kind = "button", title = "Copy server link", hint = "A friend who opens it joins you here", fn = function()
		if privateServer() then
			return "This is a private server, a link would not work", "bad"
		end
		return copy(("https://www.roblox.com/games/start?placeId=%d&gameInstanceId=%s"):format(game.PlaceId, game.JobId), "Server link copied")
	end })

	option("Stay online", {
		kind = "toggle", key = "RejoinKick", default = false, title = "Rejoin when disconnected",
		hint = ("After %d s, then slower, at most %d times an hour"):format(rules.waits[1], most),
		changed = function(on)
			if not on then
				return
			end
			watch()
			if not comeAlong() then
				say("After a rejoin you have to start the script yourself", "warn")
			elseif not CFG.AutoStart then
				local name = "Start by itself"
				for _, o in Ctx.options do
					name = o.key == "AutoStart" and o.title or name
				end
				say(("The farm only starts there with \"%s\" on"):format(name), "warn")
			end
		end,
	})
	option("Stay online", { kind = "info", title = "Last hour", fn = function()
		return ("%d of %d rejoins"):format(#Logic.lastHour(times, os.time()), most)
	end })

	option("Discord", { kind = "info", title = "Status", fn = hookState })
	CFG.WebhookUrl = shown() -- the own file decides, not what a settings file says
	option("Discord", {
		kind = "text", key = "WebhookUrl", default = "", title = "Webhook address", private = true, placeholder = "Discord webhook address",
		hint = "Paste your own. Empty: nothing is sent", changed = typed,
	})
	option("Discord", { kind = "toggle", key = "DiscordRuns", default = true, title = "Resets", hint = "Message for every new one" })
	option("Discord", { kind = "toggle", key = "DiscordSteps", default = true, title = "Milestones", hint = "Message for each new best one" })
	option("Discord", { kind = "toggle", key = "DiscordRecords", default = true, title = "Records", hint = "Message for a new record, after the run" })
	option("Discord", { kind = "toggle", key = "DiscordProblems", default = true, title = "Problems", hint = "Message on a stop or a lost connection" })
	option("Discord", {
		kind = "choice", key = "DiscordReport", default = "Off", title = "Report every", values = { "Off", "30 min", "1 h", "3 h" },
		hint = "Progress, money and goal",
		changed = function()
			hook.reported = nil -- the time counts from now
		end,
	})
	option("Discord", { kind = "button", title = "Send a test", hint = "Sends one message to your channel now", fn = test })

	local function unload()
		pcall(function()
			CFG.StoppedAt = os.time() -- like STOP: after a change of the server it must not start again right away
			Ctx.saveSettings()
		end)
		Farm.stop()
	end
	option("More", { kind = "button", title = "Copy status text", hint = "For asking for help. Your name is not in it", fn = function()
		return copy(statusText(), "Status text copied")
	end })
	option("More", {
		kind = "button", title = "Unload the script", hint = "Stops the farm and removes this panel", confirm = true, style = "danger",
		fn = unload,
	})
	Ctx.option({ tab = "Interface", section = "Panel", kind = "key", key = "PanicKey", default = "End", title = "Panic key",
		hint = "Shuts everything off at once and removes the panel", order = 0 })
	Ctx.bind(UserInputService.InputBegan, function(input) -- also while the game uses the key itself; not while typing or choosing a key
		local H = (Ctx :: any).Hub
		if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode.Name == CFG.PanicKey and not UserInputService:GetFocusedTextBox() and not (H and H.picking and H.picking()) then
			unload()
		end
	end)

	if CFG.RejoinKick or hook.address ~= "" then
		watch()
	end
end
end)

-- ==================== 95_hub.luau ====================
Ctx.part("95_hub", function()
do
	-- the building blocks of the panel: colours, texts, cards, controls, lists, notifications. 97_ui.luau puts the window around them
	local H: any = { pages = {}, screen = nil, alive = true }
	Ctx.Hub = H
	Ctx.setting("ReduceMotion", false)
	Ctx.setting("HubTheme", "Kyzen") -- the Hub settings are described in 96_profiles.luau; the panel also works without that section
	Ctx.setting("HubAccent", "Theme")
	Ctx.setting("HubNotify", true)

	local conns = {}
	function H.stop() -- 97_ui calls this from Ctx.uiDestroy
		H.alive = false
		for _, c in conns do
			pcall(function()
				c:Disconnect()
			end)
		end
		table.clear(conns)
	end

	-- every drawing step and every callback goes through this ------------------------------------
	-- live: a thread sometimes comes back from the game's own functions without the right to create parts of the panel
	-- ("lacking capability Plugin"), and a page stays half drawn. So every step takes the right again, and one that lost it inside runs once more.
	-- A page also lost it twice in a row while its cards were placed: that step comes again a little later, before anything is said
	local failed = {}
	local setIdentity: any = setthreadidentity or (getgenv and (getgenv() :: any).setthreadidentity)
	local function raise()
		if type(setIdentity) == "function" then
			pcall(setIdentity, 8)
		end
	end
	local function run(tries, name, fn, ...): any
		raise()
		local ok, v = pcall(fn, ...)
		local lost = not ok and type(setIdentity) == "function" and string.find(tostring(v), "lacking capability", 1, true) ~= nil
		if lost then
			raise()
			ok, v = pcall(fn, ...)
			lost = not ok and string.find(tostring(v), "lacking capability", 1, true) ~= nil
		end
		if ok then
			return v
		end
		if lost and tries < 5 and (name == "panel page" or string.sub(name, 1, 5) == "page ") then -- placing the cards again does no harm
			local args = table.pack(...)
			task.delay(0.3, function()
				if H.alive then
					run(tries + 1, name, fn, table.unpack(args, 1, args.n))
				end
			end)
			return nil
		end
		if not failed[name] then
			failed[name] = true
			Ctx.log(name .. " error: " .. tostring(v))
		end
		return nil
	end
	function H.guard(name, fn, ...): any -- result of fn, or nil; each failing name is logged once
		return run(0, name, fn, ...)
	end
	local guard = H.guard
	function H.bind(signal, fn)
		if signal then
			table.insert(conns, Ctx.bind(signal, fn))
		end
	end
	function H.on(inst, signalName, fn)
		local name = "panel " .. tostring(inst.Name)
		H.bind(inst[signalName], function(...)
			if H.alive then
				guard(name, fn, ...)
			end
		end)
	end
	local on = H.on
	function H.put(inst, prop, value) -- write only what changed
		raise()
		if inst[prop] ~= value then
			inst[prop] = value
		end
	end
	local put = H.put

	-- motion: 0.12 to 0.2 s, only when something changes ------------------------------------------
	local systemCalm = false
	pcall(function()
		systemCalm = (game:GetService("GuiService") :: any).ReducedMotionEnabled == true
	end)
	local tweenInfo = {}
	local aims: any = {} -- inst -> { prop = where it is going }
	function H.place(inst, prop, value) -- at once, and H.move starts from here
		aims[inst] = aims[inst] or {}
		aims[inst][prop] = value
		inst[prop] = value
	end
	function H.calm()
		return CFG.ReduceMotion == true or systemCalm or H.screen == nil or not H.screen.Enabled
	end
	function H.move(inst, prop, value, seconds, springy) -- springy = a little too far, then back: only for what the player just touched
		local aim = aims[inst]
		local from = aim and aim[prop]
		if from == value then
			return
		elseif from == nil or not seconds or H.calm() then
			H.place(inst, prop, value) -- the first paint does not move either
			return
		end
		aim[prop] = value
		local kind = springy and -seconds or seconds
		tweenInfo[kind] = tweenInfo[kind] or TweenInfo.new(seconds, springy and Enum.EasingStyle.Back or Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		Ctx.TweenService:Create(inst, tweenInfo[kind], { [prop] = value }):Play()
	end

	-- colours --------------------------------------------------------------------------------------
	-- names: bg side card raised line text soft accent onAccent good warn bad, and faint tint dim off float warnBack danger, *Hover, *Press
	H.colors = {}
	local bound: any = {} -- inst -> { prop = name of the colour }
	local function readTheme()
		for name, c in Logic.hubPalette(CFG.HubTheme, CFG.HubAccent) do
			H.colors[name] = Color3.fromRGB(c[1], c[2], c[3])
		end
	end
	readTheme()
	function H.color(inst, prop, name, seconds) -- the property follows the theme from now on
		local b = bound[inst]
		if not b then
			b = {}
			bound[inst] = b
		end
		if b[prop] == name then
			return
		end
		local first = b[prop] == nil
		b[prop] = name
		if first or not seconds then
			H.place(inst, prop, H.colors[name])
		else
			H.move(inst, prop, H.colors[name], seconds)
		end
	end
	local color = H.color
	local relight: any = nil -- below: the gradients of the theme
	function H.forget(root) -- removes a part of the panel for good: its colours and aims would keep it in memory
		for _, x in root:GetDescendants() do
			bound[x], aims[x] = nil, nil
			if relight then
				relight(x)
			end
		end
		bound[root], aims[root] = nil, nil
		root:Destroy()
	end
	function H.retheme() -- after a change of CFG.HubTheme or CFG.HubAccent: every colour, live, nothing is rebuilt
		readTheme()
		local away: any = {} -- what is on a tab nobody sees changes without a tween
		for _, frame in H.away() do
			for _, x in frame:GetDescendants() do
				away[x] = true
			end
		end
		for inst, props in bound do
			for prop, name in props do
				H.move(inst, prop, H.colors[name], not away[inst] and 0.2 or nil)
			end
		end
		if relight then
			relight()
		end
	end

	-- building ---------------------------------------------------------------------------------------
	local FLAT = { Frame = true, TextLabel = true, TextButton = true, ScrollingFrame = true, TextBox = true, ImageLabel = true }
	function H.new(class, props, children): any -- a colour may be given by its name: BackgroundColor3 = "card"
		raise()
		local o: any = Instance.new(class)
		if FLAT[class] then
			o.BorderSizePixel = 0
		end
		for k, v in props or {} do
			if k ~= "Parent" then
				if type(v) == "string" and (k == "Color" or string.sub(k, -6) == "Color3") then
					color(o, k, v)
				else
					o[k] = v
				end
			end
		end
		for _, c in children or {} do
			c.Parent = o
		end
		if props and props.Parent then
			o.Parent = props.Parent
		end
		return o
	end
	local new = H.new
	function H.box(props, children): any -- an invisible frame
		props.BackgroundTransparency = 1
		return new("Frame", props, children)
	end
	local box = H.box
	Ctx.setting("HubRound", 100)
	local rounds: any = setmetatable({}, { __mode = "k" }) -- corner -> its radius at 100 %
	local function radius(r): any
		return UDim.new(0, math.round(r * math.clamp(tonumber(CFG.HubRound) or 100, 0, 100) / 100))
	end
	function H.corner(r): any
		local c = new("UICorner", { CornerRadius = radius(r) })
		rounds[c] = r
		return c
	end
	function H.reround() -- after a change of CFG.HubRound
		for c, r in rounds do
			c.CornerRadius = radius(r)
		end
	end
	local corner = H.corner
	function H.pad(left, top, right, bottom): any
		return new("UIPadding", { PaddingLeft = UDim.new(0, left), PaddingTop = UDim.new(0, top or 0), PaddingRight = UDim.new(0, right or left), PaddingBottom = UDim.new(0, bottom or top or 0) })
	end
	local pad = H.pad
	function H.list(gap, horizontal): any
		local l = new("UIListLayout", { Padding = UDim.new(0, gap or 0), SortOrder = Enum.SortOrder.LayoutOrder })
		if horizontal then
			l.FillDirection = Enum.FillDirection.Horizontal
		end
		return l
	end
	local list = H.list
	function H.stroke(name): any
		return new("UIStroke", { Thickness = 1, Color = name or "line", ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
	end
	local stroke = H.stroke

	-- light --------------------------------------------------------------------------------------------
	-- A UIGradient multiplies the colour below it: the same shade fits every theme and tone. Kinds:
	--   glass  the fill of a card, a little darker towards the bottom        edge  the border of a card, lit from above
	--   beam   a fill in the accent, from its partner colour to the accent   fade  a column of a chart, darker at its foot
	--   ray    a border with one bright spot that H.orbit sends around it    cloud a soft light that ends in nothing
	local lit: any = {} -- UIGradient -> kind, for a change of the theme
	local WHITE = Color3.new(1, 1, 1)
	local function grey(v)
		return Color3.new(v, v, v)
	end
	local function ramp(...) -- 0, colour, 0.5, colour, 1, colour
		local points, args = {}, { ... }
		for i = 1, #args, 2 do
			table.insert(points, ColorSequenceKeypoint.new(args[i], args[i + 1]))
		end
		return ColorSequence.new(points)
	end
	local function veil(...) -- the same for the transparency
		local points, args = {}, { ... }
		for i = 1, #args, 2 do
			table.insert(points, NumberSequenceKeypoint.new(args[i], args[i + 1]))
		end
		return NumberSequence.new(points)
	end
	local SHADES: any = {
		glass = { 90, function()
			return ramp(0, WHITE, 1, grey(0.8))
		end },
		edge = { 90, function()
			return ramp(0, WHITE, 0.35, grey(0.62), 1, grey(0.5))
		end },
		fade = { 90, function()
			return ramp(0, WHITE, 1, grey(0.42))
		end },
		beam = { 0, function()
			return ramp(0, H.colors.shift, 0.85, WHITE, 1, WHITE)
		end },
		button = { 20, function()
			return ramp(0, WHITE:Lerp(H.colors.shift, 0.6), 0.45, WHITE, 1, WHITE:Lerp(H.colors.shift, 0.35))
		end },
		ray = { 0, function()
			local dim = grey(0.3)
			return ramp(0, dim, 0.3, dim, 0.5, WHITE, 0.7, dim, 1, dim)
		end },
		cloud = { 90, nil, veil(0, 0.84, 1, 1) },
		cursor = { 0, nil, veil(0, 0.56, 0.5, 0.82, 1, 0.93) },
		sheen = { 0, nil, veil(0, 1, 0.35, 1, 0.5, 0.55, 0.65, 1, 1, 1) },
	}
	function H.shade(parent, kind, rotation): any
		raise()
		local s = SHADES[kind]
		local g: any = Instance.new("UIGradient")
		g.Name = "Shade"
		g.Rotation = rotation or s[1]
		if s[2] then
			g.Color = s[2]()
			lit[g] = kind
		end
		if s[3] then
			g.Transparency = s[3]
		end
		g.Parent = parent
		return g
	end
	-- what moves for as long as the farm works: the light around the window, the one in the big bar, the ring of the status dot.
	-- The engine does the moving, the script only starts and stops it: at STOP, in the small bar, with "Reduce motion" everything stands still
	local loops: any = {}
	function H.loop(inst, seconds, rest, goal, pause, first) -- rest = how it looks when it stands still, first = where every round begins when that is something else
		for k, v in rest do
			inst[k] = v
		end
		local how = TweenInfo.new(seconds, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1, false, pause or 0)
		table.insert(loops, { inst = inst, rest = rest, goal = goal, how = how, first = first, on = false })
	end
	function H.alight(yes)
		yes = yes == true and not H.calm()
		for i = #loops, 1, -1 do
			local l = loops[i]
			if l.inst.Parent == nil then -- its page was built again
				table.remove(loops, i)
			elseif l.on ~= yes then
				l.on = yes
				if yes then
					for k, v in l.first or {} do
						l.inst[k] = v
					end
					l.tween = Ctx.TweenService:Create(l.inst, l.how, l.goal)
					l.tween:Play()
				else
					l.tween:Cancel()
					l.tween = nil
					for k, v in l.rest do
						l.inst[k] = v
					end
				end
			end
		end
	end
	function H.glowDot(dot): any -- a status dot with a ring that spreads. Returns the ring, its colour is set like the one of the dot
		local ring = new("Frame", { Name = "Ring", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(8, 8), BackgroundTransparency = 1, Parent = dot }, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
		H.loop(ring, 1.8, { Size = UDim2.fromOffset(8, 8), BackgroundTransparency = 1 }, { Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1 }, 0.3, { BackgroundTransparency = 0.35 })
		return ring
	end
	-- a soft shadow around the window. It is no child of the window, which clips; it follows place, size and scale
	function H.halo(panel, scaler, radius): any
		local back = box({ Name = "Halo", ZIndex = 0, Parent = panel.Parent })
		for i = 1, 9 do
			new("Frame", { Name = "H" .. i, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 4), Size = UDim2.new(1, i * 5, 1, i * 5), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.945, Parent = back }, { corner(radius + math.floor(i * 2.5)) })
		end
		local function follow()
			local s, at, size = scaler.Scale, panel.Position, panel.Size
			if not at or not size then
				return
			end
			put(back, "Position", at)
			put(back, "Size", UDim2.new(size.X.Scale, size.X.Offset * s, size.Y.Scale, size.Y.Offset * s))
			put(back, "Visible", panel.Visible)
		end
		for _, prop in { "Position", "Size", "Visible" } do
			H.bind(panel:GetPropertyChangedSignal(prop), follow)
		end
		H.bind(scaler:GetPropertyChangedSignal("Scale"), follow)
		follow()
		H.follow = follow -- the refresh calls it too, so the shadow is never left behind
		return back
	end

	function relight(gone) -- gone = this one was removed
		if gone then
			lit[gone] = nil
			return
		end
		for g, kind in lit do
			g.Color = SHADES[kind][2]()
		end
	end

	-- texts. TextSize is the line height: Builder Sans letters are 1/1.26 of it, so 18 looks like 14 px elsewhere
	local MEDIUM, BOLD, HEAVY = Enum.Font.BuilderSansMedium, Enum.Font.BuilderSansBold, Enum.Font.BuilderSansExtraBold
	H.FONT, H.BOLD, H.HEAVY = MEDIUM, BOLD, HEAVY
	-- the wide cut of the same family, for titles and big numbers. It comes with the player, not from the web; without it they are Builder Sans
	local WIDER: any = nil
	pcall(function()
		WIDER = Font.new("rbxasset://fonts/families/BuilderExtended.json", Enum.FontWeight.Bold)
	end)
	H.WIDE = WIDER
	local STYLES: any = {
		title = { BOLD, 22, "text", true },
		heading = { BOLD, 18, "text" },
		body = { MEDIUM, 18, "text" },
		small = { MEDIUM, 16, "soft" },
		number = { HEAVY, 26, "text", true },
		label = { BOLD, 14, "soft", true },
	}
	local LEFT, RIGHT, CENTER = Enum.TextXAlignment.Left, Enum.TextXAlignment.Right, Enum.TextXAlignment.Center
	-- without a Size the text fills the width and grows downwards; with one it is cut at the end
	function H.text(parent, style, props): any
		local s = STYLES[style] or STYLES.body
		local p: any = props and table.clone(props) or {}
		p.Text = p.Text or ""
		if s[4] and WIDER and p.Font == nil then
			p.FontFace = p.FontFace or WIDER
		else
			p.Font = p.Font or s[1]
		end
		p.TextSize = p.TextSize or s[2]
		p.TextColor3 = p.TextColor3 or s[3]
		p.BackgroundTransparency = p.BackgroundTransparency or 1
		p.TextXAlignment = p.TextXAlignment or LEFT
		if p.Size == nil or p.AutomaticSize then
			p.Size = p.Size or UDim2.new(1, 0, 0, p.TextSize)
			p.TextWrapped = true
			p.AutomaticSize = p.AutomaticSize or Enum.AutomaticSize.Y
			p.TextYAlignment = p.TextYAlignment or Enum.TextYAlignment.Top
		elseif not p.TextWrapped then
			p.TextTruncate = p.TextTruncate or Enum.TextTruncate.AtEnd
		end
		p.Parent = parent
		return new("TextLabel", p)
	end
	local text = H.text

	-- icons from plain frames on a 16 px grid, { x, y, w, h, corner?, ring?, turned? }. Only "close" is turned: scroll areas do not clip turned frames
	local function steps(x, y, n, dx, dy) -- a 45 degree line
		local o = {}
		for i = 0, n - 1 do
			o[i + 1] = { x + i * dx, y + i * dy, 2, 2 }
		end
		return o
	end
	local function join(...)
		local o = {}
		for _, t in { ... } do
			for _, r in t do
				table.insert(o, r)
			end
		end
		return o
	end
	local PEAK = { { 7, 2, 2, 1 }, { 6, 3, 4, 1 }, { 5, 4, 6, 1 }, { 4, 5, 8, 1 }, { 3, 6, 10, 1 } }
	local ICONS: any = { -- tabs by their id; Gem Ring Drop Castle Gift are spare ones for the tabs of a game
		Home = join(PEAK, { { 2, 7, 12, 1 }, { 3, 8, 4, 6 }, { 9, 8, 4, 6 }, { 7, 8, 2, 2 } }),
		Progress = { { 2, 9, 3, 5, 1 }, { 6.5, 6, 3, 8, 1 }, { 11, 2, 3, 12, 1 } },
		Farming = { { 2, 2, 5, 5, 1 }, { 9, 2, 5, 5, 1 }, { 2, 9, 5, 5, 1 }, { 9, 9, 5, 5, 1 } },
		Upgrades = join(PEAK, { { 6, 7, 4, 7, 1 } }),
		Resets = { { 2, 4, 9, 2 }, { 11, 2, 1, 6 }, { 12, 3, 1, 4 }, { 13, 4, 1, 2 }, { 5, 10, 9, 2 }, { 4, 8, 1, 6 }, { 3, 9, 1, 4 }, { 2, 10, 1, 2 } },
		Gem = { { 7, 1, 2, 14 }, { 6, 2, 4, 12 }, { 5, 3, 6, 10 }, { 4, 4, 8, 8 }, { 3, 5, 10, 6 }, { 2, 6, 12, 4 } },
		Ring = { { 2, 2, 12, 12, 6, 2 }, { 6, 6, 4, 4, 2 } },
		Drop = { { 7, 1, 2, 4 }, { 6, 3, 4, 4 }, { 5, 5, 6, 4 }, { 3, 6, 10, 9, 5 } },
		Castle = { { 2, 2, 3, 4 }, { 6.5, 2, 3, 4 }, { 11, 2, 3, 4 }, { 2, 6, 12, 3 }, { 2, 9, 4, 5 }, { 10, 9, 4, 5 } },
		Items = { { 5, 1, 6, 6, 3, 2 }, { 2, 5, 12, 9, 2 } },
		Rewards = { { 5, 2, 6, 7, 3 }, { 4, 2, 8, 3 }, { 2, 3, 12, 3, 1.5, 1 }, { 7, 8, 2, 4 }, { 4, 12, 8, 2, 1 } },
		Gift = { { 2, 5, 5, 3, 1 }, { 9, 5, 5, 3, 1 }, { 3, 9, 4, 5, 1 }, { 9, 9, 4, 5, 1 }, { 4, 2, 3, 2, 1 }, { 9, 2, 3, 2, 1 } },
		Teleports = { { 3, 1, 10, 10, 5, 3 }, { 5, 10, 6, 1 }, { 6, 11, 4, 2 }, { 7, 13, 2, 2 } },
		Player = { { 5, 2, 6, 6, 3 }, { 2, 9, 12, 5, 2.5 } },
		Visuals = { { 1, 4, 14, 8, 4, 2 }, { 6, 6, 4, 4, 2 } },
		Server = { { 2, 3, 8, 4, 1 }, { 11, 3, 3, 4, 1 }, { 2, 9, 8, 4, 1 }, { 11, 9, 3, 4, 1 } },
		Interface = { { 1, 4, 14, 2, 1 }, { 9, 2, 3, 6, 1.5 }, { 1, 10, 14, 2, 1 }, { 4, 8, 3, 6, 1.5 } },
		Profiles = { { 2, 2, 12, 12, 2, 2 }, { 5, 3, 6, 3 }, { 5, 9, 6, 4 } },
		Log = { { 2, 3, 12, 2, 1 }, { 2, 7, 8, 2, 1 }, { 2, 11, 10, 2, 1 } },
		tab = { { 2, 2, 12, 12, 3, 2 }, { 6, 6, 4, 4, 1 } }, -- for a tab without an icon of its own
		search = join({ { 1, 1, 10, 10, 5, 2 } }, steps(9, 9, 5, 1, 1)),
		menu = { { 2, 3, 12, 2, 1 }, { 2, 7, 12, 2, 1 }, { 2, 11, 12, 2, 1 } },
		Car = { { 1, 7, 14, 4, 1.5 }, { 4, 3, 8, 5, 1.5 }, { 3, 10, 3, 3, 1.5 }, { 10, 10, 3, 3, 1.5 } },
		Truck = { { 1, 4, 8, 7, 1 }, { 10, 6, 5, 5, 1 }, { 2, 11, 3, 3, 1.5 }, { 11, 11, 3, 3, 1.5 } },
		Gavel = { { 2, 13, 9, 2, 1 }, { 4, 3, 7, 4, 1, false, -45 }, { 8, 8, 7, 2, 1, false, 45 } },
		minus = { { 3, 7, 10, 2, 1 } },
		plus = { { 3, 7, 10, 2, 1 }, { 7, 3, 2, 10, 1 } },
		close = { { 1.5, 7, 13, 2, 1, false, 45 }, { 1.5, 7, 13, 2, 1, false, -45 } },
		down = join(steps(4, 6, 4, 1, 1), steps(10, 6, 3, -1, 1)),
		right = join(steps(5, 3, 5, 1, 1), steps(5, 11, 4, 1, -1)),
		tick = join(steps(4, 7, 3, 1, 1), steps(7, 8, 4, 1, -1)), -- the same inside a disc of 16 px
		check = join(steps(2, 7, 4, 1, 1), steps(6, 9, 7, 1, -1)),
		info = { { 7, 2, 2, 2, 1 }, { 7, 6, 2, 8, 1 } },
		warn = { { 7, 2, 2, 8, 1 }, { 7, 12, 2, 2, 1 } },
		play = { { 4, 2, 2, 12 }, { 6, 3, 2, 10 }, { 8, 4, 2, 8 }, { 10, 5, 1, 6 }, { 11, 6, 1, 4 }, { 12, 7, 1, 2 } },
		stop = { { 3, 3, 10, 10, 2 } },
		grip = { { 11, 11, 2, 2, 1 }, { 7, 11, 2, 2, 1 }, { 11, 7, 2, 2, 1 } },
	}
	H.ICONS = ICONS
	-- props may hold tone (name of a colour) and px (size). Returns the frame and tint(name of a colour)
	function H.icon(parent, name, props): (any, any)
		local p: any = props and table.clone(props) or {}
		local tone, scale = p.tone or "soft", (p.px or 16) / 16
		p.tone, p.px = nil, nil
		p.Name = p.Name or "Icon"
		p.Size = UDim2.fromOffset(16 * scale, 16 * scale)
		p.Parent = parent
		local holder = box(p)
		local parts: any = {}
		for _, r in ICONS[name] or ICONS.info do
			local ring = r[6] or nil
			local cut = ring or 0 -- the stroke of a ring lies outside its frame
			local f = new("Frame", {
				Position = UDim2.fromOffset((r[1] + cut) * scale, (r[2] + cut) * scale),
				Size = UDim2.fromOffset((r[3] - 2 * cut) * scale, (r[4] - 2 * cut) * scale),
				BackgroundTransparency = ring and 1 or 0,
			}, r[5] and { corner(math.max(0, r[5] - cut) * scale) } or nil)
			if r[7] then
				f.Rotation = r[7]
			end
			if ring then
				table.insert(parts, { new("UIStroke", { Thickness = ring * scale, Parent = f }), "Color" })
			else
				table.insert(parts, { f, "BackgroundColor3" })
			end
			f.Parent = holder
		end
		local function tint(colorName, seconds)
			for _, part in parts do
				color(part[1], part[2], colorName, seconds)
			end
		end
		tint(tone)
		return holder, tint
	end
	function H.tabIcon(id, name): string -- name = the fourth field of a tab in Logic.TABS, for example "Gem"
		return ICONS[name or ""] and name or ICONS[id] and id or "tab"
	end
	function H.logo(parent, px): any -- a plate with the first letter of the game: drawn, so it needs no picture of anybody
		local f = new("Frame", { Name = "Logo", Size = UDim2.fromOffset(px, px), BackgroundColor3 = "accent", Parent = parent }, { corner(math.floor(px * 0.3)) })
		H.shade(f, "button", 45)
		H.text(f, "body", { Name = "Letter", Text = Logic.hubLetter((Ctx.GAME :: any).brand or Ctx.GAME.name), Font = H.HEAVY, TextSize = math.floor(px * 0.9), TextColor3 = "onAccent", TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.None, Size = UDim2.fromScale(1, 1) })
		return f
	end

	-- the desert behind the pages: a pale sun, a few stars and three dunes, all in the colours of the theme. Circles, cut off by the page area
	Ctx.setting("HubDunes", true)
	local STARS = { { 0.08, 34 }, { 0.17, 92 }, { 0.29, 22 }, { 0.38, 70 }, { 0.47, 118 }, { 0.55, 30 }, { 0.63, 84 }, { 0.94, 26 }, { 0.98, 104 } }
	function H.dunes(parent)
		local land = box({ Name = "Dunes", Position = UDim2.fromOffset(4, 4), Size = UDim2.new(1, -8, 1, -8), ClipsDescendants = true, ZIndex = 0, Parent = parent }) -- 4 px: inside the round corners
		local sun = new("Frame", { Name = "Sun", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.84, 0, 0, 26), Size = UDim2.fromOffset(110, 110), BackgroundColor3 = "accent", BackgroundTransparency = 0.93, ZIndex = 0, Parent = land })
		new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = sun })
		for i, s in STARS do
			new("Frame", { Name = "Star" .. i, Position = UDim2.new(s[1], 0, 0, s[2]), Size = UDim2.fromOffset(2, 2), BackgroundColor3 = "accent", BackgroundTransparency = 0.6, ZIndex = 0, Parent = land })
		end
		for i, d in { { 0.2, 190, 1500, "line", 0.72 }, { 0.86, 150, 1700, "raised", 0.62 }, { 0.42, 84, 2100, "card", 0.35 } } do
			local dune = new("Frame", { Name = "Dune" .. i, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(d[1], 0, 1, -d[2]), Size = UDim2.fromOffset(d[3], d[3]), BackgroundColor3 = d[4], BackgroundTransparency = d[5], ZIndex = 0, Parent = land })
			new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = dune })
		end
		function H.paintDunes()
			land.Visible = CFG.HubDunes == true
		end
		H.paintDunes()
	end

	-- hover and press for anything that can be clicked: rest, hover and press are names of colours, rest = nil is see-through
	function H.react(b, rest, hover, press): any
		local over, down = false, false
		local api: any = { rest = rest, hover = hover, press = press, off = false }
		function api.paint()
			local name = not api.off and (down and api.press or over and api.hover) or api.rest
			if name then
				color(b, "BackgroundColor3", name, 0.12)
			end
			H.move(b, "BackgroundTransparency", name and 0 or 1, 0.12)
		end
		on(b, "MouseEnter", function()
			over = true
			api.paint()
		end)
		on(b, "MouseLeave", function()
			over, down = false, false
			api.paint()
		end)
		on(b, "MouseButton1Down", function()
			down = true
			api.paint()
		end)
		on(b, "MouseButton1Up", function()
			down = false
			api.paint()
		end)
		if not rest then
			color(b, "BackgroundColor3", hover)
		end
		api.paint()
		return api
	end

	local LOOKS: any = { accent = { "accent", "accentHover", "accentPress", "onAccent" }, plain = { "raised", "raisedHover", "raisedPress", "text" }, danger = { "danger", "dangerHover", "dangerPress", "bad" } }
	-- { text, style = "accent" | "plain" | "danger", fn, confirm, Size, Position, ... }. fn runs in its own thread, a text it returns is shown.
	-- Returns the button and its state: state.style(name), state.label(text)
	function H.button(parent, o): (any, any)
		local props: any = {}
		for k, v in o do
			if string.match(k, "^%u") then
				props[k] = v
			end
		end
		local label = o.text or props.Text or ""
		props.Name = props.Name or "Button"
		props.Text = label
		props.Font = props.Font or BOLD
		props.TextSize = props.TextSize or 18
		props.AutoButtonColor = false
		props.Size = props.Size or UDim2.new(1, 0, 0, 36)
		props.Parent = parent
		local b = new("TextButton", props, { corner(o.corner or 18) })
		local state = H.react(b, "raised", "raisedHover", "raisedPress")
		local shine = H.shade(b, "button")
		on(b, "MouseEnter", function() -- the light runs over it once
			if shine.Enabled then
				H.place(shine, "Offset", Vector2.new(-0.6, 0))
				H.move(shine, "Offset", Vector2.new(0, 0), 0.5)
			end
		end)
		local look = o.style or "plain"
		local shown: any = nil
		local function dress(name)
			if name ~= shown then
				shown = name
				local c = LOOKS[name] or LOOKS.plain
				state.rest, state.hover, state.press = c[1], c[2], c[3]
				color(b, "TextColor3", c[4])
				put(shine, "Enabled", name == "accent")
				state.paint()
			end
		end
		local asked: any = nil
		function state.style(name)
			look = name
			if not asked then
				dress(name)
			end
		end
		function state.label(t)
			label = t
			if not asked then
				put(b, "Text", t)
			end
		end
		dress(look)
		local function calm()
			asked = nil
			b.Text = label
			dress(look)
		end
		on(b, "Activated", function()
			local ask = o.confirm
			if type(ask) == "function" then
				ask = ask()
			end
			if state.off then
				return
			elseif ask and not asked then -- the second click within 3 s counts
				local mine = {}
				asked = mine
				b.Text = "Sure?"
				dress("danger")
				task.delay(3, function()
					if asked == mine and H.alive then
						guard("panel button", calm)
					end
				end)
				return
			elseif asked then
				calm()
			end
			if o.fn then
				task.spawn(function()
					local tone: any = nil -- fn may return the kind as a second value. A green tick would call every refusal a success
					local said = guard("button " .. tostring(o.name or label), function()
						local answer, kind = o.fn()
						tone = kind
						return answer
					end)
					if type(said) == "string" and said ~= "" then
						H.answer(said, tone or "info")
					end
				end)
			end
		end)
		return b, state
	end

	-- a progress bar: returns set(0..1, colour?) and the frame
	function H.bar(parent, props): (any, any)
		local p: any = props and table.clone(props) or {}
		local cells = p.Cells -- a number: the bar is cut into that many cells, and a light runs through it while the farm works
		p.Cells = nil
		p.Name = p.Name or "Bar"
		p.Size = p.Size or UDim2.new(1, 0, 0, 6)
		p.BackgroundColor3 = p.BackgroundColor3 or "raised"
		p.Parent = parent
		local track = new("Frame", p, { corner(3) })
		local fill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = "accent", Parent = track }, { corner(3) })
		local beam = H.shade(fill, "beam")
		if cells then
			local light = new("Frame", { Name = "Light", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0, Parent = fill }, { corner(3) })
			H.loop(H.shade(light, "sheen"), 2.2, { Offset = Vector2.new(-1, 0) }, { Offset = Vector2.new(1, 0) }, 0.6)
			for i = 1, cells - 1 do
				new("Frame", { Name = "Cut" .. i, Position = UDim2.new(i / cells, -1, 0, 0), Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = "card", ZIndex = 3, Parent = track })
			end
		end
		return function(share, tone)
			put(beam, "Enabled", tone == nil or tone == "accent")
			share = tonumber(share) or 0
			share = share == share and math.clamp(share, 0, 1) or 0
			H.move(fill, "Size", UDim2.fromScale(math.floor(share * 500) / 500, 1), 0.35)
			color(fill, "BackgroundColor3", tone or "accent")
		end, track
	end

	-- cards and rows -----------------------------------------------------------------------------------
	function H.rim(): any -- the border of a card, lit from above
		local s = stroke("edge")
		H.shade(s, "edge")
		return s
	end
	local TALL = UserInputService.TouchEnabled == true and 36 or 32 -- height of buttons and lists in a row
	local EDGE = 14 -- from the edge of a card to its text; the rows themselves stand 4 px inside, for their round hover plate
	-- returns the frame for the rows; its Parent is the card
	function H.card(parent, title, order): any
		local card = new("Frame", {
			Name = tostring(title or "Card"),
			LayoutOrder = order or 0,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = "card",
			Visible = true,
			Parent = parent,
		}, { corner(18), H.rim(), list(0) })
		H.shade(card, "glass")
		if title and title ~= "" then
			pad(EDGE).Parent = text(card, "heading", { Name = "Title", Text = title, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 42), TextYAlignment = Enum.TextYAlignment.Center })
		end
		return box({ Name = "Rows", LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = card }, { list(0), pad(4, 0, 4, 4) })
	end
	local made = 0
	-- { title, hint, order, name, width = room for the control on the right, tall = the control is a button or a field, click = the whole row is a button,
	-- indent }. Returns the row, the frame on the right, and a table with title, hint and texts
	function H.row(card, o): (any, any, any)
		made += 1
		local width = o.width or 0
		local indent = EDGE - 4 + (o.indent and 14 or 0)
		local row = new(o.click and "TextButton" or "Frame", {
			Name = tostring(o.name or o.title or "Row"),
			LayoutOrder = o.order or made,
			Size = UDim2.new(1, 0, 0, 44),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Visible = true,
			Parent = card,
		}, { corner(8) })
		if o.click then
			row.Text = ""
			row.AutoButtonColor = false
		end
		new("Frame", { Name = "Hairline", Position = UDim2.fromOffset(EDGE - 4, 0), Size = UDim2.new(1, -2 * (EDGE - 4), 0, 1), BackgroundColor3 = "line", Parent = row })
		local hinted = o.hint ~= nil and o.hint ~= ""
		local top = o.tall and 6 or hinted and 10 or 13
		local texts = box({ Name = "Texts", Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = row }, {
			list(o.tall and 4 or 2),
			pad(indent, top, EDGE - 4, o.tall and not hinted and 6 or 11),
		})
		local room = width > 0 and width + 10 or 0
		local parts: any = { texts = texts, top = top }
		if o.title then
			parts.title = text(texts, "body", { Name = "Title", Text = o.title, LayoutOrder = 1, Size = UDim2.new(1, -room, 0, o.tall and TALL or 18), AutomaticSize = Enum.AutomaticSize.Y, TextYAlignment = Enum.TextYAlignment.Center })
		end
		if hinted then
			parts.hint = text(texts, "small", { Name = "Hint", Text = o.hint, LayoutOrder = 2, Size = UDim2.new(1, o.tall and 0 or -room, 0, 16), AutomaticSize = Enum.AutomaticSize.Y })
		end
		local right = box({ Name = "Right", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -(EDGE - 4), 0, o.tall and 6 or hinted and 16 or 11), Size = UDim2.fromOffset(width, o.tall and TALL or 22), Visible = width > 0, Parent = row })
		if o.indent then
			new("Frame", { Name = "Branch", Position = UDim2.fromOffset(EDGE, top + (o.tall and TALL / 2 - 7 or 2)), Size = UDim2.fromOffset(2, 14), BackgroundColor3 = "off", Parent = row }, { corner(1) })
		end
		return row, right, parts
	end

	-- what a page paints every half second: everything made by H.stat and H.control while the page is built
	local making: any = nil
	function H.collect(paints, fn, ...): any -- 97_ui builds a page inside this
		local before = making
		making = paints
		local ok, v = pcall(fn, ...)
		making = before
		if not ok then
			error(v, 0)
		end
		return v
	end
	local function live(fn)
		if making then
			table.insert(making, fn)
		end
		guard("panel first paint", fn)
	end

	-- a live line: soft name on the left, the value on the right. fn() -> text, name of a colour or nil
	function H.stat(card, title, fn, order): any
		local titled = title ~= nil and title ~= ""
		local row, _, parts = H.row(card, { title = titled and title or nil, order = order, name = titled and title or "Info" })
		if titled then
			color(parts.title, "TextColor3", "soft")
			parts.title.Size = UDim2.new(0.42, -10, 0, 18)
		end
		local value: any
		local share: any = nil
		local function split(v) -- the longer of the two gets more room
			local s = titled and math.clamp(math.ceil(#v / (#v + #title) * 5) / 5, 0.4, 0.6) or 1
			if #v > 24 then
				s = titled and 0.6 or 1
			elseif titled and #v <= 6 then
				s = 0.25
			end
			if titled and s ~= share then
				share = s
				put(parts.title, "Size", UDim2.new(1 - s, -10, 0, 18))
				put(value, "Position", UDim2.fromScale(1 - s, 0))
				put(value, "Size", UDim2.new(s, -(EDGE - 4), 0, 43))
			end
		end
		value = text(row, "body", {
			Name = "Value",
			Position = UDim2.new(titled and 0.42 or 0, titled and 0 or EDGE - 4, 0, 0),
			Size = UDim2.new(titled and 0.58 or 1, titled and -(EDGE - 4) or -2 * (EDGE - 4), 0, 43),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextXAlignment = titled and RIGHT or LEFT,
		})
		pad(0, 13, 0, 12).Parent = value
		local name = "row " .. tostring(title or "info")
		local function paint()
			local v, tone = nil, nil
			guard(name, function()
				v, tone = fn()
			end)
			local shown = (v == nil or v == "") and "-" or tostring(v)
			split(shown)
			put(value, "Text", shown)
			color(value, "TextColor3", tone or "text")
		end
		live(paint)
		return { row = row, value = value, paint = paint }
	end

	-- the list above everything: one for all dropdowns ------------------------------------------------------
	local pop: any = nil
	local LINE_H = UserInputService.TouchEnabled == true and 40 or 36
	local function buildPopup()
		local layer = new("TextButton", { Name = "Popup", Text = "", AutoButtonColor = false, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, ZIndex = 50, Parent = H.screen })
		local frame = new("Frame", { Name = "List", BackgroundColor3 = "float", Active = true, Parent = layer }, { corner(10), stroke("off") })
		local scaler = new("UIScale", { Scale = 1, Parent = frame })
		local field = new("TextBox", {
			Name = "Search",
			Position = UDim2.fromOffset(6, 6),
			Size = UDim2.new(1, -12, 0, 34),
			BackgroundColor3 = "raised",
			Font = MEDIUM,
			TextSize = 18,
			TextColor3 = "text",
			PlaceholderText = "Search",
			PlaceholderColor3 = "soft",
			Text = "",
			ClearTextOnFocus = false,
			TextXAlignment = LEFT,
			Parent = frame,
		}, { corner(7), pad(10) })
		local all = H.button(frame, { Name = "All", text = "All", Size = UDim2.new(0.5, -9, 0, 34), corner = 7 })
		local none = H.button(frame, { Name = "None", text = "None", Size = UDim2.new(0.5, -9, 0, 34), corner = 7 })
		local scroll = new("ScrollingFrame", {
			Name = "Scroll",
			BackgroundTransparency = 1,
			CanvasSize = UDim2.fromOffset(0, 0),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollBarThickness = 4,
			ScrollBarImageColor3 = "off",
			Parent = frame,
		})
		local empty = text(frame, "small", { Name = "Empty", Text = "Nothing found", TextXAlignment = CENTER, Size = UDim2.new(1, 0, 0, 36), Visible = false })
		pop = { layer = layer, frame = frame, scaler = scaler, search = field, all = all, none = none, scroll = scroll, empty = empty, lines = {}, open = nil }
		H.popup = pop
		on(layer, "Activated", function()
			H.closeList()
		end)
		for b, yes in { [all] = true, [none] = false } do
			on(b, "Activated", function()
				if pop.open and pop.open.setAll then
					pop.open.setAll(yes)
					pop.paint()
				end
			end)
		end
		local function line(i)
			local w = pop.lines[i]
			if not w then
				w = {}
				w.button = new("TextButton", { Name = "Line" .. i, Text = "", AutoButtonColor = false, Position = UDim2.fromOffset(6, (i - 1) * LINE_H), Size = UDim2.new(1, -12, 0, LINE_H - 2), Visible = true, Parent = scroll }, { corner(7) })
				w.react = H.react(w.button, nil, "raised", "raisedPress")
				w.text = text(w.button, "body", { Name = "Text", Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -40, 1, 0) })
				w.note = text(w.button, "small", { Name = "Note", TextXAlignment = RIGHT, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.new(0.35, 0, 1, 0), Visible = false })
				w.tick, w.tint = H.icon(w.button, "check", { Name = "Tick", tone = "accent", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, LINE_H / 2 - 9) })
				on(w.button, "Activated", function()
					local o, v = pop.open, w.value
					if o and v ~= nil then
						if not o.many then
							H.closeList()
						end
						o.pick(v)
						pop.paint()
					end
				end)
				pop.lines[i] = w
			end
			return w
		end
		function pop.paint()
			local o = pop.open
			if not o then
				return
			end
			local query, n = field.Visible and tostring(field.Text or "") or "", 0
			for _, v in o.values do
				if n < 60 and Logic.uiMatch(query, v[2] .. " " .. tostring(v[3] or "")) then
					n += 1
					local w = line(n)
					w.value = v[1]
					local yes = o.has ~= nil and o.has(v[1]) == true
					put(w.button, "Visible", true)
					put(w.text, "Text", v[2])
					put(w.text, "Size", UDim2.new(1, v[3] and -94 or -40, 1, 0)) -- a note is the name of a tab, at most 70 px
					put(w.note, "Text", v[3] or "")
					put(w.note, "Visible", v[3] ~= nil)
					color(w.text, "TextColor3", (yes or not o.many) and "text" or "soft")
					put(w.text, "Font", yes and not o.many and BOLD or MEDIUM)
					put(w.tick, "Visible", yes)
				end
			end
			for i = n + 1, #pop.lines do
				put(pop.lines[i].button, "Visible", false)
			end
			put(empty, "Visible", n == 0)
			put(empty, "Position", UDim2.fromOffset(0, pop.head))
			put(scroll, "CanvasSize", UDim2.fromOffset(0, n * LINE_H))
			local h = pop.head + math.clamp(n, 1, pop.max) * LINE_H + 4
			put(frame, "Size", UDim2.fromOffset(pop.width, h))
			pop.settle(h)
		end
		H.bind(field:GetPropertyChangedSignal("Text"), function()
			guard("panel list", pop.paint)
		end)
	end
	-- { values = { { value, label, note? } }, has(value), pick(value), many, setAll(bool), closed(), width, search = false }
	function H.openList(anchor, o)
		if not H.screen then
			return
		elseif not pop then
			buildPopup()
		end
		local scale = H.scale or 1
		pop.open, pop.anchor = o, anchor
		pop.search.Text = ""
		put(pop.scaler, "Scale", scale)
		local searching = o.search ~= false and #o.values >= 9
		put(pop.search, "Visible", searching)
		put(pop.all, "Visible", o.setAll ~= nil)
		put(pop.none, "Visible", o.setAll ~= nil)
		put(pop.all, "Position", UDim2.fromOffset(6, searching and 44 or 6))
		put(pop.none, "Position", UDim2.new(0.5, 3, 0, searching and 44 or 6))
		pop.head = 6 + (searching and 38 or 0) + (o.setAll and 38 or 0)
		put(pop.scroll, "Position", UDim2.fromOffset(0, pop.head))
		put(pop.scroll, "Size", UDim2.new(1, -2, 1, -pop.head - 4))
		put(pop.scroll, "CanvasPosition", Vector2.new(0, 0))
		local at, size, origin, room = anchor.AbsolutePosition, anchor.AbsoluteSize, pop.layer.AbsolutePosition, pop.layer.AbsoluteSize
		local known = at and size and origin and room and room.X > 0 and true or false
		pop.width = math.max(o.width or 196, known and math.floor(size.X / scale) or 0)
		pop.max = known and math.clamp(math.floor((room.Y / scale - 16 - pop.head) / LINE_H), 2, 8) or 8
		function pop.settle(h)
			if known then -- below the control, above it when there is no room
				local w = pop.width * scale
				local x = math.clamp(at.X + size.X - w - origin.X, 8, math.max(8, room.X - w - 8))
				local y = at.Y + size.Y + 6 - origin.Y
				if y + h * scale > room.Y - 8 then
					local above = at.Y - origin.Y - 6 - h * scale
					y = above >= 8 and above or math.max(8, room.Y - 8 - h * scale)
				end
				put(pop.frame, "Position", UDim2.fromOffset(math.floor(x), math.floor(y)))
			end
		end
		put(pop.layer, "Visible", true)
		pop.paint()
	end
	function H.closeList()
		if pop and pop.open then
			local o = pop.open
			pop.open = nil
			put(pop.layer, "Visible", false)
			if o.closed then
				o.closed()
			end
		end
	end

	-- controls --------------------------------------------------------------------------------------------------
	local function allowedNow(o) -- false while the switch this one depends on is off
		local key, n = o.needs, 0
		while key and n < 4 do
			if CFG[key] == false then
				return false
			end
			local up = nil
			for _, x in Ctx.options do
				if x.key == key then
					up = x.needs
				end
			end
			key, n = up, n + 1
		end
		return true
	end
	function H.values(o): any
		local v = o.values
		if type(v) == "function" then
			v = guard("list " .. tostring(o.key), v)
		end
		return Logic.hubValues(v)
	end
	local function say(o, what)
		Ctx.log(tostring(o.title) .. what)
	end
	local rowsOf: any = {} -- key or title -> row, for H.flash
	-- each maker returns the row, its texts and paint(open); open = false while the option is greyed out
	local KIND: any = {}
	function KIND.toggle(card, o): (any, any, any)
		local row, right, parts = H.row(card, { title = o.title, hint = o.hint, order = o.order, name = o.key, width = 40, click = true, indent = o.needs })
		local plate = H.react(row, nil, "cardHover", "cardPress")
		local track = new("Frame", { Name = "Switch", Size = UDim2.fromOffset(40, 22), Parent = right }, { corner(11) })
		local beam = H.shade(track, "beam")
		local glow = new("UIStroke", { Thickness = 3, Color = "accent", Transparency = 1, Parent = track })
		local knob = new("Frame", { Name = "Knob", Size = UDim2.fromOffset(16, 16), Parent = track }, { corner(8) })
		on(row, "Activated", function()
			if allowedNow(o) then
				local yes = CFG[o.key] ~= true
				Ctx.set(o.key, yes)
				say(o, yes and " on" or " off")
				if yes and o.tells and CFG.HubNotify == false then -- a switch that does nothing but show messages
					H.answer('No message will come: "Show notifications" on the Interface tab is off', "warn", 8)
				end
				H.refresh()
			end
		end)
		return row, parts, function(open)
			local yes = CFG[o.key] == true
			plate.off = not open
			color(track, "BackgroundColor3", not open and "raised" or yes and "accent" or "off", 0.15)
			color(knob, "BackgroundColor3", not open and "faint" or yes and "knob" or "soft", 0.15)
			H.move(knob, "Position", UDim2.fromOffset(yes and 21 or 3, 3), 0.28, true)
			put(beam, "Enabled", yes and open == true)
			H.move(glow, "Transparency", yes and open and 0.8 or 1, 0.2)
		end
	end
	-- a button that shows a value: the closed dropdown and the key picker. SLIM leaves the title room for one line
	local WIDE, SLIM = 132, 108
	local function valueButton(right, arrow): (any, any, any)
		local b = new("TextButton", { Name = "Value", Text = "", AutoButtonColor = false, Size = UDim2.fromScale(1, 1), Parent = right }, { corner(8) })
		local react = H.react(b, "raised", "raisedHover", "raisedPress")
		local label = text(b, "body", { Name = "Text", Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, arrow and -30 or -20, 1, 0), TextXAlignment = arrow and LEFT or CENTER })
		local tint: any = nil
		if arrow then
			tint = select(2, H.icon(b, "down", { Name = "Arrow", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, TALL / 2 - 8) }))
		end
		return b, label, function(open)
			react.off = not open
			color(label, "TextColor3", open and "text" or "faint")
			if tint then
				tint(open and "soft" or "faint")
			end
		end
	end
	function KIND.choice(card, o): (any, any, any)
		local widest = 0
		for _, v in H.values(o) do
			widest = math.max(widest, Logic.hubTextWidth(v[2]))
		end
		local long = widest > WIDE - 30 -- a name that would be cut on the right gets a line of its own
		local row, right, parts = H.row(card, { title = o.title, hint = o.hint, order = o.order, name = o.key, width = not long and (widest > SLIM - 30 and WIDE or SLIM) or nil, tall = not long, indent = o.needs })
		if long then
			right = box({ Name = "Area", Size = UDim2.new(1, 0, 0, TALL), Position = UDim2.fromOffset(0, 6), Parent = box({ Name = "Below", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, TALL + 6), Parent = parts.texts }) })
		end
		local paint = H.dropdown(right, o)
		return row, parts, paint
	end
	-- the button of a choice alone: the row of a setting, or above a list. -> paint(open)
	function H.dropdown(parent, o, props): any
		local b, label, shade = valueButton(parent, true)
		for k, v in props or {} do
			b[k] = v
		end
		on(b, "Activated", function()
			if allowedNow(o) then
				H.openList(b, {
					values = H.values(o),
					has = function(v)
						return CFG[o.key] == v
					end,
					pick = function(v)
						if CFG[o.key] ~= v then
							Ctx.set(o.key, v)
							say(o, ": " .. Logic.hubLabel(H.values(o), v))
							H.refresh()
						end
					end,
				})
			end
		end)
		return function(open)
			put(label, "Text", Logic.hubLabel(H.values(o), CFG[o.key]))
			shade(open ~= false)
		end
	end
	function KIND.multi(card, o): (any, any, any)
		local row, right, parts = H.row(card, { title = o.title, hint = o.hint, order = o.order, name = o.key, width = SLIM, tall = true, indent = o.needs })
		local b, label, shade = valueButton(right, true)
		local function change(edit)
			local off = type(CFG[o.key]) == "table" and table.clone(CFG[o.key]) or {}
			edit(off)
			Ctx.set(o.key, off)
			H.refresh()
		end
		on(b, "Activated", function()
			if allowedNow(o) then
				local values = H.values(o)
				local before = Logic.hubMulti(values, CFG[o.key])
				H.openList(b, {
					values = values,
					many = true,
					has = function(v)
						return Ctx.allowed(o.key, v)
					end,
					pick = function(v)
						change(function(off)
							off[v] = not off[v] and true or nil
						end)
					end,
					setAll = function(yes)
						change(function(off)
							for _, v in values do
								off[v[1]] = not yes and true or nil
							end
						end)
					end,
					closed = function()
						local after = Logic.hubMulti(values, CFG[o.key])
						if after ~= before then
							say(o, ": " .. after)
						end
					end,
				})
			end
		end)
		return row, parts, function(open)
			put(label, "Text", (Logic.hubMulti(H.values(o), CFG[o.key])))
			shade(open)
		end
	end
	local MOUSE, TOUCH, MOVE = Enum.UserInputType.MouseButton1, Enum.UserInputType.Touch, Enum.UserInputType.MouseMovement
	local sliding: any = nil
	H.bind(UserInputService.InputChanged, function(input)
		if sliding and (input == sliding.input or (sliding.mouse and input.UserInputType == MOVE)) then
			guard("panel slider", sliding.to, input.Position.X)
		end
	end)
	H.bind(UserInputService.InputEnded, function(input)
		if sliding and (input == sliding.input or (sliding.mouse and input.UserInputType == MOUSE)) then
			local s = sliding
			sliding = nil
			guard("panel slider", s.done)
		end
	end)
	function KIND.slider(card, o): (any, any, any)
		local min, max, step = o.min or 0, o.max or 100, o.step or 1
		local row, right, parts = H.row(card, { title = o.title, hint = o.hint, order = o.order, name = o.key, width = 72, tall = true, indent = o.needs })
		local field = new("TextBox", { Name = "Number", Size = UDim2.fromScale(1, 1), BackgroundColor3 = "raised", Font = BOLD, TextSize = 18, TextColor3 = "text", Text = "", ClearTextOnFocus = true, Parent = right }, { corner(8) })
		local area = box({ Name = "Area", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 26), Active = true, Parent = parts.texts })
		local track = new("Frame", { Name = "Track", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 2), Size = UDim2.new(1, 0, 0, 6), BackgroundColor3 = "raised", Parent = area }, { corner(3) })
		local fill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = "accent", Parent = track }, { corner(3) })
		local knob = new("Frame", { Name = "Knob", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = "text", ZIndex = 2, Parent = track }, { corner(8) })
		local beam = H.shade(fill, "beam")
		local glow = new("UIStroke", { Thickness = 4, Color = "accent", Transparency = 0.8, Parent = knob })
		local typing, held = false, nil :: any
		local function show(v)
			local share = max > min and math.clamp((v - min) / (max - min), 0, 1) or 0
			put(fill, "Size", UDim2.fromScale(share, 1))
			put(knob, "Position", UDim2.new(share, 8 - 16 * share, 0.5, 0)) -- the knob stays inside the track
			if not typing then
				put(field, "Text", Logic.hubNumber(v, o.unit))
			end
		end
		local function set(x)
			local v = Logic.hubSnap(x, min, max, step)
			if v and v ~= CFG[o.key] then
				Ctx.set(o.key, v)
				say(o, ": " .. Logic.hubNumber(v, o.unit))
			end
			H.refresh()
		end
		on(area, "InputBegan", function(input)
			local mouse = input.UserInputType == MOUSE
			if (mouse or input.UserInputType == TOUCH) and allowedNow(o) then
				local at, size = track.AbsolutePosition, track.AbsoluteSize
				if not at or not size or size.X <= 0 then
					return
				end
				if H.scrolling then
					H.scrolling(false) -- the finger moves the knob, not the page
				end
				local s: any = { input = input, mouse = mouse }
				function s.to(x)
					held = Logic.hubSnap(min + math.clamp((x - at.X) / size.X, 0, 1) * (max - min), min, max, step)
					show(held)
				end
				function s.done()
					local v = held
					held = nil
					if H.scrolling then
						H.scrolling(true)
					end
					set(v) -- saved once, when the knob is let go
				end
				sliding = s
				s.to(input.Position.X)
			end
		end)
		on(field, "Focused", function()
			typing = true
		end)
		on(field, "FocusLost", function()
			typing = false
			local v = tonumber((string.match(tostring(field.Text or ""), "%-?%d+%.?%d*")))
			if v and allowedNow(o) then
				set(v)
			end
			show(tonumber(CFG[o.key]) or min)
		end)
		return row, parts, function(open)
			show(held or tonumber(CFG[o.key]) or min)
			put(field, "TextEditable", open)
			color(field, "TextColor3", open and "text" or "faint")
			color(fill, "BackgroundColor3", open and "accent" or "off")
			put(beam, "Enabled", open == true)
			H.move(glow, "Transparency", not open and 1 or held and 0.55 or 0.8, 0.15)
			color(knob, "BackgroundColor3", open and "text" or "faint")
		end
	end
	function KIND.text(card, o): (any, any, any)
		local row, _, parts = H.row(card, { title = o.title, hint = o.hint, order = o.order, name = o.key, indent = o.needs })
		local wrap = box({ Name = "Area", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 42), Parent = parts.texts })
		local field = new("TextBox", {
			Name = "Field",
			Position = UDim2.fromOffset(0, 6),
			Size = UDim2.new(1, 0, 0, 36),
			BackgroundColor3 = "raised",
			Font = MEDIUM,
			TextSize = 18,
			TextColor3 = "text",
			PlaceholderText = o.placeholder or "Type here",
			PlaceholderColor3 = "soft",
			Text = tostring(CFG[o.key] or ""),
			ClearTextOnFocus = false,
			ClipsDescendants = true,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = LEFT,
			Parent = wrap,
		}, { corner(8), pad(10) })
		local typing, shown = false, CFG[o.key]
		on(field, "Focused", function()
			typing = true
		end)
		on(field, "FocusLost", function()
			typing = false
			local v = tostring(field.Text or "")
			if type(CFG[o.key]) == "string" and v ~= CFG[o.key] and allowedNow(o) then
				shown = v
				Ctx.set(o.key, v)
				say(o, " saved")
				H.refresh()
			end
		end)
		return row, parts, function(open)
			if not typing and CFG[o.key] ~= shown then -- changed from outside: a profile was loaded
				shown = CFG[o.key]
				put(field, "Text", tostring(shown or ""))
			end
			put(field, "TextEditable", open)
			color(field, "TextColor3", open and "text" or "faint")
		end
	end
	function KIND.button(card, o): (any, any, any)
		local row, right, parts = H.row(card, { title = o.title, hint = o.hint, order = o.order, name = o.key or o.title, width = 84, tall = true, indent = o.needs })
		local b, state = H.button(right, {
			text = o.verb or o.text or Logic.hubVerb(o.title, o.tab),
			name = o.title,
			style = o.style,
			confirm = o.confirm,
			Size = UDim2.fromScale(1, 1),
			fn = function(): (any, any)
				local said, kind = nil, nil
				if allowedNow(o) and o.fn then
					said, kind = o.fn()
					H.refresh()
				end
				return said, kind
			end,
		})
		local rest = o.style == "danger" and "bad" or o.style == "accent" and "onAccent" or "text"
		return row, parts, function(open)
			if state.off == open then
				state.off = not open
				state.paint()
				color(b, "TextColor3", open and rest or "faint")
			end
		end
	end
	local picking: any = nil
	local pickedAt = -1
	H.bind(UserInputService.InputBegan, function(input)
		if picking and input.UserInputType == Enum.UserInputType.Keyboard then
			local p = picking
			picking = nil
			pickedAt = os.clock()
			guard("panel key", p, input.KeyCode)
		end
	end)
	function H.picking(): boolean -- true for the press that chooses a key, too: the panel must not hide with it
		return picking ~= nil or os.clock() - pickedAt < 0.05
	end
	function KIND.key(card, o): (any, any, any)
		local row, right, parts = H.row(card, { title = o.title, hint = o.hint, order = o.order, name = o.key, width = WIDE, tall = true, indent = o.needs })
		local b, label, shade = valueButton(right, false)
		local mine: any = nil
		on(b, "Activated", function()
			if not allowedNow(o) then
				return
			elseif picking then -- a second click gives up
				picking = nil
				H.refresh()
				return
			end
			mine = function(code)
				local name = code.Name
				if name == "Backspace" and o.default == "" then
					name = "" -- no key
				end
				local other: any = nil -- one press would do both
				for _, x in Ctx.options do
					if x.kind == "key" and x.key ~= o.key and name ~= "" and CFG[x.key] == name and allowedNow(x) then
						other = x
					end
				end
				if other then
					local tell = (H :: any).answer or H.notify
					tell(("%s is taken: %s. Choose another key"):format(Logic.keyName(name), tostring(other.title)), "warn")
				elseif name ~= "Escape" and name ~= "Unknown" and name ~= "F15" and -- F15 is what anti AFK presses
					 name ~= CFG[o.key] then
					Ctx.set(o.key, name)
					say(o, ": " .. Logic.keyName(name))
				end
				H.refresh()
			end
			picking = mine
			H.refresh()
		end)
		return row, parts, function(open)
			local waiting = mine ~= nil and picking == mine
			put(label, "Text", waiting and "Press a key" or Logic.keyName(CFG[o.key]))
			if waiting then
				color(label, "TextColor3", "accent")
			else
				shade(open)
			end
		end
	end
	local SAID = { good = true, warn = true, bad = true, soft = true, text = true }
	local function said(o): (any, any) -- the text of an "info" and its colour
		local v, tone = nil, nil
		if o.fn then
			v, tone = o.fn()
		end
		if v == nil or v == "" then
			return "-", "soft"
		end
		return v, SAID[tone] and tone or nil
	end
	function KIND.info(card, o): (any, any, any)
		local s = H.stat(card, o.title, function()
			local v, tone = said(o)
			return Logic.hubSaid(v), tone
		end, o.order)
		return s.row, {}, function()
			s.paint()
		end
	end
	-- colours as dots: a choice whose option has swatches = { [value] = Color3 or the name of a colour }
	local function swatches(card, o): (any, any, any)
		local row, _, parts = H.row(card, { title = o.title, hint = o.hint, order = o.order, name = o.key, indent = o.needs })
		local area = box({ Name = "Area", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 42), Parent = parts.texts })
		local values = H.values(o)
		local dots = {}
		for i, v in values do
			local b = new("TextButton", { Name = tostring(v[1]), Text = "", AutoButtonColor = false, Position = UDim2.new((i - 1) / #values, 0, 0, 6), Size = UDim2.new(1 / #values, 0, 0, 36), BackgroundTransparency = 1, Parent = area })
			new("Frame", { Name = "Dot", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(18, 18), BackgroundColor3 = o.swatches[v[1]] or "accent", Parent = b }, { corner(9) })
			local ring = box({ Name = "Ring", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(24, 24), Visible = false, Parent = b }, { corner(12), new("UIStroke", { Thickness = 2, Color = "text" }) })
			on(b, "Activated", function()
				if CFG[o.key] ~= v[1] then
					Ctx.set(o.key, v[1])
					say(o, ": " .. v[2])
					H.refresh()
				end
			end)
			dots[i] = { v[1], ring }
		end
		return row, parts, function()
			for _, d in dots do
				put(d[2], "Visible", CFG[o.key] == d[1])
			end
		end
	end

	-- draws one option. Returns { row, paint }; paint() brings it up to date and runs by itself while its page is open
	function H.control(card, o): any
		local make = o.swatches and swatches or KIND[o.kind]
		if not make then
			error("unknown kind of option: " .. tostring(o.kind))
		end
		local own = making
		making = nil -- the control paints its parts itself
		local ok, row, parts, inner = pcall(make, card, o)
		making = own
		if not ok then
			error(row, 0)
		end
		local w: any = { row = row, option = o }
		function w.paint()
			local there = o.kind == "button" or o.kind == "info" or CFG[o.key] ~= nil -- a section that could not start has no setting
			put(row, "Visible", there)
			if there then
				local open = allowedNow(o)
				if parts.title then
					color(parts.title, "TextColor3", open and "text" or "faint")
				end
				if parts.hint then
					color(parts.hint, "TextColor3", open and "soft" or "faint")
				end
				inner(open)
			end
		end
		rowsOf[tostring(o.key or o.title)] = row
		live(w.paint)
		return w
	end
	-- a card with nothing but live values: a strip over the whole width, the name small and the value below it.
	-- Returns the card and arrange(number of values in a line); the last value takes what is left of its line
	function H.strip(parent, title, options): (any, any)
		local card = new("Frame", { Name = title, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = "card", Parent = parent }, { corner(18), H.rim(), list(0), pad(0, 2, 0, 2) })
		H.shade(card, "glass")
		local lines, cells = {}, {}
		for i, o in options do
			local cell = box({ Name = o.title, LayoutOrder = i, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, { corner(8) })
			local rule = new("Frame", { Name = "Rule", Position = UDim2.fromOffset(0, 12), Size = UDim2.fromOffset(1, 34), BackgroundColor3 = "line", Parent = cell })
			local texts = box({ Name = "Texts", Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = cell }, { list(2), pad(EDGE, 10, 8, 11) })
			text(texts, "small", { Name = "Title", Text = o.title, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 16) })
			local value = text(texts, "heading", { Name = "Value", LayoutOrder = 2 })
			cells[i] = { cell, rule }
			rowsOf[tostring(o.key or o.title)] = cell
			live(function()
				local v, tone = nil, nil
				guard("row " .. tostring(o.title), function() -- passes on only one value
					v, tone = said(o)
				end)
				put(value, "Text", Logic.hubSaid(v or "-"))
				color(value, "TextColor3", v == nil and "soft" or tone or "text")
			end)
		end
		local across = 0
		return card, function(n)
			if n == across then
				return
			end
			across = n
			for i, c in cells do
				local at, col = (i - 1) // n + 1, (i - 1) % n
				if not lines[at] then
					lines[at] = box({ Name = "Line" .. at, LayoutOrder = at, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = card }, { list(0, true) })
				end
				put(c[1], "Parent", lines[at])
				put(c[1], "Size", UDim2.new((i == #cells and n - col or 1) / n, 0, 0, 0))
				put(c[2], "Visible", col > 0)
			end
			for i, l in lines do
				put(l, "Visible", i <= math.ceil(#cells / n))
			end
		end
	end
	function H.rowOf(key): any
		return rowsOf[tostring(key)]
	end
	function H.flash(key): boolean -- shows where a setting is: its row lights up for a moment
		local row = rowsOf[tostring(key)]
		if not row then
			return false
		end
		local before = bound[row] and bound[row].BackgroundColor3 or "cardHover"
		color(row, "BackgroundColor3", "tint")
		H.place(row, "BackgroundTransparency", 0)
		task.delay(1.2, function()
			if H.alive then
				guard("panel flash", function()
					H.move(row, "BackgroundTransparency", 1, 0.2)
					task.wait(0.2)
					color(row, "BackgroundColor3", before)
				end)
			end
		end)
		return true
	end

	-- pages and tabs: 97_ui.luau replaces open and refresh once the window stands -------------------------------------
	function H.page(def): any -- { id, build = function(p) ... return { paint = function() end } end }
		H.pages[def.id] = def
		return def
	end
	function H.open(tab, key)
		H.wanted = { tab, key }
	end
	function H.refresh() end
	function H.away(): any -- the built pages that are not open
		return {}
	end

	-- notifications: bottom right, at most three -------------------------------------------------------------------
	local TONES: any = { info = "accent", good = "good", warn = "warn", bad = "bad" }
	local SIGNS = { info = "info", good = "check", warn = "warn", bad = "close" }
	local toasts: any = {}
	local holder: any = nil
	local turn = 0
	function H.answer(what, kind, seconds) -- to something the player just did: also with the notifications switched off. H.notify does not wait, so nobody sees the change
		local shown = CFG.HubNotify
		CFG.HubNotify = true
		pcall(H.notify, what, kind, seconds)
		CFG.HubNotify = shown
	end
	local function toastCard(): any
		local scale = H.scale or 1
		if not holder then
			holder = box({ Name = "Toasts", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -12, 1, -12), Size = UDim2.fromOffset(300, 0), AutomaticSize = Enum.AutomaticSize.Y, ZIndex = 60, Parent = H.screen }, { list(8), new("UIScale", { Scale = 1 }) })
		end
		put(holder:FindFirstChildOfClass("UIScale"), "Scale", scale)
		local room = H.screen.AbsoluteSize
		put(holder, "Size", UDim2.fromOffset(room and room.X > 0 and math.min(300, math.floor(room.X / scale) - 24) or 300, 0))
		local free, oldest = nil :: any, nil :: any
		for _, t in toasts do
			if not t.on then
				free = free or t
			elseif not oldest or t.keep < oldest.keep or (t.keep == oldest.keep and t.order < oldest.order) then
				oldest = t
			end
		end
		if free then
			return free
		elseif #toasts >= 3 then
			return oldest
		end
		local t: any = { on = false, keep = 0, order = 0 }
		t.slot = box({ Name = "Toast" .. #toasts + 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, Parent = holder })
		t.card = new("TextButton", { Name = "Card", Text = "", AutoButtonColor = false, Size = UDim2.new(1, 0, 0, 48), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = "card", Parent = t.slot }, { corner(13), H.rim() })
		t.line = new("Frame", { Name = "Time", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 13, 1, -1), Size = UDim2.new(1, -26, 0, 2), Parent = t.card }, { corner(1) })
		t.disc = new("Frame", { Name = "Disc", Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(24, 24), Parent = t.card }, { corner(12) })
		t.signs = {}
		for kind, name in SIGNS do
			t.signs[kind] = H.icon(t.disc, name, { Name = kind, tone = "side", Position = UDim2.fromOffset(4, 4), Visible = false })
		end
		t.text = text(t.card, "body", { Name = "Text", Position = UDim2.fromOffset(46, 0), Size = UDim2.new(1, -58, 0, 47), AutomaticSize = Enum.AutomaticSize.Y })
		pad(0, 15, 0, 14).Parent = t.text
		on(t.card, "Activated", function()
			t.on = false
			put(t.slot, "Visible", false)
		end)
		table.insert(toasts, t)
		return t
	end
	function H.notify(what, kind, seconds, must) -- kind: info good warn bad. must = also with the notifications switched off
		if not H.alive or not H.screen or (CFG.HubNotify == false and not must) then
			return
		end
		guard("notification", function()
			local tone = TONES[kind] and kind or "info"
			local stay = seconds or 4
			local t: any = nil
			for _, x in toasts do -- the same text again: it only stays longer
				if x.on and x.text.Text == tostring(what) then
					t = x
				end
			end
			local fresh = t == nil
			t = t or toastCard()
			turn += 1
			local mine = turn
			t.on, t.order, t.keep = true, mine, stay
			put(t.text, "Text", tostring(what))
			color(t.disc, "BackgroundColor3", TONES[tone])
			color(t.line, "BackgroundColor3", TONES[tone])
			for name, sign in t.signs do
				put(sign, "Visible", name == tone)
			end
			put(t.slot, "LayoutOrder", mine)
			put(t.slot, "Visible", true)
			if fresh then
				H.place(t.card, "Position", UDim2.fromOffset(40, 0))
				H.move(t.card, "Position", UDim2.fromOffset(0, 0), 0.3, true)
			end
			H.place(t.line, "Size", UDim2.new(1, -26, 0, 2))
			if not H.calm() then
				Ctx.TweenService:Create(t.line, TweenInfo.new(stay, Enum.EasingStyle.Linear), { Size = UDim2.fromOffset(0, 2) }):Play()
			end
			task.delay(stay, function()
				if H.alive and t.on and t.order == mine then
					t.on = false
					put(t.slot, "Visible", false)
				end
			end)
		end)
	end
end
end)

-- ==================== 96_lists.luau ====================
Ctx.part("96_lists", function()
do
	-- hands the pages that the game's sections described with Ctx.page (20_farm) to the panel library
	local api = Ctx :: any
	local H: any = api.Hub
	for _, d in H and api.pageList or {} do
		H.page({ id = d.id, build = function(p)
			local paints = d.build(p)
			return { paint = function()
				for i, fn in paints do
					H.guard(("page %s list %d"):format(d.id, i), fn)
				end
			end }
		end })
	end
end
end)

-- ==================== 96_pages.luau ====================
Ctx.part("96_pages", function()
do
	--[[ The hand-made pages Home, Progress and Log, drawn with Ctx.Hub (95_hub). START/STOP, the running time and the yellow problem line belong to the
	window (97_ui) and are on every page, so Home does not repeat them. The game part fills this table; every field may be missing:
	Ctx.home = {
		money = { path = { "stats", "cash" }, name = "Cash" }, -- the number with the charts; Ctx.MONEY of 05_game when it is missing
		goals = function() return { { name = "Rebirth 4", what = "Cash", have = cash, need = price, group = "Rebirths" }, ... } end,
		tiles = function() return { { "Rebirths", 3 }, { "Speed", "12 of 50" }, ... } end, -- name, amount or text, shorter name for a phone
	}
	Amounts: a number, a text like "1.5e404" or what the game's big-number module makes (all through Ctx.lg).
	A goal: name, group (its card on Progress), and have + need, or only done = true/false. Optional: what (what is counted), eta (seconds), value (own text on
	the right), needs = { { name, have, need }, ... } (a checklist), steps = true (one segment per step, 2 to 14), locked, note = "ready" or what is missing,
	stops = "stops at Rebirth 3" (the player goes no further), powers = true (it grows by powers of ten).
	The next goal and the next buy are those of 80_brain: Ctx.brain.refresh() -> { goal = { label, key, have, req (log10), eta }, buy or target = { label,
	cost }, wait }. Without a goal there it is the first open one of goals(), with the time from the income 10_core measures. ]]
	local api = Ctx :: any -- home, goal, brain, cashPace come from other parts and may be missing
	local H: any = api.Hub
	if not H then
		return
	end
	local put, color, text, box = H.put, H.color, H.text, H.box
	local RIGHT = Enum.TextXAlignment.Right
	local AUTO = Enum.AutomaticSize.Y
	local INNER = 10 -- the rows of a card stand 4 px inside, texts start at 14
	local HISTORY = Ctx.GAME.slug .. "_history.txt" -- 90_report writes it with the first milestone
	local amount, capital = Logic.pageAmount, Logic.pageCapital

	-- values ------------------------------------------------------------------------------------
	local function ask(name, arg): any -- optional function of another part
		return type(api[name]) == "function" and H.guard(name, api[name], arg) or nil
	end
	local function home(): any
		return type(api.home) == "table" and api.home or {}
	end
	local cached: any = {}
	local function listOf(name): any -- home.goals() or home.tiles(), asked at most twice a second; {} after an error
		local c, now = cached[name], os.clock()
		if not c or now - c.at >= 0.4 then
			local fn = home()[name]
			local got = type(fn) == "function" and H.guard("home " .. name, fn) or fn
			c = { at = now, list = type(got) == "table" and got or {} }
			cached[name] = c
		end
		return c.list
	end
	local function money(): any -- { path, name } or nil
		local m = home().money or api.MONEY
		return type(m) == "table" and m.path and { path = m.path, name = tostring(m.name or m.label or "Money") } or nil
	end
	local function moneyLg(): number?
		local m = money()
		return m and Ctx.lg(Ctx.val(m.path)) or nil
	end
	local function moneyName(): string
		local m = money()
		return m and m.name or "Money"
	end
	local function timeTo(reqLg): number? -- seconds until the money is there, nil while nobody can tell
		local have = moneyLg()
		if not have or have >= reqLg then
			return have and 0
		end
		local income, pace = ask("income"), ask("cashPace")
		if pace and (reqLg > 300 or pace >= 1) then -- x10 in a minute or faster: it goes on like that, a fixed income would say years
			return pace > 0 and (reqLg - have) / pace * 60 or math.huge
		end
		return income and (income > 0 and (10 ^ reqLg - 10 ^ have) / income or math.huge) or nil
	end
	local function nowText(): (string, string) -- what the farm does, or why it does nothing, and the colour of the dot
		local phase = tostring(Farm.phase or "")
		if Farm.running then
			return capital(phase == "" and "running" or phase), "good"
		end
		local why = string.match(phase, "^stopped: (.+)$")
		if why then
			return "Stopped by itself: " .. why, "warn"
		elseif string.find(phase, "^paused") or string.find(phase, "^on a break") then
			return capital(phase), "soft"
		end
		return phase == "idle" and "Ready to start" or (tonumber(CFG.StoppedAt) or 0) > 0 and "Stopped by you" or "Stopped", "soft"
	end

	-- the money of the last 10 minutes for Home and of the whole session for Progress. Kept from the start, so that the charts are there when a page opens
	local CHART, CHART_STEP, LONG = 40, 15, 60 -- Home: 40 columns of 15 s. Progress: up to 60 columns
	local ten: any, session: any = {}, { step = 10 }
	local function sample()
		local lg = moneyLg()
		if not lg then
			return
		end
		local now = os.clock()
		if not ten.at or now - ten.at >= CHART_STEP - 0.5 then
			ten.at = now
			table.insert(ten, lg)
			if #ten >= CHART then -- the last column is the live value
				table.remove(ten, 1)
			end
		end
		Logic.pageRecord(session, now, lg, LONG)
	end
	task.spawn(function()
		while Farm.alive and H.alive do
			H.guard("money chart", sample)
			task.wait(5)
		end
	end)

	-- goals -----------------------------------------------------------------------------------------
	local function met(x): boolean
		if type(x.done) == "boolean" then
			return x.done
		end
		return x.need ~= nil and Ctx.lg(x.have) >= Ctx.lg(x.need)
	end
	local function lineOf(x, i): any -- one line of a list: name, text on the right, share, done, locked
		local done = met(x)
		local share, words = done and 1 or 0, x.value ~= nil and tostring(x.value) or nil
		if x.need ~= nil then
			local have, need = Ctx.lg(x.have), Ctx.lg(x.need)
			share = done and 1 or math.min(Logic.pageShare(have, need, x.powers), 0.99)
			words = words or amount(have) .. " of " .. amount(need)
		end
		return { name = tostring(x.name or "Goal " .. i), value = words or done and "done" or x.locked and "later" or "open", share = share, done = done, locked = x.locked == true and not done }
	end
	local function goalOf(x): any -- an entry of goals() -> the goal table the texts work with
		local g: any = { label = tostring(x.name or "Next goal"), key = x.what, eta = x.eta, note = x.note, stops = x.stops, powers = x.powers }
		local from = x
		if x.need == nil and type(x.needs) == "table" then -- the requirement that is furthest away stands for the goal
			local least = 2
			for i, n in x.needs do
				local l = lineOf(n, i)
				if not l.done and l.share < least and n.need ~= nil then
					least, from = l.share, n
				end
			end
			if from ~= x then
				g.key, g.powers = from.what or from.name, from.powers
			end
		end
		if from.need ~= nil then
			g.have, g.req = Ctx.lg(from.have), Ctx.lg(from.need)
			if g.eta == nil and string.lower(tostring(g.key)) == string.lower(moneyName()) then
				g.eta = timeTo(g.req)
			end
		end
		return g
	end
	local function goalNow(): (any, any) -- the next goal (nil without one) and the plain text of Ctx.goal()
		local g = nil
		pcall(function()
			g = api.brain.refresh().goal
		end)
		local said = ask("goal")
		if type(g) ~= "table" then
			g = nil
			local all = listOf("goals")
			local open = false
			for _, x in all do
				if not met(x) then
					open = true
					if not x.locked then
						g = goalOf(x)
						break
					end
				end
			end
			if #all > 0 and not open and said == nil then
				said = "everything done"
			end
		end
		return g, (said ~= nil and said ~= "") and tostring(said) or nil
	end
	-- the time of the goal, kept per goal: the brain may switch between two of them
	local etas: any = {}
	local function calm(g)
		if type(g) ~= "table" or type(g.eta) ~= "number" then
			return nil
		end
		local key, now = tostring(g.label) .. "/" .. tostring(g.key), os.clock()
		local e = etas[key]
		if not e then
			e = { points = {}, shown = false }
			etas[key] = e
		end
		local p = e.points
		if not p[1] or now - p[#p].t >= 2 then
			if p[1] and now - p[#p].t > 90 then
				table.clear(p)
			end
			table.insert(p, { t = now, eta = g.eta })
			if now - p[1].t > 60 then
				table.remove(p, 1)
			end
			e.shown = Logic.pageCalm(p, e.shown)
		end
		return e.shown
	end
	-- milestones of all sessions from the history file, else nil: then those still in the log are shown
	local readAt, kept: any = -math.huge, nil
	local function history(max): any
		if not (isfile and readfile) then
			return nil
		end
		if os.clock() - readAt >= 10 then
			readAt = os.clock()
			local ok, all = pcall(function()
				return isfile(HISTORY) and readfile(HISTORY) or nil
			end)
			kept = ok and type(all) == "string" and Logic.pageHistory(all, 100, os.date("%Y-%m-%d")) or nil
		end
		return kept and #kept > 0 and table.move(kept, 1, math.min(max, #kept), 1, {}) or nil
	end

	-- pieces ------------------------------------------------------------------------------------
	local function frameOf(rows): any -- the card around the rows
		return rows.Parent
	end
	local function side(rows, words): any -- a soft text at the right end of the card's title
		return text(frameOf(rows).Title, "small", { Name = "Side", Text = words or "", Size = UDim2.fromScale(1, 1), TextXAlignment = RIGHT })
	end
	local function block(rows, order, name, height): any -- a part of a card, as high as its content when no height is given
		local f = box({ Name = name, LayoutOrder = order, Size = UDim2.new(1, 0, 0, height or 0), Visible = true, Parent = rows })
		if not height then
			f.AutomaticSize = AUTO
		end
		return f
	end
	local function hairline(parent)
		return H.new("Frame", { Name = "Hairline", Position = UDim2.fromOffset(INNER, 0), Size = UDim2.new(1, -2 * INNER, 0, 1), BackgroundColor3 = "line", Parent = parent })
	end
	-- the sign in front of a step: a green tick, a ring in the accent colour (open) or a quiet ring (locked)
	local function mark(parent, x, y): any
		local ring = H.new("Frame", { Name = "Ring", Position = UDim2.fromOffset(x + 2, y + 2), Size = UDim2.fromOffset(12, 12), BackgroundColor3 = "card", ZIndex = 2, Visible = true, Parent = parent }, { H.corner(6) })
		local edge = H.new("UIStroke", { Thickness = 2, Color = "off", Parent = ring })
		local disc = H.new("Frame", { Name = "Done", Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = "good", ZIndex = 2, Visible = false, Parent = parent }, { H.corner(8) })
		H.icon(disc, "tick", { tone = "side", ZIndex = 3 })
		return function(kind)
			put(disc, "Visible", kind == "done")
			put(ring, "Visible", kind ~= "done")
			color(edge, "Color", kind == "next" and "accent" or "off")
		end
	end
	-- a goal or a requirement: sign, name, "have of need" and a bar, or one segment per step
	local function check(rows, order): any
		local f = block(rows, order, "Check" .. order, 44)
		local sign = mark(f, INNER, 5)
		local title = text(f, "body", { Name = "Label", Position = UDim2.fromOffset(INNER + 26, 4), Size = UDim2.new(0.5, -INNER - 26, 0, 18) })
		local value = text(f, "small", { Name = "Value", Position = UDim2.new(0.5, 0, 0, 5), Size = UDim2.new(0.5, -INNER, 0, 16), TextXAlignment = RIGHT })
		local set, bar = H.bar(f, { Name = "Bar", Position = UDim2.fromOffset(INNER + 26, 29), Size = UDim2.new(1, -2 * INNER - 26, 0, 5) })
		local line = box({ Name = "Steps", Position = UDim2.fromOffset(INNER + 26, 28), Size = UDim2.new(1, -2 * INNER - 23, 0, 7), Visible = false, Parent = f })
		local steps = {}
		return {
			frame = f,
			paint = function(l, x)
				sign(l.done and "done" or l.locked and "locked" or "next")
				local room = math.clamp(math.ceil(Logic.hubTextWidth(l.value) * 0.92) + 8, 56, 190) -- the name gets all that the value leaves
				put(title, "Size", UDim2.new(1, -2 * INNER - 26 - room, 0, 18))
				put(value, "Position", UDim2.new(1, -INNER - room, 0, 5))
				put(value, "Size", UDim2.fromOffset(room, 16))
				put(title, "Text", l.name)
				color(title, "TextColor3", l.locked and "soft" or "text")
				put(value, "Text", l.value)
				local need = x.steps and tonumber(x.need) or 0
				local split = need >= 2 and need <= 14
				put(bar, "Visible", not split)
				put(line, "Visible", split)
				if not split then
					set(l.share, l.done and "good" or "accent")
					return
				end
				local have = tonumber(x.have) or 0
				for i = 1, math.max(need, #steps) do
					steps[i] = steps[i] or select(2, H.bar(line, { Name = "S" .. i }))
					put(steps[i], "Visible", i <= need)
					put(steps[i], "Position", UDim2.fromScale((i - 1) / need, 0))
					put(steps[i], "Size", UDim2.new(1 / need, -3, 0, 7))
					color(steps[i], "BackgroundColor3", i <= have and (l.done and "good" or "accent") or "raised")
				end
			end,
		}
	end
	local function checks(card): any -- paint(list of goals) reuses the rows and returns how many are done
		local rows = {}
		return function(list): number
			local done = 0
			for i, x in list do
				rows[i] = rows[i] or check(card, i)
				local l = lineOf(x, i)
				rows[i].paint(l, x)
				put(rows[i].frame, "Visible", true)
				done += l.done and 1 or 0
			end
			for i = #list + 1, #rows do
				put(rows[i].frame, "Visible", false)
			end
			return done
		end
	end
	local function chartOf(parent, order, count, height): any -- paint(values): false = no data yet, the last column is the live value
		local area = box({ Name = "Columns", Position = UDim2.fromOffset(INNER, 0), Size = UDim2.new(1, -2 * INNER, 0, height), Parent = block(parent, order, "Chart", height) })
		local columns = {}
		for i = 1, count do
			columns[i] = H.new("Frame", { Name = "C" .. i, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale((i - 1) / count, 1), Size = UDim2.new(1 / count, -1, 0, 2), BackgroundColor3 = "raised", Parent = area }, { H.shade(nil, "fade") })
		end
		return function(values)
			for i, h in Logic.pageChart(values) do
				color(columns[i], "BackgroundColor3", h == 0 and "raised" or i == count and "accent" or "dim")
				put(columns[i], "Size", h == 0 and UDim2.new(1 / count, -1, 0, 2) or UDim2.new(1 / count, -1, h, 0))
			end
		end
	end
	local function axisOf(parent, order, from): any -- the words below a chart; returns the left one
		local axis = block(parent, order, "Axis", 28)
		text(axis, "small", { Name = "To", Text = "now", Position = UDim2.new(0.5, 0, 0, 5), Size = UDim2.new(0.5, -INNER, 0, 16), TextXAlignment = RIGHT })
		return text(axis, "small", { Name = "From", Text = from, Position = UDim2.fromOffset(INNER, 5), Size = UDim2.new(0.5, -INNER, 0, 16) })
	end
	local function paceWords(): string
		if not Farm.running then
			return "The farm is stopped"
		end
		local said = tostring(ask("cashPaceText") or "measuring the pace")
		return string.sub(said, 1, 1) == "x" and "Grows " .. said or capital(said)
	end

	-- Home ----------------------------------------------------------------------------------------
	local function buildHome(p)
		local function narrow()
			return type(p.narrow) == "function" and p.narrow() == true
		end

		-- the goal: what the farm does now, where that leads to, and how long it takes
		local hero = H.card(p.wide, nil, 1)
		frameOf(hero).Name = "Goal"
		local now = block(hero, 1, "Now")
		H.pad(INNER, 13, INNER, 12).Parent = now
		local dot = H.new("Frame", { Name = "Dot", Position = UDim2.fromOffset(0, 5), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = "soft", Parent = now }, { H.corner(4) })
		local doing = text(now, "body", { Name = "Text", Position = UDim2.fromOffset(18, 0), Size = UDim2.new(1, -18, 0, 18), AutomaticSize = AUTO })
		local goal = block(hero, 2, "Next")
		hairline(goal)
		local left = box({ Name = "What", Position = UDim2.fromOffset(INNER, 14), Size = UDim2.new(0.54, -INNER, 0, 0), AutomaticSize = AUTO, Parent = goal }, { H.list(2) })
		text(left, "small", { Name = "Caption", Text = "Next goal", LayoutOrder = 1 })
		local goalName = text(left, "title", { Name = "Name", LayoutOrder = 2 })
		local big = text(goal, "number", { Name = "Big", TextSize = 36, Position = UDim2.new(0.54, 0, 0, 10), Size = UDim2.new(0.46, -INNER, 0, 36), TextXAlignment = RIGHT })
		local bigLight = H.shade(big, "beam")
		local under = text(goal, "small", { Name = "Under", Position = UDim2.new(0.54, 0, 0, 49), Size = UDim2.new(0.46, -INNER, 0, 16), TextXAlignment = RIGHT })
		local detail = text(hero, "small", { Name = "Detail", LayoutOrder = 3 })
		H.pad(INNER, 6, INNER, 8).Parent = detail
		local track = block(hero, 4, "Progress", 24)
		local setGoal, goalBar = H.bar(track, { Name = "Bar", Cells = 40, Position = UDim2.fromOffset(INNER, 3), Size = UDim2.new(1, -2 * INNER, 0, 10) })
		local percent = text(track, "small", { Name = "Percent", Font = H.BOLD, TextColor3 = "text", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -INNER, 0, 0), Size = UDim2.fromOffset(40, 16), TextXAlignment = RIGHT })
		local buy = block(hero, 5, "Buy", 26)
		text(buy, "small", { Name = "Caption", Text = "Next buy", Position = UDim2.fromOffset(INNER, 2), Size = UDim2.fromOffset(62, 16) })
		local buyWhat = text(buy, "small", { Name = "What", TextColor3 = "text", Position = UDim2.fromOffset(INNER + 66, 2), Size = UDim2.new(1, -2 * INNER - 66 - 104, 0, 16) })
		local buyWhen = text(buy, "small", { Name = "When", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -INNER, 0, 2), Size = UDim2.fromOffset(104, 16), TextXAlignment = RIGHT })

		-- what the next goal still needs, or the goals after it
		local needs = H.card(p.left, "After that", 1)
		frameOf(needs).Name = "Needs"
		local needsCount, paintChecks = side(needs), checks(needs)

		-- the last milestones
		local news = H.card(p.left, "Last milestones", 2)
		frameOf(news).Name = "Milestones"
		local lines = {}
		for i = 1, 3 do
			local f = block(news, i, "M" .. i)
			hairline(f)
			local texts = box({ Name = "Texts", Position = UDim2.fromOffset(INNER, 0), Size = UDim2.new(1, -2 * INNER, 0, 0), AutomaticSize = AUTO, Parent = f }, { H.list(2), H.pad(0, 10, 0, 9) })
			lines[i] = {
				frame = f,
				title = text(texts, "body", { Name = "Title", LayoutOrder = 1, Size = UDim2.new(1, -56, 0, 18), AutomaticSize = AUTO }),
				sub = text(texts, "small", { Name = "Sub", LayoutOrder = 2 }),
				at = text(f, "small", { Name = "At", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -INNER, 0, 11), Size = UDim2.fromOffset(52, 16), TextXAlignment = RIGHT }),
			}
		end
		local noNews = text(news, "small", { Name = "None", Text = "None yet. Big steps of the farm show up here.", LayoutOrder = 9 })
		H.pad(INNER, 0, INNER, 12).Parent = noNews

		-- the money with its last 10 minutes
		local money = H.card(p.right, "Money", 1)
		frameOf(money).Name = "Money"
		side(money, "last 10 minutes")
		local value = text(block(money, 1, "Now", 32), "number", { Name = "Value", Position = UDim2.fromOffset(INNER, 0), Size = UDim2.new(1, -2 * INNER, 0, 30) })
		local pace = text(block(money, 2, "Pace", 28), "small", { Name = "Text", Position = UDim2.fromOffset(INNER, 2), Size = UDim2.new(1, -2 * INNER, 0, 16) })
		local paintColumns = chartOf(money, 3, CHART, 60)
		axisOf(money, 4, "10 min ago")

		-- the small numbers: those of the game, then the ones of this session
		local TILE, GAP, ACROSS = 56, 8, 3
		local grid = box({ Name = "Tiles", LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0), Parent = p.below or p.right })
		local tiles: any = {}
		local function tileAt(i): any
			if not tiles[i] then
				local f = H.new("Frame", { Name = "T" .. i, BackgroundColor3 = "card", Parent = grid }, { H.corner(12), H.rim(), H.shade(nil, "glass") })
				tiles[i] = {
					frame = f,
					label = text(f, "small", { Name = "Label", Position = UDim2.fromOffset(10, 9), Size = UDim2.new(1, -14, 0, 16) }),
					value = text(f, "heading", { Name = "Value", Position = UDim2.fromOffset(10, 28), Size = UDim2.new(1, -14, 0, 18) }),
				}
			end
			return tiles[i]
		end
		local function sentCalls(): number
			local n = 0
			for _, k in type(Ctx.stats.sent) == "table" and Ctx.stats.sent or {} do
				n += tonumber(k) or 0
			end
			return n
		end

		local function paintGoal()
			local g, said = goalNow()
			local t = Logic.pageGoal(g, said, Farm.running, calm(g))
			local what, tone = nowText()
			color(dot, "BackgroundColor3", tone)
			put(doing, "Text", what)
			put(goalName, "Text", t.name)
			put(big, "Text", t.big)
			put(big, "TextSize", string.find(t.big, "%d") and 36 or 26) -- a word is longer than a time
			color(big, "TextColor3", t.timed and "accent" or "text")
			put(bigLight, "Enabled", t.timed == true)
			put(under, "Text", t.under)
			put(detail, "Text", t.detail)
			put(detail, "Visible", t.detail ~= "")
			setGoal(t.share, t.share >= 1 and "good" or "accent")
			put(percent, "Text", t.timed and math.floor(t.share * 100) .. "%" or "") -- without a time the big number says it
			put(goalBar, "Size", UDim2.new(1, -2 * INNER - (t.timed and 46 or 0), 0, 10))
			local plan = nil
			pcall(function()
				plan = api.brain.refresh()
			end)
			local best = type(plan) == "table" and (plan.buy or plan.target) or nil
			local price = best and best.cost and Ctx.lg(best.cost)
			if price and g and g.req == price then -- the goal says it already
				best = nil
			end
			put(buy, "Visible", best ~= nil)
			if best then
				local eta = plan.buy and 0 or plan.wait or price and timeTo(price)
				local wait = eta and eta < 1 and "affordable now" or Farm.running and eta and eta < 86400 * 30 and (narrow() and "" or "about ") .. Logic.clock(eta) or ""
				local room = math.ceil(Logic.hubTextWidth(wait) * 0.92) + 6
				put(buyWhat, "Text", tostring(best.label or best.id) .. (price and not (eta and eta < 1) and " at " .. amount(price) or ""))
				put(buyWhat, "Size", UDim2.new(1, -2 * INNER - 66 - room, 0, 16))
				put(buyWhen, "Text", wait)
				put(buyWhen, "Size", UDim2.fromOffset(room, 16))
			end
		end
		local function paintNeeds()
			local all = listOf("goals")
			local first: any, list, done = nil, {}, 0
			for _, x in all do
				if met(x) then
					done += 1
				elseif not first and not x.locked then
					first = x
				elseif #list < 4 then
					table.insert(list, x)
				end
			end
			local own = first and type(first.needs) == "table" and #first.needs > 0 and first.needs or nil
			local n = paintChecks(own or list)
			put(frameOf(needs), "Visible", own ~= nil or #list > 0)
			put(frameOf(needs).Title, "Text", own and tostring(first.name) .. " needs" or "After that")
			put(needsCount, "Text", own and (first.stops or ("%d of %d done"):format(n, #own)) or ("%d of %d done"):format(done, #all))
		end
		local function paintMoney()
			local live = moneyLg()
			put(frameOf(money), "Visible", live ~= nil)
			if not live then
				return
			end
			put(frameOf(money).Title, "Text", moneyName())
			put(value, "Text", amount(live))
			put(pace, "Text", paceWords())
			local values: any = {}
			for i = 1, CHART - 1 do
				values[i] = ten[#ten - (CHART - 1) + i] or false
			end
			values[CHART] = live
			paintColumns(values)
		end
		local function paintTiles()
			local list = table.clone(listOf("tiles"))
			table.insert(list, { "Running for", Farm.running and Logic.clock(os.clock() - Farm.started) or "Stopped", "Running" })
			table.insert(list, { "Actions sent", sentCalls(), "Actions" })
			table.insert(list, { "Errors", Ctx.stats.errors })
			local short = narrow()
			for i, t in list do
				local w = tileAt(i)
				local col, row = (i - 1) % ACROSS, (i - 1) // ACROSS
				local span = i == #list and ACROSS - col or 1 -- the last one takes what is left of its line
				local v = t[2]
				local s = v == nil and "-" or type(v) == "string" and tonumber(v) == nil and v or amount(Ctx.lg(v))
				put(w.frame, "Position", UDim2.new(col / ACROSS, col * GAP / ACROSS, 0, row * (TILE + GAP)))
				put(w.frame, "Size", UDim2.new(span / ACROSS, -GAP * (ACROSS - span) / ACROSS, 0, TILE))
				put(w.frame, "Visible", true)
				put(w.label, "Text", tostring(short and t[3] or t[1]))
				put(w.value, "Text", s)
				color(w.value, "TextColor3", (s == "0" or s == "-" or s == "Stopped") and "soft" or "text")
			end
			for i = #list + 1, #tiles do
				put(tiles[i].frame, "Visible", false)
			end
			put(grid, "Size", UDim2.new(1, 0, 0, math.ceil(#list / ACROSS) * (TILE + GAP) - GAP))
		end
		local function paintNews()
			local list = history(3)
			if not list then
				list = {}
				for i, l in (Logic.pageLog(Ctx.LOG, "milestone", 3)) do
					list[i] = { at = string.sub(l.at, 1, 5), title = capital(l.text), sub = "" }
				end
			end
			for i, w in lines do
				local m = list[i]
				put(w.frame, "Visible", m ~= nil)
				if m then
					put(w.title, "Text", m.title)
					put(w.sub, "Text", m.sub)
					put(w.sub, "Visible", m.sub ~= "")
					put(w.at, "Text", m.at)
				end
			end
			put(noNews, "Visible", #list == 0)
		end
		return {
			paint = function() -- a piece that fails must not take the others with it
				H.guard("home goal", paintGoal)
				H.guard("home needs", paintNeeds)
				H.guard("home money", paintMoney)
				H.guard("home numbers", paintTiles)
				H.guard("home milestones", paintNews)
			end,
		}
	end

	-- Progress --------------------------------------------------------------------------------------
	local function buildProgress(p)
		local top = H.card(p.wide, "Money", 1)
		frameOf(top).Name = "History"
		local pace = side(top)
		local paintColumns = chartOf(top, 1, LONG, 84)
		local from = axisOf(top, 2, "")
		local none = H.card(p.wide, "Goals", 2)
		frameOf(none).Name = "Empty"
		H.pad(INNER, 0, INNER, 12).Parent = text(none, "small", { Name = "None", Text = "No goals are set up for this game yet." })
		local cards: any = {} -- one per group, in the order the game part names them
		local function paintHistory()
			local live = moneyLg()
			put(frameOf(top), "Visible", live ~= nil)
			if not live then
				return
			end
			put(frameOf(top).Title, "Text", moneyName() .. " since the start")
			put(pace, "Text", paceWords())
			local values: any = {}
			for i = 1, LONG - 1 do -- from the right: the left side is empty until there is enough
				values[i] = session[#session - (LONG - 1) + i] or false
			end
			values[LONG] = live
			paintColumns(values)
			local minutes = (LONG - 1) * session.step / 60
			put(from, "Text", minutes < 90 and ("%d min ago"):format(math.round(minutes)) or ("%.1f h ago"):format(minutes / 60))
		end
		local function fit() -- like the window does it: without a card on the right the left column gets the whole width
			local lone = #p.right:GetChildren() <= 1
			put(p.right, "Visible", not lone)
			put(p.left, "Size", not p.narrow() and not lone and UDim2.new(0.5, -6, 0, 0) or UDim2.new(1, 0, 0, 0))
		end
		local function paintGoals()
			local groups, order, fresh = {}, {}, false
			for _, x in listOf("goals") do
				local name = tostring(x.group or "Goals")
				if not groups[name] then
					groups[name] = {}
					table.insert(order, name)
				end
				table.insert(groups[name], x)
			end
			local high = { 0, 0 } -- rows in the left and the right column
			for i, name in order do
				local c, list = cards[name], groups[name]
				if not c then
					local rows = H.card(p.left, name, i)
					c = { rows = rows, count = side(rows), paint = checks(rows) }
					cards[name] = c
					fresh = true
				end
				local at = high[1] <= high[2] and 1 or 2
				high[at] += #list + 1
				put(frameOf(c.rows), "Parent", at == 1 and p.left or p.right)
				put(frameOf(c.rows), "LayoutOrder", i)
				put(frameOf(c.rows), "Visible", true)
				local done = c.paint(list)
				put(c.count, "Text", #list > 1 and ("%d of %d done"):format(done, #list) or "")
			end
			for name, c in cards do
				if not groups[name] then
					put(frameOf(c.rows), "Visible", false)
				end
			end
			put(frameOf(none), "Visible", #order == 0)
			if fresh then
				fit()
			end
		end
		H.guard("progress goals", paintGoals) -- the window asks right after this which columns hold something
		return {
			paint = function()
				H.guard("progress history", paintHistory)
				H.guard("progress goals", paintGoals)
			end,
		}
	end

	-- Log ---------------------------------------------------------------------------------------------
	local LOG_LINES = 60
	-- name, kind, count, and where the button stands: left edge and width as shares of the line
	local FILTERS: any = { { "All", nil, "all", 0, 0.16 }, { "Milestones", "milestone", "milestone", 0.16, 0.34 }, { "Problems", "problem", "problem", 0.5, 0.29 } }
	local TONES: any = { problem = "warn", milestone = "accent", quiet = "soft", info = "text" }
	local function buildLog(p)
		local want: any, chosen = nil, 1
		local dirty = true
		local tools = box({ Name = "Tools", LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 36), Parent = p.wide })
		local chips: any = {}
		local paint: any = nil
		for i, f in FILTERS do
			local b, state = H.button(tools, {
				Name = f[1],
				text = f[1],
				Position = UDim2.fromScale(f[4], 0),
				Size = UDim2.new(f[5], -8, 1, 0),
				TextSize = 16,
				fn = function()
					chosen, want, dirty = i, f[2], true
					paint()
				end,
			})
			chips[i] = { button = b, state = state }
		end
		local setClip: any = setclipboard or toclipboard
		if setClip then
			local state: any = nil
			state = select(2, H.button(tools, {
				Name = "Copy",
				text = "Copy",
				Position = UDim2.fromScale(0.79, 0),
				Size = UDim2.fromScale(0.21, 1),
				TextSize = 16,
				fn = function()
					local out = {}
					for _, line in Ctx.LOG do
						if want == nil or select(3, Logic.pageLogLine(line)) == want then
							table.insert(out, line)
						end
					end
					local ok = pcall(setClip, table.concat(out, "\n"))
					state.label(ok and "Copied" or "Failed")
					task.delay(1.5, function()
						if H.alive then
							H.guard("copy button", state.label, "Copy")
						end
					end)
				end,
			}))
		end
		local card = H.card(p.wide, nil, 2)
		frameOf(card).Name = "Lines"
		local note = text(card, "small", { Name = "Note", LayoutOrder = 0 })
		H.pad(INNER, 12, INNER, 10).Parent = note
		local rows: any = {}
		local function rowAt(i): any
			if not rows[i] then
				local f = block(card, i, "Line" .. i)
				hairline(f)
				local texts = box({ Name = "Texts", Position = UDim2.fromOffset(INNER + 68, 0), Size = UDim2.new(1, -2 * INNER - 68, 0, 0), AutomaticSize = AUTO, Parent = f }, { H.list(2), H.pad(0, 9, 0, 9) })
				rows[i] = {
					frame = f,
					at = text(f, "small", { Name = "At", Position = UDim2.fromOffset(INNER, 10), Size = UDim2.fromOffset(64, 16) }),
					text = text(texts, "body", { Name = "Text", LayoutOrder = 1 }),
					sub = text(texts, "small", { Name = "Sub", LayoutOrder = 2, Visible = false }),
				}
			end
			return rows[i]
		end
		local seen: any, seenCount, seenErrors = nil, -1, -1
		local lookAt = 0
		function paint()
			local LOG = Ctx.LOG
			if want == "milestone" and os.clock() >= lookAt then -- the file grows without a new line in the log
				lookAt, dirty = os.clock() + 10, true
			end
			if not dirty and #LOG == seenCount and LOG[#LOG] == seen and Ctx.stats.errors == seenErrors then
				return
			end
			dirty, seen, seenCount, seenErrors = false, LOG[#LOG], #LOG, Ctx.stats.errors
			local list, count = Logic.pageLog(LOG, want, LOG_LINES)
			local file = history(LOG_LINES)
			local old = want == "milestone" and file or nil
			for i, f in FILTERS do
				local many = i == 2 and file and #file or count[f[3]]
				chips[i].state.label(f[1] .. (i > 1 and many > 0 and " " .. many or ""))
				chips[i].state.style(i == chosen and "accent" or "plain")
			end
			local shown = old or list
			local errors = Ctx.stats.errors
			put(note, "Text", old and "Newest first, from all sessions. The full list is in " .. HISTORY
				or #shown == 0 and (want == "problem" and "No problems. Good." or want and "No milestones yet" or "Nothing happened yet")
				or "Newest first" .. (errors == 0 and "" or errors == 1 and ", 1 error since the start" or ", " .. errors .. " errors since the start"))
			for i, l in shown do
				local w = rowAt(i)
				local kind = l.kind or "milestone"
				put(w.frame, "Visible", true)
				put(w.at, "Text", l.at)
				put(w.text, "Text", l.title or capital(l.text) .. (l.same > 1 and (" (%d times)"):format(l.same) or ""))
				put(w.text, "Font", kind == "milestone" and H.BOLD or H.FONT)
				color(w.text, "TextColor3", TONES[kind] or "text")
				put(w.sub, "Text", l.sub or "")
				put(w.sub, "Visible", l.sub ~= nil)
			end
			for i = #shown + 1, #rows do
				put(rows[i].frame, "Visible", false)
			end
		end
		return { paint = paint }
	end

	H.nextGoal = goalNow -- the small bar of 97_ui names the same goal as Home
	H.page({ id = "Home", build = buildHome })
	H.page({ id = "Progress", build = buildProgress })
	H.page({ id = "Log", build = buildLog })
end
end)

-- ==================== 96_profiles.luau ====================
Ctx.part("96_profiles", function()
--[[ Tabs Interface (how the panel looks) and Profiles (save, load, rename, copy, paste, undo and reset the settings). Works for any game without a change.
	What a game may add, all optional:
	- table.insert(Logic.HUB_NOTIFY, 1, "Resets")  a kind of message the player can switch off. The kinds in Ctx.milestones are added by themselves
	- Ctx.READY = { { name = "No bosses", hint = "The rest stays automatic", set = { AutoBoss = false } } }  more ready-made profiles
	- an option with private = true is never saved in a profile, never copied and never changed by one; with ask = value a pasted text sets it to
	  that value only when it is pasted twice (for a switch that gives something away) ]]
do
	local H: any = Ctx.Hub -- nil when the library could not start: the settings and the profiles work without it
	-- Interface ---------------------------------------------------------------------------------
	local accents, dots: any = { { "Theme", "From the theme" } }, { Theme = "ownAccent" }
	for _, a in Logic.HUB_ACCENTS do
		table.insert(accents, a[1])
		dots[a[1]] = Color3.fromRGB(a[2][1], a[2][2], a[2][3])
	end
	local themes = {}
	for _, t in Logic.HUB_THEMES do
		table.insert(themes, t[1])
	end
	local function dress()
		if not H then
			return
		end
		for _, t in Logic.HUB_THEMES do
			if t[1] == CFG.HubTheme then -- the first dot of the accent list shows the colour this theme brings along
				H.colors.ownAccent = Color3.fromRGB(t[2].accent[1], t[2].accent[2], t[2].accent[3])
			end
		end
		H.retheme()
	end
	local function look(o)
		o.tab = "Interface"
		Ctx.option(o)
	end
	look({ section = "Look", kind = "choice", key = "HubTheme", default = "Kyzen", title = "Theme", hint = "The colours of the whole panel", values = themes, changed = dress })
	look({ section = "Look", kind = "choice", key = "HubAccent", default = "Theme", title = "Accent colour", hint = "The first dot follows the theme", values = accents, swatches = dots, changed = dress })
	look({ section = "Look", kind = "slider", key = "HubScale", default = 100, min = 80, max = 140, step = 5, unit = "%", title = "Size", hint = "Bigger or smaller text and buttons" })
	look({ section = "Look", kind = "slider", key = "HubAlpha", default = 0, min = 0, max = 40, step = 5, unit = "%", title = "Transparency", hint = "How much of the game shows through" })
	look({ section = "Look", kind = "slider", key = "HubRound", default = 100, min = 0, max = 100, step = 10, unit = "%", title = "Round corners", hint = "0 makes every corner square", changed = function()
		if H and H.reround then
			H.reround()
		end
	end })
	look({ section = "Look", kind = "toggle", key = "HubDunes", default = true, title = "Desert backdrop", hint = "Dunes and stars behind the pages", changed = function()
		if H and H.paintDunes then
			H.paintDunes()
		end
	end })
	look({ section = "Look", kind = "toggle", key = "ReduceMotion", default = false, title = "Reduce motion", hint = "Things change at once instead of sliding" })
	look({ section = "Panel", kind = "key", key = "HubKey", default = "RightControl", title = "Panel key", hint = "Hides the panel and brings it back" })
	look({ section = "Panel", kind = "toggle", key = "HubStartMini", default = false, title = "Start small", hint = "Opens as the small bar" })
	look({ section = "Notifications", kind = "toggle", key = "HubNotify", default = true, title = "Show notifications", hint = "Short messages in the corner" })
	look({ section = "Notifications", kind = "multi", key = "HubNotifyOff", default = {}, title = "Notify about", needs = "HubNotify", values = function()
		local out = table.clone(Logic.HUB_NOTIFY)
		for _, m in (type((Ctx :: any).milestones) == "table" and (Ctx :: any).milestones or {}) :: any do
			if m.kind and not table.find(out, m.kind) then
				table.insert(out, 1, m.kind)
			end
		end
		return out
	end })
	pcall(dress)

	-- Profiles ----------------------------------------------------------------------------------
	local GAME = Ctx.GAME
	local FILE, DAMAGED, COPY = GAME.slug .. "_profiles.json", GAME.slug .. "_profiles_damaged.json", GAME.slug .. "_settings_copy.txt"
	local PROF = Logic.PROF
	local LOOKS = { Interface = true, Server = true, Profiles = true } -- the ready-made profiles leave these tabs alone
	local defaults = {} -- copies: a list the player changes must not change its own default
	for _, o in Ctx.options do
		if o.key then
			defaults[o.key] = Logic.profCopy(o.default)
		end
	end
	local function isKey(name)
		local ok, code = pcall(function()
			return (Enum.KeyCode :: any)[name]
		end)
		return ok and typeof(code) == "EnumItem" and name ~= "Unknown" and name ~= "Escape" and name ~= "F15" -- anti AFK presses F15
	end
	local function known() -- every setting of the panel: key -> its option
		local out = {}
		for _, o in Ctx.options do
			if o.key and out[o.key] == nil and CFG[o.key] ~= nil then
				out[o.key] = o
			end
		end
		for _, t in Ctx.toggles do
			if out[t.key] == nil and type(CFG[t.key]) == "boolean" then
				out[t.key] = t
			end
		end
		return out
	end
	local function current() -- what a profile holds
		local out = {}
		for key, o in known() do
			if not Logic.profPrivate(key, o, CFG[key]) then
				out[key] = Logic.profCopy(CFG[key])
			end
		end
		return out
	end
	local function usable(settings) -- only known settings, each with a value it can take
		local out = {}
		for key, o in known() do
			local v = settings[key]
			if v ~= nil and not Logic.profPrivate(key, o, v) and not Logic.profPrivate(key, o, nil) then
				out[key] = Logic.profFit(o, CFG[key], v, isKey)
			end
		end
		return out
	end
	local function matches(wanted)
		for key, v in wanted do
			if not Logic.same(CFG[key], v) then
				return false
			end
		end
		return next(wanted) ~= nil
	end
	local before = nil -- the settings before the last load or reset
	local function apply(wanted)
		local old, n = current(), 0
		local function put(key)
			local v = wanted[key]
			if v ~= nil and not Logic.same(CFG[key], v) and Ctx.set(key, Logic.profCopy(v)) then
				n += 1
			end
		end
		for _, o in Ctx.options do -- in the order of the panel
			if o.key then
				put(o.key)
			end
		end
		for key in wanted do
			put(key)
		end
		if n > 0 then
			before = old
		end
		return n
	end
	local function changedText(n)
		return n == 0 and "nothing had to change" or n == 1 and "1 setting changed" or n .. " settings changed"
	end

	local list = {} -- the player's own profiles, in the order they were saved
	local damaged = nil -- text of a file that could not be read completely
	local shut = false -- the file is there and cannot be opened: writing now would lose what is in it
	local function read()
		list, damaged, shut = {}, nil, false
		if not (isfile and readfile) then
			return
		end
		local ok, text = pcall(function()
			return isfile(FILE) and readfile(FILE) or false
		end)
		if not ok or type(text) ~= "string" then
			shut = not ok or text ~= false
			return
		end
		local okJ, data = pcall(HttpService.JSONDecode, HttpService, text)
		local bad
		list, bad = Logic.profList(okJ and data or nil)
		if bad > 0 then
			damaged = text
		end
	end
	local function write()
		if not writefile or shut then
			return false
		end
		return (pcall(function()
			if damaged then -- keep what could not be read, it may be repaired by hand
				writefile(DAMAGED, damaged)
				damaged = nil
			end
			local out = {}
			for _, p in list do
				table.insert(out, { name = p.name, at = p.at, settings = p.settings })
			end
			writefile(FILE, HttpService:JSONEncode({ version = PROF.version, profiles = out }))
		end))
	end
	local NO_FILE = "The profile file cannot be written right now"

	local api = {}
	Ctx.profiles = api
	function api.list()
		return list
	end
	function api.read()
		read()
		return list
	end
	function api.save(text)
		read() -- a second game window on this PC may have saved one
		local name = Logic.profName(text)
		if name == "" then
			name = Logic.profFree(list)
		end
		if Logic.profFind(list, name) then
			return false, "That name is taken. Use Overwrite"
		elseif #list >= PROF.most then
			return false, PROF.most .. " profiles are the most. Delete one first"
		end
		table.insert(list, { name = name, at = os.time(), settings = current() })
		if not write() then
			read()
			return false, NO_FILE
		end
		return true, "Saved as " .. name
	end
	function api.overwrite(name)
		read()
		local _, p = Logic.profFind(list, name)
		if not p then
			return false, "That profile is gone"
		end
		p.at, p.settings = os.time(), current()
		if not write() then
			read()
			return false, NO_FILE
		end
		return true, name .. " now holds these settings"
	end
	function api.delete(name)
		read()
		local i = Logic.profFind(list, name)
		if not i then
			return false, "That profile is gone"
		end
		table.remove(list, i)
		if not write() then
			read()
			return false, NO_FILE
		end
		return true, name .. " deleted"
	end
	function api.rename(name, text)
		read()
		local i, p = Logic.profFind(list, name)
		if not p then
			return false, "That profile is gone"
		end
		local new = Logic.profName(text)
		local other = Logic.profFind(list, new)
		if new == "" then
			return false, "Type the new name first"
		elseif other and other ~= i then -- the same name with other capitals is fine
			return false, "That name is taken"
		end
		p.name = new
		if not write() then
			read()
			return false, NO_FILE
		end
		return true, name .. " is now " .. new
	end
	function api.load(name)
		read()
		local _, p = Logic.profFind(list, name)
		if not p then
			return false, "That profile is gone"
		end
		local wanted = usable(p.settings)
		if next(wanted) == nil then
			return false, name .. " holds no settings that fit"
		end
		return true, p.name .. " loaded, " .. changedText(apply(wanted))
	end
	function api.text() -- the settings as text for another PC
		return HttpService:JSONEncode({ version = PROF.version, game = GAME.name, settings = current() })
	end
	-- a text from somebody else can do harm with these that is not seen right away: the farm starts on its own, no key back to the panel.
	-- Every filled text (codes to send) and every option with a field ask is one of them
	local ASK: any = { AutoStart = true, RejoinKick = true, AntiAfk = false, HubNotify = false }
	local function risky(key, o, v)
		return ASK[key] == v or o.ask == v or o.kind == "key" or (type(v) == "string" and v ~= "" and (o.kind == "text" or o.kind == nil))
	end
	local asked: any = { text = "", at = -math.huge }
	function api.paste(text, careful) -- careful = those stay as they are until the same text comes once more. A third value true = it asks for that
		local cut = Logic.profCut(text)
		local ok, data = pcall(HttpService.JSONDecode, HttpService, cut or "")
		local wanted = ok and type(data) == "table" and type(data.settings) == "table" and usable(data.settings) or {}
		if next(wanted) == nil then
			return false, "This is not a settings text"
		end
		local names, again = {}, asked.text == cut and os.clock() - asked.at < 120
		if careful and not again then
			for key, o in known() do
				local v = wanted[key]
				if v ~= nil and not Logic.same(CFG[key], v) and risky(key, o, v) then
					wanted[key] = nil
					table.insert(names, o.title or key)
				end
			end
			table.sort(names)
		end
		local n = apply(wanted)
		if #names > 0 then
			asked = { text = cut, at = os.clock(), before = n > 0 and before or nil }
			return true, (n > 0 and "Settings loaded, " .. changedText(n) or "Nothing changed yet") .. ". Paste the text once more to set these too: " .. table.concat(names, ", "), true
		elseif again and n > 0 and asked.before then
			before = asked.before -- Undo takes both steps back
		end
		asked = { text = "", at = -math.huge }
		return true, "Settings loaded, " .. changedText(n)
	end
	local function base(all) -- the defaults, for every tab or only for the farm itself
		local out = {}
		for key, o in known() do
			local v = defaults[key]
			if v == nil then
				v = o.default
			end
			if v ~= nil and not Logic.profPrivate(key, o, nil) and (all or not (LOOKS[o.tab] or key == "AutoStart")) then
				out[key] = Logic.profCopy(v)
			end
		end
		return out
	end
	function api.reset()
		return true, "All settings reset, " .. changedText(apply(base(true)))
	end
	function api.undo()
		if not before then
			return false, "Nothing to take back"
		end
		apply(usable(before))
		return true, "The settings from before are back"
	end

	-- ready-made profiles: the defaults with a few settings changed. One without its settings in this version is left out
	local FARM: any = {} -- the tabs that spend, reset or fight. Free rewards stay on in "Only rewards"
	for _, group in Logic.TABS do
		if group[1] == "Farm" then
			for i = 2, #group do
				FARM[group[i][1]] = group[i][1] ~= "Rewards" or nil
			end
		end
	end
	local SAFE = (GAME :: any).brand ~= nil -- in this game the standard settings buy nothing
	local READY = {
		{ name = SAFE and "Kyzen standard" or "All automatic", hint = SAFE and "Free rewards, Auto play is off" or "The farm decides, the best choice", change = function()
			return true
		end },
		{ name = "Only rewards", hint = "Collects what is free, no farming", change = function(out)
			local options, found, rest = known(), false, false
			for key, v in out do -- the main switches; what hangs on them stays as it is
				local o = options[key]
				if v == true and FARM[o.tab] and not o.needs and o.section ~= "General" then -- General: Anti AFK and the like
					out[key], found = false, true
				end
				rest = rest or v == true and o.tab == "Rewards"
			end
			return found and rest
		end },
		{ name = "AFK night", hint = SAFE and "Kyzen standard, and the PC draws less" or "All automatic, and the PC draws less", change = function(out)
			local found = false
			for _, key in (Logic :: any).VIS_AFK or {} do -- the list of the Visuals tab
				if type(out[key]) == "boolean" then
					out[key], found = true, true
				end
			end
			return found
		end },
	}
	for i, r in (type((Ctx :: any).READY) == "table" and (Ctx :: any).READY or {}) :: any do
		table.insert(READY, 1 + i, { name = r.name, hint = r.hint, change = function(out)
			local found = false
			for key, v in r.set do
				if type(out[key]) == type(v) then
					out[key], found = Logic.profCopy(v), true
				end
			end
			return found
		end })
	end
	function api.ready() -- { name, hint, settings }
		local out = {}
		for _, r in READY do
			local settings = base(false)
			if next(settings) ~= nil and r.change(settings) then
				table.insert(out, { name = r.name, hint = r.hint, settings = settings })
			end
		end
		return out
	end
	function api.loadReady(name)
		for _, r in api.ready() do
			if r.name == name then
				return true, name .. ", " .. changedText(apply(r.settings))
			end
		end
		return false, "That profile is gone"
	end
	function api.copy()
		local text, put = api.text(), setclipboard or toclipboard
		if put and pcall(put, text) then
			return true, "Copied. Paste it on your other PC"
		elseif writefile and pcall(writefile, COPY, text) then
			return true, "Saved as " .. COPY .. ", copying does not work here"
		end
		return false, "Copying does not work here"
	end
	pcall(read)

	-- the page ------------------------------------------------------------------------------------
	local function tell(ok, text)
		if H then
			(H.answer or H.notify)(text, ok and "good" or "warn")
		end
	end
	local function button(o)
		o.tab, o.kind = "Profiles", "button"
		Ctx.option(o)
	end
	for i, r in api.ready() do
		button({ section = "Ready-made", title = r.name, hint = r.hint, verb = "Load", order = i, fn = function()
			tell(api.loadReady(r.name))
		end })
	end
	button({ section = "Another PC", title = "Copy settings", hint = "As text, without webhook addresses", verb = "Copy", order = 1, fn = function()
		tell(api.copy())
	end })
	Ctx.option({ tab = "Profiles", section = "Another PC", kind = "text", key = "PasteSettings", default = "", private = true, title = "Paste settings", hint = "Loads them as soon as you press Enter",
		placeholder = "Paste the text here", order = 2, changed = function(text)
			CFG.PasteSettings = "" -- the field is empty again, and the text is never saved
			if string.find(text, "%S") then
				local ok, said, more = api.paste(text, true)
				if H then -- always shown: the text may have switched the notifications off
					H.notify(said, ok and not more and "good" or "warn", more and 15 or nil, true)
				end
			end
		end })
	button({ section = "Start over", title = "Undo last load", hint = "Back to the settings from before", verb = "Undo", order = 1, fn = function()
		tell(api.undo())
	end })
	button({ section = "Start over", title = "Reset all settings", hint = SAFE and "Auto play off again. Your profiles stay" or "Everything automatic. Your profiles stay", verb = "Reset", style = "danger", confirm = true, order = 2, fn = function()
		tell(api.reset())
	end })

	if not H then
		return
	end
	local ABOUT = "Keeps every setting of all tabs under a name"
	H.page({ id = "Profiles", build = function(p)
		local card = H.card(p.wide, "Your profiles", 1)
		local _, _, top = H.row(card, { name = "Save", title = "Save these settings", hint = ABOUT, order = 1 })
		local area = H.box({ Name = "Area", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 42), Parent = top.texts })
		local field = H.new("TextBox", {
			Name = "Field",
			Position = UDim2.fromOffset(0, 6),
			Size = UDim2.new(1, -92, 0, 36),
			BackgroundColor3 = "raised",
			Font = H.FONT,
			TextSize = 18,
			TextColor3 = "text",
			PlaceholderText = "Name, for example Night",
			PlaceholderColor3 = "soft",
			Text = "",
			ClearTextOnFocus = false,
			ClipsDescendants = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = area,
		}, { H.corner(8), H.pad(10) })
		local empty = H.row(card, { name = "Empty", title = "No profiles yet", hint = "Set everything the way you like it, then save it here", order = 2 })

		local rows: any = {} -- by name, so that a second click never lands on another profile
		local paint, saveState
		local renaming: string? = nil -- the field above holds the new name of this profile
		local function mode(name)
			renaming = name
			field.Text = name or ""
			top.title.Text = name and "New name for " .. name or "Save these settings"
			top.hint.Text = name and "Press Enter when you are done" or ABOUT
			H.color(top.hint, "TextColor3", "soft")
			saveState.label(name and "Rename" or "Save")
			if name then
				pcall(field.CaptureFocus, field)
			end
		end
		local function act(ok, text) -- a problem also stands next to the field, notifications may be off
			tell(ok, text)
			if ok then
				mode(nil)
			end
			top.hint.Text = ok and ABOUT or text
			H.color(top.hint, "TextColor3", ok and "soft" or "warn")
			paint()
			H.refresh()
			return ok
		end
		local function save()
			if renaming and Logic.profName(field.Text) == renaming then -- nothing typed
				mode(nil)
			elseif renaming then
				act(api.rename(renaming, field.Text))
			else
				act(api.save(field.Text))
			end
		end
		saveState = select(2, H.button(area, { Name = "SaveButton", text = "Save", style = "accent", fn = save, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 6), Size = UDim2.fromOffset(84, 36) }))
		H.on(field, "FocusLost", function(enter)
			if enter then
				save()
			end
		end)
		local function rename(name)
			mode(renaming ~= name and name or nil) -- a second click takes it back
		end
		local BUTTONS: any = { { "Load", 72, api.load }, { "Overwrite", 100, api.overwrite }, { "Rename", 84 }, { "Delete", 76, api.delete } }
		local function make(name, narrow)
			local row, right, parts = H.row(card, { name = "Profile " .. name, title = name, hint = "Saved", width = narrow and 0 or 356, tall = true })
			local at = right
			if narrow then -- no room beside the name: the buttons get two lines of their own
				at = H.box({ Name = "Area", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 86), Parent = parts.texts })
			end
			local x = 0
			for i, b in BUTTONS do
				local column, line = (i - 1) % 2, (i - 1) // 2
				H.button(at, {
					Name = b[1],
					text = b[1],
					name = b[1] .. " " .. name,
					confirm = b[1] == "Overwrite" or b[1] == "Delete",
					Position = narrow and UDim2.new(column * 0.5, column * 4, 0, 6 + line * 42) or UDim2.fromOffset(x, 0),
					Size = narrow and UDim2.new(0.5, -4, 0, 36) or UDim2.fromOffset(b[2], 32),
					fn = function()
						if b[3] then
							act(b[3](name))
						else
							rename(name)
						end
					end,
				})
				x += b[2] + 8
			end
			return { row = row, hint = parts.hint, narrow = narrow }
		end
		function paint()
			local narrow = p.narrow ~= nil and p.narrow() == true
			local here = {}
			for i, prof in list do
				here[prof.name] = true
				local w = rows[prof.name]
				if w and w.narrow ~= narrow then
					w.row:Destroy()
					w = nil
				end
				if not w then
					w = make(prof.name, narrow)
					rows[prof.name] = w
				end
				prof.wanted = prof.wanted or usable(prof.settings)
				local inUse = matches(prof.wanted)
				H.put(w.row, "LayoutOrder", 10 + i)
				H.put(w.hint, "Text", (inUse and "In use. " or "") .. Logic.profAgo(os.time() - prof.at))
				H.color(w.hint, "TextColor3", inUse and "good" or "soft")
			end
			for name, w in rows do
				if not here[name] then
					w.row:Destroy()
					rows[name] = nil
				end
			end
			H.put(empty, "Visible", #list == 0)
		end
		read()
		paint()
		return { paint = paint, arrange = paint }
	end })
end
end)

-- ==================== 97_ui.luau ====================
Ctx.part("97_ui", function()
do
	-- the window: title bar, sidebar, pages, small bar, search, problem line. The building blocks are in 95_hub.luau
	local GAME = Ctx.GAME
	local PANEL_NAME = "ScriptFarmPanel"
	local HEAD, SIDE, DRAWER, FOOT = 44, 172, 224, 80 -- unscaled px
	local LOW = 420 -- a wide window lower than this (a phone held sideways) has START/STOP in the title bar, so more tabs fit
	local TAB, GROUP = UserInputService.TouchEnabled == true and 40 or 31, 27 -- height of a tab and of a group heading in the sidebar
	local GAP = 6 -- the page stands this far inside the window, right and bottom
	local MINI_W, MINI_H = 420, 56
	local TWO_COLUMNS = 560 -- a page this wide gets two columns

	-- what a game shows on the screen all the time, so the panel starts beside it. GAME.hud lists it from the dump as
	-- { "path below PlayerGui", centre x, centre y, width, height as shares of the screen, weight }: 50 = always there, 1 = only now and then.
	-- Without a list the frames on the screen are measured, a few times, because a script of autoexec is there before them
	local LOOKS_AT = { 3, 10, 30 } -- s after the start
	local SEEN: any = { Frame = true, ImageLabel = true, ImageButton = true, TextLabel = true, TextButton = true, ScrollingFrame = true, CanvasGroup = true }

	-- settings of the section 96_profiles.luau, with the same defaults: the panel also works without that section
	Ctx.setting("HubScale", 100)
	Ctx.setting("HubAlpha", 0)
	Ctx.setting("HubKey", "RightControl")
	Ctx.setting("HubStartMini", false)
	Ctx.setting("HubNotifyOff", {})
	local LAYOUT = 2 -- count this up when the size of the window changes for good
	local ui: any = Ctx.setting("Ui", {}) -- x, y, w, h of the panel, mx, my of the small bar, page, mini, v = LAYOUT
	if ui.v ~= LAYOUT then -- saved by an older panel: its place and size do not fit this one
		ui.x, ui.y, ui.w, ui.h, ui.mx, ui.my = nil, nil, nil, nil, nil, nil
		ui.v = LAYOUT
	end
	for _, k in { "x", "y", "w", "h", "mx", "my" } do
		if type(ui[k]) ~= "number" or ui[k] ~= ui[k] or math.abs(ui[k]) > 1e5 then
			ui[k] = nil
		end
	end
	ui.mini = (ui.mini == true and ui.forced ~= true) or CFG.HubStartMini == true -- forced: it only made room for a game window (H.small)
	ui.forced = nil

	local api = Ctx :: any -- goal, brain, resting and afkTaps come from other sections and may be missing
	local H: any = Ctx.Hub
	local uiAlive = true
	local screen: any = nil
	local refresh = function() end -- replaced once the panel is built
	function Ctx.news(_kind, _what, _tone, _seconds) end -- the same: a message a part may send at any time

	function Ctx.setRunning(on)
		on = on == true
		if Farm.running ~= on then
			Farm.running = on
			if on then
				Farm.started = os.clock()
				Farm.phase = "starting"
				Ctx.log("started")
			else
				Farm.phase = "stopped"
				Farm.job = "-"
				Ctx.log("stopped")
				-- a Walk mode MoveTo keeps going for up to 8 s after the job gave up
				task.delay(0.4, function()
					local c, root, hum = Ctx.character()
					if c and not Farm.running and Ctx.moveMode() == "Walk" then
						hum:MoveTo(root.Position)
					end
				end)
			end
		end
		refresh()
	end
	function Ctx.uiDestroy()
		uiAlive = false
		if H then
			pcall(H.stop)
			if screen then
				H.guard("removing the panel", function() -- takes the rights back: the game's own functions ran just before this
					screen:Destroy()
				end)
			end
		end
	end
	if not H then
		Ctx.log("panel error: its library could not start, the farm works without a panel")
		return
	end
	local guard, on, put, color, new, box, corner, text = H.guard, H.on, H.put, H.color, H.new, H.box, H.corner, H.text
	local RIGHT = Enum.TextXAlignment.Right

	-- what the farm does ------------------------------------------------------------------
	local function capital(s)
		return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
	end
	local function nowText() -- what the character does, or why it does nothing
		local phase = tostring(Farm.phase or "")
		if Farm.running then
			return capital(phase == "" and "running" or phase)
		elseif string.find(phase, "^stopped: ") then -- the reason is in the yellow line
			return "Stopped by itself"
		elseif string.find(phase, "^paused") or string.find(phase, "^on a break") then
			return capital(phase)
		end
		return phase == "idle" and "Ready to start" or (tonumber(CFG.StoppedAt) or 0) > 0 and "Stopped by you" or "Stopped"
	end
	local function ask(name): any -- optional function of another section
		return type(api[name]) == "function" and guard(name, api[name]) or nil
	end
	local function goalNow(): (any, any) -- the brain's goal table (nil without one) and the plain goal text
		if H.nextGoal then -- 96_pages: it also names a milestone the brain has no step for
			return H.nextGoal()
		end
		local g = nil
		pcall(function()
			g = api.brain.refresh().goal
		end)
		local said = ask("goal")
		return type(g) == "table" and g or nil, (said ~= nil and said ~= "") and tostring(said) or nil
	end
	-- the time of the goal, kept per goal: the brain may switch between two of them
	local etas: any = {}
	local function calm(g): any
		if type(g) ~= "table" or type(g.eta) ~= "number" then
			return nil
		end
		local key, now = tostring(g.label) .. "/" .. tostring(g.key), os.clock()
		local e = etas[key]
		if not e then
			e = { points = {}, shown = false }
			etas[key] = e
		end
		local p = e.points
		if not p[1] or now - p[#p].t >= 2 then
			if p[1] and now - p[#p].t > 90 then
				table.clear(p)
			end
			table.insert(p, { t = now, eta = g.eta })
			if now - p[1].t > 60 then
				table.remove(p, 1)
			end
			e.shown = Logic.uiCalm(p, e.shown)
		end
		return e.shown
	end

	-- health: what is wrong, worst first, as { text, tab that says more }. Every entry goes away once it is over -------
	local WATCH = 600 -- an error counts as news for 10 minutes; a part that keeps failing is tried at least every 5
	local gaveUp: any = nil -- { text, sent }: the script stopped itself. START does not cure that
	local errorsAt = {} -- { t, n }
	local errorsSeen, offSeen = 0, 0
	local freeAt = os.clock() -- last time no job was at work
	local function sentCount()
		local n = 0
		for _, k in type(Ctx.stats.sent) == "table" and Ctx.stats.sent or {} do
			n += k
		end
		return n
	end
	local afkRow: any = nil
	local function afk(): (string, string) -- the Anti AFK line and its colour, "bad" = broken
		if not CFG.AntiAfk then
			return "Anti AFK off", "faint"
		elseif not (Farm.running or ask("afkTaps")) then
			return "Anti AFK paused", "faint"
		end
		if not afkRow then
			for _, r in Ctx.rows do
				afkRow = r.label == "Anti AFK" and r or afkRow
			end
		end
		local seen, tries = string.match(tostring(afkRow and guard("row Anti AFK", afkRow.fn) or ""), "^(%d+) of (%d+) ")
		if tonumber(seen) and tonumber(seen) > 0 then
			return "Anti AFK works", "good"
		elseif (tonumber(tries) or 0) >= 5 then
			return "Anti AFK fails", "bad"
		end
		return "Anti AFK on", "good"
	end
	local function offNames()
		local names = {}
		for i, name in type(Ctx.off) == "table" and Ctx.off or {} do
			names[i] = Logic.UI_PARTS[name] or tostring(name)
		end
		return names
	end
	local function troubles()
		local now, out = os.clock(), {}
		local why = string.match(tostring(Farm.phase or ""), "^stopped: (.+)$")
		if why and not Farm.running then
			gaveUp = { text = capital(why), sent = sentCount() }
		elseif gaveUp and sentCount() > gaveUp.sent then
			gaveUp = nil -- packets go out again
		end
		if gaveUp then
			table.insert(out, { gaveUp.text, "Log" })
		end
		local off = type(Ctx.off) == "table" and Ctx.off or {}
		if #off > 0 then
			local names = offNames()
			local which = #off == 1 and names[1] or #off == 2 and names[1] .. " and " .. names[2] or #off .. " parts of the farm"
			table.insert(out, { capital(which) .. " could not start", "Log" })
		end
		if not Farm.running or not Ctx.busy then
			freeAt = now
		elseif now - freeAt > 900 then
			table.insert(out, { "Stuck for " .. Logic.uiSpan(now - freeAt) .. ", rejoin if this stays", "Log" })
		end
		if select(2, afk()) == "bad" then
			table.insert(out, { "Anti AFK fails, the game does not see the key taps", "Log" })
		end
		errorsSeen += math.max(0, #off - offSeen) -- a part that is switched off counted one error, and it has its own line
		offSeen = #off
		if Ctx.stats.errors < errorsSeen then
			table.clear(errorsAt)
		elseif Ctx.stats.errors > errorsSeen then
			table.insert(errorsAt, { t = now, n = Ctx.stats.errors - errorsSeen })
		end
		errorsSeen = Ctx.stats.errors
		while errorsAt[1] and now - errorsAt[1].t > WATCH do
			table.remove(errorsAt, 1)
		end
		local n = 0
		for _, e in errorsAt do
			n += e.n
		end
		if n > 0 then
			table.insert(out, { n == 1 and "1 error in the last 10 minutes" or n .. " errors in the last 10 minutes", "Log" })
		end
		return out
	end
	local trouble: any = {} -- the result, renewed with every beat
	-- for the pages
	function H.troubles(): any
		return trouble
	end
	H.now, H.afk, H.offNames, H.goalNow, H.goalCalm = nowText, afk, offNames, goalNow, calm

	-- tabs ----------------------------------------------------------------------------------
	local TABS, TAB_OF = {}, {} -- { id, label, line, group }
	for _, group in Logic.TABS do
		for i = 2, #group do
			local t = { id = group[i][1], label = group[i][2], line = group[i][3] or "", icon = group[i][4], group = group[1] }
			table.insert(TABS, t)
			TAB_OF[t.id] = t
		end
	end
	local REST = TAB_OF.Farming and "Farming" or (TABS[2] or TABS[1] or { id = "Farming" }).id -- takes options that name no tab or one that is not in the list
	-- the options of one tab as cards { title, options }. Switches without a description (Ctx.toggle) go there too
	local function cardsOf(id)
		local cards, byTitle, known = {}, {}, {}
		local function add(o, title)
			local c = byTitle[title]
			if not c then
				c = { title = title, options = {} }
				byTitle[title] = c
				table.insert(cards, c)
			end
			table.insert(c.options, o)
		end
		for i, o in Ctx.options do
			if o.key then
				known[o.key] = true
			end
			if (TAB_OF[o.tab] and o.tab or REST) == id then
				add({ o = o, i = i }, tostring(o.section or "Settings"))
			end
		end
		if id == REST then
			for i, t in Ctx.toggles do
				if type(t.key) == "string" and not known[t.key] then
					known[t.key] = true
					add({ o = { kind = "toggle", key = t.key, title = tostring(t.label or t.key) }, i = 1000 + i }, "More switches")
				end
			end
		end
		local front = 0
		for i, c in cards do
			for _, x in c.options do
				if x.o.front then
					front += 1
					table.insert(cards, front, table.remove(cards, i))
					break
				end
			end
		end
		for _, c in cards do
			table.sort(c.options, function(a, b)
				local x, y = a.o.order or a.i + 1000, b.o.order or b.i + 1000
				return x == y and a.i < b.i or x < y
			end)
		end
		return cards
	end

	local function build()
		-- where the panel lives: gethui, else CoreGui, else PlayerGui ----------------------
		local roots = {}
		pcall(function()
			table.insert(roots, (gethui and gethui()) or nil)
		end)
		pcall(function()
			table.insert(roots, game:GetService("CoreGui"))
		end)
		local playerGui: any = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 30)
		if playerGui then
			table.insert(roots, playerGui)
		end
		for _, root in roots do -- a run that died before Farm.stop leaves its panel behind
			pcall(function()
				local old = root:FindFirstChild(PANEL_NAME)
				if old then
					old:Destroy()
				end
			end)
		end
		screen = new("ScreenGui", { Name = PANEL_NAME, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 60, Enabled = true })
		for _, root in roots do
			local ok = pcall(function()
				screen.Parent = root
			end)
			if ok and screen.Parent then
				break
			end
		end
		local touch = UserInputService.TouchEnabled == true
		local KNOB = touch and 38 or 32 -- size of the small buttons in the title bar
		local state: any = { hidden = false, drawer = false, wide = true }

		-- frame ----------------------------------------------------------------------------
		local scaler = new("UIScale", { Scale = 1 })
		local panel = new("Frame", {
			Name = "Panel",
			BackgroundColor3 = "side",
			Active = true, -- clicks on the panel do not reach the game
			ClipsDescendants = true,
			Visible = true,
			Parent = screen,
		}, { corner(16), scaler })
		H.halo(panel, scaler, 16)
		-- the border tells the state from the corner of the eye: a light runs around it while the farm works, it stands still after STOP and is yellow for a problem
		local rim = H.stroke("off")
		rim.Thickness, rim.Parent = 1.5, panel
		H.loop(H.shade(rim, "ray"), 6, { Rotation = 35 }, { Rotation = 395 })
		local full = box({ Name = "Full", Size = UDim2.fromScale(1, 1), Visible = true, Parent = panel })
		local function startButton(parent, props)
			props.fn = nil
			local b, look = H.button(parent, props)
			on(b, "Activated", function()
				if type(api.pressStart) == "function" then
					api.pressStart() -- remembers a STOP for the next server
				else
					Ctx.setRunning(not Farm.running)
				end
				refresh()
			end)
			return function()
				put(b, "Text", Farm.running and "STOP" or "START")
				look.style(Farm.running and "plain" or "accent")
			end, b
		end
		local function symbol(parent, name, icon, props): any
			props.Name, props.Text, props.AutoButtonColor, props.Parent = name, "", false, parent
			local b = new("TextButton", props, { corner(8) })
			H.react(b, nil, "raised", "raisedPress")
			H.icon(b, icon, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5) })
			return b
		end

		-- title bar: brand, status, search, buttons. It is also the handle to drag the panel ----------------
		local header = box({ Name = "Header", Size = UDim2.new(1, 0, 0, HEAD), Active = true, ZIndex = 10, Parent = full })
		local menu = symbol(header, "Menu", "menu", { Position = UDim2.fromOffset(5, (HEAD - KNOB) / 2), Size = UDim2.fromOffset(KNOB, KNOB) })
		local brand = box({ Name = "Brand", Position = UDim2.fromOffset(14, 0), Size = UDim2.fromScale(0, 1), Visible = true, Parent = header })
		H.logo(brand, 20).Position = UDim2.fromOffset(0, 12)
		local name, number = Logic.hubName(GAME.name), "v" .. tostring(GAME.version)
		local nameW, numberW = math.ceil(Logic.hubTextWidth(name) * 1.17) + 10, math.ceil(Logic.hubTextWidth(number) * 0.92) + 8 -- both a little wider than the text
		local title = text(brand, "title", { Name = "Title", Text = name, TextSize = 17, Position = UDim2.fromOffset(28, 0), Size = UDim2.new(0, nameW, 1, 0) })
		local version = text(brand, "small", { Name = "Version", Text = number, Size = UDim2.new(0, numberW, 1, 0) })
		local pill = new("TextButton", { Name = "Status", Text = "", AutoButtonColor = false, BackgroundColor3 = "card", Position = UDim2.fromOffset(180, 9), Size = UDim2.fromOffset(120, 26), Parent = header }, { corner(13), H.rim() })
		local dot = new("Frame", { Name = "Dot", Position = UDim2.fromOffset(10, 9), Size = UDim2.fromOffset(8, 8), BackgroundColor3 = "soft", Parent = pill }, { corner(4) })
		local dotRing = H.glowDot(dot)
		local pillText = text(pill, "small", { Name = "Text", TextColor3 = "text", Position = UDim2.fromOffset(24, 0), Size = UDim2.new(1, -34, 1, 0) })
		local hide = symbol(header, "Hide", "close", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, (HEAD - KNOB) / 2), Size = UDim2.fromOffset(KNOB, KNOB) })
		local collapse = symbol(header, "Collapse", "minus", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8 - KNOB, 0, (HEAD - KNOB) / 2), Size = UDim2.fromOffset(KNOB, KNOB) })
		local paintHeadStart, headStart = startButton(header, { Name = "Start", text = "START", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14 - 2 * KNOB, 0, 4), Size = UDim2.fromOffset(74, 36) })
		-- search over all tabs. On a phone it stands in the menu
		local search = new("Frame", { Name = "Search", BackgroundColor3 = "card", Parent = header }, { corner(15), H.rim() })
		local lens = H.icon(search, "search", { Position = UDim2.fromOffset(11, 8), px = 14 })
		local query = new("TextBox", {
			Name = "Field",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(30, 0),
			Size = UDim2.new(1, -36, 1, 0),
			Font = H.FONT,
			TextSize = 17,
			TextColor3 = "text",
			PlaceholderText = "Search settings",
			PlaceholderColor3 = "soft",
			Text = "",
			ClearTextOnFocus = false,
			ClipsDescendants = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = search,
		})

		-- sidebar: beside the page, or a menu that slides in on narrow windows ------------------------------
		local shade = new("TextButton", { Name = "Shade", Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, Position = UDim2.fromOffset(0, HEAD), Size = UDim2.new(1, 0, 1, -HEAD), Visible = false, ZIndex = 8, Parent = full })
		local side = new("Frame", { Name = "Side", BackgroundColor3 = "side", BackgroundTransparency = 1, Active = true, ZIndex = 9, Parent = full }, { corner(12) })
		local nav = new("ScrollingFrame", {
			Name = "Nav",
			BackgroundTransparency = 1,
			CanvasSize = UDim2.fromOffset(0, 0),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = "off",
			Parent = side,
		})
		local cursor = new("Frame", { Name = "Cursor", Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 0, TAB - 1), BackgroundColor3 = "accent", BackgroundTransparency = 0, Visible = false, ZIndex = 0, Parent = nav }, { corner(10) })
		H.shade(cursor, "cursor")
		local function aim(id, seconds) -- to the open tab
			local y: any = nil
			for _, t in state.tabs or {} do
				y = t.id == id and t.button.Visible and t.y or y
			end
			put(cursor, "Visible", y ~= nil)
			if y then
				H.move(cursor, "Position", UDim2.fromOffset(8, y), seconds)
			end
		end
		local foot = box({ Name = "Foot", AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, FOOT), Parent = side })
		new("Frame", { Name = "Rule", BackgroundColor3 = "line", Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -20, 0, 1), Parent = foot })
		local afkDot = new("Frame", { Name = "AfkDot", Position = UDim2.fromOffset(16, 14), Size = UDim2.fromOffset(8, 8), Parent = foot }, { corner(4) })
		local afkText = text(foot, "small", { Name = "Afk", Position = UDim2.fromOffset(32, 9), Size = UDim2.new(1, -40, 0, 18) })
		local paintSideStart, sideStart = startButton(foot, { Name = "Start", text = "START", Position = UDim2.fromOffset(10, 35), Size = UDim2.new(1, -18, 0, 38) })

		-- the page area, with the yellow problem line above every page -----------------------------------------
		local stage = new("Frame", { Name = "Stage", BackgroundColor3 = "bg", ClipsDescendants = true, Parent = full }, { corner(13) })
		local sky = new("Frame", { Name = "Sky", Size = UDim2.new(1, 0, 0, 210), BackgroundColor3 = "off", ZIndex = 0, Parent = stage }, { corner(13) })
		H.shade(sky, "cloud")
		H.dunes(stage)
		local alert = new("TextButton", { Name = "Alert", Text = "", AutoButtonColor = false, Position = UDim2.fromOffset(14, 12), Visible = false, Parent = stage }, { corner(8) })
		H.react(alert, "warnBack", "warnBack", "warnBack")
		local sign = new("Frame", { Name = "Mark", BackgroundColor3 = "warn", Position = UDim2.fromOffset(10, 9), Size = UDim2.fromOffset(18, 18), Parent = alert }, { corner(9) })
		H.icon(sign, "warn", { tone = "side", Position = UDim2.fromOffset(1, 1) })
		local alertText = text(alert, "body", { Name = "Text", TextColor3 = "warn", TextWrapped = true, Position = UDim2.fromOffset(38, 0), Size = UDim2.new(1, -96, 1, 0) })
		local alertPage = text(alert, "heading", { Name = "Page", TextColor3 = "warn", TextXAlignment = RIGHT, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0, 44, 1, 0) })
		local holder = box({ Name = "Pages", Parent = stage })

		-- the small bar ---------------------------------------------------------------------------------------------
		local mini = box({ Name = "Mini", Size = UDim2.fromScale(1, 1), Active = true, Visible = false, Parent = panel })
		H.logo(mini, 24).Position = UDim2.fromOffset(14, 16)
		local miniDot = new("Frame", { Name = "Dot", Position = UDim2.fromOffset(50, 13), Size = UDim2.fromOffset(8, 8), Parent = mini }, { corner(4) })
		local miniState = text(mini, "small", { Name = "State", Position = UDim2.fromOffset(64, 8), Size = UDim2.new(1, -64 - 132, 0, 18) })
		local miniGoal = text(mini, "heading", { Name = "Goal", Position = UDim2.fromOffset(50, 27), Size = UDim2.new(1, -50 - 132, 0, 20) })
		local paintMiniStart = startButton(mini, { Name = "Start", text = "START", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -46, 0, 10), Size = UDim2.fromOffset(76, 36) })
		local expand = symbol(mini, "Expand", "plus", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 10), Size = UDim2.fromOffset(36, 36) })

		-- the round button that brings a hidden panel back where there is no keyboard
		local round = new("TextButton", { Name = "Round", Text = "", AutoButtonColor = false, BackgroundColor3 = "side", Position = UDim2.new(0, 12, 0.36, 0), Size = UDim2.fromOffset(48, 48), Visible = false, Parent = screen }, { corner(24), H.stroke("accent") })
		H.logo(round, 24).Position = UDim2.fromOffset(12, 12)

		H.screen = screen -- from here on lists and notifications can be drawn

		-- pages -------------------------------------------------------------------------------------------------------------
		local pages: any = {}
		function H.away(): any
			local out = {}
			for id, p in pages do
				if id ~= ui.page then
					table.insert(out, p.frame)
				end
			end
			return out
		end
		local function follow(p) -- the canvas is as high as the content. AbsoluteContentSize is in scaled px, CanvasSize is not
			local size = p.layout.AbsoluteContentSize
			if size then
				put(p.scroll, "CanvasSize", UDim2.fromOffset(0, math.ceil(size.Y / scaler.Scale) + 32))
			end
		end
		local function columns(p) -- two columns, or one below the other
			local two = state.columns == true
			local lone = #p.right:GetChildren() <= 1 -- only its layout: the left column gets the whole width
			put(p.flow, "FillDirection", two and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical)
			put(p.left, "Size", two and not lone and UDim2.new(0.5, -6, 0, 0) or UDim2.new(1, 0, 0, 0))
			put(p.right, "Size", two and UDim2.new(0.5, -6, 0, 0) or UDim2.new(1, 0, 0, 0))
			put(p.left, "Visible", two or #p.left:GetChildren() > 1)
			put(p.right, "Visible", not lone)
			put(p.below, "Visible", #p.below:GetChildren() > 1)
		end
		-- cards of the options go where there is more room; in one column they keep their order
		local function spread(p)
			local two, tall = state.columns == true, { 0, 0 }
			local width = two and (state.width - 12) / 2 or state.width
			for _, s in p.strips do
				s.arrange(not two and 2 or s.n <= 3 and s.n or s.n % 3 == 0 and 3 or s.n == 4 and (state.width >= 720 and 4 or 2) or state.width >= 900 and s.n or 3)
			end
			if p.made then -- below what the page drew itself
				for i, inner in p.lists do
					local size = inner.AbsoluteContentSize
					tall[i] = size and size.Y / scaler.Scale or 0
				end
				for _, c in p.cards do
					if c.at then
						tall[c.at] = math.max(0, tall[c.at] - Logic.hubCardHeight(c.options, c.width or width) - 12)
					end
				end
			end
			local heights = {}
			for i, c in p.cards do
				heights[i] = Logic.hubCardHeight(c.options, width)
			end
			local places = two and Logic.hubSplit(heights, tall, 12) or {}
			for i, c in p.cards do
				local at = places[i] or (p.made and 2 or 1)
				c.at, c.width = at, width
				put(c.frame, "LayoutOrder", 1000 + i)
				put(c.frame, "Parent", at == 1 and p.left or p.right)
			end
			columns(p)
			if p.arrange then
				guard("page " .. p.id, p.arrange)
			end
		end
		local function settle(p)
			spread(p)
			if p.made and #p.cards > 0 then -- the heights of a page that drew itself are known one step later
				task.delay(0.05, function()
					if uiAlive and pages[p.id] == p then
						guard("panel page", spread, p)
					end
				end)
			end
		end
		local function buildPage(id): any
			local t = TAB_OF[id]
			local frame = box({ Name = id, Size = UDim2.fromScale(1, 1), Visible = false, Parent = holder })
			local scroll = new("ScrollingFrame", {
				Name = "Scroll",
				Size = UDim2.new(1, -3, 1, 0),
				CanvasSize = UDim2.fromOffset(0, 0),
				ScrollingDirection = Enum.ScrollingDirection.Y,
				ScrollBarThickness = 4,
				ScrollBarImageColor3 = "off",
				BackgroundTransparency = 1,
				Parent = frame,
			})
			local content = box({ Name = "Content", Position = UDim2.fromOffset(16, 14), Size = UDim2.new(1, -29, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = scroll })
			local layout = H.list(12)
			layout.Parent = content
			local head = box({ Name = "Head", LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 48), Parent = content })
			text(head, "title", { Name = "Title", Text = t.label, Size = UDim2.new(1, 0, 0, 28) })
			text(head, "small", { Name = "Line", Text = t.line, Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 0, 18) })
			local wide = box({ Name = "Wide", LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, Parent = content }, { H.list(12) })
			local cols = box({ Name = "Columns", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = content })
			local flow = H.list(12, true)
			flow.Parent = cols
			local lists = { H.list(12), H.list(12) }
			local left = box({ Name = "Left", LayoutOrder = 1, Size = UDim2.new(0.5, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = cols }, { lists[1] })
			local right = box({ Name = "Right", LayoutOrder = 2, Size = UDim2.new(0.5, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = cols }, { lists[2] })
			local below = box({ Name = "Below", LayoutOrder = 4, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false, Parent = content }, { H.list(12) })
			local p: any = { id = id, frame = frame, scroll = scroll, content = content, layout = layout, head = head, wide = wide, below = below, flow = flow, left = left, right = right, lists = lists, paints = {}, cards = {}, strips = {}, made = false }
			function p.narrow(): boolean -- one column now
				return state.columns ~= true
			end
			function p.width(): number -- of one column, unscaled px
				return state.columns and (state.width - 12) / 2 or state.width
			end
			H.collect(p.paints, function()
				local def = H.pages[id]
				if def then
					p.made = true
					local r = def.build(p)
					if type(r) == "table" then
						p.arrange = r.arrange -- called when the columns change
						if type(r.paint) == "function" then
							table.insert(p.paints, r.paint)
						end
					end
				end
			end)
			for _, c in cardsOf(id) do
				local options, live = {}, #c.options > 1
				for i, x in c.options do
					options[i] = x.o
					live = live and x.o.kind == "info"
				end
				if live then -- nothing but live values: one strip above the columns
					H.collect(p.paints, function()
						local strip, fill = H.strip(wide, c.title, options)
						strip.LayoutOrder = 1000 + #p.strips
						table.insert(p.strips, { n = #options, arrange = fill })
					end)
					continue
				end
				local rows = H.card(left, c.title)
				local card: any = { frame = rows.Parent, options = {} }
				for i, x in c.options do
					local ok, w = pcall(H.control, rows, setmetatable({ order = i }, { __index = x.o }))
					if ok then
						table.insert(card.options, x.o)
						table.insert(p.paints, w.paint)
					elseif string.find(tostring(w), "lacking capability", 1, true) then
						error(w, 0) -- the whole page is built again
					else
						Ctx.log(("setting %s error: %s"):format(tostring(x.o.title), tostring(w)))
					end
				end
				table.insert(p.cards, card)
			end
			put(wide, "Visible", #wide:GetChildren() > 1)
			H.bind(layout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
				follow(p)
			end)
			settle(p)
			return p
		end
		local lost = text(stage, "body", { Name = "Lost", Text = "This page could not be drawn. The farm is not affected. The panel tries again later, or when you click the tab.", TextColor3 = "soft", TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -64, 0, 80), Visible = false })
		local broken: any = {} -- tab -> { n = tries that failed, at = no new try before }
		local function openPage(id): any -- the page, built when it is needed the first time. nil = it cannot be built, wait
			local count = #Ctx.options + #Ctx.toggles
			local p = pages[id]
			if p and p.count ~= count then -- a section added settings later
				if #cardsOf(id) ~= #p.cards + #p.strips or p.count < count then
					pages[id] = nil
					H.forget(p.frame)
					p = nil
				end
			end
			if not p then
				local b = broken[id] or { n = 0, at = 0 }
				if os.clock() < b.at then
					return nil
				end
				local before = {}
				for _, c in holder:GetChildren() do
					before[c] = true
				end
				local built, made = pcall(buildPage, id)
				if not built then -- no half page may stay behind the next try
					for _, c in holder:GetChildren() do
						if not before[c] then
							pcall(H.forget, c)
						end
					end
					b.n += 1 -- twice at once (H.guard repeats a try that lost its rights), then after 5 s, 10 s, ... 5 minutes
					b.at = b.n < 3 and 0 or os.clock() + math.min(300, 5 * 2 ^ (b.n - 3))
					broken[id] = b
					put(lost, "Visible", true)
					error(made, 0)
				end
				broken[id] = nil
				p = made
				p.count = count
				pages[id] = p
			end
			return p
		end

		-- the tabs of the sidebar ---------------------------------------------------------------------------------------------
		local tabs: any = {}
		local groups: any = {}
		state.tabs = tabs
		local function filled(id) -- a tab nobody has put anything into is not shown
			return H.pages[id] ~= nil or state.has[id] == true
		end
		local function showTab(id) -- scrolls the sidebar so far that the open tab is in sight
			for _, t in tabs do
				local at, high, scale = nav.CanvasPosition, state.navH, scaler.Scale -- CanvasPosition is in screen px
				if t.id == id and t.y and at and high and (t.y < at.Y / scale + GROUP or t.y + TAB > at.Y / scale + high) then
					nav.CanvasPosition = Vector2.new(0, math.max(0, math.floor((t.y - high / 2) * scale)))
				end
			end
		end
		local function countTabs()
			local n = #Ctx.options + #Ctx.toggles
			for _ in H.pages do
				n += 1000
			end
			if n == state.counted then
				return
			end
			state.counted = n
			state.has = {}
			local known = {}
			for _, o in Ctx.options do
				state.has[TAB_OF[o.tab] and o.tab or REST] = true
				known[o.key or ""] = true
			end
			for _, t in Ctx.toggles do
				state.has[REST] = state.has[REST] or not known[t.key]
			end
			local y, group = 4, nil
			for _, t in tabs do
				local yes = filled(t.id)
				put(t.button, "Visible", yes)
				if yes then
					if t.group ~= group then
						group = t.group
						put(groups[group], "Position", UDim2.fromOffset(18, y))
						put(groups[group], "Visible", true)
						y += GROUP
					end
					put(t.button, "Position", UDim2.fromOffset(8, y))
					t.y = y
					y += TAB
				end
			end
			put(nav, "CanvasSize", UDim2.fromOffset(0, y + 6))
			if not (TAB_OF[ui.page] and filled(ui.page)) then
				ui.page = nil
				for _, t in tabs do
					ui.page = ui.page or filled(t.id) and t.id or nil
				end
			end
			showTab(ui.page) -- the tab of last time may be far down
			aim(ui.page)
		end
		local function setDrawer(yes)
			if state.drawer ~= yes then
				state.drawer = yes
				put(shade, "Visible", yes and not state.wide)
				H.move(shade, "BackgroundTransparency", yes and 0.45 or 1, 0.18)
				H.move(side, "Position", UDim2.fromOffset((yes or state.wide) and 0 or -DRAWER - 4, HEAD), 0.18)
			end
		end
		local function open(id)
			setDrawer(false)
			H.closeList()
			countTabs()
			if broken[id] then
				broken[id].at = 0
			end
			if ui.page == id or not TAB_OF[id] or not filled(id) then
				return
			end
			ui.page = id
			aim(id, 0.32)
			refresh()
			showTab(id)
			local p = pages[id]
			if p then
				H.place(p.frame, "Position", UDim2.fromOffset(0, 14))
				H.move(p.frame, "Position", UDim2.fromOffset(0, 0), 0.3)
			end
			Ctx.saveSettings()
		end
		for _, t in TABS do
			if not groups[t.group] then
				groups[t.group] = text(nav, "label", { Name = "Group" .. t.group, Text = string.upper(t.group), Size = UDim2.new(1, -24, 0, GROUP - 2), Visible = false })
				groups[t.group].TextYAlignment = Enum.TextYAlignment.Center
			end
			local b = new("TextButton", { Name = t.id, Text = "", AutoButtonColor = false, Size = UDim2.new(1, -16, 0, TAB - 1), Visible = false, Parent = nav }, { corner(10) })
			local react = H.react(b, nil, "card", "raised")
			local mark = new("Frame", { Name = "Mark", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 1, 0.5, 0), Size = UDim2.fromOffset(3, 0), BackgroundColor3 = "accent", Visible = false, Parent = b }, { corner(1.5) })
			local _, tint = H.icon(b, H.tabIcon(t.id, t.icon), { Position = UDim2.fromOffset(12, TAB / 2 - 9) })
			local label = text(b, "body", { Name = "Label", Text = t.label, TextColor3 = "soft", Position = UDim2.fromOffset(38, 0), Size = UDim2.new(1, -42, 1, 0) })
			table.insert(tabs, { id = t.id, group = t.group, button = b, paint = function(yes)
				if react.chosen ~= yes then
					react.chosen = yes
					react.rest, react.hover, react.press = nil, not yes and "card" or nil, not yes and "raised" or nil -- the cursor lies below the open one
					react.paint()
					put(mark, "Visible", yes)
					H.move(mark, "Size", UDim2.fromOffset(3, yes and 18 or 0), 0.3, true)
					tint(yes and "accent" or "soft")
					color(label, "TextColor3", yes and "text" or "soft")
				end
			end })
			on(b, "Activated", function()
				open(t.id)
			end)
		end

		-- layout ----------------------------------------------------------------------------------------------------------------
		local grip = box({ Name = "Grip", AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1), Size = UDim2.fromOffset(24, 24), Active = true, ZIndex = 12, Parent = full })
		H.icon(grip, "grip", { Position = UDim2.fromOffset(7, 7) })
		local function arrange(w, h, wide, phone)
			state.wide = wide
			local lines = state.alert or 0
			local strip = lines == 0 and 0 or 18 + 18 * lines
			local left = wide and SIDE or GAP
			local top = lines > 0 and strip + 12 or 0
			state.width = w - left - GAP - 32
			local two = state.width >= TWO_COLUMNS
			local low = w >= 640 and h < LOW
			local buttons = 2 * KNOB + (low and 82 or 0) -- room for the buttons on the right of the title bar
			local searchW = math.clamp(w - (low and 622 or 540), 130, 200)
			local foothold = low and 36 or FOOT
			put(menu, "Visible", not wide)
			put(brand, "Visible", wide)
			put(headStart, "Visible", not wide or low)
			put(sideStart, "Visible", not low)
			put(foot, "Size", UDim2.new(1, 0, 0, foothold))
			local titleW, both, headX, headMax = Logic.uiHead(w, buttons, searchW, nameW, numberW)
			put(title, "Size", UDim2.new(0, titleW, 1, 0))
			put(version, "Position", UDim2.fromOffset(28 + titleW, 1))
			put(version, "Visible", both)
			put(search, "Parent", wide and header or side)
			put(search, "Position", wide and UDim2.new(1, -16 - buttons - searchW, 0, 7) or UDim2.fromOffset(10, 6))
			put(search, "Size", wide and UDim2.fromOffset(searchW, 30) or UDim2.new(1, -20, 0, 36))
			put(query, "PlaceholderText", wide and searchW < 150 and "Search" or "Search settings")
			put(lens, "Position", UDim2.fromOffset(11, wide and 9 or 12))
			local navH = h - HEAD - foothold - (wide and 0 or 48)
			local other = state.navH ~= navH
			state.navH = navH
			if other then -- a lower window must not hide the open tab
				showTab(ui.page)
			end
			state.pillX = wide and headX or 10 + KNOB
			state.pillMax = wide and headMax or w - state.pillX - 2 * KNOB - 74 - 24
			put(pill, "Position", UDim2.fromOffset(state.pillX, 9))
			put(shade, "Visible", state.drawer and not wide)
			put(side, "Size", UDim2.new(0, wide and SIDE or DRAWER, 1, -HEAD))
			put(side, "BackgroundTransparency", wide and 1 or 0)
			H.place(side, "Position", UDim2.fromOffset((wide or state.drawer) and 0 or -DRAWER - 4, HEAD))
			put(nav, "Position", UDim2.fromOffset(0, wide and 0 or 48))
			put(nav, "Size", UDim2.new(1, 0, 1, -foothold - (wide and 0 or 48)))
			put(stage, "Position", UDim2.fromOffset(left, HEAD))
			put(stage, "Size", UDim2.new(1, -left - GAP, 1, -HEAD - GAP))
			put(alert, "Size", UDim2.new(1, -28, 0, math.max(strip, 36)))
			put(sign, "Position", UDim2.fromOffset(10, (math.max(strip, 36) - 18) / 2))
			put(holder, "Position", UDim2.fromOffset(0, top))
			put(holder, "Size", UDim2.new(1, 0, 1, -top))
			put(grip, "Visible", not phone)
			local changed = state.columns ~= two or state.lastWidth ~= state.width
			state.columns, state.lastWidth = two, state.width
			if changed then
				for id, p in pages do -- while the player drags the corner this runs with every move of the mouse
					if id == ui.page then
						spread(p)
					else
						p.stale = true -- when it is opened
					end
				end
			end
		end
		local function viewport()
			local size = screen.AbsoluteSize
			if not size or size.X <= 0 or size.Y <= 0 then
				local cam = Workspace.CurrentCamera
				size = cam and cam.ViewportSize or Vector2.new(1280, 720)
			end
			return size.X, size.Y
		end
		local function hudRects(vw, vh)
			local out = { { vw - 236, 0, vw, 220, 0.3 }, { vw * 0.4, vh * 0.3, vw * 0.6, vh * 0.7, 1 } } -- the player list, the character
			local listed = type(GAME.hud) == "table" and GAME.hud or {}
			for _, r in listed do
				local inst = playerGui
				for part in string.gmatch(r[1], "[^/]+") do
					inst = inst and inst:FindFirstChild(part)
				end
				local at, size = inst and inst.AbsolutePosition, inst and inst.AbsoluteSize
				if at and size and size.X > 0 then
					table.insert(out, { at.X, at.Y, at.X + size.X, at.Y + size.Y, r[6] or 50 })
				else -- shares of the screen, with and without the 58 px top bar
					local y0, y1 = r[3] - r[5] / 2, r[3] + r[5] / 2
					table.insert(out, { (r[2] - r[4] / 2) * vw, math.min(y0 * vh, y0 * (vh + 58) - 58), (r[2] + r[4] / 2) * vw, math.max(y1 * vh, y1 * (vh + 58) - 58), r[6] or 50 })
				end
			end
			local function measure(parent, depth) -- a frame bigger than a fifth of the screen is only a container: what is inside counts
				for _, x in parent:GetChildren() do
					if #out < 40 and SEEN[x.ClassName] and x.Visible ~= false then
						local at, size = x.AbsolutePosition, x.AbsoluteSize
						if at and size and size.X >= 8 and size.Y >= 8 and at.X < vw and at.Y < vh and at.X + size.X > 0 and at.Y + size.Y > 0 then
							if size.X * size.Y <= vw * vh * 0.2 then
								table.insert(out, { at.X, at.Y, at.X + size.X, at.Y + size.Y, 50 })
							elseif depth < 4 then
								measure(x, depth + 1)
							end
						end
					end
				end
			end
			if #listed == 0 and playerGui then
				for _, gui in playerGui:GetChildren() do
					if gui.ClassName == "ScreenGui" and gui ~= screen and gui.Enabled ~= false then
						measure(gui, 1)
					end
				end
			end
			return out
		end
		local last = ""
		local home: any = {} -- default place for a screen size
		local born = os.clock()
		local function fit(animate)
			local vw, vh = viewport()
			local scale, w, h, wide, phone = Logic.uiFit(vw, vh, ui.w, ui.h, (tonumber(CFG.HubScale) or 100) / 100)
			local pw, ph = w, h
			if ui.mini then
				pw, ph = math.min(MINI_W, math.floor((vw - 16) / scale)), MINI_H
			end
			local x, y = ui.x, ui.y
			if ui.mini and ui.mx and ui.my then
				x, y = ui.mx, ui.my
			elseif phone then
				x, y = (vw - pw * scale) / 2, ui.mini and 8 or (vh - ph * scale) / 2
			end
			if not x or not y then
				local looked, times = 0, (type(GAME.hud) == "table" and {} or LOOKS_AT) :: any
				for _, s in times do
					looked += os.clock() - born >= s and 1 or 0
				end
				local key = vw .. "x" .. vh .. " " .. scale .. " " .. looked
				if home.key ~= key then
					local hx, hy = Logic.uiPlace(vw, vh, w * scale, h * scale, hudRects(vw, vh))
					home = { key = key, x = hx, y = hy }
				end
				x, y = home.x, home.y
			end
			x = math.floor(math.clamp(x, 0, math.max(0, vw - pw * scale)))
			y = math.floor(math.clamp(y, 0, math.max(0, vh - ph * scale)))
			local key = table.concat({ vw, vh, scale, w, h, x, y, tostring(ui.mini), tostring(state.alert) }, " ")
			if key == last then
				return
			end
			last = key
			H.scale = scale
			put(scaler, "Scale", scale)
			put(full, "Visible", not ui.mini)
			put(mini, "Visible", ui.mini)
			local set = animate and H.move or H.place
			set(panel, "Position", UDim2.fromOffset(x, y), 0.2)
			set = (state.mini ~= nil and state.mini ~= ui.mini) and H.move or H.place
			set(panel, "Size", UDim2.fromOffset(pw, ph), 0.18)
			state.mini = ui.mini
			local shape = w .. "x" .. h .. tostring(wide) .. tostring(state.alert)
			if state.shape ~= shape then
				state.shape = shape
				arrange(w, h, wide, phone)
			end
		end

		-- news ----------------------------------------------------------------------------------------------------------------------
		local function tell(kind, what, tone, seconds) -- the player chooses under Interface what is worth a message
			if Ctx.allowed("HubNotifyOff", kind) then
				H.notify(what, tone, seconds)
			end
		end
		function Ctx.news(kind, what, tone, seconds) -- Ctx.news("Milestones", "Research finished: Oak II", "good", 8)
			tell(kind, what, tone or "good", seconds)
		end
		-- A record is news. The panel reads the list the report uses, Ctx.REPORT.marks of 05_game: { name, path = { ... } or get = fn, step, run }.
		-- Three more fields are for the player: kind (what can be switched off under Interface), say = fn(number or name) -> text, best = fn -> the
		-- highest number ever. path and get have to give nil while the data of the game is not there yet, or the first real number would be news
		local records: any = {} -- mark -> what was seen so far. A reset takes levels away, getting them back is no news
		local source: any, count = nil, 0
		local function marks(): any
			local list: any = type(api.REPORT) == "table" and api.REPORT.marks or {}
			if list ~= source or #list ~= count then
				source, count = list, #list
				local kinds = {}
				for _, m in list do
					table.insert(kinds, { mark = m, kind = m.kind or (m.run and "Resets" or "Milestones") })
				end
				api.milestones = kinds -- 96_profiles offers these kinds under "Notify about"
			end
			return list
		end
		local function milestones()
			local found: any = nil -- one message for one moment, a reset before everything else
			for _, m in marks() do
				local label = "milestone " .. tostring(m.name)
				local v = guard(label, function()
					local now = nil
					if m.get then
						now = m.get()
					elseif m.path then
						now = Ctx.val(m.path)
						now = now ~= nil and Ctx.num(now) or nil
					end
					if now ~= nil and records[m] == nil and m.best then
						records[m] = tonumber(m.best())
					end
					return now
				end)
				if v ~= nil then
					local new: any
					records[m], new = Logic.uiRecord(records[m], v, m.step)
					if new ~= nil and (not found or m.run and not found.run) then
						found = { run = m.run, kind = m.kind or (m.run and "Resets" or "Milestones"), text = m.say and guard(label, m.say, new) or Logic.uiMilestone(m.name, new) }
					end
				end
			end
			if found then
				tell(found.kind, found.text, "good", found.run and 8 or 4)
			end
		end
		local told: any = {} -- problems that were on screen already
		local function problemNews()
			local now = {}
			for _, t in trouble do
				local key = Logic.logKey(t[1])
				now[key] = true
				if not told[key] and told.ready and (state.hidden or ui.mini) then -- the open panel shows its yellow line
					tell("Problems", t[1], "warn", 6)
				end
			end
			told = now
			told.ready = true
		end

		-- painting --------------------------------------------------------------------------------------------------------------------
		local function status(): (string, string, boolean) -- text, colour of the dot, problem or not
			local rest = ask("resting")
			if trouble[1] then
				return trouble[1][1], "warn", true
			elseif rest then
				return rest, "accent", false
			elseif Farm.running then
				return "Running " .. Logic.uiSpan(os.clock() - Farm.started), "good", false
			end
			return nowText(), "faint", false
		end
		local function paintMini()
			local g, said = goalNow()
			local line, below = Logic.goalTexts(g, said, Farm.running, calm(g))
			local what, tone, bad = status()
			color(miniDot, "BackgroundColor3", tone)
			put(miniState, "Text", what)
			color(miniState, "TextColor3", bad and "warn" or "soft")
			put(miniGoal, "Text", type(g) == "table" and (g.stops and g.label .. ", " .. g.stops or g.note == "ready" and g.label .. " ready" or g.label .. (string.find(line, "^%d+[dhms]") and " in " or ", ") .. string.lower(string.sub(line, 1, 1)) .. string.sub(line, 2)) or below)
			paintMiniStart()
		end
		local function paintHead()
			local what, tone, bad = status()
			if bad and #what * 7.2 + 40 > state.pillMax then -- the yellow line below says which
				what = #trouble == 1 and "1 problem" or #trouble .. " problems"
			end
			color(dot, "BackgroundColor3", tone)
			color(dotRing, "BackgroundColor3", tone)
			put(pillText, "Text", what)
			color(pillText, "TextColor3", bad and "warn" or "text")
			color(pill, "BackgroundColor3", bad and "warnBack" or "card")
			put(pill, "Size", UDim2.fromOffset(math.clamp(math.ceil(#what * 7.2) + 40, 60, math.max(60, state.pillMax)), 26))
			local first, second = trouble[1], trouble[2]
			put(alert, "Visible", first ~= nil)
			if first then
				put(alertText, "Text", first[1] .. (second and "\n" .. second[1] .. (#trouble > 2 and (", and %d more"):format(#trouble - 2) or "") or ""))
				put(alertPage, "Text", first[2] ~= ui.page and first[2] or "")
			end
			local line, afkTone = afk()
			put(afkText, "Text", line)
			color(afkText, "TextColor3", afkTone == "bad" and "bad" or "soft")
			color(afkDot, "BackgroundColor3", afkTone)
			paintSideStart()
			paintHeadStart()
			for _, t in tabs do
				t.paint(t.id == ui.page)
			end
		end
		local function paintPage()
			local id = ui.page
			if not id then
				return
			end
			for key, x in pages do -- first: the last page must not stay under the name of one that cannot be built
				put(x.frame, "Visible", key == id)
			end
			local p = openPage(id)
			put(lost, "Visible", p == nil)
			if not p then
				return
			end
			put(p.frame, "Visible", true)
			if p.stale then
				p.stale = nil
				settle(p)
			end
			for _, paint in p.paints do
				guard("page " .. id, paint)
			end
			follow(p)
		end
		local look = ""
		local function paintLook() -- theme, accent and see-through, live
			local now = table.concat({ tostring(CFG.HubTheme), tostring(CFG.HubAccent) }, " ")
			if look ~= now then
				if look ~= "" then
					H.retheme()
				end
				look = now
			end
			local alpha = math.clamp((tonumber(CFG.HubAlpha) or 0) / 100, 0, 0.6)
			put(panel, "BackgroundTransparency", alpha)
			put(stage, "BackgroundTransparency", math.min(1, alpha * 1.6))
		end
		refresh = function()
			if not uiAlive then
				return
			end
			trouble = guard("panel health", troubles) or {}
			state.alert = 0 -- lines in the yellow strip: a long one takes two on a phone
			for i = 1, math.min(#trouble, 2) do
				state.alert += math.clamp(math.ceil(#trouble[i][1] * 7.2 / math.max(120, (state.width or 560) - 90)), 1, 3)
			end
			guard("panel look", paintLook)
			if state.hidden then
				H.alight(false)
				return
			end
			guard("panel light", function()
				local tone = trouble[1] and "warn" or Farm.running and "accent" or "off"
				color(rim, "Color", tone == "off" and "edge" or tone, 0.4)
				color(sky, "BackgroundColor3", tone, 0.6)
				H.follow()
				H.alight(Farm.running)
			end)
			guard("panel tabs", countTabs)
			guard("panel size", fit)
			if ui.mini then
				guard("panel bar", paintMini)
			else
				guard("panel head", paintHead)
				guard("panel page", paintPage)
			end
		end
		H.refresh = refresh

		-- jump to a setting -----------------------------------------------------------------------------------------------------------
		function H.open(id, key)
			if not TAB_OF[id] then
				return
			end
			if state.hidden then
				state.setHidden(false)
			end
			if ui.mini then
				state.setMini(false)
			end
			open(id)
			if key and H.flash(key) then
				task.delay(0.05, function() -- the layout of a new page is known one step later
					guard("panel jump", function()
						local row, p = H.rowOf(key), pages[id]
						local at, from = row and row.AbsolutePosition, p and p.scroll.AbsolutePosition
						if uiAlive and at and from and p.scroll.CanvasPosition then
							p.scroll.CanvasPosition = Vector2.new(0, math.max(0, p.scroll.CanvasPosition.Y + at.Y - from.Y - 70))
						end
					end)
				end)
			end
		end
		function H.scrolling(yes) -- a finger on a slider must not scroll the page
			local p = pages[ui.page]
			if p then
				p.scroll.ScrollingEnabled = yes
			end
		end

		-- search: tabs and settings of every page ----------------------------------------------------------------------------------------
		local function find(words)
			local hits = {}
			for _, t in TABS do
				if filled(t.id) and Logic.uiMatch(words, t.label) then
					table.insert(hits, { { t.id }, t.label, "Tab" })
				end
			end
			for pass = 1, 2 do -- titles first, then what only the hint or the card mentions
				for _, t in TABS do
					for _, c in filled(t.id) and cardsOf(t.id) or {} do
						for _, x in c.options do
							local o = x.o
							local title = tostring(o.title or "")
							local direct = Logic.uiMatch(words, title)
							if title ~= "" and #hits < 30 and (pass == 1 and direct or pass == 2 and not direct and Logic.uiMatch(words, table.concat({ title, o.hint or "", c.title, t.label }, " "))) then
								table.insert(hits, { { t.id, o.key or o.title }, title, t.label })
							end
						end
					end
				end
			end
			return hits
		end
		local hits: any = {}
		local function jump(v: any)
			query.Text = ""
			H.open(v[1], v[2])
		end
		local searching: any = nil
		H.bind(query:GetPropertyChangedSignal("Text"), function()
			guard("panel search", function()
				local words = tostring(query.Text or "")
				if string.find(words, "%S") then
					hits = find(words)
					searching = { values = hits, pick = jump, search = false, width = 320 }
					H.openList(search, searching)
				elseif H.popup and H.popup.open ~= nil and H.popup.open == searching then
					H.closeList()
				end
			end)
		end)
		on(query, "FocusLost", function(enter)
			if enter and hits[1] and string.find(tostring(query.Text or ""), "%S") then
				H.closeList()
				jump(hits[1][1])
			end
		end)

		-- input ------------------------------------------------------------------------------------------------------------------------------
		function H.small(yes) -- a part makes room for a window of the game. Not the player's choice: the next start does not take it over
			if yes and not ui.mini or not yes and ui.forced then
				ui.mini, ui.forced = yes == true, yes == true or nil
				H.closeList()
				refresh()
			end
		end
		function state.setMini(yes)
			H.closeList()
			setDrawer(false)
			ui.mini, ui.forced = yes, nil
			refresh()
			Ctx.saveSettings()
		end
		function state.setHidden(yes)
			H.closeList()
			state.hidden = yes
			put(panel, "Visible", not yes)
			put(round, "Visible", yes and touch)
			refresh()
		end
		on(alert, "Activated", function()
			if trouble[1] then
				open(trouble[1][2])
			end
		end)
		on(pill, "Activated", function()
			open(trouble[1] and trouble[1][2] or "Home")
		end)
		on(menu, "Activated", function()
			setDrawer(not state.drawer)
		end)
		on(shade, "Activated", function()
			setDrawer(false)
		end)
		on(collapse, "Activated", function()
			state.setMini(true)
		end)
		on(expand, "Activated", function()
			state.setMini(false)
		end)
		on(hide, "Activated", function()
			state.setHidden(true)
			if not touch then -- no button on the screen then: say how to get back
				H.answer("Press " .. Logic.keyName(CFG.HubKey) .. " to open the panel again", "info", 6)
			end
		end)
		on(round, "Activated", function()
			state.setHidden(false)
		end)
		on(UserInputService, "InputBegan", function(input, processed)
			if not processed and input.UserInputType == Enum.UserInputType.Keyboard and not H.picking() then
				local name = CFG.HubKey
				if input.KeyCode.Name == ((name == nil or name == "") and "RightControl" or name) then
					state.setHidden(not state.hidden)
				end
			end
		end)
		local MOUSE, TOUCH, MOVE = Enum.UserInputType.MouseButton1, Enum.UserInputType.Touch, Enum.UserInputType.MouseMovement
		local drag: any = nil
		for kind, inst in { move = header, mini = mini, size = grip } do
			on(inst, "InputBegan", function(input)
				if input.UserInputType == MOUSE or input.UserInputType == TOUCH then
					local at, size = panel.Position, panel.Size
					drag = { input = input, mouse = input.UserInputType == MOUSE, at = input.Position, kind = kind, moved = false }
					drag.x, drag.y, drag.w, drag.h = at.X.Offset, at.Y.Offset, size.X.Offset, size.Y.Offset
				end
			end)
		end
		on(UserInputService, "InputChanged", function(input)
			-- a second finger (thumbstick) must not move the panel
			if not drag or not (input == drag.input or (drag.mouse and input.UserInputType == MOVE)) then
				return
			end
			local dx, dy = input.Position.X - drag.at.X, input.Position.Y - drag.at.Y
			if not drag.moved and math.abs(dx) + math.abs(dy) < 4 then
				return -- a click, not a drag
			end
			if not drag.moved then
				H.closeList()
			end
			drag.moved = true
			if drag.kind == "size" then
				local vw, vh = viewport()
				local scale = scaler.Scale
				ui.x, ui.y = drag.x, drag.y -- the top left corner stays where it is
				ui.w = math.clamp(drag.w + dx / scale, 520, math.max(520, (vw - drag.x) / scale))
				ui.h = math.clamp(drag.h + dy / scale, 360, math.max(360, (vh - drag.y) / scale))
			elseif drag.kind == "mini" then
				ui.mx, ui.my = drag.x + dx, drag.y + dy
			else
				ui.x, ui.y = drag.x + dx, drag.y + dy
			end
			guard("panel size", fit)
		end)
		on(UserInputService, "InputEnded", function(input)
			if not drag or not (input == drag.input or (drag.mouse and input.UserInputType == MOUSE)) then
				return
			end
			local d = drag
			drag = nil
			if not d.moved then
				return
			end
			local at, size = panel.Position, panel.Size
			if d.kind == "mini" then
				local vw, vh = viewport()
				ui.mx, ui.my = Logic.uiSnap(vw, vh, at.X.Offset, at.Y.Offset, size.X.Offset * scaler.Scale, size.Y.Offset * scaler.Scale)
				guard("panel size", fit, true)
			elseif d.kind == "move" then
				ui.x, ui.y = at.X.Offset, at.Y.Offset
			else
				ui.w, ui.h = size.X.Offset, size.Y.Offset
			end
			Ctx.saveSettings()
		end)

		local function beat()
			guard("panel milestones", milestones)
			refresh()
			guard("panel problems", problemNews)
		end
		beat()
		if H.wanted then -- a section asked for a tab while loading
			H.open(H.wanted[1], H.wanted[2])
		end
		task.spawn(function()
			while Farm.alive and uiAlive do
				task.wait(0.5)
				if uiAlive then
					beat()
				end
			end
		end)
		return true
	end

	-- a panel that cannot be built must not keep the farm from loading, and no half window may stay on the screen
	if not guard("panel", build) then
		H.screen = nil
		refresh = function() end
		pcall(function()
			screen:Destroy()
		end)
	end
end
end)

-- ==================== 99_main.luau ====================
do
	if not Farm.alive then
		Farm.stop() -- started again while this copy was loading, or the game changed: take down what was built so far
		return
	end
	local function step()
		if not Ctx.character() then
			Farm.phase = "waiting for the character"
			return
		end
		for _, j in Ctx.jobs do
			if not Farm.running then -- stopped during the job before this one
				return
			end
			local ok, did = Ctx.try(j.name, j.fn)
			if ok and did then
				Farm.job = j.name
				return
			end
		end
		Farm.job = "idle"
		Farm.phase = "nothing to do"
	end

	-- "Wait while I move": the farm lets go of the character until 10 s after the player's last own step
	Ctx.option({ tab = "Farming", section = "General", kind = "toggle", key = "WaitWhileMoving", default = false, title = "Wait while I move",
		hint = "Goes on 10 seconds after your own last step", order = 4 })
	local HANDS = { Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left, Enum.KeyCode.Right }
	local handsAt = -math.huge
	local function handsLeft(): number? -- seconds until the farm goes on, nil = it does not wait
		local left = CFG.WaitWhileMoving and 10 - (os.clock() - handsAt) or 0
		return left > 0 and left or nil
	end
	local function handsOn()
		if not CFG.WaitWhileMoving then
			handsAt = -math.huge
			return false
		end
		pcall(function()
			local _, _, hum = Ctx.character()
			local moving = false
			if Ctx.moveMode() == "Teleport" then -- also a thumbstick or a touch screen
				moving = hum ~= nil and hum.MoveDirection.Magnitude > 0.1
			elseif not UserInputService:GetFocusedTextBox() then -- on foot the farm's own steps look the same there, so only the keys tell
				for _, key in HANDS do
					moving = moving or UserInputService:IsKeyDown(key)
				end
			end
			if moving then
				handsAt = os.clock()
			end
		end)
		return handsLeft() ~= nil
	end

	local settle -- below: while the farm stands still, the phase says why
	local stepAt = os.clock() -- when the last round of jobs came back
	task.spawn(function()
		while Farm.alive do
			if Farm.running and handsOn() then
				Farm.job, Farm.phase = "-", "waiting while you move, goes on in " .. Logic.clock(math.ceil(handsLeft() or 0))
				stepAt = os.clock()
				task.wait(0.1)
			elseif Farm.running then
				Ctx.busy = true
				step()
				Ctx.busy = false
				stepAt = os.clock()
				if not Farm.running then
					Farm.job = "-"
					settle()
				end
				task.wait(0.1)
			else
				stepAt = os.clock()
				task.wait(0.25)
			end
		end
	end)

	-- pause: the farm stops and goes on by itself. The end is a clock time in the settings, so it also holds after a move to another server
	Ctx.setting("PausedUntil", 0) -- os.time, 0 = no pause
	Ctx.option({ tab = "Farming", section = "Pause", kind = "slider", key = "PauseMinutes", default = 15, min = 5, max = 120, step = 5, unit = "min", title = "Pause length", order = 1 })
	local function pauseLeft()
		local left = (tonumber(CFG.PausedUntil) or 0) - os.time()
		return left > 0 and left <= 7260 and left or nil -- more than the longest pause: the clock was changed
	end
	local function paused()
		return not Farm.running and pauseLeft() ~= nil
	end
	local function pauseTo(at)
		if CFG.PausedUntil ~= at then
			CFG.PausedUntil = at
			Ctx.saveSettings()
		end
	end
	function settle() -- a job that was on its way at the stop may have written over the reason
		if Farm.running then
			return
		end
		local left, phase = pauseLeft(), tostring(Farm.phase)
		if left then
			Farm.phase = "paused, goes on in " .. Logic.clock(left)
		elseif Farm.halt then
			Farm.phase = Farm.halt
		elseif phase ~= "idle" and not string.find(phase, "^stopped") and not string.find(phase, "^on a break") then -- the break after a teleport (91_player)
			Farm.phase = "stopped"
		end
	end
	function Ctx.resting(): string? -- for the panel: what the farm waits for before it goes on by itself
		local hands, left, stay = handsLeft(), pauseLeft(), Ctx.stayLeft
		if Farm.running then
			return hands and "Waiting, " .. Logic.clock(math.ceil(hands)) .. " left" or nil
		elseif left then
			return "Paused, " .. Logic.clock(left) .. " left"
		end
		local away = stay and stay()
		return away and "On a break, " .. Logic.clock(math.ceil(away)) .. " left" or nil
	end
	local begun = false -- START was pressed here, or STOP on the last server
	local setRunning = Ctx.setRunning
	function Ctx.setRunning(on) -- START and STOP end a pause
		pauseTo(0)
		if on then
			begun, Farm.halt = true, nil
			if CFG.StoppedAt ~= 0 then -- also at a start by itself: an old STOP must not be renewed later
				CFG.StoppedAt = 0
				Ctx.saveSettings()
			end
		end
		return setRunning(on)
	end
	Ctx.option({ tab = "Farming", section = "Pause", kind = "button", title = "Pause the farm", hint = "Goes on by itself. Press again to stay stopped", order = 2, fn = function()
		if pauseLeft() then
			pauseTo(0)
			CFG.StoppedAt = os.time()
			Ctx.saveSettings()
			Farm.phase = "stopped"
			return "Pause over, the farm stays stopped"
		elseif not Farm.running then
			if not (Ctx.stayLeft and Ctx.stayLeft()) then
				return "The farm is not running"
			end
			Ctx.stayEnd(false) -- a break after a teleport (91_player) would start the farm again in a moment: the pause takes over
			CFG.StoppedAt = 0
		end
		local minutes = math.clamp(CFG.PauseMinutes, 1, 120)
		setRunning(false)
		pauseTo(os.time() + minutes * 60)
		settle()
		return ("Paused for %d minutes"):format(minutes)
	end })
	Ctx.option({ tab = "Farming", section = "Pause", kind = "info", title = "Pause ends", order = 3, fn = function()
		local left = not Farm.running and pauseLeft()
		return left and "in " .. Logic.clock(left) or "not paused"
	end })
	task.spawn(function()
		while Farm.alive do
			task.wait(1)
			if not Farm.running and Farm.alive then
				if CFG.PausedUntil ~= 0 and not pauseLeft() then
					Ctx.log("the pause is over")
					Ctx.setRunning(true)
				elseif CFG.StoppedAt > 0 and os.time() - CFG.StoppedAt >= 300 then -- STOP holds as long as the player stays here, and 30 min more
					CFG.StoppedAt = os.time()
					Ctx.saveSettings()
				end
				settle()
			end
		end
	end)

	-- Anti AFK. Roblox kicks after 20 idle minutes. A game can have its own rule on top: Rarity RNG moved an idle player to a new server after
	-- about 18, and its client counted key presses itself, only the fourth one within 30 s as activity. So: five taps, every 4 minutes.
	-- F15 is on no normal keyboard. Check in the dump that nothing listens to it. The farm only presses the key, the rest is the game's own code.
	local afk = { tapping = false, hung = false, tries = 0, seen = 0, joined = os.clock() }
	-- From the first START on, also in a pause and after STOP. Not after the script stopped itself: there a new server is the way out
	function Ctx.afkTaps(): boolean
		return CFG.AntiAfk and not Farm.halt and (Farm.running or begun or paused())
	end
	local function typing() -- a key or a click would take the cursor out of the text, and whoever types is not idle
		local ok, box = pcall(function()
			return UserInputService:GetFocusedTextBox()
		end)
		return ok and box ~= nil
	end
	local function tap(mayClick) -- true when something was pressed
		local ok = pcall(function()
			local input = game:GetService("VirtualInputManager")
			input:SendKeyEvent(true, Enum.KeyCode.F15, false, game)
			task.wait(0.06)
			input:SendKeyEvent(false, Enum.KeyCode.F15, false, game)
		end)
		if not ok and mayClick then -- no key presses in this executor: a right click counts as well
			pcall(function()
				local VirtualUser = game:GetService("VirtualUser")
				VirtualUser:CaptureController()
				VirtualUser:ClickButton2(Vector2.new())
			end)
		end
		return ok or mayClick
	end
	Ctx.bind(UserInputService.InputBegan, function(input)
		if afk.tapping and (input.KeyCode == Enum.KeyCode.F15 or input.UserInputType == Enum.UserInputType.MouseButton2) then
			afk.seen += 1
		end
	end)
	local function active(idle)
		if afk.tapping or not Ctx.afkTaps() then
			return
		end
		-- a job that never comes back would hold the farm for good. Without taps the player is moved or kicked, and there the script starts fresh
		if os.clock() - stepAt > 900 then
			if not afk.hung then
				afk.hung = true
				Ctx.log("stuck for 15 min in: " .. tostring(Farm.phase) .. ". No more key taps, so the game reconnects and the farm starts fresh")
			end
			return
		end
		afk.hung = false
		afk.tapping = true
		for _ = 1, 5 do
			if not Ctx.afkTaps() then
				break
			end
			if not typing() then
				-- after STOP the player may be at the mouse: a click only when Roblox reports idling
				afk.tries += 1
				if not tap(idle == true or Farm.running or paused()) then
					afk.tries -= 1
				end
			end
			task.wait(1.4)
		end
		afk.tapping = false
	end
	Ctx.ticker("antiAfk", 240, active)
	task.spawn(function() -- tickers rest while the farm stands still, but that can be longer than the game lets a player stand idle
		while Farm.alive do
			task.wait(240)
			if not Farm.running then
				Ctx.try("antiAfk pause", active)
			end
		end
	end)
	Ctx.bind(LocalPlayer.Idled, function()
		active(true)
	end)
	Ctx.row("Anti AFK", function()
		if not CFG.AntiAfk then
			return "off"
		end
		return ("%d of %d key taps arrived, %d min on this server"):format(afk.seen, afk.tries, (os.clock() - afk.joined) // 60)
	end)

	-- status file for checking a run from outside. It is written while the farm is stopped too, and carries its time: an old text must not look
	-- like a running farm. live/ reads it, keep the first two lines, "Problems:" and the last line. With 90_report loaded that part writes a longer one
	local function status()
		local ran = Farm.running and ", running for " .. Logic.clock(os.clock() - Farm.started) or ", NOT running"
		local out = { GAME.name .. " autofarm v" .. Ctx.VERSION .. ", written " .. os.date("%Y-%m-%d %H:%M:%S") .. ran, "phase: " .. tostring(Farm.phase) }
		for _, r in Ctx.rows do
			local ok, v = pcall(r.fn)
			table.insert(out, r.label .. ": " .. (ok and tostring(v) or "error"))
		end
		local calls = {}
		for name, n in Ctx.stats.sent do
			local no = Ctx.stats.ignored[name]
			table.insert(calls, name .. " " .. n .. (no and (" (%d ignored)"):format(no) or ""))
		end
		table.sort(calls)
		table.insert(out, "Calls: " .. (#calls > 0 and table.concat(calls, ", ") or "none"))
		local wrong = {}
		for name, n in Ctx.stats.refused do
			table.insert(wrong, name .. " refused " .. tostring(n) .. "x")
		end
		table.sort(wrong)
		if Ctx.stats.errors > 0 then
			table.insert(wrong, 1, "errors: " .. Ctx.stats.errors)
		end
		table.insert(out, "Problems: " .. (#wrong > 0 and table.concat(wrong, ", ") or "none"))
		table.insert(out, "")
		for _, l in Ctx.LOG do
			table.insert(out, l)
		end
		table.insert(out, "== end") -- writing is not atomic: who does not see this line reads again
		writefile(Ctx.STATUS_FILE, table.concat(out, "\n"))
	end
	Ctx.option({ tab = "Farming", section = "Files", kind = "toggle", key = "StatusFile", default = true, title = "Status file", hint = "Saves what the farm is doing every 10 seconds", order = 3 })
	task.spawn(function()
		while Farm.alive do
			task.wait(10)
			if Farm.alive and writefile and CFG.StatusFile and not Ctx.statusText then
				Ctx.try("status file", status)
			end
		end
	end)

	local names = {}
	for _, j in Ctx.jobs do
		table.insert(names, j.name)
	end
	local money = Ctx.MONEY and Ctx.MONEY.label .. " " .. Logic.fmtLg(Ctx.lg(Ctx.MONEY.path)) .. ", " or "" -- 05_game may leave it out
	Ctx.log(("loaded v%s: %sjobs %s"):format(Ctx.VERSION, money, #names > 0 and table.concat(names, ",") or "none"))
	local stopped = Ctx.stoppedByHand()
	begun = stopped
	if not stopped then
		CFG.StoppedAt = 0 -- too old to count
	end
	if not CFG.AutoStart then
		pauseTo(0)
	elseif pauseLeft() then
		Ctx.log("still paused for " .. Logic.clock(pauseLeft()))
	else
		pauseTo(0)
		if stopped then
			Farm.phase = "stopped"
			Ctx.log("stays stopped: STOP was pressed on the last server")
		else
			Ctx.setRunning(true)
		end
	end
end
