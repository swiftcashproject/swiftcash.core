# SwiftCash Dynamic Fee Hook for Uniswap v4

A dynamic-fee hook for Uniswap v4 that adjusts swap fees according to the deviation between a pool's projected post-swap price and its exponentially smoothed reference price.

The hook uses on-chain swap simulation to estimate the price impact of a trade, applies a deviation-based fee curve, and distributes the resulting fee between liquidity providers and a designated fee recipient.

## Features

- **Dynamic fees:** Fees increase with projected price deviation from the reference price.
- **On-chain swap simulation:** Simulates swaps across initialized ticks using the pool's current liquidity and tick data.
- **Exponential reference price:** Maintains a smoothed reference tick with an approximately one-hour half-life.
- **Iterative fee calculation:** Performs four simulation and fee-calculation iterations for each swap.
- **90/10 fee allocation:** 90% of the calculated fee is applied as the LP fee; 10% is collected separately for the hook.
- **Existing protocol-fee awareness:** Incorporates the pool's directional Uniswap v4 protocol fee when simulating the swap.
- **Configurable fee recipient:** The current fee recipient can update the recipient address.

## How It Works

### 1. Reference price

When a pool is initialized, the hook records its current tick as the initial reference tick.

Before each swap, the reference tick is updated using exponential smoothing:

\[
R_{\text{new}}=R_{\text{old}}D+S(1-D)
\]

Where:

- \(R_{\text{old}}\) is the previous reference tick.
- \(S\) is the current pool tick.
- \(D\) is the time-based decay factor.

The decay factor is calculated using a per-second constant corresponding to an approximately one-hour half-life. This allows the reference price to follow sustained market movements while remaining resistant to short-term price fluctuations.

### 2. Swap simulation

Before calculating the fee, the hook simulates the proposed swap using the current pool state.

The simulation:

- Reads the current square-root price, tick and liquidity.
- Traverses the pool's initialized tick bitmap.
- Uses the pool's tick liquidity changes when crossing initialized ticks.
- Calculates each swap step using Uniswap v4's `SwapMath`.
- Continues until the specified amount is fulfilled or the price limit is reached.

The simulation returns the projected post-swap tick without executing the swap or modifying pool state.

### 3. Dynamic fee calculation

The hook calculates the deviation between the projected post-swap tick and the smoothed reference tick.

The resulting deviation is converted into a percentage price deviation, accounting for the directional difference between upward and downward price movements.

The fee is then determined using a piecewise-linear fee curve.

| Price deviation | Total fee |
|---:|---:|
| 0–0.1% | 0.05% |
| 0.2% | 0.055% |
| 0.3% | 0.06% |
| 0.5% | 0.07% |
| 0.7% | 0.08% |
| 1% | 0.10% |
| 1.5% | 0.15% |
| 2% | 0.25% |
| 3% | 0.45% |
| 4% | 0.70% |
| 5% | 1.00% |
| 7% | 1.50% |
| 10% | 2.00% |
| 15% | 3.50% |
| 20% | 5.50% |
| 30% | 9.00% |
| 40% | 13.00% |
| 50% | 17.00% |
| 60% | 21.00% |
| 70% | 25.00% |
| 80% | 28.00% |
| 90% or more | 30.00% |

Fees between the listed deviation points are linearly interpolated.

The hook performs four iterations of simulation and fee calculation, updating the LP fee used by the next simulation.

### 4. Fee allocation and collection

The calculated total fee is divided as follows:

- **90% — Liquidity providers:** Applied through the Uniswap v4 dynamic LP fee.
- **10% — Fee recipient:** Collected separately by the hook after the swap.
- **100%** of the hook's revenue is sent to the SwiftCash project's `Liquidity Provisioning` address

The hook calculates the recipient's fee from the actual swap deltas and transfers it using `PoolManager.take()`.

The fee is collected in the appropriate input or output currency, depending on whether the swap is exact-input or exact-output.

The recipient address is stored in `feeRecipient`. Only the current fee recipient can update it.

## Hook Permissions

The hook enables the following Uniswap v4 callbacks:

| Callback | Enabled |
|---|---|
| `afterInitialize` | Yes |
| `beforeSwap` | Yes |
| `afterSwap` | Yes |
| All other callbacks | No |

The hook uses `afterSwapReturnDelta` to account for the separately collected fee.

Pools must be initialized with the Uniswap v4 dynamic-fee flag.

## Source Files

| File | Description |
|---|---|
| `SwiftCashDynamicFee.sol` | Main hook contract, reference-price updates, fee calculation and collection. |
| `SwiftCashDynamicFeeMath.sol` | Fee curve, exponential decay and reference-tick calculations. |
| `SwiftCashDynamicFeeSimulation.sol` | Read-only simulation of swaps across initialized ticks. |

## Configuration

The hook constructor requires:

- The Uniswap v4 `PoolManager` address.
- The initial fee recipient address.

The hook validates its callback permissions during construction.

## Deployment

**BNB Chain Mainnet (Chain ID: 56)**

**Hook:** `0xB4e7Fa07b65DC4d71f2eF02b5967d50140e7d0C4`

[View on BscScan](https://bscscan.com/address/0xB4e7Fa07b65DC4d71f2eF02b5967d50140e7d0C4)

## License

MIT