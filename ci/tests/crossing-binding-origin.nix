# The 2026-09-30 ruling. A binding's VALUE is part of its
# crossing identity, so user=alice and user=bob crossing one target are two crossings. Where two
# operands hold one crossing id, the pair is the same binding iff it was declared at the same
# site, the supplier's `origin` plus the source position of the binding's attribute; a pair
# declared apart is refused by name at MERGE, never dropped; a gate's branches are alternatives. Both
# per-binding maps are total at registration, and a value identity is a minted node, never a bare
# name. A pair whose sites are both null cannot show it was declared once and refuses too (K1, arm
# (b)). Spec: specs/2026-10-02-gen-bind-relata-identity-origin-merge-spec.md (den-ag-design) §3a.
#
# Every supply below is WRITTEN in this file, one literal each, so each `user` attribute carries
# its own source position.
{ genBind, ... }:
let
  f = import ./_crossing-fixtures.nix { inherit genBind; };
  inherit (f)
    x
    sig
    imp
    wrappedB
    entity
    _testHashIdentity
    ;
  c = x.contractTerm;

  fragment = (x.declare (sig { user = imp c.any; }) null).value;
  link = target: r: (x.link target r fragment).value;
  outcome =
    m:
    if x.isOk m then
      { nodes = builtins.length (builtins.attrNames m.value.nodes); }
    else
      { refused = m.refusal.code; };

  alice =
    (x.registerSupply {
      bindings.user = wrappedB "den" (_: "alice");
      proposals = { };
      origins.user = "users/alice.nix";
      valueIdentities.user = entity "alice";
    }).value;
  bob =
    (x.registerSupply {
      bindings.user = wrappedB "den" (_: "bob");
      proposals = { };
      origins.user = "users/bob.nix";
      valueIdentities.user = entity "bob";
    }).value;
  # Two DIFFERENT bodies declared in ONE file under one file-granular origin.
  aliceV1 =
    (x.registerSupply {
      bindings.user = wrappedB "den" (_: "alice-v1");
      proposals = { };
      origins.user = "users.nix";
      valueIdentities.user = entity "alice";
    }).value;
  aliceV2 =
    (x.registerSupply {
      bindings.user = wrappedB "den" (_: "alice-v2");
      proposals = { };
      origins.user = "users.nix";
      valueIdentities.user = entity "alice";
    }).value;
  imported =
    (x.registerSupply (import ./_crossing-origin-supply.nix { inherit wrappedB entity; })).value;
  importedAgain =
    (x.registerSupply (import ./_crossing-origin-supply.nix { inherit wrappedB entity; })).value;

  registerWith =
    maps:
    x.registerSupply (
      {
        bindings.user = wrappedB "den" (_: "alice");
        proposals = { };
        origins.user = "users/alice.nix";
        valueIdentities.user = entity "alice";
      }
      // maps
    );
  node = l: l.nodes.${builtins.head l.crossings};
  # R1: one factory, so one written `user` attribute for every body passed in.
  factory =
    body:
    (x.registerSupply {
      bindings.user = wrappedB "den" body;
      proposals = { };
      origins.user = "users.nix";
      valueIdentities.user = entity "alice";
    }).value;
  # R2: `mapAttrs` builds the attribute, so it carries no position.
  mapped =
    body:
    (x.registerSupply {
      bindings = builtins.mapAttrs (_: b: wrappedB "den" b) { user = body; };
      proposals = { };
      origins.user = "users.nix";
      valueIdentities.user = entity "alice";
    }).value;
  # One written binding, so ONE source position; only the declared origin differs.
  aliceHere = (registerWith { }).value;
  aliceElsewhere = (registerWith { origins.user = "users/alice-too.nix"; }).value;

  # `link` meets a node already there only after a `merge` with a fragment that still imports the
  # name, which opens the import again: link `first`, merge with the declared fragment, link `second`.
  relink = first: second: x.link "igloo" second (x.merge (link "igloo" first) fragment).value;
  # Each node's origin and body, so a replaced node is visible and not only a node count.
  served =
    m:
    if x.isOk m then
      builtins.sort (p: q: p.origin < q.origin) (
        map (n: {
          inherit (n) origin;
          body = n.record.body null;
        }) (builtins.attrValues m.value.nodes)
      )
    else
      { refused = m.refusal.code; };
  # ONE written `user` offered with any binding, beside any siblings: every offer shares its identity,
  # origin and position, so a pair differs only in what its binding records and in its body.
  offer =
    user: siblings:
    (x.registerSupply {
      bindings = siblings // {
        inherit user;
      };
      proposals = { };
      origins = builtins.mapAttrs (_: _: "users.nix") siblings // {
        user = "users.nix";
      };
      valueIdentities = builtins.mapAttrs (n: _: entity n) siblings // {
        user = entity "alice";
      };
    }).value;
  marked = mark: value: x.binding.plain { inherit mark value; };
  open = marked x.mark.open;
  reads = target: f.termedB (x.term.readFrom target [ "x" ]);
  readsSibling = f.termedB (x.term.readCtx "h" [ ]);
  # The outcome of a merge in both orders, and what each order's refusal says differs.
  differing =
    p: q:
    map
      (
        m:
        if x.isOk m then
          "one node"
        else
          {
            inherit (m.refusal) code;
            differs = map (w: w.differs) m.refusal.witness;
          }
      )
      [
        (x.merge (link "igloo" p) (link "igloo" q))
        (x.merge (link "igloo" q) (link "igloo" p))
      ];
  refusedBothWays =
    fields:
    let
      one = {
        code = "crossing-origin-conflict";
        differs = [ fields ];
      };
    in
    [
      one
      one
    ];
  # What a gate delivers. The import is optional, so a branch that leaves it open still closes.
  gateDecl =
    contract:
    (x.declare (sig {
      user = imp contract // {
        required = false;
      };
    }) { }).value;
  gateDeclared = gateDecl c.any;
  linkGate = r: (x.link "igloo" r gateDeclared).value;
  linkedA = linkGate (offer (open "a") { });
  linkedBody = linkGate (offer (open "body") { });
  linkedFloor = linkGate (offer (marked x.mark.floor "floor") { });
  linkedBob = linkGate bobPlain;
  # The owner `who`, written in `file`; `built` has no source position.
  owner =
    file: who:
    (x.registerSupply {
      bindings.user = open who;
      proposals = { };
      origins.user = file;
      valueIdentities.user = entity who;
    }).value;
  written = file: who: linkGate (owner file who);
  positionless = linkGate built;
  built =
    (x.registerSupply {
      bindings = builtins.mapAttrs (_: open) { user = "alice"; };
      proposals = { };
      origins.user = "users.nix";
      valueIdentities.user = entity "alice";
    }).value;
  linkedElsewhere =
    linkGate
      (x.registerSupply {
        bindings.user = open "elsewhere";
        proposals = { };
        origins.user = "users/alice-too.nix";
        valueIdentities.user = entity "alice";
      }).value;
  bobPlain =
    (x.registerSupply {
      bindings.user = open "bob";
      proposals = { };
      origins.user = "users/bob.nix";
      valueIdentities.user = entity "bob";
    }).value;
  both = [
    "a"
    "b"
  ];
  fst = builtins.head;
  snd = pair: builtins.elemAt pair 1;
  gateOn =
    key: a: b:
    x.gate {
      enum = both;
      select = x.selectTerm.literal key;
      branches = { inherit a b; };
    };
  closed =
    g:
    let
      r = if x.isOk g then x.close "igloo" { } { members = [ ]; } f.adapter g.value else g;
    in
    if x.isOk r then r.value.body.bound or { } else r.refusal.code;
  twoImports =
    (x.declare (sig {
      user = imp c.any;
      group = imp c.any;
    }) null).value;
  wheel =
    (x.registerSupply {
      bindings.group = wrappedB "den" (_: "wheel");
      proposals = { };
      origins.group = "groups/wheel.nix";
      valueIdentities.group = entity "wheel";
    }).value;
in
{
  # Q1a: the den fan-out. One `{ user, ... }` fragment, alice and bob, one host target.
  flake.tests.crossing-binding-origin.test-fanout-two-values-one-target-are-two-crossings = {
    expr = outcome (x.merge (link "igloo" alice) (link "igloo" bob));
    expected = {
      nodes = 2;
    };
  };

  flake.tests.crossing-binding-origin.test-binding-relatum-carries-the-value = {
    expr = [
      ((node (link "igloo" alice)).binding == (node (link "igloo" bob)).binding)
      (
        (node (link "igloo" alice)).binding
        == _testHashIdentity "binding" [ "key" "value" ] (l: if l == "key" then "user" else entity "alice")
      )
    ];
    expected = [
      false
      true
    ];
  };

  # Q1b (E2): one written binding under two declared origins, refused by name in both orders.
  flake.tests.crossing-binding-origin.test-different-origins-refuse-by-name = {
    expr = [
      (outcome (x.merge (link "igloo" aliceHere) (link "igloo" aliceElsewhere)))
      (outcome (x.merge (link "igloo" aliceElsewhere) (link "igloo" aliceHere)))
      (map (w: w.origins)
        (x.merge (link "igloo" aliceHere) (link "igloo" aliceElsewhere)).refusal.witness or [ ]
      )
    ];
    expected = [
      { refused = "crossing-origin-conflict"; }
      { refused = "crossing-origin-conflict"; }
      [
        [
          "users/alice.nix"
          "users/alice-too.nix"
        ]
      ]
    ];
  };

  # The stated obligation: one file, one origin, two bodies. The attribute's position separates them.
  flake.tests.crossing-binding-origin.test-same-file-different-bodies-refuse-by-name = {
    expr = outcome (x.merge (link "igloo" aliceV1) (link "igloo" aliceV2));
    expected = {
      refused = "crossing-origin-conflict";
    };
  };

  # A gate's branches are alternatives and are not compared: `laptop` (a) and `server` (b) each write the
  # owner in their own file, and the selected one's is given, whether the two agree or not.
  flake.tests.crossing-binding-origin.test-gate-branches-declared-apart-give-the-selected = {
    expr = {
      agree = map (
        k: closed (gateOn k (written "laptop.nix" "alice") (written "server.nix" "alice"))
      ) both;
      whichFile = map (k: closed (gateOn k linkedA linkedElsewhere)) both;
      positionless = map (k: closed (gateOn k positionless positionless)) both;
    };
    expected = {
      agree = [
        { user = "alice"; }
        { user = "alice"; }
      ];
      whichFile = [
        { user = "a"; }
        { user = "elsewhere"; }
      ];
      positionless = [
        { user = "alice"; }
        { user = "alice"; }
      ];
    };
  };

  # `laptop` writes the owner, `server` leaves it open, and a second file is linked beside the gate. Where
  # `laptop` alone refuses the second file, the gate with `laptop` selected refuses it at `close`, by the
  # same name; for `server` the second file fills the name.
  flake.tests.crossing-binding-origin.test-second-file-beside-a-half-open-gate-is-refused-for-the-filled-branch = {
    expr =
      let
        laptop = written "laptop.nix" "alice";
        second = file: who: {
          alone = outcome (x.link "igloo" (owner file who) laptop);
          linked = x.isOk (x.link "igloo" (owner file who) (gateOn "a" laptop gateDeclared).value);
          closed = map (
            k: closed (x.link "igloo" (owner file who) (gateOn k laptop gateDeclared).value)
          ) both;
        };
      in
      {
        sameOwner = second "second.nix" "alice";
        otherOwner = second "second.nix" "bob";
      };
    expected = {
      sameOwner = {
        alone.refused = "crossing-origin-conflict";
        linked = true;
        closed = [
          "crossing-origin-conflict"
          { user = "alice"; }
        ];
      };
      otherOwner = {
        alone.refused = "import-already-filled";
        linked = true;
        closed = [
          "import-already-filled"
          { user = "bob"; }
        ];
      };
    };
  };

  # Two offers for ONE result are still refused: in a `merge`, also inside one branch or with a gate; in a
  # second `link`, also beside a gate; and branches that declare the import itself differently.
  flake.tests.crossing-binding-origin.test-genuine-conflicts-are-refused-although-branches-are-not-compared = {
    expr =
      let
        laptop = written "laptop.nix" "alice";
        server = written "server.nix" "alice";
        bothLaptop = gateOn "a" laptop laptop;
        twice = map (value: linkGate (offer (open value) { })) [
          "one"
          "two"
        ];
        floor = linkGate (offer (marked x.mark.floor "one") { });
      in
      {
        mergeTwoFiles = map outcome [
          (x.merge laptop server)
          (x.merge server laptop)
        ];
        mergeOtherMark = outcome (x.merge (fst twice) floor);
        mergePositionless = outcome (x.merge positionless positionless);
        linkSecondFile = outcome (x.link "igloo" (owner "server.nix" "alice") laptop);
        linkSecondValue = outcome (x.link "igloo" (owner "server.nix" "bob") laptop);
        mergeWithAGate = outcome (x.merge bothLaptop.value server);
        besideAFilledGate = closed (x.link "igloo" (owner "server.nix" "alice") bothLaptop.value);
        otherImport = outcome (gateOn "a" gateDeclared (gateDecl (c.prop "isString")));
      };
    expected =
      let
        apart = {
          refused = "crossing-origin-conflict";
        };
      in
      {
        mergeTwoFiles = [
          apart
          apart
        ];
        mergeOtherMark = apart;
        mergePositionless = apart;
        linkSecondFile = apart;
        linkSecondValue = {
          refused = "import-already-filled";
        };
        mergeWithAGate = apart;
        besideAFilledGate = "crossing-origin-conflict";
        otherImport = {
          refused = "merge-incompatibility";
        };
      };
  };

  # Origins and value identities are total: absent and null are refused at registration.
  flake.tests.crossing-binding-origin.test-absent-or-null-origin-refuses = {
    expr = map (r: r.refusal.witness.entries or "registered") [
      (registerWith { origins = { }; })
      (registerWith { origins.user = null; })
    ];
    expected = [
      [
        {
          field = "origins";
          name = "user";
        }
      ]
      [
        {
          field = "origins";
          name = "user";
        }
      ]
    ];
  };

  flake.tests.crossing-binding-origin.test-absent-value-identity-refuses = {
    expr = (registerWith { valueIdentities = { }; }).refusal.witness.entries or "registered";
    expected = [
      {
        field = "valueIdentities";
        name = "user";
      }
    ];
  };

  # Controls: one declaration reached twice collapses, whether as one value or one file
  # imported twice (the case Nix `==` split by evaluator); distinct targets never meet.
  flake.tests.crossing-binding-origin.test-control-one-declaration-reached-twice-collapses = {
    expr = [
      (outcome (x.merge (link "igloo" alice) (link "igloo" alice)))
      (outcome (x.merge (link "igloo" imported) (link "igloo" importedAgain)))
    ];
    expected = [
      { nodes = 1; }
      { nodes = 1; }
    ];
  };

  flake.tests.crossing-binding-origin.test-control-host-by-user-cells-are-two-crossings = {
    expr = outcome (x.merge (link "igloo/alice" alice) (link "igloo/bob" bob));
    expected = {
      nodes = 2;
    };
  };

  flake.tests.crossing-binding-origin.test-control-a-total-supply-registers = {
    expr = x.isOk (registerWith { });
    expected = true;
  };

  # R2: `mapAttrs`-built bindings carry no position, so an equal-origin pair cannot show it was
  # declared once. Two bodies under one origin refuse by name rather than dropping one.
  flake.tests.crossing-binding-origin.test-positionless-pair-refuses-by-name = {
    expr = [
      (outcome (x.merge (link "igloo" (mapped (_: "alice-v1"))) (link "igloo" (mapped (_: "alice-v2")))))
      (node (link "igloo" (mapped (_: "alice")))).site
    ];
    expected = [
      { refused = "crossing-origin-conflict"; }
      null
    ];
  };

  # R2's price, pinned: ONE positionless supply reached twice refuses too, since nothing shows it
  # is one declaration.
  flake.tests.crossing-binding-origin.test-positionless-supply-reached-twice-refuses = {
    expr =
      let
        once = mapped (_: "alice");
      in
      outcome (x.merge (link "igloo" once) (link "igloo" once));
    expected = {
      refused = "crossing-origin-conflict";
    };
  };

  # ★ R1 SURVIVOR PIN, the ENUMERATED ARGUED EXCEPTION (ADR-0025 item 1; owner-ruled 2026-10-05):
  # one factory site called with two bodies under one origin shows every
  # non-content witness an honest diamond shows. It collapses, and the RIGHT operand's body
  # survives, so the survivor depends on merge order. The caller's contract is a per-occurrence
  # origin. The exception retires with the declaration key, and
  # this cell flips then, deliberately; it pins the released behaviour, not a guarantee.
  flake.tests.crossing-binding-origin.test-exception-one-site-two-closures-collapses-order-dependently = {
    expr = map (m: map (n: n.record.body null) (builtins.attrValues m.value.nodes)) [
      (x.merge (link "igloo" (factory (_: "alice-v1"))) (link "igloo" (factory (_: "alice-v2"))))
      (x.merge (link "igloo" (factory (_: "alice-v2"))) (link "igloo" (factory (_: "alice-v1"))))
    ];
    expected = [
      [ "alice-v2" ]
      [ "alice-v1" ]
    ];
  };

  # ── the exception covers the body only ──────────────────────────────────────
  # One site offered twice with something else changed: uniting the pair would keep one source and
  # forget the other, so it is refused in both orders, naming every recorded field that differs.
  flake.tests.crossing-binding-origin.test-one-site-with-differing-records-refuses-in-both-orders = {
    expr = {
      producer = differing (offer (wrappedB "igloo" (_: "a")) { }) (
        offer (wrappedB "iceberg" (_: "a")) { }
      );
      constructor = differing (offer (wrappedB "igloo" (_: "a")) { }) (offer (open "a") { });
      # one offer met twice: a function is no target's id, and evaluators disagree on whether it equals
      # itself, so it is refused on all of them
      uncomparable =
        let
          once = offer (wrappedB (_: "p") (_: "a")) { };
        in
        differing once once;
      uncomparableSibling =
        let
          once = offer readsSibling { h = wrappedB (_: "p") (_: "a"); };
        in
        differing once once;
      mark = differing (offer (open "a") { }) (offer (marked x.mark.floor "a") { });
      exactness = differing (offer (open "a") { }) (offer (f.termedB (x.term.lit "a")) { });
      targets = differing (offer (reads "peer") { }) (offer (reads "iceberg") { });
      sibling = differing (offer readsSibling { h = open "a"; }) (
        offer readsSibling { h = wrappedB "peer" (_: "a"); }
      );
    };
    expected = {
      producer = refusedBothWays [
        "producer"
        "targets"
      ];
      constructor = refusedBothWays [
        "constructor"
        "producer"
        "exactness"
        "targets"
      ];
      uncomparable = refusedBothWays [
        "producer"
        "targets"
      ];
      uncomparableSibling = refusedBothWays [ "targets" ];
      mark = refusedBothWays [ "mark" ];
      exactness = refusedBothWays [
        "constructor"
        "exactness"
      ];
      targets = refusedBothWays [ "targets" ];
      sibling = refusedBothWays [
        "exactness"
        "targets"
      ];
    };
  };

  # The refusal shows both sources; the body is not read, so a throwing one changes nothing.
  flake.tests.crossing-binding-origin.test-a-refused-pair-shows-both-records = {
    expr =
      map (w: w.records)
        (x.merge (link "igloo" (offer (wrappedB "igloo" (_: "a")) { })) (
          link "igloo" (offer (open (throw "body read")) { })
        )).refusal.witness or [ ];
    expected = [
      [
        {
          constructor = "Wrapped";
          producer = "igloo";
          mark = "Open";
          exactness = "APPROX";
          targets = [ "igloo" ];
        }
        {
          constructor = "Plain";
          producer = null;
          mark = "Open";
          exactness = "ASSERTED";
          targets = [ ];
        }
      ]
    ];
  };

  # Controls: equal records collapse, also when the bodies differ (the exception above), when equal
  # siblings are registered twice, and when a term reads the same targets in another order.
  flake.tests.crossing-binding-origin.test-control-equal-records-still-collapse = {
    expr = {
      same = differing (offer (open "a") { }) (offer (open "a") { });
      bodies = differing (offer (open "a") { }) (offer (open "b") { });
      unreadBodies = differing (offer (open (throw "a")) { }) (offer (open (throw "b")) { });
      siblings = differing (offer readsSibling { h = open "a"; }) (offer readsSibling { h = open "b"; });
      targetOrder =
        let
          read =
            a: b:
            f.termedB (
              x.term.concat [
                (x.term.readFrom a [ "x" ])
                (x.term.readFrom b [ "x" ])
              ]
            );
        in
        differing (offer (read "p" "q") { }) (offer (read "q" "p") { });
    };
    expected = builtins.listToAttrs (
      map
        (name: {
          inherit name;
          value = [
            "one node"
            "one node"
          ];
        })
        [
          "same"
          "bodies"
          "unreadBodies"
          "siblings"
          "targetOrder"
        ]
    );
  };

  # Control: only a crossing both operands hold is compared.
  flake.tests.crossing-binding-origin.test-control-records-of-unshared-crossings-are-not-read = {
    expr = outcome (
      x.merge (link "igloo" (offer (open "a") { })) (
        link "iceberg" (offer (wrappedB (throw "producer read") (_: "a")) { })
      )
    );
    expected = {
      nodes = 2;
    };
  };

  # `link` meets a held node through the union `merge` uses. Uniting the pair dropped one source
  # without a word in a program that closes.
  flake.tests.crossing-binding-origin.test-link-refuses-differing-records = {
    expr =
      let
        linked = x.link "igloo" (offer (marked x.mark.floor "b") { }) (link "igloo" (offer (open "a") { }));
      in
      {
        link = outcome linked;
        remedy = map (w: w.remedy) linked.refusal.witness or [ ];
      };
    expected = {
      link = {
        refused = "crossing-origin-conflict";
      };
      remedy = [
        "one declaration was offered twice with a different mark; link one of the two, or give each its own origin and value identity"
      ];
    };
  };

  # ── a gate's branches are alternatives ──────────────────────────────────────
  # `close` binds what the SELECTED branch holds, first or last: branches that differ in the mark, in
  # the body only, or in the value identity. A name that branch leaves open comes from the union.
  flake.tests.crossing-binding-origin.test-gate-delivers-the-selected-branch-value = {
    expr = builtins.mapAttrs (_: b: map (k: closed (gateOn k (fst b) (snd b))) both) {
      marks = [
        linkedA
        linkedFloor
      ];
      bodies = [
        linkedA
        linkedBody
      ];
      values = [
        linkedA
        linkedBob
      ];
    };
    expected = {
      marks = [
        { user = "a"; }
        { user = "floor"; }
      ];
      bodies = [
        { user = "a"; }
        { user = "body"; }
      ];
      values = [
        { user = "a"; }
        { user = "bob"; }
      ];
    };
  };

  # An offer linked beside a gate is decided at `close`, against the selected branch: it fills a name
  # that branch left open, changes nothing where the branch holds the same declaration, and is refused
  # by name where it conflicts; through a nested gate too.
  flake.tests.crossing-binding-origin.test-link-beside-a-gate-is-decided-for-the-selected-branch = {
    expr =
      let
        through = o: map (k: closed (x.link "igloo" o (gateOn k linkedA gateDeclared).value)) both;
        inner = k: (x.link "igloo" bobPlain (gateOn k linkedA gateDeclared).value).value;
      in
      {
        mark = through (offer (marked x.mark.floor "floor") { });
        body = through (offer (open "body") { });
        value = through bobPlain;
        nested = map (k: closed (gateOn "b" linkedBody (inner k))) both;
        # the outer branch not selected holds the very offer
        nestedBesideTheOffer = map (k: closed (gateOn "b" linkedBob (inner k))) both;
        nestedUnselected = closed (gateOn "a" linkedBody (inner "a"));
      };
    expected = {
      mark = [
        "crossing-origin-conflict"
        { user = "floor"; }
      ];
      body = [
        { user = "a"; }
        { user = "body"; }
      ];
      value = [
        "import-already-filled"
        { user = "bob"; }
      ];
      nested = [
        "import-already-filled"
        { user = "bob"; }
      ];
      nestedBesideTheOffer = [
        "import-already-filled"
        { user = "bob"; }
      ];
      nestedUnselected = {
        user = "body";
      };
    };
  };

  # The branch that conflicts with the offer refuses only when it is selected; the link itself does not.
  flake.tests.crossing-binding-origin.test-an-offer-that-conflicts-with-an-unselected-branch-is-served = {
    expr =
      let
        beside = g: x.link "igloo" (offer (open "a") { }) g.value;
        closeEach = g: map (k: closed (beside (g k))) both;
        refusal =
          (x.close "igloo" { } { members = [ ]; } f.adapter (beside (gateOn "b" linkedA linkedBob)).value)
          .refusal;
      in
      {
        links = map (g: x.isOk (beside g)) [
          (gateOn "b" linkedA linkedFloor)
          (gateOn "b" linkedA linkedBob)
        ];
        mark = closeEach (k: gateOn k linkedA linkedFloor);
        value = closeEach (k: gateOn k linkedA linkedBob);
        nested = closeEach (k: gateOn "b" linkedBob (gateOn k linkedA linkedFloor).value);
        witness = map (w: { inherit (w) name policy origins; }) refusal.witness;
      };
    expected = {
      links = [
        true
        true
      ];
      mark = [
        { user = "a"; }
        "crossing-origin-conflict"
      ];
      value = [
        { user = "a"; }
        "import-already-filled"
      ];
      nested = [
        { user = "a"; }
        "crossing-origin-conflict"
      ];
      witness = [
        {
          name = "user";
          policy = "one";
          origins = [
            "users/bob.nix"
            "users.nix"
          ];
        }
      ];
    };
  };

  # Two offers beside one gate meet each other at `link`, whichever branch is selected, also over a name
  # the selected branch does not import. The same offer twice changes nothing.
  flake.tests.crossing-binding-origin.test-two-offers-beside-a-gate-meet-at-link = {
    expr =
      let
        gated = (gateOn "a" (x.declare (sig { }) { }).value gateDeclared).value;
        offers = p: q: outcome (x.link "igloo" q (x.link "igloo" p gated).value);
        a = offer (open "a") { };
      in
      {
        mark = offers a (offer (marked x.mark.floor "floor") { });
        value = offers a bobPlain;
        same = offers a a;
      };
    expected = {
      mark = {
        refused = "crossing-origin-conflict";
      };
      value = {
        refused = "import-already-filled";
      };
      same = {
        nodes = 1;
      };
    };
  };

  # A gate inside a gate, as either branch: the inner selection is the one delivered, and it is not
  # read when the outer select names the other branch.
  flake.tests.crossing-binding-origin.test-nested-gate-delivers-the-selected-branch-value = {
    expr =
      let
        inner = k: right: (gateOn k linkedA right).value;
        through = right: map (k: closed (gateOn "a" (inner k right) linkedBody)) both;
      in
      {
        marks = through linkedFloor;
        values = through linkedBob;
        innerLast = map (k: closed (gateOn "b" linkedBody (inner k linkedFloor))) both;
        outer = closed (gateOn "b" (inner "a" linkedFloor) linkedBody);
      };
    expected = {
      marks = [
        { user = "a"; }
        { user = "floor"; }
      ];
      values = [
        { user = "a"; }
        { user = "bob"; }
      ];
      innerLast = [
        { user = "a"; }
        { user = "floor"; }
      ];
      outer = {
        user = "body";
      };
    };
  };

  # A `merge` with a gated fragment meets every branch, whichever is selected and whichever comes last.
  flake.tests.crossing-binding-origin.test-merge-with-a-gate-meets-every-branch = {
    expr =
      let
        gated = (gateOn "a" linkedA linkedFloor).value;
        nested = (gateOn "a" linkedBody gated).value;
      in
      map outcome [
        (x.merge gated linkedA)
        (x.merge linkedA gated)
        (x.merge nested linkedA)
        (x.merge gated linkedFloor)
      ];
    expected = builtins.genList (_: {
      refused = "crossing-origin-conflict";
    }) 4;
  };

  # Where two branches hold one written declaration, the selected branch's record is the one checked; another
  # crossing of an unselected branch is checked too.
  flake.tests.crossing-binding-origin.test-gate-checks-the-selected-record-of-a-shared-crossing = {
    expr =
      let
        text = r: (x.link "igloo" r (gateDecl (c.prop "isString"))).value;
        bobNumber =
          (x.registerSupply {
            bindings.user = open 5;
            proposals = { };
            origins.user = "users/bob.nix";
            valueIdentities.user = entity "bob";
          }).value;
        each = r: map (k: closed (gateOn k (text (offer (open "a") { })) (text r))) both;
      in
      {
        oneCrossing = each (offer (marked x.mark.floor 5) { });
        anotherCrossing = each bobNumber;
      };
    expected = {
      oneCrossing = [
        { user = "a"; }
        "contract-violated"
      ];
      anotherCrossing = [
        "contract-violated"
        "contract-violated"
      ];
    };
  };

  # Each declaration is checked, whichever branch is selected: also where two files declare ONE crossing.
  flake.tests.crossing-binding-origin.test-gate-checks-every-declaration-of-a-shared-crossing = {
    expr =
      let
        text = r: (x.link "igloo" r (gateDecl (c.prop "isString"))).value;
        a = text (offer (open "a") { });
        number = text (apart (open 5));
        plain = r: (x.link "igloo" r gateDeclared).value;
        wrapped = plain (apart (wrappedB "peer" (_: "x")));
        reads = plain (apart (f.termedB (x.term.readFrom "iceberg" [ "x" ])));
        # alice, as `offer` gives her, declared in another file
        apart =
          user:
          (x.registerSupply {
            bindings = { inherit user; };
            proposals = { };
            origins.user = "users/apart.nix";
            valueIdentities.user = entity "alice";
          }).value;
        each = p: q: map (k: closed (gateOn k p q)) both;
        third =
          p: q:
          closed (
            x.gate {
              enum = [
                "none"
                "a"
                "b"
              ];
              select = x.selectTerm.literal "none";
              branches = {
                none = (x.declare (sig { }) { }).value;
                a = p;
                b = q;
              };
            }
          );
      in
      {
        contract = each a number;
        placement = each linkedA wrapped;
        coherence = each linkedA reads;
        neitherSelected = [
          (third a number)
          (third number a)
        ];
        nested = closed (gateOn "a" a (gateOn "a" a number).value);
        # the select of a gate in a branch that is not selected is not read
        unreadSelect = closed (
          gateOn "a" a
            (x.gate {
              enum = both;
              select = x.selectTerm.readOption [ "o" ];
              branches = {
                inherit a;
                b = a;
              };
            }).value
        );
        anotherCrossing = each a (
          text
            (x.registerSupply {
              bindings.user = open 5;
              proposals = { };
              origins.user = "users/bob.nix";
              valueIdentities.user = entity "bob";
            }).value
        );
        good = each a (text (apart (open "b")));
      };
    expected =
      let
        twice = code: [
          code
          code
        ];
      in
      {
        contract = twice "contract-violated";
        placement = twice "substrate-placement-inexact-demand";
        coherence = twice "linkset-incoherent";
        neitherSelected = twice "crossing-origin-conflict";
        nested = "contract-violated";
        unreadSelect = {
          user = "a";
        };
        anotherCrossing = twice "contract-violated";
        good = [
          { user = "a"; }
          { user = "b"; }
        ];
      };
  };

  # `server` (b) holds the owner as a binding made at the target, which is bound after the others. It is
  # checked and not given: the selected branch's value, or that of a link beside the gate, stays.
  flake.tests.crossing-binding-origin.test-gate-gives-no-other-branch-value-bound-at-the-target = {
    expr =
      let
        late = linkGate (
          (x.registerSupply {
            bindings.user = wrappedB "igloo" (_: "server");
            proposals = { };
            origins.user = "server.nix";
            valueIdentities.user = entity "alice";
          }).value
        );
        laptop = offer (open "laptop") { };
        # the body as the target gets it: values bound at `close`, then those bound at the target
        given =
          g:
          let
            unit = x.close "igloo" { } { members = [ ]; } (
              f.adapter
              // {
                bindFormals = vals: body: body // { bound = body.bound or { } // vals; };
              }
            ) g;
            inherit (unit.value) body;
          in
          if x.isOk unit then
            (if body ? wrapFnOf then body.wrapFnOf { } else body).bound
          else
            unit.refusal.code;
      in
      {
        held = map (k: given (gateOn k (linkGate laptop) late).value) both;
        beside = given (x.link "igloo" laptop (gateOn "a" gateDeclared late).value).value;
      };
    expected = {
      held = [
        { user = "laptop"; }
        { user = "server"; }
      ];
      beside = {
        user = "laptop";
      };
    };
  };

  # Neither the selected branch nor a link fills the name, and two other branches write it in two files: no
  # one value to give, so it is refused in either order. Once the selected branch or a link fills it, or
  # one of the two is selected, it is given.
  flake.tests.crossing-binding-origin.test-two-other-branches-declared-apart-refuse-an-open-name = {
    expr =
      let
        three =
          key: laptop: enum: p: q:
          x.gate {
            inherit enum;
            select = x.selectTerm.literal key;
            branches = {
              inherit laptop;
              server = p;
              kiosk = q;
            };
          };
        orders = [
          [
            "laptop"
            "server"
            "kiosk"
          ]
          [
            "kiosk"
            "server"
            "laptop"
          ]
        ];
        server = written "server.nix" "alice";
        kiosk = written "kiosk.nix" "alice";
        each =
          key: laptop: p: q:
          map (enum: closed (three key laptop enum p q)) orders;
      in
      {
        leftOpen = each "laptop" gateDeclared server kiosk;
        notDeclared = each "laptop" (x.declare (sig { }) { }).value server kiosk;
        noPosition = each "laptop" gateDeclared positionless positionless;
        nested = closed (gateOn "a" gateDeclared (gateOn "a" server kiosk).value);
        filled = each "laptop" (written "laptop.nix" "bob") server kiosk;
        besideTheGate = map (
          enum:
          closed (
            x.link "igloo" (owner "second.nix" "bob") (three "laptop" gateDeclared enum server kiosk).value
          )
        ) orders;
        selected = each "server" gateDeclared server kiosk;
        oneFile = each "laptop" gateDeclared server server;
      };
    expected =
      let
        twice = value: [
          value
          value
        ];
        refused = twice "crossing-origin-conflict";
        bob = twice { user = "bob"; };
        alice = twice { user = "alice"; };
      in
      {
        leftOpen = refused;
        notDeclared = refused;
        noPosition = refused;
        nested = "crossing-origin-conflict";
        filled = bob;
        besideTheGate = bob;
        selected = alice;
        oneFile = alice;
      };
  };

  # Controls: one source in both branches, the same source linked again after the gate, a branch that
  # leaves the name open, which receives the union, and the checks, which range over every crossing.
  flake.tests.crossing-binding-origin.test-control-gate-branches-with-one-source = {
    expr =
      let
        once = offer (open "a") { };
        relinked = g: x.link "igloo" once g.value;
        typed = value: (x.link "igloo" (offer (open value) { }) (gateDecl (c.prop "isString"))).value;
      in
      {
        same = map (k: closed (gateOn k linkedA linkedA)) both;
        again = map (k: closed (relinked (gateOn k linkedA linkedA))) both;
        later = map (k: closed (relinked (gateOn k linkedA gateDeclared))) both;
        leftOpen = map (k: closed (gateOn k linkedA gateDeclared)) both;
        contractOfTheOther = closed (gateOn "a" (typed "a") (typed "a"));
        brokenContractOfTheOther = closed (
          gateOn "a"
            (x.declare (sig {
              other = imp c.any // {
                required = false;
              };
            }) { }).value
            (typed 1)
        );
      };
    expected = {
      same = [
        { user = "a"; }
        { user = "a"; }
      ];
      again = [
        { user = "a"; }
        { user = "a"; }
      ];
      later = [
        { user = "a"; }
        { user = "a"; }
      ];
      leftOpen = [
        { user = "a"; }
        { user = "a"; }
      ];
      contractOfTheOther = {
        user = "a";
      };
      brokenContractOfTheOther = "contract-violated";
    };
  };

  # ── link meets a node already there (3zz3y part A) ──────────────────────────
  # `link` decides sameness through the union `merge` uses (ADR-0034:218): a pair declared apart is
  # refused by name, never replaced. Each pair below is linked onto a fragment whose import was
  # opened again by a `merge`.
  flake.tests.crossing-binding-origin.test-link-onto-a-node-from-another-origin-refuses-by-name = {
    expr = [
      (served (relink aliceHere aliceElsewhere))
      (map (w: w.origins) (relink aliceHere aliceElsewhere).refusal.witness or [ ])
      (relink aliceHere aliceElsewhere).refusal.blamed or null
    ];
    expected = [
      { refused = "crossing-origin-conflict"; }
      [
        [
          "users/alice.nix"
          "users/alice-too.nix"
        ]
      ]
      "both-declarers"
    ];
  };

  # One origin, two written attributes: the position separates them, as at `merge`.
  flake.tests.crossing-binding-origin.test-link-onto-a-node-written-elsewhere-in-the-file-refuses-by-name = {
    expr = served (relink aliceV1 aliceV2);
    expected = {
      refused = "crossing-origin-conflict";
    };
  };

  # R2's price at `link`: a positionless supply linked again after such a merge refuses, as at `merge`.
  flake.tests.crossing-binding-origin.test-link-positionless-supply-again-refuses-by-name = {
    expr =
      let
        once = mapped (_: "alice");
      in
      served (relink once once);
    expected = {
      refused = "crossing-origin-conflict";
    };
  };

  # Control: the same name with another value identity is another crossing, so both nodes stay.
  flake.tests.crossing-binding-origin.test-control-link-other-value-identity-keeps-both = {
    expr = served (relink alice bob);
    expected = [
      {
        origin = "users/alice.nix";
        body = "alice";
      }
      {
        origin = "users/bob.nix";
        body = "bob";
      }
    ];
  };

  # Control: the same registration linked again is one declaration reached twice.
  flake.tests.crossing-binding-origin.test-control-link-same-registration-again-collapses = {
    expr = served (relink alice alice);
    expected = [
      {
        origin = "users/alice.nix";
        body = "alice";
      }
    ];
  };

  # Control: two supplies with different names linked in turn; a fragment holding nodes is not refused.
  flake.tests.crossing-binding-origin.test-control-link-two-names-in-turn-keeps-both = {
    expr = served (x.link "igloo" wheel (x.link "igloo" alice twoImports).value);
    expected = [
      {
        origin = "groups/wheel.nix";
        body = "wheel";
      }
      {
        origin = "users/alice.nix";
        body = "alice";
      }
    ];
  };

  # Control: the released one-site exception is unchanged at `link`; the later body survives.
  flake.tests.crossing-binding-origin.test-control-link-one-site-two-closures-collapses = {
    expr = served (relink (factory (_: "alice-v1")) (factory (_: "alice-v2")));
    expected = [
      {
        origin = "users.nix";
        body = "alice-v2";
      }
    ];
  };
}
