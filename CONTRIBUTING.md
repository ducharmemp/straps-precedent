# Contributing to straps-precedent

## Run the tests

Run these commands from the repository root with a Straps checkout at `../straps`:

```sh
nvim --clean --headless -c 'helptags doc' -c q
STRAPS_ROOT="$PWD/../straps" nvim --clean --headless -l tests/run.lua </dev/null
```

Check for exit status zero and `ASSERTIONS=` followed by the count. `nix flake check path:. --no-write-lock-file` runs the same commands against the Straps revision pinned in `flake.nix`. `.github/workflows/ci.yml` runs `nix flake check` on each push and pull request.

The `tests-nightly` check runs the same tests on the Neovim nightly that `flake.lock` pins, on every system except `x86_64-darwin`. A weekly CI run uses the newest nightly.

Tests use fixture files, stock Straps tools and simulated model transport and semantic search. They do not measure retrieval quality or provider availability.

## Documentation

Behavior changes go in `doc/straps-precedent.txt` in the same change. Change `README.md` only when the change alters the pitch, the requirements, the install steps, the quick start, the headline features or a data disclosure. Regenerate `doc/tags` after editing the help file.
