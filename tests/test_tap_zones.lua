local TAP = dofile((arg[0]:match('^(.*)/') or '.') .. '/../readerx.koplugin/zones/tap_zones.lua')
local p = TAP.ALREADER_REFERENCE
local tested = 0
local function eq(a,b,label)
    tested = tested + 1
    if a ~= b then error((label or 'assertion')..': expected '..tostring(b)..', got '..tostring(a)) end
end
local function source_zone(x,y,w,h)
    local r = y > h / 3 and 4 or 1
    if y > 2*h/3 then r = r + 3 end
    if x > w/3 then r = r + 1 end
    if x > 2*w/3 then r = r + 1 end
    return r
end
-- Small focused grid/boundary parity suite. Exhaustive audit is opt-in.
for _,size in ipairs({{9,9},{300,600},{601,719},{37,53}}) do
    local w,h = size[1],size[2]
    local xs={0,math.floor(w/3),math.floor(w/3)+1,math.floor(w*2/3),math.floor(w*2/3)+1,w-1}
    local ys={0,math.floor(h/3),math.floor(h/3)+1,math.floor(h*2/3),math.floor(h*2/3)+1,h-1}
    for i=1,#xs do
        eq(TAP.zone(xs[i],ys[i],w,h),source_zone(xs[i],ys[i],w,h),'cross boundary parity')
        eq(TAP.zone(xs[i],ys[#ys-i+1],w,h),source_zone(xs[i],ys[#ys-i+1],w,h),'reverse boundary parity')
    end
end
local centers={ {150,200}, {450,200}, {750,200}, {150,600}, {450,600}, {750,600}, {150,1000}, {450,1000}, {750,1000} }
local expected={ 'previous_page','quick_panel','next_page','previous_page','quick_panel','next_page','next_page','main_menu','next_page' }
for i,point in ipairs(centers) do
    local result=TAP.resolve(p,point[1],point[2],900,1200,'short',false)
    eq(result and result.zone,i,'zone center')
    eq(result and result.action,expected[i],'saved profile short action')
    local lr=TAP.resolve(p,point[1],point[2],900,1200,'long',false)
    eq(lr and lr.action,i==3 and 'sync_read_position' or nil,'saved profile long action')
end
eq(TAP.bar_action(p,'header',false),'sync_write_position')
eq(TAP.bar_action(p,'status',false),'system_brightness_dialog')
eq(TAP.bar_action(p,'header',true),nil)
eq(TAP.zone(300,400,900,1200),1,'boundaries retain left/top')
eq(TAP.zone(600,800,900,1200),5,'boundaries retain middle')
eq(TAP.zone(601,801,900,1200),9,'boundaries move right/bottom')
for _,v in ipairs({-1,900,math.huge,0/0}) do eq(TAP.zone(v,2,900,1200),nil,'reject x') end
for _,v in ipairs({-1,1200,math.huge,0/0}) do eq(TAP.zone(2,v,900,1200),nil,'reject y') end
for _,v in ipairs({0,-1,math.huge,0/0}) do eq(TAP.zone(2,2,v,1200),nil,'reject width') end
-- Existing numeric IDs and saved grid remain compatible. Newly exposed
-- local reader shortcuts are valid without touching the 3×3 geometry.
local shortcuts={
    [17]='table_of_contents',[18]='bookmarks',[19]='reading_settings',
    [20]='book_status',[21]='visual_styles',[22]='library',
    [23]='previous_chapter',[24]='next_chapter',
    [25]='history_back',[26]='history_forward',
    [27]='bookmark_toggle',[28]='bookmark_previous',[29]='bookmark_next',
    [30]='text_search',[31]='go_to_page',
}
for id,expected_action in pairs(shortcuts) do
    local changed={short={2,16,id,2,16,1,1,5,1}}
    eq(TAP.resolve(changed,750,200,900,1200,'short',false).action,
       expected_action,'new reader shortcut id '..id)
end
eq(TAP.resolve(p,750,200,900,1200,'short',true),nil,'modal intercept')
eq(TAP.resolve(p,750,200,900,1200,'double',false),nil,'unknown gesture fail closed')
local own={short={2,2,2,2,2,2,2,2,2},long={}}
eq(TAP.resolve(own,750,200,900,1200,'short',false).action,'previous_page','user configurable')
local bad={short={2,2,999,2,2,2,2,2,2}}
eq(TAP.resolve(bad,750,200,900,1200,'short',false),nil,'unknown action fail closed')
print('CROSSREADER_TAP_ZONES_PASS focused_checks='..tested..' originalAlReader3x3=true presetSaved=true modalGuard=true')
local s=TAP.normalizeSizes{left=20,right=40,top=15,bottom=25}
local xs,ys=TAP.boundaries(1000,1000,s)
eq(xs[2],200);eq(xs[3],600);eq(ys[2],150);eq(ys[3],750)
eq(TAP.zone(200,150,1000,1000,s),1)
eq(TAP.zone(201,151,1000,1000,s),5)
eq(TAP.zone(600,750,1000,1000,s),5)
eq(TAP.zone(601,751,1000,1000,s),9)
for _,size in ipairs{{600,800},{1236,1648},{1648,1236}} do
    local w,h=size[1],size[2]
    local x,y=TAP.boundaries(w,h,s)
    for r=1,3 do for c=1,3 do
        local px=math.floor((x[c]+x[c+1])/2)
        local py=math.floor((y[r]+y[r+1])/2)
        local index=(r-1)*3+c
        eq(TAP.zone(px,py,w,h,s),index)
        eq(TAP.resolve(p,px,py,w,h,"short",false,s).zone,index)
    end end
end
eq(TAP.setSize(s,"left",51),nil,"middle minimum")
eq(TAP.setSize(s,"left",4),nil,"edge minimum")
eq(TAP.setSize(s,"top",math.huge),nil)
eq(TAP.setSize(s,"unknown",30),nil)
eq(TAP.setSize(s,"left",50).left,50)
eq(TAP.setSize(s,"left",50).right,40)
eq(s.left,20,"no mutation")
local corrupt=TAP.normalizeSizes{left=80,right=80,top=15,bottom=0/0}
eq(corrupt.left,100/3)
eq(corrupt.right,100/3)
eq(corrupt.top,15)
eq(corrupt.bottom,100/3)
print("ReaderX custom zone sizes PASS, total checks="..tested)
