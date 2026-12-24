# THE PER-PROCESS CELLS — the hosted terminal's peer read: a class of n nodes, a
# reader with one declared peer handed through `peersOf`, and the adapter's `specialArgs.nodes` read
# deep; a second `link` on a fragment already holding n crossings; and `close` on a gate whose
# unselected arm carries n elements. `tests-process.nix` reads the evaluator's thunk count.
#
# Verdict is a PROCESS EXIT read by `tests-process.nix` (one fixture per process). Sources arrive as
# ARGUMENTS rather than through `fetchTree`, and every dependency is rebuilt from its own `lib/` with
# explicit arguments, as gen-aspects' process cells are.
{
  arm,
  libSrc,
  genPreludeSrc,
  genAlgebraSrc,
  genGraphSrc,
  genIdentitySrc,
  genScopeSrc,
  # The class size, as a string (`--argstr`).
  n ? "0",
}:
let
  prelude = import "${genPreludeSrc}/lib";
  algebra = import "${genAlgebraSrc}/lib";
  graph = import "${genGraphSrc}/lib" { inherit prelude; };
  identity = import "${genIdentitySrc}/lib";
  engine = import "${genScopeSrc}/lib" {
    inherit
      algebra
      graph
      identity
      prelude
      ;
  };
  genBind = import libSrc { inherit prelude algebra; };

  size = builtins.fromJSON n;
  name = k: "n${toString k}";
  extent = builtins.listToAttrs (
    builtins.genList (k: {
      name = name k;
      value = {
        k = name k;
      };
    }) size
  );
  # The reader `n0` declares one peer, `n1` (itself at n = 1).
  peersOf = id: if id == name 0 then [ (name (if size > 1 then 1 else 0)) ] else [ ];
  terminal = genBind.crossing.mkHostedTerminal {
    evaluator = a: a.specialArgs.nodes;
    locateConfig = x: x;
    class = "host";
  };
  adapter = terminal.adapter {
    inherit extent peersOf engine;
    extraModules = [ ];
    marksOf = _: [ ];
    readerId = name 0;
  };

  # `link`'s cost on a fragment that already holds crossings. A fragment declares n + 1 imports,
  # `a0`..`a(n-1)` and `b`; `link-first` links one supply filling the n `a` names, `link-second` then
  # links a second supply filling `b`. The two share the declaration and the first link, so their
  # difference is the second link alone, whose one binding owes a cost independent of n. Each value
  # is the crossing count, read off `nodes`, so `crossings` stays unforced.
  ops =
    (genBind.crossing.mkOperations {
      hashIdentity =
        kind: labels: relatumOf:
        builtins.hashString "sha256" (
          kind
          + "@"
          + builtins.concatStringsSep "|" (builtins.map (l: l + "=" + builtins.toJSON (relatumOf l)) labels)
        );
    }).value;
  decl = {
    merge = "one";
    contract = genBind.crossing.contractTerm.any;
    required = true;
    sealed = false;
    origin = "decl";
    satisfiedBy = null;
  };
  plain =
    v:
    genBind.crossing.binding.plain {
      value = v;
      mark = genBind.crossing.mark.open;
    };
  registered =
    bindings:
    (ops.registerSupply {
      inherit bindings;
      proposals = { };
      origins = builtins.mapAttrs (_: _: "supply") bindings;
      valueIdentities = builtins.mapAttrs (n: _: "value-${n}") bindings;
    }).value;
  names = builtins.genList (k: "a${toString k}") size;
  fragment =
    (ops.declare {
      imports = builtins.listToAttrs (
        builtins.map (n: {
          name = n;
          value = decl;
        }) (names ++ [ "b" ])
      );
      exports = { };
    } { kind = "body"; }).value;
  linked = r: f: (ops.link "host" r f).value;
  plainBindings = builtins.listToAttrs (
    builtins.map (n: {
      name = n;
      value = plain n;
    }) names
  );
  first = linked (registered plainBindings) fragment;
  nodeCount = f: builtins.length (builtins.attrNames f.nodes);

  # `close` on a two-branch gate selecting `a`. Branch `b`'s body holds n elements, so a `close`
  # that forced an unselected arm's body would allocate thunks growing with n; the value is 1 iff
  # the selected body is the one delivered.
  unselectedBody = {
    kind = "body-b";
    payload = builtins.genList (k: { v = k + 1; }) size;
  };
  gated =
    (ops.gate {
      enum = [
        "a"
        "b"
      ];
      select = genBind.crossing.selectTerm.literal "a";
      branches = {
        a =
          (ops.declare {
            imports = { };
            exports = { };
          } { kind = "body-a"; }).value;
        b =
          (ops.declare {
            imports = { };
            exports = { };
          } unselectedBody).value;
      };
    }).value;
  closeAdapter = {
    bindFormals = vals: body: body // { bound = vals; };
    bindArgEnv = vals: { argEnv = vals; };
    wrapFn = f: { wrapFnOf = f; };
    wrapUnit = body: units: { inherit body units; };
    interpret = genBind.crossing.interpret;
    thunkBindings = null;
  };
  selectedKind =
    (ops.close "host" { } { members = [ ]; } closeAdapter gated).value.body.kind or "refused";

  cells = {
    link-first = nodeCount first;
    # Force the general solver too. One sibling read keeps this supply out of the zero-height shortcut.
    link-mixed = nodeCount (
      linked (registered (
        plainBindings
        // {
          a1 = genBind.crossing.binding.termed {
            term = genBind.crossing.term.readCtx "a0" [ ];
            mark = genBind.crossing.mark.open;
          };
        }
      )) fragment
    );
    link-second = nodeCount (linked (registered { b = plain "b"; }) first);
    # The exceeding control: the same second link with the first link's crossing list forced, the
    # shape of a second link that reads the list.
    link-second-forcing = builtins.seq (builtins.length first.crossings) (
      nodeCount (linked (registered { b = plain "b"; }) first)
    );
    close-select = if selectedKind == "body-a" then 1 else 0;
    # The exceeding control: the same close with the unselected body forced, the shape of a close
    # that reads every arm.
    close-select-forcing = builtins.deepSeq unselectedBody (if selectedKind == "body-a" then 1 else 0);
    # The reader's handed peer set; its value is the number of nodes handed.
    peers = builtins.length (builtins.attrNames (adapter.wrapUnit (adapter.bindFormals { } [ ]) [ ]));
    # The floor: the class itself, built and read, nothing handed.
    floor = builtins.length (builtins.attrNames extent);
  };
in
builtins.deepSeq cells.${arm} cells.${arm}
