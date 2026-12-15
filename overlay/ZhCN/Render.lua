-- Chinese text for PoB 2's stock SimpleGraphic engine (MIT).
-- Load this module BEFORE installing global localization hooks.
-- Native DrawString updates the active drawing color, including ^xRRGGBB
-- and ^0 .. ^9. Preserve those escapes inside the native text runs so
-- image glyphs inherit that exact color, even across line breaks.
local nativeDraw, nativeWidth, nativeCursor = DrawString, DrawStringWidth, DrawStringCursorIndex
local floor, max = math.floor, math.max
local render = {}
local grid = 32
local perPage = grid * grid
local utf8char = "[\128-\255][\128-\191]*"
local slots, textures = {}, {}
for page, row in ipairs(LoadModule("ZhCN/Glyphs")) do
    local index = (page - 1) * perPage
    for char in row:gmatch(utf8char) do
        slots[char] = index
        index = index + 1
    end
end

-- Keep textures alive for the lifetime of this module. Image handles
-- are renderer resources, so only load them during the first draw.
local function texture(page)
    local img = textures[page]
    if img == nil then
        img = NewImageHandle()
        img:Load(("ZhCN/Glyphs-%02d.png"):format(page), "CLAMP", "MIPMAP")
        if img.IsValid and img:IsValid() == false then img = false end
        textures[page] = img
    end
    return img
end

local function dpi()
    local scale = GetScreenScale and GetScreenScale() or 1
    return scale > 0 and scale or 1
end

-- ASCII runs are measured with the host's proportional fonts. For unsupported
-- characters leave SimpleGraphic's explicit Unicode code-point fallback intact.
local function layout(h, font, text, scale)
    local advance = max(1, floor(h * scale * 0.92 + 0.5)) / scale
    local rows, widest, lineStart = {}, 0, 1
    repeat
        local lineEnd = text:find("\n", lineStart, true) or #text + 1
        local line = text:sub(lineStart, lineEnd - 1)
        local runs = { start = lineStart, stop = lineEnd }
        local pen, start, nextChar = 0, 1, 1
        while start <= #line do
            local pos, last = line:find(utf8char, nextChar)
            local glyph = pos and line:sub(pos, last)
            local idx = glyph and slots[glyph]
            if not pos or idx then
                if start < (pos or #line+1) then
                    local chunk = line:sub(start, (pos or #line+1)-1)
                    local width = nativeWidth(h, font, chunk)
                    runs[#runs+1] = {start = start, text = chunk, x = pen, w = width}
                    pen = pen + width
                end
                if not pos then break end
                runs[#runs+1] = {start = pos, idx = idx, text = glyph, x = pen, w = advance}
                pen, start = pen + advance, last + 1
            end
            nextChar = last + 1
        end
        runs.w = pen
        rows[#rows+1] = runs
        widest = max(widest, pen)
        lineStart = lineEnd + 1
    until lineEnd > #text
    rows.w = widest
    return rows
end

-- Only cache short, repeated UI strings. Long pasted builds or notes must
-- not accumulate in the renderer cache. Scale changes invalidate all widths.
local cache, size, cachedScale = {}, 0, 0
local function shape(h, font, text, scale)
    if #text > 768 then return layout(h, font, text, scale) end
    if cachedScale ~= scale or size >= 1536 then
        cache, size, cachedScale = {}, 0, scale
    end
    local key = h .. "|" .. font .. "|" .. text
    local result = cache[key]
    if not result then
        result = layout(h, font, text, scale)
        cache[key], size = result, size + 1
    end
    return result
end

function render.width(h, font, text, ...)
    return shape(h, font, tostring(text), dpi()).w
end

local function alignX(x, w, align, scale)
    if align == "CENTER" or align == "RIGHT" then
        local sw = GetScreenSize() / scale
        x = align == "CENTER" and (x + (sw-w)/2) or (sw-w-x)
    elseif align == "CENTER_X" then
        x = x - w/2
    elseif align == "RIGHT_X" then
        x = x - w
    else
        return floor(x * scale + 0.5) / scale
    end
    return floor(x * scale) / scale
end

function render.draw(x, y, align, h, font, text, ...)
    local scale = dpi()
    local rows = shape(h, font, tostring(text), scale)
    local edge = max(1, floor(h * scale + 0.5)) / scale
    for k, runs in ipairs(rows) do
        local left = alignX(x, runs.w, align, scale)
        local top = floor((y + (k-1)*h) * scale) / scale
        for _, run in ipairs(runs) do
            local idx = run.idx
            local img = idx and texture(floor(idx / perPage) + 1)
            if img then
                local u, v = idx % grid, floor(idx / grid) % grid
                local pen = floor((left + run.x + (run.w - edge)/2)*scale + 0.5)/scale
                DrawImage(img, pen, top, edge, edge,
                    u/grid, v/grid, (u+1)/grid, (v+1)/grid)
            else
                nativeDraw(left + run.x, top, "LEFT", h, font, run.text, ...)
            end
        end
    end
end

-- SimpleGraphic returns a one-based byte offset, not a codepoint index.
-- Call only for the actual edit buffer; do not translate it before hit testing.
function render.cursor(h, font, text, cursorX, cursorY, ...)
    text = tostring(text)
    local rows = shape(h, font, text, dpi())
    local row = rows[math.min(#rows, max(1, math.ceil(cursorY/max(1,h))))]
    for _, run in ipairs(row) do
        if cursorX <= run.x + run.w then
            local offset = row.start + run.start - 1
            if run.idx then
                return offset + (cursorX <= run.x + run.w/2 and 0 or #run.text)
            elseif nativeCursor then
                return offset - 1 + nativeCursor(h, font, run.text, cursorX-run.x, 0, ...)
            else
                return offset
            end
        end
    end
    return row.stop
end

function render.hasGlyph(char)
    return slots[char] ~= nil
end

return render
