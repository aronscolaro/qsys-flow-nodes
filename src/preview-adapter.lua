do
    local controlsForPanel, layoutForPanel = GetControls, GetControlLayout
    function GetControls(props)
        local list = controlsForPanel(props)
        for _, item in ipairs(list) do assert(item.Name ~= "code", "Preview requires a free control ID named code.") end
        list[#list+1] = { Name="code", ControlType="Text", UserPin=true, PinStyle="Input", Count=1 }
        return list
    end
    function GetControlLayout(props)
        local layout, graphics = layoutForPanel(props)
        layout.code = { Style="None", PrettyName="code" }
        return layout, graphics
    end
end
