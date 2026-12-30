# OxCaml package scope

`oxcamlPackages` is a `mkOcamlPackages` scope built against
[OxCaml](https://oxcaml.org). OxCaml's mode system and extended Parsetree break
a number of libraries. Most of the scope builds, but these are known not to:

- `camlp4`: it packs modules inside packs, which crashes OxCaml's compiler (see
  the comment on `to_prefix` in its `utils/compilation_unit.ml`);
- `camlp5`, `melange`, `mlx`, `ocamlformat-mlx` and `ocamlmerlin-mlx`: they
  contain copies of the stock compiler's parser, printers or type checker.
  `melange-json` and `reason-react` need `melange`;
- `earlybird`: it reads the compiler's type descriptions and runtime tags, both
  of which OxCaml changes;
- `kapla`: its build spawns a domain (see below);
- the `ocamlformat_*` versions other than OxCaml's own fork.

Like upstream, `oxcaml` is built without support for multiple domains by
default. `oxcaml.override { multidomain = true; }`, in an overlay, enables it.
The scope then also builds `kapla` and runs the tests that spawn domains
(`multidomainTests`).

The scope is not `recurseIntoAttrs`, so these packages are not in the binary
cache.

## Patches

The OxCaml compatibility patches come from
[oxcaml/opam-repository](https://github.com/oxcaml/opam-repository), pinned in
`./opam-repository.nix`, and are applied exactly as its recipes list them
(`./patch-sets.nix`). Each recipe used is the newest that accepts the packaged
`oxcaml`. Jane Street publishes each v0.18 preview set for a single compiler
release, so `oxcaml` and the Jane Street set are bumped together.

For packages opam-repository does not cover, `./patches` has our own, one per
package and named after it; `./patched.nix` lists the ones that need nothing
else. Drop a patch once upstream or opam-repository supports OxCaml.

None of this may affect the stock compiler: a change either goes in this
directory, which only this scope reads, or must also work with OCaml.

## Updating

Bump `oxcaml` first, then:

```sh
./update.py <oxopam-commit> <oxcaml-version> --preview 'v0.18~preview.<set>'
```

This updates the pin, `./patch-sets.nix` and the Jane Street set. It lists the
recipes whose version changed; update their `src` in `./overrides.nix` by hand.
`--add <pkg>...` adds Jane Street packages from the preview set, along with their
dependencies.

## Adding a package

Prefer `prev.<pkg>.overrideAttrs` with the oxopam patches (`withPatches`) over
redefining it. Propagate every library its dune files name: dune records the
full library closure, so a missing one fails downstream as
`Library "X" not found`.
