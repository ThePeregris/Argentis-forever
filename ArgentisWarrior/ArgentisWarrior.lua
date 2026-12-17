-- [[ Argentis |cff32CD32Warrior|r ]]
-- Author:  ThePeregris
-- Version: 2.0 (WoW:Forever - Reescrita: 1 aba Geral + 3 abas Shortcut)
-- Target:  WoW:Forever (1.12 / LUA 5.0)
-- Requires: Argentis Core v2.0+

Argentis = Argentis or {}
Argentis.Warrior = {}

local Warrior = Argentis.Warrior
local Core = Argentis.Core
local UI = Argentis.UI

-- ==========================================
-- [0] HELPERS DE STANCE / EQUIPAMENTO
-- ==========================================
local WarriorSets = { TwoHand = "TH", DualWield = "DW", Shield = "WS" }

local function Warrior_GetStance()
    for i = 1, 3 do
        local _, _, active = GetShapeshiftFormInfo(i)
        if active then return i end
    end
    return 1
end

local function Warrior_HasOffHand()
    return GetInventoryItemLink("player", 17) ~= nil
end

local function Warrior_HasShield()
    local link = GetInventoryItemLink("player", 17)
    if link and string.find(link, "Shield") then return true end
    return false
end

local function Warrior_Equip(mode)
    if not ArgentisWarDB.UseItemRack then return end

    local EquipFunc = nil
    if ItemRack and type(ItemRack.EquipSet) == "function" then
        EquipFunc = ItemRack.EquipSet
    elseif type(ItemRack_EquipSet) == "function" then
        EquipFunc = ItemRack_EquipSet
    end
    if not EquipFunc then return end

    if mode == "TH" then EquipFunc(WarriorSets.TwoHand)
    elseif mode == "DW" then EquipFunc(WarriorSets.DualWield)
    elseif mode == "WS" then EquipFunc(WarriorSets.Shield)
    end
end

-- ==========================================
-- [1] CACHE ANTI-TOGGLE (Heroic Strike / Cleave)
-- ==========================================
local WarriorSlotCache = { ["Heroic Strike"] = false, ["Cleave"] = false }

local function Warrior_RescanSlots()
    for k in pairs(WarriorSlotCache) do WarriorSlotCache[k] = false end

    for i = 1, 120 do
        if HasAction(i) then
            local texture = GetActionTexture(i)
            if texture then
                if string.find(texture, "Ability_Warrior_Cleave") or
                   string.find(texture, "Ability_Rogue_Ambush") or
                   string.find(texture, "Ability_MeleeDamage") then

                    local name = Core.GetActionName(i)
                    if name and WarriorSlotCache[name] ~= nil then
                        WarriorSlotCache[name] = i
                    end
                end
            end
        end
    end
end

local function Warrior_Cast(spellName)
    local slot = WarriorSlotCache[spellName]
    if slot and IsCurrentAction(slot) then return end
    CastSpellByName(spellName)
end

-- ==========================================
-- [2] SWING TIMER & DODGE TRACKING
-- ==========================================
local SwingData = { MainStart = 0 }
local LastDodge = 0
local LastSlamTime = 0

local combatFrame = CreateFrame("Frame")
combatFrame:RegisterEvent("CHAT_MSG_COMBAT_SELF_HITS")
combatFrame:RegisterEvent("CHAT_MSG_COMBAT_SELF_MISSES")
combatFrame:RegisterEvent("SPELLCAST_STOP")
combatFrame:SetScript("OnEvent", function()
    if event == "CHAT_MSG_COMBAT_SELF_HITS" then
        SwingData.MainStart = GetTime()

    elseif event == "CHAT_MSG_COMBAT_SELF_MISSES" then
        SwingData.MainStart = GetTime()
        if arg1 and string.find(arg1, "dodges") then
            LastDodge = GetTime()
        end

    elseif event == "SPELLCAST_STOP" then
        if arg1 and arg1 == "Slam" then SwingData.MainStart = GetTime() end
    end
end)

-- ==========================================
-- [2.1] ALERTA PERSISTENTE - SUNDER 4/5 STACKS
-- ==========================================
local SunderAlert = CreateFrame("Frame", "ArgentisWarrior_SunderAlert", UIParent)
SunderAlert:SetWidth(320)
SunderAlert:SetHeight(24)
SunderAlert:SetPoint("TOP", UIParent, "TOP", 0, -150)
SunderAlert:Hide()

local SunderAlertText = SunderAlert:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
SunderAlertText:SetAllPoints(SunderAlert)
SunderAlertText:SetText("|cffffcc00Sunder 4/5 - considere trocar de rotação!|r")

-- ==========================================
-- [3] TANK (Shortcut 1)
-- ==========================================
function Warrior.Tank()
    local db = ArgentisWarDB
    if not db.Enabled or not db.Tank.Enabled then return end

    Core.StartAttack()
    UIErrorsFrame:Clear()

    local skipEquip = IsAltKeyDown()

    local stance = Warrior_GetStance()
    local rage = UnitMana("player")
    local timeNow = GetTime()
    local inCombat = UnitAffectingCombat("player")

    if not inCombat and not CheckInteractDistance("target", 3) and Core.Ready("Charge") then
        if stance ~= 1 then
            Warrior_Cast("Battle Stance")
            if not skipEquip then Warrior_Equip("WS") end
            return
        else
            Warrior_Cast("Charge")
        end
    end

    if inCombat and IsControlKeyDown() and not CheckInteractDistance("target", 3) then
        if stance ~= 3 then Warrior_Cast("Berserker Stance") else Warrior_Cast("Intercept") end
        return
    end

    if (timeNow - LastDodge) < 4 and Core.Ready("Overpower") and rage >= 5 and rage < 30 then
        if stance == 2 then Warrior_Cast("Battle Stance"); return end
        if stance == 1 then Warrior_Cast("Overpower"); return end
    end

    if stance ~= 2 then
        Warrior_Cast("Defensive Stance")
        if not skipEquip then Warrior_Equip("WS") end
        return
    end
    if db.UseItemRack and not skipEquip and not Warrior_HasShield() then Warrior_Equip("WS") end

    if inCombat and Core.Ready("Bloodrage") then Warrior_Cast("Bloodrage") end
    if rage > db.Tank.HSThreshold then Warrior_Cast("Heroic Strike") end

    if db.Tank.AutoTaunt and UnitExists("targettarget") and not UnitIsUnit("targettarget", "player") then
        Warrior_Cast("Taunt")
    end

    if Core.Ready("Shield Slam") then Warrior_Cast("Shield Slam") end
    Warrior_Cast("Revenge")

    if Core.Ready("Concussion Blow") then Warrior_Cast("Concussion Blow") end
    if Core.Ready("Victory Rush") then Warrior_Cast("Victory Rush") end

    if not Core.HasBuff("player", "Ability_Defend") and rage >= 10 then
        Warrior_Cast("Shield Block")
    end

    if not Core.HasDebuff("target", "Ability_Warrior_WarCry") and rage >= 10 then
        Warrior_Cast("Demoralizing Shout")
    end

    if not Core.HasBuff("player", "BattleShout") and rage >= 10 then
        Warrior_Cast("Battle Shout")
    end

    local sunderStacks = Core.GetDebuffStacks("target", "Ability_Warrior_Sunder")
    if rage >= 15 and sunderStacks < 5 then Warrior_Cast("Sunder Armor") end

    if sunderStacks == 4 then
        SunderAlert:Show()
    else
        SunderAlert:Hide()
    end
end

-- ==========================================
-- [4] ARMS (Shortcut 2)
-- ==========================================
function Warrior.Arms()
    local db = ArgentisWarDB
    if not db.Enabled or not db.Arms.Enabled then return end

    SunderAlert:Hide()
    Core.StartAttack()
    UIErrorsFrame:Clear()

    local stance = Warrior_GetStance()
    local thp = Core.GetHealthPct("target")
    local rage = UnitMana("player")
    local inCombat = UnitAffectingCombat("player")

    if not inCombat and not CheckInteractDistance("target", 3) and Core.Ready("Charge") then
        if stance ~= 1 then
            Warrior_Cast("Battle Stance"); Warrior_Equip("TH"); return
        else
            Warrior_Cast("Charge")
        end
    end

    if inCombat and IsControlKeyDown() and not CheckInteractDistance("target", 3) then
        if stance ~= 3 then Warrior_Cast("Berserker Stance") else Warrior_Cast("Intercept") end
        return
    end

    if thp > 0 and thp <= db.Arms.ExecuteThreshold then
        if stance == 2 then
            Warrior_Cast("Battle Stance"); Warrior_Equip("TH")
        else
            Warrior_Cast("Execute")
        end
        return
    end

    if stance ~= 1 then Warrior_Cast("Battle Stance"); Warrior_Equip("TH"); return end
    if db.UseItemRack and Warrior_HasOffHand() then Warrior_Equip("TH") end

    if rage < 30 and inCombat and Core.Ready("Bloodrage") then Warrior_Cast("Bloodrage") end
    if Core.Ready("Victory Rush") then Warrior_Cast("Victory Rush") end

    Warrior_Cast("Overpower")

    if Core.Ready("Mortal Strike") then Warrior_Cast("Mortal Strike")
    elseif Core.Ready("Bloodthirst") then Warrior_Cast("Bloodthirst") end

    if db.Arms.AutoRend then
        local hasRend = Core.HasDebuff("target", "Ability_Gouge")
        if not hasRend and thp > db.Arms.ExecuteThreshold then Warrior_Cast("Rend") end
    end

    if Core.Ready("Master Strike") then Warrior_Cast("Master Strike") end

    local slam_thresh = db.Arms.SlamThreshold
    local hs_thresh = db.Arms.HSThreshold

    local timeNow = GetTime()
    if (timeNow - LastSlamTime) > 3.0 then
        if SwingData.MainStart and SwingData.MainStart > 0 then
            local swing = timeNow - SwingData.MainStart
            if rage > slam_thresh and swing < 1.0 then
                Warrior_Cast("Slam"); LastSlamTime = timeNow
            end
        elseif rage > (slam_thresh + 10) then
            Warrior_Cast("Slam"); LastSlamTime = timeNow
        end
    end

    if rage > hs_thresh then Warrior_Cast("Heroic Strike") end

    if not Core.HasBuff("player", "BattleShout") then Warrior_Cast("Battle Shout") end
end

-- ==========================================
-- [5] FURY (Shortcut 3)
-- ==========================================
function Warrior.Fury()
    local db = ArgentisWarDB
    if not db.Enabled or not db.Fury.Enabled then return end

    SunderAlert:Hide()
    Core.StartAttack()
    UIErrorsFrame:Clear()

    local stance = Warrior_GetStance()
    local rage = UnitMana("player")
    local inCombat = UnitAffectingCombat("player")

    if not inCombat and not CheckInteractDistance("target", 3) and Core.Ready("Charge") then
        if stance ~= 1 then
            Warrior_Cast("Battle Stance"); Warrior_Equip("TH"); return
        else
            Warrior_Cast("Charge")
        end
    end

    if inCombat and IsControlKeyDown() and not CheckInteractDistance("target", 3) then
        if stance ~= 3 then Warrior_Cast("Berserker Stance") else Warrior_Cast("Intercept") end
        return
    end

    if stance ~= 3 then Warrior_Cast("Berserker Stance"); Warrior_Equip("DW"); return end

    if db.UseItemRack and (Warrior_HasShield() or not Warrior_HasOffHand()) then
        Warrior_Equip("DW")
    end

    if inCombat and Core.Ready("Bloodrage") then Warrior_Cast("Bloodrage") end
    if inCombat and Core.Ready("Berserker Rage") then Warrior_Cast("Berserker Rage") end
    if Core.Ready("Victory Rush") then Warrior_Cast("Victory Rush") end

    local thp = Core.GetHealthPct("target")
    if thp > 0 and thp <= db.Fury.ExecuteThreshold then Warrior_Cast("Execute"); return end

    if Core.Ready("Bloodthirst") then Warrior_Cast("Bloodthirst")
    elseif Core.Ready("Mortal Strike") then Warrior_Cast("Mortal Strike") end

    if Core.Ready("Master Strike") then Warrior_Cast("Master Strike") end

    if db.Fury.AutoWhirlwind and Core.Ready("Whirlwind") then Warrior_Cast("Whirlwind") end

    if rage > db.Fury.HSThreshold then Warrior_Cast("Heroic Strike") end

    if not Core.HasBuff("player", "BattleShout") then Warrior_Cast("Battle Shout") end
end

-- ==========================================
-- [6] CROWD CONTROL (ALT) + WRAPPERS
-- ==========================================
local function Warrior_Crowd()
    Core.StartAttack()
    local stance = Warrior_GetStance()
    local rage = UnitMana("player")

    if stance == 1 then
        Warrior_Cast("Sweeping Strikes"); Warrior_Cast("Thunder Clap")
        Warrior_Cast("Berserker Stance"); Warrior_Equip("TH")
        return
    end
    if stance == 3 then
        Warrior_Cast("Whirlwind")
        if rage >= 20 then Warrior_Cast("Cleave") end
        return
    end
    if stance == 2 then Warrior_Cast("Battle Stance"); Warrior_Equip("TH") end
end

local function Warrior_ArmsWrapper()
    if IsAltKeyDown() then Warrior_Crowd() else Warrior.Arms() end
end

local function Warrior_FuryWrapper()
    if IsAltKeyDown() then Warrior_Crowd() else Warrior.Fury() end
end

SLASH_AGWART1 = "/agwar1"; SlashCmdList["AGWART"] = Warrior.Tank
SLASH_AGWARA1 = "/agwar2"; SlashCmdList["AGWARA"] = Warrior_ArmsWrapper
SLASH_AGWARF1 = "/agwar3"; SlashCmdList["AGWARF"] = Warrior_FuryWrapper

-- ==========================================
-- [7] PAINEL DE CONFIGURAÇÃO ("/ag warrior")
-- ==========================================
-- Estrutura: 1 aba Geral + 3 abas Shortcut (Tank, Arms, Fury)

local function BuildGeneralTab(content, db)
    UI.CreateToggle(content, "ArgentisWarrior_EnabledCheck", "Módulo Ativo", 4, -4,
        function() return db.Enabled end,
        function(v) db.Enabled = v end)

    UI.CreateToggle(content, "ArgentisWarrior_ItemRackCheck", "Usar ItemRack", 4, -28,
        function() return db.UseItemRack end,
        function(v) db.UseItemRack = v end)

    local rackInfo = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rackInfo:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -50)
    rackInfo:SetWidth(380)
    rackInfo:SetJustifyH("LEFT")
    rackInfo:SetText(
        "Os sets no ItemRack precisam ter esses nomes exatos:\n" ..
        "|cffffffffTH|r = Two-Hand (Battle Stance)\n" ..
        "|cffffffffDW|r = Dual Wield (Berserker Stance)\n" ..
        "|cffffffffWS|r = Weapon + Shield (Defensive Stance)"
    )

    local info = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -122)
    info:SetWidth(380)
    info:SetJustifyH("LEFT")
    info:SetText(
        "|cffffcc00Shortcut 1 - Tank|r\nComando (macro): |cffffffff/agwar1|r\n\n" ..
        "|cffffcc00Shortcut 2 - Arms|r\nComando (macro): |cffffffff/agwar2|r (ALT = AoE)\n\n" ..
        "|cffffcc00Shortcut 3 - Fury|r\nComando (macro): |cffffffff/agwar3|r (ALT = AoE)\n\n" ..
        "CTRL em combate fora de alcance = Intercept tático (qualquer stance)."
    )
end

local function BuildShortcut1Tab(content, db)
    -- Shortcut 1: Tank
    UI.CreateToggle(content, "ArgentisWarrior_TankEnabledCheck", "Ativo", 4, -4,
        function() return db.Tank.Enabled end,
        function(v) db.Tank.Enabled = v end)

    UI.CreateToggle(content, "ArgentisWarrior_TankTauntCheck", "Taunt Automático (perda de aggro)", 4, -28,
        function() return db.Tank.AutoTaunt end,
        function(v) db.Tank.AutoTaunt = v end)

    UI.CreateSlider(content, "ArgentisWarrior_TankHSSlider", "Rage mín. - Heroic Strike", 4, -70,
        0, 100, 1,
        function() return db.Tank.HSThreshold end,
        function(v) db.Tank.HSThreshold = v end,
        55)

    local rotation = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rotation:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -100)
    rotation:SetWidth(380)
    rotation:SetJustifyH("LEFT")
    rotation:SetText(
        "|cffffcc00Prioridade da Rotação (Tank)|r\n" ..
        "Charge (gap closer) > Intercept tático (CTRL) > Overpower " ..
        "(após dodge) > Defensive Stance > Shield Slam > Revenge > " ..
        "Demoralizing Shout > Sunder Armor > Heroic Strike (dump de Rage).\n\n" ..
        "ALT = Pula troca de equipamento ItemRack (opener).\n" ..
        "Alerta persistente: Sunder 4/5 stacks."
    )
end

local function BuildShortcut2Tab(content, db)
    -- Shortcut 2: Arms
    UI.CreateToggle(content, "ArgentisWarrior_ArmsEnabledCheck", "Ativo", 4, -4,
        function() return db.Arms.Enabled end,
        function(v) db.Arms.Enabled = v end)

    UI.CreateToggle(content, "ArgentisWarrior_ArmsRendCheck", "Aplicar Rend Automático", 4, -28,
        function() return db.Arms.AutoRend end,
        function(v) db.Arms.AutoRend = v end)

    UI.CreateSlider(content, "ArgentisWarrior_ArmsHSSlider", "Rage mín. - Heroic Strike", 4, -70,
        0, 100, 1,
        function() return db.Arms.HSThreshold end,
        function(v) db.Arms.HSThreshold = v end,
        60)

    UI.CreateSlider(content, "ArgentisWarrior_ArmsSlamSlider", "Rage mín. - Slam", 4, -112,
        0, 100, 1,
        function() return db.Arms.SlamThreshold end,
        function(v) db.Arms.SlamThreshold = v end,
        15)

    UI.CreateSlider(content, "ArgentisWarrior_ArmsExecuteSlider", "HP% Alvo - Execute", 4, -154,
        1, 100, 1,
        function() return db.Arms.ExecuteThreshold end,
        function(v) db.Arms.ExecuteThreshold = v end,
        20)

    local rotation = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rotation:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -184)
    rotation:SetWidth(380)
    rotation:SetJustifyH("LEFT")
    rotation:SetText(
        "|cffffcc00Prioridade da Rotação (Arms)|r\n" ..
        "Charge > Intercept tático (CTRL) > Execute (abaixo do HP% alvo) > " ..
        "Overpower > Mortal Strike/Bloodthirst > Rend > Slam/Heroic Strike " ..
        "(dump por Rage, timing pelo Swing Timer) > Battle Shout.\n\n" ..
        "ALT = AoE (Sweeping Strikes + Thunder Clap)."
    )
end

local function BuildShortcut3Tab(content, db)
    -- Shortcut 3: Fury
    UI.CreateToggle(content, "ArgentisWarrior_FuryEnabledCheck", "Ativo", 4, -4,
        function() return db.Fury.Enabled end,
        function(v) db.Fury.Enabled = v end)

    UI.CreateToggle(content, "ArgentisWarrior_FuryWhirlwindCheck", "Usar Whirlwind Automático", 4, -28,
        function() return db.Fury.AutoWhirlwind end,
        function(v) db.Fury.AutoWhirlwind = v end)

    UI.CreateSlider(content, "ArgentisWarrior_FuryHSSlider", "Rage mín. - Heroic Strike", 4, -70,
        0, 100, 1,
        function() return db.Fury.HSThreshold end,
        function(v) db.Fury.HSThreshold = v end,
        50)

    UI.CreateSlider(content, "ArgentisWarrior_FuryExecuteSlider", "HP% Alvo - Execute", 4, -112,
        1, 100, 1,
        function() return db.Fury.ExecuteThreshold end,
        function(v) db.Fury.ExecuteThreshold = v end,
        20)

    local rotation = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rotation:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -142)
    rotation:SetWidth(380)
    rotation:SetJustifyH("LEFT")
    rotation:SetText(
        "|cffffcc00Prioridade da Rotação (Fury)|r\n" ..
        "Charge > Intercept tático (CTRL) > Berserker Stance/Dual Wield > " ..
        "Execute (abaixo do HP% alvo) > Bloodthirst/Mortal Strike > " ..
        "Whirlwind > Heroic Strike (dump de Rage) > Battle Shout.\n\n" ..
        "ALT = AoE (Whirlwind + Cleave)."
    )
end

local warriorPanel = nil
local function ToggleWarriorPanel()
    if not warriorPanel then
        warriorPanel = UI.CreatePanel("Argentis Warrior", ArgentisWarDB, {
            { title = "Geral",      build = BuildGeneralTab },
            { title = "Shortcut 1", build = BuildShortcut1Tab },
            { title = "Shortcut 2", build = BuildShortcut2Tab },
            { title = "Shortcut 3", build = BuildShortcut3Tab }
        })
    end
    UI.TogglePanel(warriorPanel)
end

-- ==========================================
-- [8] INIT
-- ==========================================
local loadFrame = CreateFrame("Frame")
loadFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
loadFrame:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
loadFrame:SetScript("OnEvent", function()
    if event == "PLAYER_ENTERING_WORLD" then
        if not ArgentisWarDB then ArgentisWarDB = {} end
        Core.ApplyDefaults(ArgentisWarDB, {
            Enabled = true,
            UseItemRack = false,
            Tank = { Enabled = true, AutoTaunt = true, HSThreshold = 55 },
            Arms = { Enabled = true, AutoRend = true, HSThreshold = 60, SlamThreshold = 15, ExecuteThreshold = 20 },
            Fury = { Enabled = true, AutoWhirlwind = true, HSThreshold = 50, ExecuteThreshold = 20 }
        })

        Core.RegisterPanelCommand("warrior", ToggleWarriorPanel)
        Core.RegisterModuleCommand("ArgentisWarrior", "/ag warrior")

        DEFAULT_CHAT_FRAME:AddMessage("|cff355E3B[Argentis Warrior]|r v2.0 Loaded.")
        DEFAULT_CHAT_FRAME:AddMessage("|cff355E3B[Argentis Warrior]|r Configuração: |cffffffff/ag warrior|r")
    end

    if event == "PLAYER_ENTERING_WORLD" or event == "ACTIONBAR_SLOT_CHANGED" then
        Warrior_RescanSlots()
    end
end)
