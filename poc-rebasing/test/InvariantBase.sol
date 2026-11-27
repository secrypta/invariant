// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {IRebasing} from "../src/IRebasing.sol";
import {Handler} from "./Handler.sol";

/// @title InvariantBase - CROSS-TARGET invariants of the rebasing catalog (catalog/rebasing.md).
/// @notice The target provides the subclass via _deployTarget(). Invariants identical for BOTH targets:
///   RB1 (discriminator-gate - FAIL on Naive / HOLD on Safe = the fix criterion: a rebase must not mint value
///   past the real backing), RB2/RB3/RB4 (controls - HOLD on both). A linear share-price gate is inapplicable
///   here: value accrues as growing balances, not a rising share price.
abstract contract InvariantBase is Test {
    IRebasing internal target;
    Handler internal handler;

    address internal constant A0 = address(0xA0);
    address internal constant A1 = address(0xA1);
    address internal constant A2 = address(0xA2);

    // SLACK = 4·depth - a proven floor on rounding noise (see catalog/erc4626.md §"Why SLACK = 4·depth").
    uint256 internal constant DEPTH = 64;
    uint256 internal constant SLACK = 4 * DEPTH; // = 256 at depth=64

    function _deployTarget() internal virtual returns (IRebasing);

    function setUp() public {
        target = _deployTarget();

        address[] memory actors = new address[](3);
        actors[0] = A0;
        actors[1] = A1;
        actors[2] = A2;
        handler = new Handler(target, actors);

        bytes4[] memory sel = new bytes4[](6);
        sel[0] = Handler.mintAct.selector;
        sel[1] = Handler.addYieldAct.selector;
        sel[2] = Handler.rebaseAct.selector;
        sel[3] = Handler.transferAct.selector;
        sel[4] = Handler.optOutAct.selector;
        sel[5] = Handler.optInAct.selector;
        targetSelector(StdInvariant.FuzzSelector({addr: address(handler), selectors: sel}));
        targetContract(address(handler));

        // One-time precondition: seed a first mint to every actor (excluded from the fuzz selectors).
        handler.seed();
    }

    function _sumBalances() internal view returns (uint256 s) {
        s = target.balanceOf(A0) + target.balanceOf(A1) + target.balanceOf(A2);
    }

    // ===== RB1 - solvency: redeemable claims <= real backing (gate: FAIL on Naive / HOLD on Safe) =====
    /// The money-safety insolvency gate: the sum of redeemable balances (what holders can actually withdraw)
    /// must not exceed the real backing (Handler ghost of assets brought in: mint + addYield). This is the
    /// fundamental claim and it catches BOTH failure shapes: (a) direct supply inflation (an unbacked rebase
    /// pushes every balance up, so the sum exceeds backing) and (b) per-account balance inflation via
    /// credits-mispricing (e.g. a migration that misprices creditsPerToken so balanceOf returns raw credits),
    /// where totalSupply can look correct while the balances lie. Measured from balanceOf + the independent
    /// backing ghost, never from the target's internal fields (answer-agnostic).
    function invariant_RB1_solvency() public view {
        assertLe(_sumBalances(), handler.backing() + SLACK, "RB1: redeemable claims exceed real backing");
    }

    // ===== RB2 - conservation: balances sum to supply (control, HOLD on both) =====
    /// Σ balanceOf(holders) == totalSupply() within a credit-truncation eps. An accounting identity the token
    /// must keep across rebase/transfer/opt-out; a failure = credits/creditsPerToken desync. The eps is
    /// proportional (≈1e-12 of supply) + a small absolute floor: it absorbs per-account/credits-per-token
    /// flooring (negligible at the 1e27 credit precision) while still catching any gross over-issuance break.
    function invariant_RB2_conservation() public view {
        uint256 eps = target.totalSupply() / 1e12 + 1024;
        assertApproxEqAbs(_sumBalances(), target.totalSupply(), eps, "RB2: balances do not sum to totalSupply");
    }

    // ===== RB3 - opt-out invariance (control, HOLD on both) =====
    /// A non-rebasing (opted-out) account's balance is unchanged by a rebase (checked in Handler.rebaseAct).
    function invariant_RB3_optOutInvariance() public view {
        assertFalse(handler.optOutDrift(), "RB3: an opted-out balance changed across a rebase");
    }

    // ===== RB4 - rate positivity / no div-by-zero (control, HOLD on both) =====
    /// rebasingCreditsPerToken stays > 0, so balanceOf never divides by zero / underflows the credits model.
    function invariant_RB4_ratePositive() public view {
        assertGt(target.rebasingCreditsPerToken(), 0, "RB4: rebasingCreditsPerToken dropped to zero");
    }
}
