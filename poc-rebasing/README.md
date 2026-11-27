# poc-rebasing - rebasing token invariant catalog harness (unbacked-rebase insolvency)

A Foundry invariant-fuzzing implementation of [`catalog/rebasing.md`](../catalog/rebasing.md), run against
two purpose-built toy rebasing tokens (Origin OUSD/OETH-style credits model) that differ by a single line.
This is the project's third open end-to-end example (after [`poc-erc4626`](../poc-erc4626) and
[`poc-ctoken`](../poc-ctoken)).

The harness in `test/` and `src/IRebasing.sol` were produced by the generator (`invgen`, render of
`templates/rebasing/`), verbatim. The two targets are our own contracts:
- `src/NaiveRebasing.sol` - `changeSupply` is UNBOUNDED (a rebase can inflate the supply past the real
  backing -> insolvency). The vulnerable side.
- `src/SafeRebasing.sol` - byte-for-byte identical except one line: `require(newTotalSupply <= _backing)`.
  The reference fix.

The gate `invariant_RB1_solventRebase` (`totalSupply() <= backing + SLACK`) is the discriminator: it FAILs
on `NaiveRebasing` and HOLDs on `SafeRebasing`. Controls RB2/RB3/RB4 hold on both. Why a linear ERC-4626
share-price gate does not apply, and the full invariant model, are in the catalog.

## How to run
```
# both targets live in one project; run each invariant suite
docker run --rm --entrypoint bash -v "$PWD":/work -w /work invgen-tools:1 \
  -lc '[ -d lib/forge-std ] || git clone --depth 1 https://github.com/foundry-rs/forge-std lib/forge-std; \
       forge test --mc NaiveRebasingInvariant; forge test --mc SafeRebasingInvariant'
```
Expected: `NaiveRebasingInvariant` FAILED (RB1), `SafeRebasingInvariant` ok. See [`RESULT.md`](./RESULT.md).
