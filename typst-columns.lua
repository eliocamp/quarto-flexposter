local function raw(s) return pandoc.RawBlock("typst", s) end

-- Typst helpers, emitted once before the first layout
local HELPER = [==[
#let __box(b, height, fit: false) = {
  let s = b.style
  let bw = s.border-width
  let stroke = if bw == 0pt { none } else { bw + s.border-color }
  let cells = ()
  if b.title != none {
    cells.push(grid.cell(fill: s.title-background, inset: s.title-padding)[
      #set text(fill: s.title-color, size: s.title-font-size, weight: s.title-weight)
      #b.title
    ])
  }
  cells.push(grid.cell(inset: s.padding, align: s.align)[
    #set text(fill: s.color, size: s.font-size)
    #b.body
  ])
  let rows = if fit { () } else if b.title == none { (1fr,) } else { (auto, 1fr) }
  block(width: 100%, height: height, fill: s.background, stroke: stroke,
        radius: s.border-radius, clip: true, breakable: false, inset: 0pt,
        grid(columns: (1fr,), rows: rows, ..cells))
}

#let __colrows(widths, gutter, row-gutter, cols) = layout(size => context {
  let g = gutter.to-absolute()
  let rg = row-gutter.to-absolute()
  let n = cols.len()
  let avail = size.width - g * (n - 1)

  let fixed = 0pt
  let frs = 0.0
  for w in widths {
    if type(w) == fraction { frs += w / 1fr } else { fixed += w.to-absolute() }
  }
  let unit = if frs > 0 { (avail - fixed) / frs } else { 0pt }
  let ws = widths.map(w => if type(w) == fraction { unit * (w / 1fr) } else { w.to-absolute() })

  // height share per box: given ratio, otherwise equal split of the remainder
  let ratios = cols.map(col => {
    let spec = col.map(b => b.ratio).filter(r => r != none).sum(default: 0.0)
    let free = col.filter(b => b.ratio == none).len()
    let share = if free > 0 { calc.max(1.0 - spec, 0.0) / free } else { 0.0 }
    col.map(b => if b.ratio == none { share } else { b.ratio })
  })

  // height each column needs so that every box fits its share
  let need = range(n).map(j => {
    let col = cols.at(j)
    let gaps = rg * (col.len() - 1)
    let m = range(col.len()).map(i => {
      let p = ratios.at(j).at(i)
      if p > 0 {
        measure(box(width: ws.at(j), __box(col.at(i), auto, fit: true))).height / p
      } else { 0pt }
    }).fold(0pt, calc.max)
    m + gaps
  })
  let H = need.fold(0pt, calc.max)

  let cells = range(n).map(j => {
    let col = cols.at(j)
    let gaps = rg * (col.len() - 1)
    stack(dir: ttb, spacing: rg, ..range(col.len()).map(i =>
      __box(col.at(i), ratios.at(j).at(i) * (H - gaps))))
  })
  grid(columns: ws, column-gutter: g, ..cells)
})
]==]

local helper_emitted = false

-- Style properties (CSS-like names) and built-in defaults, as raw values
local DEFAULTS = {
  ["background"]       = "white",
  ["color"]            = "black",
  ["border-width"]     = "1pt",
  ["border-color"]     = "black",
  ["border-radius"]    = "4pt",
  ["padding"]          = "10pt",
  ["align"]            = "top + left",
  ["font-size"]        = "1em",
  ["title-background"] = "luma(70)",
  ["title-color"]      = "white",
  ["title-padding"]    = "8pt",
  ["title-font-size"]  = "1.2em",
  ["title-weight"]     = "bold",
}
local COLOUR = { ["background"]=true, ["color"]=true, ["border-color"]=true,
                 ["title-background"]=true, ["title-color"]=true }
local LENGTH = { ["border-width"]=true, ["border-radius"]=true,
                 ["padding"]=true, ["title-padding"]=true }

-- value translation: CSS-style input -> Typst expression
local function to_typst(prop, v)
  v = v:match("^%s*(.-)%s*$")
  if COLOUR[prop] then
    local hex = v:match("^#(%x+)$")
    if hex and (#hex == 3 or #hex == 6 or #hex == 8) then
      return 'rgb("#' .. hex .. '")'
    end
  elseif LENGTH[prop] then
    if v:match("^[%d%.]+$") then return v .. "pt" end
    local px = v:match("^([%d%.]+)px$")
    if px then return tostring(tonumber(px) * 0.75) .. "pt" end
  elseif prop == "title-weight" then
    if v:match("^%a+$") then return '"' .. v .. '"' end
  end
  return v
end

-- style layers: DEFAULTS < YAML box-defaults < class rules (hook) < column < row
local user_defaults = {}

local function class_style(el)
  return {}   -- hook: a future CSS reader returns a property table for el.classes
end

local function style_from_attrs(attrs)
  local t = {}
  for k, _ in pairs(DEFAULTS) do
    if attrs[k] then t[k] = attrs[k] end
  end
  return t
end

local function resolve(...)
  local out = {}
  for k, v in pairs(DEFAULTS) do out[k] = v end
  for _, layer in ipairs({ user_defaults, ... }) do
    for k, v in pairs(layer) do out[k] = v end
  end
  return out
end

local function style_literal(s)
  local parts = {}
  for k, v in pairs(s) do
    table.insert(parts, k .. ": " .. to_typst(k, v))
  end
  return "(" .. table.concat(parts, ", ") .. ")"
end

-- layout helpers
local function to_fr(w)
  if not w then return "1fr" end
  local n = w:match("^([%d%.]+)%%$")
  if n then return n .. "fr" end
  return w
end

local function parse_ratio(h)
  if not h then return nil end
  local n = h:match("^([%d%.]+)%%$")
  if n then return tonumber(n) / 100 end
  io.stderr:write("typst-columns: row height must be a percentage, got '" .. h .. "'\n")
  return nil
end

local function has_class(el, c)
  return el.t == "Div" and el.classes:includes(c)
end

-- a leading heading becomes the title; everything else is the body
local function box_from(content, style, ratio)
  local title, body = nil, content
  if #content > 0 and content[1].t == "Header" then
    title = pandoc.Plain(content[1].content)
    body = pandoc.List()
    for i = 2, #content do body:insert(content[i]) end
  end
  return { title = title, body = body, style = style, ratio = ratio }
end

local function boxes_from_rows(rows_div, parent_layers)
  local boxes = {}
  for _, r in ipairs(rows_div.content) do
    if has_class(r, "row") then
      local style = resolve(table.unpack(parent_layers),
        class_style(r), style_from_attrs(r.attributes))
      table.insert(boxes, box_from(r.content, style, parse_ratio(r.attributes["height"])))
    end
  end
  return boxes
end

local function column_spec(col)
  local a = col.attributes
  local layers = { class_style(col), style_from_attrs(a) }
  local boxes = {}
  if #col.content == 1 and has_class(col.content[1], "rows") then
    boxes = boxes_from_rows(col.content[1], layers)
  end
  if #boxes == 0 then
    boxes = { box_from(col.content, resolve(table.unpack(layers)), nil) }
  end
  return { width = to_fr(a["width"]), boxes = boxes }
end

local function emit(specs, gutter, row_gutter, bleed)
  local widths = {}
  for _, s in ipairs(specs) do table.insert(widths, s.width) end

  local out = pandoc.List()
  if not helper_emitted then
    out:insert(raw(HELPER))      -- must stay outside any [ ] block, or its scope is lost
    helper_emitted = true
  end

  local pad_args = {}
  if bleed and bleed.x then
    table.insert(pad_args, "x: -(" .. to_typst("padding", bleed.x) .. ")")
  end
  if bleed and bleed.top then
    table.insert(pad_args, "top: -(" .. to_typst("padding", bleed.top) .. ")")
  end
  local padded = #pad_args > 0
  if padded then
    out:insert(raw("#pad(" .. table.concat(pad_args, ", ") .. ")["))
  end

  out:insert(raw("#__colrows((" .. table.concat(widths, ", ") .. ",), " ..
    gutter .. ", " .. row_gutter .. ", ("))
  for _, s in ipairs(specs) do
    out:insert(raw("("))
    for _, b in ipairs(s.boxes) do
      local head = "(ratio: " .. (b.ratio and tostring(b.ratio) or "none") ..
        ", style: " .. style_literal(b.style) .. ", title: "
      if b.title then
        out:insert(raw(head .. "["))
        out:insert(b.title)
        out:insert(raw("], body: ["))
      else
        out:insert(raw(head .. "none, body: ["))
      end
      out:extend(b.body)
      out:insert(raw("]),"))
    end
    out:insert(raw("),"))
  end
  out:insert(raw("))"))

  if padded then out:insert(raw("]")) end
  return out
end

local function Meta(m)
  local bd = m["box-defaults"]
  if bd then
    for k, v in pairs(bd) do
      if DEFAULTS[k] then user_defaults[k] = pandoc.utils.stringify(v) end
    end
  end
end

local function Div(el)
  if not quarto.doc.is_format("typst") then return nil end
  local a = el.attributes

  if has_class(el, "columns") then
    local specs = {}
    for _, c in ipairs(el.content) do
      if has_class(c, "column") then table.insert(specs, column_spec(c)) end
    end
    if #specs == 0 then return nil end
    local g = to_typst("padding", a["gutter"] or "1em")
    local rg = a["row-gutter"] and to_typst("padding", a["row-gutter"]) or g
    return emit(specs, g, rg, { x = a["bleed"], top = a["bleed-top"] })

  elseif has_class(el, "rows") then   -- standalone: a single column of boxes
    local boxes = boxes_from_rows(el, { class_style(el) })
    if #boxes == 0 then return nil end
    local g = to_typst("padding", a["gutter"] or "0.5em")
    return emit({ { width = "1fr", boxes = boxes } }, g, g)
  end
end

return {
  { Meta = Meta },
  { traverse = "topdown", Div = Div },
}