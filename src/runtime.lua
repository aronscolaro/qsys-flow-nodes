if Controls then
    -- Keep timers and sockets alive for the lifetime of this instance.
    FlowRuntime = {}
    local rt, C = FlowRuntime, Controls
    local role = nodeRole(Properties)
    local device = {}
    for _, f in ipairs(deviceFields) do
        device[f[1]] = property(Properties, f[2], (spec.device or defaults)[f[1]])
    end
    local function timer(name, handler)
        local t = Timer.New()
        rt[name] = t
        t.EventHandler = handler
        return t
    end
    local function trim(s) return (tostring(s or ""):match("^%s*(.-)%s*$")) end
    local function on(id, fn) C[id].EventHandler = fn end
    local receiveReply, receiveCommand
    local json
    if role ~= PLAYER then json = require("rapidjson") end
    local function decode(raw)
        if not raw or #raw > 16384 then return end
        local ok, msg = pcall(json.decode, raw)
        if ok and type(msg) == "table" and msg.protocol == "FlowNodes/1" then return msg end
    end

    if role ~= SELECTOR then
        local peer, buildAck, lastCommand = "", "", -1
        local boot = tostring(Timer.Now()) .. "/" .. tostring({})
        local actual, status, serial = "", "", 0
        local selectedSequence, observedAfter = 0, 0
        local selectDevice, refreshDevice
        local function reply(kind)
            if peer == "" then return end
            serial = serial + 1
            local msg = { protocol = "FlowNodes/1", session = peer, seq = serial, boot = boot,
                actual = actual, status = status, build = buildAck, confirmed = observedAfter, kind = kind }
            if kind == "build" or buildAck ~= "" then msg.device = device end
            if role == PLAYER then receiveReply(msg) else C.ActiveInput.String = json.encode(msg) end
        end
        local function report(value, message)
            actual, status = value or "", message or status
            observedAfter = selectedSequence
            C.ActualInput.String, C.DeviceStatus.String = actual, status
            reply("state")
        end
        receiveCommand = function(msg)
            if not msg or type(msg.session) ~= "string" or type(msg.seq) ~= "number" then return end
            if msg.kind == "hello" and msg.session ~= peer then
                peer, buildAck, lastCommand = msg.session, "", -1
                selectedSequence, observedAfter = 0, 0
            end
            if msg.session ~= peer or msg.seq <= lastCommand then return end
            lastCommand = msg.seq
            if msg.kind == "hello" then
                reply("state")
            elseif msg.kind == "build" then
                buildAck = tostring(msg.seq)
                reply("build")
            elseif msg.kind == "select" and type(msg.value) == "string" and #msg.value <= 128 then
                selectedSequence = msg.seq
                selectDevice(msg.value)
            end
        end

        if device.mode == DEMO then
            refreshDevice = function() report(trim(C.SimulatedInput.String), "Simulator") end
            on("SimulatedInput", refreshDevice)
            selectDevice = function(value)
                if C.IgnoreCommands.Boolean then return end
                C.SimulatedInput.String = value
                refreshDevice()
            end
            refreshDevice()
        elseif device.mode == PINS then
            refreshDevice = function()
                local value = trim(C.DeviceFeedback.String)
                report(value, value == "" and "Waiting for device feedback" or "Control pin feedback")
            end
            on("DeviceFeedback", refreshDevice)
            on("Report", refreshDevice)
            selectDevice = function(value)
                C.DeviceCommand.String = value
                C.SendCommand:Trigger()
            end
            refreshDevice()
        else
            local eol = ({ CR = "\r", LF = "\n", CRLF = "\r\n" })[device.ending]
            local mark = "{input}"
            local function split(template)
                local p = template:find(mark, 1, true)
                if p and not template:find(mark, p + #mark, true) and not template:find("[\r\n]") then
                    return template:sub(1, p - 1), template:sub(p + #mark)
                end
            end
            local sendHead, sendTail = split(device.command)
            local replyHead, replyTail = split(device.response)
            local socket, connected, buffer, lastSeen, discardLine
            local poll
            local function write(line)
                if not connected or not socket.IsConnected then return false end
                local ok = pcall(socket.Write, socket, line .. eol)
                if not ok then report("", "TCP write failed") end
                return ok
            end
            refreshDevice = function()
                if device.query ~= "" then write(device.query) end
            end
            selectDevice = function(value)
                if not connected then report("", "Display offline") return end
                if sendHead and write(sendHead .. value .. sendTail) then refreshDevice() end
            end
            local function readLine(line)
                if #line <= #replyHead + #replyTail or line:sub(1, #replyHead) ~= replyHead then return end
                if replyTail ~= "" and line:sub(-#replyTail) ~= replyTail then return end
                local value = trim(line:sub(#replyHead + 1, #line - #replyTail))
                if value ~= "" and #value <= 128 then
                    lastSeen = Timer.Now()
                    report(value, "TCP feedback")
                end
            end
            if not sendHead or not replyHead or not eol or device.query:find("[\r\n]") then
                report("", "Check the command and reply templates in Properties")
            elseif trim(device.host) == "" then
                report("", "Set TCP Host in Properties")
            else
                socket = TcpSocket.New()
                rt.socket = socket
                socket.ReconnectTimeout = 5
                poll = timer("poll", function()
                    if device.query ~= "" and lastSeen and Timer.Now() - lastSeen > device.poll * 3 then
                        lastSeen = nil
                        report("", "No recent display feedback")
                    end
                    refreshDevice()
                end)
                socket.EventHandler = function(s, event)
                    if event == TcpSocket.Events.Connected then
                        connected, buffer, lastSeen, discardLine = true, "", nil, false
                        report("", "Connected, waiting for feedback")
                        refreshDevice()
                        if device.query ~= "" then poll:Start(device.poll) end
                    elseif event == TcpSocket.Events.Data then
                        while s.BufferLength > 0 do
                            local chunk = s:Read(math.min(4096, s.BufferLength))
                            if not chunk or chunk == "" then break end
                            buffer = (buffer or "") .. chunk
                            local p = buffer:find(eol, 1, true)
                            while p do
                                if not discardLine then readLine(buffer:sub(1, p - 1)) end
                                discardLine = false
                                buffer = buffer:sub(p + #eol)
                                p = buffer:find(eol, 1, true)
                            end
                            if #buffer > 8192 then
                                discardLine = true
                                buffer = #eol > 1 and buffer:sub(1 - #eol) or ""
                                report("", "Display reply exceeds the line limit")
                            end
                        end
                    else
                        connected, buffer, lastSeen = false, "", nil
                        poll:Stop()
                        report("", "Display offline")
                    end
                end
                report("", "Connecting to display")
                local ok = pcall(socket.Connect, socket, trim(device.host), device.port)
                if not ok then report("", "Could not start the TCP connection") end
            end
        end
        if role == DISPLAY then
            C.ActiveInput.String = ""
            on("Command", function(c) receiveCommand(decode(c.String)) end)
        end
    end

    if role ~= DISPLAY then
        local session = tostring(os.time()) .. "/" .. tostring(Timer.Now()) .. "/" .. tostring({})
        local sequence, lastReply, lastSent = 0, nil, 0
        local displayBoot, lastSequence = nil, -1
        local pending, missed, buildRequest = nil, nil, nil
        local lastActual, displayStatus = "", ""
        local note, rows, rowErrors, invalid = "", {}, {}, nil
        local confirmTimer, buildTimer
        local function send(kind, value)
            sequence, lastSent = sequence + 1, Timer.Now()
            local msg = { protocol = "FlowNodes/1", kind = kind, session = session, seq = sequence, value = value }
            if role == PLAYER then receiveCommand(msg) else C.Command.String = json.encode(msg) end
        end
        local function render()
            local label
            for i = 1, LIMIT do
                local row, b = rows[i], C["Source" .. i]
                local valid = row and row[1] ~= "" and row[2] ~= "" and not rowErrors[i]
                b.Legend = row and row[1] or ""
                b.IsInvisible = not row or row[1] == "" or row[2] == ""
                b.IsDisabled = not valid or not lastReply
                b.Boolean = valid and lastActual ~= "" and row[2] == lastActual or false
                if b.Boolean then label = row[1] end
            end
            C.CurrentSource.String = label or (lastActual ~= "" and lastActual or "Unknown")
            local status = invalid or note
            if status == "" then status = pending and ("Waiting for " .. pending[1]) or displayStatus end
            C.SelectionStatus.String = status ~= "" and status or "Waiting for display node"
        end
        local function readRows()
            rows, rowErrors, invalid = {}, {}, nil
            local values = {}
            for i = 1, LIMIT do
                local original = (spec.rows or {})[i] or {}
                local label, value
                if role == SELECTOR then
                    label, value = trim(C["Label" .. i].String), trim(C["Value" .. i].String)
                else
                    label, value = original[1] or "", original[2] or ""
                end
                rows[i] = { label, value }
                if label ~= "" or value ~= "" then
                    if label == "" or value == "" then
                        rowErrors[i] = "Complete both fields on row " .. i
                    elseif #value > 128 or #label > 80 or value:find("[%c]") or label:find("[%c]") then
                        rowErrors[i] = "Check the label and input value on row " .. i
                    elseif values[value] then
                        rowErrors[i] = "Duplicate input value on row " .. i
                        rowErrors[values[value]] = rowErrors[i]
                    end
                    invalid = invalid or rowErrors[i]
                    values[value] = values[value] or i
                end
            end
            if not next(values) then invalid = "Add a source label and input value" end
            render()
        end
        local function cancelPending()
            pending = nil
            confirmTimer:Stop()
        end
        confirmTimer = timer("confirmation", function()
            confirmTimer:Stop()
            if pending then note, missed, pending = "No confirmation for " .. pending[1], pending, nil end
            render()
        end)
        local function choose(i)
            local row = rows[i]
            if rowErrors[i] or not lastReply or not row or row[1] == "" or row[2] == "" then render() return end
            note, missed, pending = "", nil, { row[1], row[2], sequence + 1, i }
            confirmTimer:Stop()
            confirmTimer:Start(math.max(1, math.min(60, C.Timeout.Value)))
            render()
            send("select", row[2])
        end

        receiveReply = function(msg)
            if not msg or msg.session ~= session or type(msg.seq) ~= "number" or type(msg.boot) ~= "string" then return end
            if displayBoot == msg.boot and msg.seq <= lastSequence then return end
            if displayBoot and displayBoot ~= msg.boot then
                cancelPending()
                missed, note = nil, ""
            end
            displayBoot, lastReply, lastSequence = msg.boot, Timer.Now(), msg.seq
            lastActual, displayStatus = msg.actual or "", msg.status or ""
            -- A heartbeat carries the last observed input. Only a device observation acknowledges a new request.
            if pending and msg.confirmed == pending[3] and lastActual == pending[2] then
                note = ""
                cancelPending()
            elseif missed and msg.confirmed == missed[3] and lastActual == missed[2] then
                note, missed = "", nil
            end
            render()
            if buildRequest and msg.build == buildRequest.token and type(msg.device) == "table" then
                local request = buildRequest
                buildRequest = nil
                buildTimer:Stop()
                local ok, err = pcall(saveExport, C, request, msg.device)
                if not ok then C.BuildStatus.String = "Export failed: " .. tostring(err) end
            end
        end
        for i = 1, LIMIT do
            on("Source" .. i, function() choose(i) end)
            if role == SELECTOR then
                local function edit()
                    if pending and pending[4] == i then cancelPending() end
                    note, missed = "", nil
                    readRows()
                end
                on("Label" .. i, edit)
                on("Value" .. i, edit)
            end
        end
        if role == SELECTOR then
            C.Command.String, C.GeneratedCode.String = "", ""
            C.BuildStatus.String = "Connect both flow pins, then generate the plugin."
            on("ActiveInput", function(c) receiveReply(decode(c.String)) end)
            buildTimer = timer("build", function()
                buildTimer:Stop()
                buildRequest = nil
                C.BuildStatus.String = "Display did not reply. Check both flow connections."
            end)
            on("Generate", function()
                if buildRequest then return end
                if pending then C.BuildStatus.String = "Wait for the current selection to finish." return end
                if invalid then C.BuildStatus.String = invalid return end
                local title = trim(C.PluginName.String)
                if title == "" or #title > 80 or title:find("[%c~]") then
                    C.BuildStatus.String = "Enter a plugin name of 1 to 80 characters without ~ or line breaks."
                    return
                end
                if not lastReply then C.BuildStatus.String = "Connect both flow pins before generating." return end
                C.GeneratedCode.String = ""
                C.BuildStatus.String = "Reading the connected display"
                buildRequest = { token = tostring(sequence + 1), name = title, rows = rows, timeout = C.Timeout.Value }
                buildTimer:Start(4)
                send("build")
            end)
        end
        readRows()
        send("hello")
        local heartbeat = timer("heartbeat", function()
            local now = Timer.Now()
            if lastReply and now - lastReply > 10 then
                lastReply, lastActual, displayStatus, lastSequence = nil, "", "Display node disconnected", -1
                cancelPending()
                note = ""
                render()
            end
            if not buildRequest and now - lastSent >= 1 then send("hello") end
        end)
        heartbeat:Start(3)
    end
end
