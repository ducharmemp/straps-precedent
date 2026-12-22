local M = {}
local api, uv = vim.api, vim.uv

local function line_number(n)
  return type(n) == "number" and n >= 1 and n <= 2147483647 and n % 1 == 0
end

local function resolve(root, path, kind)
  if type(path) ~= "string" or path == "" or path:find("[:\\%c]") or path:find("^[/~]") or path:find("/$") or path:find("//") then return end
  local full, stat = root
  for part in path:gmatch("[^/]+") do
    if part == "." or part == ".." or part:find("^%s") or part:find("%s$") then return end
    full = vim.fs.joinpath(full, part)
    stat = uv.fs_lstat(full)
    if not stat or stat.type == "link" then return end
  end
  if stat.type == kind and uv.fs_realpath(full) == full then return full end
end

local function live_buffer(full)
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and api.nvim_buf_get_name(buf) == full and vim.bo[buf].buftype == "" then return buf end
  end
  error("missing live buffer: " .. full, 0)
end

local function excerpt(output, buf, first, last)
  local rows = {}
  for row in vim.gsplit(output, "\n", { plain = true }) do
    if row:match("^  %d+\t") then rows[#rows + 1] = row end
  end
  local lines = api.nvim_buf_get_lines(buf, first - 1, last, true)
  assert(#rows == #lines, "incomplete read_file result")
  for i, text in ipairs(lines) do
    assert(rows[i] == ("  %d\t%s"):format(first + i - 1, text), "read_file result differs from live buffer")
  end
  return table.concat(lines, "\n")
end

local function terms(question)
  local skip, words = {}, {}
  for word in ("and are can code do does find for from how implementation implemented our should show test tests that the this use what where which with"):gmatch("%w+") do
    skip[word] = true
  end
  for word in question:gmatch("[%a_][%w_]+") do
    if #word <= 80 and not skip[word:lower()] then
      words[#words + 1] = word
      skip[word:lower()] = true
    end
  end
  table.sort(words, function(a, b) return #a > #b or (#a == #b and a < b) end)
  return vim.list_slice(words, 1, 4)
end

local function enclosing(outline, line)
  local name, first, last
  for row in outline:gmatch("[^\n]+") do
    local symbol, a, b = row:match("^(.-)  .-  L(%d+)%-(%d+)$")
    a, b = tonumber(a), tonumber(b)
    if a and a <= line and b >= line and (not first or b - a < last - first) then
      name, first, last = symbol:match("([%a_][%w_]*)$"), a, b
    end
  end
  return name, first, last
end

local function discover(input, root, scope, call, symbols_available, file)
  local sources, tests, extra, seen, searched = {}, {}, {}, {}, {}
  local prefix = root == "/" and root or root .. "/"
  local function hit(full, line, tests_only)
    if type(full) ~= "string" or not vim.startswith(full, prefix) or not line_number(line) then return end
    local path = full:sub(#prefix + 1)
    local lower = path:lower()
    local test = lower:find("%f[%a]tests?%f[%A]") or lower:find("%f[%a]specs?%f[%A]") or path:find("Tests?%.")
    if tests_only and not test then return end
    local group = seen[path] and extra or test and tests or sources
    if #group >= 8 or file(path) ~= full then return end
    local previous = seen[path] or {}
    if previous[line] then return end
    previous[line] = true
    seen[path] = previous
    group[#group + 1] = { path = path, line = line }
  end
  local function grep(word, tests_only)
    if searched[word:lower()] then return end
    searched[word:lower()] = true
    local out = call("grep", { path = scope, pattern = word, case_insensitive = true, fixed_string = true, enclosing = false, timeout_ms = 3000 })
    for row in out:gmatch("[^\n]+") do
      local path, line = row:match("^([^:]+):(%d+):")
      if path then hit(path, tonumber(line), tests_only) end
    end
  end
  if input.semantic then
    local out = call("semantic_search", { query = input.question })
    local payload = assert(out:match("^[^\n]*\n(.+)$"), "invalid semantic_search result")
    local data = vim.json.decode(payload)
    for i, item in ipairs(data.hits) do
      if i > 5 then break end
      hit(item.path, item.line)
    end
  end
  for _, word in ipairs(terms(input.question)) do grep(word) end
  local names = 0
  if symbols_available then
    for i, item in ipairs(sources) do
      if i > 6 then break end
      local outline = call("symbols", { path = assert(file(item.path), "source path changed") })
      local name, first, last = enclosing(outline or "", item.line)
      if first and last - first < 40 then item.start_line, item.end_line = first, last end
      if name and #name <= 80 and names < 2 and not searched[name:lower()] then
        grep(name, true)
        names = names + 1
      end
    end
  end
  local result = {}
  for i = 1, 8 do
    if sources[i] then result[#result + 1] = sources[i] end
    if tests[i] then result[#result + 1] = tests[i] end
  end
  vim.list_extend(result, extra)
  return result
end

function M.collect(input, root, call, symbols_available)
  local scope = root
  if input.scope ~= nil then scope = assert(resolve(root, input.scope, "directory"), "invalid scope") end
  assert(not (input.semantic and input.scope), "semantic search requires an unscoped project")
  local function file(path)
    if input.scope and (type(path) ~= "string" or not vim.startswith(path, input.scope .. "/")) then return end
    return resolve(root, path, "file")
  end
  local candidates, snapshots = {}, {}
  local function validate()
    assert(uv.fs_realpath(vim.fn.getcwd(-1, -1)) == root, "project changed")
    for _, s in ipairs(snapshots) do
      assert(file(s.path) == s.full and live_buffer(s.full) == s.buf and api.nvim_buf_get_changedtick(s.buf) == s.tick,
        "stale source: " .. s.path)
    end
    return true
  end
  validate()
  local ranges = input.ranges
  if ranges ~= nil then
    assert(vim.islist(ranges) and #ranges >= 1 and #ranges <= 8, "expected 1 to 8 ranges")
    for _, r in ipairs(ranges) do
      assert(type(r) == "table" and file(r.path), "invalid range path")
      local a, b = r.start_line, r.end_line
      assert(line_number(a) and line_number(b) and a <= b and b - a < 40, "expected a range of 1 to 40 lines")
    end
  else
    ranges = discover(input, root, scope, call, symbols_available, file)
  end
  for i, r in ipairs(ranges) do
    if i > 12 or #candidates == 8 then break end
    local full = assert(file(r.path), "source path changed")
    local first, last = r.start_line or math.max(1, r.line - 8), r.end_line or r.line + 11
    local out = call("read_file", { path = full, offset = first, limit = last - first + 1 })
    local buf = live_buffer(full)
    local total = api.nvim_buf_line_count(buf)
    if input.ranges then assert(last <= total, "range exceeds live buffer") end
    last = math.min(last, total)
    local covered = false
    if not input.ranges then
      for _, c in ipairs(candidates) do
        if c.path == r.path and r.line >= c.start_line and r.line <= c.end_line then covered = true; break end
      end
    end
    if not covered and (r.line or first) <= last then
      local text = excerpt(out, buf, first, last)
      if text:find("%S") then
        local n = #candidates + 1
        candidates[n] = { id = "C" .. n, path = r.path, start_line = first, end_line = last, text = text }
        if #vim.json.encode(candidates) > 20480 then
          assert(not input.ranges, "ranges exceed 20 KiB")
          candidates[n] = nil
        else
          snapshots[n] = { path = r.path, full = full, buf = buf, tick = api.nvim_buf_get_changedtick(buf) }
        end
      end
    end
  end
  validate()
  return candidates, validate
end

return M
