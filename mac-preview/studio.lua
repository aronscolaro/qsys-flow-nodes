-- Adapt a standalone editable document to the exact compiler shipped in the Q-SYS plugin.
local compile, catalog, categories, operations, fields, accepts, connectionIssue
local formatName="FlowNodes/1"
local function sequence(items,op,graph,stage)
    local n=0
    while #items>1 do
        local nextLevel={}
        for i=1,#items,2 do
            local first,second=items[i],items[i+1]
            if second then
                n=n+1
                local key="@"..stage.."/"..n
                graph[key]={op=op,inputs={In1=first,In2=second}}
                first=key
            end
            nextLevel[#nextLevel+1]=first
        end
        items=nextLevel
    end
    return items[1]
end

function loadStudio(directory)
    local file=assert(io.open(directory.."/Flow Nodes.qplug","rb"))
    local source=file:read("*a"); file:close()
    local get=assert(load(source.."\nreturn compileVisual,catalog,categories,operations,fields,accepts,connectionIssue","@Flow Nodes.qplug","t",
        setmetatable({},{__index=_G})))
    compile,catalog,categories,operations,fields,accepts,connectionIssue=get()
    local nodes,properties,compatibility={},{},{}
    for _,category in ipairs(categories) do
        for _,name in ipairs(operations[category]) do
            local d,ports=catalog[name],{}
            for i,p in ipairs(d.ports) do
                local blocked={}
                for op in pairs(catalog) do
                    blocked[op]=connectionIssue(name,i,{op=op})
                end
                ports[i]={key="In"..i,label=p[1],kind=p[2],optional=p[3] or false,blocked=next(blocked) and blocked or nil}
            end
            nodes[#nodes+1]={name=name,category=category,kind=d.kind,ports=ports,fields=d.fields,help=d.help}
        end
    end
    for name,f in pairs(fields) do properties[name]={type=f[1],default=f[2],choices=f[1]=="enum" and f[3] or nil,min=f[1]=="integer" and f[3] or nil,max=f[4]} end
    for _,target in ipairs({"value","values","targets","fields","statement","interface"}) do
        local map={}
        for _,op in ipairs(nodes) do map[op.kind]=accepts(target,op.kind) end
        compatibility[target]=map
    end
    local graph=dofile(directory.."/room-status.lua")
    local example={format=formatName,name="Room Status",revision=0,nodes={}}
    local positions={{"Start",35,36},{"WhenPressed",300,36},{"Status",40,230},{"Message",40,425},{"SetStatus",570,225}}
    for _,pos in ipairs(positions) do
        local node=graph[pos[1]]
        node.id,node.x,node.y=table.unpack(pos)
        example.nodes[#example.nodes+1]=node
    end
    return {catalog=nodes,properties=properties,accepts=compatibility,example=example}
end

local function validateDocument(doc)
    assert(type(doc)=="table" and doc.format==formatName,"Choose a Flow Nodes automation file.")
    assert(type(doc.name)=="string" and type(doc.nodes)=="table","The automation file is incomplete.")
    assert(doc.revision==nil or (type(doc.revision)=="number" and math.tointeger(doc.revision) and doc.revision>=0),"Invalid plugin revision.")
    local count=0
    for key in pairs(doc.nodes) do
        assert(math.type(key)=="integer" and key>=1 and key<=#doc.nodes,"Nodes must be an ordered list.")
        count=count+1
    end
    assert(count==#doc.nodes,"The node list has a missing entry.")
    local graph,uses={},{}
    for i,n in ipairs(doc.nodes) do
        assert(type(n)=="table" and type(n.id)=="string" and n.id:match("^[%a%d_][%w_-]*$"),"Invalid node ID at position "..i)
        assert(not graph[n.id],"Duplicate node ID "..n.id)
        local d=assert(catalog[n.op],"Unknown operation in the automation.")
        assert(type(n.x)=="number" and type(n.y)=="number" and math.abs(n.x)<math.huge and math.abs(n.y)<math.huge,"A node has invalid coordinates.")
        assert(n.inputs==nil or type(n.inputs)=="table","Invalid connections for "..n.op)
        assert(n.fields==nil or type(n.fields)=="table","Invalid properties for "..n.op)
        assert(n.stage==nil or n.stage=="Program" or n.stage=="Shared" or n.stage=="Designer","Unknown execution stage.")
        for _,key in ipairs(d.fields) do
            local v=(n.fields or {})[key]
            if v~=nil then
                local kind=fields[key][1]
                assert(type(v)==((kind=="integer" or kind=="double") and "number" or "string"),"Invalid property "..key.." on "..n.op)
            end
        end
        graph[n.id]=n; uses[n.id]=0
    end
    for _,n in ipairs(doc.nodes) do
        local d=catalog[n.op]
        for pin,id in pairs(n.inputs or {}) do
            local index=type(pin)=="string" and tonumber(pin:match("^In(%d+)$"))
            assert(index and d.ports[index],"Unknown input on "..n.op)
            local from=assert(graph[id],"A wire on "..n.op.." refers to a missing node.")
            assert(accepts(d.ports[index][2],catalog[from.op].kind),n.op.." → "..d.ports[index][1].." cannot use "..from.op..".")
            uses[id]=uses[id]+1
        end
    end
    return graph,uses
end

function checkDocument(doc)
    validateDocument(doc)
    return true
end

local function graphIssues(doc,graph,uses)
    local needed,pending={},{}
    for _,n in ipairs(doc.nodes) do
        local kind=catalog[n.op].kind
        if kind=="control" or ((kind=="statement" or kind=="call") and uses[n.id]==0) then
            pending[#pending+1]=n.id
        end
    end
    while #pending>0 do
        local id=table.remove(pending)
        if not needed[id] then
            needed[id]=true
            for _,child in pairs(graph[id].inputs or {}) do pending[#pending+1]=child end
        end
    end
    local issues={}
    for _,n in ipairs(doc.nodes) do
        if needed[n.id] then
            for index,port in ipairs(catalog[n.op].ports) do
                local pin="In"..index
                local child=graph[(n.inputs or {})[pin]]
                local message
                if child then message=connectionIssue(n.op,index,child)
                elseif not port[3] then message=port[1].." needs a wire." end
                if message then
                    issues[#issues+1]={node=n.id,pin=pin,message=n.op.." → "..message}
                end
            end
        end
    end
    return issues
end

function diagnoseDocument(doc)
    local graph,uses=validateDocument(doc)
    return graphIssues(doc,graph,uses)
end

function buildDocument(doc)
    local graph,uses=validateDocument(doc)
    local issues=graphIssues(doc,graph,uses)
    if #issues>0 then error(issues[1].message,0) end
    local visiting,checked={},{}
    local function visit(id)
        if checked[id] then return end
        if visiting[id] then error("Wire cycle at "..graph[id].op..". Use a loop node for repetition.",0) end
        visiting[id]=true
        for _,source in pairs(graph[id].inputs or {}) do visit(source) end
        visiting[id],checked[id]=nil,true
    end
    local roots,sets={},{Program={},Shared={},Designer={},Interface={}}
    for _,n in ipairs(doc.nodes) do
        visit(n.id)
        local kind=catalog[n.op].kind
        if kind=="control" then table.insert(sets.Interface,n.id)
        elseif uses[n.id]==0 and (kind=="statement" or kind=="call") then table.insert(sets[n.stage or "Program"],n.id) end
    end
    for _,key in ipairs({"Program","Shared","Designer","Interface"}) do
        roots[key]=sequence(sets[key],key=="Interface" and "List" or "Sequence",graph,key)
    end
    if not next(roots) then error("Add an event, action or UCI control before running the automation.",0) end
    local revision=math.max(0,math.floor(tonumber(doc.revision) or 0))+1
    local source=compile(graph,roots,doc.name,revision)
    return {source=source,revision=revision}
end

function runDocument(doc)
    stopSimulation()
    return startSimulation(buildDocument(doc).source)
end
