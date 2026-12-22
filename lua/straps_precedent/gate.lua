local M = {}
local reg = require("straps.registry")
local related = 'return function(input, ctx) return require("straps_related.semantic").search(input, ctx) end'

local function check(ok, reason)
  if not ok then error("precedent: " .. reason, 0) end
end

local function confirm(name, args, ctx)
  local allowed, why, source = reg.call("hook.confirm", name, args, ctx)
  if not allowed then return false, why, source end
  reg.call_hooks("hook.before_tool", name, args, ctx)
  return true
end

local function advertised(buf, name)
  local filter = vim.b[buf].straps_tool_filter
  return type(filter) ~= "table" or #filter == 0 or vim.tbl_contains(filter, name)
end

local function policy()
  local ids = {}
  for _, name in ipairs({ "hook.confirm", "fn.capability", "fn.readonly_policy" }) do
    local entry = reg.get(name)
    if entry then ids[name] = entry.identity end
  end
  for _, entry in ipairs(reg.hook_entries("hook.before_tool")) do ids[entry.name] = entry.identity end
  for _, entry in ipairs(reg.guard_entries()) do ids[entry.name] = entry.identity end
  return ids
end

local function cwd()
  return vim.uv.fs_realpath(vim.fn.getcwd(-1, -1))
end

function M.new(ctx, source, input, current)
  check(type(ctx) == "table" and type(ctx.bufnr) == "number" and ctx.bufnr > 0, "requires a session")
  local buf, cancel, root = ctx.bufnr, ctx.cancelled, cwd()
  check(root and root ~= "/", "requires a project directory")
  local tools = { precedent = true, read_file = true }
  if not input.ranges then tools.grep = true end
  if input.semantic then tools.semantic_search = true end
  local sources = { precedent = source, semantic_search = related }
  local stamp

  local function inspect()
    check(ctx.bufnr == buf and ctx.cancelled == cancel and vim.api.nvim_buf_is_loaded(buf), "session changed")
    check(vim.b[buf].straps_session == true and type(cancel) == "function", "requires a session")
    check(not cancel(), "cancelled")
    check(not reg.authorization_active(), "unavailable under contextual authorization")
    check(not reg.scope_parent(buf) and vim.b[buf].straps_parent == nil and not reg.granted(buf)["spawn:gated"],
      "requires a parentless session")
    check(current(), "model route changed")
    check(cwd() == root, "project directory changed")
    if not stamp and advertised(buf, "symbols") and reg.is_default("tool.symbols") then tools.symbols = true end
    local ids = policy()
    for name in pairs(tools) do
      local full = "tool." .. name
      local entry = reg.get(full)
      check(entry and advertised(buf, name), "session does not offer " .. name)
      if sources[name] then
        local capability = name == "precedent" and "net" or "read"
        check(not entry.scope and entry.source == sources[name] and entry.capability == capability, "unexpected definition of " .. name)
      else
        check(reg.is_default(full), "requires the default " .. name)
      end
      ids[full] = entry.identity
    end
    check(not stamp or vim.deep_equal(stamp, ids), "permission policy changed")
    stamp = ids
    if tools.semantic_search then
      check(require("straps_related.hooks").project(ctx) == root, "semantic_search project differs from the working directory")
    end
  end

  local function validate()
    local previous = reg.set_active_scope(buf)
    local ok, why = pcall(inspect)
    reg.set_active_scope(previous)
    if not ok then error(why, 0) end
    return true
  end

  local function call(name, args)
    check(tools[name] and name ~= "precedent", "unexpected tool")
    local path = args.path
    local function ready()
      validate()
      if name == "semantic_search" then return end
      local scope = input.scope and root .. "/" .. input.scope or root
      local inside = name == "grep" and path == scope or name ~= "grep" and vim.startswith(path, scope .. "/")
      local stat = inside and vim.uv.fs_stat(path)
      check(stat and stat.type == (name == "grep" and "directory" or "file") and vim.uv.fs_realpath(path) == path,
        name .. " requires a canonical project path")
    end
    ready()
    local inner = setmetatable({ emit = function() end, batch_preview = false }, { __index = ctx })
    local allowed, reason, run, discard = reg.gate_tool(name, args, inner, { confirm = confirm })
    check(allowed, name .. ": " .. tostring(reason))
    local valid, why = pcall(ready)
    if not valid then
      discard(why)
      error(why, 0)
    end
    local ran, ok, raw = pcall(run, inner)
    if not ran then raw, ok = ok, false end
    local result, accepted, withheld = reg.after_guards(name, args, tostring(raw), ok, inner)
    check(not withheld, name .. ": result withheld by a guard")
    check(result == raw, name .. ": guard changed the result")
    ready()
    if ran and not ok and name == "symbols" and raw:match("^symbols: no tree%-sitter parser or LSP for ") then return "" end
    check(ok and accepted, name .. " failed")
    return result
  end

  validate()
  return call, validate, root, tools.symbols == true
end

return M
