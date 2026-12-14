-- CrossReader visual typography profiles v1.
-- Pure Lua: validated values -> deterministic CSS, no page-count matching.
-- Never accepts raw CSS or an unvalidated font-name string.
local Styles={}
local function clone(v)
    if type(v)~='table' then return v end
    local t={}
    for k,val in pairs(v) do t[k]=clone(val) end
    return t
end
Styles.copy=clone
-- Publisher EPUBs disagree on epigraph markup. Keep a conservative default.
-- Broader matching is an explicit user choice, never a silent heuristic.
-- epub:type="epigraph" is a standardized structural semantic. CREngine
-- represents the parsed namespaced attribute as [type=epigraph] internally
-- (see its native html5.css footnotes/pagebreak handling). EPUB3 ARIA's
-- doc-epigraph role is also explicitly semantic, not a generic quotation.
local semantic={'.epigraph','[type~="epigraph"]','[role~="doc-epigraph"]'}
Styles.EPUB_EPIGRAPH_MODES={
    exact=semantic,
    common={'.epigraph','[type~="epigraph"]','[role~="doc-epigraph"]',
            '.epigraph1','.epigraph-1','.epigraph-text',
            '.epigraph_text','.epigraphText','.epigraph-block'},
    blockquotes={'.epigraph','[type~="epigraph"]','[role~="doc-epigraph"]',
                 '.epigraph1','.epigraph-1','.epigraph-text',
                 '.epigraph_text','.epigraphText','.epigraph-block',
                 'blockquote'},
}
Styles.EPUB_EPIGRAPH_ORDER={'exact','common','blockquotes'}
local function valid_mode(value)
    return value==nil or Styles.EPUB_EPIGRAPH_MODES[value]~=nil
end
function Styles.epubMode(profile)
    return profile.epub_epigraph_mode or 'exact'
end
function Styles.setEpubMode(profile,mode)
    if type(mode)~='string' or not Styles.EPUB_EPIGRAPH_MODES[mode] then
        return nil,'unknown EPUB epigraph matching mode'
    end
    local copy_profile=clone(profile)
    copy_profile.epub_epigraph_mode=mode
    local ok,reason=Styles.validate(copy_profile)
    if not ok then return nil,reason end
    return copy_profile
end
Styles.DEFAULT={
    version=1,
    paragraph={align='justify',indent=1.2,gap=0},
    heading={size=140,align='center',bold=true,italic=false,before=0.7,after=0.5,font=''},
    subtitle={size=108,align='center',bold=false,italic=true,before=0.3,after=0.3,font=''},
    epigraph={size=100,align='left',bold=false,italic=true,before=0.7,after=0.8,left=15,right=6,font=''},
    author={size=100,align='right',bold=true,italic=true,before=0.2,after=0,font=''},
}
Styles.PRESETS={
    classic=Styles.DEFAULT,
    compact={
        version=1,
        paragraph={align='justify',indent=1.0,gap=0},
        heading={size=125,align='center',bold=true,italic=false,before=0.4,after=0.3,font=''},
        subtitle={size=102,align='center',bold=false,italic=true,before=0.2,after=0.2,font=''},
        epigraph={size=94,align='left',bold=false,italic=true,before=0.3,after=0.4,left=10,right=4,font=''},
        author={size=94,align='right',bold=false,italic=true,before=0.1,after=0,font=''},
    },
}
local specs={
    paragraph={
        align={'enum',{'left','center','right','justify'}},
        indent={'number',0,4,0.1},gap={'number',0,2,0.1},
    },
    heading={
        size={'number',80,240,5},align={'enum',{'left','center','right'}},
        bold={'bool'},italic={'bool'},before={'number',0,3,0.1},
        after={'number',0,3,0.1},font={'font'},
        -- Optional v1 extension: old saved profiles omit it and inherit the
        -- publisher/KOReader chapter-break policy without migration.
        page_start={'enum',{'auto','always','grouped'}},
    },
    subtitle={
        size={'number',70,180,2},align={'enum',{'left','center','right'}},
        bold={'bool'},italic={'bool'},before={'number',0,3,0.1},
        after={'number',0,3,0.1},font={'font'},
    },
    epigraph={
        size={'number',70,170,2},align={'enum',{'left','center','right','justify'}},
        bold={'bool'},italic={'bool'},before={'number',0,3,0.1},
        after={'number',0,3,0.1},left={'number',0,35,1},
        right={'number',0,35,1},font={'font'},
    },
    author={
        size={'number',70,160,2},align={'enum',{'left','center','right'}},
        bold={'bool'},italic={'bool'},before={'number',0,3,0.1},
        after={'number',0,3,0.1},font={'font'},
    },
}
Styles.SPECS=specs
local function valid_font(v)
    return type(v)=='string' and #v<=96
        and not v:find('[%z\1-\31\127]')
        and not v:find("[;'\"\\{}<>]")
end
function Styles.validate(profile)
    if type(profile)~='table' or profile.version~=1 then
        return false,'unsupported profile version'
    end
    if not valid_mode(profile.epub_epigraph_mode) then
        return false,'unsupported EPUB epigraph matching mode'
    end
    for k in pairs(profile) do
        if k~='version' and k~='epub_epigraph_mode' and not specs[k] then
            return false,'unexpected style section'
        end
    end
    for section,fields in pairs(specs) do
        local t=profile[section]
        if type(t)~='table' then return false,'missing '..section end
        for key in pairs(t) do
            if not fields[key] then return false,'unexpected '..section..'.'..tostring(key) end
        end
        for field,spec in pairs(fields) do
            local v=t[field]
            if field=='page_start' and v==nil then
                -- Legacy profile v1: leave existing page breaks untouched.
            elseif spec[1]=='bool' then
                if type(v)~='boolean' then return false,'invalid '..field end
            elseif spec[1]=='font' then
                if not valid_font(v) then return false,'unsafe font family' end
            elseif spec[1]=='enum' then
                local found=false
                for _,item in ipairs(spec[2]) do if v==item then found=true;break end end
                if not found then return false,'invalid '..field end
            elseif spec[1]=='number' then
                if type(v)~='number' or v~=v or v==math.huge or v==-math.huge
                    or v<spec[2] or v>spec[3]
                    or math.abs(v/spec[4]-math.floor(v/spec[4]+0.5))>0.00001 then
                    return false,'out of bounds '..section..'.'..field
                end
            end
        end
    end
    return true
end
function Styles.set(profile,section,field,value)
    if not specs[section] or not specs[section][field] then
        return nil,'unknown style control'
    end
    local output=clone(profile)
    if section=='heading' and field=='page_start' and value=='inherit' then
        output.heading.page_start=nil
    else
        output[section][field]=value
    end
    local ok,reason=Styles.validate(output)
    if not ok then return nil,reason end
    return output
end
local function css_num(v)
    if v==math.floor(v) then return tostring(v) end
    return string.format('%.1f',v)
end
local function props(t,which)
    local out={}
    if which=='paragraph' then
        out[#out+1]='text-align: '..t.align..';'
        out[#out+1]='text-indent: '..css_num(t.indent)..'em;'
        out[#out+1]='margin-bottom: '..css_num(t.gap)..'em;'
    else
        out[#out+1]='font-size: '..css_num(t.size)..'%;'
        out[#out+1]='text-align: '..t.align..';'
        out[#out+1]='font-weight: '..(t.bold and 'bold' or 'normal')..';'
        out[#out+1]='font-style: '..(t.italic and 'italic' or 'normal')..';'
        out[#out+1]='margin-top: '..css_num(t.before)..'em;'
        out[#out+1]='margin-bottom: '..css_num(t.after)..'em;'
        if t.left then
            out[#out+1]='margin-left: '..css_num(t.left)..'%;'
            out[#out+1]='margin-right: '..css_num(t.right)..'%;'
        end
        if t.font~='' then out[#out+1]="font-family: '"..t.font.."';" end
    end
    return table.concat(out,' ')
end
local function rule(selector,text)
    return selector..' { '..text..' }\n'
end
-- CREngine can retain an earlier important declaration even when a
-- later selector is more specific. Put explicit pagination rules before
-- native tweaks, with exceptions before the general heading rule.
function Styles.breakCSS(profile,format)
    local mode=profile.heading.page_start
    if not mode then return '' end
    local out={}
    local value=mode=='auto' and 'auto' or 'always'
    if format=='fb2' then
        local main='body:not([name="notes"]):not([name="comments"]) '
        if mode=='grouped' then
            for _,selector in ipairs{'section > title + section > title',
                'section > title + epigraph + section > title',
                'section > title + title'} do
                out[#out+1]=rule(main..selector,'page-break-before: auto !important;')
            end
        end
        out[#out+1]=rule(main..'section > title','page-break-before: '..value..' !important;')
    elseif format=='epub' then
        if mode=='grouped' then
            out[#out+1]=rule('h1 + h1, h1 + h2, h2 + h1, h2 + h2','page-break-before: auto !important;')
        end
        out[#out+1]=rule('h1, h2','page-break-before: '..value..' !important;')
    end
    return table.concat(out)
end
function Styles.css(profile,format,omit_breaks)
    local ok,err=Styles.validate(profile)
    if not ok then return nil,err end
    if format~='fb2' and format~='epub' then return nil,'unsupported format' end
    local out={'/* CrossReader GUI styles v1; no page geometry parity. */\n'}
    local para=props(profile.paragraph,'paragraph')
    if format=='fb2' then
        -- A FB2 may have separate named note/comment bodies. Those contain
        -- section titles which CREEngine renders as run-ins, not chapters.
        -- Scoped selectors avoid corrupting footnote styles.
        local main='body:not([name="notes"]):not([name="comments"]) '
        out[#out+1]=rule(main..'section > p',para)
        out[#out+1]=rule(main..'section > title',props(profile.heading,'heading'))
        out[#out+1]=rule(main..'section > title p','text-indent: 0; text-align: '..profile.heading.align..';')
        out[#out+1]=rule(main..'section > subtitle',props(profile.subtitle,'subtitle'))
        out[#out+1]=rule(main..'section > subtitle p','text-indent: 0; text-align: '..profile.subtitle.align..';')
        out[#out+1]=rule(main..'section > epigraph',props(profile.epigraph,'epigraph'))
        out[#out+1]=rule(main..'section > epigraph p','text-indent: 0; text-align: '..profile.epigraph.align..';')
        out[#out+1]=rule(main..'section > epigraph text-author',props(profile.author,'author'))
    else
        -- EPUB marks epigraphs inconsistently. Modes are deliberately
        -- limited to a fixed selector allowlist: users pick "common" for
        -- frequent class variants or "blockquotes" to include all quotes.
        -- We never infer that a generic quote must be an epigraph.
        out[#out+1]=rule('body p',para)
        out[#out+1]=rule('h1',props(profile.heading,'heading'))
        out[#out+1]=rule('h2',props(profile.heading,'heading'))
        out[#out+1]=rule('h3, h4, h5, h6',props(profile.subtitle,'subtitle'))
        local selectors=Styles.EPUB_EPIGRAPH_MODES[Styles.epubMode(profile)]
        local inner,signature={},{}
        for _,selector in ipairs(selectors) do
            inner[#inner+1]=selector..' p'
            signature[#signature+1]=selector..' .text-author'
            signature[#signature+1]=selector..' .author'
        end
        out[#out+1]=rule(table.concat(selectors,', '),props(profile.epigraph,'epigraph'))
        out[#out+1]=rule(table.concat(inner,', '),
            'text-indent: 0; text-align: '..profile.epigraph.align..';')
        out[#out+1]=rule(table.concat(signature,', '),props(profile.author,'author'))
    end
    local result=(omit_breaks and '' or Styles.breakCSS(profile,format))..table.concat(out)
    if #result>4096 then return nil,'generated stylesheet too large' end
    return result
end
return Styles
