local M = {}
local kinds = { documented = true, recurring = true, example = true, exception = true, test = true }
local lpeg = vim.lpeg
local quoted = lpeg.P('"') * (lpeg.P('\\') * 1 + (1 - lpeg.S('"\\')))^0 * '"'
local punctuation = lpeg.Cs((quoted / '' + 1)^0)
local char = lpeg.utfR(0, 0xd7ff) + lpeg.utfR(0xe000, 0x10ffff)
local blank = lpeg.utfR(0, 32) + lpeg.utfR(127, 160) + lpeg.utfR(0x2000, 0x200b) + lpeg.utfR(0x2028, 0x2029)
for _, n in ipairs({ 0x1680, 0x202f, 0x205f, 0x3000, 0xfeff }) do blank = blank + lpeg.utfR(n, n) end
local nonblank = blank^0 * (char - blank) * char^0 * -1

local function check(ok)
  if not ok then error('precedent: invalid reviewer response', 0) end
end

local function text(value)
  return type(value) == 'string' and lpeg.match(nonblank, value)
end

local function line(n)
  return type(n) == 'number' and n == math.floor(n)
end

function M.parse(raw, candidates)
  local ok, result = pcall(vim.json.decode, raw)
  check(ok and type(result) == 'table')
  local _, fields = lpeg.match(punctuation, raw):gsub(':', '')
  if result.reason ~= nil then
    check(fields == 1 and text(result.reason))
    return result
  end
  check(vim.islist(result.findings) and #result.findings > 0)
  local by_id, expected = {}, 1
  for _, c in ipairs(candidates) do by_id[c.id] = c end
  for _, f in ipairs(result.findings) do
    check(type(f) == 'table' and kinds[f.kind] and text(f.summary) and vim.islist(f.citations) and #f.citations > 0)
    expected = expected + 3 + 3 * #f.citations
    local files = {}
    for _, cite in ipairs(f.citations) do
      local c = type(cite) == 'table' and by_id[cite.id]
      check(c and line(cite.start_line) and line(cite.end_line) and cite.start_line >= c.start_line
        and cite.end_line <= c.end_line and cite.start_line <= cite.end_line)
      cite.path = c.path
      files[c.path] = true
    end
    check(f.kind ~= 'recurring' or vim.tbl_count(files) >= 2)
  end
  check(fields == expected)
  return result
end

return M
