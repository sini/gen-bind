# THE PER-PROCESS RUNNER. Evaluates each cell in `tests-process-cells.nix` in its
# OWN evaluator process and asserts on the exit status, the printed value and the evaluator's thunk
# count — gen-aspects' `ci/tests-process.nix` is the pattern. A count is evidence only for the
# evaluator that computed it, so as `apps.<system>.tests-process` it calls the `nix-instantiate` on
# PATH, and gen-harness's `ci --tests-process` runs it in every column of `evaluators.yml`. Locally:
#   nix develop ./ci --command ci --tests-process
#
# gen-identity is read off gen-scope's own `inputs`, the edge `flake.lock` already records, so the
# plane adds no pin.
{ inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      apps.tests-process.program = pkgs.writeShellScriptBin "tests-process" (
        ''
          set -e
          # The tools the body calls, declared rather than ambient — and never an evaluator.
          export PATH=${
            pkgs.lib.makeBinPath [
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.gnused
            ]
          }:$PATH
          export cells=${./tests-process-cells.nix} libSrc=${../lib}
          export genPreludeSrc=${inputs.gen-prelude} genAlgebraSrc=${inputs.gen-algebra}
          export genGraphSrc=${inputs.gen-graph} genScopeSrc=${inputs.gen-scope}
          export genIdentitySrc=${inputs.gen-scope.inputs.gen-identity}
          # A fresh working directory per run (gen-harness `process-plane.nix`).
          TMPDIR=$(mktemp -d) out=$(mktemp)
          export TMPDIR out
          trap 'rm -rf "$TMPDIR" "$out"' EXIT
          cd "$TMPDIR"
          # The evaluator the cells run under, from this process and the binary they call.
          echo "evaluator: $(nix-instantiate --version | sed -n 1p)"
          # A thunk count is defined only for a serial run, so every cell below (`at`, whose statistics are a
          # command prefix) is serial. The options are resolved once (gen-harness `lib.serialEval`).
          # shellcheck disable=SC1091
          source ${inputs.gen-harness.lib.serialEval { inherit pkgs; }}
          serialEvalOptions "$(command -v nix-instantiate)" || {
            echo "tests-process: CONTROL FAILED: the serial options of $(command -v nix-instantiate) could not be resolved" >&2
            exit 2
          }
          echo "tests-process: serial options: ''${SERIAL_EVAL[*]:-(none)}"
        ''
        + ''
          export NIX_STATE_DIR=$TMPDIR/nix-state NIX_LOG_DIR=$TMPDIR/nix-log
          ran=0
          die() {
            echo "tests-process: FAILED at cell $1: $2" >&2
            exit 1
          }
          # at <arm> <n> <expected value>: runs one cell in its own process with the evaluator's
          # statistics on, and leaves `thunks` set. Statistics that were not written die as COULD NOT
          # MEASURE, never read as a count.
          at() {
            rm -f "$TMPDIR/stats"
            rc=0
            val=$(NIX_SHOW_STATS=1 NIX_SHOW_STATS_PATH="$TMPDIR/stats" \
              nix-instantiate "''${SERIAL_EVAL[@]}" --eval --strict --readonly-mode \
              --argstr arm "$1" \
              --argstr libSrc "$libSrc" \
              --argstr genPreludeSrc "$genPreludeSrc" \
              --argstr genAlgebraSrc "$genAlgebraSrc" \
              --argstr genGraphSrc "$genGraphSrc" \
              --argstr genIdentitySrc "$genIdentitySrc" \
              --argstr genScopeSrc "$genScopeSrc" \
              --argstr n "$2" \
              "$cells" 2> "$TMPDIR/err") || rc=$?
            ran=$((ran + 1))
            [ "$rc" -eq 0 ] || die "$1" "n=$2: expected exit 0, got $rc: $(grep error "$TMPDIR/err" | head -2)"
            [ "$val" = "$3" ] || die "$1" "n=$2: expected $3, got '$val'"
            [ -s "$TMPDIR/stats" ] || die "$1" "n=$2: could not measure, no statistics written"
            thunks=$(sed -n 's/.*"nrThunks": *\([0-9][0-9]*\).*/\1/p' "$TMPDIR/stats")
            [ -n "$thunks" ] || die "$1" "n=$2: could not measure, no nrThunks in the statistics"
          }

          # A reader with one declared peer pays the class only for building it.
          # One `peer` step reads the reader and its peers, so the lift holds those; a lift over the
          # whole class reads 6 thunks per node (measured on all three evaluators).
          at peers 16 1; p16=$thunks
          at peers 64 1; p64=$thunks
          at floor 16 16; f16=$thunks
          at floor 64 64; f64=$thunks
          s=$(((p64 - p16) - (f64 - f16)))
          echo "peer-read-slope: $s thunks above the class's own cost from 16 to 64 nodes ($p16 / $p64 read, $f16 / $f64 floor)"
          [ "$((f64 - f16))" -gt 0 ] || die peer-read-slope "could not measure: the class costs nothing to build ($f16 / $f64)"
          [ "$s" -le 0 ] || die peer-read-slope "the peer read grows with the class: $s thunks from 16 to 64 nodes"

          # A second `link` allocates the same number of thunks whatever the fragment already holds (den-hoag-qgb3i). The
          # two arms share the declaration and the first link of n names, so the difference d is the
          # second link alone, and comparing d across n cancels its constant. Measured d = 213 at n = 10,
          # 100, 400 and 1000 on all three evaluators: slope 0. Re-planting the second-offer check as
          # `fragment.crossings == [ ]` forces the first link's crossing list, d = 243 / 423 / 1023 /
          # 2223: slope 2 thunks per held crossing, on all three. The ceiling is half a thunk per held
          # crossing over each segment; the forcing arm, the same link with that list forced, must
          # exceed it in every run, so the ceiling is shown to discriminate where it is read.
          for n in 10 100 1000; do
            at link-first "$n" "$n"; f=$thunks
            at link-second "$n" "$((n + 1))"; s=$thunks
            at link-second-forcing "$n" "$((n + 1))"; c=$thunks
            eval "d$n=$((s - f)) c$n=$((c - f)) f$n=$f"
          done
          echo "link-second-cost: second link $d10 / $d100 / $d1000 thunks, forcing control $c10 / $c100 / $c1000, at 10 / 100 / 1000 held crossings"
          [ "$f1000" -gt "$f10" ] || die link-second-cost "could not measure: the first link costs nothing per name ($f10 / $f1000)"
          [ "$((2 * (c100 - c10)))" -gt 90 ] && [ "$((2 * (c1000 - c100)))" -gt 900 ] \
            || die link-second-cost "could not measure: the forcing control stays under the ceiling ($c10 / $c100 / $c1000)"
          [ "$((2 * (d100 - d10)))" -le 90 ] && [ "$((2 * (d1000 - d100)))" -le 900 ] \
            || die link-second-cost "a second link grows with the crossings the fragment holds: $d10 / $d100 / $d1000 thunks at 10 / 100 / 1000"

          # The single-supply regression is distinct from the second-link slope. A wide mixed
          # supply must reach stratification even when plain supplies take the height-zero path.
          case "$(nix-instantiate --version | head -1)" in
            *Lix*) plainLimit=104 ;;
            *) plainLimit=91 ;;
          esac
          prevN=1000 prevThunks=$f1000
          for n in 2000 4000; do
            at link-first "$n" "$n"
            step=$((thunks - prevThunks))
            width=$((n - prevN))
            echo "link-first: $n bindings, $thunks thunks, step $step over $width"
            (( step > 0 && step <= plainLimit * width )) || die link-first "thunk slope outside (0, $plainLimit] at $n"
            prevN=$n prevThunks=$thunks
          done

          # A strict fold that still scans every name passes the depth test. Count its calls.
          prevN=0 prevCalls=0
          for n in 100 500 1000 2000 4000; do
            at link-mixed "$n" "$n"
            calls=$(sed -n 's/.*"nrFunctionCalls": *\([0-9][0-9]*\).*/\1/p' "$TMPDIR/stats")
            [ -n "$calls" ] || die link-mixed "no nrFunctionCalls in the statistics"
            echo "link-mixed: $n bindings, $calls calls, $thunks thunks"
            if (( prevN > 0 )); then
              step=$((calls - prevCalls))
              width=$((n - prevN))
              (( step > 0 && step <= 160 * width )) || die link-mixed "call slope outside (0, 160] at $n"
            fi
            prevN=$n prevCalls=$calls
          done

          # `close` forces the selected path only (den-hoag-pzv67): an unselected arm's body is never
          # read, so a gate whose unselected body holds n elements closes at a cost independent of n.
          # The forcing arm, the same close with that body forced, must grow with n in every run, so
          # the flat reading is shown to discriminate where it is read.
          for n in 10 1000; do
            at close-select "$n" 1; s=$thunks
            at close-select-forcing "$n" 1; c=$thunks
            eval "cs$n=$s cf$n=$c"
          done
          echo "close-select-cost: close $cs10 / $cs1000 thunks, forcing control $cf10 / $cf1000, at 10 / 1000 unselected elements"
          [ "$((2 * (cf1000 - cf10)))" -gt 990 ] \
            || die close-select-cost "could not measure: the forcing control does not grow with the unselected body ($cf10 / $cf1000)"
          [ "$((cs1000 - cs10))" -le 0 ] \
            || die close-select-cost "close forces an unselected arm's body: $cs10 / $cs1000 thunks at 10 / 1000 elements"

          # 0/0 is a false pass: the runner must have executed every evaluation above.
          [ "$ran" = "24" ] || die runner "expected 24 evaluations, ran $ran"
          echo "tests-process: 5 cells, every exit read unpiped, every count read" > $out
        ''
        + ''
          cat "$out"
        ''
      );
    };
}
