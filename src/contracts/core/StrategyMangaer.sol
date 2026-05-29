// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.10;

import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin-upgrades/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgrades/contracts/access/OwnableUpgradeable.sol";
import {
    ReentrancyGuard
} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import "./StrategyManagerStorage.sol";
import "../../libraries/EIP1271SignatureUtils.sol";
contract StrategyMangaer is
    Initializable,
    OwnableUpgradeable,
    ReentrancyGuard,
    StrategyManagerStorage
{
    using SafeERC20 for IERC20;

    uint8 internal constant PAUSED_DEPOSITS = 0;
    uint256 internal immutable ORIGINAL_CHAIN_ID;

    modifier onlyDelegationManager() {
        require(msg.sender == address(delegation), "onlyDelegationManager");
        _;
    }

    // 子合约构造时，必须先按父合约要求的方式初始化父合约状态
    constructor(
        IDelegationManager _delegation
    ) StrategyManagerStorage(_delegation) {
        _disableInitializers();
    }

    function initialize(
        address initialOwner,
        address initialStrategyWhitelister
    ) external initializer {
        _DOMAIN_SEPARATOR = _calculateDomainSeparator();
        // 继承了 OwnableUpgradeable + 可升级 + 有 onlyOwner 管理接口
        _transferOwnership(initialOwner);
        _setStrategyWhitelister(initialStrategyWhitelister);
    }

    function depositIntoStrategy(
        IStrategyBase strategy,
        IERC20 tokenAddress,
        uint256 amount
    ) external nonReentrant returns (uint256 shares) {
        shares = _depositIntoStrategy(
            msg.sender,
            strategy,
            tokenAddress,
            amount
        );
    }

    /**
     * 第三方代存模式：别人替你付钱 并存进 strategy，但 份额记在 staker 头上，前提是 staker 对这笔存款签了 EIP-712 签名
     * 对比 depositIntoStrategy： 
         - depositIntoStrategy：不需要签名，但是只能自己存
         - depositIntoStrategyWithSignature：需要签名，但是谁都可以存
     */
    function depositIntoStrategyWithSignature(
        IStrategyBase strategy,
        IERC20 tokenAddress,
        uint256 amount,
        address staker,
        uint256 expiry,
        bytes memory signature
    ) external nonReentrant returns (uint256 shares) {
        require(
            !thirdPartyTransfersForbidden[strategy],
            "StrategyManager.depositIntoStrategyWithSignature: third transfers disabled"
        );

        require(
            expiry >= block.timestamp,
            "StrategyManager.depositIntoStrategyWithSignature: signature expired"
        );
        uint256 nonce = nonces[staker];

        bytes32 structHash = keccak256(
            abi.encode(
                DEPOSIT_TYPEHASH,
                staker,
                strategy,
                tokenAddress,
                amount,
                nonce,
                expiry
            )
        );

        unchecked {
            nonces[staker] = nonce + 1;
        }

        bytes32 digestHash = keccak256(
            abi.encodePacked("\x19\x01", domainSeparator(), structHash)
        );

        EIP1271SignatureUtils.checkSignature_EIP1271(
            staker,
            digestHash,
            signature
        );

        shares = _depositIntoStrategy(staker, strategy, tokenAddress, amount);
    }

    function _depositIntoStrategy(
        address staker,
        IStrategyBase strategy,
        IERC20 tokenAddress,
        uint256 amount
    )
        internal
        onlyStrategiesWhitelistedForDeposit(strategy)
        returns (uint256 shares)
    {
        tokenAddress.safeTransferFrom(msg.sender, address(strategy), amount);

        shares = strategy.deposit(tokenAddress, amount);

        // 同步下 staker 在这个 strategy 里有多少 shares
        _addShares(staker, tokenAddress, strategy, shares);

        // 同步下 这个 operator 在该 strategy 上累计被委托了多少 shares
        delegation.increaseDelegatedShares(staker, strategy, shares);

        return shares;
    }

    // INTERNAL FUNCTIONS
    function _addShares(
        address staker,
        IERC20 mantaToken,
        IStrategyBase strategy,
        uint256 shares
    ) internal {
        require(
            staker != address(0),
            "StrategyManager._addShares: staker cannot be zero address"
        );
        require(
            shares != 0,
            "StrategyManager._addShares: shares should not be zero"
        );

        if (stakerStrategyShares[staker][strategy] == 0) {
            require(
                stakerStrategyList[staker].length <
                    MAX_STAKER_STRATEGY_LIST_LENGTH,
                "StrategyManager._addShares: deposit would exceed MAX_STAKER_STRATEGY_LIST_LENGTH"
            );
            stakerStrategyList[staker].push(strategy);
        }

        stakerStrategyShares[staker][strategy] += shares;

        emit Deposit(staker, strategy, mantaToken, shares);
    }

    function _setStrategyWhitelister(address newStrategyWhitelister) internal {
        emit StrategyWhitelisterChanged(
            strategyWhitelister,
            newStrategyWhitelister
        );
        strategyWhitelister = newStrategyWhitelister;
    }

    function domainSeparator() public view returns (bytes32) {
        if (block.chainid == ORIGINAL_CHAIN_ID) {
            return _DOMAIN_SEPARATOR;
        } else {
            return _calculateDomainSeparator();
        }
    }

    // 给签名贴环境标签，防止签文在别的地方被滥用，
    // 绑定了项目名 mantalayer block.chainid address(this)
    function _calculateDomainSeparator() internal view returns (bytes32) {
        return
            keccak256(
                abi.encode(
                    DOMAIN_TYPEHASH,
                    keccak256(bytes("MantaLayer")), // 防止 别的 Dapp 用同一套字段骗你签名
                    block.chainid, // 防止 主网签名被拿到测试网用
                    address(this) // 防止 StrategyManager 的签名被拿到别的合约用
                )
            );
    }

    modifier onlyStrategiesWhitelistedForDeposit(IStrategyBase strategy) {
        require(
            strategyIsWhitelistedForDeposit[strategy],
            "StrategyManager.onlyStrategiesWhitelistedForDeposit: strategy not whitelisted"
        );
        _;
    }
}
