# Config-dependent thunk creation and resolution.
#
# Thunks represent deferred computations that need the evalModules fixpoint
# (config) to resolve. They travel as markers through the binding pipeline
# and resolve inside the module wrapper when evalModules provides config.
#
# Academic: Reynolds 1972 §4 — deferred evaluation via closure inspection.
# The thunk's __fn is a closure, or a functor, whose formal parameters (nixpkgs'
# functor-aware functionArgs) determine which context args to inject alongside config.
{ prelude }:
let
  # A thunk's `fn` is read with `functionArgs` before it is applied, so it must lie in that reader's
  # domain: nixpkgs' functor-aware `isFunction` (c59305), inlined behind the builtin exactly as `wrap`
  # reads a functor module, because the resolve site is on `wrap`'s thunk route. A
  # functor is served exactly as its lambda twin. Anything outside the domain — a non-function, a
  # functor whose `__functor` is not a function or does not yield one — is refused by name, catchably
  # (ADR-0025 item 1), where Nix would abort. So is a functor whose published `__functionArgs` is not
  # an attrset of booleans: `functionArgs` returns it verbatim, and reading it would abort.
  describe =
    v:
    if builtins.isAttrs v && v ? __functor then
      "functor that does not yield a function"
    else
      builtins.typeOf v;
  describeMap =
    m:
    if builtins.isAttrs m then
      let
        k = builtins.head (builtins.filter (n: !builtins.isBool m.${n}) (builtins.attrNames m));
      in
      "one whose '${k}' is a ${builtins.typeOf m.${k}}"
    else
      "a ${builtins.typeOf m}";
  checked =
    door: fn:
    if
      !(
        builtins.isFunction fn
        || fn ? __functor && builtins.isFunction fn.__functor && builtins.isFunction (fn.__functor fn)
      )
    then
      throw "gen-bind.${door}: `fn` must be a function, or a functor whose `__functor` yields one, not a ${describe fn}"
    else if
      fn ? __functionArgs
      && !(
        builtins.isAttrs fn.__functionArgs
        && builtins.all builtins.isBool (builtins.attrValues fn.__functionArgs)
      )
    then
      throw "gen-bind.${door}: `fn`'s published `__functionArgs` must be an attrset of booleans, not ${describeMap fn.__functionArgs}"
    else
      fn;
  marker =
    door: scope: fn:
    let
      f = checked door fn;
    in
    builtins.seq f {
      __configThunk = true;
      __fn = f;
      __sourceScope = scope;
    };

  # Resolve thunks within list-valued bindings.
  #
  # For each arg name in thunkArgNames whose binding value is a list,
  # expand any thunk entries by calling __fn with context args + config.
  # Non-list args and args not in thunkArgNames pass through unchanged.
  #
  # Producer-scoped resolution (Söderberg & Hedin 2013, CHORAG §5.1 —
  # materialization-as-attribution over the static AST): a thunk stamped with a
  # source scope (via `mkThunkFrom`) represents a value emitted at a PRODUCER
  # terminal and consumed at another. When `__fn` demands `config`, it resolves
  # against `producerConfigs.${sourceScope}` and never silently borrows an
  # unrelated consumer `config`: an absent scope key (whether `producerConfigs`
  # is partial, empty, or omitted), a non-string `__sourceScope`, or a
  # non-attrset `producerConfigs` is refused by name, catchably (ADR-0025 item 1).
  # Plain unscoped thunks (`mkThunk`, `__sourceScope == null`) resolve against
  # the consumer `config` without touching `producerConfigs`, and a stamped body
  # that never demands `config` never forces the producer lookup. gen-bind stays
  # GENERAL: it takes an opaque scopeKey→config map and does one lazy index; the
  # caller builds the map — encoding class into the key if a scope has multiple
  # class terminals. Laziness (A17): the lookup is a single lazy attrset index,
  # and the producer config is forced only to the depth `__fn` reads, at the
  # consumer, on demand — no eager force at wrap time. A genuine cross-terminal
  # cycle (the producer config transitively demands this same thunk) surfaces as
  # Nix's own LOUD `infinite recursion encountered`, never a silent stale read.
  # ★★★ ADR-0023 (b) — POINTER DECLARATION, NOT THE CROSSING'S DECLARATION OF
  # RECORD. The full four-part declaration for the crossing route THIS function
  # executes lives at `wrap.nix`'s `isThunkArg` (write-list entry 3, gen-bind
  # `crossing-adapter-set.nix`'s SITE-2 sibling in structure): that is the SITE-3
  # SELECTION POINT — the value-shape sniff that decides whether a crossed
  # binding routes here at all — and the declaration belongs there for parity
  # with SITE 2's own selection point (`mkMergeValidator` is priced at
  # `crossing-adapter-set.nix`, not at `merge-strategy.nix`; see that file's
  # pointer).
  #
  # (i) THIS FUNCTION DOES NOT MEET ADR-0023 (c) when `isThunkArg` selects it:
  # `entry.__fn` — a caller-supplied closure — is applied here, inside whatever
  # fixpoint `config`/`targetConfig` belongs to.
  # (ii) THE PRICE, stated here as it is stated at the selection point: a
  # substrate closure executes inside the target's evaluation, reading `ctx`,
  # `producerConfigs` and the resolved `targetConfig`, and it can throw anything
  # `entry.__fn` throws.
  # (iii) THE ARGUED IMPOSSIBILITY is `wrap.nix`'s: closing this would have to change
  # the Adapter TYPE to carry a typed thunk channel — SITE-3's argued
  # impossibility under ADR-0013, not a scope limit on either record. See
  # `wrap.nix`'s `isThunkArg` for the full argument and O-1's measured ground.
  #
  # `resolveThunks { producerConfigs ? { }; } { config; ctx; thunkArgNames; bindings; }`.
  # The option is one closed set, first. The four operands stay ONE
  # required-argument record (R7 (a)): the bindings are the subject, and the consumer config, the
  # context and the thunk names beside them have no order among them. The record is a
  # `prelude.door` too (open, R5), guarded against the options step (`optionsStep`), so
  # `producerConfigs` given on the record is refused by name rather than silently dropped.
  # `cores.resolveThunks` is the unchecked core `wrap.nix` calls per bound name.
  resolveThunksCore =
    o: args:
    let
      inherit (args)
        config
        ctx
        thunkArgNames
        bindings
        ;
      producerConfigs = o.producerConfigs or { };
      producerConfigsIsAttrs = builtins.isAttrs producerConfigs;
    in
    builtins.mapAttrs (
      k: v:
      if builtins.elem k thunkArgNames && builtins.isList v then
        builtins.concatMap (
          entry:
          if builtins.isAttrs entry && entry ? __configThunk then
            let
              # A marker built by hand rather than by `mkThunk` meets the same door here; a lambda
              # passes on the builtin alone.
              fn = if builtins.isFunction entry.__fn then entry.__fn else checked "resolveThunks" entry.__fn;
              # nixpkgs' `functionArgs` (c59305), inlined as `wrap` inlines it.
              thunkArgs =
                if fn ? __functor then
                  fn.__functionArgs or (builtins.functionArgs (fn.__functor fn))
                else
                  builtins.functionArgs fn;
              # A required formal neither `ctx` nor `config` supplies is decidable from `thunkArgs`
              # before the application, which would otherwise abort uncatchably on it. A published
              # map is authoritative, so one that claims a formal ctx lacks is refused even where the
              # body would not read it.
              unsupplied = builtins.removeAttrs thunkArgs (
                [ "config" ] ++ builtins.attrNames (builtins.intersectAttrs thunkArgs ctx)
              );
              unmet = builtins.filter (ak: !unsupplied.${ak}) (builtins.attrNames unsupplied);
              ctxArgs = prelude.genAttrs (builtins.filter (ak: ctx ? ${ak}) (builtins.attrNames thunkArgs)) (
                ak: ctx.${ak}
              );
              sourceScope = entry.__sourceScope or null;
              # Demand-local producer selection: forced only when `fn` actually reads
              # `config`. An explicitly producer-stamped thunk (`__sourceScope != null`)
              # never silently borrows an unrelated consumer `config` (ADR-0025 item 1).
              targetConfig =
                if sourceScope == null then
                  config
                else if !builtins.isString sourceScope then
                  throw "gen-bind.resolveThunks: producer scope for thunk in binding '${k}' must be a string, not a ${builtins.typeOf sourceScope}"
                else if !producerConfigsIsAttrs then
                  throw "gen-bind.resolveThunks: `producerConfigs` must be an attrset, not a ${builtins.typeOf producerConfigs}"
                else if producerConfigs ? ${sourceScope} then
                  producerConfigs.${sourceScope}
                else
                  throw "gen-bind.resolveThunks: producer scope '${sourceScope}' for thunk in binding '${k}' is absent from producerConfigs";
              result =
                if unmet != [ ] then
                  throw "gen-bind.resolveThunks: a thunk in binding '${k}' requires '${builtins.head unmet}', which ctx does not supply"
                else
                  fn (ctxArgs // { config = targetConfig; });
            in
            if builtins.isList result then result else [ result ]
          else
            [ entry ]
        ) v
      else
        v
    ) bindings;

  resolveThunksOptions = prelude.door {
    name = "gen-bind.resolveThunks";
    next = resolveThunksRecordSpec;
    optional = [ "producerConfigs" ];
  };
  resolveThunksRecordSpec = {
    name = "gen-bind.resolveThunks";
    required = [
      "config"
      "ctx"
      "thunkArgNames"
      "bindings"
    ];
    open = true;
    optionsStep = resolveThunks;
  };
  resolveThunksRecord = prelude.door resolveThunksRecordSpec;
  resolveThunks = resolveThunksOptions (o: resolveThunksRecord (resolveThunksCore o));
in
{
  inherit resolveThunks;
  cores.resolveThunks = resolveThunksCore;
  mkThunk = marker "mkThunk" null;

  mkThunkFrom = marker "mkThunkFrom";

  isThunk = v: builtins.isAttrs v && v ? __configThunk;

}
