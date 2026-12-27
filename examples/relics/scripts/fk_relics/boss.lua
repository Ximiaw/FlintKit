local Chain = require("mdst.chain")
local Lanes = require("fk_relics.boss.lanes")
local View = require("fk_relics.boss.view")
local Trial = require("fk_relics.boss.trial")
local Rewards = require("fk_relics.boss.rewards")

local Arena = {}
Arena.__index = Arena

local function remove(inst)
    if inst and inst:IsValid() then inst:Remove() end
end

local function lock(actor)
    actor.components.health:SetInvincible(true)
    actor:AddTag("notarget")
end

local function unlock(actors)
    for _, actor in ipairs(actors) do
        actor:RemoveTag("notarget")
        actor.components.health:SetInvincible(false)
    end
end

local function nearby(arena, radius)
    for _, p in ipairs(arena.G.AllPlayers) do
        if Lanes.near(p, arena.x, arena.z, radius) then return true end
    end
    return false
end

function Arena:say(message)
    for _, player in ipairs(self.G.AllPlayers) do
        if Lanes.near(player, self.x, self.z, 16) and player.components.talker then
            player.components.talker:Say(message)
        end
    end
end

function Arena:refresh()
    local moves = self.chain:moves()
    local weak = {}
    for _, index in ipairs(moves) do weak[index] = true end
    self.had_move = #moves > 0
    for i, actor in ipairs(self.actors) do
        actor.fk_weak = weak[i]
        local multiplier = weak[i] and 4 or self.had_move and 1 or 2
        actor.components.combat.externaldamagetakenmultipliers:SetModifier(self.anchor, multiplier, "fk_trial")
        View.hint(actor, self.hints and weak[i])
    end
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
        local status = not self.had_move and "无三连，全体双倍伤害"
            or self.hints and actor.fk_weak and "击碎可连消，四倍伤害" or "找出隔开同色的单节"
        return ("余%d节，本节%d/500。%s。\n%d分，怒气%d/2。%s。"):format(
            #self.chain.parts, math.ceil(part.hp), status, self.trial.score, self.trial.rage, self.trial:next_bonus())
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

function Arena:victory(stages)
    self.mode = "won"
    self:clear()
    self.check:Cancel()
    Rewards.drop(self, stages, true)
    self:say(("长蜈已败！共%d分，棱镜之心归我们了。"):format(self.trial.score))
    self.G.TheWorld:PushEvent("fk_archive_defeated", { anchor = self.anchor, score = self.trial.score })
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
    if self.mode ~= "active" or self.absent > 0 then return end
    for i, current in ipairs(self.actors) do
        if actor == current then
            local result = self.chain:kill(i)
            local points, stages = self.trial:record(self.chain, result, self.had_move)
            self:realign()
            if result.won then return self:victory(stages) end
            if result.phase_changed then
                Rewards.drop(self, stages, false)
                self:say(("余%d节，已保留%d分。解密台旁有战利品！"):format(#self.chain.parts, self.trial.score))
                self:retreat()
            else
                if points > 0 then
                    self.cooldown = math.min(10, self.cooldown + 2 * #result.matches)
                    self:say(("%d连消，+%d分！共%d分，怒气清零。"):format(
                        #result.matches, points, self.trial.score))
                elseif self.had_move then
                    self:say(("错过三连！怒气%d/2，攻击间隔%d秒。"):format(
                        self.trial.rage, self.trial:interval()))
                end
                self:refresh()
            end
            return
        end
    end
end

function Arena:wake()
    if self.mode ~= "idle" then return end
    self.mode = "emerging"
    self.chain = self.chain or Chain.new()
    self.trial = self.trial or Trial.new(self.chain)
    self.absent = 0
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
            self:refresh()
            if not self.introduced then
                self.introduced = true
                self:say(self.hints and "优先击碎大宝石！没有大宝石时可任意拆。"
                    or "击碎隔开同色的单节。错过三连会激怒长蜈！")
            end
            unlock(self.actors)
        end
    end, .1)
end

function Arena:tick()
    if self.mode == "idle" then
        local _
        self.x, _, self.z = self.anchor.Transform:GetWorldPosition()
        if nearby(self, 10) then self:wake() end
    elseif self.mode == "active" then
        if not nearby(self, 12) then
            self.absent = self.absent + 1
            if self.absent == 1 then
                for _, actor in ipairs(self.actors) do lock(actor) end
                self:say("30秒内返回解密台，否则本阶段重来！")
            elseif self.absent >= Trial.grace then
                self:clear()
                self.chain = self.trial:rollback()
                self.mode, self.introduced = "idle", false
            end
            return
        elseif self.absent > 0 then
            self.absent = 0
            unlock(self.actors)
        end
        self.cooldown = self.cooldown - 1
        if self.cooldown <= 0 then
            Lanes.cast(self, self.chain:attacks(), View)
            self.cooldown = self.trial:interval()
        end
    end
end

local function attach(inst, G, hints)
    if inst.fk_arena then return end
    local arena = setmetatable({ anchor = inst, G = G, hints = hints, mode = "idle", actors = {} }, Arena)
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
            data.fk_trial = arena.trial:save()
        end
        if save then return save(anchor, data) end
    end
    inst.OnLoad = function(anchor, data, ...)
        if data and data.fk_archive_won then
            arena.mode = "won"
            arena.check:Cancel()
        elseif data and data.fk_archive and data.fk_trial then
            local chain = Chain.load(data.fk_archive)
            arena.chain, arena.trial = chain, Trial.load(chain, data.fk_trial)
        end
        if load then return load(anchor, data, ...) end
    end
end

return function(app, G, hints, chain)
    View.register(app, G, chain)
    Rewards.register(app, G, chain)
    local function on_puzzle(inst) attach(inst, G, hints ~= false) end
    local function on_vanilla(inst) inst:DoTaskInTime(0, remove) end
    local function hook(id, fn)
        if chain then
            app:hooks():new():set_kind("prefab"):set_side("master"):set_target(id):set_fn(fn):finish()
        else
            app:add("hooks", { kind = "prefab", side = "master", target = id, fn = fn })
        end
    end
    hook("archive_orchestrina_main", on_puzzle)
    hook("archive_centipede", on_vanilla)
    hook("archive_centipede_husk", on_vanilla)
end
