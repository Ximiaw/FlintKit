-- Team progress belongs to the puzzle station. No player IDs, actors or timers in snapshots.
local Chain = require("mdst.chain")
local check = require("mdst.check")
local Trial = {}
Trial.__index = Trial

Trial.grace = 30
Trial.bonuses = {
    { score = 8, items = { "thulecite", "thulecite" }, label = "铥矿×2" },
    { score = 16, items = { "ruinshat" }, label = "远古王冠" },
    { score = 24, items = { "opalpreciousgem" }, label = "彩虹宝石" },
}

function Trial.new(chain)
    return setmetatable({ checkpoint = chain:save(), bank = 0, score = 0, rage = 0 }, Trial)
end

function Trial.load(chain, saved)
    check.type(saved, "table", "trial")
    local checkpoint = Chain.load(check.type(saved.checkpoint, "table", "checkpoint"))
    assert(checkpoint.phase == chain.phase and #checkpoint.parts >= #chain.parts, "invalid trial checkpoint")
    local score = check.number(saved.score, "score", 0)
    local bank = check.number(saved.bank, "bank", 0, score)
    local rage = check.number(saved.rage, "rage", 0, 2)
    assert(score % 1 == 0 and bank % 1 == 0 and rage % 1 == 0, "invalid trial counters")
    return setmetatable({
        checkpoint = checkpoint:save(), bank = bank, score = score, rage = rage,
    }, Trial)
end

function Trial:save()
    return {
        checkpoint = Chain.load(self.checkpoint):save(), bank = self.bank,
        score = self.score, rage = self.rage,
    }
end

function Trial:rollback()
    self.score, self.rage = self.bank, 0
    return Chain.load(self.checkpoint)
end

function Trial:interval()
    return 6 - self.rage
end

function Trial:record(chain, result, had_move)
    local points = 0
    for i, group in ipairs(result.matches) do
        points = points + 1
        if group.count >= 4 then points = points + 1 end
        if i > 1 then points = points + 1 end
    end
    if points > 0 then
        self.score, self.rage = self.score + points, 0
    elseif had_move then
        self.rage = math.min(2, self.rage + 1)
    end

    -- Count thresholds crossed, including a cascade that finishes the entire chain.
    local left, stages = #chain.parts, 0
    for _, threshold in ipairs({ 150, 100, 50 }) do
        if left <= threshold and left + result.removed > threshold then stages = stages + 1 end
    end
    if stages > 0 then
        self.bank, self.rage = self.score, 0
        self.checkpoint = chain:save()
    end
    return points, stages
end

function Trial:loot(stages, won)
    local items = {}
    for _ = 1, stages do
        items[#items + 1] = "nightmarefuel"
        items[#items + 1] = "thulecite"
    end
    if won then
        for _, gem in ipairs({ "red", "blue", "orange", "yellow", "purple", "green" }) do
            items[#items + 1] = gem .. "gem"
        end
        items[#items + 1] = "fk_archive_heart"
        for _, tier in ipairs(self.bonuses) do
            if self.score >= tier.score then
                for _, item in ipairs(tier.items) do items[#items + 1] = item end
            end
        end
    end
    return items
end

function Trial:next_bonus()
    for _, tier in ipairs(self.bonuses) do
        if self.score < tier.score then return ("%d 分得%s"):format(tier.score, tier.label) end
    end
    return "已达最高档"
end

return Trial
