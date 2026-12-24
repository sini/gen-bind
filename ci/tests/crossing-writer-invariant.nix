# A fragment's `crossings` is exactly its nodes' ids, at every writer: `declare`, `link`, `merge` and
# `gate` (its branches joined by `mergeBranch`). `link` decides a second offer on `nodes` and `close`
# walks `crossings`, so both rest on the two agreeing. Each row reports the node count, so an
# agreement between two empty sets cannot pass for a writer that wrote nothing, and compares the
# SORTED list with the node names, so a duplicate in `crossings` fails it too.
{ genBind, ... }:
let
  f = import ./_crossing-fixtures.nix { inherit genBind; };
  inherit (f)
    x
    imp
    sig
    plainB
    reg
    ;
  c = x.contractTerm;

  row = r: {
    nodes = builtins.length (builtins.attrNames r.value.nodes);
    agrees = builtins.sort builtins.lessThan r.value.crossings == builtins.attrNames r.value.nodes;
  };

  declared =
    (x.declare (sig {
      user = imp c.any;
      shell = imp c.any;
      group = imp c.any;
    }) null).value;
  userB = (reg { user = plainB "alice"; }).value;
  shellB = (reg { shell = plainB "zsh"; }).value;
  userShellB =
    (reg {
      user = plainB "alice";
      shell = plainB "zsh";
    }).value;
  link = r: frag: x.link "igloo" r frag;

  withUser = (link userB declared).value;
  withShell = (link shellB declared).value;
  gated =
    a: b:
    x.gate {
      enum = [
        "a"
        "b"
      ];
      select = x.selectTerm.literal "a";
      branches = { inherit a b; };
    };
in
{
  flake.tests.crossing-writer-invariant.test-declare-holds-no-crossing-and-no-node = {
    expr = row (x.declare (sig { user = imp c.any; }) null);
    expected = {
      nodes = 0;
      agrees = true;
    };
  };

  # A first link, a second link of other names (the fragment already holds nodes), the same supply
  # linked again (no new node), and a supply filling two names at once.
  flake.tests.crossing-writer-invariant.test-link-writes-a-crossing-per-node = {
    expr = builtins.map row [
      (link userB declared)
      (link shellB withUser)
      (link userB withUser)
      (link userShellB declared)
    ];
    expected = [
      {
        nodes = 1;
        agrees = true;
      }
      {
        nodes = 2;
        agrees = true;
      }
      {
        nodes = 1;
        agrees = true;
      }
      {
        nodes = 2;
        agrees = true;
      }
    ];
  };

  # Disjoint nodes union; one fragment reached twice (a diamond) collapses to one node each.
  flake.tests.crossing-writer-invariant.test-merge-writes-a-crossing-per-node = {
    expr = builtins.map row [
      (x.merge withUser withShell)
      (x.merge withUser withUser)
      (x.merge withUser declared)
    ];
    expected = [
      {
        nodes = 2;
        agrees = true;
      }
      {
        nodes = 1;
        agrees = true;
      }
      {
        nodes = 1;
        agrees = true;
      }
    ];
  };

  # The gate joins its branches through `mergeBranch`: disjoint branches union, the same fragment in
  # both collapses, and an unlinked branch adds nothing.
  flake.tests.crossing-writer-invariant.test-gate-writes-a-crossing-per-node = {
    expr = builtins.map row [
      (gated withUser withShell)
      (gated withUser withUser)
      (gated declared withShell)
    ];
    expected = [
      {
        nodes = 2;
        agrees = true;
      }
      {
        nodes = 1;
        agrees = true;
      }
      {
        nodes = 1;
        agrees = true;
      }
    ];
  };

  # The writers composed: a link after a gate, and a merge of that with a link after a merge.
  flake.tests.crossing-writer-invariant.test-composed-writers-write-a-crossing-per-node = {
    expr =
      let
        afterGate = link (reg { group = plainB "wheel"; }).value (gated withUser withShell).value;
      in
      builtins.map row [
        afterGate
        (x.merge afterGate.value (link shellB (x.merge withUser declared).value).value)
      ];
    expected = [
      {
        nodes = 3;
        agrees = true;
      }
      {
        nodes = 3;
        agrees = true;
      }
    ];
  };
}
