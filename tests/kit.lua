-- 成品隔离测试只从指定包加载框架，禁止回退到仓库副本。
local prefix = os.getenv("MDST_KIT") or "mdst"
return function(name)
    return (require(name and (prefix .. "." .. name) or prefix))
end
