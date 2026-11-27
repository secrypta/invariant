# poc-rebasing-real - rebasing real-fit (TIER-2): Sperax USDs

A real-fit of the `rebasing` catalog type ([`catalog/rebasing.md`](../catalog/rebasing.md)) against a real
rebasing token, Sperax USDs (a credits-model rebasing stablecoin on Arbitrum). The clean, self-contained toy
version of this example is [`poc-rebasing/`](../poc-rebasing); this directory is the real-target companion.

## TIER-2 - read this first (honest scope)
This example is **TIER-2**, weaker than the cToken example ([`poc-ctoken/`](../poc-ctoken), whose vulnerable
and fixed sides are both verbatim real source):

- **Fixed side: real, verbatim.** `vendor/fix/USDs.sol` is the real 2024 Sperax USDs implementation
  (Arbitrum `0x67b58013742ce6Bb0Cdc2EF3CE0A35c1d2F5f3c2`, Sourcify-verified, MIT, solc 0.8.19), vendored
  byte-for-byte.
- **Vulnerable side: a reconstruction, not real source.** No verified v1 vulnerable implementation was
  fetchable (not on Sourcify; the explorer source API is key-gated). `vendor/vuln/USDs.sol` is the fixed
  source with a **minimal, documented one-site reintroduction** of the documented Feb-2023 credits-mispricing
  bug (in `_rebaseOptOut`). It is our reconstruction, labelled as such.
- **Drive-mode harness.** `test/USDsRebasing.invariant.t.sol` is a hand-fit harness over the real USDs ABI
  (deploy the implementation directly + `initialize(name, symbol, vault)` with the harness as the vault,
  `onlyVault` mint, EOA opt-out), using the catalog's claims-solvency gate. It is not a full one-command scan.

See [`PROVENANCE.md`](./PROVENANCE.md) (addresses, shas, the exact reconstruction diff) and
[`RESULT.md`](./RESULT.md) (the both-run verdict, numbers, and boundaries).

## What it shows
The documented Sperax bug inflates account BALANCES via credits-mispricing while `totalSupply()` stays
correct, so a supply-only gate would miss it. The claims-solvency gate RB1 (sum of redeemable balances <= real
backing) catches it: on the reconstructed vulnerable side an opt-out inflates a balance ~1e9x and the sum of
claims blows past the real backing (RB1 FAIL); on the real fixed side the balance is preserved (RB1 PASS). Same
harness on both sides; the verdict is decided by the invariant body.

## How to run
```bash
cd poc-rebasing-real
# default profile = VULN (reconstruction); FOUNDRY_PROFILE=fix = FIX (real 2024 USDs)
docker run --rm --entrypoint bash -v "$PWD":/work -w /work invgen-tools:1 \
  -lc '[ -d lib/forge-std ] || git clone --depth 1 https://github.com/foundry-rs/forge-std lib/forge-std; \
       forge test --mc USDsRebasingInvariant; FOUNDRY_PROFILE=fix forge test --mc USDsRebasingInvariant'
```
Expected: VULN suite FAILED (RB1 + RB2 fail), FIX suite ok. Run third-party builds/fuzzing in a sandboxed container.
