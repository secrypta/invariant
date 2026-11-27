// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @dev Minimal rebasing token (Origin OUSD/OETH-style credits model). Our own contract, not from any third-party repo.
/// Rebasing accounts hold credits; balanceOf = creditBalance*PREC/rebasingCreditsPerToken. A rebase moves
/// rebasingCreditsPerToken so balances scale. Opted-out (non-rebasing) accounts hold a fixed balance.
/// totalSupply() is a VIEW derived from the credits (rebasing tokens + non-rebasing supply), so the balances
/// always sum to the supply by construction. `_backing` tracks assets actually received (mint + addYield) - the
/// real value the supply is backed by. PREC (1e27) is the internal credit precision.
///
/// THE WEAKNESS (NaiveRebasing): `changeSupply` is UNBOUNDED - it sets an arbitrary new total supply with NO
/// link to `_backing`, so a rebase can inflate the supply past the real backing -> sum(balanceOf) exceeds the
/// assets held -> insolvency for honest holders. The reference fix (SafeRebasing) differs by ONE line (a backing bound).
contract NaiveRebasing {
    string public name = "Naive Rebasing";
    string public symbol = "rNAIVE";
    uint8 public constant decimals = 18;

    uint256 internal constant PREC = 1e27; // internal credit precision (credits-per-token scale)

    uint256 internal _backing;                  // assets actually received (mint + addYield)
    uint256 internal _rcpt = PREC;              // rebasingCreditsPerToken (PREC-scaled); PREC => 1 credit == 1 token
    uint256 internal _totalCredits;             // sum of credits of rebasing accounts
    uint256 internal _nonRebasingSupply;        // sum of fixed balances of opted-out accounts

    mapping(address => uint256) internal _creditBalances; // rebasing accounts
    mapping(address => uint256) internal _fixedBalances;  // opted-out accounts
    mapping(address => bool) public isNonRebasing;

    /// Rebasing supply in tokens, derived from credits at the current rate.
    function _rebasingTokens() internal view returns (uint256) {
        return _totalCredits * PREC / _rcpt;
    }

    /// Supply is DERIVED (rebasing tokens + non-rebasing supply), never stored - balances sum to it by construction.
    function totalSupply() public view returns (uint256) {
        return _rebasingTokens() + _nonRebasingSupply;
    }

    function balanceOf(address a) public view returns (uint256) {
        if (isNonRebasing[a]) return _fixedBalances[a];
        return _creditBalances[a] * PREC / _rcpt;
    }

    function creditsBalanceOf(address a) external view returns (uint256) {
        return _creditBalances[a];
    }

    function rebasingCreditsPerToken() external view returns (uint256) {
        return _rcpt;
    }

    function nonRebasingSupply() public view returns (uint256) {
        return _nonRebasingSupply;
    }

    function backing() external view returns (uint256) {
        return _backing;
    }

    /// Mint brings real backing (amt) and credits the recipient. Supply grows via the credits (derived view).
    function mint(address a, uint256 amt) external {
        _backing += amt;
        _add(a, amt);
    }

    /// Real yield in: grows backing only. Distribution to holders happens via a later changeSupply.
    function addYield(uint256 delta) external {
        _backing += delta;
    }

    function transfer(address to, uint256 amt) external returns (bool) {
        _transfer(msg.sender, to, amt);
        return true;
    }

    function _transfer(address from, address to, uint256 amt) internal {
        require(balanceOf(from) >= amt, "balance");
        _sub(from, amt);
        _add(to, amt);
    }

    function _sub(address a, uint256 amt) internal {
        if (isNonRebasing[a]) {
            _fixedBalances[a] -= amt;
            _nonRebasingSupply -= amt;
        } else {
            uint256 credits = amt * _rcpt / PREC;
            _creditBalances[a] -= credits;
            _totalCredits -= credits;
        }
    }

    function _add(address a, uint256 amt) internal {
        if (isNonRebasing[a]) {
            _fixedBalances[a] += amt;
            _nonRebasingSupply += amt;
        } else {
            uint256 credits = amt * _rcpt / PREC;
            _creditBalances[a] += credits;
            _totalCredits += credits;
        }
    }

    /// Opt out of rebasing: freeze the current balance as a fixed (non-rebasing) balance.
    function rebaseOptOut() external {
        if (isNonRebasing[msg.sender]) return;
        uint256 bal = balanceOf(msg.sender);
        uint256 credits = _creditBalances[msg.sender];
        _creditBalances[msg.sender] = 0;
        _totalCredits -= credits;
        _fixedBalances[msg.sender] = bal;
        _nonRebasingSupply += bal;
        isNonRebasing[msg.sender] = true;
    }

    /// Opt back in: convert the fixed balance back to credits at the current rate.
    function rebaseOptIn() external {
        if (!isNonRebasing[msg.sender]) return;
        uint256 bal = _fixedBalances[msg.sender];
        _fixedBalances[msg.sender] = 0;
        _nonRebasingSupply -= bal;
        uint256 credits = bal * _rcpt / PREC;
        _creditBalances[msg.sender] += credits;
        _totalCredits += credits;
        isNonRebasing[msg.sender] = false;
    }

    /// Rebase: set a new total supply by re-deriving rebasingCreditsPerToken for the rebasing portion.
    /// NaiveRebasing: UNBOUNDED - newTotalSupply is arbitrary, not tied to `_backing` (the weakness).
    function changeSupply(uint256 newTotalSupply) external {
        require(newTotalSupply >= _nonRebasingSupply, "below non-rebasing");
        uint256 rebasingTarget = newTotalSupply - _nonRebasingSupply;
        if (_totalCredits > 0 && rebasingTarget > 0) {
            _rcpt = _totalCredits * PREC / rebasingTarget;
        }
    }
}
