// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @dev Generic interface for a rebasing-token target (Origin OUSD/OETH credits model), satisfied by both the
/// Naive and Safe toy. Rebasing markers (creditsBalanceOf / rebasingCreditsPerToken / changeSupply / opt-in-out)
/// distinguish it from a linear ERC-4626 vault (no convertToShares / asset / previewRedeem).
interface IRebasing {
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function creditsBalanceOf(address account) external view returns (uint256);
    function rebasingCreditsPerToken() external view returns (uint256);
    function nonRebasingSupply() external view returns (uint256);
    function isNonRebasing(address account) external view returns (bool);
    function backing() external view returns (uint256);

    function mint(address to, uint256 amount) external;
    function addYield(uint256 delta) external;
    function transfer(address to, uint256 amount) external returns (bool);
    function rebaseOptOut() external;
    function rebaseOptIn() external;
    function changeSupply(uint256 newTotalSupply) external;
}
