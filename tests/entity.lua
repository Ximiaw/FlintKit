local function noop() end
local function entity()
    local listeners, x, z = {}, 0, 0
    local function position(_, tx, _, tz) x, z = tx, tz end
    local inst = {
        components = {}, tags = {}, Network = {}, GUID = 1,
        entity = { AddTransform = noop, AddNetwork = noop, AddAnimState = noop, SetPristine = noop },
        Transform = { GetWorldPosition = function() return x, 0, z end, SetPosition = position, SetFourFaced = noop },
        AnimState = { SetMultColour = noop, SetBank = noop, SetBuild = noop, PlayAnimation = noop,
            SetLightOverride = noop, SetAddColour = noop, PushAnimation = noop },
        Physics = { Teleport = position }, FacePoint = noop,
        IsValid = function(self) return not self.removed end, GetDistanceSqToInst = function() return 16 end,
        DoTaskInTime = function() return { Cancel = noop } end,
        DoPeriodicTask = function() return { Cancel = noop } end,
    }
    function inst:Remove()
        self:PushEvent("onremove")
        self.removed = true
    end
    function inst:HasTag(tag) return self.tags[tag] end
    function inst:AddTag(tag) self.tags[tag] = true end
    function inst.ListenForEvent(_, event, fn)
        listeners[event] = listeners[event] or {}
        table.insert(listeners[event], fn)
    end
    inst.RemoveEventCallback = noop
    function inst:PushEvent(event, data)
        for _, fn in ipairs(listeners[event] or {}) do fn(self, data) end
    end
    function inst.AddComponent(owner, name)
        local hp = { currenthealth = 150, max = 150, IsInvincible = function() return false end }
        function hp:SetMaxHealth(n) self.currenthealth, self.max = n, n end
        function hp:SetPercent(n) self.currenthealth = self.max * n end
        function hp:GetPercent() return self.currenthealth / self.max end
        function hp:IsDead() return self.currenthealth <= 0 end
        function hp:DoDelta(n)
            self.currenthealth = math.max(0, self.currenthealth + n)
            inst:PushEvent("healthdelta")
            if self:IsDead() then inst:PushEvent("death") end
        end
        owner.components[name] = hp
    end
    return inst
end

local function netvar(initial)
    return function()
        local v = initial
        return { value = function() return v end, set = function(_, nextval) v = nextval end }
    end
end

return { new = entity, netvar = netvar, noop = noop }
