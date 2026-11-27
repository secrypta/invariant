# Invariant catalog: rebasing token / vault (credits model)

Each invariant is stated as an **inequality over state**, checked by the body of an `invariant_*()`
hook, not by prose.

> **Validated** by the two-target toy both-run (`poc-rebasing/`, 256 runs / depth 64, seed `0x4136`):
> `NaiveRebasing` -> RB1 FAIL (redeemable claims 5.6e21 > backing 3.0e21), RB2/RB3/RB4 PASS, non-vacuous
> (16384 calls); `SafeRebasing` -> all four PASS, non-vacuous. See `poc-rebasing/RESULT.md`.

## Why rebasing needs its own type (a linear share-price gate does not apply)
A rebasing token (Origin OUSD/OETH class) is ERC20-shaped (`balanceOf`/`totalSupply`/`transfer`) but
value does NOT accrue as a rising share price - it accrues as **growing balances**. Internally each
account holds *credits*; `balanceOf(a) = creditBalance(a) · 1e18 / creditsPerToken`, and a rebase
moves `creditsPerToken` so that balances scale. There is no `convertToShares`/`previewRedeem`/`asset()`
and no monotone exchange rate, so the ERC-4626 gate (I2: `assetsOut + previewRedeem ≤ assetsIn`) is
inapplicable/vacuous - `detect` must not classify these as linear 4626. The money-safety question is
different: **a rebase must not mint value the protocol is not actually backing.**

## Two-target rule (false-positive control)
Every invariant runs against TWO purpose-built toy rebasing tokens (our own contracts):

- **(a) `NaiveRebasing`** - credits model with an **unbounded** `changeSupply(newTotalSupply)`: anyone
  (or the vault) can set an arbitrary new total, re-scaling `creditsPerToken`, with NO link to assets
  actually received. ← the weakness: a rebase can inflate `totalSupply` past the real backing, so the
  sum of redeemable balances exceeds the assets held → insolvency for honest holders.
- **(b) `SafeRebasing`** - the same contract byte-for-byte except the rebase is **backing-bounded**:
  the only way to grow supply is `addYield(delta)` / a `changeSupply` guarded by
  `newTotalSupply ≤ backing` (yield must be a real asset delta already received). **Reference fix.**
  - ⚠️ The ONLY body difference is the rebase bound. The diff is the proof of answer-agnosticism.

**Role semantics** (as in erc4626/ctoken):
- `D` (discriminator-gate) - FAIL on Naive, HOLD on Safe (the fix criterion).
- `C` (control) - holds on BOTH; a failure = a real accounting bug or a bad formulation.

## Summary table
| ID | Role | Invariant (inequality) | Catches | Naive | Safe |
|----|------|------------------------|---------|-------|------|
| **RB1** | **D (gate)** | `Σ balanceOf(holders) ≤ backing + SLACK` - backing = ghost of assets actually brought in (mints + real yield) | redeemable claims exceed backing (supply- OR balance-inflation) → insolvency | **FAIL** | **PASS** |
| RB2 | C | `Σ_a balanceOf(a) == totalSupply()` (± eps per-account truncation) | credits ↔ creditsPerToken desync / broken rebase accounting | PASS | PASS |
| RB3 | C | a **non-rebasing (opted-out)** account's `balanceOf` is unchanged across a rebase | opt-out accounting leak | PASS | PASS |
| RB4 | C | `rebasingCreditsPerToken() > 0` (balanceOf never divides by zero / underflows the credits model) | credits-per-token blow-up / div-by-zero | PASS | PASS |

---

## RB1 - solvency: redeemable claims <= real backing (gate) `[D - the sole discriminator]`
**Statement.** At any point `Σ_h balanceOf(h) ≤ backing + SLACK`, where `backing` is a ghost tracking the
assets actually received by the token: incremented in `mint(a, amt)` (real deposit) and in
`addYield(delta)` (real yield in), and NEVER by a bare `changeSupply`. `SLACK` absorbs credit-rounding dust.

**Why it matters.** In the credits model `creditsPerToken` is re-derived on every rebase so balances
sum to the new total. If a rebase can set `totalSupply` to an arbitrary value unlinked to assets, the
collective redeemable amount (`Σ balanceOf`) exceeds the backing - holders cannot all redeem 1:1. The
gate measures that claim directly (`Σ balanceOf` vs backing), analogous to the ERC-4626 I2 / cToken CT1
profit gate but on redeemable claims vs real backing rather than a share price. Measuring the SUM OF
BALANCES (not `totalSupply`) is deliberate: it also catches per-account balance inflation via
credits-mispricing (e.g. a migration that misprices `creditsPerToken` so `balanceOf` returns raw credits),
where `totalSupply` can stay correct while individual balances inflate past the backing.

**How to encode (Foundry).** Ghost `uint256 backing` in the Handler (+= on mint and addYield). Actions:
`mintAct`, `addYieldAct` (both bump backing), `rebaseAct` (fuzzer picks a target supply - on Naive this
calls unbounded `changeSupply`; on Safe it is bounded), `transferAct`, `optOutAct`/`optInAct`.
`invariant_RB1(): assertLe(sum(balanceOf over holders), handler.backing() + SLACK);`  // claims <= backing

**Expectation.** Naive: a `rebaseAct` to a supply above backing → `Σ balanceOf > backing` → **FAIL**.
Safe: rebase bounded to backing → **HOLD**.

**Answer-agnostic.** `backing` is tracked independently from real inflows the harness drives; the gate
never reads the token's own "is this backed" logic. Identical harness on both targets; the body decides.

## RB2 - conservation: balances sum to supply `[C]`
`Σ_{a∈holders} balanceOf(a) == totalSupply()` within a per-account rounding eps (credit truncation).
An accounting identity the contract must maintain across rebase/transfer/opt-out. Holds on both;
a failure = credits/creditsPerToken desync. This is a control, NOT the gate (both vuln and fix keep it -
the vuln's flaw is that `totalSupply` is unbacked, not that the identity breaks).

## RB3 - opt-out invariance `[C]`
An account that has opted out of rebasing (`rebaseOptOut`) keeps a fixed balance: its `balanceOf` is
unchanged by a subsequent rebase. Holds on both; catches non-rebasing-accounting leaks.

## RB4 - rate positivity / no div-by-zero `[C]`
`rebasingCreditsPerToken()` stays `> 0`, so `balanceOf` never divides by zero / underflows the credits
model (the high 1e27 credit precision keeps the per-token rate well away from zero across rebases). Holds on both.

---

## Boundaries (what this type does NOT catch)
- **Backing correctness vs the real world.** `backing` is the assets the harness actually drove in; whether
  a real vault's *reported* backing equals its on-chain/strategy assets (oracle/strategy mispricing) is an
  off-chain/oracle concern, outside the invariant.
- **Access control on the rebase.** The gate catches the ECONOMIC effect (unbacked supply), not "who may
  call `changeSupply`". A missing `onlyVault` modifier shows up only via its effect; pure auth bugs with no
  accounting effect are a separate class.
- **Reentrancy / callback ordering** (the historical OUSD incident vector) - a separate class; not modeled here.
- **Rounding dust** in `credits`/`creditsPerToken` - absorbed by `SLACK`/eps, not a finding.
- **Multi-asset / per-strategy yield** - abstracted to a single `backing` delta.

## DETECT - rebasing ABI profile (answer-agnostic, NOT by name)
Rebasing markers (indicative): `rebaseOptIn()` / `rebaseOptOut()`, `creditsBalanceOf(address)`,
`rebasingCreditsPerToken()` / `rebasingCredits()`, `changeSupply(uint256)`, `nonRebasingSupply()`, plus the
ERC20 surface (`balanceOf`/`totalSupply`/`transfer`). **Discriminator from linear ERC-4626:** presence of
credits/`changeSupply`/opt-in-out AND absence of `convertToShares`/`convertToAssets`/`asset()`/`previewRedeem`.
ABI-shape-based, independent of the contract name.

## Toy and harness (poc-rebasing/)
- `NaiveRebasing` / `SafeRebasing` (our own, `src/`): credits model, `_creditBalances` + `_rcpt`
  (`rebasingCreditsPerToken`, 1e27-scaled), `totalSupply()` DERIVED from credits (`_rebasingTokens` +
  `nonRebasingSupply`), opt-out fixed balances, `_backing` (mint + addYield). `changeSupply` -- Naive:
  unbounded; Safe: `require(newTotalSupply <= _backing)` (the single-line body diff).
- Harness (generated, `test/`): Handler actions `mintAct` / `addYieldAct` (bump the `backing` ghost) /
  `rebaseAct` (realistic band `[backing/2 .. backing*2]`, spanning backed and unbacked) / `transferAct` /
  `optOutAct` / `optInAct`. InvariantBase holds RB1 (gate) + RB2-RB4 (controls).
- Validated (`poc-rebasing/`, 256 x 64, seed `0x4136`): Naive -> RB1 FAIL / RB2-RB4 PASS (non-vacuous,
  16384 calls); Safe -> all four PASS (non-vacuous). The harness is verbatim generator output (`invgen`
  render of `templates/rebasing/`).
