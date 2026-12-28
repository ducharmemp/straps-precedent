# straps-precedent

Straps users can ask an agent to find project conventions, compare implementations and cite exceptions. **Check the cited source before adopting a rule.** The tool verifies locations. The model interprets the examples. An extension for [Straps](https://github.com/ducharmemp/straps).

## Requirements

Neovim 0.11 or newer, a Straps version that has `straps.model_request`, and an OpenAI, Anthropic or llama.cpp provider configured in Straps.

## Install

Included in [straps-suite](https://github.com/ducharmemp/straps-suite) as `extensions.precedent`, with `model = 'session'`.

## Ask about a convention

Give the agent a question such as “Use precedent to compare cancellation in providers. Cite tests and exceptions.” Example tool arguments:

```json
{"question":"How do providers handle cancellation?"}
```

Use `scope` to restrict search to a project-relative directory. Search starts at Neovim's global working directory. Grep searches saved files and replaces the session findings. Symbol names can lead to tests that lack the question terms. The sample can miss tests outside the scope or changes that exist only in memory. Set `semantic: true` on an unscoped question to add search results from an enabled straps-related semantic index with the same project root. An incomplete index can miss files.

Use `ranges` to skip discovery and compare live sections. Supply up to eight ranges of at most 40 lines each. Use project-relative paths without symlinks.

```json
{"question":"Which release paths handle errors?","ranges":[{"path":"lua/a.lua","start_line":5,"end_line":18},{"path":"lua/b.lua","start_line":1,"end_line":9}]}
```

## Review disclosure and results

Use a parentless session without spawn gating. Precedent requires `net` permission. Nested tools retain their confirmation and guard checks. **Review the endpoint and request before choosing Send once.** The request includes the question and excerpts from live buffers, including unsaved edits. The entire encoded body must fit in 32 KiB.

The tool returns a reason for insufficient evidence or ranked findings with paths and inclusive line ranges. Check each citation against the source. Two distinct cited paths qualify a finding as recurring but cannot establish a project rule. See `:help straps-precedent` for limits and setup.

## Standalone install

lazy.nvim:

```lua
{
  'ducharmemp/straps-precedent',
  lazy = false,
  dependencies = { 'ducharmemp/straps' },
  main = 'straps_precedent',
  opts = { model = 'session' },
}
```

Keep your Straps spec with its `setup()` call; lazy.nvim runs it before this extension's setup.

vim.pack (requires Neovim 0.12):

```lua
vim.pack.add({
  'https://github.com/ducharmemp/straps',
  'https://github.com/ducharmemp/straps-precedent',
})
require('straps').setup()
require('straps_precedent').setup({ model = 'session' })
```

The flake exports checks only. It has no plugin package or Nixvim module.

## Configuration

**Set `model` to `'session'` or a model ID.** Without a choice, `precedent` refuses the request before searching. Check the session tool list for `precedent`.

By default, Precedent uses the session provider. The reserved value `'session'` follows the session model for the selected provider. To fix both choices, use `require('straps_precedent').setup({ provider = 'openai', model = 'my-model' })`. Replace `my-model` with an ID the provider supports. Straps supplies authentication and routing for `openai`, `anthropic` and `llamacpp`.

## Documentation

`:help straps-precedent` covers setup, search, disclosure, results and limits.

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md) for the test commands.

## License

MIT. See [LICENSE](LICENSE).
