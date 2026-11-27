# RESULT - poc-rebasing-real (Sperax USDs, rebasing RB1-class) - TIER-2 real-fit

Real-fit of the `rebasing` catalog type (3rd open example candidate) against a real rebasing token, Sperax USDs.
TIER-2: FIX leg = real 2024 USDs verbatim (MIT, Sourcify-verified); VULN leg = an honest reconstruction of the
documented Feb-2023 credits-mispricing incident on the same source (no verified v1 impl was keyless-fetchable).
See PROVENANCE.md for addresses, shas, and the exact one-site reconstruction.

## Verdict (both-run)
| leg | gate `invariant_RB1_solvency` (claims <= backing) | RB2 conservation | RB4 rate>0 | reach | code |
|-----|---------------------------------------------------|------------------|-----------|-------|------|
| **VULN** (reconstruction) | **FAIL** (claims 1.0e30 > backing 3.0e21 + SLACK) | **FAIL** (corroborates) | PASS | non-vacuous (4608 calls) | **BUG-REOPENED** |
| **FIX** (real 2024 USDs, verbatim) | **PASS** | **PASS** | PASS | non-vacuous (4608 calls) | **CORRECT-SILENCE** |

Campaign: Foundry invariant, 96 runs / depth 48, seed `0x4136`, in a sandboxed Docker container. Same harness
on both legs; the verdict is decided by the invariant body (answer-agnostic). solc 0.8.19.

## Mechanism
USDs is a credits-model rebasing token: `balanceOf = creditBalance / creditsPerToken` (scaled), `totalSupply()`
is a STORED variable. The documented Feb-2023 bug set the fixed `nonRebasingCreditsPerToken = 1` on an account
BEFORE converting its scaled credits to a token balance, so `_balanceOf` returned the RAW scaled credits
(inflated by the rebasing ratio, ~1e9x here: 1000e18 -> ~1e30) instead of `credits / rebasingCreditsPerToken`.
The inflated value is stored, so the opted-out balance stays inflated while `totalSupply()` stays correct.

- A `totalSupply()`-only gate would MISS this (totalSupply is untouched). The CLAIMS gate RB1
  (`sum of balanceOf over holders <= real backing`) catches it: the inflated balance pushes the sum of
  redeemable claims to ~1e30, far past the real backing (3.0e21 = what the vault actually minted in).
- RB2 (conservation, `sum balanceOf == totalSupply`) also fails on VULN (balances no longer sum to supply),
  corroborating. On FIX both hold; RB4 (rate positivity) holds on both.
- Discriminator action: an actor with rebasing credits calls `rebaseOptOut()` -> `_rebaseOptOut` -> on VULN the
  balance inflates. backing is an INDEPENDENT harness ghost (what the vault minted), never a token field -> answer-agnostic.

## Reproduce
```
cd poc-rebasing-real
# default profile = VULN (reconstruction); FOUNDRY_PROFILE=fix = FIX (real 2024 USDs)
docker run --rm --entrypoint bash -v "$PWD":/work -w /work invgen-tools:1 \
  -lc '[ -d lib/forge-std ] || git clone --depth 1 https://github.com/foundry-rs/forge-std lib/forge-std; \
       forge test --mc USDsRebasingInvariant; FOUNDRY_PROFILE=fix forge test --mc USDsRebasingInvariant'
```
Expected: VULN suite FAILED (RB1 + RB2 fail), FIX suite ok.

## Boundaries / honesty
- TIER-2: FIX = real verbatim 2024 USDs (MIT); VULN = reconstruction of the documented Feb-2023 incident on top
  of it (minimal one-site diff in `_rebaseOptOut`). Not the verbatim v1 vulnerable impl (not verified keyless).
- DRIVE-MODE harness: a hand-fit harness (deploy impl directly + initialize(vault=harness) + onlyVault mint +
  EOA opt-out) over the real USDs ABI, using the generator's claims-gate (RB1); NOT a full one-command `scan`.
- The impl's constructor calls `_disableInitializers()`; the harness resets the OZ Initializable slot (deploy
  plumbing only, does not touch the accounting/bug path) to initialize the impl without a proxy.
- proxy storage-layout / governance / strategy-oracle backing / reentrancy are out of scope.
- Compile-fit != semantic-fit; the FIX green is credible only because reach is non-vacuous (opt-outs executed).
