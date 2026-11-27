# RESULT - poc-rebasing (rebasing token, unbacked-rebase insolvency)

invariant-gen public example #3 (type `rebasing`, after `poc-erc4626` and `poc-ctoken`). A Foundry
invariant-fuzzing implementation of [`catalog/rebasing.md`](../catalog/rebasing.md) against two
purpose-built toy targets that differ by a single line. The harness (`test/` + `src/IRebasing.sol`) is
the verbatim generator output of `invgen` (render of `templates/rebasing/`); the two toys (`src/NaiveRebasing.sol`,
`src/SafeRebasing.sol`) are our own contracts.

## Verdict (both-run)
| target | gate `invariant_RB1_solvency` | controls RB2/RB3/RB4 | reach | code |
|--------|------------------------------------|----------------------|-------|------|
| **NaiveRebasing** (unbounded `changeSupply`) | **FAIL** (redeemable claims 5.6e21 > backing 3.0e21 + SLACK) | PASS | non-vacuous (16384 calls) | **BUG-REOPENED** |
| **SafeRebasing** (backing-bounded `changeSupply`) | **PASS** | PASS | non-vacuous (16384 calls) | **CORRECT-SILENCE** |

Campaign: Foundry invariant, **256 runs / depth 64**, seed `0x4136`, inside a sandboxed Docker container.
The harness is identical for both targets; the verdict comes from the invariant body (answer-agnostic).

## Mechanism (why a linear share-price gate misses this)
A rebasing token accrues value as GROWING BALANCES, not a rising share price: `balanceOf(a) =
creditBalance(a) * PREC / rebasingCreditsPerToken`, and a rebase moves `rebasingCreditsPerToken`. There is
no `convertToShares` / `previewRedeem` / `asset()`, so the ERC-4626 profit gate is inapplicable. The
money-safety question is instead: **a rebase must not mint value the protocol is not actually backing.**

- `NaiveRebasing.changeSupply(newTotalSupply)` is UNBOUNDED -> it can set the supply above the real
  `backing` (assets actually received via mint + addYield) -> `sum(balanceOf) > backing` -> holders cannot
  all redeem -> insolvency. Gate RB1 (`sum(balanceOf over holders) <= backing + SLACK`) catches this.
- `SafeRebasing` differs by ONE line: `require(newTotalSupply <= _backing)` in `changeSupply`. The rebase can
  only distribute value actually received -> RB1 holds. The single-line body diff is the discriminator.

RB1 measures the SUM OF REDEEMABLE BALANCES against an INDEPENDENT backing ghost (mint + addYield), never the
token's internal fields -> answer-agnostic. Summing balances (not totalSupply) also catches per-account balance
inflation via credits-mispricing (totalSupply can look correct while balances lie - the Sperax USDs class). Controls hold on both legs: RB2 (balances sum to
supply), RB3 (opt-out balances unchanged by a rebase), RB4 (rate stays positive).

## Reproduce
```
cd poc-rebasing
# default = NaiveRebasing (gate FAIL); same project, both toys are present
docker run --rm --entrypoint bash -v "$PWD":/work -w /work invgen-tools:1 \
  -lc '[ -d lib/forge-std ] || git clone --depth 1 https://github.com/foundry-rs/forge-std lib/forge-std; \
       forge test --mc NaiveRebasingInvariant; forge test --mc SafeRebasingInvariant'
```
Expected: `NaiveRebasingInvariant` suite FAILED (RB1 fails, RB2/RB3/RB4 pass); `SafeRebasingInvariant` suite ok.

## Honest boundaries
- `backing` is what the harness actually drove in; whether a real vault's reported backing equals its
  on-chain/strategy assets (oracle/strategy mispricing) is off-chain, outside the invariant.
- The gate catches the economic effect (unbacked supply), not the access control on `changeSupply`; a pure
  auth bug with no accounting effect is a separate class.
- Reentrancy / callback ordering (the historical OUSD incident vector) is a separate class, not modeled here.
- Rebase targets are fuzzed in a realistic band `[backing/2 .. backing*2]`; pathological near-zero targets
  only exercise the credits model's arithmetic extremes, not the money-safety class under test.
- Compile-fit != semantic-fit; a green SafeRebasing is credible only because reach is non-vacuous.
