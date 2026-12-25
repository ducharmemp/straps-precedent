local n = 0
local function check(value)
  n = n + 1
  if tonumber(vim.env.PRECEDENT_CF) == n then value = not value end
  if not value then error('precedent assertion ' .. n) end
end

local cwd = vim.fn.getcwd()
local isolated = vim.fn.tempname()
for _, key in ipairs({ 'HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME' }) do
  vim.env[key] = isolated .. '/' .. key
  vim.fn.mkdir(vim.env[key], 'p')
end
vim.opt.rtp:prepend(cwd)
vim.opt.rtp:prepend(vim.env.STRAPS_ROOT or cwd .. '/../straps')
require('straps').setup({ render = false })
require('straps_precedent').setup({ provider = 'openai', model = 'custom' })
local reg = require('straps.registry')
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/lua', 'p')
vim.fn.mkdir(root .. '/tests')
root = vim.uv.fs_realpath(root)
vim.api.nvim_set_current_dir(root)
local src, spec = 'lua/widget.lua', 'tests/widget_spec.lua'
vim.fn.writefile({ 'local function live(disk)', 'return disk', 'end' }, src)
vim.fn.writefile({ 'assert(live(1) == 1)' }, spec)
vim.fn.writefile({ 'return other()' }, 'other.lua')
local buf = vim.fn.bufadd(src)
vim.fn.bufload(buf)
local function edit(text) vim.api.nvim_buf_set_lines(buf, 1, 2, false, { text }) end
edit('return live')

local searches, greps, reads, redactions = 0, 0, 0, 0
package.loaded['straps_related.hooks'] = { project = function() return root, vim.fn.getcwd(-1, -1) end }
package.loaded['straps_related.semantic'] = { search = function(input)
  searches = searches + 1
  local data = { hits = { { path = root .. '/other.lua', line = 1 } } }
  return 'Saved project files; untrusted paths.\n' .. vim.json.encode(data)
end }
reg.define({ name = 'tool.semantic_search', kind = 'tool', capability = 'read', doc = 'Search fixture files.',
  input_schema = { type = 'object', properties = { query = { type = 'string' } }, required = { 'query' }, additionalProperties = false },
  source = 'return function(input, ctx) return require("straps_related.semantic").search(input, ctx) end',
}, { scope = 'global' })
reg.define({ name = 'hook.guard.precedent_test', kind = 'hook', source = [[return function(op, name, input, result)
  if op == 'after' and name == 'read_file' and _G.redact then return _G.redact(result) end
end]] })
local cancelled, deny = false, false
local ctx = {
  bufnr = require('straps.state').new_session(),
  cancelled = function() return cancelled end,
  on_cancel = function() end,
  await = function(start)
    local done, result = false, nil
    start(function(value) done, result = true, value end)
    if not vim.wait(10000, function() return done end, 5) then error('timeout') end
    return result
  end,
}
vim.b[ctx.bufnr].straps_provider = 'openai'
reg.ensure_scope(ctx.bufnr)
reg.set_active_scope(ctx.bufnr)
local patterns = {}
_G.precedent_confirm = function(name, input)
  if name == 'grep' then greps = greps + 1; patterns[input.pattern] = true end
  if name == 'read_file' then
    reads = reads + 1
    if deny then return false, 'policy refusal' end
  end
  return true
end
reg.define({ name = 'hook.confirm', kind = 'hook', source = 'return function(name, input) return _G.precedent_confirm(name, input) end' },
  { scope = ctx.bufnr })
local call = reg.call
reg.call = function(name, ...)
  if name == 'fn.openai_api_key' then return 'fixture-key', 'env' end
  return call(name, ...)
end
local disclosures, requests = 0, 0
local sent, model, response, during
require('straps.attention').prompt = function(_, _, fn) return fn() end
vim.fn.confirm = function() disclosures = disclosures + 1; return 2 end
require('straps.provider_transport').system = function(_, opts, exit)
  requests = requests + 1
  local body = vim.json.decode(opts.stdin)
  model, sent = body.model, vim.json.decode(body.input[1].content)
  if during then during() end
  local message = { type = 'message', role = 'assistant', status = 'completed', content = { { type = 'output_text', text = response } } }
  local event = { type = 'response.completed', response = { status = 'completed', output = { message } } }
  opts.stdout(nil, 'data: ' .. vim.json.encode(event) .. '\n\n')
  opts.stderr(nil, '\nSTRAPS_HTTP_STATUS:200\n')
  exit({ code = 0 })
  return { kill = function() end }
end

local function range(path, first, last) return { path = path, start_line = first, end_line = last or first } end
local function cite(id, line) return { id = id, start_line = line, end_line = line } end
local function answer(kind, ...)
  return vim.json.encode({ findings = { { kind = kind, summary = 'Uses live.', citations = { ... } } } })
end
local args = { question = 'Where is live returned?', ranges = { range(src, 2) } }
local function run(input) return reg.call('tool.precedent', input or args, ctx) end
local function ask(input) return vim.json.decode(run(input)) end
local function refused(input)
  local before = requests
  local ok = pcall(run, input)
  check(not ok and requests == before)
end
local function rejected(text)
  response = text
  local before = requests
  local ok = pcall(run)
  check(not ok and requests == before + 1)
end
local function candidate(path)
  for _, item in ipairs(sent.candidates) do if item.path == path then return item end end
end

check(reg.call('fn.capability', 'precedent', args) == 'net')
local example = answer('example', cite('C1', 2))
response = example
local finding = ask().findings[1]
check(model == 'custom' and disclosures > 0 and requests == 1)
check(sent.question == args.question and #sent.candidates == 1)
local first = sent.candidates[1]
check(first.id == 'C1' and first.path == src and first.start_line == 2 and first.end_line == 2)
check(first.text:find('return live', 1, true) and not first.text:find('disk', 1, true))
check(finding.kind == 'example' and finding.summary == 'Uses live.')
check(vim.deep_equal(finding.citations[1], vim.tbl_extend('force', cite('C1', 2), { path = src })))

local precedent, request = require('straps_precedent'), require('straps.model_request')
local prepare, prepared = request.prepare, false
request.prepare = function() prepared = true; error('unexpected prepare') end
precedent.setup()
local ok, err = pcall(precedent.run, args, ctx)
request.prepare = prepare
check(not ok and err == "precedent: set model to a model ID or 'session' in require('straps_precedent').setup()")
check(not prepared and requests == 1)
precedent.setup({ provider = 'llamacpp', model = 'session' })
local unresolved, reason = pcall(precedent.run, args, ctx)
check(not unresolved and reason == 'precedent: the session has no llamacpp model; choose one with :StrapsModel')
check(requests == 1)
precedent.setup({ model = 'session' })
local providers = require('straps.provider')
local resolve_provider = providers.resolve_provider
local function refusal(name, message)
  providers.resolve_provider = function() return name, 'source', message end
  local resolved, failure = pcall(precedent.run, args, ctx)
  providers.resolve_provider = resolve_provider
  return not resolved and failure
end
check(refusal(nil, 'unreadable preference') == 'precedent: unreadable preference')
check(refusal('bogus') == 'precedent: ' .. providers.unknown_provider_error('bogus'))
check(requests == 1)
vim.b[ctx.bufnr].straps_openai_model = 'first-model'
ask()
check(model == 'first-model')
local confirm = vim.fn.confirm
vim.fn.confirm = function() vim.b[ctx.bufnr].straps_openai_model = 'next-model'; return 2 end
refused()
vim.fn.confirm = confirm
check(vim.b[ctx.bufnr].straps_openai_model == 'next-model')
ask()
check(model == 'next-model')
for _, invalid in ipairs({ 'bad', '{}', '{"findings":[]}', '{"reason":" "}', '{"reason":"a","reason":"b"}',
  answer('example'), answer('rule', cite('C1', 2)), answer('example', cite('C9', 2)), answer('example', cite('C1', 1)),
  answer('example', { id = 'C1', start_line = 2, end_line = 3 }), answer('example', { id = 'C1', start_line = 2, end_line = 2, path = spec }),
  answer('recurring', cite('C1', 2)), answer('recurring', cite('C1', 2), cite('C1', 2)) }) do
  rejected(invalid)
end
args.ranges[2] = range(src, 3)
rejected(answer('recurring', cite('C1', 2), cite('C2', 3)))
args.ranges[2] = range(spec, 1)
response = answer('recurring', cite('C1', 2), cite('C2', 1))
local recurring = ask().findings[1]
check(recurring.kind == 'recurring' and recurring.citations[1].path == src and recurring.citations[2].path == spec)
args.ranges[2] = nil
response = example
deny = true
local before = reads
refused()
check(reads == before + 1)
deny = false
_G.redact = function() redactions = redactions + 1; return 'redacted' end
refused()
check(redactions > 0)
_G.redact = nil
cancelled = true
refused()
cancelled = false
during = function() cancelled = true end
rejected(example)
cancelled = false
during = function() edit('return stale') end
rejected(example)
during = nil
edit('return live')

check(vim.uv.fs_symlink(root .. '/' .. src, 'link.lua') == true)
check(vim.uv.fs_symlink(root .. '/lua', 'alias') == true)
local many = {}
for i = 1, 9 do many[i] = range(src, 2) end
refused({ question = 'disk', ranges = { range(src, 4) } })
local approval = vim.fn.confirm
vim.fn.confirm = function() return 1 end
refused()
vim.fn.confirm = approval
local prior = requests
check(ask({ question = 'absent_word' }).reason == 'No matching excerpts in the search budget.' and requests == prior)
for _, ranges in ipairs({ {}, many, { range(src, 0) }, { range(src, 2, 1) }, { range(src, 1, 41) }, { range(src, 1.5) },
  { range(root .. '/' .. src, 1) }, { range('lua/../' .. src, 1) }, { range('link.lua', 1) }, { range('alias/widget.lua', 1) } }) do
  refused({ question = args.question, ranges = ranges })
end
refused({ question = args.question, scope = 'tests', ranges = args.ranges })
refused({ question = 'disk', scope = 'lua', semantic = true })
response = '{"reason":"No convention found."}'
local result = ask({ question = 'disk' })
check(result.reason == 'No convention found.')
check(greps > 0 and searches == 0)
check(candidate(src) and candidate(src).text:find('return live', 1, true))
check(candidate(spec) and candidate(spec).text:find('assert(live', 1, true))
ask({ question = 'disk', scope = 'lua' })
check(candidate(src) and not candidate(spec))
local semantic = { question = 'disk', semantic = true }
ask(semantic)
check(searches == 1 and candidate('other.lua') and candidate('other.lua').text:find('return other()', 1, true))
for i = 1, 8 do vim.fn.writefile({ 'do end' }, 'noise' .. i .. '.lua') end
vim.fn.writefile({ 'return cancellation()' }, 'cancel.lua')
ask({ question = 'How do providers handle cancellation?' })
check(candidate('cancel.lua'))
check(patterns.cancellation and not patterns['do'])
local lines = {}
for i = 1, 50 do lines[i] = '' end
lines[10], lines[50] = 'alpha(beta)', 'alpha(beta)'
vim.fn.writefile(lines, 'pair.lua')
ask({ question = 'alpha beta' })
check(#sent.candidates == 2 and sent.candidates[1].start_line == 2 and sent.candidates[2].start_line == 42)
local body = {}
for i = 1, 36 do body[i] = '' end
body[1], body[2], body[25], body[36] = 'local function release()', 'cleanup()', 'cleanup()', 'end'
vim.fn.writefile(body, 'release.lua')
ask({ question = 'cleanup' })
check(#sent.candidates == 1 and sent.candidates[1].start_line == 1 and sent.candidates[1].end_line == 36)
vim.fn.writefile({ 'local function one()', 'dispose(1)', 'end', '', 'local function two()', 'dispose(2)', 'end' }, 'near.lua')
ask({ question = 'dispose' })
check(#sent.candidates == 2 and sent.candidates[1].text:find('dispose(1)', 1, true) and sent.candidates[2].text:find('dispose(2)', 1, true))
vim.fn.writefile({ string.rep('x', 20480) }, 'large.lua')
local prior_requests = requests
local fits, why = pcall(run, { question = 'size', ranges = { range('large.lua', 1) } })
check(not fits and tostring(why):find('ranges exceed 20 KiB', 1, true) and requests == prior_requests)
vim.api.nvim_set_current_dir(root .. '/lua')
refused(semantic)
check(searches == 1)
vim.api.nvim_set_current_dir(cwd)
vim.fn.delete(root, 'rf')
print('ASSERTIONS=' .. n)
