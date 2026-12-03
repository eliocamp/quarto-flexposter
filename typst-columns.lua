local function raw(s) return pandoc.RawBlock("typst", s) end
local function warn(m) io.stderr:write("typst-columns: " .. m .. "\n") end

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

// widths: none (free), ratio (share of available), or absolute length
#let __widths(children, total, g) = {
  let n = children.len()
  let avail = total - g * (n - 1)
  let taken = 0pt
  let free = 0
  for c in children {
    if c.width == none { free += 1 }
    else if type(c.width) == ratio { taken += avail * (c.width / 100%) }
    else { taken += c.width.to-absolute() }
  }
  let each = if free > 0 { calc.max(avail - taken, 0pt) / free } else { 0pt }
  children.map(c => if c.width == none { each } else if type(c.width) == ratio { avail * (c.width / 100%) } else { c.width.to-absolute() })
}

// vertical shares: given ratio, otherwise equal split of the remainder
#let __shares(children) = {
  let spec = children.map(c => c.share).filter(r => r != none).sum(default: 0.0)
  let free = children.filter(c => c.share == none).len()
  let rest = if free > 0 { calc.max(1.0 - spec, 0.0) / free } else { 0.0 }
  children.map(c => if c.share == none { rest } else { c.share })
}

// height a node needs at width w so that every box fits its share
#let __need(n, w) = {
  if n.kind == "box" {
    measure(box(width: w, __box(n, auto, fit: true))).height
  } else if n.kind == "h" {
    let ws = __widths(n.children, w, n.gutter.to-absolute())
    range(n.children.len()).map(i => __need(n.children.at(i), ws.at(i))).fold(0pt, calc.max)
  } else {
    let g = n.gutter.to-absolute()
    let sh = __shares(n.children)
    let gaps = g * (n.children.len() - 1)
    let m = range(n.children.len()).map(i => if sh.at(i) > 0 { __need(n.children.at(i), w) / sh.at(i) } else { 0pt }).fold(0pt, calc.max)
    m + gaps
  }
}

#let __render(n, w, h) = {
  if n.kind == "box" {
    __box(n, h)
  } else if n.kind == "h" {
    let g = n.gutter.to-absolute()
    let ws = __widths(n.children, w, g)
    grid(columns: ws, column-gutter: g,
      ..range(n.children.len()).map(i => __render(n.children.at(i), ws.at(i), h)))
  } else {
    let g = n.gutter.to-absolute()
    let sh = __shares(n.children)
    let gaps = g * (n.children.len() - 1)
    stack(dir: ttb, spacing: g,
      ..range(n.children.len()).map(i => __render(n.children.at(i), w, sh.at(i) * (h - gaps))))
  }
}

#let __layout(root, height: auto) = layout(size => context {
  let w = size.width
  let h = if height == auto { __need(root, w) } else if type(height) == ratio { size.height * (height / 100%) } else { height.to-absolute() }
  __render(root, w, h)
})
]==]

-- ---------------------------------------------------------------- styles
local DEFAULTS = {
  ["background"] = "white", ["color"] = "black",
  ["border-width"] = "1pt", ["border-color"] = "black", ["border-radius"] = "4pt",
  ["padding"] = "10pt", ["align"] = "top + left", ["font-size"] = "1em",
  ["title-background"] = "luma(70)", ["title-color"] = "white",
  ["title-padding"] = "8pt", ["title-font-size"] = "1.2em", ["title-weight"] = "bold",
}
local COLOUR = { ["background"]=true, ["color"]=true, ["border-color"]=true,
                 ["title-background"]=true, ["title-color"]=true }
local LENGTH = { ["border-width"]=true, ["border-radius"]=true,
                 ["padding"]=true, ["title-padding"]=true }

local function to_typst(prop, v)
  v = v:match("^%s*(.-)%s*$")
  if COLOUR[prop] then
    local hex = v:match("^#(%x+)$")
    if hex and (#hex == 3 or #hex == 6 or #hex == 8) then return 'rgb("#' .. hex .. '")' end
  elseif LENGTH[prop] or prop == "padding" then
    if v:match("^[%d%.]+$") then return v .. "pt" end
    local px = v:match("^([%d%.]+)px$")
    if px then return tostring(tonumber(px) * 0.75) .. "pt" end
  elseif prop == "title-weight" then
    if v:match("^%a+$") then return '"' .. v .. '"' end
  end
  return v
end

local user_defaults = {}
local default_gutter = "0.5em"

local function class_style(el) return {} end   -- hook for a future CSS reader

local function style_from_attrs(attrs)
  local t = {}
  for k, _ in pairs(DEFAULTS) do if attrs[k] then t[k] = attrs[k] end end
  return t
end

local function concat(a, b)
  local out = {}
  for _, v in ipairs(a) do table.insert(out, v) end
  for _, v in ipairs(b) do table.insert(out, v) end
  return out
end

-- layers: list of property tables, later layers win
local function resolve(layers)
  local out = {}
  for k, v in pairs(DEFAULTS) do out[k] = v end
  for k, v in pairs(user_defaults) do out[k] = v end
  for _, layer in ipairs(layers) do
    for k, v in pairs(layer) do out[k] = v end
  end
  return out
end

local function style_literal(s)
  local parts = {}
  for k, v in pairs(s) do table.insert(parts, k .. ": " .. to_typst(k, v)) end
  return "(" .. table.concat(parts, ", ") .. ")"
end

-- ---------------------------------------------------------------- tree emission
local function is_pct(v) return v and v:match("^[%d%.]+%%$") ~= nil end

local function parse_ratio(v)
  if not v then return nil end
  local n = v:match("^([%d%.]+)%%$")
  if n then return tonumber(n) / 100 end
  warn("expected a percentage for a share, got '" .. v .. "'")
  return nil
end

local function emit_node(n, parent, gutter, out)
  local width, share = "none", "none"
  if parent == "h" then
    width = n.spec and to_typst("padding", n.spec) or "none"
  elseif parent == "v" then
    local r = parse_ratio(n.spec)
    share = r and tostring(r) or "none"
  end
  local head = '(kind: "' .. n.kind .. '", width: ' .. width .. ", share: " .. share
  if n.kind == "box" then
    local sl = style_literal(n.style)
    if n.title then
      out:insert(raw(head .. ", style: " .. sl .. ", title: ["))
      out:insert(n.title)
      out:insert(raw("], body: ["))
    else
      out:insert(raw(head .. ", style: " .. sl .. ", title: none, body: ["))
    end
    out:extend(n.body)
    out:insert(raw("]),"))
  else
    out:insert(raw(head .. ", gutter: " .. gutter .. ", children: ("))
    for _, c in ipairs(n.children) do emit_node(c, n.kind, gutter, out) end
    out:insert(raw(")),"))
  end
end

local function emit_root(node, attrs, height, gutter, out)
  local g = to_typst("padding", attrs["gutter"] or gutter)
  local pad_args = {}
  if attrs["bleed"] then
    table.insert(pad_args, "x: -(" .. to_typst("padding", attrs["bleed"]) .. ")")
  end
  if attrs["bleed-top"] then
    table.insert(pad_args, "top: -(" .. to_typst("padding", attrs["bleed-top"]) .. ")")
  end
  if #pad_args > 0 then out:insert(raw("#pad(" .. table.concat(pad_args, ", ") .. ")[")) end
  out:insert(raw("#__layout("))
  emit_node(node, nil, g, out)
  out:insert(raw("height: " .. (height and to_typst("padding", height) or "auto") .. ")"))
  if #pad_args > 0 then out:insert(raw("]")) end
end

-- ---------------------------------------------------------------- heading syntax
local AX_DEFAULT = { P = "height", S = "width",  unit_kind = "v", band_kind = "h" }
local AX_SWAP    = { P = "width",  S = "height", unit_kind = "h", band_kind = "v" }

local function is_h1(b) return b.t == "Header" and b.level == 1 end

local function parse_run(blocks, ax)
  local bands = {}
  local band, unit, box

  local function new_band()
    band = { units = {}, attrs = {} }
    table.insert(bands, band)
    unit, box = nil, nil
  end

  local function collect(h)
    for _, k in ipairs({ "gutter", "bleed", "bleed-top" }) do
      if h.attributes[k] and not band.attrs[k] then band.attrs[k] = h.attributes[k] end
    end
  end

  local function new_unit(h, group)
    unit = { s_spec = h and h.attributes[ax.S] or nil, group = group, boxes = {}, layers = {} }
    table.insert(band.units, unit)
    box = nil
    if h then
      collect(h)
      local p = h.attributes[ax.P]
      if p and (group or not is_pct(p)) and not band.p_size then band.p_size = p end
    end
  end

  local function new_box(h, layers)
    local p = h.attributes[ax.P]
    box = {
      kind = "box",
      title = (#h.content > 0) and pandoc.Plain(h.content) or nil,
      body = pandoc.List(),
      style = resolve(concat(layers, { class_style(h), style_from_attrs(h.attributes) })),
      p_pct = is_pct(p) and p or nil,
    }
    table.insert(unit.boxes, box)
  end

  local function add_block(b)
    if not box then
      if not unit then new_unit(nil, false) end
      box = { kind = "box", title = nil, body = pandoc.List(), style = resolve(unit.layers) }
      table.insert(unit.boxes, box)
    end
    box.body:insert(b)
  end

  local function start_heading(h)
    local a = h.attributes
    local empty = #h.content == 0
    local stack = h.classes:includes("stack")
    if empty and stack then
      new_unit(h, true)
      unit.layers = { class_style(h), style_from_attrs(a) }
      return
    end
    local joins = false
    if unit then
      if stack then
        joins = true
      elseif unit.group and not empty and a[ax.S] == nil and not h.classes:includes("column") then
        joins = true
      end
    elseif stack then
      warn(".stack heading with nothing to stack onto; starting a new column")
    end
    if joins then collect(h) else new_unit(h, false) end
    new_box(h, unit.layers)
  end

  new_band()
  for _, b in ipairs(blocks) do
    if b.t == "HorizontalRule" then new_band()
    elseif is_h1(b) then start_heading(b)
    else add_block(b) end
  end
  return bands
end

local function build_nodes(bands, ax)
  local out = {}
  for _, band in ipairs(bands) do
    local children = {}
    for _, u in ipairs(band.units) do
      if #u.boxes == 0 then
        warn("empty stack group dropped")
      elseif #u.boxes == 1 then
        u.boxes[1].spec = u.s_spec
        table.insert(children, u.boxes[1])
      else
        for _, b in ipairs(u.boxes) do b.spec = b.p_pct end
        table.insert(children, { kind = ax.unit_kind, children = u.boxes, spec = u.s_spec })
      end
    end
    if #children > 0 then
      table.insert(out, { kind = ax.band_kind, children = children,
                          spec = band.p_size, attrs = band.attrs })
    end
  end
  return out
end

local function poster_run(blocks, swap)
  local ax = swap and AX_SWAP or AX_DEFAULT
  local nodes = build_nodes(parse_run(blocks, ax), ax)
  local out = pandoc.List()
  if #nodes == 0 then return out end
  if swap then
    local attrs = {}
    for _, n in ipairs(nodes) do
      for k, v in pairs(n.attrs) do attrs[k] = attrs[k] or v end
    end
    emit_root({ kind = "h", children = nodes }, attrs, nil, default_gutter, out)
  else
    for _, n in ipairs(nodes) do
      emit_root(n, n.attrs, n.spec, default_gutter, out)
    end
  end
  return out
end

-- ---------------------------------------------------------------- explicit divs (fallback)
local function has_cls(el, c) return el.t == "Div" and el.classes:includes(c) end
local function is_layout_div(b) return has_cls(b, "columns") or has_cls(b, "rows") end

local function box_from_blocks(content, style, spec)
  local title, body = nil, content
  if #content > 0 and content[1].t == "Header" then
    title = pandoc.Plain(content[1].content)
    body = pandoc.List()
    for i = 2, #content do body:insert(content[i]) end
  end
  return { kind = "box", title = title, body = body, style = style, spec = spec }
end

local function boxes_from_rows(rows_div, layers)
  local boxes = {}
  for _, r in ipairs(rows_div.content) do
    if has_cls(r, "row") then
      local ra = r.attributes
      local st = resolve(concat(layers, { class_style(r), style_from_attrs(ra) }))
      table.insert(boxes, box_from_blocks(r.content, st, ra["height"]))
    end
  end
  return boxes
end

local function node_from_column(col)
  local a = col.attributes
  local layers = { class_style(col), style_from_attrs(a) }
  local boxes = {}
  if #col.content == 1 and has_cls(col.content[1], "rows") then
    boxes = boxes_from_rows(col.content[1], layers)
  end
  if #boxes == 0 then
    boxes = { box_from_blocks(col.content, resolve(layers), nil) }
  end
  if #boxes == 1 then
    boxes[1].spec = a["width"]
    return boxes[1]
  end
  return { kind = "v", children = boxes, spec = a["width"] }
end

local function Div(el)
  if not quarto.doc.is_format("typst") then return nil end
  local a = el.attributes
  local out = pandoc.List()
  if has_cls(el, "columns") then
    local cols = {}
    for _, c in ipairs(el.content) do
      if has_cls(c, "column") then table.insert(cols, node_from_column(c)) end
    end
    if #cols == 0 then return nil end
    emit_root({ kind = "h", children = cols }, a, a["height"], default_gutter, out)
    return out
  elseif has_cls(el, "rows") then
    local boxes = boxes_from_rows(el, { class_style(el) })
    if #boxes == 0 then return nil end
    emit_root({ kind = "v", children = boxes }, a, a["height"], default_gutter, out)
    return out
  end
end

-- ---------------------------------------------------------------- document pass
local function has_structure(run)
  for _, b in ipairs(run) do
    if b.t == "HorizontalRule" or is_h1(b) then return true end
  end
  return false
end

local function meta_is(v, s) return v ~= nil and pandoc.utils.stringify(v) == s end

function Pandoc(doc)
  if not quarto.doc.is_format("typst") then return nil end
  local m = doc.meta
  local bd = m["box-defaults"]
  if bd then
    for k, v in pairs(bd) do
      if DEFAULTS[k] then user_defaults[k] = pandoc.utils.stringify(v) end
    end
  end
  if m["poster-gutter"] then default_gutter = pandoc.utils.stringify(m["poster-gutter"]) end
  local swap = meta_is(m["poster-swap"], "true")
  local enabled = not meta_is(m["poster"], "false")

  local used = false
  local blocks = pandoc.List()
  local run = pandoc.List()
  local function flush()
    if #run > 0 then
      if enabled and has_structure(run) then
        blocks:extend(poster_run(run, swap))
        used = true
      else
        blocks:extend(run)
      end
      run = pandoc.List()
    end
  end
  for _, b in ipairs(doc.blocks) do
    if is_layout_div(b) then flush(); blocks:insert(b)
    else run:insert(b) end
  end
  flush()

  local result = pandoc.Pandoc(blocks, doc.meta)
  result:walk({ Div = function(d) if is_layout_div(d) then used = true end end })
  if used then result.blocks:insert(1, raw(HELPER)) end
  return result
end

return {
  { Pandoc = Pandoc },
  { traverse = "topdown", Div = Div },
}