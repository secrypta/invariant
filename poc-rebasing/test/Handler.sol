// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IRebasing} from "../src/IRebasing.sol";

/// @title Handler - the fuzzer "steering wheel" for a rebasing token (Handler/Actors pattern).
/// Actions: mint / addYield (bring real backing), rebase (changeSupply), transfer, opt-out / opt-in.
///
/// BACKING GHOST (RB1): `backing` tracks assets actually brought in by the harness (mint + addYield) - the real
/// value the supply may be backed by. It is tracked INDEPENDENTLY of the token's own fields, so the gate
/// `totalSupply ≤ backing` never peeks at the target's internal accounting (answer-agnostic).
contract Handler is Test {
    IRebasing public target;
    address[] public actors;

    // --- ghost ---
    uint256 public backing;            // RB1: assets actually brought in (mint + addYield)
    bool public optOutDrift;           // RB3: an opted-out balance changed across a rebase
    uint256 public rebaseAttempts;     // reach: changeSupply calls attempted
    uint256 public rebaseApplied;      // reach: changeSupply calls that took effect (non-vacuous)

    mapping(address => uint256) internal frozenOptOut; // balance snapshot at opt-out (RB3)

    uint256 internal constant CAP = 1e24;

    constructor(IRebasing t, address[] memory a) {
        target = t;
        actors = a;
    }

    function actorsLength() external view returns (uint256) {
        return actors.length;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[bound(seed, 0, actors.length - 1)];
    }

    /// Seed: a first mint to every actor so backing>0 and both rebasing credits exist. Called ONCE in setUp,
    /// EXCLUDED from the fuzz selectors (one-time precondition, not repeatable).
    function seed() external {
        for (uint256 i; i < actors.length; ++i) {
            target.mint(actors[i], 1_000e18);
            backing += 1_000e18;
        }
    }

    // ---- actions (fuzz selectors) ----

    function mintAct(uint256 aSeed, uint256 amt) public {
        amt = bound(amt, 1, CAP);
        address a = _actor(aSeed);
        target.mint(a, amt);
        backing += amt;
    }

    function addYieldAct(uint256 amt) public {
        amt = bound(amt, 1, CAP);
        target.addYield(amt);
        backing += amt; // real yield received → part of backing
    }

    function transferAct(uint256 aSeed, uint256 bSeed, uint256 amt) public {
        address from = _actor(aSeed);
        address to = _actor(bSeed);
        uint256 bal = target.balanceOf(from);
        if (bal == 0) return;
        amt = bound(amt, 1, bal);
        vm.prank(from);
        try target.transfer(to, amt) {} catch {}
    }

    function optOutAct(uint256 aSeed) public {
        address a = _actor(aSeed);
        vm.prank(a);
        try target.rebaseOptOut() {} catch { return; }
        frozenOptOut[a] = target.balanceOf(a); // snapshot the frozen balance for RB3
    }

    function optInAct(uint256 aSeed) public {
        address a = _actor(aSeed);
        vm.prank(a);
        try target.rebaseOptIn() {} catch {}
    }

    /// Rebase: the fuzzer picks a target supply spanning BACKED (≤ backing) and UNBACKED (> backing). On the
    /// Safe target an unbacked rebase reverts (caught, no-op); on the Naive target it applies → RB1 fails.
    function rebaseAct(uint256 seed) public {
        // Realistic rebase band [backing/2 .. backing*2]: spans BACKED (<= backing, holds on Safe) and UNBACKED
        // (> backing, the Naive weakness). Bounded away from a near-zero target, which would only exercise the
        // credits model's arithmetic extremes (rcpt blow-up / overflow), not the money-safety class under test.
        uint256 nreb = target.nonRebasingSupply();
        uint256 lo = backing / 2;
        if (lo < nreb) lo = nreb;
        uint256 hi = backing * 2 + 1; // unbacked upper half drives the RB1 gate
        if (hi <= lo) hi = lo + 1;
        uint256 newTotal = bound(seed, lo, hi);

        // RB3 snapshot: opted-out balances before the rebase
        uint256 n = actors.length;
        uint256[] memory beforeBal = new uint256[](n);
        for (uint256 i; i < n; ++i) {
            if (target.isNonRebasing(actors[i])) beforeBal[i] = target.balanceOf(actors[i]);
        }

        rebaseAttempts++;
        uint256 tsBefore = target.totalSupply();
        try target.changeSupply(newTotal) {
            if (target.totalSupply() != tsBefore) rebaseApplied++;
        } catch {
            return;
        }

        // RB3: an opted-out (non-rebasing) balance must be unchanged by a rebase
        for (uint256 i; i < n; ++i) {
            if (target.isNonRebasing(actors[i]) && target.balanceOf(actors[i]) != beforeBal[i]) {
                optOutDrift = true;
            }
        }
    }
}
