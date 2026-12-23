# An import takes one supplier. A SECOND OFFER is a binding, in a supply being linked, whose name
# is a declared import that is already filled. The same declaration again (`nodeUnion`'s rule: one
# crossing identity, one origin, one source position) changes nothing; the same value identity
# declared elsewhere is `crossing-origin-conflict`; anything else is refused, never dropped:
# `import-already-filled` under `one`, `merge-policy-not-built` under the policies not built yet.
# No value is read or compared. Every refusal names each offer's origin, site and target, which
# bindings of the new supply read the name (`readBy`), and a `remedy`.
{ genBind, ... }:
let
  f = import ./_crossing-fixtures.nix { inherit genBind; };
  inherit (f)
    x
    t
    adapter
    _testHashIdentity
    ;
  c = x.contractTerm;
  mint = _testHashIdentity;
  mark = x.mark.open;
  plain = value: x.binding.plain { inherit value mark; };
  str = c.prop "isString";
  imp = merge: contract: {
    inherit merge contract;
    required = true;
    sealed = false;
    origin = "decl";
    satisfiedBy = null;
  };
  declared =
    imports:
    (x.declare {
      inherit imports;
      exports = { };
    } { kind = "body"; }).value;
  id = n: mint "value" [ "of" ] (_: n);
  # The factory: ONE written `user`.
  user =
    origin: value: v:
    (x.registerSupply {
      bindings.user = v;
      proposals = { };
      origins.user = origin;
      valueIdentities.user = id value;
    }).value;
  a = user "a.nix" "a" (plain "A");
  b = user "b.nix" "b" (plain "B");
  bad = user "bad.nix" "bad" (plain 7);
  otherOrigin = user "c.nix" "a" (plain "A");
  otherValue = user "a.nix" "a2" (plain "A2");
  otherBody = user "a.nix" "a" (plain "A2");
  throwing = user "t.nix" "t" (plain (throw "read"));
  otherPlace =
    (x.registerSupply {
      bindings.user = plain "A";
      proposals = { };
      origins.user = "a.nix";
      valueIdentities.user = id "a";
    }).value;
  mapped =
    (x.registerSupply {
      bindings = builtins.mapAttrs (_: plain) { user = "A"; };
      proposals = { };
      origins.user = "a.nix";
      valueIdentities.user = id "a";
    }).value;
  shell =
    (x.registerSupply {
      bindings.shell = plain "zsh";
      proposals = { };
      origins.shell = "s.nix";
      valueIdentities.shell = id "s";
    }).value;
  # `//` keeps the position of `a`'s written `user`.
  andShell =
    s: origin: value:
    (x.registerSupply {
      bindings = s.supply.bindings // {
        shell = plain "zsh";
      };
      proposals = { };
      origins = {
        user = origin;
        shell = "s.nix";
      };
      valueIdentities = {
        user = id value;
        shell = id "s";
      };
    }).value;
  group =
    (x.registerSupply {
      bindings.group = plain "wheel";
      proposals = { };
      origins.group = "g.nix";
      valueIdentities.group = id "g";
    }).value;
  helperReader =
    (x.registerSupply {
      bindings = {
        b = x.binding.termed {
          term = t.readCtx "user" [ ];
          inherit mark;
        };
        user = plain "X";
      };
      proposals = { };
      origins = {
        b = "h.nix";
        user = "h.nix";
      };
      valueIdentities = {
        b = id "hb";
        user = id "hu";
      };
    }).value;

  one = {
    user = imp "one" c.any;
  };
  policies = [
    "one"
    "first"
    "concat"
    "joinDeclared"
  ];
  withPolicy = p: { user = imp p c.any; };

  # Link each supply in turn for `igloo`; stop at the first refusal.
  linkAll =
    frag: order:
    builtins.foldl' (acc: r: if x.isRefusal acc then acc else x.link "igloo" r acc.value) {
      value = frag;
      __ok = true;
    } order;
  closeOf =
    r: if x.isRefusal r then r else x.close "igloo" { } { members = [ "igloo" ]; } adapter r.value;
  # The served answer, or the refusal code; a refusal must survive `tryEval (deepSeq …)`.
  outcome =
    r:
    if x.isRefusal r then
      (
        if (builtins.tryEval (builtins.deepSeq r.refusal true)).success then
          r.refusal.code
        else
          "refusal-throws"
      )
    else
      let
        cl = closeOf r;
      in
      if x.isRefusal cl then cl.refusal.code else (cl.value.body or cl.value).bound;
  run = imports: order: outcome (linkAll (declared imports) order);
  crossingsOf = r: if x.isRefusal r then r.refusal.code else builtins.length r.value.crossings;
  witnessOf = r: r.refusal.witness or [ ];
in
{
  flake.tests.crossing-second-supplier.test-a-second-supplier-is-refused-in-both-orders = {
    expr =
      map
        (
          order:
          let
            r = linkAll (declared one) order;
          in
          {
            code = outcome r;
            origins = map (w: w.origins) (witnessOf r);
            blamed = r.refusal.blamed or null;
          }
        )
        [
          [
            a
            b
          ]
          [
            b
            a
          ]
        ];
    expected = [
      {
        code = "import-already-filled";
        origins = [
          [
            "a.nix"
            "b.nix"
          ]
        ];
        blamed = "supplier";
      }
      {
        code = "import-already-filled";
        origins = [
          [
            "b.nix"
            "a.nix"
          ]
        ];
        blamed = "supplier";
      }
    ];
  };

  flake.tests.crossing-second-supplier.test-an-unbuilt-policy-refuses-a-second-supplier = {
    expr = map (
      p:
      map (order: outcome (linkAll (declared (withPolicy p)) order)) [
        [
          a
          b
        ]
        [
          b
          a
        ]
      ]
    ) (builtins.tail policies);
    expected = builtins.genList (_: [
      "merge-policy-not-built"
      "merge-policy-not-built"
    ]) 3;
  };

  flake.tests.crossing-second-supplier.test-the-same-value-identity-from-another-origin-refuses = {
    expr = run one [
      a
      otherOrigin
    ];
    expected = "crossing-origin-conflict";
  };

  flake.tests.crossing-second-supplier.test-the-same-value-identity-written-elsewhere-refuses = {
    expr = run one [
      a
      otherPlace
    ];
    expected = "crossing-origin-conflict";
  };

  flake.tests.crossing-second-supplier.test-another-value-identity-at-the-same-place-refuses = {
    expr = run one [
      a
      otherValue
    ];
    expected = "import-already-filled";
  };

  # A different offer is refused before its value is looked at, so a bad one is no longer silent.
  flake.tests.crossing-second-supplier.test-a-contract-breaking-second-offer-is-not-silent = {
    expr = map (run { user = imp "one" str; }) [
      [
        a
        bad
      ]
      [
        bad
        a
      ]
    ];
    expected = [
      "import-already-filled"
      "import-already-filled"
    ];
  };

  flake.tests.crossing-second-supplier.test-a-throwing-second-offer-is-refused-without-reading-it = {
    expr = run one [
      a
      throwing
    ];
    expected = "import-already-filled";
  };

  # Price 2: a positionless supply linked twice cannot be told from a second declaration.
  flake.tests.crossing-second-supplier.test-a-positionless-supply-linked-twice-refuses = {
    expr =
      let
        r = linkAll (declared one) [
          mapped
          mapped
        ];
      in
      {
        code = outcome r;
        remedies = map (w: w.remedy) (witnessOf r);
      };
    expected = {
      code = "crossing-origin-conflict";
      remedies = [
        "a binding set built with `mapAttrs` has no source position, so a repeat cannot be told from a second declaration; link the supply once"
      ];
    };
  };

  flake.tests.crossing-second-supplier.test-one-fragment-linked-for-two-targets-refuses-and-shows-both = {
    expr =
      let
        r = x.link "iceberg" a (x.link "igloo" a (declared one)).value;
      in
      {
        code = outcome r;
        targets = map (w: w.targets) (witnessOf r);
      };
    expected = {
      code = "import-already-filled";
      targets = [
        [
          "igloo"
          "iceberg"
        ]
      ];
    };
  };

  flake.tests.crossing-second-supplier.test-only-the-filled-name-is-refused = {
    expr =
      let
        r =
          linkAll
            (declared (
              one
              // {
                shell = imp "one" c.any;
              }
            ))
            [
              a
              shell
              b
            ];
      in
      {
        code = outcome r;
        names = map (w: w.name) (witnessOf r);
      };
    expected = {
      code = "import-already-filled";
      names = [ "user" ];
    };
  };

  # An accepted repeat still crosses the supply's new names.
  flake.tests.crossing-second-supplier.test-an-accepted-repeat-still-crosses-new-names = {
    expr =
      run
        (
          one
          // {
            shell = imp "one" c.any;
          }
        )
        [
          a
          (andShell a "a.nix" "a")
        ];
    expected = {
      user = "A";
      shell = "zsh";
    };
  };

  flake.tests.crossing-second-supplier.test-a-witness-names-a-reader-of-the-refused-name = {
    expr =
      let
        r = linkAll (declared one) [
          a
          helperReader
        ];
      in
      map (w: { inherit (w) name readBy policy; }) (witnessOf r);
    expected = [
      {
        name = "user";
        readBy = [ "b" ];
        policy = "one";
      }
    ];
  };

  flake.tests.crossing-second-supplier.test-every-refusal-carries-a-remedy = {
    expr =
      builtins.all
        (
          r:
          x.isRefusal r
          && builtins.all (w: builtins.isString (w.remedy or null) && w.remedy != "") (witnessOf r)
          && witnessOf r != [ ]
        )
        [
          (linkAll (declared one) [
            a
            b
          ])
          (linkAll (declared (withPolicy "concat")) [
            a
            b
          ])
          (linkAll (declared one) [
            a
            otherOrigin
          ])
          (linkAll (declared one) [
            mapped
            mapped
          ])
        ];
    expected = true;
  };

  flake.tests.crossing-second-supplier.test-after-a-merge-every-held-supplier-is-named = {
    expr =
      let
        frag = declared one;
        merged = (x.merge (x.link "igloo" a frag).value (x.link "igloo" b frag).value).value;
        r = x.link "igloo" bad merged;
      in
      {
        code = outcome r;
        origins = map (w: builtins.sort (p: q: p < q) w.origins) (witnessOf r);
      };
    expected = {
      code = "import-already-filled";
      origins = [
        [
          "a.nix"
          "b.nix"
          "bad.nix"
        ]
      ];
    };
  };

  # ── controls ─────────────────────────────────────────────────────────────────
  flake.tests.crossing-second-supplier.test-control-one-supplier-works-under-every-policy = {
    expr = map (p: run (withPolicy p) [ a ]) policies;
    expected = builtins.genList (_: { user = "A"; }) 4;
  };

  flake.tests.crossing-second-supplier.test-control-the-same-declaration-again-changes-nothing = {
    expr = map (
      p:
      let
        r = linkAll (declared (withPolicy p)) [
          a
          a
        ];
      in
      {
        served = outcome r;
        crossings = crossingsOf r;
      }
    ) policies;
    expected = builtins.genList (_: {
      served = {
        user = "A";
      };
      crossings = 1;
    }) 4;
  };

  flake.tests.crossing-second-supplier.test-control-a-contract-breaking-sole-offer-is-refused-at-close = {
    expr = run { user = imp "one" str; } [ bad ];
    expected = "contract-violated";
  };

  flake.tests.crossing-second-supplier.test-control-new-names-in-later-supplies-cross = {
    expr =
      let
        both = one // {
          shell = imp "one" c.any;
        };
      in
      [
        (run both [
          b
          (andShell b "b.nix" "b")
        ])
        (run both [
          a
          shell
        ])
        (run both [
          shell
          a
        ])
      ];
    expected = [
      {
        user = "B";
        shell = "zsh";
      }
      {
        user = "A";
        shell = "zsh";
      }
      {
        user = "A";
        shell = "zsh";
      }
    ];
  };

  flake.tests.crossing-second-supplier.test-control-an-offer-for-a-name-not-imported-is-ignored = {
    expr = [
      (run one [
        group
        a
      ])
      (run one [
        a
        group
      ])
    ];
    expected = [
      { user = "A"; }
      { user = "A"; }
    ];
  };

  flake.tests.crossing-second-supplier.test-control-after-a-merge-the-same-declaration-again-is-accepted = {
    expr =
      let
        frag = declared one;
        merged = (x.merge (x.link "igloo" a frag).value (x.link "igloo" b frag).value).value;
      in
      crossingsOf (x.link "igloo" a merged);
    expected = 2;
  };

  flake.tests.crossing-second-supplier.test-control-an-import-a-merge-reopened-is-open = {
    expr = crossingsOf (
      x.link "igloo" b (x.merge (x.link "igloo" a (declared one)).value (declared one)).value
    );
    expected = 2;
  };

  # The limit (price 4): one factory place with the same identity and origin but another body is
  # taken as the same declaration; the first body stays. Unchanged, and put to the owner.
  flake.tests.crossing-second-supplier.test-limit-one-factory-another-body-keeps-the-first = {
    expr = run one [
      a
      otherBody
    ];
    expected = {
      user = "A";
    };
  };
}
