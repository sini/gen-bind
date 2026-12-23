# A plain value is ASSERTED, not EXACT. Nix cannot say what an unevaluated value will read, so
# "reads no target" is the caller's word, not a derived fact: the empty demand set of a `Plain`
# binding, and of any term reading one, carries `ASSERTED`. Placement admits it, so nothing that
# crosses is refused; `linked` is true only when its licence is shown, and `coherence` says
# whether its environment is complete (`complete`). Strength is EXACT, ASSERTED, APPROX, and a
# join takes the weakest.
{ genBind, ... }:
let
  f = import ./_crossing-fixtures.nix { inherit genBind; };
  inherit (f)
    x
    t
    sig
    imp
    proj
    plainB
    termedB
    wrappedB
    adapter
    pipeline
    codeOf
    _testHashIdentity
    ;
  c = x.contractTerm;

  mixed = {
    value = plainB { h = "igloo"; };
    function = plainB (a: a);
    throwing = plainB (throw "x");
    literal = termedB (t.lit 1);
    literals = termedB (
      t.attrs {
        one = t.lit 1;
        again = t.readCtx "literal" [ ];
      }
    );
    readsValue = termedB (t.readCtx "value" [ "h" ]);
    ifValue = termedB (t.ifThenElse (t.lit true) (t.lit 1) (t.readCtx "value" [ "h" ]));
    foreign = wrappedB "iceberg" (_: 1);
    ownName = wrappedB "igloo" (_: 1);
    readsBoth = termedB (
      t.list [
        (t.readCtx "foreign" [ ])
        (t.readCtx "value" [ "h" ])
      ]
    );
    readsPeer = termedB (t.readFrom "iceberg" [ "x" ]);
  };
  projection = proj mixed;
  markOf = n: projection.${n}.exact;

  # A hand-written crossing record: no registration, so it is read in the argument's projection.
  node = n: {
    binding = n;
    name = n;
    import = n;
    target = "igloo";
    record = mixed.${n};
  };
  floorNode =
    n:
    (node n)
    // {
      record = mixed.${n} // {
        mark = x.mark.floor;
      };
    };
  linkedOf =
    crossings:
    x.linked {
      unit = "igloo";
      inherit crossings projection;
    };
  coherenceOf =
    members: crossings:
    x.coherence {
      unit = "igloo";
      inherit crossings projection;
      linkset = { inherit members; };
    };
  completeOf = r: if x.isRefusal r then r.refusal.code else r.value.complete or "no-complete-field";

  place =
    deltaExact:
    let
      r = x.placement {
        staticityAdmissible = true;
        inherit deltaExact adapter;
        name = "db";
      };
    in
    if x.isRefusal r then r.refusal.code else "admitted";

  # Two supplies linked in turn; the second supply's `a` is an unused helper (`a` is already filled).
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
  # Two supplies with different names linked in turn; the `projection` argument is deliberately
  # WRONG for them, so only a node read in its own supply's projection gives the right answer.
  twoLinked =
    projection: first: second:
    let
      frag =
        (x.declare (sig {
          a = imp c.any;
          b = imp c.any;
        }) { kind = "body"; }).value;
      linkedFrag = (x.link "igloo" second (x.link "igloo" first frag).value).value;
      args = {
        unit = "igloo";
        crossings = builtins.attrValues linkedFrag.nodes;
        inherit projection;
      };
    in
    {
      linked = x.linked args;
      complete = completeOf (x.coherence (args // { linkset.members = [ "igloo" ]; }));
    };
in
{
  # Both `Plain` sites (the binding's own set and a sibling read) carry the caller's word.
  flake.tests.crossing-asserted.test-a-plain-value-is-asserted = {
    expr = map markOf [
      "value"
      "function"
      "throwing"
    ];
    expected = [
      "ASSERTED"
      "ASSERTED"
      "ASSERTED"
    ];
  };

  flake.tests.crossing-asserted.test-a-term-reading-a-plain-value-is-asserted = {
    expr = map markOf [
      "readsValue"
      "ifValue"
    ];
    expected = [
      "ASSERTED"
      "ASSERTED"
    ];
  };

  # The join takes the weakest: APPROX beats ASSERTED.
  flake.tests.crossing-asserted.test-asserted-joined-with-approx-is-approx = {
    expr = markOf "readsBoth";
    expected = "APPROX";
  };

  flake.tests.crossing-asserted.test-control-literals-and-a-peer-read-stay-exact = {
    expr = map markOf [
      "literal"
      "literals"
      "readsPeer"
    ];
    expected = [
      "EXACT"
      "EXACT"
      "EXACT"
    ];
  };

  # Placement admits ASSERTED, refuses APPROX, and refuses a mark it does not know.
  flake.tests.crossing-asserted.test-placement-admits-asserted-only-beside-exact = {
    expr = map place [
      "ASSERTED"
      "APPROX"
      "EXCAT"
    ];
    expected = [
      "admitted"
      "substrate-placement-inexact-demand"
      "substrate-placement-inexact-demand"
    ];
  };

  flake.tests.crossing-asserted.test-control-a-plain-function-crosses = {
    expr =
      let
        r = pipeline {
          imports.v = imp c.any;
          bindings.v = plainB (a: a + 1);
        };
      in
      if x.isRefusal r then codeOf r else (r.value.body.bound.v or r.value.bound.v) 1;
    expected = 2;
  };

  # `linked` is a licence: false means "not shown".
  flake.tests.crossing-asserted.test-linked-is-not-shown-for-asserted-or-approx-crossings = {
    expr = [
      (linkedOf [ (node "value") ])
      (linkedOf [
        (node "literal")
        (node "value")
      ])
      (linkedOf [ (node "ownName") ])
      (linkedOf [ (floorNode "value") ])
    ];
    expected = [
      false
      false
      false
      false
    ];
  };

  flake.tests.crossing-asserted.test-control-linked-is-shown-for-exact-crossings = {
    expr = [
      (linkedOf [ (node "literal") ])
      (linkedOf [ ])
      (linkedOf [ (node "readsPeer") ])
      (linkedOf [
        (node "readsPeer")
        (node "value")
      ])
    ];
    expected = [
      true
      true
      false
      false
    ];
  };

  flake.tests.crossing-asserted.test-coherence-says-whether-its-environment-is-complete = {
    expr = [
      (completeOf (coherenceOf [ "igloo" ] [ (node "value") ]))
      (completeOf (coherenceOf [ "igloo" ] [ (node "literal") ]))
      (completeOf (
        coherenceOf
          [
            "igloo"
            "iceberg"
          ]
          [ (node "readsPeer") ]
      ))
      ((coherenceOf
        [
          "igloo"
          "iceberg"
        ]
        [ (node "readsPeer") ]
      ).value.environment or "no-environment-field"
      )
    ];
    expected = [
      false
      true
      true
      [ "iceberg" ]
    ];
  };

  flake.tests.crossing-asserted.test-control-an-incomplete-environment-still-refuses-a-non-member = {
    expr = completeOf (
      coherenceOf
        [ "igloo" ]
        [
          (node "readsPeer")
          (node "value")
        ]
    );
    expected = "linkset-incoherent";
  };

  # `derived` reads each linked crossing in its own supply's projection, never the joined one.
  flake.tests.crossing-asserted.test-derived-reads-the-own-supply-not-an-empty-argument = {
    # An empty argument: read by mistake it names neither crossing.
    expr = twoLinked { } (supply "one" { a = termedB (t.lit 1); }) (
      supply "two" { b = termedB (t.lit 2); }
    );
    expected = {
      linked = true;
      complete = true;
    };
  };

  flake.tests.crossing-asserted.test-derived-reads-the-own-supply-not-an-argument-calling-it-exact = {
    # An argument in which `a` is a literal: read by mistake it answers true.
    expr = twoLinked (proj {
      a = termedB (t.lit 3);
      b = termedB (t.lit 2);
    }) (supply "one" { a = plainB 1; }) (supply "two" { b = termedB (t.lit 2); });
    expected = {
      linked = false;
      complete = false;
    };
  };

  # `derived` reads every crossing, Floor-marked ones too, so a hand-written Floor record without
  # `name` is refused by name, catchably, where it was never read before.
  flake.tests.crossing-asserted.test-a-nameless-floor-record-is-refused-catchably = {
    expr =
      (builtins.tryEval (linkedOf [ (builtins.removeAttrs (floorNode "value") [ "name" ]) ])).success;
    expected = false;
  };

  flake.testsError.crossing-asserted.test-a-nameless-floor-record-is-refused-by-name = {
    expr = linkedOf [ (builtins.removeAttrs (floorNode "value") [ "name" ]) ];
    expectedError = {
      type = "ThrownError";
      msg = "^gen-bind[.]crossing: a crossing record in `crossings` has no `name`, the import its demand set is read under$";
    };
  };
}
