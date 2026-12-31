local _, ns = ...

ns.RecipeBook = {}

---@class ArbitrageRecipeReagent
---@field itemID number
---@field quantity number
---@field name string?

---@class ArbitrageCraftingRecipe
---@field recipeKey string?
---@field outputQuantity number
---@field reagents ArbitrageRecipeReagent[]

---@alias ArbitrageSkillUpDifficulty "optimal"|"medium"|"easy" orange, yellow, and green in the recipe list

---@type table<ArbitrageSkillUpDifficulty, number>
ns.RecipeBook.SKILL_UP_RANKS = { easy = 1, medium = 2, optimal = 3 }

---@class ArbitrageRecipeSkillUp
---@field points number per craft at the last profession capture
---@field difficulty ArbitrageSkillUpDifficulty

---@class ArbitrageStoredRecipe : ArbitrageCraftingRecipe
---@field recipeKey string
---@field outputItemID number
---@field skillUp ArbitrageRecipeSkillUp?

---@class ArbitrageRecipeSource
---@field characterName string
---@field professionName string
---@field recipeKey string
---@field skillUp ArbitrageRecipeSkillUp?

---@class ArbitrageCraftableOutput
---@field outputItemID number
---@field sources ArbitrageRecipeSource[]

---@class ArbitrageRecipeProfession
---@field recipes table<string, ArbitrageStoredRecipe>
---@field unlearnedRecipes table<string, ArbitrageStoredRecipe>? the recipes the profession window lists that the character hasn't learned; nil in snapshots saved before they were kept
---@field unlearned table<number, number>? recipe ID to the item it makes, from snapshots saved before unlearnedRecipes
---@field updatedAt number?
---@field unsupportedCount number? nil in snapshots saved before it was tracked

---@class ArbitrageRecipeCharacter
---@field professions table<string, ArbitrageRecipeProfession>
---@field canDisenchant true? the character had Enchanting when it last logged in

---@class ArbitrageRecipeRealm
---@field characters table<string, ArbitrageRecipeCharacter>

local VERSION = 1

-- Recipes that can't be made again until a cooldown ends, by recipe ID. The game reports only the
-- time left on a cooldown that's running, so they come from the 1.60.2.71567 client's SpellCooldowns
-- table. Most transmutes share one cooldown.
---@type table<number, true>
local COOLDOWN_RECIPES = {
  [11479] = true, -- Transmute: Iron to Gold, 1 hour
  [11480] = true, -- Transmute: Mithril to Truesilver, 1 hour
  [17187] = true, -- Transmute: Arcanite, 47 hours
  [17559] = true, -- Transmute: Air to Fire, 23 hours
  [17560] = true, -- Transmute: Fire to Earth, 23 hours
  [17561] = true, -- Transmute: Earth to Water, 23 hours
  [17562] = true, -- Transmute: Water to Air, 23 hours
  [17563] = true, -- Transmute: Undeath to Water, 23 hours
  [17564] = true, -- Transmute: Water to Undeath, 23 hours
  [17565] = true, -- Transmute: Life to Earth, 23 hours
  [17566] = true, -- Transmute: Earth to Life, 23 hours
  [18560] = true, -- Mooncloth, 95 hours
  [22430] = true, -- Refined Scale of Onyxia, 2 hours
  [25146] = true, -- Transmute: Elemental Fire, 10 minutes
  [1302508] = true, -- Study, 1 hour
  [1317279] = true, -- Transmute: Legionite, 47 hours
  [1331340] = true, -- Transmute: Arcanite (Freelance Crafting), 47 hours
  [1331357] = true, -- Transmute: Legionite (Freelance Crafting), 47 hours
}

---@type table<string, ArbitrageStoredRecipe[]>
local recipesByOutput = {}
-- The known recipes without a cooldown, which are the ones a crafting cost makes materials with.
---@type table<string, ArbitrageStoredRecipe[]>
local materialRecipesByOutput = {}
---@type table<string, ArbitrageRecipeSource[]>
local sourcesByOutput = {}
-- Recipes no character has learned, and who could learn each, kept apart from the known ones so a
-- crafting cost never makes a material with one.
---@type table<string, ArbitrageStoredRecipe[]>
local unlearnedRecipesByOutput = {}
---@type table<string, ArbitrageRecipeSource[]>
local unlearnedSourcesByOutput = {}
-- Learned or not, so a recipe item can be priced by the item it teaches to make.
---@type table<string, table<number, true>>
local recipeIDsByOutput = {}
local realmKey

local function GetRealm()
  return realmKey or ns.Realm.GetName()
end

---@return string?
local function GetCharacterKey()
  return ns.Realm.GetCharacterName()
end

---@return ArbitrageRecipeRealm?
local function GetRecipeRealm()
  if type(ARBITRAGE_RECIPES) ~= "table" then
    return nil
  end

  local realm = rawget(ARBITRAGE_RECIPES, GetRealm())
  if type(realm) ~= "table" then
    return nil
  end

  ---@cast realm ArbitrageRecipeRealm
  return realm
end

---@param outputItemID number
---@param recipeID number?
local function AddRecipeID(outputItemID, recipeID)
  if recipeID == nil then
    return
  end
  local outputKey = tostring(outputItemID)
  recipeIDsByOutput[outputKey] = recipeIDsByOutput[outputKey] or {}
  recipeIDsByOutput[outputKey][recipeID] = true
end

---@alias ArbitrageLatestRecipes table<string, {recipe: ArbitrageStoredRecipe, updatedAt: number}>

-- Indexes who has each of a snapshot's recipes, and keeps the newest snapshot of each recipe.
---@param latestRecipes ArbitrageLatestRecipes
---@param sourcesByItem table<string, ArbitrageRecipeSource[]>
---@param recipes table<string, ArbitrageStoredRecipe>?
---@param characterName string
---@param professionName string
---@param updatedAt number
local function AddRecipes(latestRecipes, sourcesByItem, recipes, characterName, professionName, updatedAt)
  for recipeKey, recipe in pairs(recipes or {}) do
    local latest = latestRecipes[recipeKey]
    if latest == nil or updatedAt > latest.updatedAt then
      latestRecipes[recipeKey] = { recipe = recipe, updatedAt = updatedAt }
    end

    local outputKey = tostring(recipe.outputItemID)
    sourcesByItem[outputKey] = sourcesByItem[outputKey] or {}
    sourcesByItem[outputKey][#sourcesByItem[outputKey] + 1] = {
      characterName = characterName,
      professionName = professionName,
      recipeKey = recipeKey,
      -- Snapshots from before difficulties were saved marked gray recipes too, so their
      -- skill-ups wait for the crafter to open the profession window again.
      skillUp = recipe.skillUp and recipe.skillUp.difficulty and recipe.skillUp,
    }
    AddRecipeID(recipe.outputItemID, ns.RecipeParser.GetRecipeID(recipeKey))
  end
end

---@param latestRecipes ArbitrageLatestRecipes
---@return table<string, ArbitrageStoredRecipe[]>
local function GroupByOutput(latestRecipes)
  local byOutput = {}
  for _, latest in pairs(latestRecipes) do
    local outputKey = tostring(latest.recipe.outputItemID)
    byOutput[outputKey] = byOutput[outputKey] or {}
    byOutput[outputKey][#byOutput[outputKey] + 1] = latest.recipe
  end
  return byOutput
end

---@param left ArbitrageRecipeSource
---@param right ArbitrageRecipeSource
---@return boolean
local function SourceLess(left, right)
  if left.characterName ~= right.characterName then
    return left.characterName < right.characterName
  end
  if left.professionName ~= right.professionName then
    return left.professionName < right.professionName
  end
  return left.recipeKey < right.recipeKey
end

local function RebuildIndex()
  recipesByOutput, materialRecipesByOutput, sourcesByOutput = {}, {}, {}
  unlearnedRecipesByOutput, unlearnedSourcesByOutput = {}, {}
  recipeIDsByOutput = {}
  local realm = GetRecipeRealm()

  if realm == nil then
    return
  end

  ---@type ArbitrageLatestRecipes, ArbitrageLatestRecipes
  local latestRecipes, latestUnlearned = {}, {}
  for characterName, character in pairs(realm.characters) do
    for professionName, profession in pairs(character.professions) do
      local updatedAt = profession.updatedAt or 0
      AddRecipes(latestRecipes, sourcesByOutput, profession.recipes, characterName, professionName, updatedAt)
      AddRecipes(
        latestUnlearned,
        unlearnedSourcesByOutput,
        profession.unlearnedRecipes,
        characterName,
        professionName,
        updatedAt
      )
      for recipeID, outputItemID in pairs(profession.unlearned or {}) do
        AddRecipeID(outputItemID, recipeID)
      end
    end
  end

  ---@type ArbitrageLatestRecipes
  local latestMaterialRecipes = {}
  for recipeKey, latest in pairs(latestRecipes) do
    if not COOLDOWN_RECIPES[ns.RecipeParser.GetRecipeID(recipeKey)] then
      latestMaterialRecipes[recipeKey] = latest
    end
  end

  recipesByOutput = GroupByOutput(latestRecipes)
  materialRecipesByOutput = GroupByOutput(latestMaterialRecipes)
  unlearnedRecipesByOutput = GroupByOutput(latestUnlearned)
  for _, sources in pairs(sourcesByOutput) do
    table.sort(sources, SourceLess)
  end
  for _, sources in pairs(unlearnedSourcesByOutput) do
    table.sort(sources, SourceLess)
  end
end

---@return ArbitrageRecipeCharacter?
local function GetCharacter()
  local realm = GetRecipeRealm()
  local characterKey = GetCharacterKey()
  if realm == nil or characterKey == nil then
    return nil
  end

  local character = realm.characters[characterKey]
  if character == nil then
    character = { professions = {} }
    realm.characters[characterKey] = character
  end

  ---@cast character ArbitrageRecipeCharacter
  return character
end

---@param name string
---@param recipes table<string, ArbitrageStoredRecipe>
---@param unsupportedCount number
---@param unlearnedRecipes table<string, ArbitrageStoredRecipe>? the recipes the character hasn't learned
---@return ArbitrageRecipeProfession? previous the snapshot this replaced
function ns.RecipeBook.SaveProfession(name, recipes, unsupportedCount, unlearnedRecipes)
  local character = GetCharacter()
  if character == nil then
    return nil
  end

  local previous = character.professions[name]
  character.professions[name] = {
    recipes = recipes,
    unlearnedRecipes = unlearnedRecipes,
    updatedAt = time(),
    unsupportedCount = unsupportedCount,
  }
  RebuildIndex()
  return previous
end

---@param activeProfessions table<string, boolean>
---@return boolean
function ns.RecipeBook.PruneProfessions(activeProfessions)
  local realm = GetRecipeRealm()
  local characterKey = GetCharacterKey()
  if realm == nil or characterKey == nil then
    return false
  end

  local character = realm.characters[characterKey]
  if type(character) ~= "table" or type(character.professions) ~= "table" then
    return false
  end

  local removed = false
  for professionName in pairs(character.professions) do
    if not activeProfessions[professionName] then
      character.professions[professionName] = nil
      removed = true
    end
  end

  if next(character.professions) == nil and not character.canDisenchant then
    realm.characters[characterKey] = nil
  end

  if removed then
    RebuildIndex()
  end
  return removed
end

-- Records whether the logged-in character has Enchanting, from its skills rather than a profession
-- window, so a character that only disenchants counts too. Returns whether that changed. Pruning
-- afterwards drops a character left with nothing to keep.
---@param canDisenchant boolean
---@return boolean
function ns.RecipeBook.SetCanDisenchant(canDisenchant)
  local character = GetCharacter()
  if character == nil or (character.canDisenchant == true) == canDisenchant then
    return false
  end
  character.canDisenchant = canDisenchant or nil
  return true
end

-- Whether any character on the realm can disenchant an item mailed to it.
---@return boolean
function ns.RecipeBook.HasEnchanter()
  local realm = GetRecipeRealm()
  for _, character in pairs(realm and realm.characters or {}) do
    if character.canDisenchant then
      return true
    end
  end
  return false
end

---@param targetName string
---@return string?
function ns.RecipeBook.ForgetCharacter(targetName)
  local realm = GetRecipeRealm()
  if realm == nil or type(targetName) ~= "string" or targetName == "" then
    return nil
  end

  local matchedKey
  if realm.characters[targetName] ~= nil then
    matchedKey = targetName
  else
    local loweredTarget = strlower(targetName)
    for characterName in pairs(realm.characters) do
      if type(characterName) == "string" and strlower(characterName) == loweredTarget then
        if matchedKey == nil or characterName < matchedKey then
          matchedKey = characterName
        end
      end
    end
  end

  if matchedKey == nil then
    return nil
  end

  realm.characters[matchedKey] = nil
  RebuildIndex()
  return matchedKey
end

---@return string[]
function ns.RecipeBook.GetCharacterNames()
  local names = {}
  local realm = GetRecipeRealm()
  if realm then
    for characterName, character in pairs(realm.characters) do
      if type(characterName) == "string" and type(character) == "table" and type(character.professions) == "table" then
        if next(character.professions) ~= nil then
          names[#names + 1] = characterName
        end
      end
    end
  end
  table.sort(names)
  return names
end

---@return string[]
function ns.RecipeBook.GetProfessionNames()
  local seen = {}
  local names = {}
  local realm = GetRecipeRealm()
  if realm then
    for _, character in pairs(realm.characters) do
      for professionName in pairs(character.professions) do
        if not seen[professionName] then
          seen[professionName] = true
          names[#names + 1] = professionName
        end
      end
    end
  end
  table.sort(names)
  return names
end

function ns.RecipeBook.Init()
  if type(ARBITRAGE_RECIPES) ~= "table" or ARBITRAGE_RECIPES.__version ~= VERSION then
    ARBITRAGE_RECIPES = { __version = VERSION }
  end

  realmKey = ns.Realm.GetName()
  local realm = rawget(ARBITRAGE_RECIPES, realmKey)
  if type(realm) ~= "table" or type(realm.characters) ~= "table" then
    realm = { characters = {} }
    ARBITRAGE_RECIPES[realmKey] = realm
  end
  RebuildIndex()
end

---@param itemID number
---@return ArbitrageStoredRecipe[]
function ns.RecipeBook.GetRecipes(itemID)
  return recipesByOutput[tostring(itemID)] or {}
end

-- The recipes a crafting cost can make the item with when it's a material. One with a cooldown is
-- left out: it can't be repeated for each craft, and what it makes could be sold instead, so the
-- material costs what buying it does.
---@param itemID number
---@return ArbitrageStoredRecipe[]
function ns.RecipeBook.GetMaterialRecipes(itemID)
  return materialRecipesByOutput[tostring(itemID)] or {}
end

-- Every recipe a character on this realm has seen in a profession window that makes the item,
-- including ones nobody has learned.
---@param itemID number
---@return number[]
function ns.RecipeBook.GetRecipeIDs(itemID)
  local recipeIDs = {}
  for recipeID in pairs(recipeIDsByOutput[tostring(itemID)] or {}) do
    recipeIDs[#recipeIDs + 1] = recipeID
  end
  table.sort(recipeIDs)
  return recipeIDs
end

-- Who knows each recipe that makes the item, by character, then profession and recipe.
---@param itemID number
---@return ArbitrageRecipeSource[]
function ns.RecipeBook.GetSources(itemID)
  return sourcesByOutput[tostring(itemID)] or {}
end

---@return ArbitrageCraftableOutput[]
function ns.RecipeBook.GetCraftableOutputs()
  local outputs = {}
  for outputKey in pairs(recipesByOutput) do
    local outputItemID = tonumber(outputKey)
    if outputItemID then
      outputs[#outputs + 1] = {
        outputItemID = outputItemID,
        sources = sourcesByOutput[outputKey] or {},
      }
    end
  end
  return outputs
end

-- The recipes making the item that characters on this realm could still learn, each as its newest
-- snapshot saw it, like GetRecipes. Nothing crafts a material with them.
---@param itemID number
---@return ArbitrageStoredRecipe[]
function ns.RecipeBook.GetUnlearnedRecipes(itemID)
  return unlearnedRecipesByOutput[tostring(itemID)] or {}
end

-- Every item no character knows a recipe for that one could learn, with who could learn each
-- recipe, by character, then profession and recipe.
---@return ArbitrageCraftableOutput[]
function ns.RecipeBook.GetLearnableOutputs()
  local outputs = {}
  for outputKey, sources in pairs(unlearnedSourcesByOutput) do
    local outputItemID = tonumber(outputKey)
    if outputItemID and recipesByOutput[outputKey] == nil then
      outputs[#outputs + 1] = { outputItemID = outputItemID, sources = sources }
    end
  end
  return outputs
end

-- Counts the characters with recipes, leaving out one kept only because it can disenchant.
---@return {characterCount: number, recipeCount: number}
function ns.RecipeBook.GetStatus()
  local recipeCount = 0
  for _, recipes in pairs(recipesByOutput) do
    recipeCount = recipeCount + #recipes
  end

  return {
    characterCount = #ns.RecipeBook.GetCharacterNames(),
    recipeCount = recipeCount,
  }
end
