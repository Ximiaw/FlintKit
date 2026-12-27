-- 一个规则集管理同一世界内的所有小队。只持有在线实体，不修改玩家的存档。
local check = require("mdst.check")
local methods = require("mdst.methods")("id limit timeout eligible on_change")
local Party = {}
Party.__index = Party

local function valid(self, player)
    return self.ctx:need("TheWorld").ismastersim and player and player:IsValid()
        and (not self.config.eligible or self.config.eligible(player))
end

function Party:members(player)
    local team, result = self.teams[player], {}
    if team then
        for i, member in ipairs(team) do result[i] = member end
    end
    return result
end

function Party:leader(player)
    local team = self.teams[player]
    return team and team[1]
end

local function changed(self, team, reason, player)
    if self.config.on_change then
        local copy = {}
        for i, member in ipairs(team) do copy[i] = member end
        self.config.on_change(copy, reason, player)
    end
end

local function clear(self, player, reason)
    local invite = self.pending[player]
    if not invite then return false end
    self.pending[player] = nil
    invite.team.invites[player] = nil
    invite.timer:Cancel()
    player:RemoveEventCallback("onremove", invite.stop)
    if reason then changed(self, invite.team, reason, player) end
    return true
end

local function cancel_all(self, team)
    for target in pairs(team.invites) do clear(self, target, "cancel") end
end

local function join(self, team, player)
    clear(self, player)
    team[#team + 1], self.teams[player] = player, team
    team.cleanup[player] = function()
        if self.teams[player] == team then self:leave(player) end
    end
    player:ListenForEvent("onremove", team.cleanup[player])
    if #team >= self.config.limit then cancel_all(self, team) end
    changed(self, team, #team == 1 and "create" or "join", player)
    return true
end

function Party:create(player)
    if not valid(self, player) then return false, "invalid" end
    if self.teams[player] then return false, "member" end
    return join(self, { cleanup = {}, invites = {} }, player)
end

function Party:invite(leader, player)
    if not valid(self, leader) or not valid(self, player) then return false, "invalid" end
    local team = self.teams[leader]
    if not team or team[1] ~= leader then return false, "not_leader" end
    if self.teams[player] or self.pending[player] then return false, "busy" end
    if #team >= self.config.limit then return false, "full" end
    local invite = { team = team }
    invite.stop = function()
        if self.pending[player] == invite then clear(self, player, "expire") end
    end
    self.pending[player], team.invites[player] = invite, true
    player:ListenForEvent("onremove", invite.stop)
    invite.timer = player:DoTaskInTime(self.config.timeout, invite.stop)
    changed(self, team, "invite", player)
    return true
end

function Party:inviter(player)
    local invite = self.pending[player]
    return invite and invite.team[1]
end

function Party:accept(player, leader)
    if not valid(self, player) or not valid(self, leader) then return false, "invalid" end
    local team = self.teams[leader]
    if not team or self:inviter(player) ~= leader then return false, "no_invite" end
    if self.teams[player] or #team >= self.config.limit then return false, "full" end
    return join(self, team, player)
end

function Party:decline(player)
    if not self.ctx:need("TheWorld").ismastersim then return false end
    return clear(self, player, "decline")
end

function Party:transfer(leader, player)
    if not valid(self, leader) or not valid(self, player) then return false, "invalid" end
    local team = self.teams[leader]
    if not team or team[1] ~= leader then return false, "not_leader" end
    if leader == player or self.teams[player] ~= team then return false, "not_member" end
    cancel_all(self, team)
    for i, member in ipairs(team) do
        if member == player then
            team[i], team[1] = leader, player
            break
        end
    end
    changed(self, team, "transfer", player)
    return true
end

local function remove(self, team, player)
    self.teams[player] = nil
    player:RemoveEventCallback("onremove", team.cleanup[player])
    team.cleanup[player] = nil
end

function Party:leave(player)
    local team = self.teams[player]
    if not team or not self.ctx:need("TheWorld").ismastersim then return false end
    if team[1] == player then cancel_all(self, team) end
    remove(self, team, player)
    for i, member in ipairs(team) do
        if member == player then table.remove(team, i) break end
    end
    changed(self, team, "leave", player)
    return true
end

function Party:kick(leader, player)
    if not valid(self, leader) or self:leader(leader) ~= leader or leader == player
        or self:leader(player) ~= leader then return false end
    return self:leave(player)
end

function Party:disband(leader)
    local team = self.teams[leader]
    if not team or team[1] ~= leader or not self.ctx:need("TheWorld").ismastersim then return false end
    cancel_all(self, team)
    for _, player in ipairs(team) do remove(self, team, player) end
    changed(self, team, "disband", leader)
    return true
end

local function adapter()
    local registry = { methods = methods, groups = {} }
    function registry:get(id)
        return assert(self.groups[id], "unknown party")
    end
    function registry.prepare(ctx, c)
        ctx:claim("party", check.id(c.id, "party.id"))
        if c.limit == nil then c.limit = 4 end
        if c.timeout == nil then c.timeout = 20 end
        assert(check.number(c.limit, "limit", 2) % 1 == 0, "limit must be an integer")
        check.number(c.timeout, "timeout", 0.1)
        if c.eligible ~= nil then check.type(c.eligible, "function", "eligible") end
        if c.on_change ~= nil then check.type(c.on_change, "function", "on_change") end
        return function()
            registry.groups[c.id] = setmetatable({ config = c, ctx = ctx, teams = {}, pending = {} }, Party)
        end
    end
    return registry
end
return { adapter = adapter }
