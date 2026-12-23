# A linked binding reads its own supply. A term is read "over the supply's sibling bindings"
# (specs/2026-08-18-gen-crossing-rederivation-spec.md:1048, den-ag-design), and `link` checks
# names, cycles and exactness inside one supply, so a helper one supply defines is that supply's
# own: linking a second supply that uses the same helper name never changes what the first reads,
# and `close` reads each linked node's demands in its own supply's projection.
#
# Results are written `{ a; b; }` (or with `c`). `L` is a literal term, `R` a sibling read.
{ genBind, ... }:
let
  f = import ./_crossing-fixtures.nix { inherit genBind; };
  inherit (f)
    x
    t
    sig
    imp
    termedB
    adapter
    _testHashIdentity
    ;
  c = x.contractTerm;
  str = c.prop "isString";

  L = v: termedB (t.lit v);
  R = n: termedB (t.readCtx n [ ]);
  peer = termedB (t.readFrom "peer" [ "x" ]);

  # One supply per origin; each binding's value identity is minted from its origin and name.
  supply =
    origin: bindings:
    (x.registerSupply {
      inherit bindings;
      proposals = { };
      origins = builtins.mapAttrs (_: _: origin) bindings;
      valueIdentities = builtins.mapAttrs (
        n: _: _testHashIdentity "value" [ "from" "name" ] (l: if l == "from" then origin else n)
      ) bindings;
    }).value;

  declared = imports: (x.declare (sig (builtins.mapAttrs (_: imp) imports)) { kind = "body"; }).value;
  ab = {
    a = c.any;
    b = c.any;
  };

  linkAll = builtins.foldl' (acc: r: (x.link "igloo" r acc).value);
  # Link in turn, stopping at the first refusal; the refusal's code, or `linked`.
  linkedCode =
    frag: order:
    let
      r = builtins.foldl' (acc: s: if x.isRefusal acc then acc else x.link "igloo" s acc.value) {
        value = frag;
      } order;
    in
    if x.isRefusal r then r.refusal.code else "linked";
  joined = builtins.foldl' (acc: r: acc // r.projection) { };

  closeWith =
    withAdapter: projection: fragment:
    x.close "igloo" projection { members = [ "igloo" ]; } withAdapter fragment;
  served =
    r: if x.isRefusal r then { refused = r.refusal.code; } else (r.value.body or r.value).bound;
  # declare `imports`, link `order` in turn, close with the projections joined by `//`.
  run = imports: order: served (closeWith adapter (joined order) (linkAll (declared imports) order));

  one = supply "one" {
    a = R "base";
    base = L "ONE";
  };
  two = supply "two" {
    b = R "base";
    base = L "TWO";
  };
  # `a` must be a string: `one7`'s own helper breaks it, `two7`'s helper is 7 but `b` is `Any`.
  one7 = supply "one" {
    a = R "base";
    base = L 7;
  };
  two7 = supply "two" {
    b = R "base";
    base = L 7;
  };
  three = supply "three" {
    c = R "base";
    base = L "THREE";
  };

  # Late values: a helper made with `scoped`, whose producer is the consuming target, is demanded
  # by its reader, so the reader is placed late and resolved through `wrapFn`.
  S =
    v:
    x.binding.scoped {
      file = ./_crossing-scoped-body.nix;
      scope.supplied = v;
      producer = "igloo";
      mark = x.mark.open;
    };
  late = termedB (t.readCtx "base" [ "value" ]);
  lateOne = supply "one" {
    a = late;
    base = S "ONE";
  };
  lateTwo = supply "two" {
    b = late;
    base = S "TWO";
  };
  servedLate =
    r:
    if x.isRefusal r then
      { refused = r.refusal.code; }
    else
      let
        bound = ((r.value.body or r.value).wrapFnOf { }).bound;
      in
      builtins.mapAttrs (_: v: if builtins.isAttrs v && v ? value then v.value else v) bound;
  runLate =
    imports: order: servedLate (closeWith adapter (joined order) (linkAll (declared imports) order));
in
{
  flake.tests.crossing-siblings-per-supply.test-a-later-supply-does-not-replace-an-earlier-helper = {
    expr = [
      (run ab [
        one
        two
      ])
      (run ab [
        two
        one
      ])
    ];
    expected = [
      {
        a = "ONE";
        b = "TWO";
      }
      {
        a = "ONE";
        b = "TWO";
      }
    ];
  };

  flake.tests.crossing-siblings-per-supply.test-three-supplies-each-read-their-own = {
    expr = [
      (run (ab // { c = c.any; }) [
        one
        two
        three
      ])
      (run (ab // { c = c.any; }) [
        three
        two
        one
      ])
    ];
    expected = [
      {
        a = "ONE";
        b = "TWO";
        c = "THREE";
      }
      {
        a = "ONE";
        b = "TWO";
        c = "THREE";
      }
    ];
  };

  # Every step of a chain reads the own supply, not only the first.
  flake.tests.crossing-siblings-per-supply.test-a-chain-of-helpers-stays-in-its-supply = {
    expr = run ab [
      (supply "one" {
        a = R "mid";
        mid = R "base";
        base = L "ONE";
      })
      two
    ];
    expected = {
      a = "ONE";
      b = "TWO";
    };
  };

  # A helper that is also an import of the fragment is still read in the own supply, not among
  # the crossed imports.
  # A helper named like an import the fragment has already filled is a second offer (u5jy1's
  # price 1), refused in both orders: `link` cannot tell a private helper from a second supplier.
  flake.tests.crossing-siblings-per-supply.test-a-helper-named-like-a-filled-import-is-a-second-offer = {
    expr = map (linkedCode (declared ab)) [
      [
        (supply "one" {
          b = R "a";
          a = L "A2";
        })
        (supply "two" { a = L "A1"; })
      ]
      [
        (supply "two" { a = L "A1"; })
        (supply "one" {
          b = R "a";
          a = L "A2";
        })
      ]
    ];
    expected = [
      "import-already-filled"
      "import-already-filled"
    ];
  };

  # A helper that is also an export name of the fragment: names are not filtered by signature.
  flake.tests.crossing-siblings-per-supply.test-a-helper-named-like-an-export-reads-its-own-supply = {
    expr =
      let
        frag =
          (x.declare {
            imports = builtins.mapAttrs (_: imp) ab;
            exports.base = {
              contract = c.any;
              origin = "fixture";
            };
          } { kind = "body"; }).value;
        order = [
          one
          two
        ];
      in
      served (closeWith adapter (joined order) (linkAll frag order));
    expected = {
      a = "ONE";
      b = "TWO";
    };
  };

  # One fragment linked with `one`, then used twice: no state is kept on the fragment.
  flake.tests.crossing-siblings-per-supply.test-a-linked-fragment-used-twice-keeps-its-helper = {
    expr =
      let
        withOne = linkAll (declared ab) [ one ];
        other = supply "other" {
          b = R "base";
          base = L "OTHER";
        };
        finish =
          r:
          served (
            closeWith adapter (joined [
              one
              r
            ]) (linkAll withOne [ r ])
          );
      in
      [
        (finish two)
        (finish other)
      ];
    expected = [
      {
        a = "ONE";
        b = "TWO";
      }
      {
        a = "ONE";
        b = "OTHER";
      }
    ];
  };

  # Two supplies registered under the same origin string are still two supplies.
  flake.tests.crossing-siblings-per-supply.test-one-origin-string-two-supplies-read-their-own = {
    expr = run ab [
      one
      (supply "one" {
        b = R "base";
        base = L "TWO";
      })
    ];
    expected = {
      a = "ONE";
      b = "TWO";
    };
  };

  # The contract is checked against the reader's own helper, so a violation a later supply hid
  # is reported, and a later supply's bad helper does not blame the earlier reader.
  flake.tests.crossing-siblings-per-supply.test-a-contract-reads-the-own-helper = {
    expr = [
      (
        let
          r =
            closeWith adapter
              (joined [
                one
                two7
              ])
              (
                linkAll (declared (ab // { a = str; })) [
                  one
                  two7
                ]
              );
        in
        if x.isRefusal r then r.refusal.code else (r.value.body or r.value).bound
      )
      (
        let
          r =
            closeWith adapter
              (joined [
                one7
                two
              ])
              (
                linkAll (declared (ab // { a = str; })) [
                  one7
                  two
                ]
              );
        in
        if x.isRefusal r then
          {
            inherit (r.refusal) code blamed;
          }
        else
          (r.value.body or r.value).bound
      )
    ];
    expected = [
      {
        a = "ONE";
        b = 7;
      }
      {
        code = "contract-violated";
        blamed = "supplier";
      }
    ];
  };

  # `close` reads a linked node's demands in its own supply's projection, not in the caller's.
  flake.tests.crossing-siblings-per-supply.test-close-reads-each-node-in-its-own-projection = {
    expr =
      let
        first = supply "one" { a = L "A1"; };
        second = supply "two" {
          b = L "B";
          a = peer;
        };
        third = supply "two" { b = peer; };
        frag = linkAll (declared ab);
      in
      [
        (linkedCode (declared ab) [
          first
          second
        ])
        (served (
          closeWith adapter first.projection (frag [
            first
            third
          ])
        ))
      ];
    # The first arm's `a` in the second supply is now a second offer (u5jy1); the second arm still
    # shows that a linked node's demands come from its own supply, not the argument.
    expected = [
      "import-already-filled"
      { refused = "linkset-incoherent"; }
    ];
  };

  # Late values (`invokedValue`): each reader resolves its own scoped helper, in both orders.
  flake.tests.crossing-siblings-per-supply.test-a-late-helper-reads-its-own-supply = {
    expr = [
      (runLate ab [
        lateOne
        lateTwo
      ])
      (runLate ab [
        lateTwo
        lateOne
      ])
    ];
    expected = [
      {
        a = "ONE";
        b = "TWO";
      }
      {
        a = "ONE";
        b = "TWO";
      }
    ];
  };

  # Late values (`invokedGuard`): a late contract violation a later supply hid is reported.
  flake.tests.crossing-siblings-per-supply.test-a-late-contract-reads-the-own-helper = {
    expr =
      let
        order = [
          (supply "one" {
            a = late;
            base = S 7;
          })
          lateTwo
        ];
        r = closeWith adapter (joined order) (linkAll (declared (ab // { a = str; })) order);
      in
      if x.isRefusal r then r.refusal.code else servedLate r;
    expected = "contract-violated";
  };

  # ── controls ─────────────────────────────────────────────────────────────────
  flake.tests.crossing-siblings-per-supply.test-control-distinct-helper-names = {
    expr = run ab [
      one
      (supply "two" {
        b = R "base2";
        base2 = L "TWO";
      })
    ];
    expected = {
      a = "ONE";
      b = "TWO";
    };
  };

  # A supply reading a helper it does not define is refused, whatever was linked before.
  flake.tests.crossing-siblings-per-supply.test-control-no-fallback-to-an-earlier-supply = {
    expr =
      let
        r = x.link "igloo" (supply "two" { b = R "base"; }) (linkAll (declared ab) [ one ]);
      in
      r.refusal.code or "linked";
    expected = "readctx-unresolvable-sibling";
  };

  # The documented way to share a helper: one supply.
  flake.tests.crossing-siblings-per-supply.test-control-a-shared-helper-lives-in-one-supply = {
    expr = run ab [
      (supply "one" {
        a = R "base";
        b = R "base";
        base = L "SHARED";
      })
    ];
    expected = {
      a = "SHARED";
      b = "SHARED";
    };
  };

  # A demand outside the fleet in the node's own supply is still refused.
  flake.tests.crossing-siblings-per-supply.test-control-an-own-demand-outside-the-fleet-refuses = {
    expr =
      let
        order = [
          (supply "one" { a = peer; })
          (supply "two" { b = L "B"; })
        ];
      in
      served (closeWith adapter (joined order) (linkAll (declared ab) order));
    expected = {
      refused = "linkset-incoherent";
    };
  };
}
