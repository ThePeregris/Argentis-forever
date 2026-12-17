-- [[ Argentis |cff32CD32CORE|r ]]
-- Author:  ThePeregris
-- Version: 1.12 (+ /agattack - slash command pra StartAttack, uso em macros do jogador)
-- Target:  Turtle WoW (1.12 / LUA 5.0)

Argentis = Argentis or {}
Argentis.Core = {}
Argentis.UI = {}

local Core = Argentis.Core
local UI = Argentis.UI

Core.IsAttacking = false
Core.Debug = false

-- ==========================================
-- [1] EVENT HANDLER & INIT
-- ==========================================
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_ENTER_COMBAT")
eventFrame:RegisterEvent("PLAYER_LEAVE_COMBAT")

eventFrame:SetScript("OnEvent", function()
    if event == "PLAYER_ENTERING_WORLD" then
        if not ArgentisCoreDB then
            ArgentisCoreDB = { Debug = false }
        end
        Core.Debug = ArgentisCoreDB.Debug
        DEFAULT_CHAT_FRAME:AddMessage("|cff32CD32[Argentis Core]|r v1.12 Loaded.")
        DEFAULT_CHAT_FRAME:AddMessage("|cff32CD32[Argentis Core]|r Configuração: |cffffffff/agcore|r")

    elseif event == "PLAYER_ENTER_COMBAT" then
        Core.IsAttacking = true

    elseif event == "PLAYER_LEAVE_COMBAT" then
        Core.IsAttacking = false
    end
end)

-- ==========================================
-- [2] AUTO ATTACK (SEM TOGGLE)
-- ==========================================
-- Nunca chama AttackTarget() se já estivermos atacando.
-- Estado vem só dos eventos PLAYER_ENTER_COMBAT / PLAYER_LEAVE_COMBAT.
function Core.StartAttack()
    if Core.IsAttacking then return end
    if not UnitExists("target") or UnitIsDead("target") then return end

    AttackTarget()
    Core.IsAttacking = true
end

-- Expõe StartAttack como slash command, pro jogador usar em macros próprias
-- (ex: junto com /cast Moonfire), já que o vanilla 1.12 não tem um
-- "/startattack" nativo sem toggle.
SLASH_AGATTACK1 = "/agattack"
SlashCmdList["AGATTACK"] = function()
    Core.StartAttack()
end

-- ==========================================
-- [3] ESTADO COMPARTILHADO (POLLING SOB DEMANDA)
-- ==========================================
-- Sem UNIT_AURA em 1.12: nada aqui é cacheado por evento.
-- Cada módulo chama essas funções quando precisa do dado atual.

function Core.GetHealthPct(unit)
    unit = unit or "player"
    local hp, hpMax = UnitHealth(unit), UnitHealthMax(unit)
    if not hpMax or hpMax == 0 then return 0 end
    return (hp / hpMax) * 100
end

function Core.GetManaPct(unit)
    unit = unit or "player"
    local mana, manaMax = UnitMana(unit), UnitManaMax(unit)
    if not manaMax or manaMax == 0 then return 0 end
    return (mana / manaMax) * 100
end

-- textureFragment = pedaço do caminho da textura do buff/debuff (não tem
-- API de nome direto em 1.12; UnitBuff/UnitDebuff retornam a textura).
function Core.HasBuff(unit, textureFragment)
    local i = 1
    while true do
        local texture = UnitBuff(unit, i)
        if not texture then break end
        if string.find(texture, textureFragment) then return true end
        i = i + 1
    end
    return false
end

function Core.HasDebuff(unit, textureFragment)
    local i = 1
    while true do
        local texture = UnitDebuff(unit, i)
        if not texture then break end
        if string.find(texture, textureFragment) then return true end
        i = i + 1
    end
    return false
end

-- Retorna a contagem de stacks de um debuff (ex: Sunder Armor, Faerie Fire).
-- UnitDebuff retorna (texture, count, debuffType) no vanilla — count é a
-- contagem de stacks, ou nil se o debuff não for stackável.
function Core.GetDebuffStacks(unit, textureFragment)
    local i = 1
    while true do
        local texture, count = UnitDebuff(unit, i)
        if not texture then break end
        if string.find(texture, textureFragment) then
            return count or 1
        end
        i = i + 1
    end
    return 0
end

-- Detecta debuff pelo TIPO (Poison/Disease/Magic/Curse), não pela textura.
-- Genérico pra qualquer classe com dispel (Paladin: Poison/Disease,
-- Priest: Magic/Disease, Druid: Poison/Curse, Mage: Curse).
function Core.HasDebuffOfType(unit, debuffType)
    local i = 1
    while true do
        local texture, count, dtype = UnitDebuff(unit, i)
        if not texture then break end
        if dtype == debuffType then return true end
        i = i + 1
    end
    return false
end

-- Busca o índice do spell no spellbook pelo nome (não existe ID estável em 1.12).
function Core.FindSpellId(spellName)
    local i = 1
    while true do
        local name = GetSpellName(i, BOOKTYPE_SPELL)
        if not name then break end
        if name == spellName then return i end
        i = i + 1
    end
    return nil
end

-- Pronto pra uso: fora de cooldown, usável, mana/rage suficiente.
function Core.Ready(spellName)
    local id = Core.FindSpellId(spellName)
    if not id then return false end

    local start = GetSpellCooldown(id, BOOKTYPE_SPELL)
    local isUsable, notEnoughMana = true, false
    if IsUsableSpell then
        isUsable, notEnoughMana = IsUsableSpell(id, BOOKTYPE_SPELL)
    end
    if isUsable and not notEnoughMana and start == 0 then return true end
    return false
end

-- Scanner de tooltip pra descobrir o nome de um spell num slot de actionbar.
-- Genérico: qualquer módulo de classe usa pra montar cache anti-toggle.
CreateFrame("GameTooltip", "Argentis_TooltipScanner", nil, "GameTooltipTemplate")
Argentis_TooltipScanner:SetOwner(WorldFrame, "ANCHOR_NONE")

function Core.GetActionName(slot)
    if not HasAction(slot) then return nil end
    Argentis_TooltipScanner:SetAction(slot)
    return Argentis_TooltipScannerTextLeft1:GetText()
end

-- ==========================================
-- [4] UI FRAMEWORK — PAINEL TABULADO REUTILIZÁVEL
-- ==========================================
-- tabDefs = { { title = "Geral", build = function(content, db) ... end }, ... }
-- db = tabela persistente (SavedVariable) repassada pro build de cada aba.
-- Cada módulo (Medic, etc.) chama isso pra montar seu próprio painel.
function UI.CreatePanel(panelTitle, db, tabDefs)
    local panel = CreateFrame("Frame", nil, UIParent)
    panel:SetWidth(420)
    panel:SetHeight(360)
    panel:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    panel:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 }
    })
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", function() this:StartMoving() end)
    panel:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
    panel:Hide()

    local closeBtn = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -4)

    local titleText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleText:SetPoint("TOP", panel, "TOP", 0, -16)
    titleText:SetText(panelTitle)

    panel.tabs = {}
    panel.contents = {}

    local lastTabButton = nil
    local tabCount = table.getn(tabDefs)

    for idx = 1, tabCount do
        local def = tabDefs[idx]

        local content = CreateFrame("Frame", nil, panel)
        content:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -50)
        content:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 16)
        content:Hide()
        panel.contents[idx] = content

        if def.build then
            def.build(content, db)
        end

        local tabBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        tabBtn:SetWidth(90)
        tabBtn:SetHeight(22)
        tabBtn:SetText(def.title)
        if lastTabButton then
            tabBtn:SetPoint("LEFT", lastTabButton, "RIGHT", 4, 0)
        else
            tabBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -40)
        end
        lastTabButton = tabBtn

        tabBtn.tabIndex = idx
        tabBtn:SetScript("OnClick", function()
            UI.SelectTab(panel, this.tabIndex)
        end)
        panel.tabs[idx] = tabBtn
    end

    UI.SelectTab(panel, 1)
    return panel
end

function UI.SelectTab(panel, index)
    local total = table.getn(panel.contents)
    for i = 1, total do
        if i == index then
            panel.contents[i]:Show()
        else
            panel.contents[i]:Hide()
        end
    end
end

function UI.TogglePanel(panel)
    if panel:IsShown() then
        panel:Hide()
    else
        panel:Show()
    end
end

-- Helper de checkbox reutilizável. name precisa ser único global (template
-- UICheckButtonTemplate referencia $parentText internamente).
function UI.CreateToggle(parent, name, label, x, y, getValue, setValue)
    local check = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
    check:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    getglobal(name.."Text"):SetText(label)
    check:SetChecked(getValue())
    check:SetScript("OnClick", function()
        setValue(this:GetChecked() == 1)
    end)
    return check
end

-- Slider numérico reutilizável (ex: thresholds de Rage/HP%).
-- name precisa ser único global (OptionsSliderTemplate referencia
-- $parentLow, $parentHigh, $parentText internamente).
-- defaultValue (opcional): se informado, mostra tooltip no hover com o
-- valor padrão recomendado.
function UI.CreateSlider(parent, name, label, x, y, min, max, step, getValue, setValue, defaultValue)
    local slider = CreateFrame("Slider", name, parent, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    slider:SetWidth(180)
    slider:SetHeight(16)
    slider:SetMinMaxValues(min, max)
    slider:SetValueStep(step)
    slider:SetOrientation("HORIZONTAL")

    getglobal(name.."Low"):SetText(tostring(min))
    getglobal(name.."High"):SetText(tostring(max))

    local initial = getValue()
    getglobal(name.."Text"):SetText(label .. ": " .. tostring(initial))
    slider:SetValue(initial)

    slider:SetScript("OnValueChanged", function()
        local val = this:GetValue()
        setValue(val)
        getglobal(name.."Text"):SetText(label .. ": " .. tostring(val))
    end)

    if defaultValue then
        slider:SetScript("OnEnter", function()
            GameTooltip:SetOwner(this, "ANCHOR_TOP")
            GameTooltip:SetText(label)
            GameTooltip:AddLine("Padrão recomendado: " .. tostring(defaultValue), 1, 1, 1)
            GameTooltip:Show()
        end)
        slider:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end

    return slider
end

-- Alerta persistente: diferente do UIErrorsFrame (que some sozinho depois
-- de alguns segundos), esse frame fica visível enquanto o módulo chamador
-- mantiver :Show() e some quando chamar :Hide() — sem timer embutido.
-- Uso: local alert = UI.CreatePersistentAlert("texto", xOffset, yOffset)
--      alert:Show() / alert:Hide() conforme a condição.
function UI.CreatePersistentAlert(text, x, y)
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetWidth(340)
    frame:SetHeight(24)
    frame:SetPoint("TOP", UIParent, "TOP", x, y)
    frame:Hide()

    local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetAllPoints(frame)
    fs:SetText(text)

    return frame
end

-- Botão que cicla entre um conjunto fixo de opções (ex: seleção de seal,
-- blessing) — clique avança pra próxima opção da lista, volta ao início
-- no fim. Útil quando não é um valor numérico (slider) nem booleano
-- (toggle), e sim uma escolha entre strings.
function UI.CreateCycleButton(parent, name, label, x, y, options, getValue, setValue)
    local btn = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
    btn:SetWidth(220)
    btn:SetHeight(22)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)

    local function Refresh()
        btn:SetText(label .. ": " .. tostring(getValue()))
    end

    btn:SetScript("OnClick", function()
        local current = getValue()
        local idx = 1
        for i = 1, table.getn(options) do
            if options[i] == current then idx = i; break end
        end
        idx = idx + 1
        if idx > table.getn(options) then idx = 1 end
        setValue(options[idx])
        Refresh()
    end)

    Refresh()
    return btn
end

-- ==========================================
-- [5] PAINEL PRÓPRIO DO CORE (/agcore)
-- ==========================================
local corePanel = nil

local function BuildGeneralTab(content, db)
    local debugCheck = CreateFrame("CheckButton", "ArgentisCore_DebugCheck", content, "UICheckButtonTemplate")
    debugCheck:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -4)
    getglobal("ArgentisCore_DebugCheckText"):SetText("Debug Mode")
    debugCheck:SetChecked(db.Debug)
    debugCheck:SetScript("OnClick", function()
        db.Debug = (this:GetChecked() == 1)
        Core.Debug = db.Debug
    end)

    -- ==========================================
    -- MÓDULOS ARGENTIS INSTALADOS / ATIVOS
    -- ==========================================
    -- Usa API nativa de AddOns do client (GetNumAddOns/GetAddOnInfo/IsAddOnLoaded).
    -- Guardado com checagem defensiva: se a API não existir nesse client,
    -- a seção só não é preenchida, sem quebrar o painel.
    local header = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -34)
    header:SetText("Módulos Argentis:")

    if GetNumAddOns and GetAddOnInfo and IsAddOnLoaded then
        local total = GetNumAddOns()
        local yOffset = -50
        local found = false

        for i = 1, total do
            local name, title = GetAddOnInfo(i)
            if name and string.find(name, "^Argentis") then
                found = true
                local loaded = IsAddOnLoaded(i)
                local statusText = "|cffff0000Inativo|r"
                if loaded then statusText = "|cff00ff00Ativo|r" end

                local line = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                line:SetPoint("TOPLEFT", content, "TOPLEFT", 8, yOffset)
                line:SetText((title or name) .. "  " .. statusText)
                yOffset = yOffset - 14

                local cmd = Core.ModuleCommands[name]
                if cmd then
                    local cmdLine = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                    cmdLine:SetPoint("TOPLEFT", content, "TOPLEFT", 14, yOffset)
                    cmdLine:SetText("Comando para config: |cffffffff" .. cmd .. "|r")
                    yOffset = yOffset - 14
                end

                yOffset = yOffset - 6
            end
        end

        if not found then
            local none = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            none:SetPoint("TOPLEFT", content, "TOPLEFT", 8, yOffset)
            none:SetText("Nenhum outro módulo encontrado.")
        end
    else
        local warn = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        warn:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -50)
        warn:SetText("(API de AddOns indisponível neste client)")
    end
end

SLASH_AGCORE1 = "/agcore"
SlashCmdList["AGCORE"] = function()
    if not corePanel then
        corePanel = UI.CreatePanel("Argentis Core", ArgentisCoreDB, {
            { title = "Geral", build = BuildGeneralTab }
        })
    end
    UI.TogglePanel(corePanel)
end

-- ==========================================
-- [6] DISPATCHER CENTRAL "/ag <modulo>"
-- ==========================================
-- Módulos chamam Core.RegisterPanelCommand("nome", funcaoQueAbrePainel)
-- em vez de criarem seu próprio SLASH_AG1 = "/ag" — evita que o último
-- módulo carregado sobrescreva o handler dos anteriores.
Core.PanelCommands = {}
Core.ModuleCommands = {}

function Core.RegisterPanelCommand(keyword, toggleFunc)
    Core.PanelCommands[string.lower(keyword)] = toggleFunc
end

-- addonName = nome exato da pasta/addon (o mesmo retornado por GetAddOnInfo)
-- commandText = texto exibido no painel do Core (ex: "/ag medic", "/agcore")
function Core.RegisterModuleCommand(addonName, commandText)
    Core.ModuleCommands[addonName] = commandText
end

Core.RegisterModuleCommand("ArgentisCore", "/agcore")

-- Preenche recursivamente campos ausentes de 'target' com os valores de
-- 'defaults', SEM sobrescrever o que já existe. Todo módulo deve chamar
-- isso na inicialização em vez de só "if not DB then DB = {...} end" —
-- senão campos novos adicionados em versões futuras nunca aparecem pra
-- quem já tem uma SavedVariable salva de uma versão anterior.
function Core.ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then target[k] = {} end
            Core.ApplyDefaults(target[k], v)
        else
            if target[k] == nil then target[k] = v end
        end
    end
end

SLASH_AG1 = "/ag"
SlashCmdList["AG"] = function(msg)
    msg = string.lower(msg)
    local handler = Core.PanelCommands[msg]
    if handler then
        handler()
        return
    end

    DEFAULT_CHAT_FRAME:AddMessage("|cff32CD32[Argentis]|r Uso: /ag <modulo>")
    for key in pairs(Core.PanelCommands) do
        DEFAULT_CHAT_FRAME:AddMessage("  /ag " .. key)
    end
end
