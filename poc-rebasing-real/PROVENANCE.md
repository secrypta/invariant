# Provenance - poc-rebasing-real (Sperax USDs, rebasing RB1-class) - TIER-2

Real-fit of the `rebasing` catalog type against a real rebasing token. TIER-2: the FIX leg is real verbatim
source; the VULN leg is an honest reconstruction of the documented incident (no verified v1 source was
keyless-fetchable - Sourcify has no v1 impl, Etherscan is API-key-gated).

## FIX leg (real, verbatim)
- Source: Sperax USDs implementation on Arbitrum (chain 42161), proxy 0xD74f5255D557944cf7Dd0E45FF521520002D5748.
- Impl address: 0x67b58013742ce6Bb0Cdc2EF3CE0A35c1d2F5f3c2 (Sourcify-verified, verifiedAt 2024-08-08).
- Fetched via Sourcify v2 (keyless). License: MIT (SPDX preserved verbatim). Compiler: solc 0.8.19. Flattened,
  self-contained (OZ-upgradeable + StableMath + Helpers inlined).
- Vendored verbatim at vendor/fix/USDs.sol. sha256 e1ef85c8bd4f5e82843769789d844073a48192f0f98c405d7fa45790550e7933.
- NOTE: this is a later (2024) USDs version, not the exact immediate fix to the Feb-2023 incident (that impl is
  not verified on Sourcify and Etherscan is key-gated). TIER-2 for this reason.

## VULN leg (reconstruction, TIER-2)
- vendor/vuln/USDs.sol = vendor/fix/USDs.sol with a MINIMAL, documented reintroduction of the Feb-2023 bug.
- The ONLY logic change (diff): in `_rebaseOptOut`, the line `nonRebasingCreditsPerToken[_account] = 1;`
  is moved from LAST to FIRST (before the credit balance is converted to a token balance). As a result the
  inner `_balanceOf` sees `nonRebasingCreditsPerToken != 0` and returns the RAW scaled credits (inflated by the
  rebasing ratio) instead of `credits / rebasingCreditsPerToken`; the inflated value is then stored, so the
  migrated account balance stays inflated. This reproduces the documented "credits-mispricing -> inflated
  balances (~9.7B of 11B supply)" class. sha256 bd1e01016c5783ca268880fd98c4b8edef6c4022af144bea7b597cf76e1df06a.
- HONEST: VULN is a RECONSTRUCTION of the documented Sperax USDs Feb-2023 incident on top of the 2024 MIT source,
  not the verbatim v1 vulnerable impl. Marked TIER-2.

## Invariant / discriminator
Gate RB1 (claims solvency): sum of redeemable balances <= real backing (harness ghost). The bug inflates
BALANCES while `totalSupply()` (a stored var) stays correct, so a totalSupply-only gate would miss it - the
claims gate (sum of balanceOf) is what catches it. Discriminator action: an actor with rebasing credits opts
out -> `_rebaseOptOut` runs -> on VULN the balance inflates -> sum(balanceOf) > backing -> RB1 FAIL;
on FIX the balance is preserved -> RB1 holds.

## Boundaries
TIER-2 (fix=real verbatim / vuln=reconstruction). Drive-mode harness (generated skeleton + manual target-fit to
the real USDs ABI: initialize(name,symbol,vault), onlyVault mint/rebase, rebaseOptIn/Out, creditsBalanceOf
two-return). proxy storage-layout / governance / strategy-oracle backing / reentrancy are out of scope.
