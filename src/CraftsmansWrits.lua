local _, ns = ...

---@alias ArbitrageWritTier "journeyman"|"expert"|"artisan"

---@class ArbitrageCraftsmansWrit
---@field tier ArbitrageWritTier
---@field itemID number what its quest asks for
---@field quantity number how many of it
---@field questID number the daily quest the writ starts, which counts once a day

-- Every Craftsman's Writ, by item ID. The daily quest each starts and what that quest asks for come
-- from Wowhead (December 2026), and the quest IDs match the client's quest cache as
-- wowforevertalents.com lists it. The tiers come from the writ guides on Icy Veins and ConquestCapped.
---@type table<number, ArbitrageCraftsmansWrit>
ns.CraftsmansWrits = {
  [264011] = { tier = "journeyman", itemID = 3391, quantity = 1, questID = 94004 }, -- Elixir of Ogre's Strength
  [264012] = { tier = "journeyman", itemID = 3383, quantity = 1, questID = 94212 }, -- Elixir of Wisdom
  [264013] = { tier = "journeyman", itemID = 3385, quantity = 1, questID = 94213 }, -- Lesser Mana Potion
  [264014] = { tier = "journeyman", itemID = 6048, quantity = 1, questID = 94214 }, -- Shadow Protection Potion
  [264015] = { tier = "journeyman", itemID = 5634, quantity = 1, questID = 94215 }, -- Free Action Potion
  [264016] = { tier = "journeyman", itemID = 3390, quantity = 1, questID = 94216 }, -- Elixir of Lesser Agility
  [264017] = { tier = "journeyman", itemID = 3388, quantity = 1, questID = 94217 }, -- Lesser Troll's Blood Elixir
  [264018] = { tier = "journeyman", itemID = 8951, quantity = 1, questID = 94218 }, -- Elixir of Defense
  [264019] = { tier = "journeyman", itemID = 5996, quantity = 1, questID = 94219 }, -- Draught of Water Breathing
  [264020] = { tier = "journeyman", itemID = 5540, quantity = 1, questID = 94220 }, -- Pearl-Handled Dagger
  [264021] = { tier = "journeyman", itemID = 11128, quantity = 1, questID = 94221 }, -- Golden Rod
  [264022] = { tier = "journeyman", itemID = 5541, quantity = 1, questID = 94222 }, -- Iridescent Hammer
  [264023] = { tier = "journeyman", itemID = 15869, quantity = 1, questID = 94223 }, -- Silver Skeleton Key
  [264024] = { tier = "journeyman", itemID = 3491, quantity = 1, questID = 94224 }, -- Heavy Bronze Mace
  [264025] = { tier = "journeyman", itemID = 2865, quantity = 1, questID = 94225 }, -- Rough Bronze Leggings
  [264026] = { tier = "journeyman", itemID = 3485, quantity = 1, questID = 94226 }, -- Green Iron Gauntlets
  [264027] = { tier = "journeyman", itemID = 3848, quantity = 1, questID = 94227 }, -- Big Bronze Knife
  [264028] = { tier = "journeyman", itemID = 3484, quantity = 1, questID = 94228 }, -- Green Iron Boots
  [264029] = { tier = "journeyman", itemID = 5507, quantity = 1, questID = 94229 }, -- Ornate Spyglass
  [264030] = { tier = "journeyman", itemID = 4384, quantity = 1, questID = 94230 }, -- Explosive Sheep
  [264031] = { tier = "journeyman", itemID = 4383, quantity = 1, questID = 94231 }, -- Moonsight Rifle
  [264032] = { tier = "journeyman", itemID = 4381, quantity = 1, questID = 94232 }, -- Minor Recombobulator
  [264033] = { tier = "journeyman", itemID = 6712, quantity = 1, questID = 94233 }, -- Practice Lock
  [264034] = { tier = "journeyman", itemID = 4373, quantity = 1, questID = 94234 }, -- Shadow Goggles
  [264035] = { tier = "journeyman", itemID = 7506, quantity = 1, questID = 94235 }, -- Gnomish Universal Remote
  [264036] = { tier = "journeyman", itemID = 4380, quantity = 1, questID = 94236 }, -- Big Bronze Bomb
  [264037] = { tier = "journeyman", itemID = 8069, quantity = 200, questID = 94237 }, -- Crafted Solid Shot
  [264038] = { tier = "journeyman", itemID = 18662, quantity = 1, questID = 94238 }, -- Heavy Leather Ball
  [264039] = { tier = "journeyman", itemID = 5958, quantity = 1, questID = 94239 }, -- Fine Leather Pants
  [264040] = { tier = "journeyman", itemID = 7349, quantity = 1, questID = 94240 }, -- Herbalist's Gloves
  [264041] = { tier = "journeyman", itemID = 2317, quantity = 1, questID = 94241 }, -- Dark Leather Tunic
  [264042] = { tier = "journeyman", itemID = 7358, quantity = 1, questID = 94242 }, -- Pilferer's Gloves
  [264043] = { tier = "journeyman", itemID = 7371, quantity = 1, questID = 94243 }, -- Heavy Quiver
  [264044] = { tier = "journeyman", itemID = 4252, quantity = 1, questID = 94244 }, -- Dark Leather Shoulders
  [264045] = { tier = "journeyman", itemID = 4254, quantity = 1, questID = 94245 }, -- Barbaric Gloves
  [264046] = { tier = "journeyman", itemID = 7284, quantity = 1, questID = 94246 }, -- Red Whelp Gloves
  [264047] = { tier = "journeyman", itemID = 5766, quantity = 1, questID = 94247 }, -- Lesser Wizard's Robe
  [264048] = { tier = "journeyman", itemID = 6263, quantity = 1, questID = 94248 }, -- Blue Overalls
  [264049] = { tier = "journeyman", itemID = 7048, quantity = 1, questID = 94249 }, -- Azure Silk Hood
  [264050] = { tier = "journeyman", itemID = 4245, quantity = 1, questID = 94250 }, -- Small Silk Pack
  [264051] = { tier = "journeyman", itemID = 4317, quantity = 1, questID = 94251 }, -- Phoenix Pants
  [264052] = { tier = "journeyman", itemID = 4313, quantity = 1, questID = 94252 }, -- Red Woolen Boots
  [264053] = { tier = "journeyman", itemID = 10048, quantity = 1, questID = 94253 }, -- Colorful Kilt
  [264054] = { tier = "journeyman", itemID = 6264, quantity = 1, questID = 94254 }, -- Greater Adept's Robe
  [264055] = { tier = "journeyman", itemID = 4321, quantity = 1, questID = 94255 }, -- Spider Silk Slippers
  [264056] = { tier = "expert", itemID = 6050, quantity = 1, questID = 94256 }, -- Frost Protection Potion
  [264057] = { tier = "expert", itemID = 3823, quantity = 1, questID = 94257 }, -- Lesser Invisibility Potion
  [264058] = { tier = "expert", itemID = 4623, quantity = 1, questID = 94258 }, -- Lesser Stoneshield Potion
  [264059] = { tier = "expert", itemID = 6052, quantity = 1, questID = 94259 }, -- Nature Protection Potion
  [264060] = { tier = "expert", itemID = 10592, quantity = 1, questID = 94260 }, -- Catseye Draught
  [264061] = { tier = "expert", itemID = 5633, quantity = 1, questID = 94261 }, -- Great Rage Potion
  [264062] = { tier = "expert", itemID = 3827, quantity = 1, questID = 94262 }, -- Mana Potion
  [264063] = { tier = "expert", itemID = 6049, quantity = 1, questID = 94263 }, -- Fire Protection Potion
  [264064] = { tier = "expert", itemID = 3824, quantity = 1, questID = 94264 }, -- Shadow Oil
  [264065] = { tier = "expert", itemID = 9061, quantity = 1, questID = 94265 }, -- Goblin Rocket Fuel
  [264066] = { tier = "expert", itemID = 8949, quantity = 1, questID = 94266 }, -- Elixir of Agility
  [264067] = { tier = "expert", itemID = 9144, quantity = 1, questID = 94267 }, -- Wildvine Potion
  [264068] = { tier = "expert", itemID = 7922, quantity = 1, questID = 94268 }, -- Steel Plate Helm
  [264069] = { tier = "expert", itemID = 9060, quantity = 1, questID = 94269 }, -- Inlaid Mithril Cylinder
  [264070] = { tier = "expert", itemID = 6041, quantity = 1, questID = 94270 }, -- Steel Weapon Chain
  [264071] = { tier = "expert", itemID = 7928, quantity = 1, questID = 94271 }, -- Ornate Mithril Shoulders
  [264072] = { tier = "expert", itemID = 7942, quantity = 1, questID = 94272 }, -- Blue Glittering Axe
  [264073] = { tier = "expert", itemID = 3853, quantity = 1, questID = 94273 }, -- Moonsteel Broadsword
  [264074] = { tier = "expert", itemID = 3837, quantity = 1, questID = 94274 }, -- Golden Scale Coif
  [264075] = { tier = "expert", itemID = 7964, quantity = 1, questID = 94275 }, -- Solid Sharpening Stone
  [264076] = { tier = "expert", itemID = 7943, quantity = 1, questID = 94276 }, -- Wicked Mithril Blade
  [264077] = { tier = "expert", itemID = 11144, quantity = 1, questID = 94277 }, -- Truesilver Rod
  [264078] = { tier = "expert", itemID = 9366, quantity = 1, questID = 94278 }, -- Golden Scale Gauntlets
  [264079] = { tier = "expert", itemID = 7941, quantity = 1, questID = 94279 }, -- Heavy Mithril Axe
  [264080] = { tier = "expert", itemID = 4396, quantity = 1, questID = 94280 }, -- Mechanical Dragonling
  [264081] = { tier = "expert", itemID = 4392, quantity = 1, questID = 94281 }, -- Advanced Target Dummy
  [264082] = { tier = "expert", itemID = 4393, quantity = 1, questID = 94282 }, -- Craftsman's Monocle
  [264083] = { tier = "expert", itemID = 4395, quantity = 1, questID = 94283 }, -- Goblin Land Mine
  [264084] = { tier = "expert", itemID = 10501, quantity = 1, questID = 94284 }, -- Catseye Ultra Goggles
  [264085] = { tier = "expert", itemID = 10560, quantity = 1, questID = 94285 }, -- Unstable Trigger
  [264086] = { tier = "expert", itemID = 4852, quantity = 1, questID = 94286 }, -- Flash Bomb
  [264087] = { tier = "expert", itemID = 10500, quantity = 1, questID = 94287 }, -- Fire Goggles
  [264088] = { tier = "expert", itemID = 10514, quantity = 1, questID = 94288 }, -- Mithril Frag Bomb
  [264089] = { tier = "expert", itemID = 10498, quantity = 1, questID = 94289 }, -- Gyromatic Micro-Adjuster
  [264090] = { tier = "expert", itemID = 11590, quantity = 1, questID = 94290 }, -- Mechanical Repair Kit
  [264091] = { tier = "expert", itemID = 16005, quantity = 1, questID = 94291 }, -- Dark Iron Bomb
  [264092] = { tier = "expert", itemID = 8174, quantity = 1, questID = 94292 }, -- Comfortable Leather Hat
  [264093] = { tier = "expert", itemID = 5965, quantity = 1, questID = 94293 }, -- Guardian Cloak
  [264094] = { tier = "expert", itemID = 7378, quantity = 1, questID = 94294 }, -- Dusky Bracers
  [264095] = { tier = "expert", itemID = 8214, quantity = 1, questID = 94295 }, -- Wild Leather Helmet
  [264096] = { tier = "expert", itemID = 8210, quantity = 1, questID = 94296 }, -- Wild Leather Shoulders
  [264097] = { tier = "expert", itemID = 8217, quantity = 1, questID = 94297 }, -- Quickdraw Quiver
  [264098] = { tier = "expert", itemID = 7391, quantity = 1, questID = 94298 }, -- Swift Boots
  [264099] = { tier = "expert", itemID = 8192, quantity = 1, questID = 94299 }, -- Nightscape Shoulders
  [264100] = { tier = "expert", itemID = 8201, quantity = 1, questID = 94300 }, -- Big Voodoo Mask
  [264101] = { tier = "expert", itemID = 8200, quantity = 1, questID = 94301 }, -- Big Voodoo Robe
  [264102] = { tier = "expert", itemID = 8189, quantity = 1, questID = 94302 }, -- Turtle Scale Breastplate
  [264103] = { tier = "expert", itemID = 8218, quantity = 1, questID = 94303 }, -- Thick Leather Ammo Pouch
  [264104] = { tier = "expert", itemID = 10050, quantity = 1, questID = 94304 }, -- Mageweave Bag
  [264105] = { tier = "expert", itemID = 10023, quantity = 1, questID = 94305 }, -- Shadoweave Gloves
  [264106] = { tier = "expert", itemID = 7063, quantity = 1, questID = 94306 }, -- Crimson Silk Robe
  [264107] = { tier = "expert", itemID = 10004, quantity = 1, questID = 94307 }, -- Shadoweave Robe
  [264108] = { tier = "expert", itemID = 22246, quantity = 1, questID = 94308 }, -- Enchanted Mageweave Pouch
  [264109] = { tier = "expert", itemID = 4329, quantity = 1, questID = 94309 }, -- Star Belt
  [264110] = { tier = "expert", itemID = 9998, quantity = 1, questID = 94310 }, -- Black Mageweave Vest
  [264111] = { tier = "expert", itemID = 10009, quantity = 1, questID = 94311 }, -- Red Mageweave Pants
  [264112] = { tier = "expert", itemID = 10052, quantity = 1, questID = 94312 }, -- Orange Martial Shirt
  [264113] = { tier = "expert", itemID = 10008, quantity = 1, questID = 94313 }, -- White Bandit Mask
  [264114] = { tier = "expert", itemID = 10042, quantity = 1, questID = 94314 }, -- Cindercloth Robe
  [264115] = { tier = "expert", itemID = 7061, quantity = 1, questID = 94315 }, -- Earthen Silk Belt
  [264116] = { tier = "artisan", itemID = 9224, quantity = 1, questID = 94316 }, -- Potion of Demonslaying
  [264117] = { tier = "artisan", itemID = 12190, quantity = 1, questID = 94317 }, -- Dreamless Sleep Potion
  [264118] = { tier = "artisan", itemID = 13457, quantity = 1, questID = 94318 }, -- Greater Fire Protection Potion
  [264119] = { tier = "artisan", itemID = 9233, quantity = 1, questID = 94319 }, -- Draught of Detect Demon
  [264120] = { tier = "artisan", itemID = 9088, quantity = 1, questID = 94320 }, -- Gift of Arthas
  [264121] = { tier = "artisan", itemID = 13513, quantity = 1, questID = 94321 }, -- Flask of Chromatic Resistance
  [264122] = { tier = "artisan", itemID = 3387, quantity = 1, questID = 94322 }, -- Limited Invulnerability Potion
  [264123] = { tier = "artisan", itemID = 18253, quantity = 1, questID = 94323 }, -- Major Rejuvenation Potion
  [264124] = { tier = "artisan", itemID = 246948, quantity = 1, questID = 94324 }, -- Distilled Firewater
  [264125] = { tier = "artisan", itemID = 12417, quantity = 1, questID = 94325 }, -- Radiant Circlet
  [264126] = { tier = "artisan", itemID = 12416, quantity = 1, questID = 94326 }, -- Radiant Belt
  [264127] = { tier = "artisan", itemID = 7929, quantity = 1, questID = 94327 }, -- Orcish War Leggings
  [264128] = { tier = "artisan", itemID = 7969, quantity = 1, questID = 94328 }, -- Mithril Spurs
  [264129] = { tier = "artisan", itemID = 12422, quantity = 1, questID = 94329 }, -- Imperial Plate Chest
  [264130] = { tier = "artisan", itemID = 20549, quantity = 1, questID = 94330 }, -- Darkrune Gauntlets
  [264131] = { tier = "artisan", itemID = 12775, quantity = 1, questID = 94331 }, -- Huge Thorium Battleaxe
  [264132] = { tier = "artisan", itemID = 15872, quantity = 1, questID = 94332 }, -- Arcanite Skeleton Key
  [264133] = { tier = "artisan", itemID = 7947, quantity = 1, questID = 94333 }, -- Ebon Shiv
  [264134] = { tier = "artisan", itemID = 16023, quantity = 1, questID = 94334 }, -- Masterwork Target Dummy
  [264135] = { tier = "artisan", itemID = 10504, quantity = 1, questID = 94335 }, -- Green Lens
  [264136] = { tier = "artisan", itemID = 15996, quantity = 1, questID = 94336 }, -- Lifelike Mechanical Toad
  [264137] = { tier = "artisan", itemID = 18645, quantity = 1, questID = 94337 }, -- Gnomish Alarm-O-Bot
  [264138] = { tier = "artisan", itemID = 18587, quantity = 1, questID = 94338 }, -- Goblin Jumper Cables XL
  [264139] = { tier = "artisan", itemID = 18232, quantity = 1, questID = 94339 }, -- Field Repair Bot 74A
  [264140] = { tier = "artisan", itemID = 18631, quantity = 1, questID = 94340 }, -- Truesilver Transformer
  [264141] = { tier = "artisan", itemID = 10548, quantity = 1, questID = 94341 }, -- Sniper Scope
  [264142] = { tier = "artisan", itemID = 21277, quantity = 1, questID = 94342 }, -- Tranquil Mechanical Yeti
  [264143] = { tier = "artisan", itemID = 15087, quantity = 1, questID = 94343 }, -- Wicked Leather Pants
  [264144] = { tier = "artisan", itemID = 18258, quantity = 1, questID = 94344 }, -- Gordok Ogre Suit
  [264145] = { tier = "artisan", itemID = 15053, quantity = 1, questID = 94345 }, -- Volcanic Breastplate
  [264146] = { tier = "artisan", itemID = 15094, quantity = 1, questID = 94346 }, -- Runic Leather Headband
  [264147] = { tier = "artisan", itemID = 15084, quantity = 1, questID = 94347 }, -- Wicked Leather Bracers
  [264148] = { tier = "artisan", itemID = 15075, quantity = 1, questID = 94348 }, -- Chimeric Vest
  [264149] = { tier = "artisan", itemID = 15080, quantity = 1, questID = 94349 }, -- Heavy Scorpid Helm
  [264150] = { tier = "artisan", itemID = 15092, quantity = 1, questID = 94350 }, -- Runic Leather Bracers
  [264151] = { tier = "artisan", itemID = 15071, quantity = 1, questID = 94351 }, -- Frostsaber Boots
  [264152] = { tier = "artisan", itemID = 14130, quantity = 1, questID = 94352 }, -- Wizardweave Turban
  [264153] = { tier = "artisan", itemID = 14046, quantity = 1, questID = 94353 }, -- Runecloth Bag
  [264154] = { tier = "artisan", itemID = 13864, quantity = 1, questID = 94354 }, -- Runecloth Boots
  [264155] = { tier = "artisan", itemID = 10036, quantity = 1, questID = 94355 }, -- Tuxedo Jacket
  [264156] = { tier = "artisan", itemID = 14108, quantity = 1, questID = 94356 }, -- Felcloth Boots
  [264157] = { tier = "artisan", itemID = 22251, quantity = 1, questID = 94357 }, -- Cenarion Herb Bag
  [264158] = { tier = "artisan", itemID = 10025, quantity = 1, questID = 94358 }, -- Shadoweave Mask
  [264159] = { tier = "artisan", itemID = 14141, quantity = 1, questID = 94359 }, -- Ghostweave Vest
  [264160] = { tier = "artisan", itemID = 21340, quantity = 1, questID = 94360 }, -- Soul Pouch
}
