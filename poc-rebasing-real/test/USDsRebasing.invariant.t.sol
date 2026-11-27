// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {USDs} from "target/USDs.sol";

/// @title Sperax USDs real-fit (TIER-2) - rebasing claims-solvency gate (catalog/rebasing.md RB1).
/// DRIVE-MODE: hand-fit harness over the real USDs ABI (initialize(name,symbol,vault), onlyVault mint,
/// EOA rebaseOptOut/In). FIX leg = real 2024 USDs verbatim (MIT); VULN leg = the same source with the
/// documented Feb-2023 credits-mispricing reconstructed in _rebaseOptOut (see PROVENANCE). The verdict is
/// decided by the invariant body: RB1 (sum of redeemable balances <= real backing) FAILs on VULN and HOLDs
/// on FIX. The bug inflates BALANCES while totalSupply() stays correct, so a totalSupply-only gate would miss
/// it - the claims gate (sum of balanceOf) is what catches it.
contract Handler is Test {
    USDs public usds;
    address[] public actors;
    uint256 public backing;        // RB1 ghost: assets actually minted in by the vault (independent of the token)
    uint256 public optOuts;        // reach: successful opt-outs (the discriminator action)

    uint256 internal constant CAP = 1e24;

    constructor(USDs u, address[] memory a) {
        usds = u;
        actors = a;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[bound(seed, 0, actors.length - 1)];
    }

    /// One-time seed: the vault (this Handler) mints a rebasing balance to every actor. Excluded from selectors.
    function seed() external {
        for (uint256 i; i < actors.length; ++i) {
            usds.mint(actors[i], 1_000e18); // Handler is the vault (initialize set vault = address(this))
            backing += 1_000e18;
        }
    }

    // ---- actions (fuzz selectors) ----

    function mintAct(uint256 aSeed, uint256 amt) public {
        amt = bound(amt, 1, CAP);
        usds.mint(_actor(aSeed), amt); // onlyVault: Handler is the vault
        backing += amt;
    }

    function optOutAct(uint256 aSeed) public {
        address a = _actor(aSeed);
        vm.prank(a);
        try usds.rebaseOptOut() { optOuts++; } catch {}
    }

    function optInAct(uint256 aSeed) public {
        address a = _actor(aSeed);
        vm.prank(a);
        try usds.rebaseOptIn() {} catch {}
    }

    function transferAct(uint256 aSeed, uint256 bSeed, uint256 amt) public {
        address from = _actor(aSeed);
        address to = _actor(bSeed);
        uint256 bal = usds.balanceOf(from);
        if (bal == 0) return;
        amt = bound(amt, 1, bal);
        vm.prank(from);
        try usds.transfer(to, amt) {} catch {}
    }
}

contract USDsRebasingInvariant is StdInvariant, Test {
    USDs internal usds;
    Handler internal handler;

    address internal constant A0 = address(0xA0);
    address internal constant A1 = address(0xA1);
    address internal constant A2 = address(0xA2);

    uint256 internal constant DEPTH = 64;
    uint256 internal constant SLACK = 4 * DEPTH; // proven rounding floor (catalog/erc4626.md)

    function setUp() public {
        usds = new USDs();
        // The impl constructor calls _disableInitializers(); reset the OZ Initializable slot (slot 0 holds the
        // packed _initialized/_initializing) so the impl can be initialized directly in this no-proxy drive-mode
        // harness. This is deploy plumbing only - it does not touch the token's accounting/bug path.
        vm.store(address(usds), bytes32(uint256(0)), bytes32(uint256(0)));

        address[] memory actors = new address[](3);
        actors[0] = A0;
        actors[1] = A1;
        actors[2] = A2;
        handler = new Handler(usds, actors);

        // Deploy the implementation directly and initialize it with vault = the Handler, so the Handler is the
        // authorized onlyVault caller (mint). No proxy: the changeSupply/mint/opt-out logic lives in the impl.
        usds.initialize("USDs", "USDs", address(handler));

        handler.seed();

        bytes4[] memory sel = new bytes4[](4);
        sel[0] = Handler.mintAct.selector;
        sel[1] = Handler.optOutAct.selector;
        sel[2] = Handler.optInAct.selector;
        sel[3] = Handler.transferAct.selector;
        targetSelector(StdInvariant.FuzzSelector({addr: address(handler), selectors: sel}));
        targetContract(address(handler));
    }

    function _sumBalances() internal view returns (uint256) {
        return usds.balanceOf(A0) + usds.balanceOf(A1) + usds.balanceOf(A2);
    }

    // ===== RB1 - solvency: redeemable claims <= real backing (GATE: FAIL@vuln / HOLD@fix) =====
    /// The sum of redeemable balances must not exceed the real backing (what the vault actually minted in).
    /// On VULN, an opt-out misprices credits and inflates the balance, so the sum blows past backing.
    function invariant_RB1_solvency() public view {
        assertLe(_sumBalances(), handler.backing() + SLACK, "RB1: redeemable claims exceed real backing");
    }

    // ===== RB2 - conservation: balances sum to supply (also breaks on this bug; corroborates) =====
    function invariant_RB2_conservation() public view {
        assertApproxEqAbs(_sumBalances(), usds.totalSupply(), 1e9, "RB2: balances do not sum to totalSupply");
    }

    // ===== RB4 - rate positivity (control, holds on both) =====
    function invariant_RB4_ratePositive() public view {
        assertGt(usds.rebasingCreditsPerToken(), 0, "RB4: rebasingCreditsPerToken dropped to zero");
    }
}
