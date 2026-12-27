local Chain = require("mdst.chain")
local Lanes = require("fk_relics.boss.lanes")
local View = require("fk_relics.boss.view")

local Arena = {}
Arena.__index = Arena

local function remove(inst)
    if inst and inst:IsValid() then inst:Remove() end
end

local function lock(actor)
    actor.components.health:SetInvincible(true)
    actor:AddTag("notarget")
end

local function nearby(arena, radius)
    for _, p in ipairs(arena.G.AllPlayers) do
        if Lanes.near(p, arena.x, arena.z, radius) then return true end
    end
    return false
end

function Arena:clear()
    Lanes.cancel(self)
    if self.motion then
        self.motion:Cancel()
        self.motion = nil
    end
    for _, actor in ipairs(self.actors) do remove(actor) end
    self.actors = {}
    remove(self.hole)
    self.hole = nil
end

function Arena:spawn(part)
    local actor = self.G.SpawnPrefab("fk_archive_segment")
    actor.fk_part = part
    View.decorate(self.G, actor, part.gem)
    local health = actor.components.health
    health:SetPercent(part.hp / 500)
    actor:ListenForEvent("healthdelta", function()
        if health.currenthealth > 0 then part.hp = health.currenthealth end
    end)
    actor:ListenForEvent("death", function() self:destroy(actor) end)
    actor.components.inspectable.descriptionfn = function()
        return ("尚余 %d 节。本节 %d/500。接起三颗同色宝石。"):format(#self.chain.parts, math.ceil(part.hp))
    end
    return actor
end

-- Reuse survivors by part identity. A wounded segment keeps its HP as it slides into a gap.
function Arena:realign()
    local by_part = {}
    for _, actor in ipairs(self.actors) do by_part[actor.fk_part] = actor end
    local actors = {}
    for i, point in ipairs(Lanes.positions(self.chain, self.x, self.z)) do
        local part = self.chain.parts[i]
        local actor = by_part[part]
        if actor == nil or not actor:IsValid() then actor = self:spawn(part) end
        by_part[part] = nil
        actors[i] = actor
        View.move(actor, point, i == 1)
    end
    self.actors = actors
    for _, actor in pairs(by_part) do
        if actor:IsValid() then
            View.crumble(self.G, actor)
            lock(actor)
            -- Health and combat can still be dispatching events on this tick.
            actor:DoTaskInTime(0, remove)
        end
    end
end

function Arena:victory()
    self.mode = "won"
    self:clear()
    self.check:Cancel()
    for i, gem in ipairs({ "red", "blue", "orange", "yellow", "purple", "green" }) do
        local angle = math.pi * i / 3
        self.G.SpawnPrefab(gem .. "gem").Transform:SetPosition(
            self.x + 2 * math.cos(angle), 0, self.z + 2 * math.sin(angle))
    end
    self.G.TheWorld:PushEvent("fk_archive_defeated", { anchor = self.anchor })
end

-- Shift the exposed chain back into a single opening before revealing the new colors.
function Arena:retreat()
    self.mode = "retreat"
    Lanes.cancel(self)
    local path = Lanes.positions(self.chain, self.x, self.z)
    for _, actor in ipairs(self.actors) do lock(actor) end
    local offset = 0
    self.motion = self.anchor:DoPeriodicTask(.08, function()
        offset = offset + 1
        remove(table.remove(self.actors))
        for i, actor in ipairs(self.actors) do View.move(actor, path[i + offset], i == 1) end
        if #self.actors == 0 then
            self:clear()
            self.mode = "idle"
            self:wake()
        end
    end, .08)
end

function Arena:destroy(actor)
    if self.mode ~= "active" then return end
    for i, current in ipairs(self.actors) do
        if actor == current then
            local result = self.chain:kill(i)
            self:realign()
            if result.won then
                self:victory()
            elseif result.phase_changed then
                self:retreat()
            end
            return
        end
    end
end

function Arena:wake()
    if self.mode ~= "idle" then return end
    self.mode = "emerging"
    self.chain = self.chain or Chain.new()
    local _
    self.x, _, self.z = self.anchor.Transform:GetWorldPosition()
    local path = Lanes.positions(self.chain, self.x, self.z)
    local last = path[#path]
    self.hole = View.hole(self.G, last.x, last.z)
    self.motion = self.anchor:DoPeriodicTask(.1, function()
        local part = self.chain.parts[#self.actors + 1]
        local next_actor = self:spawn(part)
        lock(next_actor)
        self.actors[#self.actors + 1] = next_actor
        local offset = #path - #self.actors
        for i, actor in ipairs(self.actors) do View.move(actor, path[i + offset], i == 1) end
        if offset == 0 then
            self.motion:Cancel()
            self.motion = nil
            self.mode = "active"
            self.cooldown = 4
            for _, actor in ipairs(self.actors) do
                actor:RemoveTag("notarget")
                actor.components.health:SetInvincible(false)
            end
        end
    end, .1)
end

function Arena:tick()
    if self.mode == "idle" then
        local _
        self.x, _, self.z = self.anchor.Transform:GetWorldPosition()
        if nearby(self, 10) then self:wake() end
    elseif self.mode == "active" and nearby(self, 12) then
        self.cooldown = self.cooldown - 1
        if self.cooldown <= 0 then
            Lanes.cast(self, self.chain:attacks(), View)
            self.cooldown = 6
        end
    end
end

local function attach(inst, G)
    local arena = setmetatable({ anchor = inst, G = G, mode = "idle", actors = {} }, Arena)
    inst.fk_arena = arena
    arena.check = inst:DoPeriodicTask(1, function() arena:tick() end, 1)
    inst:ListenForEvent("onremove", function() arena:clear() end)

    -- Only the puzzle station persists. Never save moving actors, FX or timers.
    local save, load = inst.OnSave, inst.OnLoad
    inst.OnSave = function(anchor, data)
        if arena.mode == "won" then
            data.fk_archive_won = true
        elseif arena.chain then
            data.fk_archive = arena.chain:save()
        end
        if save then return save(anchor, data) end
    end
    inst.OnLoad = function(anchor, data, ...)
        if data and data.fk_archive_won then
            arena.mode = "won"
            arena.check:Cancel()
        elseif data and data.fk_archive then
            arena.chain = Chain.load(data.fk_archive)
        end
        if load then return load(anchor, data, ...) end
    end
end

return function(app, G)
    View.register(app, G)
    app:add("hooks", {
        kind = "prefab", side = "master", target = "archive_orchestrina_main",
        fn = function(inst) attach(inst, G) end,
    })
    for _, id in ipairs({ "archive_centipede", "archive_centipede_husk" }) do
        app:add("hooks", {
            kind = "prefab", side = "master", target = id,
            fn = function(inst) inst:DoTaskInTime(0, remove) end,
        })
    end
end
