-- reactor.lua
-- Extreme Reactors / CC: Tweaked Auto Controller
-- Für Minecraft 1.21.1
-- Funktionen:
-- - Auto Start/Stop
-- - Ziel-Energy-Puffer
-- - automatische Rod-Steuerung
-- - Notabschaltung bei Hitze / wenig Fuel
--
-- Hinweis:
-- Je nach Version des Reactor-Peripherals können Methodennamen leicht variieren.
-- Dieses Script versucht mehrere Varianten automatisch.

-- =========================
-- KONFIGURATION
-- =========================
local CONFIG = {
    -- Wenn true, wird der Reaktor automatisch über einen Zielpuffer geregelt.
    AUTO_MODE = true,

    -- Energie-Zielbereich in Prozent (0.0 - 1.0)
    -- Unter START_AT wird Reaktor eingeschaltet
    -- Über STOP_AT wird Reaktor ausgeschaltet
    START_AT = 0.35,
    STOP_AT  = 0.85,

    -- Zielbereich für Control Rods
    -- 0   = komplett ausgefahren / maximale Leistung
    -- 100 = komplett eingefahren / minimale Leistung
    MIN_ROD_LEVEL = 0,
    MAX_ROD_LEVEL = 100,

    -- Feineinstellung für Rod-Regelung
    ROD_STEP_UP = 5,     -- Rods weiter rein = weniger Leistung
    ROD_STEP_DOWN = 5,   -- Rods weiter raus = mehr Leistung

    -- Temperatur-Grenzen
    -- Sobald eine davon überschritten wird -> Notabschaltung
    MAX_FUEL_TEMP   = 2000,
    MAX_CASING_TEMP = 800,

    -- Mindest-Fuel-Menge für sicheren Betrieb
    MIN_FUEL_AMOUNT = 10,

    -- Falls automatische Kapazitätserkennung nicht klappt,
    -- kannst du hier manuell den maximalen Energy-Puffer setzen.
    -- nil = automatisch erkennen
    MANUAL_MAX_ENERGY = nil,

    -- Aktualisierungsintervall in Sekunden
    LOOP_DELAY = 2,

    -- Mehr Konsolen-Infos
    DEBUG = true,
}

-- =========================
-- HILFSFUNKTIONEN
-- =========================
local function log(msg)
    print(("[%s] %s"):format(textutils.formatTime(os.time(), true), msg))
end

local function dlog(msg)
    if CONFIG.DEBUG then
        log(msg)
    end
end

local function clamp(value, minVal, maxVal)
    if value < minVal then return minVal end
    if value > maxVal then return maxVal end
    return value
end

local function tryCall(obj, methodNames, ...)
    for _, name in ipairs(methodNames) do
        if type(obj[name]) == "function" then
            local ok, result = pcall(obj[name], ...)
            if ok then
                return true, result, name
            end
        end
    end
    return false, nil, nil
end

local function tryCallMulti(obj, methodNames, ...)
    for _, name in ipairs(methodNames) do
        if type(obj[name]) == "function" then
            local ok, a, b, c, d = pcall(obj[name], ...)
            if ok then
                return true, { a, b, c, d }, name
            end
        end
    end
    return false, nil, nil
end

local function findReactor()
    local names = peripheral.getNames()

    for _, side in ipairs(names) do
        local pType = peripheral.getType(side)
        if pType then
            local lowered = string.lower(pType)
            if lowered:find("reactor") or lowered:find("computerport") or lowered:find("reactorport") then
                local obj = peripheral.wrap(side)
                if obj then
                    return obj, side, pType
                end
            end
        end
    end

    -- Fallback: alle Peripherals testen
    for _, side in ipairs(names) do
        local obj = peripheral.wrap(side)
        if obj then
            local ok = false

            local ok1 = type(obj.getEnergyStored) == "function"
            local ok2 = type(obj.setActive) == "function"
            local ok3 = type(obj.getFuelAmount) == "function"

            if ok1 or ok2 or ok3 then
                ok = true
            end

            if ok then
                return obj, side, peripheral.getType(side) or "unknown"
            end
        end
    end

    return nil, nil, nil
end

-- =========================
-- REAKTOR-WRAPPER
-- =========================
local Reactor = {}
Reactor.__index = Reactor

function Reactor:new(obj)
    return setmetatable({ obj = obj }, self)
end

function Reactor:isActive()
    local ok, result = tryCall(self.obj, {
        "getActive",
        "active",
        "isActive"
    })
    if ok then return result end
    return false
end

function Reactor:setActive(state)
    local ok = tryCall(self.obj, {
        "setActive",
        "setReactorActive"
    }, state)

    return ok
end

function Reactor:getEnergyStored()
    local ok, result = tryCall(self.obj, {
        "getEnergyStored",
        "getEnergyAmount",
        "getStoredEnergy"
    })
    if ok and type(result) == "number" then
        return result
    end
    return 0
end

function Reactor:getMaxEnergyStored()
    if CONFIG.MANUAL_MAX_ENERGY then
        return CONFIG.MANUAL_MAX_ENERGY
    end

    local ok, result = tryCall(self.obj, {
        "getMaxEnergyStored",
        "getEnergyCapacity",
        "getMaxEnergyAmount",
        "getEnergyStoredMax"
    })
    if ok and type(result) == "number" and result > 0 then
        return result
    end

    return nil
end

function Reactor:getFuelAmount()
    local ok, result = tryCall(self.obj, {
        "getFuelAmount",
        "getFuelStored",
        "getFuel"
    })
    if ok and type(result) == "number" then
        return result
    end

    -- Manche Versionen liefern Tabellen
    local ok2, result2 = tryCall(self.obj, {
        "getFuelStats",
        "getFuelInfo"
    })
    if ok2 and type(result2) == "table" then
        return tonumber(result2.amount or result2.fuelAmount or result2.fuel or 0) or 0
    end

    return 0
end

function Reactor:getWasteAmount()
    local ok, result = tryCall(self.obj, {
        "getWasteAmount",
        "getWasteStored"
    })
    if ok and type(result) == "number" then
        return result
    end
    return 0
end

function Reactor:getFuelTemperature()
    local ok, result = tryCall(self.obj, {
        "getFuelTemperature",
        "getFuelTemp"
    })
    if ok and type(result) == "number" then
        return result
    end
    return 0
end

function Reactor:getCasingTemperature()
    local ok, result = tryCall(self.obj, {
        "getCasingTemperature",
        "getCasingTemp"
    })
    if ok and type(result) == "number" then
        return result
    end
    return 0
end

function Reactor:getControlRodLevel()
    local ok, result = tryCall(self.obj, {
        "getControlRodLevel",
        "getAllControlRodLevels"
    })

    if ok then
        if type(result) == "number" then
            return result
        elseif type(result) == "table" then
            local total, count = 0, 0
            for _, v in pairs(result) do
                if type(v) == "number" then
                    total = total + v
                    count = count + 1
                end
            end
            if count > 0 then
                return math.floor(total / count)
            end
        end
    end

    return 0
end

function Reactor:setAllControlRods(level)
    level = math.floor(clamp(level, CONFIG.MIN_ROD_LEVEL, CONFIG.MAX_ROD_LEVEL))

    local ok = tryCall(self.obj, {
        "setAllControlRodLevels",
        "setAllControlRods",
        "setControlRodLevel"
    }, level)

    return ok
end

function Reactor:scram(reason)
    self:setActive(false)
    self:setAllControlRods(100)
    log("!!! NOTABSCHALTUNG: " .. tostring(reason))
end

function Reactor:getEnergyRatio()
    local stored = self:getEnergyStored()
    local maxStored = self:getMaxEnergyStored()

    if maxStored and maxStored > 0 then
        return stored / maxStored, stored, maxStored
    end

    return nil, stored, nil
end

-- =========================
-- INITIALISIERUNG
-- =========================
term.clear()
term.setCursorPos(1, 1)

log("Suche Reactor-Peripheral ...")
local rawReactor, reactorSide, reactorType = findReactor()

if not rawReactor then
    error("Kein Reactor-Peripheral gefunden. Prüfe Computer Port / Verkabelung.")
end

local reactor = Reactor:new(rawReactor)

log(("Reaktor gefunden auf '%s' (Typ: %s)"):format(reactorSide, tostring(reactorType)))

local maxEnergy = reactor:getMaxEnergyStored()
if maxEnergy then
    dlog("Max Energy erkannt: " .. tostring(maxEnergy))
else
    dlog("Max Energy konnte nicht automatisch erkannt werden.")
    dlog("Falls nötig CONFIG.MANUAL_MAX_ENERGY setzen.")
end

-- =========================
-- STEUERLOGIK
-- =========================
local function safetyCheck()
    local fuelTemp = reactor:getFuelTemperature()
    local casingTemp = reactor:getCasingTemperature()
    local fuelAmount = reactor:getFuelAmount()

    if fuelAmount <= CONFIG.MIN_FUEL_AMOUNT then
        reactor:scram(("Fuel zu niedrig (%s <= %s)"):format(fuelAmount, CONFIG.MIN_FUEL_AMOUNT))
        return false
    end

    if fuelTemp >= CONFIG.MAX_FUEL_TEMP then
        reactor:scram(("FuelTemp zu hoch (%s >= %s)"):format(fuelTemp, CONFIG.MAX_FUEL_TEMP))
        return false
    end

    if casingTemp >= CONFIG.MAX_CASING_TEMP then
        reactor:scram(("CasingTemp zu hoch (%s >= %s)"):format(casingTemp, CONFIG.MAX_CASING_TEMP))
        return false
    end

    return true
end

local function regulateByBuffer()
    local ratio, stored, maxStored = reactor:getEnergyRatio()
    local rodLevel = reactor:getControlRodLevel()
    local active = reactor:isActive()

    if ratio == nil then
        -- Fallback ohne bekannte Max-Kapazität:
        -- Nur Temperatur/Fuel schützen und Reaktor laufen lassen.
        if not active then
            reactor:setActive(true)
            log("Reaktor EIN (Fallback ohne bekannte Max-Energy)")
        end
        return
    end

    local pct = ratio * 100

    if ratio <= CONFIG.START_AT and not active then
        reactor:setActive(true)
        log(("Reaktor EIN | Energy %.1f%% (%d / %d)"):format(pct, stored, maxStored))
    elseif ratio >= CONFIG.STOP_AT and active then
        reactor:setActive(false)
        log(("Reaktor AUS | Energy %.1f%% (%d / %d)"):format(pct, stored, maxStored))
    end

    -- Rod-Regelung nur wenn Reaktor aktiv ist
    if reactor:isActive() then
        local targetMid = (CONFIG.START_AT + CONFIG.STOP_AT) / 2

        if ratio < targetMid - 0.08 then
            -- Mehr Leistung -> Rods weiter raus
            local newLevel = clamp(rodLevel - CONFIG.ROD_STEP_DOWN, CONFIG.MIN_ROD_LEVEL, CONFIG.MAX_ROD_LEVEL)
            if newLevel ~= rodLevel then
                reactor:setAllControlRods(newLevel)
                dlog(("Mehr Leistung | Rods %d -> %d | Buffer %.1f%%"):format(rodLevel, newLevel, pct))
            end
        elseif ratio > targetMid + 0.08 then
            -- Weniger Leistung -> Rods weiter rein
            local newLevel = clamp(rodLevel + CONFIG.ROD_STEP_UP, CONFIG.MIN_ROD_LEVEL, CONFIG.MAX_ROD_LEVEL)
            if newLevel ~= rodLevel then
                reactor:setAllControlRods(newLevel)
                dlog(("Weniger Leistung | Rods %d -> %d | Buffer %.1f%%"):format(rodLevel, newLevel, pct))
            end
        end
    end
end

local function drawStatus()
    term.clear()
    term.setCursorPos(1, 1)

    local active = reactor:isActive()
    local energy = reactor:getEnergyStored()
    local maxEnergyStored = reactor:getMaxEnergyStored()
    local ratio = 0
    if maxEnergyStored and maxEnergyStored > 0 then
        ratio = (energy / maxEnergyStored) * 100
    end

    local fuel = reactor:getFuelAmount()
    local waste = reactor:getWasteAmount()
    local fuelTemp = reactor:getFuelTemperature()
    local casingTemp = reactor:getCasingTemperature()
    local rod = reactor:getControlRodLevel()

    print("=== EXTREME REACTORS AUTO CONTROL ===")
    print("")
    print("Status:       " .. (active and "ONLINE" or "OFFLINE"))
    print("Rod Level:    " .. tostring(rod) .. "%")
    print("Fuel:         " .. tostring(fuel))
    print("Waste:        " .. tostring(waste))
    print("Fuel Temp:    " .. tostring(fuelTemp))
    print("Casing Temp:  " .. tostring(casingTemp))
    print("")

    if maxEnergyStored then
        print(("Energy:       %d / %d (%.1f%%)"):format(energy, maxEnergyStored, ratio))
        print(("Start/Stop:   %.0f%% / %.0f%%"):format(CONFIG.START_AT * 100, CONFIG.STOP_AT * 100))
    else
        print("Energy:       " .. tostring(energy) .. " / ?")
        print("Start/Stop:   Fallback aktiv (keine Max-Kapazität erkannt)")
    end

    print("")
    print("Taste Q zum Beenden")
end

-- =========================
-- HAUPTSCHLEIFE
-- =========================
local running = true

local function controllerLoop()
    while running do
        local ok = safetyCheck()

        if ok and CONFIG.AUTO_MODE then
            regulateByBuffer()
        end

        drawStatus()
        sleep(CONFIG.LOOP_DELAY)
    end
end

local function inputLoop()
    while running do
        local event, key = os.pullEvent("key")
        if key == keys.q then
            running = false
            log("Script beendet.")
        end
    end
end

parallel.waitForAny(controllerLoop, inputLoop)