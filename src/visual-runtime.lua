if Controls and isVisual(nodeRole(Properties)) then
    -- Wires carry short instance identities. Only nodes reachable from this builder are requested.
    -- Defer replies so no Notifications.Publish call occurs inside a subscription callback.
    FlowVisualRuntime = {}
    local rt, C = FlowVisualRuntime, Controls
    local bus = "FlowNodes.VisualLua.2."
    local function identity(prefix)
        return prefix .. pluginId(tostring(rt) .. "/" .. tostring(Timer.Now()) .. "/" .. tostring(os.time()))
    end
    local function validID(value, prefix)
        return type(value) == "string" and #value == 38 and value:match("^" .. prefix .. "%-[%x%-]+$") ~= nil
    end
    if nodeRole(Properties) == VISUAL then
        local id = identity("n-")
        rt.subscription = Notifications.Subscribe(bus .. id, function(_,request)
            if type(request) ~= "table" or not validID(request.builder,"b") or type(request.ticket) ~= "number" then return end
            local node = snapshotNode(Properties)
            for i in ipairs(catalog[node.op].ports) do
                local pin = "In" .. i
                if C[pin].String ~= "" then node.inputs[pin] = C[pin].String end
            end
            Timer.CallAfter(function()
                Notifications.Publish(bus .. request.builder, {id=id,ticket=request.ticket,node=node})
            end,0.01)
        end)
        C.NodeOut.String = id
    else
        local builder = identity("b-")
        local ticket, current = 0, nil
        local function need(work,id,inlet)
            if not work.graph[id] and not work.pending[id] then
                work.pending[id] = {inlet=inlet, tries=0}
            end
        end
        rt.subscription = Notifications.Subscribe(bus .. builder, function(_,reply)
            if type(reply) ~= "table" or not current or reply.ticket ~= current.ticket or not current.pending[reply.id] then return end
            local node = reply.node
            if type(node) ~= "table" or not catalog[node.op] or type(node.inputs) ~= "table" then return end
            current.graph[reply.id], current.pending[reply.id] = node,nil
            for i, p in ipairs(catalog[node.op].ports) do
                local source = node.inputs["In" .. i]
                if source and source ~= "" then need(current,source,node.op .. " → " .. p[1]) end
            end
        end)
        local function finish(work)
            local panel = work.action == "panel"
            local revisionKey = panel and "PreviewVersion" or "BuildVersion"
            local revision = (tonumber(C[revisionKey].String) or 0) + 1
            local function deliver(ok, code, nodes, controls, live)
                current = nil
                if not ok then C.BuildStatus.String = tostring(code); return end
                local result = nodes .. " nodes, " .. controls .. " UCI controls."
                if work.action == "check" then C.BuildStatus.String = "Graph valid. " .. result
                elseif work.action == "preview" then
                    C.LiveCode.String = "-- Flow Nodes preview " .. work.ticket .. "\n" .. live
                    C.BuildStatus.String = "Preview script sent. " .. result
                else
                    writeCompiled(C,work.title .. (panel and " Preview" or ""),revision,code,revisionKey)
                end
            end
            if type(coroutine) ~= "table" then
                deliver(pcall(compileVisual,work.graph,work.roots,work.title,revision,panel))
                return
            end
            local thread = coroutine.create(function()
                return compileVisual(work.graph,work.roots,work.title,revision,panel,coroutine.yield)
            end)
            local function resumeBuild()
                if current ~= work then return end
                local ok, code, nodes, controls, live = coroutine.resume(thread)
                if ok and coroutine.status(thread) ~= "dead" then Timer.CallAfter(resumeBuild,0.01)
                else deliver(ok, code, nodes, controls, live) end
            end
            resumeBuild()
        end
        local function pump(work)
            if current ~= work then return end
            if not next(work.pending) then
                finish(work)
                return
            end
            local now, sent = Timer.Now(), 0
            for id, item in pairs(work.pending) do
                if not validID(id,"n") or (item.started and now - item.started > 4) then
                    current = nil
                    C.BuildStatus.String = item.inlet .. " needs a wire from a running Visual Node."
                    return
                end
                if sent < 16 and (item.tries == 0 or (item.tries == 1 and now-item.started >= 1)) then
                    item.started = item.started or now
                    item.tries, sent = item.tries+1, sent+1
                    Notifications.Publish(bus .. id, {builder=builder,ticket=work.ticket})
                end
            end
            Timer.CallAfter(function() pump(work) end,0.04)
        end
        local function start(action)
            ticket = ticket+1
            local work = {ticket=ticket, action=action, title=C.PluginName.String, graph={}, roots={}, pending={}}
            current = work
            for _, item in ipairs(rootsForBuilder) do
                local id = C[item[1]].String
                if id ~= "" then work.roots[item[1]] = id; need(work,id,"Build Plugin → " .. item[1]) end
            end
            C.BuildStatus.String = "Reading connected nodes…"
            pump(work)
        end
        C.Validate.EventHandler = function() start("check") end
        C.Generate.EventHandler = function() start("export") end
        C.Preview.EventHandler = function() start("preview") end
        C.GeneratePanel.EventHandler = function() start("panel") end
        C.BuildStatus.String = "Connect the Program pin, then check the graph."
    end
end
