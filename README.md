# apicompat-ref-kind-overloads-repro

Package validation (ApiCompat) does not report a removed overload when another overload differs from it only by parameter ref kind (`M(int)` and `M(in int)`, or `M(ref int)`). The removed overload breaks compiled callers with `MissingMethodException`.

CI: (run link added after the first run)
Upstream issue: (to be filed)

## Reproduce

```bash
./run.sh   # needs .NET SDK 11.0.100 (global.json), no workload
```

Exit code 0 means every bug leg shows the bug and every control is clean. Results: `results/summary.md`, logs: `logs/`.

## Observed vs expected

`TwinLib` 1.0.0 has `Twin(int)`, `Twin(in int)`, `Pair(int)`, `Pair(ref int)` and `Unique(int)`. Each 2.0.0 variant is packed with `EnablePackageValidation=true` and the 1.0.0 package as baseline.

| Change in 2.0.0 | Observed | Expected |
|---|---|---|
| remove `Twin(int)` | exit 0, no diagnostic | CP0002 |
| remove `Twin(in int)` | exit 0, no diagnostic | CP0002 |
| remove `Pair(int)`, keep `Pair(ref int)` | exit 0, no diagnostic | CP0002 |
| remove `Twin(int)`, strict mode | exit 0, no diagnostic | CP0002 |
| rename `Twin(int)` parameter (CP0017 rule on) | exit 0, no diagnostic | CP0017 |
| consumer built against 1.0.0, run against "remove `Twin(int)`" | `MissingMethodException: Method not found: 'System.String TwinLib.Twins.Twin(Int32)'` | n/a |

## Legs

- Bug legs (must show the bug): the five rows above, plus the runtime `MissingMethodException`.
- Control legs (must be clean):
  - removing `Unique(int)`, which has no twin, gives CP0002;
  - renaming `Unique`'s parameter gives CP0017;
  - an unchanged 2.0.0 passes;
  - the consumer runs against 1.0.0.
- No fix leg: the cause is inside ApiCompat, and user code can only avoid ref-kind-only overloads or diff the APIs with another tool.
- Each bug leg also dumps the `Twins` surface of the packed 2.0.0 DLL (`logs/surface-*.txt`) and fails unless the claimed member is in 1.0.0 and missing or renamed in 2.0.0, the twin that stays (for example `Twin(in int)`) is in both the 1.0.0 and 2.0.0 dumps, and the unzip and dump succeed, so a mistyped variant or a failed dump cannot pass. Each leg fails if its marker (`APICompat ran successfully...`, the CP code or the exception text) is missing. The workflow is green only when every leg passes, and the job summary lists expected against observed per leg.

## Versions

.NET SDK 11.0.100 (commit 297acf930f), target `net11.0`. The same code is on dotnet/sdk main and release/11.0.1xx.

## Root cause

- `SymbolExtensions.cs:31-32` drops ref/out from the mapper key on purpose (dotnet/sdk#17304).
- `TypeMapper.cs:118-148` buckets `M(int)` and `M(in int)` into one `MemberMapper`.
- `ElementMapper.cs:50-53` runs `Left = element;`, which silently overwrites the first baseline twin. No rule ever sees it.

Related: dotnet/sdk#23907 (in-place modifier change). Its planned rule would not see this, because the dropped member is never mapped.

## Recommended fix

- Keep `RefKind` in the mapper key when a side has two members that collide on the ref-less key (or always keep it and build the #23907 rule).
- Make `ElementMapper.AddElement` never overwrite an existing `Left` or `Right[i]` with a different symbol.
- Add `MembersMustExist` and `CannotChangeParameterName` tests with a twin.
