# Contributing to SwiftMapper

Thanks for considering a contribution. SwiftMapper stays useful by staying
small and deliberate — please read this before opening a PR.

## Before writing code

SwiftMapper's README lists explicit **non-goals** (no runtime combinator
layer, no validation/error-accumulation framework). Any change that grows
the library's surface area — new macro behavior, new diagnostics, new
public API — should start as a short written plan (in the PR description,
or a tracking issue), not straight to code, so scope and tradeoffs can be
discussed before it's written.

For larger or riskier changes, write the design up as a short spec first —
before an implementation plan — when the design itself needs review before
any code is written.

For a small, self-contained fix (a typo, a missing test, a diagnostic
wording tweak), a plan isn't necessary — just open a PR.

## Making a change

1. Write up a short plan (or spec, for larger changes) in the PR description
   or a tracking issue if the change adds capability rather than just fixing
   something existing.
2. State non-goals explicitly. "Everything the code could plausibly do" is
   not scope — write down what you're deliberately *not* doing and why.
3. Add tests before/alongside the change:
   - `MapperMacroExpansionTests.swift` asserts the exact generated code and
     diagnostics.
   - `MapperIntegrationTests.swift` and `RuleTests.swift` compile real types
     and check runtime behavior.
   - `DocExamples.swift` holds the README/GUIDE examples; keep it compiling.
4. Update `README.md` for anything user-facing (new capability, new
   diagnostic, changed requirement).
5. Run the full check locally before opening a PR:

   ```sh
   swift build
   swift test
   ```

## Code conventions

- Name rules after what they produce (`DistanceLabelRule`), not how
  (`MeasurementFormattingRule`).
- Inside a field closure or `body`, branch with `if`/`switch` when the
  branches are genuinely different mappings; `??` is for defaults.
- Context/dependency parameters a mapping needs (e.g. a locale, a feature
  flag) should be threaded explicitly as parameters to the mapping function,
  not looked up ambiently/globally.

## Opening a PR

- One focused change per PR. If a plan covers several workstreams, prefer
  one PR per workstream over one large PR, unless the workstreams are only
  meaningful together.
- Do not merge your own PR without review, even if CI is green.
