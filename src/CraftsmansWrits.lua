local _, ns = ...

---@class ArbitrageCraftsmansWrit
---@field reputation number what handing it in pays with the supply faction
---@field itemID number what its quest asks for
---@field quantity number how many of it
---@field questID number the daily quest the writ starts, which counts once a day

-- Every Craftsman's Writ, by item ID. The daily quest each starts and what that quest asks for come
-- from Wowhead (December 2026), and the quest IDs match the client's quest cache as
-- wowforevertalents.com lists it. The reputation follows the tier on the writ: 75 for Journeyman,
-- 125 for Expert and 200 for Artisan, in the writ guides on Icy Veins and ConquestCapped.
---@type table<number, ArbitrageCraftsmansWrit>
ns.CraftsmansWrits = {
  [264011] = { reputation = 75, itemID = 3391, quantity = 1, questID = 94004 }, -- Elixir of Ogre's Strength
  [264012] = { reputation = 75, itemID = 3383, quantity = 1, questID = 94212 }, -- Elixir of Wisdom
  [264013] = { reputation = 75, itemID = 3385, quantity = 1, questID = 94213 }, -- Lesser Mana Potion
  [264014] = { reputation = 75, itemID = 6048, quantity = 1, questID = 94214 }, -- Shadow Protection Potion
  [264015] = { reputation = 75, itemID = 5634, quantity = 1, questID = 94215 }, -- Free Action Potion
  [264016] = { reputation = 75, itemID = 3390, quantity = 1, questID = 94216 }, -- Elixir of Lesser Agility
  [264017] = { reputation = 75, itemID = 3388, quantity = 1, questID = 94217 }, -- Lesser Troll's Blood Elixir
  [264018] = { reputation = 75, itemID = 8951, quantity = 1, questID = 94218 }, -- Elixir of Defense
  [264019] = { reputation = 75, itemID = 5996, quantity = 1, questID = 94219 }, -- Draught of Water Breathing
  [264020] = { reputation = 75, itemID = 5540, quantity = 1, questID = 94220 }, -- Pearl-Handled Dagger
  [264021] = { reputation = 75, itemID = 11128, quantity = 1, questID = 94221 }, -- Golden Rod
  [264022] = { reputation = 75, itemID = 5541, quantity = 1, questID = 94222 }, -- Iridescent Hammer
  [264023] = { reputation = 75, itemID = 15869, quantity = 1, questID = 94223 }, -- Silver Skeleton Key
  [264024] = { reputation = 75, itemID = 3491, quantity = 1, questID = 94224 }, -- Heavy Bronze Mace
  [264025] = { reputation = 75, itemID = 2865, quantity = 1, questID = 94225 }, -- Rough Bronze Leggings
  [264026] = { reputation = 75, itemID = 3485, quantity = 1, questID = 94226 }, -- Green Iron Gauntlets
  [264027] = { reputation = 75, itemID = 3848, quantity = 1, questID = 94227 }, -- Big Bronze Knife
  [264028] = { reputation = 75, itemID = 3484, quantity = 1, questID = 94228 }, -- Green Iron Boots
  [264029] = { reputation = 75, itemID = 5507, quantity = 1, questID = 94229 }, -- Ornate Spyglass
  [264030] = { reputation = 75, itemID = 4384, quantity = 1, questID = 94230 }, -- Explosive Sheep
  [264031] = { reputation = 75, itemID = 4383, quantity = 1, questID = 94231 }, -- Moonsight Rifle
  [264032] = { reputation = 75, itemID = 4381, quantity = 1, questID = 94232 }, -- Minor Recombobulator
  [264033] = { reputation = 75, itemID = 6712, quantity = 1, questID = 94233 }, -- Practice Lock
  [264034] = { reputation = 75, itemID = 4373, quantity = 1, questID = 94234 }, -- Shadow Goggles
  [264035] = { reputation = 75, itemID = 7506, quantity = 1, questID = 94235 }, -- Gnomish Universal Remote
  [264036] = { reputation = 75, itemID = 4380, quantity = 1, questID = 94236 }, -- Big Bronze Bomb
  [264037] = { reputation = 75, itemID = 8069, quantity = 200, questID = 94237 }, -- Crafted Solid Shot
  [264038] = { reputation = 75, itemID = 18662, quantity = 1, questID = 94238 }, -- Heavy Leather Ball
  [264039] = { reputation = 75, itemID = 5958, quantity = 1, questID = 94239 }, -- Fine Leather Pants
  [264040] = { reputation = 75, itemID = 7349, quantity = 1, questID = 94240 }, -- Herbalist's Gloves
  [264041] = { reputation = 75, itemID = 2317, quantity = 1, questID = 94241 }, -- Dark Leather Tunic
  [264042] = { reputation = 75, itemID = 7358, quantity = 1, questID = 94242 }, -- Pilferer's Gloves
  [264043] = { reputation = 75, itemID = 7371, quantity = 1, questID = 94243 }, -- Heavy Quiver
  [264044] = { reputation = 75, itemID = 4252, quantity = 1, questID = 94244 }, -- Dark Leather Shoulders
  [264045] = { reputation = 75, itemID = 4254, quantity = 1, questID = 94245 }, -- Barbaric Gloves
  [264046] = { reputation = 75, itemID = 7284, quantity = 1, questID = 94246 }, -- Red Whelp Gloves
  [264047] = { reputation = 75, itemID = 5766, quantity = 1, questID = 94247 }, -- Lesser Wizard's Robe
  [264048] = { reputation = 75, itemID = 6263, quantity = 1, questID = 94248 }, -- Blue Overalls
  [264049] = { reputation = 75, itemID = 7048, quantity = 1, questID = 94249 }, -- Azure Silk Hood
  [264050] = { reputation = 75, itemID = 4245, quantity = 1, questID = 94250 }, -- Small Silk Pack
  [264051] = { reputation = 75, itemID = 4317, quantity = 1, questID = 94251 }, -- Phoenix Pants
  [264052] = { reputation = 75, itemID = 4313, quantity = 1, questID = 94252 }, -- Red Woolen Boots
  [264053] = { reputation = 75, itemID = 10048, quantity = 1, questID = 94253 }, -- Colorful Kilt
  [264054] = { reputation = 75, itemID = 6264, quantity = 1, questID = 94254 }, -- Greater Adept's Robe
  [264055] = { reputation = 75, itemID = 4321, quantity = 1, questID = 94255 }, -- Spider Silk Slippers
  [264056] = { reputation = 125, itemID = 6050, quantity = 1, questID = 94256 }, -- Frost Protection Potion
  [264057] = { reputation = 125, itemID = 3823, quantity = 1, questID = 94257 }, -- Lesser Invisibility Potion
  [264058] = { reputation = 125, itemID = 4623, quantity = 1, questID = 94258 }, -- Lesser Stoneshield Potion
  [264059] = { reputation = 125, itemID = 6052, quantity = 1, questID = 94259 }, -- Nature Protection Potion
  [264060] = { reputation = 125, itemID = 10592, quantity = 1, questID = 94260 }, -- Catseye Draught
  [264061] = { reputation = 125, itemID = 5633, quantity = 1, questID = 94261 }, -- Great Rage Potion
  [264062] = { reputation = 125, itemID = 3827, quantity = 1, questID = 94262 }, -- Mana Potion
  [264063] = { reputation = 125, itemID = 6049, quantity = 1, questID = 94263 }, -- Fire Protection Potion
  [264064] = { reputation = 125, itemID = 3824, quantity = 1, questID = 94264 }, -- Shadow Oil
  [264065] = { reputation = 125, itemID = 9061, quantity = 1, questID = 94265 }, -- Goblin Rocket Fuel
  [264066] = { reputation = 125, itemID = 8949, quantity = 1, questID = 94266 }, -- Elixir of Agility
  [264067] = { reputation = 125, itemID = 9144, quantity = 1, questID = 94267 }, -- Wildvine Potion
  [264068] = { reputation = 125, itemID = 7922, quantity = 1, questID = 94268 }, -- Steel Plate Helm
  [264069] = { reputation = 125, itemID = 9060, quantity = 1, questID = 94269 }, -- Inlaid Mithril Cylinder
  [264070] = { reputation = 125, itemID = 6041, quantity = 1, questID = 94270 }, -- Steel Weapon Chain
  [264071] = { reputation = 125, itemID = 7928, quantity = 1, questID = 94271 }, -- Ornate Mithril Shoulders
  [264072] = { reputation = 125, itemID = 7942, quantity = 1, questID = 94272 }, -- Blue Glittering Axe
  [264073] = { reputation = 125, itemID = 3853, quantity = 1, questID = 94273 }, -- Moonsteel Broadsword
  [264074] = { reputation = 125, itemID = 3837, quantity = 1, questID = 94274 }, -- Golden Scale Coif
  [264075] = { reputation = 125, itemID = 7964, quantity = 1, questID = 94275 }, -- Solid Sharpening Stone
  [264076] = { reputation = 125, itemID = 7943, quantity = 1, questID = 94276 }, -- Wicked Mithril Blade
  [264077] = { reputation = 125, itemID = 11144, quantity = 1, questID = 94277 }, -- Truesilver Rod
  [264078] = { reputation = 125, itemID = 9366, quantity = 1, questID = 94278 }, -- Golden Scale Gauntlets
  [264079] = { reputation = 125, itemID = 7941, quantity = 1, questID = 94279 }, -- Heavy Mithril Axe
  [264080] = { reputation = 125, itemID = 4396, quantity = 1, questID = 94280 }, -- Mechanical Dragonling
  [264081] = { reputation = 125, itemID = 4392, quantity = 1, questID = 94281 }, -- Advanced Target Dummy
  [264082] = { reputation = 125, itemID = 4393, quantity = 1, questID = 94282 }, -- Craftsman's Monocle
  [264083] = { reputation = 125, itemID = 4395, quantity = 1, questID = 94283 }, -- Goblin Land Mine
  [264084] = { reputation = 125, itemID = 10501, quantity = 1, questID = 94284 }, -- Catseye Ultra Goggles
  [264085] = { reputation = 125, itemID = 10560, quantity = 1, questID = 94285 }, -- Unstable Trigger
  [264086] = { reputation = 125, itemID = 4852, quantity = 1, questID = 94286 }, -- Flash Bomb
  [264087] = { reputation = 125, itemID = 10500, quantity = 1, questID = 94287 }, -- Fire Goggles
  [264088] = { reputation = 125, itemID = 10514, quantity = 1, questID = 94288 }, -- Mithril Frag Bomb
  [264089] = { reputation = 125, itemID = 10498, quantity = 1, questID = 94289 }, -- Gyromatic Micro-Adjuster
  [264090] = { reputation = 125, itemID = 11590, quantity = 1, questID = 94290 }, -- Mechanical Repair Kit
  [264091] = { reputation = 125, itemID = 16005, quantity = 1, questID = 94291 }, -- Dark Iron Bomb
  [264092] = { reputation = 125, itemID = 8174, quantity = 1, questID = 94292 }, -- Comfortable Leather Hat
  [264093] = { reputation = 125, itemID = 5965, quantity = 1, questID = 94293 }, -- Guardian Cloak
  [264094] = { reputation = 125, itemID = 7378, quantity = 1, questID = 94294 }, -- Dusky Bracers
  [264095] = { reputation = 125, itemID = 8214, quantity = 1, questID = 94295 }, -- Wild Leather Helmet
  [264096] = { reputation = 125, itemID = 8210, quantity = 1, questID = 94296 }, -- Wild Leather Shoulders
  [264097] = { reputation = 125, itemID = 8217, quantity = 1, questID = 94297 }, -- Quickdraw Quiver
  [264098] = { reputation = 125, itemID = 7391, quantity = 1, questID = 94298 }, -- Swift Boots
  [264099] = { reputation = 125, itemID = 8192, quantity = 1, questID = 94299 }, -- Nightscape Shoulders
  [264100] = { reputation = 125, itemID = 8201, quantity = 1, questID = 94300 }, -- Big Voodoo Mask
  [264101] = { reputation = 125, itemID = 8200, quantity = 1, questID = 94301 }, -- Big Voodoo Robe
  [264102] = { reputation = 125, itemID = 8189, quantity = 1, questID = 94302 }, -- Turtle Scale Breastplate
  [264103] = { reputation = 125, itemID = 8218, quantity = 1, questID = 94303 }, -- Thick Leather Ammo Pouch
  [264104] = { reputation = 125, itemID = 10050, quantity = 1, questID = 94304 }, -- Mageweave Bag
  [264105] = { reputation = 125, itemID = 10023, quantity = 1, questID = 94305 }, -- Shadoweave Gloves
  [264106] = { reputation = 125, itemID = 7063, quantity = 1, questID = 94306 }, -- Crimson Silk Robe
  [264107] = { reputation = 125, itemID = 10004, quantity = 1, questID = 94307 }, -- Shadoweave Robe
  [264108] = { reputation = 125, itemID = 22246, quantity = 1, questID = 94308 }, -- Enchanted Mageweave Pouch
  [264109] = { reputation = 125, itemID = 4329, quantity = 1, questID = 94309 }, -- Star Belt
  [264110] = { reputation = 125, itemID = 9998, quantity = 1, questID = 94310 }, -- Black Mageweave Vest
  [264111] = { reputation = 125, itemID = 10009, quantity = 1, questID = 94311 }, -- Red Mageweave Pants
  [264112] = { reputation = 125, itemID = 10052, quantity = 1, questID = 94312 }, -- Orange Martial Shirt
  [264113] = { reputation = 125, itemID = 10008, quantity = 1, questID = 94313 }, -- White Bandit Mask
  [264114] = { reputation = 125, itemID = 10042, quantity = 1, questID = 94314 }, -- Cindercloth Robe
  [264115] = { reputation = 125, itemID = 7061, quantity = 1, questID = 94315 }, -- Earthen Silk Belt
  [264116] = { reputation = 200, itemID = 9224, quantity = 1, questID = 94316 }, -- Potion of Demonslaying
  [264117] = { reputation = 200, itemID = 12190, quantity = 1, questID = 94317 }, -- Dreamless Sleep Potion
  [264118] = { reputation = 200, itemID = 13457, quantity = 1, questID = 94318 }, -- Greater Fire Protection Potion
  [264119] = { reputation = 200, itemID = 9233, quantity = 1, questID = 94319 }, -- Draught of Detect Demon
  [264120] = { reputation = 200, itemID = 9088, quantity = 1, questID = 94320 }, -- Gift of Arthas
  [264121] = { reputation = 200, itemID = 13513, quantity = 1, questID = 94321 }, -- Flask of Chromatic Resistance
  [264122] = { reputation = 200, itemID = 3387, quantity = 1, questID = 94322 }, -- Limited Invulnerability Potion
  [264123] = { reputation = 200, itemID = 18253, quantity = 1, questID = 94323 }, -- Major Rejuvenation Potion
  [264124] = { reputation = 200, itemID = 246948, quantity = 1, questID = 94324 }, -- Distilled Firewater
  [264125] = { reputation = 200, itemID = 12417, quantity = 1, questID = 94325 }, -- Radiant Circlet
  [264126] = { reputation = 200, itemID = 12416, quantity = 1, questID = 94326 }, -- Radiant Belt
  [264127] = { reputation = 200, itemID = 7929, quantity = 1, questID = 94327 }, -- Orcish War Leggings
  [264128] = { reputation = 200, itemID = 7969, quantity = 1, questID = 94328 }, -- Mithril Spurs
  [264129] = { reputation = 200, itemID = 12422, quantity = 1, questID = 94329 }, -- Imperial Plate Chest
  [264130] = { reputation = 200, itemID = 20549, quantity = 1, questID = 94330 }, -- Darkrune Gauntlets
  [264131] = { reputation = 200, itemID = 12775, quantity = 1, questID = 94331 }, -- Huge Thorium Battleaxe
  [264132] = { reputation = 200, itemID = 15872, quantity = 1, questID = 94332 }, -- Arcanite Skeleton Key
  [264133] = { reputation = 200, itemID = 7947, quantity = 1, questID = 94333 }, -- Ebon Shiv
  [264134] = { reputation = 200, itemID = 16023, quantity = 1, questID = 94334 }, -- Masterwork Target Dummy
  [264135] = { reputation = 200, itemID = 10504, quantity = 1, questID = 94335 }, -- Green Lens
  [264136] = { reputation = 200, itemID = 15996, quantity = 1, questID = 94336 }, -- Lifelike Mechanical Toad
  [264137] = { reputation = 200, itemID = 18645, quantity = 1, questID = 94337 }, -- Gnomish Alarm-O-Bot
  [264138] = { reputation = 200, itemID = 18587, quantity = 1, questID = 94338 }, -- Goblin Jumper Cables XL
  [264139] = { reputation = 200, itemID = 18232, quantity = 1, questID = 94339 }, -- Field Repair Bot 74A
  [264140] = { reputation = 200, itemID = 18631, quantity = 1, questID = 94340 }, -- Truesilver Transformer
  [264141] = { reputation = 200, itemID = 10548, quantity = 1, questID = 94341 }, -- Sniper Scope
  [264142] = { reputation = 200, itemID = 21277, quantity = 1, questID = 94342 }, -- Tranquil Mechanical Yeti
  [264143] = { reputation = 200, itemID = 15087, quantity = 1, questID = 94343 }, -- Wicked Leather Pants
  [264144] = { reputation = 200, itemID = 18258, quantity = 1, questID = 94344 }, -- Gordok Ogre Suit
  [264145] = { reputation = 200, itemID = 15053, quantity = 1, questID = 94345 }, -- Volcanic Breastplate
  [264146] = { reputation = 200, itemID = 15094, quantity = 1, questID = 94346 }, -- Runic Leather Headband
  [264147] = { reputation = 200, itemID = 15084, quantity = 1, questID = 94347 }, -- Wicked Leather Bracers
  [264148] = { reputation = 200, itemID = 15075, quantity = 1, questID = 94348 }, -- Chimeric Vest
  [264149] = { reputation = 200, itemID = 15080, quantity = 1, questID = 94349 }, -- Heavy Scorpid Helm
  [264150] = { reputation = 200, itemID = 15092, quantity = 1, questID = 94350 }, -- Runic Leather Bracers
  [264151] = { reputation = 200, itemID = 15071, quantity = 1, questID = 94351 }, -- Frostsaber Boots
  [264152] = { reputation = 200, itemID = 14130, quantity = 1, questID = 94352 }, -- Wizardweave Turban
  [264153] = { reputation = 200, itemID = 14046, quantity = 1, questID = 94353 }, -- Runecloth Bag
  [264154] = { reputation = 200, itemID = 13864, quantity = 1, questID = 94354 }, -- Runecloth Boots
  [264155] = { reputation = 200, itemID = 10036, quantity = 1, questID = 94355 }, -- Tuxedo Jacket
  [264156] = { reputation = 200, itemID = 14108, quantity = 1, questID = 94356 }, -- Felcloth Boots
  [264157] = { reputation = 200, itemID = 22251, quantity = 1, questID = 94357 }, -- Cenarion Herb Bag
  [264158] = { reputation = 200, itemID = 10025, quantity = 1, questID = 94358 }, -- Shadoweave Mask
  [264159] = { reputation = 200, itemID = 14141, quantity = 1, questID = 94359 }, -- Ghostweave Vest
  [264160] = { reputation = 200, itemID = 21340, quantity = 1, questID = 94360 }, -- Soul Pouch
}
