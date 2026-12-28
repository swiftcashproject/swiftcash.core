// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";

import {Hooks} from "v4-core/libraries/Hooks.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {FullMath} from "v4-core/libraries/FullMath.sol";
import {ProtocolFeeLibrary} from "v4-core/libraries/ProtocolFeeLibrary.sol";

import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId} from "v4-core/types/PoolId.sol";
import {PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {BeforeSwapDelta} from "v4-core/types/BeforeSwapDelta.sol";
import {BalanceDelta, BalanceDeltaLibrary} from "v4-core/types/BalanceDelta.sol";

import {SwiftCashDynamicFeeMath} from "./SwiftCashDynamicFeeMath.sol";
import {SwiftCashDynamicFeeSimulation} from "./SwiftCashDynamicFeeSimulation.sol";

using ProtocolFeeLibrary for uint24;
using ProtocolFeeLibrary for uint16;

contract SwiftCashDynamicFee {
    using PoolIdLibrary for PoolKey;
    using BalanceDeltaLibrary for BalanceDelta;
    using ProtocolFeeLibrary for uint16;

    uint256 private constant WAD = 1e18;
    uint256 private constant FEE_DENOMINATOR = 1_000_000;

    uint24 private constant DYNAMIC_FEE_FLAG = 0x800000;
    uint24 private constant OVERRIDE_FEE_FLAG = 0x400000;

    IPoolManager public immutable poolManager;
    address public feeRecipient;

    struct PoolState {
        int256 referenceTickWad;
        uint64 lastUpdate;
        bool initialized;
    }

    mapping(PoolId => PoolState) public poolStates;
    mapping(PoolId => uint24) private activeLPFee;

    error OnlyPoolManager();
    error OnlyFeeRecipient();
    error InvalidFeeRecipient();
    error InvalidPoolFee();
    error PoolNotInitialized();
    error FeeTooLarge();

    event FeeRecipientUpdated(
        address indexed oldRecipient,
        address indexed newRecipient
    );

    constructor(IPoolManager _poolManager, address _feeRecipient) {
        if (
            address(_poolManager) == address(0) ||
            _feeRecipient == address(0)
        ) revert InvalidFeeRecipient();

        poolManager = _poolManager;
        feeRecipient = _feeRecipient;

        Hooks.validateHookPermissions(
            IHooks(address(this)),
            getHookPermissions()
        );
    }

    function getHookPermissions()
        public
        pure
        returns (Hooks.Permissions memory permissions)
    {
        permissions = Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: true,
            beforeAddLiquidity: false,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: true,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    modifier onlyPoolManager() {
        if (msg.sender != address(poolManager)) revert OnlyPoolManager();
        _;
    }

    modifier onlyFeeRecipient() {
        if (msg.sender != feeRecipient) revert OnlyFeeRecipient();
        _;
    }

    function setFeeRecipient(address newRecipient)
        external
        onlyFeeRecipient
    {
        if (newRecipient == address(0)) revert InvalidFeeRecipient();

        address oldRecipient = feeRecipient;
        feeRecipient = newRecipient;

        emit FeeRecipientUpdated(oldRecipient, newRecipient);
    }

    function afterInitialize(
        address,
        PoolKey calldata key,
        uint160,
        int24 tick
    ) external onlyPoolManager returns (bytes4) {
        if (key.fee != DYNAMIC_FEE_FLAG) revert InvalidPoolFee();

        PoolState storage state = poolStates[key.toId()];
        state.referenceTickWad = int256(tick) * int256(WAD);
        state.lastUpdate = uint64(block.timestamp);
        state.initialized = true;

        return this.afterInitialize.selector;
    }

    function beforeSwap(
        address,
        PoolKey calldata key,
        IPoolManager.SwapParams calldata params,
        bytes calldata
    ) external onlyPoolManager returns (bytes4, BeforeSwapDelta, uint24) {
        PoolId poolId = key.toId();
        PoolState storage state = poolStates[poolId];

        if (!state.initialized) revert PoolNotInitialized();

        (, int24 currentTick,,) =
            StateLibrary.getSlot0(poolManager, poolId);

        _updateReference(state, currentTick);

        uint24 lpFee = _calculateLPFee(
            key,
            params,
            state.referenceTickWad,
            poolId
        );

        activeLPFee[poolId] = lpFee;

        return (
            this.beforeSwap.selector,
            BeforeSwapDelta.wrap(0),
            lpFee | OVERRIDE_FEE_FLAG
        );
    }

    function _calculateLPFee(
        PoolKey calldata key,
        IPoolManager.SwapParams calldata params,
        int256 referenceTickWad,
        PoolId poolId
    ) internal view returns (uint24 lpFee) {
        (,, uint24 protocolFee,) =
            StateLibrary.getSlot0(poolManager, poolId);

        uint24 directionalProtocolFee = params.zeroForOne
            ? protocolFee.getZeroForOneFee()
            : protocolFee.getOneForZeroFee();

        uint24 totalFee = 500;
        lpFee = 450;

        for (uint256 i; i < 4; ++i) {
            uint24 effectiveSwapFee =
                uint16(directionalProtocolFee).calculateSwapFee(lpFee);

            int24 projectedTick =
                SwiftCashDynamicFeeSimulation.simulate(
                    poolManager,
                    key,
                    params,
                    effectiveSwapFee
                );

            uint256 deviation = _getDeviation(
                projectedTick,
                referenceTickWad
            );

            totalFee = SwiftCashDynamicFeeMath.feeForDeviation(
                deviation
            );

            lpFee = uint24(uint256(totalFee) * 90 / 100);
        }
    }

    function _updateReference(
        PoolState storage state,
        int24 currentTick
    ) internal {
        uint256 elapsed = block.timestamp - uint256(state.lastUpdate);

        state.referenceTickWad =
            SwiftCashDynamicFeeMath.updateReferenceTick(
                state.referenceTickWad,
                currentTick,
                elapsed
            );

        state.lastUpdate = uint64(block.timestamp);
    }

    function _getDeviation(
        int24 projectedTick,
        int256 referenceTickWad
    ) internal pure returns (uint256) {
        int256 difference =
            int256(projectedTick) * int256(WAD) - referenceTickWad;

        uint256 absoluteTicks = uint256(
            difference < 0 ? -difference : difference
        ) / WAD;

        if (absoluteTicks >= 6_932) return WAD;
        if (absoluteTicks == 0) return 0;

        uint160 sqrtPriceX96 = TickMath.getSqrtPriceAtTick(
            int24(int256(absoluteTicks))
        );

        uint256 ratioX128 = FullMath.mulDiv(
            uint256(sqrtPriceX96),
            uint256(sqrtPriceX96),
            uint256(1) << 64
        );

        uint256 ratioWad = FullMath.mulDiv(
            ratioX128,
            WAD,
            uint256(1) << 128
        );

        if (difference > 0) {
            return ratioWad > WAD ? ratioWad - WAD : 0;
        }

        uint256 reciprocalWad = FullMath.mulDiv(
            WAD,
            WAD,
            ratioWad
        );

        return reciprocalWad < WAD ? WAD - reciprocalWad : 0;
    }

    function afterSwap(
        address,
        PoolKey calldata key,
        IPoolManager.SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata
    ) external onlyPoolManager returns (bytes4, int128) {
        PoolId poolId = key.toId();

        uint24 lpFee = activeLPFee[poolId];
        delete activeLPFee[poolId];

        if (lpFee == 0) return (this.afterSwap.selector, 0);

        int256 amount0 = int256(delta.amount0());
        int256 amount1 = int256(delta.amount1());

        int256 inputDelta = params.zeroForOne ? amount0 : amount1;
        int256 outputDelta = params.zeroForOne ? amount1 : amount0;

        if (inputDelta >= 0 || outputDelta <= 0) {
            return (this.afterSwap.selector, 0);
        }

        uint256 feeAmount;

        if (params.amountSpecified < 0) {
            feeAmount = FullMath.mulDivRoundingUp(
                uint256(outputDelta),
                lpFee,
                9 * (FEE_DENOMINATOR - lpFee)
            );
        } else {
            feeAmount = FullMath.mulDivRoundingUp(
                uint256(-inputDelta),
                lpFee,
                9 * FEE_DENOMINATOR
            );
        }

        if (feeAmount == 0) return (this.afterSwap.selector, 0);

        if (feeAmount > uint256(uint128(type(int128).max))) {
            revert FeeTooLarge();
        }

        Currency feeCurrency = params.amountSpecified < 0
            ? (params.zeroForOne ? key.currency1 : key.currency0)
            : (params.zeroForOne ? key.currency0 : key.currency1);

        poolManager.take(feeCurrency, feeRecipient, feeAmount);

        return (this.afterSwap.selector, int128(uint128(feeAmount)));
    }
}