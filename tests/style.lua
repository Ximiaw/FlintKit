local style = os.getenv("MDST_API_STYLE") or "table"
assert(style == "chain" or style == "table", "invalid MDST_API_STYLE")
return function(name)
    assert(name == "api_style", "unexpected option " .. tostring(name))
    return style
end
