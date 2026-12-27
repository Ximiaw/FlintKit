-- 房间每 0.25 秒在主模拟端更新一次航向。两次更新之间由 DST 的飞行物理推进并同步。
local Flight = {}
local STEP = .25
local function length(x, z) return math.sqrt(x*x + z*z) end

local function animate(mob, clip)
    local f = mob.fkv_flight
    if f.clip == clip then return end
    f.clip = clip
    mob.AnimState:PlayAnimation(clip, true)
end

local function clear_path(f)
    for _, mark in ipairs(f.marks) do
        if mark:IsValid() then mark:Remove() end
    end
    f.marks, f.leg = {}, nil
end

local function stop(mob)
    mob.Physics:Stop()
    animate(mob, "idle")
end

function Flight.start(G, mob, agent, slot, count)
    local now = G.GetTime()
    mob.fkv_flight = {
        agent = agent, angle = 2*math.pi*slot/count, side = slot % 2 == 0 and 1 or -1,
        marks = {}, clip = "idle", hold = now + .5, next = now + 1, phase = 1,
    }
    mob.AnimState:PlayAnimation("takeoff")
    mob.AnimState:PushAnimation("idle", true)
    mob:ListenForEvent("healthdelta", function(i, data)
        local f = i.fkv_flight
        if data and data.newpercent < data.oldpercent and data.newpercent > 0 and not f.leg then
            i.AnimState:PlayAnimation("hit")
            i.AnimState:PushAnimation(f.clip, true)
        end
    end)
end

function Flight.hold(mob, until_time)
    local f = mob.fkv_flight
    clear_path(f)
    f.hold = until_time
    stop(mob)
end

function Flight.die(G, mob)
    clear_path(mob.fkv_flight)
    mob.Physics:Stop()
    mob:Hide()
    -- 副本会立即销毁最后一只敌人。短命特效只播放落翼，不持有血量、仇恨或副本引用。
    local fx = G.SpawnPrefab(mob.prefab .. "_fall")
    if fx then fx.Transform:SetPosition(mob.Transform:GetWorldPosition()) end
end

local function safe(map, run, x, z)
    return (x-run.x)^2 + (z-run.z)^2 <= 14^2
        and map:IsPassableAtPoint(x, 0, z) and not map:IsOceanAtPoint(x, 0, z)
end

local function steer(mob, dx, dz, speed)
    local x, _, z = mob.Transform:GetWorldPosition()
    mob:FacePoint(x+dx, 0, z+dz)
    mob.Physics:SetMotorVel(speed, 0, 0)
end

-- 靠近时走切线，过近时拉开。小蛾各占一个角度，避免堆成一团。
local function hunt(map, run, mob, dx, dz, phase, now)
    local f = mob.fkv_flight
    local speed = phase == 1 and 2.7 or phase == 2 and 4.4 or 6.8
    if f.agent then
        local a = f.angle + now*.83
        dx, dz = dx + 2.7*math.cos(a), dz + 2.7*math.sin(a)
        speed = 4
    else
        local d = length(dx, dz)
        if d < .01 then dx, dz, d = 1, 0, 1 end
        local side = f.side * (phase == 2 and 4 or 2.4)
        local radial = d - (phase == 3 and 2.2 or 4)
        dx, dz = (dx*radial-dz*side)/d, (dz*radial+dx*side)/d
    end
    local d = length(dx, dz)
    if d < .05 then return stop(mob) end
    speed = math.min(speed, d/STEP)
    local x, _, z = mob.Transform:GetWorldPosition()
    for _ = 1, 4 do
        local step = speed*STEP/d
        if safe(map, run, x+step*dx, z+step*dz) then
            animate(mob, "fly")
            return steer(mob, dx, dz, speed)
        end
        dx, dz = -dz, dx
    end
    stop(mob)
end

-- 预警时锁定整条路径。沿线提前检查地面，靠近水岸时缩短或放弃冲锋。
local function prepare(G, run, mob, dx, dz, now, second)
    local f = mob.fkv_flight
    local x, _, z = mob.Transform:GetWorldPosition()
    local d = length(dx, dz)
    if d < .1 then return false end
    local ux, uz = dx/d, dz/d
    local limit = second and f.phase == 3 and d or math.min(11, d + 2.4)
    local dist = 0
    for k = 1, math.ceil(limit*2) do
        local t = math.min(limit, k*.5)
        if not safe(G.TheWorld.Map, run, x+t*ux, z+t*uz) then break end
        dist = t
    end
    if dist < 2 then return false end
    local delay = second and .75 or 1
    f.leg = { x = x, z = z, tx = x+dist*ux, tz = z+dist*uz, second = second,
        start = now+delay, hits = {} }
    mob.Physics:Stop()
    animate(mob, "charge")
    for k = 1, math.ceil(dist/1.5) do
        local t = math.min(k*1.5, dist)
        local mark = run:track(G.SpawnPrefab("fkv_seal"))
        mark.AnimState:PlayAnimation("trail", true)
        mark.AnimState:SetAddColour(.2, .42, .15, 0)
        mark.Transform:SetPosition(x+t*ux, 0, z+t*uz)
        f.marks[k] = mark
    end
    return true
end

-- 扫过上一拍到当前位置的线段，防止高速穿过玩家却漏判。每段每人最多受击一次。
local function sweep(run, leg, x, z, hit)
    local dx, dz = x-leg.lastx, z-leg.lastz
    local size = dx*dx + dz*dz
    if size < .0001 then return end
    for _, p in ipairs(run.roster) do
        if p:IsValid() and not leg.hits[p] then
            local px, _, pz = p.Transform:GetWorldPosition()
            local u, v = px-leg.lastx, pz-leg.lastz
            local t = math.max(0, math.min(1, (dx*u+dz*v)/size))
            if (u-t*dx)^2 + (v-t*dz)^2 <= 1.25^2 then
                leg.hits[p] = true
                hit(p)
            end
        end
    end
    leg.lastx, leg.lastz = x, z
end

local function dive(G, run, mob, target, now, hit)
    local f = mob.fkv_flight
    local leg = f.leg
    if now < leg.start then return end
    local x, _, z = mob.Transform:GetWorldPosition()
    if not leg.lastx then
        leg.lastx, leg.lastz = x, z
        animate(mob, "dive")
    else
        sweep(run, leg, x, z, hit)
    end
    local dx, dz = leg.tx-x, leg.tz-z
    local d = length(dx, dz)
    if d > .35 and now < leg.start+1 and dx*(leg.tx-leg.x)+dz*(leg.tz-leg.z) > 0 then
        steer(mob, dx, dz, math.min(f.phase == 3 and 22 or 16, d/STEP))
        return
    end
    stop(mob)
    clear_path(f)
    if not leg.second then
        local tx, _, tz = target.Transform:GetWorldPosition()
        if f.phase == 3 then tx, tz = leg.x, leg.z end
        if prepare(G, run, mob, tx-x, tz-z, now, true) then return end
    end
    f.side = -f.side
    f.next = now + (f.phase == 3 and 1.75 or 3)
end

function Flight.tick(G, run, mob, hit)
    local f, now = mob.fkv_flight, G.GetTime()
    local x, _, z = mob.Transform:GetWorldPosition()
    if not safe(G.TheWorld.Map, run, x, z) then
        Flight.hold(mob, now+.5)
        local a = mob.fkv_anchor
        mob.Physics:Teleport(a.x, 0, a.z)
        return
    end
    local boss = run.runtime.boss
    local phase = boss and boss.phase or 1
    if phase ~= f.phase then
        clear_path(f)
        f.phase, f.next = phase, now+.75
    end
    if now < f.hold then return end
    local target
    if boss then target = boss:target() else target = f.agent:pick() end
    if not target then
        clear_path(f)
        return stop(mob)
    end
    if f.leg then return dive(G, run, mob, target, now, hit) end
    local tx, _, tz = target.Transform:GetWorldPosition()
    if phase > 1 and now >= f.next then
        if prepare(G, run, mob, tx-x, tz-z, now, false) then return end
        f.next = now+.5
    end
    hunt(G.TheWorld.Map, run, mob, tx-x, tz-z, phase, now)
end

return Flight
