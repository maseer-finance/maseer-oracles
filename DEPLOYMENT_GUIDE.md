# Cross-Chain Oracle Deployment Guide

This guide explains how to deploy the L1OracleRelay and L2Oracle contracts to bridge oracle data from Ethereum mainnet to Base L2.

## Architecture

```
Mainnet (L1):
  MaseerAggregatorLens → L1OracleRelay → L1CrossDomainMessenger (0x866E82a600A1414e583f7F13623F1aC5d58b0Afa)

Base (L2):
  L2CrossDomainMessenger (0x4200000000000000000000000000000000000007) → L2Oracle
```

## Deployment Philosophy (No CREATE2 Required)

The contracts now deploy in a straight line:

1. **Deploy L2Oracle on Base.** It stores the deployer and waits for the L1 relay address.
2. **Deploy L1OracleRelay on Mainnet.** Pass the deployed L2 oracle address to the constructor.
3. **Initialize L2Oracle.** Call `initializeL1Relay` once to authorize the deployed L1 relay.

This removes the circular dependency and eliminates the need for deterministic CREATE2 flows.

## Deployment Steps

### Step 1: Deploy L2Oracle on Base

```bash
export ORACLE_NAME="CANA/USD@Maseer"   # optional

forge script script/L2Oracle.s.sol:L2OracleScript \
  --rpc-url base \
  --broadcast \
  --verify
```

Record the deployed `L2Oracle` address from the script output.
> **Note:** The account that deploys the L2 oracle must also run the initialization in Step 3 (the contract stores the deployer and only accepts the relay address from that caller).

### Step 2: Deploy L1OracleRelay on Mainnet

```bash
export L1_ORACLE_ADDRESS=<maseer_aggregator_lens_address>
export L2_ORACLE_ADDRESS=<deployed_l2_oracle_address>

forge script script/L1OracleRelay.s.sol:L1OracleRelayScript \
  --rpc-url mainnet \
  --broadcast \
  --verify
```

Record the deployed `L1OracleRelay` address.

### Step 3: Initialize L2Oracle with the L1 Relay Address

```bash
export L2_ORACLE_ADDRESS=<deployed_l2_oracle_address>
export L1_RELAY_ADDRESS=<deployed_l1_relay_address>

forge script script/L2Oracle.s.sol:InitializeL2OracleScript \
  --rpc-url base \
  --broadcast
```

This one-time call wires the Base oracle to the newly deployed L1 relay.
Attempts to call `initializeL1Relay` again will revert, so ensure the address is correct before broadcasting.

## Environment Variables

### For L2Oracle Deployment

| Variable | Required | Description | Default |
|----------|----------|-------------|---------|
| `ORACLE_NAME` | No | Name/description of the oracle | "CANA/USD@Maseer" |

### For L1OracleRelay Deployment

| Variable | Required | Description | Default |
|----------|----------|-------------|---------|
| `L1_ORACLE_ADDRESS` | Yes | Address of MaseerAggregatorLens | - |
| `L2_ORACLE_ADDRESS` | Yes | Address of L2Oracle on Base | - |

### For L2Oracle Initialization

| Variable | Required | Description | Default |
|----------|----------|-------------|---------|
| `L2_ORACLE_ADDRESS` | Yes | Address of deployed L2Oracle on Base | - |
| `L1_RELAY_ADDRESS` | Yes | Address of deployed L1OracleRelay on mainnet | - |

## Verification

After deployment, verify the setup:

### On Mainnet

```bash
# Check L1OracleRelay configuration
cast call $L1_RELAY_ADDRESS "l1Oracle()(address)" --rpc-url mainnet
cast call $L1_RELAY_ADDRESS "messenger()(address)" --rpc-url mainnet
cast call $L1_RELAY_ADDRESS "l2Oracle()(address)" --rpc-url mainnet
cast call $L1_RELAY_ADDRESS "MIN_GAS_LIMIT()(uint32)" --rpc-url mainnet
```

### On Base

```bash
# Check L2Oracle configuration
cast call $L2_ORACLE_ADDRESS "messenger()(address)" --rpc-url base
cast call $L2_ORACLE_ADDRESS "l1Relay()(address)" --rpc-url base
cast call $L2_ORACLE_ADDRESS "description()(string)" --rpc-url base
cast call $L2_ORACLE_ADDRESS "decimals()(uint8)" --rpc-url base
```

Verify:
- `L1OracleRelay.l2Oracle()` equals the deployed L2Oracle address
- `L2Oracle.l1Relay()` equals the deployed L1OracleRelay address

## Usage

### Relaying Price Updates

Anyone can call the relay function to send price updates from L1 to L2:

```bash
# Estimate gas cost for L2 execution (no value required)
cast estimate $L1_RELAY_ADDRESS "relayPrice()" --rpc-url mainnet

# Send price update
cast send $L1_RELAY_ADDRESS "relayPrice()" \
  --rpc-url mainnet \
  --private-key $PRIVATE_KEY
```

The message will take approximately 1-3 minutes to propagate from L1 to L2.

### Reading Price Data on Base

The L2Oracle implements the standard Chainlink `AggregatorV3Interface`:

```solidity
// Get latest price
(
    uint80 roundId,
    int256 answer,
    uint256 startedAt,
    uint256 updatedAt,
    uint80 answeredInRound
) = L2Oracle(l2OracleAddress).latestRoundData();

// Get historical price
(
    uint80 roundId,
    int256 answer,
    uint256 startedAt,
    uint256 updatedAt,
    uint80 answeredInRound
) = L2Oracle(l2OracleAddress).getRoundData(specificRoundId);
```

Or via CLI:

```bash
cast call $L2_ORACLE_ADDRESS "latestRoundData()(uint80,int256,uint256,uint256,uint80)" --rpc-url base
```

## Contract Addresses

### Mainnet
- **MaseerAggregatorLens**: `0x67503f2c392e4842d452043b8572ebf1d12b11a5`
- **L1CrossDomainMessenger**: `0x866E82a600A1414e583f7F13623F1aC5d58b0Afa` (Base mainnet)
- **L1OracleRelay**: `0x204EC04Cb96c9EA64bF9330C03093E291CC1f63f`

### Base
- **L2CrossDomainMessenger**: `0x4200000000000000000000000000000000000007` (predeploy)
- **L2Oracle**: `0xdA0cDD294ABe17F95069A2856e7321c1bEcfA11A`

## Security Considerations

1. **Immutable Configuration**: Both contracts have immutable addresses, making them trustless but requiring careful deployment
2. **Cross-Domain Message Verification**: L2Oracle verifies messages come from the authorized L1 relay via the L2CrossDomainMessenger
3. **Permissionless Updates**: Anyone can trigger price relays, but only authorized messages from L1 are accepted on L2
4. **Gas Costs**: L1→L2 messages require ETH for L2 gas execution (paid on L1)

## Troubleshooting

### "UnauthorizedL1Sender" error on L2
- Verify `L2Oracle.l1Relay()` matches the actual L1OracleRelay address
- Check that the message is coming through the correct L2CrossDomainMessenger

### Message not appearing on L2
- Wait 1-3 minutes for propagation
- Verify sufficient gas was provided for L2 execution
- Check Base block explorer for the cross-domain message

### "InvalidAddress" during deployment
- Ensure all environment variables are set correctly
- Verify addresses are checksummed

## Additional Resources

- [Optimism/Base Cross-Domain Messaging](https://docs.optimism.io/app-developers/bridging/messaging)
- [Base Contract Addresses](https://docs.base.org/chain/base-contracts)
- [Chainlink AggregatorV3Interface](https://docs.chain.link/data-feeds/api-reference)
