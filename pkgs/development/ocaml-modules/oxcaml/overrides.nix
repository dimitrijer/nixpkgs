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

  # Our own patches, for packages opam-repository has none for.
  patched =
    name:
    prev.${name}.overrideAttrs (old: {
      patches = lib.toList (old.patches or [ ]) ++ [ (./patches + "/${name}.patch") ];
    });

  irminPatched =
    pkg:
    pkg.overrideAttrs (old: {
      patches = lib.toList (old.patches or [ ]) ++ [ ./patches/irmin.patch ];
    });

  # ppx_inline_test and ppx_expect reject let%test_module in favour of
  # module%test.
  allowLetTestModule =
    pkg:
    pkg.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        find . \( -name dune -o -name dune.drom \) -exec sed -z -i -E \
          's/\(pps([^()]*\b(ppx_inline_test|ppx_expect|ppx_jane)\b)/(pps -inline-test-allow-let-test-module\1/g' {} +
      '';
    });

  # OxCaml needs the .cmi files of transitive dependencies too.
  withTransitiveDeps =
    pkg:
    pkg.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        sed -i '/(implicit_transitive_deps false)/d' dune-project
      '';
    });

  withInputs =
    pkg: inputs:
    pkg.overrideAttrs (old: {
      propagatedBuildInputs = (old.propagatedBuildInputs or [ ]) ++ inputs;
    });

  # Tests that spawn domains need an OxCaml built with multidomain.
  multidomainTests = pkg: pkg.overrideAttrs { doCheck = final.ocaml.multidomain or false; };

  # OxCaml's ppxlib does not have special_function' yet, and OxCaml records
  # packs in bytecode and interfaces too.
  fixWhy3 =
    why3:
    why3.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace src/util/debug_optim.ml \
          --replace-fail "special_function'" special_function \
          --replace-fail '(Ldot (Lident "Debug","dprintf"))' '"Debug.dprintf"'
        substituteInPlace Makefile.in --replace-fail \
          '$(LIBCMX): OFLAGS += -for-pack Why3' \
          '$(LIBCMX): OFLAGS += -for-pack Why3
        $(LIBCMO) $(LIBCMI): BFLAGS += -for-pack Why3'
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

  cohttp = withoutForbiddenBase prev.cohttp;
  http = withoutForbiddenBase prev.http;

  utop = prev.utop.overrideAttrs {
    version = "2.17.0+ox";
    src = fetchFromGitHub {
      owner = "oxcaml";
      repo = "utop";
      rev = "4b8c896b126945da2db0549c1fe717d4f0f41ef0"; # 5.4.0-ox9
      hash = "sha256-QPSWchqSkoYfQJT9w2TaTObSgIkQfVoo6oTOl+SGBsE=";
    };
  };

  alcotest = multidomainTests prev.alcotest;
  grenier = multidomainTests (patched "grenier");
  asn1-combinators = multidomainTests prev.asn1-combinators;
  qcheck-lin = multidomainTests prev.qcheck-lin;
  qcheck-stm = multidomainTests prev.qcheck-stm;
  domainslib = multidomainTests prev.domainslib;
  httpcats = multidomainTests prev.httpcats;
  matrix = multidomainTests (patched "matrix");
  tls-miou-unix = multidomainTests prev.tls-miou-unix;

  # In OxCaml only Sys.with_async_exns catches exceptions from signal handlers
  # and stack overflows, which these tests expect try to.
  windtrap = prev.windtrap.overrideAttrs { doCheck = false; };
  ppx_windtrap = (patched "ppx_windtrap").overrideAttrs { doCheck = false; };
  thumper = prev.thumper.overrideAttrs { doCheck = false; };

  # Our patch makes its private modules public, which this test looks for.
  cascade = (multidomainTests (withTransitiveDeps (patched "cascade"))).overrideAttrs (old: {
    postPatch = old.postPatch + ''
      rm -r test/cram/public_modules.t
    '';
  });

  mosaic = (multidomainTests prev.mosaic).overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace packages/mosaic/test/loop/test_loop.ml \
        --replace-fail 'Queue.pop pending ()' '(Queue.pop pending) ()'
    '';
  });

  # OxCaml's toplevel warns about Domain.spawn in the documentation.
  saturn = (multidomainTests (withTransitiveDeps prev.saturn)).overrideAttrs (old: {
    postPatch = old.postPatch + ''
      substituteInPlace src/dune --replace-fail ' skiplist.mli' ""
    '';
  });

  # The expected output of its mdx tests is that of the stock toplevel.
  domain-local-await = (withTransitiveDeps prev.domain-local-await).overrideAttrs {
    doCheck = false;
  };
  domain-local-timeout = multidomainTests (withTransitiveDeps (patched "domain-local-timeout"));
  git = withTransitiveDeps prev.git;
  git-mirage = withTransitiveDeps prev.git-mirage;
  git-paf = withTransitiveDeps prev.git-paf;
  git-unix = withTransitiveDeps (patched "git-unix");
  index = withTransitiveDeps (patched "index");
  multicore-bench = withTransitiveDeps (patched "multicore-bench");
  unix-errno = withTransitiveDeps prev.unix-errno;

  # Its libraries link these, but nixpkgs only has them as test inputs.
  console = multidomainTests (
    withInputs (withTransitiveDeps prev.console) [
      final.cmdliner
      final.logs
    ]
  );

  # OxCaml's toplevel warns about Unix.putenv in the tutorial.
  console-eio = (multidomainTests (withTransitiveDeps prev.console-eio)).overrideAttrs (old: {
    postPatch = old.postPatch + ''
      substituteInPlace doc/eio/dune --replace-fail 'index.mld tutorial.mld' index.mld
    '';
  });

  # The v0.18 ppxes no longer propagate these.
  farith = withInputs prev.farith [ final.base ];
  otfed = withInputs prev.otfed [ final.stdio ];
  ppx_cold = withInputs prev.ppx_cold [ final.base ];

  # The last version for js_of_ocaml < 6.5.0.
  brr = prev.brr.overrideAttrs (
    finalAttrs: old: {
      version = "0.0.9";
      src = fetchurl {
        url = "https://erratique.ch/software/brr/releases/brr-${finalAttrs.version}.tbz";
        hash = "sha256-Zuh+DRpGxB8DxrLnLyf8Ok+YJDQwWiaI59HlZKdD4Jk=";
      };
      meta = old.meta // {
        broken = false;
      };
    }
  );

  biotk = allowLetTestModule (patched "biotk");
  drom = allowLetTestModule prev.drom;
  ez_cmdliner = allowLetTestModule prev.ez_cmdliner;
  ez_opam_file = allowLetTestModule prev.ez_opam_file;
  ez_subst = allowLetTestModule prev.ez_subst;
  kdl = allowLetTestModule prev.kdl;
  ocplib_stuff = allowLetTestModule prev.ocplib_stuff;
  patricia-tree = allowLetTestModule prev.patricia-tree;

  irmin-chunk = irminPatched prev.irmin-chunk;
  irmin-git = irminPatched prev.irmin-git;
  irmin-pack = irminPatched prev.irmin-pack;
  irmin-test = irminPatched prev.irmin-test;

  # Its build runs the program, which spawns a domain.
  kapla = prev.kapla.overrideAttrs (old: {
    meta = old.meta // {
      broken = !(final.ocaml.multidomain or false);
    };
  });

  # Its tests expect the variants of yojson 3.
  atdgen = (patched "atdgen").overrideAttrs { doCheck = false; };

  containers-data = prev.containers-data.overrideAttrs { inherit (final.containers) patches; };

  # The expected output of these is that of the stock toplevel.
  eio = prev.eio.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      rm lib_eio/tests/{semaphore,trace}.md
    '';
  });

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

  # The compiler has a module named Cfg too.
  config = (patched "config").overrideAttrs {
    postPatch = ''
      mv config/cfg.ml config/config_target.ml
      mv config/cfg.mli config/config_target.mli
    '';
  };

  # The last commit before upstream's LLVM backend, for its move to OxCaml.
  magic-trace = prev.magic-trace.overrideAttrs (old: {
    version = "1.2.4-unstable-2026-02-04";
    src = fetchFromGitHub {
      owner = "janestreet";
      repo = "magic-trace";
      rev = "00df4bbe92d943e242496b12024ae8185fda459c";
      hash = "sha256-ywWtx4eRyib0wEVp1BCBtqiH/ja40KtHTcmVZiCZ7Bc=";
    };
    # The bundled copy predates v0.18.
    postPatch = (old.postPatch or "") + ''
      rm -r vendor/fzf
    '';
    buildInputs = old.buildInputs ++ [
      final.expect_test_helpers_core
      final.ocaml_intrinsics
    ];
  });

  # Its tests check that the stock compiler's optimiser removes allocations.
  ppx_deriving_hash = (patched "ppx_deriving_hash").overrideAttrs { doCheck = false; };

  # The tests link two libraries that share a module name, which OxCaml rejects.
  ppx_marshal = (patched "ppx_marshal").overrideAttrs { doCheck = false; };

  frama-c = prev.frama-c.override (old: {
    frama-c =
      (old.frama-c.override (o: {
        why3 = fixWhy3 o.why3;
      })).overrideAttrs
        (o: {
          patches = (o.patches or [ ]) ++ [ ./patches/frama-c.patch ];
          # make install otherwise rebuilds it in dev mode, where warnings are
          # errors.
          installFlags = o.installFlags ++ [ "DUNE_BUILD_OPTS=--release" ];
        });
  });
  frama-c-luncov = prev.frama-c-luncov.override (old: {
    why3 = fixWhy3 old.why3;
  });
  lambdapi =
    (prev.lambdapi.override (old: {
      why3 = fixWhy3 old.why3;
    })).overrideAttrs
      { patches = [ ./patches/lambdapi.patch ]; };

  # OCamlBrowser uses the stock compiler's Typedtree throughout.
  labltk = (patched "labltk").overrideAttrs {
    postPatch = ''
      substituteInPlace Makefile \
        --replace-fail 'cd browser; $(MAKE) install' true
    '';
    buildFlags = [
      "library"
      "opt"
    ];
  };

  # The expected output is that of the stock compiler's pretty-printer.
  landmarks-ppx = (patched "landmarks-ppx").overrideAttrs { doCheck = false; };

  # mldoc has angstrom export unsafe_lookahead, but its patch does so inside
  # OxCaml's [%%template:] block, which would need a portable version of it.
  mldoc = prev.mldoc.override {
    angstrom = final.angstrom.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        sed -i -e '/^val unsafe_lookahead/d' lib/angstrom.mli
        substituteInPlace lib/angstrom.mli \
          --replace-fail 'type bigstring = Bigstringaf.t' \
            "type bigstring = Bigstringaf.t
        val unsafe_lookahead : 'a t -> 'a t"
      '';
    });
  };

  # OxCaml runs [@@noalloc] externals on its own stack, which R rejects.
  ocaml-r = prev.ocaml-r.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace lib/OCamlR.ml --replace-fail ' [@@noalloc]' ""
    '';
  });

  multipart_form-lwt = prev.multipart_form-lwt.overrideAttrs {
    inherit (final.multipart_form) patches;
  };
  multipart_form-miou = prev.multipart_form-miou.overrideAttrs {
    inherit (final.multipart_form) patches;
  };
  rtop = prev.rtop.overrideAttrs { inherit (final.reason) patches; };

  # One of the build steps runs a test that spawns domains.
  z3 = prev.z3.override (old: {
    z3 = old.z3.overrideAttrs (o: {
      postPatch =
        (o.postPatch or "")
        + lib.optionalString (!(final.ocaml.multidomain or false)) ''
          substituteInPlace src/api/ml/CMakeLists.txt \
            --replace-fail 'if (OCAML_VERSION VERSION_GREATER_EQUAL "5.0")' 'if (FALSE)'
        '';
    });
  });

  # OxCaml records packs in bytecode and interfaces too.
  oxenstored = prev.oxenstored.override (old: {
    xen = old.xen.overrideAttrs (o: {
      postPatch = (o.postPatch or "") + ''
        echo 'OCAMLCFLAGS += -for-pack Xenbus' >> tools/ocaml/libs/xb/Makefile
        echo 'OCAMLCFLAGS += -for-pack Xenstore' >> tools/ocaml/libs/xs/Makefile
      '';
    });
  });

  # The cram tests list the compiler's outputs, and OxCaml also writes .cms.
  hxd = prev.hxd.overrideAttrs { doCheck = false; };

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
// lib.genAttrs (import ./patched.nix) patched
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
