// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.10;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin-upgrades/contracts/proxy/utils/Initializable.sol";

import "@/access/Pausable.sol";

import "../interfaces/IStrategyBase.sol";
import "../../access/interfaces/IPauserRegistry.sol";

contract StrategyBase is Initializable, IStrategyBase, Pausable {
    using SafeERC20 for IERC20;

    uint8 internal constant PAUSED_DEPOSITS = 0;
    uint8 internal constant PAUSED_WITHDRAWALS = 1;

    uint256 internal constant SHARES_OFFSET = 1e3;

    uint256 internal constant BALANCE_OFFSET = 1e3;

    IERC20 public underlyingToken;

    uint256 public maxPerDeposit;

    uint256 public maxTotalDeposits;

    uint256 public totalShares;


    constructor(){
        _disableInitializers();
    }

    function initialize(
        IERC20 _underlyingToken,
        IPauserRegistry _pauserRegistry,
        uint256 _maxPerDeposit,
        uint256 _maxTotalDeposits
    ) public virtual initializer {
        _setDepositLimits(_maxPerDeposit, _maxTotalDeposits);
        _initializeStrategyBase(_underlyingToken, _pauserRegistry);
    }

    function _initializeStrategyBase(
        IERC20 _underlyingToken,
        IPauserRegistry _pauserRegistry
    ) internal onlyInitializing {
        underlyingToken = _underlyingToken;
        _initializePauser(_pauserRegistry, UNPAUSE_ALL);
    }

    function deposit(IERC20 token, uint256 amount) external returns (uint256) {
        _beforeDeposit(token, amount);

        uint256 priorTotalShares = totalShares;

        uint256 virtualShareAmount = priorTotalShares + SHARES_OFFSET;
        uint256 virtualTokenBalance = _tokenBalance() + BALANCE_OFFSET;

        uint256 virtualPriorTokenBalance = virtualTokenBalance - amount;
        newShares = (amount * virtualShareAmount) / virtualPriorTokenBalance;

        require(newShares != 0, "StrategyBase.deposit: newShares cannot be zero");
        totalShares = priorTotalShares + newShares;

        return newShares;
    }

    function withdraw(
        address recipient,
        IERC20 token,
        uint256 amountShares
    ) external virtual override onlyStrategyManager {
        _beforeWithdrawal(recipient, token, amountShares);

        uint256 priorTotalShares = totalShares;

        require(
            amountShares <= priorTotalShares,
            "StrategyBase.withdraw: amountShares must be less than or equal to totalShares"
        );

        uint256 virtualPriorTotalShares = priorTotalShares + SHARES_OFFSET;
        uint256 virtualTokenBalance = _tokenBalance() + BALANCE_OFFSET;

        uint256 amountToSend = (virtualTokenBalance * amountShares) / virtualPriorTotalShares;

        totalShares = priorTotalShares - amountShares;

        _afterWithdrawal(recipient, token, amountToSend);
    }

    function sharesToUnderlying(uint256 amountShares) external returns (uint256) {
        return sharesToUnderlyingView(amountShares);
    }

    function underlyingToShares(uint256 amountUnderlying) external returns (uint256){
        return underlyingToSharesView(amountUnderlying);
    }

    function userUnderlying(address user) external returns (uint256){
        return 0;
    }

    function shares(address user) external view returns (uint256){
        return 0;
    }

    function sharesToUnderlyingView(uint256 amountShares) external view returns (uint256){
        uint256 virtualTotalShares = totalShares + SHARES_OFFSET;
        uint256 virtualTokenBalance = _tokenBalance() + BALANCE_OFFSET;
        return (virtualTokenBalance * amountShares) / virtualTotalShares;
    }

    function underlyingToSharesView(uint256 amountUnderlying) external view returns (uint256){
        uint256 virtualTotalShares = totalShares + SHARES_OFFSET;
        uint256 virtualTokenBalance = _tokenBalance() + BALANCE_OFFSET;
        return (amountUnderlying * virtualTotalShares) / virtualTokenBalance;
    }

    function shares(address user) external view returns (uint256){
        return 0; // strategyManager 获取
    }

    function explanation() external pure virtual override returns (string memory) {
        return "Base Strategy implementation to inherit from for more complex implementations";
    }

    function getDepositLimits() external view returns (uint256, uint256) {
        return (maxPerDeposit,maxTotalDeposits);
    }

    function setDepositLimits(uint256 newMaxPerDeposit, uint256 newMaxTotalDeposits) external {
        _setDepositLimits(newMaxPerDeposit, newMaxTotalDeposits);
    }

    function _beforeDeposit(IERC20 token, uint256 amount) internal virtual {
        require(token == underlyingToken, "StrategyBase.deposit: Can only deposit underlyingToken");
        require(amount <= maxPerDeposit, "StrategyBase: max per deposit exceeded");
        require(_tokenBalance() <= maxTotalDeposits, "StrategyBase: max deposits exceeded");
    }

    function _beforeWithdrawal(address recipient, IERC20 token, uint256 amountShares) internal virtual {
        require(token == underlyingToken, "StrategyBase.withdraw: Can only withdraw underlyingToken");
        require(recipient != address(0), "StrategyBase.withdraw: recipient is zero address");
    }

    function _afterWithdrawal(address recipient, IERC20 token, uint256 amountToSend) internal virtual {
        token.safeTransfer(recipient, amountToSend);
    }



    function _setDepositLimits(uint256 newMaxPerDeposit, uint256 newMaxTotalDeposits) internal {
        emit MaxPerDepositUpdated(maxPerDeposit, newMaxPerDeposit);
        emit MaxTotalDepositsUpdated(maxTotalDeposits, newMaxTotalDeposits);
        require(
            newMaxPerDeposit <= newMaxTotalDeposits,
            "StrategyBase._setDepositLimits: maxPerDeposit exceeds maxTotalDeposits"
        );
        maxPerDeposit = newMaxPerDeposit;
        maxTotalDeposits = newMaxTotalDeposits;
    }


    function _tokenBalance() internal view virtural returns (uint256) {
        return underlyingToken.balanceOf(address(this));
    }
}
