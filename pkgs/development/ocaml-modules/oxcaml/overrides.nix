# OxCaml-specific changes to the OCaml package scope. See ./README.md.
{
  lib,
  bash,
  fetchFromGitHub,
  fetchurl,
  nodejs,
  openssl,
  zstd,
}:

final: prev:

let
  oxOpam = import ./opam-repository.nix { inherit fetchFromGitHub; };
  inherit (oxOpam) patchesFor;
  patchSets = import ./patch-sets.nix;

  janeStreet = lib.recurseIntoAttrs (
    import ../janestreet/0.18-oxcaml.nix {
      # Only this set is v0.18: packages it lacks are still v0.17.
      self = final // {
        janePackage = prev.janePackage.override { defaultVersion = "0.18.0-unstable-2026-11-03"; };
      };
      inherit
        lib
        patchesFor
        patchSets
        bash
        nodejs
        openssl
        zstd
        ;
    }
  );

  withPatches =
    pkg: set:
    pkg.overrideAttrs (old: {
      patches = lib.toList (old.patches or [ ]) ++ patchesFor set;
    });

  # ppxlib_ast is split out of ppxlib so that ppxlib_jane, which ppxlib links,
  # can depend on it without a cycle.
  ppxlibSrc = fetchFromGitHub {
    owner = "ocaml-ppx";
    repo = "ppxlib";
    rev = "1f788de67fd04d7e608376ac26ee57deeeb93fdd";
    hash = "sha256-gryEqVTmTMnTYb1bPlGdWhCpoDUyrs4O3zEYkaau2rw=";
  };
  ppxlibVersion = "0.39.0+ox";
  # Not a release tarball, so its dune-project has no version, which other
  # packages' dune files read.
  ppxlibPostPatch = ''
    echo '(version ${ppxlibVersion})' >> dune-project
  '';

  # Fetches one directory under external/ in the OxCaml repository. Non-cone
  # mode leaves out the top-level files, which dune would take as the project.
  oxcamlSubtree =
    {
      rev,
      dir,
      hash,
    }:
    fetchFromGitHub {
      owner = "oxcaml";
      repo = "oxcaml";
      inherit rev hash;
      sparseCheckout = [ "/${dir}/" ];
      nonConeMode = true;
    };

  jsOfOCamlSrc = oxcamlSubtree {
    rev = "a66ab3de9bd2d7a79db19fc8f680857f9458c424";
    dir = "external/js_of_ocaml";
    hash = "sha256-49XzIv+sMuGZVSw+RGW0nIdQBk5h6niJsRaDxY1OiE0=";
  };

  jsOfOCamlPackage =
    args:
    final.buildDunePackage (
      {
        version = "6.4.1+ox";
        src = jsOfOCamlSrc;
        sourceRoot = "${jsOfOCamlSrc.name}/external/js_of_ocaml";
      }
      // args
    );

  # OxCaml keeps js_of_ocaml in a subdirectory of its repository, so packages
  # that inherit their src from js_of_ocaml need its sourceRoot too.
  withJsooRoot = pkg: pkg.overrideAttrs { inherit (final.js_of_ocaml) sourceRoot; };

  # The patched angstrom links base, and uri links angstrom. cohttp's tests forbid
  # linking base.
  withoutForbiddenBase =
    pkg:
    pkg.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        find . -name dune -exec sed -i '/(forbidden_libraries base)/d' {} +
      '';
    });

  merlinSrc = oxcamlSubtree {
    rev = "c4aac9393f6763c9697206a972e112eb89bcc244"; # 5.4.0-ox9
    dir = "external/merlin";
    hash = "sha256-9XTqaIWK3F8qTTB2t95WWrqX6tPTK8y1YgXRF2bbX14=";
  };
  merlinAttrs = {
    version = "5.6.1-504+ox";
    src = merlinSrc;
    sourceRoot = "${merlinSrc.name}/external/merlin";
  };

  ocamlLspSrc = fetchFromGitHub {
    owner = "oxcaml";
    repo = "ocaml-lsp";
    rev = "bf4bdcb6b088a292583a03490af549b78c99d0c1"; # 5.4.0-ox9
    hash = "sha256-4vCEp/nBR+ch6OK9i5YAFumXuubdVYh+viIfjNzv3xk=";
  };

  odocSrc = fetchFromGitHub {
    owner = "avsm";
    repo = "odoc";
    rev = "52a4618be8e085d981f1b449b5919e112180df2a"; # oxcaml-5.4.0-ox9
    hash = "sha256-g5PnkJjbAmwgbXq3tWl03ckj5T5n8tXgSbaga0KQpaI=";
  };

  ocamlformatSrc = fetchFromGitHub {
    owner = "oxcaml";
    repo = "ocamlformat";
    rev = "3109435809624f52fda51d7040959f1ff7e500bd"; # 5.4.0-ox9
    hash = "sha256-ZdiIuT3P0/qWVl55wBw8jqH2iwl+awBn07nDTAgSqx0=";
  };
in

{
  ppxlib_ast = final.buildDunePackage {
    pname = "ppxlib_ast";
    version = ppxlibVersion;
    src = ppxlibSrc;
    patches = patchesFor patchSets.ppxlib_ast;
    postPatch = ppxlibPostPatch;
    propagatedBuildInputs = [
      final.ocaml-compiler-libs
      final.ppx_derivers
      final.sexplib0
      final.stdlib-shims
    ];
  };

  ppxlib = final.buildDunePackage {
    pname = "ppxlib";
    version = ppxlibVersion;
    src = ppxlibSrc;
    patches = patchesFor patchSets.ppxlib;
    postPatch = ppxlibPostPatch;
    propagatedBuildInputs = [
      final.ppxlib_ast
      final.ppxlib_jane
      final.ocaml-compiler-libs
      final.ppx_derivers
      final.sexplib0
      final.stdlib-shims
    ];
  };

  re = final.buildDunePackage {
    pname = "re";
    version = "1.14.0+ox1";
    src = fetchFromGitHub {
      owner = "ocaml";
      repo = "ocaml-re";
      rev = "cb63cdf6d355d7eff97c88c0cf90dd567a0faf06";
      hash = "sha256-xE2ZDEvXXxgNTzFNmh+fEGgz/xir8bnPfF+CnuAgibQ=";
    };
    patches = patchesFor patchSets.re;
    doCheck = false; # requires ounit2, not in the dune -p closure
    propagatedBuildInputs = [ final.seq ];
  };

  js_of_ocaml-runtime = jsOfOCamlPackage {
    pname = "js_of_ocaml-runtime";
  };

  js_of_ocaml-compiler = jsOfOCamlPackage {
    pname = "js_of_ocaml-compiler";
    patches = patchesFor patchSets.js_of_ocaml_compiler;
    nativeBuildInputs = [ final.menhir ];
    buildInputs = [
      final.cmdliner
      final.ppxlib
    ];
    propagatedBuildInputs = [
      final.js_of_ocaml-runtime
      final.menhirLib
      final.yojson
      final.findlib
      final.sedlex
    ];
  };

  js_of_ocaml = jsOfOCamlPackage {
    pname = "js_of_ocaml";
    buildInputs = [ final.ppxlib ];
    propagatedBuildInputs = [
      final.js_of_ocaml-compiler
      final.js_of_ocaml-runtime
    ];
  };

  js_of_ocaml-ppx = jsOfOCamlPackage {
    pname = "js_of_ocaml-ppx";
    propagatedBuildInputs = [
      final.js_of_ocaml
      final.ppxlib
    ];
  };

  gen_js_api = withPatches (prev.gen_js_api.overrideAttrs (old: {
    version = "1.1.7";
    src = fetchFromGitHub {
      owner = "LexiFi";
      repo = "gen_js_api";
      tag = "v1.1.7";
      hash = "sha256-84NeiaVR3aZZ7akIJnW3gqKWxR7tmJFqJBJOlj/19wY=";
    };
    propagatedBuildInputs = old.propagatedBuildInputs ++ [ final.ppxlib_jane ];
  })) patchSets.gen_js_api;

  ojs = withPatches prev.ojs patchSets.ojs;

  # OxCaml keeps its own ocaml-compiler-libs, matching its compiler-libs.
  ocaml-compiler-libs = prev.ocaml-compiler-libs.overrideAttrs (
    old:
    let
      src = oxcamlSubtree {
        rev = "9ef2add23e96c4bac737844a8f087c8e622ec2dc";
        dir = "external/ocaml-compiler-libs";
        hash = "sha256-aixODIN3qJTtv7vvSHSq1Itbi1OvRZ5cLZoQ5Xt1n2s=";
      };
    in
    {
      version = "0.17.0+ox1";
      inherit src;
      sourceRoot = "${src.name}/external/ocaml-compiler-libs";
      patches = patchesFor patchSets.ocaml_compiler_libs;
    }
  );

  # The patch does not apply to later releases.
  sedlex = withPatches (prev.sedlex.overrideAttrs {
    version = "3.7";
    src = fetchFromGitHub {
      owner = "ocaml-community";
      repo = "sedlex";
      tag = "v3.7";
      hash = "sha256-ucqrJkzS6cVogGUf1vU8oBpSryneMBqTjzxwsOi6Egs=";
    };
  }) patchSets.sedlex;

  notty-community = (withPatches prev.notty-community patchSets.notty_community).overrideAttrs (old: {
    propagatedBuildInputs = (old.propagatedBuildInputs or [ ]) ++ [
      final.base
      final.portable
      final.portable_lockfree_htbl
      final.ppx_jane
    ];
  });

  uutf = withPatches prev.uutf patchSets.uutf;
  zarith = withPatches prev.zarith patchSets.zarith;
  findlib = withPatches prev.findlib patchSets.findlib;
  ocamlbuild = withPatches prev.ocamlbuild patchSets.ocamlbuild;
  topkg = withPatches prev.topkg patchSets.topkg;

  # js_of_ocaml-compiler requires yojson < 3.0.0.
  yojson = withPatches (prev.yojson.overrideAttrs {
    version = "2.2.2";
    __intentionallyOverridingVersion = true;
  }) patchSets.yojson;

  # The patch does not apply to 6.1.3 and later, which reformatted the sources.
  # The libev stubs do not build against OxCaml's headers.
  lwt = withPatches (
    (prev.lwt.override {
      libev = null;
      version = "6.1.2";
    }).overrideAttrs
      {
        src = fetchFromGitHub {
          owner = "ocsigen";
          repo = "lwt";
          tag = "6.1.2";
          hash = "sha256-9Uxo1ekB3VcvdR4FCVdVWzvPHuVwflYIdD/fWvg0/kc=";
        };
      }
  ) patchSets.lwt;

  base64 = withPatches prev.base64 patchSets.base64;
  ctypes = withPatches prev.ctypes patchSets.ctypes;
  digestif = withPatches prev.digestif patchSets.digestif;
  bigstringaf = withPatches prev.bigstringaf patchSets.bigstringaf;
  faraday = withPatches prev.faraday patchSets.faraday;
  angstrom = (withPatches prev.angstrom patchSets.angstrom).overrideAttrs (old: {
    propagatedBuildInputs = (old.propagatedBuildInputs or [ ]) ++ [
      final.base
      final.ppx_template
    ];
  });

  utop = prev.utop.overrideAttrs {
    version = "2.17.0+ox";
    src = fetchFromGitHub {
      owner = "oxcaml";
      repo = "utop";
      rev = "4b8c896b126945da2db0549c1fe717d4f0f41ef0"; # 5.4.0-ox9
      hash = "sha256-QPSWchqSkoYfQJT9w2TaTObSgIkQfVoo6oTOl+SGBsE=";
    };
  };

  # The group-domains test needs an OxCaml built with multidomain.
  alcotest = prev.alcotest.overrideAttrs {
    doCheck = final.ocaml.multidomain or false;
  };

  # Not in the v0.18~preview.133.03 set; this is the last preview to have it.
  async_smtp = prev.async_smtp.overrideAttrs {
    version = "0.18.0-preview.130.91";
    src = fetchFromGitHub {
      owner = "janestreet";
      repo = "async_smtp";
      rev = "b973003c260085af01edf12d92d635a4d56a91d2";
      hash = "sha256-joadccft4Gbzg18XIdKjIrN4hUTwf/I7phydonZgLQI=";
    };
    propagatedBuildInputs = with final; [
      async
      async_extra
      async_inotify
      async_log
      async_sendfile
      async_shell
      async_ssl
      babel
      core_kernel
      core_unix
      email_message
      ppx_stable
      re2
      resource_cache
      sexp_macro
      streamable
      textutils
      angstrom
      base64
      cryptokit
    ];
  };

  js_of_ocaml-lwt = withJsooRoot prev.js_of_ocaml-lwt;
  js_of_ocaml-ppx_deriving_json = withJsooRoot prev.js_of_ocaml-ppx_deriving_json;
  js_of_ocaml-toplevel = withJsooRoot prev.js_of_ocaml-toplevel;
  js_of_ocaml-tyxml = withJsooRoot prev.js_of_ocaml-tyxml;
  wasm_of_ocaml-compiler = withJsooRoot prev.wasm_of_ocaml-compiler;

  cohttp_5_3 = withoutForbiddenBase prev.cohttp_5_3;

  # A test expects a closure to be garbage collected, but OxCaml allocates it
  # statically unless its argument is opaque.
  ctypes-foreign = prev.ctypes-foreign.overrideAttrs {
    postPatch = ''
      substituteInPlace tests/test-funptrs/test_funptrs.ml \
        --replace-fail '!(ref (+)) 1 in' '!(ref (+)) (Sys.opaque_identity 1) in'
    '';
  };

  ppx_deriving = prev.ppx_deriving.overrideAttrs {
    version = "6.1.1+ox";
    src = fetchFromGitHub {
      owner = "patricoferris";
      repo = "ppx_deriving";
      rev = "4cb09f54ff13e525804852190bfed8abb9267014";
      hash = "sha256-guI5zYDXKAFQMafq1EPexbU5h0HdeNVDBs/fWse1BdU=";
    };
    # The tests use Btype, which OxCaml has in compiler-libs.frontend.
    postPatch = ''
      substituteInPlace src_test/deriving/dune \
        --replace-fail compiler-libs.common compiler-libs.frontend
    '';
  };
  lwt_ppx = withPatches prev.lwt_ppx patchSets.lwt_ppx;
  extlib-1-7-9 = withPatches prev.extlib-1-7-9 patchSets.extlib;
  opam-core = withPatches prev.opam-core patchSets.opam_core;
  otoml = withPatches prev.otoml patchSets.otoml;

  mdx = withPatches (prev.mdx.overrideAttrs (
    finalAttrs: _: {
      version = "2.6.0";
      src = fetchurl {
        url = "https://github.com/realworldocaml/mdx/releases/download/${finalAttrs.version}/mdx-${finalAttrs.version}.tbz";
        hash = "sha256-OAEfnA0LogRP34whxTCsgGIR57cw2qUoJ5iODH5Ddjw=";
      };
    }
  )) patchSets.mdx;

  merlin = prev.merlin.overrideAttrs (
    merlinAttrs
    // {
      patches = [ ];
      postPatch = ''
        substituteInPlace src/kernel/mconfig_dot.ml \
          --replace-fail '~default:"dot-merlin-reader"' '~default:"${lib.getExe' final.dot-merlin-reader "dot-merlin-reader"}"' \
          --replace-fail '      "dune"' '      "${lib.getExe final.dune_3}"'
      '';
    }
  );
  dot-merlin-reader = prev.dot-merlin-reader.overrideAttrs merlinAttrs;
  merlin-lib = withPatches (prev.merlin-lib.overrideAttrs merlinAttrs) patchSets.merlin_lib;

  jsonrpc = prev.jsonrpc.overrideAttrs {
    version = "1.24.0+ox";
    src = ocamlLspSrc;
    buildInputs = [ final.odoc-parser ];
    propagatedBuildInputs = [
      final.core
      final.yojson
    ];
  };

  lsp = prev.lsp.overrideAttrs {
    buildInputs = [ final.odoc-parser ];
    propagatedBuildInputs = [
      final.async
      final.base
      final.core
      final.file_path
      final.jsonrpc
      final.ppx_bin_prot
      final.ppx_compare
      final.ppx_js_style
      final.ppx_let
      final.ppx_sexp_conv
      final.ppx_string
      final.ppx_yojson_conv
      final.uutf
      final.yojson
    ];
  };

  ocaml-lsp = prev.ocaml-lsp.overrideAttrs {
    # Its libraries are private, and shared with these two.
    buildPhase = ''
      runHook preBuild
      dune build -p ocaml-lsp-server,jsonrpc,lsp ''${enableParallelBuilding:+-j $NIX_BUILD_CORES} @install
      runHook postBuild
    '';
    buildInputs = [
      final.async
      final.base
      final.cmarkit
      final.core
      final.core_unix
      final.csexp
      final.file_path
      final.merlin-lib
      final.ocamlc-loc
      final.odoc-parser
      final.ppx_jane
      final.ppx_js_style
      final.ppx_yojson_conv
      final.re
      final.re2
      final.spawn
      final.uutf
      final.yojson
    ];
  };

  # The cram tests otherwise show dune failing to create its cache.
  odoc = prev.odoc.overrideAttrs (old: {
    preCheck = ''
      export DUNE_CACHE=disabled
    ''
    + old.preCheck;
  });

  odoc-parser = prev.odoc-parser.overrideAttrs {
    version = "3.2.2+ox";
    src = odocSrc;
  };

  ocamlformat-lib = (prev.ocamlformat-lib.override { version = "0.29.0"; }).overrideAttrs {
    version = "0.29.0+ox";
    src = ocamlformatSrc;
  };
  ocamlformat = (prev.ocamlformat.override { version = "0.29.0"; }).overrideAttrs {
    version = "0.29.0+ox";
    src = ocamlformatSrc;
  };

  # The tests partially apply functions, which local_ mode rejects.
  qcheck-core = prev.qcheck-core.overrideAttrs { doCheck = false; };

  # nixpkgs' name for it.
  lru_cache = janeStreet.janestreet_lru_cache;
  inherit janeStreet;
}
// janeStreet
# These would all be the fork above, whatever version they name.
//
  lib.genAttrs
    (lib.filter (n: lib.hasPrefix "ocamlformat_" n && n != "ocamlformat_0_29_0") (lib.attrNames prev))
    (
      name:
      prev.${name}.overrideAttrs (old: {
        meta = old.meta // {
          broken = true;
        };
      })
    )
