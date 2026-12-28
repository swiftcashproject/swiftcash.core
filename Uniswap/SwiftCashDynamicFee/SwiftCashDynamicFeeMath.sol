// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FullMath} from "v4-core/libraries/FullMath.sol";

library SwiftCashDynamicFeeMath {
    uint256 internal constant WAD = 1e18;

    uint256 internal constant DECAY_PER_SECOND_WAD =
        999807477651317504;

    function feeForDeviation(
        uint256 d
    ) internal pure returns (uint24) {
        if (d <= 1e15) return 500;

        if (d <= 2e15) return _lerp(d, 1e15, 500, 2e15, 550);
        if (d <= 3e15) return _lerp(d, 2e15, 550, 3e15, 600);
        if (d <= 5e15) return _lerp(d, 3e15, 600, 5e15, 700);
        if (d <= 7e15) return _lerp(d, 5e15, 700, 7e15, 800);
        if (d <= 1e16) return _lerp(d, 7e15, 800, 1e16, 1_000);
        if (d <= 15e15) return _lerp(d, 1e16, 1_000, 15e15, 1_500);
        if (d <= 2e16) return _lerp(d, 15e15, 1_500, 2e16, 2_500);
        if (d <= 3e16) return _lerp(d, 2e16, 2_500, 3e16, 4_500);
        if (d <= 4e16) return _lerp(d, 3e16, 4_500, 4e16, 7_000);
        if (d <= 5e16) return _lerp(d, 4e16, 7_000, 5e16, 10_000);
        if (d <= 7e16) return _lerp(d, 5e16, 10_000, 7e16, 15_000);
        if (d <= 1e17) return _lerp(d, 7e16, 15_000, 1e17, 20_000);
        if (d <= 15e16) return _lerp(d, 1e17, 20_000, 15e16, 35_000);
        if (d <= 2e17) return _lerp(d, 15e16, 35_000, 2e17, 55_000);
        if (d <= 3e17) return _lerp(d, 2e17, 55_000, 3e17, 90_000);
        if (d <= 4e17) return _lerp(d, 3e17, 90_000, 4e17, 130_000);
        if (d <= 5e17) return _lerp(d, 4e17, 130_000, 5e17, 170_000);
        if (d <= 6e17) return _lerp(d, 5e17, 170_000, 6e17, 210_000);
        if (d <= 7e17) return _lerp(d, 6e17, 210_000, 7e17, 250_000);
        if (d <= 8e17) return _lerp(d, 7e17, 250_000, 8e17, 280_000);
        if (d <= 9e17) return _lerp(d, 8e17, 280_000, 9e17, 300_000);

        return 300_000;
    }

    function decayFactor(
        uint256 elapsed
    ) internal pure returns (uint256) {
        return _rpow(DECAY_PER_SECOND_WAD, elapsed);
    }

    function updateReferenceTick(
        int256 referenceTickWad,
        int24 currentTick,
        uint256 elapsed
    ) internal pure returns (int256) {
        if (elapsed == 0) return referenceTickWad;

        uint256 decay = decayFactor(elapsed);

        int256 spotTickWad =
            int256(currentTick) * int256(WAD);

        return (
            referenceTickWad * int256(decay) +
            spotTickWad * int256(WAD - decay)
        ) / int256(WAD);
    }

    function _rpow(
        uint256 x,
        uint256 n
    ) private pure returns (uint256 z) {
        z = n % 2 != 0 ? x : WAD;

        for (n /= 2; n != 0; n /= 2) {
            x = (x * x) / WAD;

            if (n % 2 != 0) {
                z = (z * x) / WAD;
            }
        }
    }

    function _lerp(
        uint256 x,
        uint256 x0,
        uint256 y0,
        uint256 x1,
        uint256 y1
    ) private pure returns (uint24) {
        return uint24(
            y0 + FullMath.mulDiv(
                y1 - y0,
                x - x0,
                x1 - x0
            )
        );
    }
}