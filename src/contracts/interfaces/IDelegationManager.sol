// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.10;
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "./IStrategyManager.sol";

interface IDelegationManager {
    function increaseDelegatedShares(
        address staker,
        IStrategyBase strategy,
        uint256 shares
    ) external;
}
