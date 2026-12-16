"""ReaderX Suite-specific device naming on the pinned Deluxe-Sync version.
Standalone upstream remains unchanged; every anchor must match exactly.
"""
from pathlib import Path
import json

def patch(files, root: Path):
    prefix='deluxe-sync.koplugin/'
    files[prefix+'ReaderXDevice.lua']=(root/'readerx.koplugin/readerxdevice.lua').read_bytes()
    key=prefix+'main.lua'
    code=files[key].decode('utf-8')
    def one(old,new,count=1):
        nonlocal code
        assert code.count(old)==count, (old,code.count(old),count)
        code=code.replace(old,new)
    one('local Device = require("device")\n',
        'local Device = require("device")\nlocal ReaderXDevice = require("ReaderXDevice")\n')
    needle='function ProgressSyncDeluxe:getDeviceRegistrationPayload()'
    one(needle,'''function ProgressSyncDeluxe:getReaderXDeviceName()
    return ReaderXDevice.get(G_reader_settings, Device.model)
end

local function readerXSource(result)
    return ReaderXDevice.normalize(result and result.device) or _("Unknown device")
end

local function readerXSourceNames(group, with_server)
    local names, seen = {}, {}
    for _, result in ipairs(group.servers or {}) do
        local label = readerXSource(result)
        if with_server then label = label .. " · " .. serverLabel(result.server) end
        if not seen[label] then
            seen[label] = true
            table.insert(names, label)
        end
    end
    if #names == 0 then return _("Unknown device") end
    return table.concat(names, " + ")
end

'''+needle)
    one('display_name = tostring(Device.model or "KOReader device"),',
        'display_name = self:getReaderXDeviceName(),')
    one('device = Device.model,','device = self:getReaderXDeviceName(),',3)
    one('text = _("THIS DEVICE"),','text = _("THIS DEVICE") .. "\\n" .. self:getReaderXDeviceName(),',3)
    one('local remote_card_height = math.max(50, math.floor(Device.screen:getHeight() * 0.075))',
        'local remote_card_height = math.max(80, math.floor(Device.screen:getHeight() * 0.12))')
    old='''        local names = {}
        for server_index, result_item in ipairs(group.servers) do
            table.insert(names, serverLabel(result_item.server))
        end
        local timestamp = tonumber(group.timestamp) or 0
        local stamp = timestamp > 0 and os.date("%Y-%m-%d %H:%M", timestamp) or _("Unknown date")
        local label = T(_("%1\\n%2 — %3"), stamp, formatPercent(group.percentage), table.concat(names, " + "))'''
    one(old,'''        local timestamp = tonumber(group.timestamp) or 0
        local stamp = timestamp > 0 and os.date("%Y-%m-%d %H:%M", timestamp) or _("Unknown date")
        local label = stamp .. " — " .. formatPercent(group.percentage) .. "\\n" .. readerXSourceNames(group, true)''')
    one('    addRemoteRow(_("Server"), server_names)',
        '    addRemoteRow(_("Server"), server_names)\n    addRemoteRow(_("Source device"), readerXSourceNames(self.preview.remote, #names > 1))')
    one('text = _("CONFIRMED POSITION"),',
        'text = _("CONFIRMED POSITION") .. "\\n" .. readerXSourceNames(self.preview.remote, false),')
    # Explicit silent ReaderX receive gets every native result, not the
    # timestamp-based automatic policy. Normal and periodic pulls unchanged.
    one('function ProgressSyncDeluxe:pullAll(interactive)',
        """function ProgressSyncDeluxe:readerXQuietPull(callback)
    return self:pullAll(false, callback)
end

function ProgressSyncDeluxe:pullAll(interactive, readerx_callback)""")
    one('        if interactive then UIManager:show(InfoMessage:new{ text = _("No enabled sync servers could be queried.") }) end\n        return',
        '        if readerx_callback then readerx_callback({})\n        elseif interactive then UIManager:show(InfoMessage:new{ text = _("No enabled sync servers could be queried.") }) end\n        return')
    one('                    if interactive then\n                        logger.dbg("Deluxe-Sync: building Sync Card with", #results, "results")',
        '                    if readerx_callback then\n                        readerx_callback(results)\n                    elseif interactive then\n                        logger.dbg("Deluxe-Sync: building Sync Card with", #results, "results")')
    one('function ProgressSyncDeluxe:applyRemotePosition(group)\n    if not group then return end',
        """function ProgressSyncDeluxe:applyRemotePosition(group)
    if not group then return end
    local target = group.readerx_target
    if target then
        local events = {page="GotoPage", xpointer="GotoXPointer", percent="GotoPercent"}
        local event = events[target.kind]
        if event then self.ui:handleEvent(Event:new(event, target.value)) end
        return
    end""")
    files[key]=code.encode('utf-8')
    # Other optional uploads use the same local display name, while keeping
    # their existing device_id and real hardware model for registration.
    for filename in ('AnnotationSync.lua','SettingsBackupSync.lua','VocabularySync.lua'):
        key=prefix+filename
        code=files[key].decode('utf-8')
        old='device = tostring(Device.model or "KOReader device"),'
        assert code.count(old)==1,filename
        files[key]=code.replace(old,'device = owner:getReaderXDeviceName(),').encode('utf-8')
    key=prefix+'SettingsBackupAdapter.lua'
    code=files[key].decode('utf-8')
    anchor='    device_id = true,'
    assert code.count(anchor)==1
    files[key]=code.replace(anchor,anchor+'\n    readerx_device_name = true,').encode('utf-8')
    for lang,value in [('ru','Устройство-источник'),('en','Source device')]:
        key=prefix+'i18n/'+lang+'.json'
        catalog=json.loads(files[key])
        catalog['Source device']=value
        files[key]=(json.dumps(catalog,ensure_ascii=False,indent=2)+'\n').encode()
