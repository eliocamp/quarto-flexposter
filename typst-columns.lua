local function raw(s) return pandoc.RawBlock("typst", s) end

local HELPER = [==[
#let __colrows(widths, gutter, row-gutter, cols) = layout(size => context {
  let g = gutter.to-absolute()
  let rg = row-gutter.to-absolute()
  let n = cols.len()
  let avail = size.width - g * (n - 1)

  // resolve column widths (fr or absolute)
  let fixed = 0pt
  let frs = 0.0
  for w in widths {
    if type(w) == fraction { frs += w / 1fr } else { fixed += w.to-absolute() }
  }
  let unit = if frs > 0 { (avail - fixed) / frs } else { 0pt }
  let ws = widths.map(w => if type(w) == fraction { unit * (w / 1fr) } else { w.to-absolute() })

  // height share of each box: given ratio, else equal split of the remainder
  let ratios = cols.map(col => {
    let spec = col.map(b => b.ratio).filter(r => r != none).sum(default: 0.0)
    let free = col.filter(b => b.ratio == none).len()
    let share = if free > 0 { calc.max(1.0 - spec, 0.0) / free } else { 0.0 }
    col.map(b => if b.ratio == none { share } else { b.ratio })
  })

  let inner(b) = if b.align == none { b.body } else { align(b.align, b.body) }
  let nat(b, w) = measure(block(width: w, inset: b.inset, inner(b))).height

  // height each column needs so that every box fits its share
  let need = range(n).map(j => {
    let col = cols.at(j)
    let gaps = rg * (col.len() - 1)
    let m = range(col.len()).map(i => {
      let p = ratios.at(j).at(i)
      if p > 0 { nat(col.at(i), ws.at(j)) / p } else { 0pt }
    }).fold(0pt, calc.max)
    m + gaps
  })
  let H = need.fold(0pt, calc.max)

  let cells = range(n).map(j => {
    let col = cols.at(j)
    let gaps = rg * (col.len() - 1)
    stack(dir: ttb, spacing: rg, ..range(col.len()).map(i => {
      let b = col.at(i)
      block(width: 100%, height: ratios.at(j).at(i) * (H - gaps),
            inset: b.inset, fill: b.fill, inner(b))
    }))
  })
  grid(columns: ws, column-gutter: g, ..cells)
})
]==]

local helper_emitted = false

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

local function boxes_from_rows(rows_div, d)
  local boxes = {}
  for _, r in ipairs(rows_div.content) do
    if has_class(r, "row") then
      local a = r.attributes
      table.insert(boxes, {
        content = r.content,
        fill  = a["fill"]  or d.fill,
        align = a["align"] or d.align,
        inset = a["inset"] or d.inset,
        ratio = parse_ratio(a["height"]),
      })
    end
  end
  return boxes
end

local function column_spec(col)
  local a = col.attributes
  local d = { fill = a["fill"] or "luma(225)", align = a["align"],
              inset = a["inset"] or "12pt" }
  local boxes
  if #col.content == 1 and has_class(col.content[1], "rows") then
    boxes = boxes_from_rows(col.content[1], d)
  end
  if not boxes or #boxes == 0 then
    boxes = {{ content = col.content, fill = d.fill, align = d.align,
               inset = d.inset, ratio = nil }}
  end
  return { width = to_fr(a["width"]), boxes = boxes }
end

local function emit(specs, gutter, row_gutter)
  local widths = {}
  for _, s in ipairs(specs) do table.insert(widths, s.width) end

  local out = pandoc.List()
  if not helper_emitted then
    out:insert(raw(HELPER))
    helper_emitted = true
  end
  out:insert(raw("#__colrows((" .. table.concat(widths, ", ") .. ",), " ..
    gutter .. ", " .. row_gutter .. ", ("))
  for _, s in ipairs(specs) do
    out:insert(raw("("))
    for _, b in ipairs(s.boxes) do
      out:insert(raw("(ratio: " .. (b.ratio and tostring(b.ratio) or "none") ..
        ", fill: " .. b.fill .. ", inset: " .. b.inset ..
        ", align: " .. (b.align or "none") .. ", body: ["))
      out:extend(b.content)
      out:insert(raw("]),"))
    end
    out:insert(raw("),"))
  end
  out:insert(raw("))"))
  return out
end

function Div(el)
  if not quarto.doc.is_format("typst") then return nil end
  local a = el.attributes

  if has_class(el, "columns") then
    local specs = {}
    for _, c in ipairs(el.content) do
      if has_class(c, "column") then table.insert(specs, column_spec(c)) end
    end
    if #specs == 0 then return nil end
    local g = a["gutter"] or "1em"
    return emit(specs, g, a["row-gutter"] or g)

  elseif has_class(el, "rows") then
    local boxes = boxes_from_rows(el, { fill = "luma(225)", inset = "12pt" })
    if #boxes == 0 then return nil end
    local g = a["gutter"] or "0.5em"
    return emit({{ width = "1fr", boxes = boxes }}, g, g)
  end
end

return { traverse = "topdown", Div = Div }
