# The crossing — the noun, its identity, and the operations of the surface.
#
# Spec: specs/2026-08-18-gen-crossing-rederivation-spec.md §2.1 (a crossing is a
# NODE), §2.2 (the three edges), §2.4 (what stays declared), §2.4a (the
# granularity register), §2.5 (placement in two steps at two operations), §2.6
# (the queries), §2.9 (gating), §2.10 (the surface), §2.11 (the refusals).
#
# ★ A CROSSING IS A BINDING NODE: the reified relation between an import
# declaration, a BINDING, and a consuming target. The middle relatum is the
# BINDING, not the supply, and the granularity is uniform on that choice
# throughout — the demand relation is a property of a BODY, a body is a field of
# a Binding, so a Supply is one EMITTER OF MANY crossings rather than a relatum
# of one. Making the supply the relatum would put the over-approximation back at
# the node: one congruence verdict per supply demotes every plain binding whose
# sibling carries a producer.
#
# It is a NODE and not an edge because a relation that must carry content cannot
# be an edge — the substrate's one edge carries no payload it interprets, and a
# crossing carries its congruence verdict, its residue bit and its refusal
# witness.
#
# ★ MINTING IS STAGED. A crossing relates only nodes minted in strictly earlier
# passes: the import at `declare`, the binding at emission, the target at fleet
# registration, the crossing itself later. Its user-visible cost, stated as the
# law states its own: a crossing whose binding is itself the output of another
# crossing takes two passes.
#
# ★ CONTENT-INDEPENDENCE. Two emitters presenting the same relata under
# different label orders mint ONE crossing; order-insensitivity holds AT THE
# ENCODING and no caller owes a sort. Refusal at minting is foreclosed: the
# binding relatum is the binding's KEY together with its VALUE's node identity, so
# the body enters no mint, and bindings under distinct keys or values never share a
# crossing. Two bindings under one crossing id meet only at content merge, where
# `merge` and `link` collapse them iff declared at one site and recorded alike,
# and otherwise refuse by name; a gate keeps its branches apart (ADR-0034's
# declared-key rider, amended 2026-09-30;
# specs/2026-10-02-gen-bind-relata-identity-origin-merge-spec.md §2.3).
{
  prelude,
  algebra,
}:
let
  refusalLib = import ./crossing-refusal.nix { inherit prelude; };
  termLib = import ./crossing-term.nix { inherit prelude algebra; };
  bindingLib = import ./crossing-binding.nix { inherit prelude; };
  deltaLib = import ./crossing-delta.nix { inherit prelude algebra; };
  contractLib = import ./crossing-contract.nix { inherit prelude; };
  adapterLib = import ./crossing-adapter.nix { inherit prelude; };
  linksetLib = import ./crossing-linkset.nix { inherit prelude algebra; };
  applicable = import ./applicable.nix { inherit prelude; };

  # The concrete adapters — ADR-0031 F2's destination for gen-flake's
  # `inject.nix` and `terminals.nix`. `crossing-adapter.nix` defines the Adapter
  # type and resolves placement; that file defines the instances. The contract
  # interpreter is threaded in because it is SUBSTRATE-side and target-agnostic:
  # an adapter chooses its Body, never its own contract semantics.
  adapterSetLib = import ./crossing-adapter-set.nix {
    inherit prelude;
    inherit (contractLib) interpret;
  };

  inherit (refusalLib)
    ok
    refuse
    isRefusal
    andThen
    firstRefusal
    codes
    party
    ;

  # ── identity ─────────────────────────────────────────────────────────────────
  # `hashIdentity` is the SUBSTRATE'S ONE MINTING AUTHORITY and this file does not
  # define a second one: it is injected. What this file owns is the LABELS and the
  # canonical ordering — order-insensitivity is a property of the encoding, so two
  # emitters presenting the same relata under different label orders mint one
  # crossing and no caller owes a sort.
  relationLabels = [
    "import"
    "binding"
    "target"
  ];

  # ★★ THIS FILE SHIPS NO MINTING FORMULA, NOT EVEN AS A CONVENIENCE DEFAULT.
  # ADR-0016 gives the substrate ONE minting authority; a formula shipped here as
  # a fallback would be a SECOND one, reachable by any consumer who simply
  # omitted the injection, and the omission would be invisible at the call site.
  # The injected form is the licensed one, so the injection is REQUIRED and its
  # absence refuses by name. An earlier revision shipped a `sha256` stand-in on
  # the published surface and pre-wired the operation set with it; both are gone.
  # The test suite injects a stand-in EXPLICITLY, from its own fixtures.
  mintIdentity =
    hashIdentity: kind: relata:
    if kind == "" then
      refuse {
        code = codes.emptyRelationKind;
        blamed = party.caller;
        witness = {
          inherit kind;
        };
      }
    else if !builtins.isAttrs relata then
      refuse {
        code = codes.relatumNotReference;
        blamed = party.caller;
        witness = {
          inherit kind;
          got = builtins.typeOf relata;
        };
      }
    else
      # A relatum is a reference, so a non-string in its place (a node record,
      # say) is refused rather than minted over. Strings are not resolved here.
      let
        bad = builtins.filter (l: !builtins.isString relata.${l}) (builtins.attrNames relata);
      in
      if bad != [ ] then
        refuse {
          code = codes.relatumNotReference;
          blamed = party.caller;
          witness = {
            inherit kind;
            label = builtins.head bad;
            got = builtins.typeOf relata.${builtins.head bad};
          };
        }
      # The injected mint is applied, so it must be what Nix can apply, refused
      # as `mkOperations` refuses it, as a value.
      else if !(builtins.isFunction hashIdentity || applicable.verdict hashIdentity == true) then
        refuse {
          code = codes.declarationMissingField;
          blamed = party.caller;
          witness = {
            object = "mintIdentity";
            field = "hashIdentity";
            expected = "kind -> [label] -> (label -> InertValue) -> Identity";
            got = applicable.describe (applicable.verdict hashIdentity) hashIdentity;
          };
        }
      else
        ok (hashIdentity kind (builtins.attrNames relata) (l: relata.${l}));

  # ── the declared surface ─────────────────────────────────────────────────────
  # The merge policies an import may declare. Only `one` is built: with one supplier all four act
  # as `one`, and a second, different supplier is refused at `link` (`import-already-filled` under
  # `one`, `merge-policy-not-built` under the others), never dropped.
  mergePolicyNames = [
    "one"
    "first"
    "concat"
    "joinDeclared"
  ];

  # No field has a default; omission is MALFORMED, not unconstrained. `Any` is
  # how unconstrained is said, VISIBLY — absence as a silent default is a
  # decision nobody made.
  #
  # TAKEN-DEFAULT (field). §2.4 rules that the `supplied` boolean's FACT survives
  # while its carrier becomes the `satisfiedBy(import, target)` EDGE, and §2.2
  # mints that edge at `declare`; §2.10's ImportDecl enumeration omits the input
  # the mint would read. `satisfiedBy` is that input, total and with no default —
  # `null` is how "this name is not the consuming target's own obligation" is
  # said visibly. It is a DECLARED EDGE, which the law separates from a declared
  # read: a registration-time declaration is visible to analysis by construction.
  importDeclFields = [
    "merge"
    "contract"
    "required"
    "sealed"
    "origin"
    "satisfiedBy"
  ];

  exportDeclFields = [
    "contract"
    "origin"
  ];

  # `origin` is deliberately OUT of the comparison: two declarers of the same
  # name necessarily differ there, and the spec's own witness carries BOTH
  # origins beside the differing fields — so treating a differing origin as the
  # incompatibility would refuse every compatible merge and report the wrong
  # thing about it.
  importCompareFields = builtins.filter (f: f != "origin") importDeclFields;
  exportCompareFields = builtins.filter (f: f != "origin") exportDeclFields;

  fragmentToken = {
    __fragmentToken = "gen-bind:crossing";
  };

  declarerRefusal =
    code: witness:
    refuse {
      inherit code witness;
      blamed = party.declarer;
    };

  missingFields =
    fields: decl:
    if !(builtins.isAttrs decl) then fields else builtins.filter (f: !(decl ? ${f})) fields;

  importFieldTypes = {
    required = {
      expected = "bool";
      ok = builtins.isBool;
    };
    sealed = {
      expected = "bool";
      ok = builtins.isBool;
    };
    satisfiedBy = {
      expected = "TargetId (string) or null";
      ok = v: v == null || builtins.isString v;
    };
  };
  mistyped =
    d: builtins.filter (f: !(importFieldTypes.${f}.ok d.${f})) (builtins.attrNames importFieldTypes);

  checkImportDecl =
    name: d:
    let
      missing = missingFields importDeclFields d;
    in
    if missing != [ ] then
      declarerRefusal codes.declarationMissingField {
        object = "ImportDecl";
        inherit name missing;
      }
    else if !(prelude.elem d.merge mergePolicyNames) then
      declarerRefusal codes.mergePolicyVocabulary {
        inherit name;
        policy = d.merge;
        vocabulary = mergePolicyNames;
      }
    # Every compared field enters the import node's mint, so each is typed here,
    # before the mint, and a wrong type refuses by name rather than throwing
    # inside `hashIdentity` at `link`.
    else if mistyped d != [ ] then
      declarerRefusal codes.declarationMissingField {
        object = "ImportDecl";
        inherit name;
        field = builtins.head (mistyped d);
        expected = importFieldTypes.${builtins.head (mistyped d)}.expected;
        got = builtins.typeOf d.${builtins.head (mistyped d)};
      }
    else
      contractLib.checkContract d.contract;

  checkExportDecl =
    name: d:
    let
      missing = missingFields exportDeclFields d;
    in
    if missing != [ ] then
      declarerRefusal codes.declarationMissingField {
        object = "ExportDecl";
        inherit name missing;
      }
    else
      contractLib.checkContract d.contract;

  checkSignature =
    sig:
    let
      missing = missingFields [ "imports" "exports" ] sig;
    in
    if missing != [ ] then
      declarerRefusal codes.declarationMissingField {
        object = "Signature";
        inherit missing;
      }
    else
      let
        importNames = builtins.attrNames sig.imports;
        exportNames = builtins.attrNames sig.exports;
        overlap = builtins.filter (n: sig.exports ? ${n}) importNames;
        bad = firstRefusal (
          builtins.map (n: checkImportDecl n sig.imports.${n}) importNames
          ++ builtins.map (n: checkExportDecl n sig.exports.${n}) exportNames
        );
      in
      if bad != null then
        bad
      # Cardelli Definition 5-2: imp(L) intersect exp(L) is empty.
      else if overlap != [ ] then
        declarerRefusal codes.importExportOverlap { names = overlap; }
      else
        ok sig;

  satisfiedByEdges =
    sig:
    prelude.filterAttrs (_: v: v != null) (
      prelude.genAttrs (builtins.attrNames sig.imports) (n: sig.imports.${n}.satisfiedBy)
    );

  mkFragment =
    f:
    f
    // {
      body = if builtins.length f.bodies == 1 then builtins.head f.bodies else null;
      token = fragmentToken;
    };

  # ── declare ──────────────────────────────────────────────────────────────────
  # The IMPORT NODE is fixed here (§2.1: "the import node at `declare`"), so a
  # crossing names it by IDENTITY (ADR-0016 r4). Its preimage is the declaration
  # under exactly the equality `merge` decides compatibility by — the name plus
  # `importCompareFields`, provenance excluded — so two declarations `merge`
  # accepts as one import mint one identity, and two it refuses mint two. The
  # mint itself runs lazily, at the first `link` that crosses the name, and the
  # thunk is shared by every later `link`, `merge` and `gate` of the fragment;
  # `checkImportDecl` has already typed every compared field it will read.
  importIdentity =
    hashIdentity: n: d:
    hashIdentity "import" ([ "name" ] ++ importCompareFields) (l: if l == "name" then n else d.${l});

  # ── registration ─────────────────────────────────────────────────────────────
  # The BINDING NODE is fixed here (§2.1: "the binding node at emission"), one
  # pass before the `link` that relates it (ADR-0016 r7). Its identity is its KEY,
  # the binding's name within its supply, together with its VALUE, the identity of
  # the node the binding's value is (`valueIdentities`), so user=alice and user=bob
  # are two bindings. The value enters as a REFERENCE to an already-minted node,
  # never as content: the body is sealed, and a constructor tag, producer, mark or
  # `origin` in the preimage would give one declaration two identities (ADR-0034's
  # declared-key rider, amended 2026-09-30;
  # specs/2026-10-02-gen-bind-relata-identity-origin-merge-spec.md §2.1). This file
  # holds no node set, so a value identity that is not one is admitted SILENTLY, as
  # the target relatum is; the door is the shared resolver's.
  bindingIdentity =
    hashIdentity: key: value:
    hashIdentity "binding" [ "key" "value" ] (l: if l == "key" then key else value);

  mkRegisterSupply =
    hashIdentity: supply:
    andThen (deltaLib.registerSupply supply) (
      r:
      ok (
        r
        // {
          bindingIdentities = builtins.mapAttrs (
            n: _: bindingIdentity hashIdentity n supply.valueIdentities.${n}
          ) supply.bindings;
        }
      )
    );

  mkDeclare =
    hashIdentity: sig: body:
    andThen (checkSignature sig) (
      s:
      ok (mkFragment {
        signature = s;
        declared = s;
        importIdentities = builtins.mapAttrs (importIdentity hashIdentity) s.imports;
        bodies = [ body ];
        crossings = [ ];
        nodes = { };
        ownNodes = { };
        edges = {
          satisfiedBy = satisfiedByEdges s;
        };
        alternatives = [ ];
      })
    );

  # ── merge ────────────────────────────────────────────────────────────────────
  # Cardelli Definition 5-7's precondition: exp(L) intersect exp(L') is empty.
  # The import halves may overlap, and a differing declaration is an
  # INCOMPATIBILITY refused with BOTH origins — structural equality decides it,
  # contracts now being first-order data, so the refusal is no longer
  # conservative-by-necessity.
  differingFields = a: b: builtins.filter (f: a.${f} != b.${f}) importCompareFields;

  # Two operands holding one crossing id hold the SAME binding iff they were declared at the same
  # site: the supplier's `origin` and the source position of the binding's attribute, which
  # separates two declarations in one file. Neither reads the sealed body. A pair declared apart
  # is refused by name; one declared once and reached twice collapses. A pair whose sites are BOTH
  # null (a `mapAttrs`-built `bindings` set carries no position) cannot show it was declared once,
  # so it refuses too, as two null origins would: its price is that a positionless supply reached
  # twice refuses.
  #
  # One site can still be evaluated twice with something else changed. A pair that differs in anything
  # else the crossing records (`recordedFields`: constructor, producer, mark, exactness, demanded
  # targets) is two sources offered under one identity: uniting it would keep one and forget the other,
  # so it is refused too, naming the fields and both records. Read only for a crossing both operands
  # hold; the body is never read.
  #
  # ★ ENUMERATED ARGUED EXCEPTION, THE BODY ONLY (ADR-0025 item 1; owner-ruled 2026-10-05): ONE
  # site evaluated twice — a factory called with two bodies under one origin — shows every
  # non-content witness an honest diamond shows, so it collapses and the right operand's body
  # survives: one body drops silently, and which one depends on merge order. Only a content
  # comparison separates it, and that splits by evaluator (ADR-0034's declared-key carve-out), so it is
  # released rather than refused. Its departures: item 1's never-silent, ADR-0016's scope, and the
  # order-dependent survivor. THE CALLER'S CONTRACT: give each occurrence its own origin; nothing
  # here can enforce it. RETIRES when callers can supply a per-occurrence origin (the declaration
  # key): then this case refuses or separates.
  recordOf = n: {
    constructor = n.record.__binding;
    producer = bindingLib.producerOf n.record;
    inherit (n.record) mark;
    exactness = n.deltaExact;
    targets = targetsOf n;
  };
  recordedFields = [
    "constructor"
    "producer"
    "mark"
    "exactness"
    "targets"
  ];
  targetsOf = n: deltaLib.demands n.registration.projection n.name;
  # A producer and a demanded target are target ids, scalars. Evaluators disagree on whether a
  # function, or a set or list holding one, equals itself, so an id of those kinds is never shown to be
  # the same.
  isScalar = v: !(builtins.isFunction v || builtins.isAttrs v || builtins.isList v);
  sameId = a: b: a == b && isScalar a;
  # The demand set's list order comes from the walk over the term, so it is compared as a set.
  sameSet =
    a: b:
    builtins.all isScalar a
    && (a == b || (builtins.all (t: prelude.elem t b) a && builtins.all (t: prelude.elem t a) b));
  recordsDiffer =
    a: b:
    a.record.__binding != b.record.__binding
    || a.record.mark != b.record.mark
    || a.deltaExact != b.deltaExact
    || !(sameId (bindingLib.producerOf a.record) (bindingLib.producerOf b.record))
    || !(sameSet (targetsOf a) (targetsOf b));

  nodeUnion = unionBy recordsDiffer;

  # Where only branches that were not selected fill a name, their nodes are compared by declaration site
  # alone: what they record may differ, but one crossing written at two places has no one value to give.
  siteUnion = unionBy (_: _: false);

  unionBy =
    recordsDiffer: na: nb:
    let
      conflicts = builtins.filter (
        i:
        na ? ${i}
        && (
          na.${i}.origin != nb.${i}.origin
          || na.${i}.site != nb.${i}.site
          || (na.${i}.site == null && nb.${i}.site == null)
          || recordsDiffer na.${i} nb.${i}
        )
      ) (builtins.attrNames (builtins.intersectAttrs na nb));
    in
    if conflicts != [ ] then
      refuse {
        code = codes.crossingOriginConflict;
        blamed = party.declarers;
        witness = builtins.map (
          i:
          let
            a = na.${i};
            b = nb.${i};
            records = [
              (recordOf a)
              (recordOf b)
            ];
          in
          {
            crossing = i;
            inherit (b) name;
            origins = [
              a.origin
              b.origin
            ];
            sites = [
              a.site
              b.site
            ];
            inherit records;
            differs =
              builtins.filter (f: a.${f} != b.${f}) [
                "origin"
                "site"
              ]
              ++ builtins.filter (
                f:
                let
                  l = (builtins.head records).${f};
                  r = (builtins.elemAt records 1).${f};
                in
                if f == "targets" then
                  !(sameSet l r)
                else if f == "producer" then
                  !(sameId l r)
                else
                  l != r
              ) recordedFields;
          }
        ) conflicts;
      }
    else
      ok (na // nb);

  # Every node set a fragment may still deliver from: its own, and each gate branch's, nested ones too.
  heldNodes =
    f:
    [ f.ownNodes ]
    ++ builtins.concatMap (
      alt: builtins.concatMap heldNodes (builtins.attrValues alt.byKey)
    ) f.alternatives;

  # `nodes` keeps one branch's node where a gate's branches share a crossing, so a gated fragment is
  # compared through every set it holds; a conflict with any branch is refused.
  fragmentUnion =
    fa: fb:
    if fa.alternatives == [ ] && fb.alternatives == [ ] then
      nodeUnion fa.nodes fb.nodes
    else
      let
        bad = firstRefusal (
          builtins.concatMap (a: builtins.map (nodeUnion a) (heldNodes fb)) (heldNodes fa)
        );
      in
      if bad != null then bad else ok (fa.nodes // fb.nodes);

  merge =
    fa: fb:
    let
      dupExports = builtins.filter (n: fb.signature.exports ? ${n}) (
        builtins.attrNames fa.signature.exports
      );
      # The DECLARED sets are compared, not the residues. A name `link` has
      # crossed has left the residue but not the declaration, so comparing
      # residues would accept a differing re-declaration of it, keep one side's
      # import identity for both, and make the crossing count depend on merge
      # order. Over the declared set this is the very equality the import
      # identity is minted by.
      shared = builtins.filter (n: fb.declared.imports ? ${n}) (builtins.attrNames fa.declared.imports);
      incompatible = builtins.filter (
        n: differingFields fa.declared.imports.${n} fb.declared.imports.${n} != [ ]
      ) shared;
      mergedSig = {
        imports = fa.signature.imports // fb.signature.imports;
        exports = fa.signature.exports // fb.signature.exports;
      };
      overlap = builtins.filter (n: mergedSig.exports ? ${n}) (builtins.attrNames mergedSig.imports);
    in
    if dupExports != [ ] then
      refuse {
        code = codes.duplicateExport;
        blamed = party.declarers;
        witness = {
          names = dupExports;
          origins = builtins.map (n: {
            inherit n;
            left = fa.signature.exports.${n}.origin;
            right = fb.signature.exports.${n}.origin;
          }) dupExports;
        };
      }
    else if incompatible != [ ] then
      refuse {
        code = codes.mergeIncompatibility;
        blamed = party.declarers;
        witness = builtins.map (n: {
          name = n;
          fields = differingFields fa.declared.imports.${n} fb.declared.imports.${n};
          origins = [
            fa.declared.imports.${n}.origin
            fb.declared.imports.${n}.origin
          ];
        }) incompatible;
      }
    else if overlap != [ ] then
      declarerRefusal codes.importExportOverlap { names = overlap; }
    else
      andThen (fragmentUnion fa fb) (
        nodes:
        ok (mkFragment {
          signature = mergedSig;
          declared = {
            imports = fa.declared.imports // fb.declared.imports;
            exports = fa.declared.exports // fb.declared.exports;
          };
          importIdentities = fa.importIdentities // fb.importIdentities;
          bodies = fa.bodies ++ fb.bodies;
          crossings = prelude.unique (fa.crossings ++ fb.crossings);
          inherit nodes;
          ownNodes = fa.ownNodes // fb.ownNodes;
          edges = {
            satisfiedBy = fa.edges.satisfiedBy // fb.edges.satisfiedBy;
          };
          # Every gate either side carries is kept, as every body is: `close`
          # resolves each one, so a merged gate's selection is never dropped.
          alternatives = fa.alternatives ++ fb.alternatives;
        })
      );

  # ── gate ─────────────────────────────────────────────────────────────────────
  # Jones's Trick applies "when a dynamic variable d is known to assume one of a
  # finite set F of statically computable values". That is a PRECONDITION, and it
  # is ENFORCED here rather than inherited: a gate whose `enum` is not finite and
  # determined before any target fixpoint is refused at `declare`, naming the
  # gate. Without the row the surface would face a choice between writing a
  # conditional edge and silently producing an incomplete union.
  #
  # With the precondition enforced every branch is MATERIALIZED, so a gated
  # fragment's declared edge set is the union over branches UNCONDITIONALLY —
  # whether or not that branch is selected. Nothing here writes a conditional edge
  # or a suppression.
  selectTerm = {
    literal = key: {
      __selectTerm = "Literal";
      inherit key;
    };
    readOption = path: {
      __selectTerm = "ReadOption";
      inherit path;
    };
  };

  # TAKEN-DEFAULT (reading). Two branches of ONE gate are ALTERNATIVES, not two
  # fragments being linked, so Cardelli's export disjointness does not apply
  # between them: identical declarations union, and only a DIFFERING one is the
  # incompatibility the spec says must refuse rather than silently union.
  unionAlternative =
    kind: fields: a: b:
    let
      shared = builtins.filter (n: b ? ${n}) (builtins.attrNames a);
      differing = builtins.filter (n: builtins.any (f: a.${n}.${f} != b.${n}.${f}) fields) shared;
    in
    if differing != [ ] then
      refuse {
        code = codes.mergeIncompatibility;
        blamed = party.declarers;
        witness = {
          object = kind;
          names = differing;
        };
      }
    else
      ok (a // b);

  mergeBranch =
    acc: f:
    andThen acc (
      g:
      # Compared over the DECLARED imports, as `merge` compares them: a branch
      # that has crossed a name keeps its declaration, and a differing one in a
      # sibling branch is the same incompatibility.
      andThen (unionAlternative "ImportDecl" importCompareFields g.declared.imports f.declared.imports) (
        declaredImports:
        andThen (unionAlternative "ExportDecl" exportCompareFields g.signature.exports f.signature.exports)
          (
            exports:
            ok (
              g
              // {
                signature = {
                  imports = g.signature.imports // f.signature.imports;
                  inherit exports;
                };
                declared = {
                  imports = declaredImports;
                  inherit exports;
                };
                importIdentities = g.importIdentities // f.importIdentities;
                bodies = g.bodies ++ f.bodies;
                crossings = prelude.unique (g.crossings ++ f.crossings);
                # Alternatives are not compared: `byKey` keeps each branch apart and `close` selects.
                nodes = g.nodes // f.nodes;
                edges = {
                  satisfiedBy = g.edges.satisfiedBy // f.edges.satisfiedBy;
                };
              }
            )
          )
      )
    );

  gate =
    g:
    let
      missing = missingFields [ "enum" "select" "branches" ] g;
      enumForced =
        if missing != [ ] then
          { success = false; }
        else
          builtins.tryEval (builtins.isList g.enum && builtins.all builtins.isString g.enum && g.enum != [ ]);
      keys = if missing != [ ] then [ ] else g.enum;
      uncovered = builtins.filter (k: !(g.branches ? ${k})) keys;
      extra =
        if missing != [ ] then
          [ ]
        else
          builtins.filter (k: !(prelude.elem k keys)) (builtins.attrNames g.branches);
      branchList = builtins.map (k: g.branches.${k}) keys;
    in
    if missing != [ ] then
      declarerRefusal codes.declarationMissingField {
        object = "Gate";
        inherit missing;
      }
    else if !enumForced.success || !enumForced.value then
      declarerRefusal codes.gateEnumNotFinite {
        reason =
          if !enumForced.success then
            "enum is not determined before any target fixpoint"
          else
            "enum is not a non-empty list of keys";
      }
    else if uncovered != [ ] || extra != [ ] then
      declarerRefusal codes.declarationMissingField {
        object = "Gate";
        field = "branches";
        inherit uncovered extra;
      }
    else
      andThen (prelude.foldl' mergeBranch (ok (builtins.head branchList)) (builtins.tail branchList)) (
        merged:
        ok (
          mkFragment (
            merged
            // {
              # The union above is the INTERFACE; the bodies and the nodes stay
              # KEYED, one alternative holding each branch's own bodies, nodes and
              # alternatives, so `close` can apply the one-body rule to the
              # selected arm and bind that arm's values.
              # A gated fragment carries no unselected body or node of its own.
              bodies = [ ];
              ownNodes = { };
              alternatives = [
                {
                  inherit (g) enum select;
                  byKey = builtins.mapAttrs (_: b: { inherit (b) bodies ownNodes alternatives; }) g.branches;
                }
              ];
            }
          )
        )
      );

  # ── residue ──────────────────────────────────────────────────────────────────
  # The unsatisfied portion of a TOTAL signature. The totality rule — no field
  # defaults, omission is malformed — is what stops the minuend being incomplete,
  # which is why this cannot be structurally always empty.
  residue = fragment: fragment.signature;

  tokenValid = fragment: (fragment.token or null) == fragmentToken;

  tokenRefusal =
    fragment:
    refuse {
      code = codes.fragmentToken;
      blamed = party.caller;
      witness = {
        token = fragment.token or null;
      };
    };

  # ── a second offer ───────────────────────────────────────────────────────────
  # `offers` are nodes whose names `heldAs` already fills with another value.
  secondOffers =
    declared: heldAs: offers:
    let
      policyOf = n: declared.imports.${n.name}.merge;
      underOne = builtins.filter (n: policyOf n == "one") offers;
      witness =
        remedy:
        builtins.map (
          n:
          let
            inherit (n.registration.supply) bindings;
            both = heldAs n.name ++ [ n ];
          in
          {
            inherit (n) name;
            inherit remedy;
            policy = policyOf n;
            readBy = builtins.filter (m: prelude.elem n.name (deltaLib.outEdges bindings.${m})) (
              builtins.attrNames bindings
            );
            origins = builtins.map (h: h.origin) both;
            sites = builtins.map (h: h.site) both;
            targets = builtins.map (h: h.target) both;
          }
        );
    in
    if underOne != [ ] then
      refuse {
        code = codes.importAlreadyFilled;
        blamed = party.supplier;
        witness = witness "this import takes one supplier and already has one; drop one offer, or, if the binding is a private helper of its own supply (see `readBy`), rename the helper" underOne;
      }
    else
      refuse {
        code = codes.mergePolicyNotBuilt;
        blamed = party.nobody;
        witness = witness "this import's merge policy is not built yet, so it takes one supplier; drop one offer, or, if the binding is a private helper of its own supply (see `readBy`), rename the helper" offers;
      };

  withRemedy =
    r:
    if !(isRefusal r) then
      r
    else
      refuse {
        inherit (r.refusal) code blamed;
        witness = builtins.map (
          w:
          w
          // {
            remedy =
              if builtins.all (s: s == null) w.sites then
                "a binding set built with `mapAttrs` has no source position, so a repeat cannot be told from a second declaration; link the supply once"
              else if builtins.all (f: prelude.elem f recordedFields) w.differs then
                "one declaration was offered twice with a different ${builtins.concatStringsSep ", " w.differs}; link one of the two, or give each its own origin and value identity"
              else
                "the import is already filled by the same value declared elsewhere; link one of the two";
          }
        ) r.refusal.witness;
      };

  # The import names a node set fills.
  namesOf = nodes: builtins.groupBy (n: n.name) (builtins.attrValues nodes);

  # What a set holds once `offered` is linked to it: the same declaration again changes nothing, a
  # name it leaves open is filled, and a different offer for a filled name is refused.
  offersMeet =
    declared: held: offered:
    let
      filled = namesOf held;
      different = builtins.filter (n: filled ? ${n.name} && !(held ? ${n.id})) (
        builtins.attrValues offered
      );
    in
    if different != [ ] then
      secondOffers declared (name: filled.${name}) different
    else
      withRemedy (andThen (nodeUnion held offered) (_: ok (offered // held)));

  # ── link ─────────────────────────────────────────────────────────────────────
  # `link` takes the CONSUMING TARGET because the congruence predicate is
  # localized to it and is evaluated there; `declare` and `merge` stay
  # fleet-independent, so a fragment is declared once and linked everywhere.
  #
  # STEP 1 — the CONGRUENCE PREDICATE. staticityAdmissible(c) is the negation of
  # "this binding demands this target", a pure query over the MATERIALIZED
  # projection and never the raw relation: it forces nothing, and both operands
  # are in hand here.
  #
  # STEP 1b — the RESIDUE ATTRIBUTE, recorded beside it. Without it the promise
  # that the residue is "recorded at the crossing" has no field to keep it, and
  # deciding the derived class needs a traversal the surface never states. It
  # costs no second walk.
  #
  # It takes the supply's REGISTRATION, not the supply and a projection apart:
  # the binding nodes it relates were minted there, and one record cannot carry a
  # projection from one registration beside the supply of another.
  mkLink =
    hashIdentity: targetId: registration: fragment:
    let
      inherit (registration) supply projection;
      bindings = supply.bindings or { };
      names = builtins.attrNames bindings;

      danglingHeads = builtins.concatMap (
        n:
        builtins.map (h: {
          binding = n;
          head = h;
        }) (builtins.filter (h: !(bindings ? ${h})) (deltaLib.outEdges bindings.${n}))
      ) names;

      sealedProposals = builtins.filter (
        n: (fragment.signature.imports.${n} or null) != null && fragment.signature.imports.${n}.sealed
      ) (builtins.attrNames (supply.proposals or { }));

      # Beside a gate an offer is recorded for every declared import: whether a name is filled already
      # depends on the branch selected, so `close` decides the offer against that branch. Only offers
      # made outside the gate meet each other here.
      gated = fragment.alternatives != [ ];

      satisfied = builtins.filter (n: bindings ? ${n}) (
        builtins.attrNames (if gated then fragment.declared.imports else fragment.signature.imports)
      );

      missingProjection = builtins.filter (n: !(projection ? ${n})) satisfied;

      # The IMPORT relatum is the import node's identity, fixed at `declare`; the
      # import's NAME rides beside it as `name`, the identifier every name-keyed
      # read below uses (ADR-0016 r5: identifier and identity are distinct).
      #
      # The TARGET relatum is `targetId` as the caller wrote it. This file holds
      # no node set, so it cannot tell a target node's identity from a name, and
      # a name is admitted SILENTLY; the door is the shared resolver's.
      #
      # The BINDING relatum is the binding node's identity, minted from its key and
      # value at registration (ADR-0034's declared-key rider, amended 2026-09-30). The key
      # is the import's name, which the import identity's preimage already carries,
      # so a crossing is separated by its import, its value and its target.
      #
      # `origin` and `site` are the declaration site `nodeUnion` decides sameness by.
      # `site` is the source position of the binding's attribute: DERIVED, it reads
      # no value and forces nothing, and it is null for an attribute `mapAttrs` built.
      nodeFor =
        n:
        andThen
          (mintIdentity hashIdentity "crossing" {
            import = fragment.importIdentities.${n};
            binding = registration.bindingIdentities.${n};
            target = targetId;
          })
          (
            id:
            ok {
              inherit id;
              name = n;
              import = fragment.importIdentities.${n};
              binding = registration.bindingIdentities.${n};
              target = targetId;
              staticityAdmissible = !(prelude.elem targetId (deltaLib.demands projection n));
              deltaExact = deltaLib.deltaExact projection n;
              record = bindings.${n};
              inherit registration;
              origin = supply.origins.${n};
              site = builtins.unsafeGetAttrPos n bindings;
            }
          );

      nodeResults = builtins.map nodeFor satisfied;
      badNode = firstRefusal nodeResults;
      nodes = builtins.listToAttrs (
        builtins.map (r: {
          name = r.value.id;
          value = r.value;
        }) nodeResults
      );

      # A binding whose name is an import already filled is a SECOND OFFER. The same declaration again
      # changes nothing; a different one is refused, never dropped. "Same" is `nodeUnion`'s rule: one
      # crossing identity, declared at one origin and position. No value is read or compared.
      # Skipped while the fragment holds no node (its crossings are exactly its nodes' ids), so a
      # first link pays nothing per binding; testing `nodes`, not `crossings`, leaves the
      # deduplicated crossing list unforced.
      again =
        if gated || fragment.nodes == { } then
          [ ]
        else
          builtins.map nodeFor (
            builtins.attrNames (
              builtins.removeAttrs (builtins.intersectAttrs bindings fragment.declared.imports) (
                builtins.attrNames fragment.signature.imports
              )
            )
          );
      badAgain = firstRefusal again;
      differentOffers = builtins.filter (r: !(fragment.nodes ? ${r.value.id})) again;
      heldAgain = builtins.listToAttrs (
        builtins.map (r: {
          name = r.value.id;
          inherit (r) value;
        }) again
      );
      repeated = withRemedy (nodeUnion fragment.nodes heldAgain);
    in
    if !(tokenValid fragment) then
      tokenRefusal fragment
    else if !(registration ? bindingIdentities) then
      refuse {
        code = codes.declarationMissingField;
        blamed = party.caller;
        witness = {
          object = "Registration";
          field = "bindingIdentities";
          reason = "the supply was not registered through `registerSupply`";
        };
      }
    else if danglingHeads != [ ] then
      refuse {
        code = codes.readCtxUnresolvableSibling;
        blamed = party.supplier;
        witness = {
          unresolved = danglingHeads;
          siblings = names;
        };
      }
    else if sealedProposals != [ ] then
      refuse {
        code = codes.proposalAgainstSealed;
        blamed = party.proposer;
        witness = {
          names = sealedProposals;
          proposals = builtins.map (n: supply.proposals.${n}) sealedProposals;
        };
      }
    else if missingProjection != [ ] then
      refuse {
        code = codes.deltaProjectionMissing;
        blamed = party.supplier;
        witness = {
          names = missingProjection;
        };
      }
    else if badNode != null then
      badNode
    else if badAgain != null then
      badAgain
    else if differentOffers != [ ] then
      secondOffers fragment.declared (
        name: builtins.filter (n: n.name == name) (builtins.attrValues fragment.nodes)
      ) (builtins.map (r: r.value) differentOffers)
    else if again != [ ] && isRefusal repeated then
      repeated
    else
      andThen
        (
          if gated then
            offersMeet fragment.declared fragment.ownNodes nodes
          else
            nodeUnion fragment.nodes nodes
        )
        (
          ownNodes:
          ok (
            mkFragment (
              fragment
              // {
                signature = {
                  inherit (fragment.signature) exports;
                  imports = builtins.removeAttrs fragment.signature.imports satisfied;
                };
                crossings = prelude.unique (fragment.crossings ++ builtins.attrNames nodes);
                nodes = if gated then ownNodes // fragment.nodes else ownNodes;
                inherit ownNodes;
              }
            )
          )
        );

  # ── value obtainability ──────────────────────────────────────────────────────
  # TAKEN-DEFAULT (refusal row + the gap it names). The check runs SUBSTRATE-SIDE
  # and it FORCES, so `close` needs each contracted name's VALUE, and a name
  # placed at Substrate time needs one whether or not it carries a contract. No
  # operation's signature carries the environment that would supply one for the
  # two constructors that need a foreign scope: a `ReadFrom` needs the named
  # target's config root, and a `Wrapped` body needs a ProducerScope. Rather than
  # skipping those checks — silence reading as success — this refuses BY NAME and
  # the witness says which carrier is missing.
  hasReadFrom =
    t:
    termLib.isTerm t && (t.__bodyTerm == "ReadFrom" || builtins.any hasReadFrom (termLib.children t));

  obtainable =
    siblings: b:
    if b.__binding == "Plain" || b.__binding == "Scoped" then
      true
    else if b.__binding == "Wrapped" then
      false
    else
      !(hasReadFrom b.term)
      && builtins.all (h: (siblings ? ${h}) && obtainable siblings siblings.${h}) (deltaLib.outEdges b);

  # Only ever forced along an OBTAINABLE chain: `substrateValue` establishes
  # obtainability before it resolves a term, so no entry read from here is a
  # refusal.
  siblingValues =
    siblings:
    prelude.genAttrs (builtins.attrNames siblings) (n: (substrateValue siblings siblings.${n}).value);

  substrateValue =
    siblings: b:
    if b.__binding == "Plain" then
      ok b.value
    else if b.__binding == "Scoped" then
      # P-B: a Nix expression in its OWN file, loaded with a substrate-supplied
      # scope. The substrate decides what the body can name; the caller-lexical
      # closure is a property of the file import itself.
      ok (builtins.scopedImport b.scope b.file)
    else if b.__binding == "Wrapped" then
      refuse {
        code = codes.valueNotObtainable;
        blamed = party.supplier;
        witness = {
          constructor = "Wrapped";
          inherit (b) producer;
          missingCarrier = "ProducerScope";
        };
      }
    else if hasReadFrom b.term then
      refuse {
        code = codes.valueNotObtainable;
        blamed = party.supplier;
        witness = {
          constructor = "Termed";
          missingCarrier = "TargetId -> config";
        };
      }
    else if !(obtainable siblings b) then
      refuse {
        code = codes.valueNotObtainable;
        blamed = party.supplier;
        witness = {
          constructor = "Termed";
          reason = "the sibling closure reaches a binding whose value needs a foreign scope";
          heads = deltaLib.outEdges b;
        };
      }
    else
      termLib.resolveTerm {
        targets = { };
        siblings = siblingValues siblings;
      } b.term;

  # ── close ────────────────────────────────────────────────────────────────────
  close =
    targetId: projection: linkset: adapter: fragment:
    let
      # What the unit is delivered from, resolved as the bodies are (`resolveSet` has checked every key
      # read here): the SELECTED arm's nodes, met by the offers linked beside the gate. An offer that
      # conflicts with the selected arm is refused; one that conflicts only with another arm is not.
      deliveredFrom =
        set:
        if set.alternatives == [ ] then
          ok set.ownNodes
        else
          andThen (prelude.foldl' (
            acc: alt:
            andThen acc (held: andThen (deliveredFrom alt.byKey.${alt.select.key}) (arm: ok (held // arm)))
          ) (ok { }) set.alternatives) (held: offersMeet fragment.declared held set.ownNodes);
      deliveredResult =
        if fragment.alternatives == [ ] then ok fragment.nodes else deliveredFrom fragment;
      delivered = deliveredResult.value;

      # Every declaration is checked, also where several arms declare one crossing: `elsewhere` holds every
      # record written at another place than the one given. Records of ONE written declaration count as one,
      # and the one given is checked; a record without a position is never shown to be the same. They are marked
      # `checkedOnly`: checked, and never given, also where one's placement would bind it after the others.
      # `selected` is true along the selected path only, so no other arm's select is read.
      elsewhereIn =
        selected: set:
        [
          (
            if selected then builtins.removeAttrs set.ownNodes (builtins.attrNames delivered) else set.ownNodes
          )
        ]
        ++ builtins.concatMap (
          alt: builtins.concatMap (k: elsewhereIn (selected && k == alt.select.key) alt.byKey.${k}) alt.enum
        ) set.alternatives;
      elsewhere =
        if fragment.alternatives == [ ] then
          [ ]
        else
          builtins.map (n: n // { checkedOnly = true; }) (
            builtins.concatLists (
              builtins.attrValues (
                builtins.zipAttrsWith (
                  id: records:
                  let
                    given = delivered.${id} or fragment.nodes.${id};
                  in
                  if delivered ? ${id} || builtins.length records > 1 then
                    builtins.filter (n: n.site == null || n.site != given.site || n.origin != given.origin) records
                  else
                    [ ]
                ) (elsewhereIn true fragment)
              )
            )
          );
      nodeList =
        builtins.map (id: delivered.${id} or fragment.nodes.${id}) fragment.crossings ++ elsewhere;

      # A name that neither the selected arm nor a link fills comes from the other arms. Where they write
      # one crossing at two places, the order of `enum` would decide the value, so it is refused.
      undecided =
        let
          filled = namesOf delivered;
        in
        firstRefusal (
          builtins.map (
            n:
            if filled ? ${n.name} then
              ok n
            else
              siteUnion { ${n.id} = fragment.nodes.${n.id}; } { ${n.id} = n; }
          ) elsewhere
        );

      unsatisfiedRequired = builtins.filter (
        n: fragment.signature.imports.${n}.required && !(fragment.edges.satisfiedBy ? ${n})
      ) (builtins.attrNames fragment.signature.imports);

      placementFor =
        node:
        andThen (adapterLib.cores.placement {
          inherit (node) staticityAdmissible deltaExact;
          inherit adapter;
          name = node.name;
        }) (p: ok (node // { placement = p; }));

      placed = builtins.map placementFor nodeList;
      badPlacement = firstRefusal placed;

      # The substrate-placed subset — (Formals, Substrate) — is exactly the
      # crossings `bindFormals` (and therefore `isThunkArg`) ever consults. Read
      # only once `badPlacement == null` has guaranteed every element of `placed`
      # is an `ok`, matching the `assemble` call below's own `r.value` idiom.
      substrateConsulted =
        r:
        r.value.placement.channel == adapterLib.channel.formals
        && r.value.placement.time == adapterLib.time.substrate;
      substratePlacedNames = builtins.map (r: r.value.name) (builtins.filter substrateConsulted placed);

      selectCheck =
        alt:
        if alt.select.__selectTerm == "Literal" then
          if prelude.elem alt.select.key alt.enum then
            ok alt.select.key
          else
            refuse {
              code = codes.gateSelectOutsideEnum;
              blamed = party.supplier;
              witness = {
                actual = alt.select.key;
                inherit (alt) enum;
              };
            }
        else
          refuse {
            code = codes.valueNotObtainable;
            blamed = party.supplier;
            witness = {
              object = "SelectTerm";
              constructor = "ReadOption";
              missingCarrier = "the consuming target's option environment";
            };
          };

      # The bodies `close` delivers: the fragment's own, then each alternative's
      # SELECTED arm, resolved recursively for a gate nested in a branch. With a
      # static select Jones's residual `case` collapses to the matching arm, so
      # only that arm's select and bodies are read; an unselected arm is never
      # forced.
      resolveSet =
        set:
        prelude.foldl' (
          acc: alt:
          andThen acc (
            xs: andThen (selectCheck alt) (k: andThen (resolveSet alt.byKey.${k}) (ys: ok (xs ++ ys)))
          )
        ) (ok set.bodies) set.alternatives;
    in
    if !(tokenValid fragment) then
      tokenRefusal fragment
    else
      andThen (adapterLib.mkAdapter adapter) (
        a:
        let
          declaredThunkBindings = if a.thunkBindings == null then [ ] else a.thunkBindings;
          unmatchedThunkBindings = builtins.filter (
            k: !(builtins.elem k substratePlacedNames)
          ) declaredThunkBindings;
        in
        # Selection resolves BEFORE the body rule: the rule counts the selected
        # bodies, never an unselected alternative.
        andThen (resolveSet fragment) (
          selected:
          if builtins.length selected != 1 then
            # DERIVED FROM OPACITY, not invented: Body is target-owned and produced
            # or consumed ONLY by an Adapter, so the substrate cannot combine two.
            # A merged multi-body fragment fails LOUDLY here rather than having one
            # of its bodies silently dropped.
            refuse {
              code = codes.bodyCount;
              blamed = party.caller;
              witness = {
                bodies = builtins.length selected;
              };
            }
          else if isRefusal deliveredResult then
            deliveredResult
          else if undecided != null then
            undecided
          else if unsatisfiedRequired != [ ] then
            refuse {
              code = codes.requiredImportUnsatisfied;
              blamed = party.supplier;
              witness = {
                names = unsatisfiedRequired;
                origins = builtins.map (n: fragment.signature.imports.${n}.origin) unsatisfiedRequired;
              };
            }
          else if badPlacement != null then
            badPlacement
          else if unmatchedThunkBindings != [ ] then
            # §2.3's check, restated per P2 (regate P2, applied at landing): a
            # declared key naming nothing THIS ADAPTER WILL CONSULT — not merely
            # naming no crossed import. `substratePlacedNames` is the
            # (Formals, Substrate) subset `bindFormals`/`isThunkArg` ever reads;
            # scoping to it (rather than to `nodeList` whole) is what keeps a
            # declaration over a TargetInvoked-placed import from passing this
            # check and then never being consulted — the exact vacuity 2b was
            # rejected for, reachable here only by a mixed-channel Adapter no
            # shipped instance is, but the Adapter type permits it.
            refuse {
              code = codes.thunkBindingsUnmatched;
              blamed = party.adapterSelector;
              witness = {
                declared = declaredThunkBindings;
                unmatched = unmatchedThunkBindings;
                crossed = substratePlacedNames;
              };
            }
          else
            andThen (linksetLib.mkLinkset linkset) (
              ls:
              andThen (linksetLib.cores.coherence {
                unit = targetId;
                crossings = nodeList;
                inherit projection;
                linkset = ls;
              }) (_: assemble a (fragment // { bodies = selected; }) delivered (builtins.map (r: r.value) placed))
            )
        )
      );

  # Contract checking is OPT-IN PER NAME: `Any` passes without forcing, so the
  # completeness price is paid where a contract was asked for and nowhere else.
  # A node reads its names in the supply that emitted it, never in one linked later.
  valueOf = node: substrateValue node.registration.supply.bindings node.record;

  checkedValue =
    a: fragment: node:
    let
      decl = fragment.declared.imports.${node.name};
      v = valueOf node;
    in
    if decl.contract.__contractTerm == "Any" then
      v
    else
      andThen v (value: a.interpret decl.contract value);

  assemble =
    a: fragment: delivered: nodes:
    let
      # Every record is checked. A name the selected arms or a link outside the gate hold reaches the
      # body from there, any other name from the union of the branches.
      onlyDelivered =
        let
          filled = namesOf delivered;
        in
        nodeOf:
        if fragment.alternatives == [ ] then
          results: results
        else
          builtins.filter (
            r:
            let
              n = nodeOf r;
            in
            !(n ? checkedOnly) && (delivered ? ${n.id} || !(filled ? ${n.name}))
          );
      byPlacement = ch: t: builtins.filter (n: n.placement.channel == ch && n.placement.time == t) nodes;

      substrateNodes = byPlacement adapterLib.channel.formals adapterLib.time.substrate;
      invokedNodes = byPlacement adapterLib.channel.formals adapterLib.time.targetInvoked;
      argEnvNodes = byPlacement adapterLib.channel.argEnv adapterLib.time.targetInvoked;

      valuesOf =
        ns:
        let
          results = builtins.map (n: {
            node = n;
            value = checkedValue a fragment n;
          }) ns;
          bad = firstRefusal (builtins.map (r: r.value) results);
        in
        if bad != null then
          bad
        else
          ok (
            builtins.listToAttrs (
              builtins.map (r: {
                inherit (r.node) name;
                value = r.value.value;
              }) (onlyDelivered (r: r.node) results)
            )
          );

      # A TargetInvoked name is bound at target time from the TargetArgs the
      # adapter hands back. The Wrapped body is applied to them as its
      # ProducerScope — the substrate builds the wrapper and applies it, which is
      # what bounds the ARGUMENT channel and nothing lexical.
      #
      # ★ EVERY NON-`Wrapped` NODE REACHING HERE HAS ALREADY BEEN PROVEN
      # OBTAINABLE by `invokedGuard` below, which is why this may read `.value`.
      # An earlier revision read it UNGUARDED, so a `Termed` binding carrying a
      # `ReadFrom` — obtainable nowhere substrate-side — produced an uncatchable
      # `attribute 'value' missing` INSIDE the wrapFn closure, at target force
      # time, with no name of ours on it. The obtainability discipline the
      # sibling path already ran is now run on this path too, BEFORE the closure
      # is built, so the failure is a tagged refusal from `close`.
      invokedValue =
        targetArgs: n:
        if n.record.__binding == "Wrapped" then n.record.body targetArgs else (valueOf n).value;

      # Two obligations on the target-invoked channel, in one pass:
      #
      #   (1) VALUE OBTAINABILITY, for every non-`Wrapped` node and regardless of
      #       contract. A `Wrapped` body is applied to the TargetArgs at target
      #       time, so it is obtainable by construction; everything else must be
      #       obtainable SUBSTRATE-SIDE or the closure cannot be built at all.
      #   (2) THE CONTRACT, where one was declared. A contracted name whose value
      #       only exists at target time cannot be checked substrate-side, and no
      #       lazy-monitor construction delivers the invariant — so it refuses
      #       rather than crossing unchecked.
      invokedGuard =
        let
          contracted = n: fragment.declared.imports.${n.name}.contract.__contractTerm != "Any";
          results = builtins.map (
            n:
            if n.record.__binding == "Wrapped" then
              if contracted n then
                refuse {
                  code = codes.valueNotObtainable;
                  blamed = party.supplier;
                  witness = {
                    name = n.name;
                    constructor = "Wrapped";
                    reason = "a contract cannot be checked substrate-side on a target-time value";
                    missingCarrier = "ProducerScope";
                  };
                }
              else
                ok null
            else
              andThen (valueOf n) (
                v: if contracted n then a.interpret fragment.declared.imports.${n.name}.contract v else ok v
              )
          ) invokedNodes;
          bad = firstRefusal results;
        in
        if bad != null then bad else ok null;
    in
    andThen invokedGuard (
      _:
      andThen (valuesOf substrateNodes) (
        substrateValues:
        andThen (valuesOf argEnvNodes) (
          argEnvValues:
          # A value must reach an OPAQUE Body through `bindFormals`; there is no
          # other channel that places one, at either time.
          if (invokedNodes != [ ] || substrateNodes != [ ]) && !(adapterLib.offers a "bindFormals") then
            refuse {
              code = codes.adapterMissingBindFormals;
              blamed = party.adapterSelector;
              witness = {
                names = builtins.map (n: n.name) (substrateNodes ++ invokedNodes);
              };
            }
          else
            let
              body0 = builtins.head fragment.bodies;
              body1 = if substrateNodes == [ ] then body0 else a.bindFormals substrateValues body0;
              body2 =
                if invokedNodes == [ ] then
                  body1
                else
                  a.wrapFn (
                    targetArgs:
                    a.bindFormals (builtins.listToAttrs (
                      builtins.map (n: {
                        name = n.name;
                        value = invokedValue targetArgs n;
                      }) (onlyDelivered (n: n) invokedNodes)
                    )) body1
                  );
              subUnits = if argEnvNodes == [ ] then [ ] else [ (a.bindArgEnv argEnvValues) ];
            in
            # The TargetUnit is returned exactly as the adapter built it. The
            # substrate does not read its structure — that is what its opacity IS.
            ok (a.wrapUnit body2 subUnits)
        )
      )
    );

  # THE OPERATION SET EXISTS ONLY ONCE A CONSUMER INJECTS THE MINT. The published
  # surface carries the constructors and this function; it carries no bound
  # operation, so there is no path by which a caller reaches `link` without having
  # named an authority. `hashIdentity` is a TOTAL field of this argument —
  # omitting it is malformed, not defaulted — and the refusal is a value rather
  # than Nix's own uncatchable "called without required argument".
  mkOperations =
    args:
    if !(builtins.isAttrs args) || !(args ? hashIdentity) then
      refuse {
        code = codes.declarationMissingField;
        blamed = party.caller;
        witness = {
          object = "mkOperations";
          field = "hashIdentity";
          reason = "the substrate's minting authority is injected, never defaulted";
        };
      }
    else if !(builtins.isFunction args.hashIdentity) then
      refuse {
        code = codes.declarationMissingField;
        blamed = party.caller;
        witness = {
          object = "mkOperations";
          field = "hashIdentity";
          expected = "kind -> [label] -> (label -> InertValue) -> Identity";
          got = builtins.typeOf args.hashIdentity;
        };
      }
    else
      ok {
        inherit
          merge
          gate
          close
          residue
          ;
        declare = mkDeclare args.hashIdentity;
        registerSupply = mkRegisterSupply args.hashIdentity;
        link = mkLink args.hashIdentity;
      };
in
{
  inherit
    relationLabels
    mintIdentity
    mergePolicyNames
    importDeclFields
    exportDeclFields
    selectTerm
    mkOperations
    substrateValue
    obtainable
    ;

  inherit (refusalLib)
    isRefusal
    isOk
    codes
    party
    ;
  inherit (termLib)
    term
    inertBudget
    checkTerm
    checkInert
    resolveTerm
    readCtxHeads
    knownFormers
    prims
    ;
  inherit (bindingLib) binding mark;
  inherit (deltaLib)
    strata
    deltaExact
    isExact
    demands
    exact
    ;
  inherit (contractLib) contractTerm interpret checkContract;
  contractFormers = contractLib.formers;
  contractPreds = builtins.attrNames contractLib.preds;
  inherit (adapterLib)
    mkAdapter
    placement
    channel
    time
    ;
  inherit (adapterSetLib)
    injectAdapter
    mkHostedTerminal
    mkOutputsTerminal
    ;
  inherit (linksetLib)
    mkLinkset
    environment
    linked
    coherence
    ;
}
