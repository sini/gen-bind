{ lib, genBind, ... }:
let
  inherit (genBind) overlayLayers composeWith wrap;
  first = {
    bindings.x = 1;
    provenance.x.source = "FIRST";
    contracts.x = genBind.contract.mk { message = "expected positive x"; } (x: x > 0);
  };
  consume = layers: (wrap (composeWith layers) ({ x, ... }: x)).module { };
in
{
  flake.tests.compose.test-later-shadows-earlier = {
    expr = overlayLayers [
      {
        host = "a";
        user = "x";
      }
      { host = "b"; }
    ];
    expected = {
      host = "b";
      user = "x";
    };
  };

  flake.tests.compose.test-empty-layers = {
    expr = overlayLayers [
      { }
      { x = 1; }
      { }
    ];
    expected = {
      x = 1;
    };
  };

  flake.tests.compose.test-composeWith-merges-all-fields = {
    expr =
      let
        result = composeWith [
          {
            bindings = {
              host = "a";
            };
            provenance = {
              host = {
                source = "p1";
              };
            };
          }
          {
            bindings = {
              user = "b";
            };
            provenance = {
              user = {
                source = "p2";
              };
            };
          }
        ];
      in
      {
        bindings = result.bindings;
        provenance = result.provenance;
      };
    expected = {
      bindings = {
        host = "a";
        user = "b";
      };
      provenance = {
        host = {
          source = "p1";
        };
        user = {
          source = "p2";
        };
      };
    };
  };

  flake.tests.compose.test-composeWith-later-wins = {
    expr =
      (composeWith [
        {
          bindings = {
            x = 1;
          };
          provenance = {
            x = {
              source = "first";
            };
          };
        }
        {
          bindings = {
            x = 2;
          };
          provenance = {
            x = {
              source = "second";
            };
          };
        }
      ]).provenance.x.source;
    expected = "second";
  };

  flake.tests.compose.test-composeWith-replacement-discards-only-replaced-provenance = {
    expr =
      let
        result = composeWith [
          {
            bindings = {
              x = throw "replaced value was forced";
              y = throw "unread value was forced";
            };
            provenance = {
              x = throw "replaced provenance was forced";
              y.source = "untouched";
            };
          }
          {
            bindings.x = throw "replacement value was forced";
            provenance.z = throw "unread provenance was forced";
          }
        ];
      in
      {
        replaced = result.provenance ? x;
        untouched = result.provenance.y.source;
      };
    expected = {
      replaced = false;
      untouched = "untouched";
    };
  };

  flake.tests.compose.test-composeWith-valid-replacement-leaves-provenance-unread = {
    expr = consume [
      first
      {
        bindings.x = 2;
        provenance.x = throw "passing contract read provenance";
      }
    ];
    expected = 2;
  };

  flake.tests.compose.test-composeWith-overlays-explicit-metadata-only-layer = {
    expr =
      (composeWith [
        first
        { provenance.x.source = "explicit annotation"; }
      ]).provenance.x.source;
    expected = "explicit annotation";
  };

  flake.testsError.compose.test-composeWith-refuses-replacement-without-provenance = {
    expr = consume [
      first
      { bindings.x = -1; }
    ];
    expectedError = {
      type = "ThrownError";
      msg = "^gen-bind: contract violation: expected positive x [(]provenance unavailable[)]$";
    };
  };

  flake.testsError.compose.test-composeWith-refuses-replacement-with-its-own-provenance = {
    expr = consume [
      first
      {
        bindings.x = -1;
        provenance.x.source = "SECOND";
      }
    ];
    expectedError = {
      type = "ThrownError";
      msg = "^gen-bind: contract violation: expected positive x [(]provided by 'SECOND'[)]$";
    };
  };

  # A layer field is a record, so a non-attrset one is refused by name and catchably when
  # `composeWith layers` is formed. WHAT A FAILING RUN LOOKS LIKE: `wrap`'s door
  # forces the merged `mergeStrategies` and aborts uncatchably on `expected a set`.
  flake.tests.compose.test-composeWith-refuses-a-non-attrset-field-catchably = {
    expr =
      (builtins.tryEval (builtins.seq (wrap (composeWith [ { mergeStrategies = "s"; } ])) null)).success;
    expected = false;
  };

  # The `//` overlay is published as `overlayLayers` only: `compose` names gen-graph's composition,
  # and the old name is absent rather than a tombstone (no back-compat names).
  flake.tests.compose.test-overlay-layers-is-the-only-name = {
    expr = {
      overlayLayers = genBind ? overlayLayers;
      compose = genBind ? compose;
    };
    expected = {
      overlayLayers = true;
      compose = false;
    };
  };

  flake.testsError.compose.test-composeWith-names-a-non-attrset-field = {
    expr = composeWith [ { mergeStrategies = "system-wins"; } ];
    expectedError = {
      type = "ThrownError";
      msg = "^gen-bind[.]composeWith: `mergeStrategies` must be an attrset, not a string$";
    };
  };
}
