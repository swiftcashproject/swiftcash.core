# SwiftCash

`SwiftCash` (`SWIFT`) is an `ERC-20` compatible digital cash protocol deployed on the `BNB Smart Chain`.
The protocol combines an interest-bearing deposit system with decentralized, stake-weighted monetary governance.

## Features

- **`ERC-20` compatible token** — Standard `ERC-20` interface and `OpenZeppelin` implementation.
- **`ERC-20` Permit** — Supports `EIP-2612` off-chain approvals and gasless approval flows through relayers.
- **`ERC-20` Burnable** — Supports token burning via `OpenZeppelin`'s `ERC20Burnable` extension.
- **Transfer with data** — Supports `transfer(address,uint256,bytes)` for arbitrary data and off-chain metadata.
- **Interest-bearing deposits** — Users can deposit `SWIFT` into the protocol and earn minute-compounded interest.
- **`1%`–`10%` annual interest rate** — The protocol rate is constrained between `1%` and `10%`.
- **Stake-weighted rate adjustment** — Deposit holders can hike or cut the rate based on their stake.
- **Monthly rate adjustment** — Each eligible account may adjust the interest rate once per calendar month (UTC).
- **On-chain interest compounding** — Accrued interest compounds per complete minute and is periodically minted directly to the deposit pool.
- **No predefined minimum deposit** — There is no fixed minimum deposit balance; even microscopic deposits can participate in governance.
- **No administrator or owner controls** — The contract contains no owner or administrator privileges.

## Monetary Policy

The initial annual interest rate is **`3%`** (`3e25` using `1e27` fixed-point precision).
The protocol defines:
- Minimum annual interest rate: **`1%`** (`1e25`)
- Maximum annual interest rate: **`10%`** (`1e26`)
- Maximum aggregate monthly rate movement: **`1 percentage point`** (`1e25`)

An account's rate-adjustment power is proportional to its share of the total staking pool (`MAX_MONTHLY_CHANGE * accountShares / totalStakedShares`).
To be eligible to adjust the rate, an account must:
1. Currently hold a staking position.
2. Have made their most recent deposit **before** the current UTC calendar month (additional deposits reset the staking-age clock).
3. Not have already adjusted the interest rate during the current UTC calendar month.

## Interest

Deposited `SWIFT` is represented internally through non-transferable staking shares.
Interest compounds every complete minute based on the current annual rate (`MINUTES_PER_YEAR = 525,600`) and is calculated across the entire staking pool, with each account receiving a proportional share based on its staking shares. Anyone can call `mintInterest()` to crystallize all currently accrued interest for the staking pool.

## Core Functions

### Deposits

- `deposit(uint256 amount)`
- `withdraw(uint256 amount)`
- `withdrawAll()`

### Interest

- `currentAnnualInterestRate()`
- `accruedInterestOf(address account)`
- `mintInterest()`

### Monetary Governance

- `canAdjustInterestRate(address account)`
- `adjustmentPowerOf(address account)`
- `hikeInterest()`
- `cutInterest()`

### Staking Information

- `stakedBalanceOf(address account)`
- `accountStakingSharesOf(address account)`
- `totalStakedSharesCount()`
- `lastStakingDepositMonthOf(address account)`
- `lastRateAdjustmentMonthOf(address account)`

### Token Functions

- `transfer(address to, uint256 value, bytes data)`
- `virtualTotalSupply()`

Standard `ERC20`, `ERC20Permit`, and `ERC20Burnable` functions inherited from `OpenZeppelin` are also available.

## Smart Contract

`SwiftCash` is implemented in `Solidity` using OpenZeppelin's implementations.

### Compiler

`Solidity ^0.8.39`

### Dependencies

* `OpenZeppelin Contracts` (`ERC20`, `ERC20Permit`, `ERC20Burnable`)

### Initial Supply

Total initial supply of **`330,000,000 SWIFT`**, allocated as follows:
- **`~282,000,000 SWIFT`** — For legacy UTXOs (claimable via a non-custodial, ownerless contract).
- **`~32,000,000 SWIFT`** — For the deprecated wrapper (`wSWIFT`) (claimable via a non-custodial, ownerless contract).
- **`~16,000,000 SWIFT`** — For establishing protocol-level liquidity pools in a non-custodial, ownerless contract.

### Official Contract Address

`BNB Chain` : `0x5549Ed1E008fEd5D7F242C60b524509E74DDA5EC`

## Development

The contract can be compiled and tested using [Remix](https://remix.ethereum.org/) or other standard Solidity development environments. The repository contains the source code and supporting documentation for the SwiftCash protocol.

## License

`MIT` - See [LICENSE](LICENSE) for details.