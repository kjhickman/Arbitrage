local NewEnvironment = dofile("tests/support/Environment.lua")

describe("RecipeBook", function()
  local environment
  local ns, realm

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    realm = "Test Realm"

    function GetRealmName()
      return realm
    end

    function RegionalUniqueNamesEnabled()
      return false
    end

    function UnitName()
      return "Test Character"
    end

    strlower = string.lower

    ARBITRAGE_RECIPES = {
      __version = 1,
      [realm] = {
        characters = {
          Older = {
            professions = {
              Alchemy = {
                updatedAt = 1,
                recipes = {
                  shared = {
                    recipeKey = "shared",
                    outputItemID = 100,
                    outputQuantity = 2,
                    reagents = { { itemID = 200, quantity = 3 } },
                  },
                },
              },
            },
          },
          Newer = {
            professions = {
              Alchemy = {
                updatedAt = 2,
                recipes = {
                  shared = {
                    recipeKey = "shared",
                    outputItemID = 100,
                    outputQuantity = 5,
                    reagents = { { itemID = 201, quantity = 1 } },
                  },
                  alternative = {
                    recipeKey = "alternative",
                    outputItemID = 100,
                    outputQuantity = 1,
                    reagents = { { itemID = 202, quantity = 1 } },
                  },
                },
              },
            },
          },
        },
      },
    }
    ns = {}
    assert(loadfile("src/Realm.lua"), "loads Realm.lua")("Arbitrage", ns)
    assert(loadfile("src/RecipeBook.lua"), "loads RecipeBook.lua")("Arbitrage", ns)
    assert(loadfile("src/RecipeParser.lua"), "loads RecipeParser.lua")("Arbitrage", ns)
    ns.RecipeBook.Init()
  end)

  local function Unlearned(recipeID, outputItemID, reagentItemID)
    local recipeKey = "recipe:" .. recipeID .. ":" .. outputItemID .. ":" .. reagentItemID .. "x1"
    return recipeKey,
      {
        recipeKey = recipeKey,
        outputItemID = outputItemID,
        outputQuantity = 1,
        reagents = { { itemID = reagentItemID, quantity = 1 } },
      }
  end

  it("finds every recipe that makes an item, learned or not, without crafting unlearned ones", function()
    setfenv(1, environment)
    local characters = ARBITRAGE_RECIPES[realm].characters
    characters.Newer.professions.Alchemy.recipes["recipe:30:300:200x1"] = {
      recipeKey = "recipe:30:300:200x1",
      outputItemID = 300,
      outputQuantity = 1,
      reagents = { { itemID = 200, quantity = 1 } },
    }
    local key, recipe = Unlearned(31, 300, 201)
    characters.Newer.professions.Alchemy.unlearnedRecipes = { [key] = recipe }
    -- Saved before whole unlearned recipes were kept.
    characters.Older.professions.Alchemy.unlearned = { [30] = 300, [40] = 400 }
    ns.RecipeBook.Init()

    assert.are.same({ 30, 31 }, ns.RecipeBook.GetRecipeIDs(300))
    assert.are.same({ 40 }, ns.RecipeBook.GetRecipeIDs(400))
    assert.are.same({}, ns.RecipeBook.GetRecipes(400))
    assert.are.same({}, ns.RecipeBook.GetRecipeIDs(999))
    assert.are.equal(1, #ns.RecipeBook.GetRecipes(300), "never crafts with an unlearned recipe")
  end)

  it("lists items nobody knows a recipe for with who could learn each, from the newest snapshots", function()
    setfenv(1, environment)
    local characters = ARBITRAGE_RECIPES[realm].characters
    local olderKey, olderRecipe = Unlearned(50, 500, 201)
    local newerKey, newerRecipe = Unlearned(50, 500, 201)
    newerRecipe.outputQuantity = 3
    local otherKey, otherRecipe = Unlearned(51, 500, 202)
    -- Somebody knows a recipe for item 100 already, so it's a known craft.
    local knownKey, knownRecipe = Unlearned(52, 100, 203)
    characters.Older.professions.Alchemy.unlearnedRecipes =
      { [olderKey] = olderRecipe, [otherKey] = otherRecipe, [knownKey] = knownRecipe }
    characters.Newer.professions.Alchemy.unlearnedRecipes = { [newerKey] = newerRecipe }
    ns.RecipeBook.Init()

    assert.are.same({
      {
        outputItemID = 500,
        sources = {
          { characterName = "Newer", professionName = "Alchemy", recipeKey = newerKey },
          { characterName = "Older", professionName = "Alchemy", recipeKey = olderKey },
          { characterName = "Older", professionName = "Alchemy", recipeKey = otherKey },
        },
      },
    }, ns.RecipeBook.GetLearnableOutputs())
    local byKey = {}
    for _, unlearned in ipairs(ns.RecipeBook.GetUnlearnedRecipes(500)) do
      byKey[unlearned.recipeKey] = unlearned
    end
    assert.are.same({ [newerKey] = newerRecipe, [otherKey] = otherRecipe }, byKey)
    assert.are.same({ knownRecipe }, ns.RecipeBook.GetUnlearnedRecipes(100))
    assert.are.same({}, ns.RecipeBook.GetRecipes(500))
    assert.are.same({ 50, 51 }, ns.RecipeBook.GetRecipeIDs(500))
    assert.are.equal(2, ns.RecipeBook.GetStatus().recipeCount, "counts known recipes only")

    -- Learning a recipe for the item makes it a known craft.
    function time()
      return 3
    end
    local learnedKey, learnedRecipe = Unlearned(53, 500, 204)
    ns.RecipeBook.SaveProfession("Tailoring", { [learnedKey] = learnedRecipe }, 0, {})
    assert.are.same({}, ns.RecipeBook.GetLearnableOutputs())
  end)

  it("resets an invalid persisted root", function()
    setfenv(1, environment)
    ARBITRAGE_RECIPES = "invalid"
    ns.RecipeBook.Init()
    local status = ns.RecipeBook.GetStatus()
    assert(status.characterCount == 0 and status.recipeCount == 0, "resets an invalid persisted root")
  end)

  it("indexes recipes across characters using the newest conflicting snapshot", function()
    setfenv(1, environment)
    local status = ns.RecipeBook.GetStatus()
    local recipes = ns.RecipeBook.GetRecipes(100)
    assert(status.characterCount == 2 and status.recipeCount == 2, "indexes recipes across characters")

    local byKey = {}
    for _, recipe in ipairs(recipes) do
      byKey[recipe.recipeKey] = recipe
    end
    assert(byKey.shared.outputQuantity == 5, "uses the newest conflicting recipe snapshot")
    assert(byKey.alternative.outputQuantity == 1, "keeps alternative recipes")
  end)

  it("enumerates each craftable output once with its recipe sources in deterministic order", function()
    setfenv(1, environment)
    assert.are.same({
      {
        outputItemID = 100,
        sources = {
          { characterName = "Newer", professionName = "Alchemy", recipeKey = "alternative" },
          { characterName = "Newer", professionName = "Alchemy", recipeKey = "shared" },
          { characterName = "Older", professionName = "Alchemy", recipeKey = "shared" },
        },
      },
    }, ns.RecipeBook.GetCraftableOutputs())
    assert.are.same(ns.RecipeBook.GetCraftableOutputs()[1].sources, ns.RecipeBook.GetSources(100))
    assert.are.same({}, ns.RecipeBook.GetSources(200))
  end)

  it("resets a malformed realm and clears its recipe index", function()
    setfenv(1, environment)
    ARBITRAGE_RECIPES[realm] = "invalid"
    ns.RecipeBook.Init()
    local status = ns.RecipeBook.GetStatus()
    assert(status.characterCount == 0 and status.recipeCount == 0, "resets a malformed realm as a unit")
  end)

  it("stores Forever recipes under the ruleset and full character name", function()
    setfenv(1, environment)
    Enum = {
      GameRule = {
        HardcoreRuleset = 1,
        RPRuleset = 2,
        PvPRuleset = 3,
      },
    }
    C_GameRules = {
      IsGameRuleActive = function(rule)
        return rule == Enum.GameRule.RPRuleset
      end,
    }
    function RegionalUniqueNamesEnabled()
      return true
    end
    function UnitNameUnmodified()
      return "Zug", "Zugzwang"
    end
    function time()
      return 123
    end

    ARBITRAGE_RECIPES = nil
    realm = "CAMWOW US2 Realm 4 RP"
    ns.RecipeBook.Init()
    ns.RecipeBook.SaveProfession("Alchemy", {
      potion = {
        recipeKey = "potion",
        outputItemID = 118,
        outputQuantity = 1,
        reagents = { { itemID = 765, quantity = 1 } },
      },
    }, 0)

    realm = "CAMWOW US2 Realm 9 RP"
    function UnitNameUnmodified()
      return "Zug", "Otherclan"
    end
    ns.RecipeBook.Init()
    ns.RecipeBook.SaveProfession("Blacksmithing", {
      mace = {
        recipeKey = "mace",
        outputItemID = 2845,
        outputQuantity = 1,
        reagents = { { itemID = 2840, quantity = 6 } },
      },
    }, 0)

    local status = ns.RecipeBook.GetStatus()
    assert.are.equal(2, status.characterCount)
    assert.are.equal(2, status.recipeCount)
    assert.is_table(ARBITRAGE_RECIPES.Roleplay.characters["Zug Zugzwang"])
    assert.is_table(ARBITRAGE_RECIPES.Roleplay.characters["Zug Otherclan"])
  end)

  it("prunes unlearned professions on one character while keeping another character's shared profession", function()
    setfenv(1, environment)
    ARBITRAGE_RECIPES = {
      __version = 1,
      [realm] = {
        characters = {
          ["Char A"] = {
            professions = {
              Engineering = {
                updatedAt = 2,
                recipes = {
                  shared = {
                    recipeKey = "shared",
                    outputItemID = 4358,
                    outputQuantity = 1,
                    reagents = { { itemID = 4357, quantity = 2 } },
                  },
                  onlyA = {
                    recipeKey = "onlyA",
                    outputItemID = 4360,
                    outputQuantity = 1,
                    reagents = { { itemID = 4357, quantity = 1 } },
                  },
                },
              },
              Mining = {
                updatedAt = 2,
                recipes = {
                  copper = {
                    recipeKey = "copper",
                    outputItemID = 2840,
                    outputQuantity = 1,
                    reagents = { { itemID = 2770, quantity = 1 } },
                  },
                },
              },
            },
          },
          ["Char B"] = {
            professions = {
              Engineering = {
                updatedAt = 1,
                recipes = {
                  shared = {
                    recipeKey = "shared",
                    outputItemID = 4358,
                    outputQuantity = 1,
                    reagents = { { itemID = 4357, quantity = 2 } },
                  },
                },
              },
            },
          },
        },
      },
    }

    function UnitName()
      return "Char A"
    end
    ns.RecipeBook.Init()

    assert.is_true(ns.RecipeBook.PruneProfessions({ Mining = true }))
    assert.is_false(ns.RecipeBook.PruneProfessions({ Mining = true }))
    assert.are.equal(1, #ns.RecipeBook.GetRecipes(4358))
    assert.are.equal(0, #ns.RecipeBook.GetRecipes(4360))
    assert.are.equal(1, #ns.RecipeBook.GetRecipes(2840))

    local byOutput = {}
    for _, output in ipairs(ns.RecipeBook.GetCraftableOutputs()) do
      byOutput[output.outputItemID] = output.sources
    end
    assert.are.equal(1, #byOutput[4358])
    assert.are.equal("Char B", byOutput[4358][1].characterName)

    assert.is_true(ns.RecipeBook.PruneProfessions({}))
    assert.is_nil(ARBITRAGE_RECIPES[realm].characters["Char A"])
    assert.are.equal(1, ns.RecipeBook.GetStatus().characterCount)
    assert.are.equal(1, #ns.RecipeBook.GetRecipes(4358))
  end)

  it("forgets a character case-insensitively without removing other characters", function()
    setfenv(1, environment)
    ARBITRAGE_RECIPES[realm].characters["Zug Zugzwang"] = {
      professions = {
        Engineering = {
          updatedAt = 3,
          recipes = {
            exclusive = {
              recipeKey = "exclusive",
              outputItemID = 4360,
              outputQuantity = 1,
              reagents = { { itemID = 4357, quantity = 1 } },
            },
          },
        },
      },
    }
    ns.RecipeBook.Init()

    assert.are.same({ "Newer", "Older", "Zug Zugzwang" }, ns.RecipeBook.GetCharacterNames())
    assert.is_nil(ns.RecipeBook.ForgetCharacter("Nobody"))
    assert.are.equal("Zug Zugzwang", ns.RecipeBook.ForgetCharacter("zug zugzwang"))
    assert.are.equal(0, #ns.RecipeBook.GetRecipes(4360))
    assert.are.equal(2, #ns.RecipeBook.GetRecipes(100))
    assert.are.same({ "Newer", "Older" }, ns.RecipeBook.GetCharacterNames())
  end)

  it("keeps whether each character can disenchant, even one with no recipes, until it can't", function()
    setfenv(1, environment)
    local characters = ARBITRAGE_RECIPES[realm].characters
    assert.is_false(ns.RecipeBook.HasEnchanter())

    assert.is_true(ns.RecipeBook.SetCanDisenchant(true))
    assert.is_false(ns.RecipeBook.SetCanDisenchant(true), "reports no change")
    assert.is_true(ns.RecipeBook.HasEnchanter())
    assert.is_false(ns.RecipeBook.PruneProfessions({}))
    ns.RecipeBook.Init()
    assert.is_true(ns.RecipeBook.HasEnchanter(), "keeps a character that only disenchants, between sessions")
    assert.are.same({ "Newer", "Older" }, ns.RecipeBook.GetCharacterNames(), "but it crafts nothing")
    assert.are.equal(2, ns.RecipeBook.GetStatus().characterCount)

    assert.is_true(ns.RecipeBook.SetCanDisenchant(false))
    assert.is_false(ns.RecipeBook.HasEnchanter())
    ns.RecipeBook.PruneProfessions({})
    assert.is_nil(characters["Test Character"], "drops the character once it has nothing to keep")

    function UnitName()
      return "Newer"
    end
    ns.RecipeBook.SetCanDisenchant(true)
    ns.RecipeBook.SetCanDisenchant(false)
    assert.is_table(characters.Newer, "keeps a character's recipes when it drops Enchanting")
    ns.RecipeBook.SetCanDisenchant(true)
    ns.RecipeBook.ForgetCharacter("newer")
    assert.is_false(ns.RecipeBook.HasEnchanter(), "forgets it with the character")
  end)

  it("lists each profession once across characters", function()
    setfenv(1, environment)
    ARBITRAGE_RECIPES[realm].characters.Newer.professions.Engineering = { updatedAt = 3, recipes = {} }
    ns.RecipeBook.Init()

    assert.are.same({ "Alchemy", "Engineering" }, ns.RecipeBook.GetProfessionNames())
  end)
end)
