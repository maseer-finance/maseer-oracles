# MaseerAggregatorLens

A Chainlink-compatible price aggregator that converts 6-decimal GEM/USDT pip prices to 8-decimal GEM/USD format with real-time passthrough capability.

## Deployed Contract

**Mainnet Address:** [`0x67503f2c392e4842d452043b8572ebf1d12b11a5`](https://etherscan.io/address/0x67503f2c392e4842d452043b8572ebf1d12b11a5)

## Cross-Chain Oracle Components

- **Base L2 L2Oracle:** [`0xdA0cDD294ABe17F95069A2856e7321c1bEcfA11A`](https://basescan.org/address/0xdA0cDD294ABe17F95069A2856e7321c1bEcfA11A)
- **Mainnet L1OracleRelay:** [`0x204EC04Cb96c9EA64bF9330C03093E291CC1f63f`](https://etherscan.io/address/0x204EC04Cb96c9EA64bF9330C03093E291CC1f63f)

### Cross-Chain Architecture

```
Mainnet (L1)                           Base (L2)
---------------                        -----------------------------
MaseerAggregatorLens ─┐                L2CrossDomainMessenger (CDM)
                      │                └─> L2Oracle (stores rounds, serves reads)
L1OracleRelay ────────┴─> L1 CDM ─────►
```

1. **Price sourcing:** `L1OracleRelay` reads the latest round from `MaseerAggregatorLens` on mainnet.
2. **Message bridge:** The relay forwards the round data through the Optimism/Base cross-domain messenger using a fixed `MIN_GAS_LIMIT`.
3. **Persistence on L2:** `L2Oracle` receives the message, stores the round, and exposes Chainlink-compatible read APIs for Base applications.

### Operational Runbook

**Deployment**
1. Deploy `L2Oracle` on Base (`script/L2Oracle.s.sol:L2OracleScript`). The contract records the deployer and awaits the L1 relay address.
2. Deploy `L1OracleRelay` on mainnet (`script/L1OracleRelay.s.sol:L1OracleRelayScript`), pointing it at the live `L2Oracle`.
3. Initialize the L2 side once (`script/L2Oracle.s.sol:InitializeL2OracleScript`) so the oracle trusts the deployed relay.

**Relaying Prices**
- Any keeper can call `relayPrice()` on the L1 relay (no ETH required in `msg.value`; pay L1 gas only). The relay emits `PriceRelayed` with the bridged round.
- After the bridge finalizes (≈1–3 minutes), `L2Oracle` updates `latestRound` and emits `PriceUpdated`.
- Consumers on Base call `latestRoundData()`/`getRoundData()` just as they would against a Chainlink aggregator.

**Resets & Redeployments**
- If the L2 oracle needs to change, deploy a new instance and repeat the sequence above; the relay’s constructor takes the new address.
- If only the L1 relay changes, deploy a replacement and run `initializeL1Relay` on the existing L2 oracle with the new relay address (allowed once, so redeploy L2 if already set).

## Overview

MaseerAggregatorLens acts as a bridge between Maseer's internal oracle system and external protocols requiring Chainlink-compatible price feeds. It reads live prices from a Maseer pip contract (GEM/USDT) and converts them to the industry-standard 8-decimal GEM/USD format using a Chainlink USDT/USD oracle.

## Key Features

- **Real-time Price Passthrough**: No stale data - prices are always live from the pip
- **Currency Conversion**: Converts GEM/USDT to GEM/USD using Chainlink USDT/USD oracle
- **Decimal Standardization**: Converts 6-decimal pip prices to 8-decimal Chainlink format
- **Full Chainlink Compatibility**: Implements complete AggregatorV3Interface
- **Morpho Compatible**: Can be used directly with Morpho protocol
- **Public Price Updates**: Anyone can call `poke()` to create price checkpoints
- **Atomic Updates**: All rounds have synchronized startedAt and updatedAt timestamps

## Architecture

The contract operates as a lens over existing infrastructure:

```
Maseer Pip (GEM/USDT, 6 decimals) → MaseerAggregatorLens → GEM/USD (8 decimals)
                                           ↑
Chainlink USDT/USD Oracle (8 decimals) ────┘
```

## Core Functions

### Price Reading

- **`latestRoundData()`**: Returns live price data directly from the pip
- **`getRoundData(uint80 _roundId)`**: Returns historical data for past rounds, or live data for the next round
- **`currentAnswer()`**: Returns the current live GEM/USD price

### Price Updates

- **`poke()`**: Creates a price checkpoint and increments the round counter (callable by anyone)

### Utility Functions

- **`description()`**: Returns the oracle description (set at deployment)
- **`decimals()`**: Always returns 8 (Chainlink standard)
- **`version()`**: Returns 1
- **`paused()`**: Checks if the underlying pip is paused
- **`currentRound()`**: Returns the last stored round ID

## Deployment Parameters

The contract is deployed with three parameters:

1. **`pip_`**: Address of the Maseer pip contract providing GEM/USDT prices
2. **`usdtUsdOracle_`**: Address of the Chainlink USDT/USD oracle
3. **`name_`**: Description string (e.g., "GEM/USD@Maseer")

## Price Conversion Formula

```solidity
GEM/USD = (GEM/USDT × USDT/USD × 100) / 10^8
```

Where:
- GEM/USDT is in 6 decimals from the pip
- USDT/USD is in 8 decimals from Chainlink
- Result is in 8 decimals (Chainlink standard)
- Uses PRB Math's `mulDiv` for overflow-safe computation

## Round System

The contract maintains a round-based system compatible with Chainlink:

- **Round 0**: Initial state (no data stored)
- **Round N**: Created when `poke()` is called for the Nth time
- **Synthetic Rounds**: `latestRoundData()` always returns the "next" round ID with live prices

## Error Handling

- **`OraclePaused()`**: Pip returns 0 (oracle is paused)
- **`InvalidDecimals()`**: Pip or USDT/USD oracle has wrong decimal places
- **`InvalidUsdtUsdPrice()`**: USDT/USD oracle returns invalid price (≤ 0)
- **`InvalidRound()`**: Requested round ID is invalid
- **`NameTooLong()`**: Description string exceeds 32 bytes

## Gas Optimization

- Pre-calculated constants for common calculations
- Efficient storage layout with packed structs
- Uses PRB Math for overflow-safe operations
- Immutable variables for deployment parameters

## Integration Examples

### Basic Price Reading

```solidity
MaseerAggregatorLens oracle = MaseerAggregatorLens(0x67503f2c392e4842d452043b8572ebf1d12b11a5);

// Get latest price
(, int256 price, , , ) = oracle.latestRoundData();
console.log("Current GEM/USD price:", price); // 8 decimals

// Check if oracle is active
require(!oracle.paused(), "Oracle is paused");
```

### Historical Data

```solidity
// Get price from round 5
(uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) 
    = oracle.getRoundData(5);

console.log("Round", roundId, "price:", answer);
console.log("Timestamp:", updatedAt);
```

### Price Updates

```solidity
// Anyone can update the price
oracle.poke();

// This emits: Poke(answer, timestamp, roundId)
```

## Development

### Build

```shell
$ forge build
```

### Test

```shell
$ forge test
```

### Format

```shell
$ forge fmt
```

## License

This contract is licensed under the Business Source License 1.1 (BUSL-1.1).

## Security Considerations

- The contract relies on the security of the underlying Maseer pip and Chainlink USDT/USD oracle
- All price conversions use overflow-safe arithmetic
- The contract cannot be paused directly, but inherits pause state from the pip
- No admin functions - purely deterministic price conversion
