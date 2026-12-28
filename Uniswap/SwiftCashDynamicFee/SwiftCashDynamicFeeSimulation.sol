// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {SwapMath} from "v4-core/libraries/SwapMath.sol";
import {LiquidityMath} from "v4-core/libraries/LiquidityMath.sol";
import {BitMath} from "v4-core/libraries/BitMath.sol";

import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId} from "v4-core/types/PoolId.sol";
import {PoolIdLibrary} from "v4-core/types/PoolId.sol";

library SwiftCashDynamicFeeSimulation {
    using PoolIdLibrary for PoolKey;

    struct Result {
        uint160 sqrtPriceX96;
        int24 tick;
        uint128 liquidity;
    }

    struct Step {
        int24 tickNext;
        bool initialized;
        uint160 sqrtPriceNextX96;
        uint256 amountIn;
        uint256 amountOut;
        uint256 feeAmount;
    }

function simulate(
    IPoolManager manager,
    PoolKey calldata key,
    IPoolManager.SwapParams calldata params,
    uint24 swapFee
) internal view returns (int24) {
    return simulateDetailed(manager, key, params, swapFee).tick;
}

function simulateDetailed(
    IPoolManager manager,
    PoolKey calldata key,
    IPoolManager.SwapParams calldata params,
    uint24 swapFee
) internal view returns (Result memory result) {
    PoolId poolId = key.toId();

    (uint160 sqrtPriceX96, int24 tick,,) =
        StateLibrary.getSlot0(manager, poolId);

    result = Result({
        sqrtPriceX96: sqrtPriceX96,
        tick: tick,
        liquidity: StateLibrary.getLiquidity(manager, poolId)
    });

    int256 amountRemaining = params.amountSpecified;

    while (
        amountRemaining != 0 &&
        result.sqrtPriceX96 != params.sqrtPriceLimitX96
    ) {
        (result, amountRemaining) = _executeStep(
            manager,
            poolId,
            key.tickSpacing,
            params,
            swapFee,
            result,
            amountRemaining
        );
    }
}

    function _executeStep(
        IPoolManager manager,
        PoolId poolId,
        int24 tickSpacing,
        IPoolManager.SwapParams calldata params,
        uint24 swapFee,
        Result memory result,
        int256 amountRemaining
    ) private view returns (Result memory, int256) {
        Step memory step;

        (step.tickNext, step.initialized) = _nextInitializedTick(
            manager,
            poolId,
            result.tick,
            tickSpacing,
            params.zeroForOne
        );

        if (step.tickNext <= TickMath.MIN_TICK) {
            step.tickNext = TickMath.MIN_TICK;
        } else if (step.tickNext >= TickMath.MAX_TICK) {
            step.tickNext = TickMath.MAX_TICK;
        }

        step.sqrtPriceNextX96 =
            TickMath.getSqrtPriceAtTick(step.tickNext);

        uint160 target = SwapMath.getSqrtPriceTarget(
            params.zeroForOne,
            step.sqrtPriceNextX96,
            params.sqrtPriceLimitX96
        );

        uint160 sqrtPriceStartX96 = result.sqrtPriceX96;

        (
            result.sqrtPriceX96,
            step.amountIn,
            step.amountOut,
            step.feeAmount
        ) = SwapMath.computeSwapStep(
            result.sqrtPriceX96,
            target,
            result.liquidity,
            amountRemaining,
            swapFee
        );

        if (params.amountSpecified > 0) {
            amountRemaining -= int256(step.amountOut);
        } else {
            amountRemaining += int256(step.amountIn + step.feeAmount);
        }

        if (result.sqrtPriceX96 == step.sqrtPriceNextX96) {
            if (step.initialized) {
                (, int128 liquidityNet) =
                    StateLibrary.getTickLiquidity(
                        manager,
                        poolId,
                        step.tickNext
                    );

                if (params.zeroForOne) {
                    liquidityNet = -liquidityNet;
                }

                result.liquidity = LiquidityMath.addDelta(
                    result.liquidity,
                    liquidityNet
                );
            }

            result.tick = params.zeroForOne
                ? step.tickNext - 1
                : step.tickNext;
        } else if (result.sqrtPriceX96 != sqrtPriceStartX96) {
            result.tick = TickMath.getTickAtSqrtPrice(
                result.sqrtPriceX96
            );
        }

        return (result, amountRemaining);
    }

    function _nextInitializedTick(
        IPoolManager manager,
        PoolId poolId,
        int24 tick,
        int24 tickSpacing,
        bool zeroForOne
    ) private view returns (int24 next, bool initialized) {
        int24 compressed = tick / tickSpacing;

        if (tick < 0 && tick % tickSpacing != 0) {
            compressed--;
        }

        (int16 wordPos, uint8 bitPos) = _position(compressed);

        uint256 bitmap = StateLibrary.getTickBitmap(
            manager,
            poolId,
            wordPos
        );

        if (zeroForOne) {
            uint256 mask = (uint256(1) << bitPos) - 1
                + (uint256(1) << bitPos);

            uint256 masked = bitmap & mask;
            initialized = masked != 0;

            next = initialized
                ? compressed - int24(
                    uint24(bitPos - BitMath.mostSignificantBit(masked))
                )
                : compressed - int24(uint24(bitPos));
        } else {
            compressed++;
            (wordPos, bitPos) = _position(compressed);

            bitmap = StateLibrary.getTickBitmap(
                manager,
                poolId,
                wordPos
            );

            uint256 mask = ~((uint256(1) << bitPos) - 1);
            uint256 masked = bitmap & mask;

            initialized = masked != 0;

            next = initialized
                ? compressed + int24(
                    uint24(BitMath.leastSignificantBit(masked) - bitPos)
                )
                : compressed + int24(uint24(255 - bitPos));
        }

        next *= tickSpacing;
    }

    function _position(
        int24 compressed
    ) private pure returns (int16 wordPos, uint8 bitPos) {
        wordPos = int16(compressed >> 8);
        bitPos = uint8(uint24(compressed));
    }
}